; Test of ending an application (src/desk/app.s) under sim65, with the
; real desktop, allocator, libraries and requests (src/io/io.s): however
; it ends, nothing of it is left. One application, made in the heap by the
; stub load_file below, that needs WIDGETONE (and that LIBONE), opens a
; window, sets a timer, blinks the cursor, and has a handle and two frame
; hooks, is ended:
; asked to, by force (RUN/STOP+RESTORE: app_break), and by the system
; (app_stop); with the event loop idle, a dialog open, and requests
; waiting for the drive, done but not told of, or waited for by do_io.
;
; The keys come as an interrupt hands them on, in the application's code and in
; the system's, where the ending waits.
;
; Drive 8's extension is a stub that only keeps its requests. Its idle
; routine is where the test goes on: the event loop, and do_io, call it
; when there is nothing else to do. An ending by force starts the stack
; again and goes back to the loop, so there the test starts it too.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed (its low 8 bits, 255 for 0: there are more than 255).
;
; links: owner desk sound clip main fullscreen under document app seg timer dos library segments dialog controls cluster input menu window desktop view group program draw rect math dirty events pointer devices keyboard frame video zp io ext o65 decrunch memory kext error shared deskzp settings ../tests/overlay

        .include "hw.inc"
        .include "event.inc"
        .include "view.inc"
        .include "window.inc"
        .include "commands.inc"
        .include "controls.inc"
        .include "settings.inc"
        .include "memory.inc"
        .include "request.inc"
        .include "tag.inc"
        .include "nmi.inc"
        .include "o65.inc"
        .include "app.inc"

        .export _main, load_file, load_segment
        .export seg_table, seg_table_hi
        .import _exit
        .import mem_init, mem_new_block, mem_dispose_block, mem_new_handle
        .import lib_use, lib_release, lib_users, heard
        .import desk_setup, desk_put, desk_run, desk_menus, settings_boot
        .import app_start, app_quit, app_break, app_stop, app_tag_hi, open_window
        .import window_class, frame_class
        .import window_init, window_handle_event, window_set_state
        .import group_change_bounds, group_valid, view_shutdown, view_draw
        .import timer_set, every, cursor_start, cursor_stop, cursor_view, pending
        .import message_box, queue_put, queue_flush, post_command, the_desktop
        .import begin_io, do_io, io_queue, io_drop, io_reply, io_take_reply
        .import io_cancel
        .import io_lo, io_hi, idle_chain, o65_load
        .importzp o65_want
        .import frame_hook, hooks_forget, hook_count, hook_lo, hook_hi, hooks_run
        .import end_asked, nmi_asked, nmi_again, sound_follow
        .importzp r0, r1, self, target, event, ticks

TEST_HEAP       = $9400
TEST_END        = $BC00
OWNER           = OWNER_FIRST_APP       ; the application's: the first slot
SHELL           = OWNER_FIRST_APP + APPS_MAX - 1 ; a shell's, so none is started

        .segment "ZEROPAGE"

src:        .res 2              ; the reading routine's place in the file
app:        .res 2              ; the application, in the heap
p:          .res 2

        .segment "BSS"

check:      .res 1
calls:      .res 1              ; how often the application was called when it
                                ; may not be any more
over:       .res 1              ; not 0: it may not
quits:      .res 1              ; how often its quit was called
hooked:     .res 1              ; how often its hooks were called
strays:     .res 1              ; and the shell's routine
save_y:     .res 1
left:       .res 2              ; the bytes the reading routine still gives
size:       .res 2              ; measure's
largest:    .res 2              ; what could be had after the first ending
drive:      .res 4              ; the requests the drive has (io_queue)
cut:        .res 1              ; not 0: LIBONE's reading is broken off
at_once:    .res 1              ; not 0: it does them at once
buffer:     .res 4
other_view: .res VIEW_SIZE

        .segment "DATA"

next:       jmp     $0000       ; where the test goes on, once idle

; Requests of no application: one with a reply, one as the kernel has to
; read files.
other:      REQUEST 8, 2, IO_READ, buffer, 4, other_view
kernels:    REQUEST 8, 2, IO_READ, buffer, 4, 0

        .segment "RODATA"

libone:     .incbin "libone_p.o65"
libone_end:
widgetone:  .incbin "widgetone.o65"
widgetone_end:

no_settings: .byte  "64S", 0
app_name:   .byte   "APP", 0
widgetone_name: .byte "WIDGETONE", 0
libone_name: .byte  "LIBONE", 0
question:   .byte   "?", 0
title:      .byte   " App ", 0
return_key: .byte   EV_KEY_DOWN, KEY_RETURN, 0, 0
a_command:  .byte   EV_COMMAND, CM_USER, 0, 0

; The application, copied into its block: its tag, its window's class, its
; window and its request.
image:
            .byte   $36, $34, API_VERSION, KIND_APPLICATION, 1
            .word   0, app_init, app_quits
            .byte   "APP", 0
I_WIDGETONE = * - image
            .byte   "WIDGETONE", 0, 0
I_LIBONE    = * - image
            .byte   "LIBONE", 0
I_CLASS     = * - image
            .word   app_draw, app_event, app_state
            .word   app_bounds, app_valid, app_shutdown
I_WINDOW    = * - image
            WINDOW  4, 3, 20, 8, title, WF_ALL
I_REQUEST   = * - image
            REQUEST 8, 2, IO_READ, buffer, 4, 0
I_HOOK      = * - image         ; it needs no address in itself
            inc     hooked
            rts
I_HOOK_2    = * - image
            inc     hooked
            rts
IMAGE_SIZE  = * - image
            .assert IMAGE_SIZE < 256, error, "it is copied with Y"

        .segment "CODE"

; Fails unless the byte at address is value.
.macro EXPECT address, value
        inc     check
        lda     address
        cmp     #<(value)
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless C is clear.
.macro EXPECT_CC
        inc     check
        bcc     :+
        jmp     fail
:
.endmacro

; Fails unless the library has so many users.
.macro EXPECT_USERS name, many
        lda     #<name
        ldx     #>name
        jsr     lib_users
        sta     save_y
        EXPECT  save_y, many
.endmacro

; Runs the event loop, on a new stack, until it is idle; the test goes on
; after this then, on the loop's stack.
.macro RUN
        .local  on
        ldy     #<on
        ldx     #>on
        jmp     run
on:
.endmacro

; Calls a routine that does not come back; goes on after this once idle.
.macro ONTO routine
        .local  on
        ldy     #<on
        sty     next + 1
        ldy     #>on
        sty     next + 2
        jsr     routine
        jmp     fail                    ; it came back
on:
.endmacro

; Ends the application by force, as RUN/STOP+RESTORE does; goes on after
; this once idle.
.macro BREAK
        .local  on
        inc     over
        ldy     #<on
        sty     next + 1
        ldy     #>on
        sty     next + 2
        ldy     #OWNER
        jmp     app_break
on:
.endmacro

; RUN/STOP+RESTORE, as an interrupt hands it on: that came at low,
; high, in the system's code (this test's) when that is not in the heap.
.macro KEYS_AT low, high
        lda     high
        pha
        lda     low
        pha
        php
        sec
        jmp     MAIN_NMI
.endmacro

; The same in the system's code: goes on after this when it is put off.
.macro KEYS
        .local  on
        KEYS_AT #<on, #>on
on:
.endmacro

; Checks that the end is asked for, and has not come.
.macro WAITS
        EXPECT  end_asked, OWNER
        EXPECT  nmi_asked, NMI_LATER
        inc     check
        lda     app_tag_hi
        bne     :+                      ; still there
        jmp     fail
:
.endmacro

; The test goes on at label once what follows has ended the application
; and the loop is idle.
.macro ENDS label
        inc     over
        lda     #<label
        sta     next + 1
        lda     #>label
        sta     next + 2
.endmacro

; Starts the application, and runs the loop until it is idle.
.macro START
        lda     #0
        sta     over
        sta     quits
        sta     hooked
        jsr     start_app
        EXPECT_CC
        EXPECT  hooked, 2
        RUN
.endmacro

; Hands the drive a request; it has it from then on.
.macro BEGIN request
        lda     #<request
        ldx     #>request
        jsr     begin_io
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0 + 1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1 + 1
        jsr     mem_init
        jsr     queue_flush

        ; The drive, and where the test goes on.
        lda     #<(take_request - 1)
        sta     io_lo
        lda     #>(take_request - 1)
        sta     io_hi
        lda     #<(next - 1)
        sta     idle_chain
        lda     #>(next - 1)
        sta     idle_chain + 1

        lda     #<no_settings
        ldx     #>no_settings
        jsr     settings_boot
        jsr     desk_setup
        jsr     desk_put
        jsr     hooks_forget            ; the list as at the start
        lda     #<strays_hook           ; one in no application's memory: stays
        ldx     #>strays_hook
        ldy     #HOOK_BOTH
        jsr     frame_hook
        lda     #<shell_command
        sta     r1
        lda     #>shell_command
        sta     r1 + 1
        lda     #0
        tax
        ldy     #SHELL
        jsr     desk_menus

        ; Asked to quit: its quit called once, nothing left. What can be
        ; had of the heap then is what must be there after each ending.
        START
        ldy     #OWNER
        jsr     app_quit
        RUN
        EXPECT  quits, 1
        jsr     measure
        lda     size
        sta     largest
        lda     size + 1
        sta     largest + 1
        jsr     nothing_left

        ; Its last window closed.
        START
        jsr     window_to_self
        lda     #CM_CLOSE
        jsr     post_command
        RUN
        EXPECT  quits, 1
        jsr     nothing_left

        ; A quit for an application that is not there does nothing.
        ldy     #OWNER + 2
        jsr     app_quit
        RUN
        jsr     nothing_left

        ; Asked to quit with a request at the drive: that goes too.
        START
        jsr     app_request
        jsr     begin_io
        ldy     #OWNER
        jsr     app_quit
        RUN
        jsr     nothing_left

        ; By force, the loop idle.
        START
        BREAK
        jsr     nothing_left

        ; With its quit asked for, but not come round.
        START
        ldy     #OWNER
        jsr     app_quit
        BREAK
        EXPECT  quits, 0
        jsr     nothing_left

        ; With an event in the queue: it was for it, not for who is next.
        START
        lda     #<a_command
        ldx     #>a_command
        jsr     queue_put
        BREAK
        EXPECT  strays, 0
        jsr     nothing_left

        ; With a request at the drive: it goes; one of no application
        ; stays, whichever came first.
        START
        BEGIN   other
        jsr     app_request
        jsr     begin_io
        BREAK
        jsr     only_other
        jsr     nothing_left
        START
        jsr     app_request
        jsr     begin_io
        BEGIN   other
        BREAK
        jsr     only_other
        jsr     nothing_left

        ; With a reply waiting for its window.
        START
        jsr     app_request
        jsr     io_reply
        BREAK
        jsr     nothing_left

        ; While do_io waits: for its request, and for the kernel's.
        START
        jsr     app_request
        ONTO    do_io
        BREAK
        jsr     nothing_left
        START
        lda     #<kernels
        ldx     #>kernels
        ONTO    do_io
        BREAK
        jsr     nothing_left

        ; Once do_io is done its request is as any other, and stays.
        START
        inc     at_once
        lda     #<kernels
        ldx     #>kernels
        jsr     do_io
        php
        inc     check
        plp
        beq     :+                      ; IO_OK
        jmp     fail
:       dec     at_once
        BEGIN   kernels
        BREAK
        EXPECT  drive, <kernels
        EXPECT  drive + 1, >kernels
        lda     #0
        sta     drive + 1
        jsr     nothing_left

        ; One request cancelled (io_cancel): it leaves the drive, be it
        ; the last, the first or the only one there, and the others stay
        ; in their order.
        START
        BEGIN   other
        jsr     app_request
        jsr     begin_io
        BEGIN   kernels
        jsr     app_request             ; the one in the middle
        jsr     io_cancel
        EXPECT  drive, <other
        EXPECT  drive + 1, >other
        EXPECT  drive + 2, <kernels
        EXPECT  drive + 3, >kernels
        EXPECT  other + RQ_NEXT, <kernels
        EXPECT  other + RQ_NEXT + 1, >kernels
        EXPECT  kernels + RQ_NEXT + 1, 0
        lda     #<other                 ; the first
        ldx     #>other
        jsr     io_cancel
        EXPECT  drive, <kernels
        EXPECT  drive + 1, >kernels
        EXPECT  drive + 2, <kernels
        EXPECT  drive + 3, >kernels
        jsr     app_request             ; one that is not there: nothing
        jsr     io_cancel
        EXPECT  drive, <kernels
        EXPECT  drive + 1, >kernels
        lda     #<kernels               ; the only one
        ldx     #>kernels
        jsr     io_cancel
        EXPECT  drive + 1, 0

        ; Whatever Y holds, the one request alone goes: the application's
        ; stays when another is cancelled.
        jsr     app_request
        jsr     begin_io
        BEGIN   other
        lda     #<other
        ldx     #>other
        ldy     #OWNER
        jsr     io_cancel
        jsr     app_request
        inc     check
        cmp     drive
        beq     :+
        jmp     fail
:       inc     check
        cpx     drive + 1
        beq     :+
        jmp     fail
:       inc     check
        cpx     drive + 3
        beq     :+
        jmp     fail
:       jsr     io_cancel
        EXPECT  drive + 1, 0

        ; One that is done but not told of is told of no more; another's
        ; reply still comes.
        jsr     app_request
        jsr     io_reply
        lda     #<other
        ldx     #>other
        jsr     io_reply
        jsr     app_request
        jsr     io_cancel
        jsr     io_take_reply
        inc     check
        bcs     :+
        jmp     fail
:       inc     check
        cmp     #<other
        beq     :+
        jmp     fail
:       inc     check
        cpx     #>other
        beq     :+
        jmp     fail
:       jsr     io_take_reply
        EXPECT_CC

        ; With no request, all of an owner's go: at the drive and done;
        ; those of no application stay.
        BEGIN   kernels
        jsr     app_request
        jsr     begin_io
        BEGIN   other
        ldx     #0
        ldy     #OWNER
        jsr     io_cancel
        EXPECT  drive, <kernels
        EXPECT  drive + 1, >kernels
        EXPECT  drive + 2, <other
        EXPECT  drive + 3, >other
        EXPECT  kernels + RQ_NEXT, <other
        EXPECT  kernels + RQ_NEXT + 1, >other
        jsr     app_request
        jsr     io_reply
        ldx     #0
        ldy     #OWNER
        jsr     io_cancel
        jsr     io_take_reply
        EXPECT_CC
        lda     #<kernels
        ldx     #>kernels
        jsr     io_cancel

        ; After a request was cancelled do_io waits as before. The one
        ; cancelled last is as any other when it is handed over again: it
        ; stays when the application ends, with nothing of that left.
        inc     at_once
        lda     #<kernels
        ldx     #>kernels
        jsr     do_io
        php
        inc     check
        plp
        beq     :+                      ; IO_OK
        jmp     fail
:       dec     at_once
        lda     #<other
        ldx     #>other
        jsr     io_cancel
        EXPECT  drive + 1, 0
        BEGIN   other
        BREAK
        jsr     only_other
        jsr     nothing_left

        ; With a dialog open.
        START
        lda     #<question
        sta     r1
        lda     #>question
        sta     r1 + 1
        lda     #MB_OK
        ONTO    message_box
        BREAK
        jsr     nothing_left

        ; While the next one is being loaded: what that has goes too.
        START
        lda     #200
        ldx     #0
        ldy     #OWNER + 1
        jsr     mem_new_block
        BREAK
        jsr     nothing_left

        ; While a library is read that a widget needs: the widget is not
        ; refused afterwards.
        inc     cut
        ONTO    start_app
        inc     check
        lda     cut
        beq     :+
        jmp     fail
:       BREAK                           ; its slot has no application yet
        jsr     nothing_left
        START
        BREAK
        jsr     nothing_left

        ; Libraries it took while it ran: one its tag names is no use more,
        ; LIBONE is one beside WIDGETONE's; each given back at its end, by
        ; force and not.
        START
        jsr     take_both
        EXPECT_USERS widgetone_name, 1
        EXPECT_USERS libone_name, 2
        BREAK
        EXPECT_USERS widgetone_name, 0
        EXPECT_USERS libone_name, 0
        jsr     nothing_left
        START
        jsr     take_both
        ldy     #OWNER
        jsr     app_quit
        RUN
        EXPECT_USERS libone_name, 0
        jsr     nothing_left

        ; The one its tag names given back early, twice, with another user
        ; (the system's): that one's use stays, at its end too.
        START
        lda     #<widgetone_name
        ldx     #>widgetone_name
        jsr     lib_use
        EXPECT_CC
        EXPECT_USERS widgetone_name, 2
        lda     #I_WIDGETONE
        jsr     in_app
        jsr     lib_release
        EXPECT_USERS widgetone_name, 1
        lda     #I_WIDGETONE
        jsr     in_app
        jsr     lib_release
        EXPECT_USERS widgetone_name, 1
        BREAK
        EXPECT_USERS widgetone_name, 1
        lda     #<widgetone_name
        ldx     #>widgetone_name
        jsr     lib_release
        EXPECT_USERS widgetone_name, 0
        jsr     nothing_left

        ; RUN/STOP+RESTORE in its own code: at once.
        START
        jsr     sound_follow            ; as the loop would: it is active
        ENDS    @at_once
        KEYS_AT app, {app + 1}
@at_once:
        jsr     nothing_left

        ; With none active, nothing is asked for.
        KEYS
        EXPECT  end_asked, 0
        jsr     sound_follow
        KEYS
        EXPECT  end_asked, 0

        ; The keys in its frame hook, with interrupts off, while it is not
        ; the active one: nothing when the hook does well (it goes on), its
        ; end when it hangs: the next raster interrupt waits.
        START
        lda     #0
        sta     heard
        sta     hooked
        sta     VIC_IRQ
        lda     #>(@well - 1)
        pha
        lda     #<(@well - 1)
        pha
        jmp     keys_in_hook
@well:
        EXPECT  hooked, 1
        EXPECT  end_asked, 0
        inc     check
        lda     app_tag_hi
        bne     :+                      ; still there
        jmp     fail
:        inc     VIC_IRQ
        ENDS    @hung
        jmp     keys_in_hook
@hung:
        jsr     nothing_left

        ; The same in the system's code: not its doing.
        START
        lda     #0
        sta     heard
        lda     #>@system
        pha
        lda     #<@system
        pha
        sei
        php
        sec
        jmp     MAIN_NMI
@system:
        lda     #0
        sta     VIC_IRQ
        cli
        inc     check
        lda     app_tag_hi
        bne     :+
        jmp     fail
:       BREAK
        jsr     nothing_left

        ; In the system's: later. An interrupt there again changes nothing;
        ; one in its code ends it.
        START
        jsr     sound_follow
        KEYS
        WAITS
        lda     #>@still
        pha
        lda     #<@still
        pha
        php
        jmp     nmi_again
@still:
        WAITS
        ENDS    @interrupt
        lda     app + 1
        pha
        lda     app
        pha
        php
        jmp     nmi_again
@interrupt:
        jsr     nothing_left

        ; do_io coming back: to the system's code it gives what it gives
        ; and nothing ends; to the application's, that ends.
        START
        jsr     sound_follow
        KEYS
        inc     at_once
        lda     #>(@back - 1)
        pha
        lda     #<(@back - 1)
        pha
        lda     #<kernels
        ldx     #>kernels
        jmp     do_io
        .byte   $FF                     ; sim65 stops at it: not a byte too low
@back:
        php
        inc     check
        plp
        beq     :+                      ; IO_OK
        jmp     fail
:       WAITS
        ENDS    @did_io
        lda     app + 1                 ; called from its first bytes
        pha
        lda     app
        pha
        lda     #<kernels
        ldx     #>kernels
        jmp     do_io
@did_io:
        dec     at_once
        jsr     nothing_left

        ; The event loop called.
        START
        jsr     sound_follow
        KEYS
        ENDS    @loop
        ldx     #$FF
        txs
        jmp     desk_run
@loop:
        jsr     nothing_left

        ; The keys once more: RESTORE bouncing is nothing, later it ends.
        START
        jsr     sound_follow
        KEYS
        lda     ticks
        clc
        adc     #14
        sta     ticks
        KEYS
        EXPECT  end_asked, OWNER
        inc     ticks
        ENDS    @twice
        KEYS_AT #<@put_off, #>@put_off
@put_off:
        jmp     fail                    ; put off once more
@twice:
        jsr     nothing_left

        ; Ended by the system: a message box says why once it is gone, and
        ; RETURN closes that.
        START
        inc     over
        lda     #STOP_NO_ROOM
        ldy     #OWNER
        sty     save_y
        ldy     #<@box
        sty     next + 1
        ldy     #>@box
        sty     next + 2
        ldy     save_y
        jmp     app_stop
@box:
        EXPECT  app_tag_hi, 0
        lda     #<@closed
        sta     next + 1
        lda     #>@closed
        sta     next + 2
        lda     #<return_key
        ldx     #>return_key
        jmp     queue_put               ; and back to the box
@closed:
        jsr     nothing_left

        ; And it starts as before.
        START
        ldy     #OWNER
        jsr     app_quit
        RUN
        EXPECT  quits, 1
        jsr     nothing_left

        lda     #0
        tax
        jmp     _exit

fail:
        lda     check                   ; a byte: the number's low 8 bits
        bne     :+
        lda     #255                    ; never 0, which is a pass
:       ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Starts the application, as app_start.
; ------------------------------------------------------------------------
start_app:
        lda     #<app_name
        ldx     #>app_name
        ldy     #8
        jmp     app_start

; ------------------------------------------------------------------------
; RUN's: goes on at Y (low byte) and X once the loop is idle.
; ------------------------------------------------------------------------
run:
        sty     next + 1
        stx     next + 2
        ldx     #$FF
        txs
        jmp     desk_run

; ------------------------------------------------------------------------
; Checks that nothing of the application is left: called when it may not
; be, its slot, timer, cursor, an event put back, a request, a reply, a
; view beside the desktop's background, memory (its libraries' users too,
; as one in use would stay).
; ------------------------------------------------------------------------
nothing_left:
        EXPECT  hook_count, 2
        EXPECT  hook_lo + 1, <strays_hook
        EXPECT  hook_hi + 1, >strays_hook
        lda     #0
        sta     hooked
        jsr     hooks_run
        EXPECT  hooked, 0
        EXPECT  calls, 0
        EXPECT  app_tag_hi, 0
        EXPECT  every, 0
        EXPECT  cursor_view + 1, 0
        EXPECT  pending, 0
        EXPECT  drive + 1, 0
        EXPECT  end_asked, 0
        jsr     io_take_reply
        EXPECT_CC
        lda     the_desktop
        sta     p
        lda     the_desktop + 1
        sta     p + 1
        ldy     #G_CURRENT + 1
        EXPECT  {(p),y}, 0
        ldy     #G_FIRST
        lda     (p),y
        tax
        iny
        lda     (p),y
        sta     p + 1
        stx     p
        ldy     #V_NEXT + 1
        EXPECT  {(p),y}, 0
        jsr     measure
        inc     check
        lda     size
        cmp     largest
        bne     @less
        lda     size + 1
        cmp     largest + 1
        bne     @less
        rts
@less:
        jmp     fail

; ------------------------------------------------------------------------
; Checks that other is the one request at the drive, and takes it out.
; ------------------------------------------------------------------------
only_other:
        EXPECT  drive, <other
        EXPECT  drive + 1, >other
        EXPECT  drive + 2, <other
        EXPECT  drive + 3, >other
        EXPECT  other + RQ_NEXT + 1, 0
        lda     #0
        sta     drive + 1
        rts

; ------------------------------------------------------------------------
; Finds the largest block to be had, unused libraries thrown away for it,
; in steps of 16 bytes: size.
; ------------------------------------------------------------------------
measure:
        lda     #<(TEST_END - TEST_HEAP)
        sta     size
        lda     #>(TEST_END - TEST_HEAP)
        sta     size + 1
@try:
        lda     size
        sec
        sbc     #16
        sta     size
        bcs     @new
        dec     size + 1
@new:
        lda     size
        ldx     size + 1
        ldy     #OWNER_MAIN
        jsr     mem_new_block
        bcs     @try
        jmp     mem_dispose_block

; ------------------------------------------------------------------------
; Gives the application's window as self, and its request in A/X.
; ------------------------------------------------------------------------
window_to_self:
        lda     app
        clc
        adc     #I_WINDOW
        sta     self
        lda     app + 1
        adc     #0
        sta     self + 1
        rts
app_request:
        lda     app + 1
        tax
        lda     app
        clc
        adc     #I_REQUEST
        bcc     @done
        inx
@done:
        rts

; ------------------------------------------------------------------------
; The drive's extension: keeps a request, or does it at once; drops those
; of an application that ends (X 0).
; ------------------------------------------------------------------------
take_request:
        ldy     #<drive
        sty     r1
        ldy     #>drive
        sty     r1 + 1
        cpx     #0
        beq     @drop
        ldy     at_once
        bne     @reply
        jmp     io_queue
@drop:
        jmp     io_drop
@reply:
        jmp     io_reply

; ------------------------------------------------------------------------
; The application's routines. All but its init and quit are its window's,
; and none is called when it may not be (over).
; ------------------------------------------------------------------------
app_init:
        jsr     window_to_self
        jsr     window_init
        lda     #100
        ldx     #0
        ldy     #OWNER
        jsr     mem_new_handle
        lda     self
        ldx     self + 1
        ldy     #50
        jsr     timer_set
        jsr     cursor_start
        lda     #I_HOOK
        ldy     #HOOK_FRAME
        jsr     app_hook
        lda     #I_HOOK_2
        ldy     #HOOK_BOTH
        jsr     app_hook
        lda     #0
        jsr     hooks_run
        lda     self
        ldx     self + 1
        ldy     #OWNER
        jmp     open_window

app_quits:
        inc     quits
        rts

; Puts in the hook at the application's byte A, in the rounds Y.
app_hook:
        jsr     in_app
        jmp     frame_hook

; Gives the address of the application's byte A in A/X.
in_app:
        ldx     app + 1
        clc
        adc     app
        bcc     :+
        inx
:       rts

; The application takes the library its tag names, and LIBONE twice.
take_both:
        lda     #I_WIDGETONE
        jsr     @take
        lda     #I_LIBONE
        jsr     @take
        lda     #I_LIBONE
@take:
        jsr     in_app
        jsr     lib_use
        EXPECT_CC
        rts

; RUN/STOP+RESTORE at the start of its hook, interrupts off.
keys_in_hook:
        lda     #I_HOOK
        jsr     in_app
        tay
        txa
        pha
        tya
        pha
        sei
        php
        sec
        jmp     MAIN_NMI

strays_hook:
        rts

; The shell's, for commands no window took.
shell_command:
        inc     strays
        rts

app_draw:
        jsr     note
        jmp     view_draw
app_event:
        jsr     note
        jmp     window_handle_event
app_state:
        jsr     note
        jmp     window_set_state
app_bounds:
        jsr     note
        jmp     group_change_bounds
app_valid:
        jsr     note
        jmp     group_valid
app_shutdown:
        jsr     note
        jsr     cursor_stop
        jmp     view_shutdown

; Counts a call when there should be none. Keeps A, X and Y.
note:
        pha
        lda     over
        beq     @done
        inc     calls
@done:
        pla
        rts

; ------------------------------------------------------------------------
; The stub of file.s's load_file: the application, or one of the libraries
; with the o65 loader.
;
; @param r1  its name
; @param A   the kind it must be
; @param Y   the owner of its memory
; @return C  set when it could not be read; else A/X its text
; ------------------------------------------------------------------------
load_file:
        sta     o65_want
        sty     save_y
        ldy     #0
        lda     (r1),y
        cmp     #'A'
        beq     @application
        ldx     #0
        cmp     #'W'
        beq     @library
        lda     cut
        beq     @libone
        dec     cut
        jmp     desk_run                ; ended here, on to where ONTO says
@libone:
        ldx     #4
@library:
        lda     files,x
        sta     src
        lda     files + 1,x
        sta     src + 1
        lda     files + 2,x
        sta     left
        lda     files + 3,x
        sta     left + 1
        lda     #<next_byte
        ldx     #>next_byte
        ldy     save_y
        jsr     o65_load
        lda     #WANT_ANY               ; keeps C
        sta     o65_want
        rts

@application:
        lda     #IMAGE_SIZE
        ldx     #0
        ldy     save_y
        jsr     mem_new_block
        bcs     @done
        sta     app
        stx     app + 1
        ldy     #IMAGE_SIZE
@byte:
        dey
        lda     image,y
        sta     (app),y
        tya
        bne     @byte

        ; Its window's class, and the window its request replies to.
        lda     #I_CLASS
        ldy     #I_WINDOW + V_CLASS
        jsr     @address
        lda     #I_WINDOW
        ldy     #I_REQUEST + RQ_REPLY
        jsr     @address
        lda     app
        ldx     app + 1
        clc
@done:
        rts

; Stores the address of the application's byte A at its byte Y.
@address:
        clc
        adc     app
        sta     (app),y
        iny
        lda     app + 1
        adc     #0
        sta     (app),y
        rts

load_segment:
        sec
        rts
seg_table:
        .res    1
seg_table_hi:
        .res    1

; The reading routine: the next byte at src; C set after the last.
next_byte:
        lda     left
        ora     left + 1
        sec
        beq     @end
        sty     save_y
        ldy     #0
        lda     (src),y
        pha
        inc     src
        bne     @count
        inc     src + 1
@count:
        lda     left
        bne     @low
        dec     left + 1
@low:
        dec     left
        ldy     save_y
        pla
        clc
@end:
        rts

        .segment "RODATA"

files:      .word   widgetone, widgetone_end - widgetone
            .word   libone, libone_end - libone
