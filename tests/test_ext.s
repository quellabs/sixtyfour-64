; Test of the extensions (src/io/ext.s) with the real 1351.KXT and JOY.KXT,
; under sim65, where the chips' registers are plain memory the test sets:
; loading them, the higher version kept, starting by priority, the
; interrupt's list, and the pointer they move. Then storage extensions
; from tests/files taking drives in their starts (device_take), by their
; messages (device_message) and priority, and requests routed to them
; (src/io/io.s).
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../tests/clear_zp ext frame o65 decrunch memory kext devices keyboard events zp io dos program view group draw rect math dirty shared deskzp ../tests/overlay

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "hw.inc"
        .include "event.inc"
        .include "request.inc"
        .include "commands.inc"

        .export _main, pointer_set
        .export timer_deliver, sound_follow ; none here
        .export end_asked, app_break
        .export take_event              ; the pointer's: none here
        .import queue_get
        .import _exit, clear_zp
        .import o65_icons, o65_no_icons
        .import o65_load, ext_add, ext_start_all, hooks_run
        .import ext_count, ext_tag, hook_lo, hook_hi, ext_idle, device_ext, drive_message
        .import begin_io, do_io, io_deliver
        .import mem_init, mem_largest
        .import devices_init, input_frame, input_read
        .importzp r0, r1, event, self

TEST_HEAP = $8003
TEST_END  = TEST_HEAP + 4096
MOUSE_THERE = $40               ; a paddle reading: a 1351 is there
WORKED      = $0340             ; the test storage extensions' idle counts
DISK1541_SLOT = 2               ; slots, in the order they are added
ANYDISK_SLOT  = 3
DISK1581_SLOT = 4

        .segment "ZEROPAGE"

src:    .res 2                  ; the reading routine's place in the file
p:      .res 2

        .segment "DATA"

request:    REQUEST 0, 0, IO_READ, 0, 0, 0
fake_view:  .word fake_class
            .res 18                     ; the rest of a view (VIEW_SIZE 20)

        .segment "BSS"

check:  .res 1
got_y:  .res 1                  ; move_checks'
left:   .res 2
save_y: .res 1
free:   .res 2
icon:   .res 80                 ; room for an icon (none is in the files)
got_type:    .res 1             ; what the fake view was sent
got_command: .res 1
got_info:    .res 2

        .segment "RODATA"

joy:    .incbin "joy.kxt"
joy_end:
mouse:  .incbin "1351.kxt"
mouse_end:
oldjoy: .incbin "oldjoy.o65"
oldjoy_end:
sample: .incbin "sample.o65"
sample_end:
disk1541: .incbin "disk1541.o65"
disk1541_end:
anydisk: .incbin "anydisk.o65"
anydisk_end:
disk1581: .incbin "disk1581.o65"
disk1581_end:
pretable: .incbin "pretable.o65"
pretable_end:
absent: .incbin "absent.o65"
absent_end:
needy:  .incbin "needy.o65"
needy_end:
lender: .incbin "lender.o65"
lender_end:

; What the drives said at start: 8 and 9 are 1541s, 10 a 1571, the rest
; did not answer.
message_1541:   .byte "73,CBM DOS V2.6 1541,00,00", 0
message_1571:   .byte "73,CBM DOS V3.0 1571,00,00", 0
messages:       .word message_1541, message_1541, message_1571, 0
                .word 0, 0, 0, 0

; A view to reply to, whose handle_event keeps what it is sent.
fake_class:     .word 0, fake_handle_event, 0, 0, 0, 0

; The jump table's routines, in its order, for make_jump_table: those up
; to io_reply and the devices', which the test's programs call; 0 for the
; rest (views, windows, dialogs), which would need the whole system
; linked.
_jt_rest .set 0
.macro J name
    .if _jt_rest && !(.xmatch(name, device_take) || .xmatch(name, device_message))
        .word   0
    .else
        .import name
        .word   name
    .endif
    .if .xmatch(name, io_reply)
        _jt_rest .set 1
    .endif
.endmacro
routines:
        .include "kernel.inc"
routines_end:

        .segment "CODE"

; Fails unless A is the value.
.macro EXPECT_A value
        inc     check
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless A (low) and X (high) are the value of a variable.
.macro EXPECT_AX_VAR var
        inc     check
        cmp     var
        beq     :+
        jmp     fail
:       cpx     var + 1
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless C is clear (or set).
.macro EXPECT_CC
        inc     check
        bcc     :+
        jmp     fail
:
.endmacro
.macro EXPECT_CS
        inc     check
        bcs     :+
        jmp     fail
:
.endmacro

; Loads a file held from first to last and adds it to the extensions.
.macro ADD first, last
        lda     #<first
        sta     src
        lda     #>first
        sta     src + 1
        lda     #<(last - first)
        sta     left
        lda     #>(last - first)
        sta     left + 1
        lda     #<next_byte
        ldx     #>next_byte
        ldy     #OWNER_SYSTEM
        jsr     o65_load
        bcs     :+
        jsr     ext_add
:
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0 (X = 0)
; ------------------------------------------------------------------------
_main:
        jsr     clear_zp
        lda     #0
        sta     check
        jsr     make_jump_table
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0+1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1+1
        jsr     mem_init
        jsr     devices_init
        lda     #MOUSE_THERE
        sta     SID_POT_X
        sta     SID_POT_Y

        jsr     version_checks
        jsr     add_storage
        jsr     start_checks
        jsr     move_checks
        jsr     plug_checks
        jsr     drive_checks
        jsr     request_checks
        jsr     reply_checks
        jsr     need_checks

        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; Loading: of two JOYs the higher version stays, whichever came first; a
; program is refused.
; ------------------------------------------------------------------------
version_checks:
        ; 1-3: the old JOY, then the real one in its place.
        ADD     oldjoy, oldjoy_end
        ADD     joy, joy_end
        EXPECT_CC
        lda     ext_count
        EXPECT_A 1
        jsr     slot0_version
        EXPECT_A 1

        ; 4-7: the old one again: kept out, and nothing of it kept.
        jsr     mem_largest
        sta     free
        stx     free + 1
        ADD     oldjoy, oldjoy_end
        EXPECT_CC
        lda     ext_count
        EXPECT_A 1
        jsr     slot0_version
        EXPECT_A 1
        jsr     mem_largest
        EXPECT_AX_VAR free

        ; 8-11: one whose probe finds no hardware is refused, and nothing
        ; of it kept.
        jsr     mem_largest
        sta     free
        stx     free + 1
        ADD     absent, absent_end
        EXPECT_CS
        EXPECT_A LOAD_NOT_THERE
        lda     ext_count
        EXPECT_A 1
        jsr     mem_largest
        EXPECT_AX_VAR free

        ; 12-14: the 1351 (no probe) joins; a program does not.
        ADD     mouse, mouse_end
        lda     ext_count
        EXPECT_A 2
        ADD     sample, sample_end
        EXPECT_CS
        EXPECT_A LOAD_NOT_EXTENSION

        ; 15-17: nor one built before TAG_TABLE.
        ADD     pretable, pretable_end
        EXPECT_CS
        EXPECT_A O65_TOO_OLD
        lda     ext_count
        EXPECT_A 2
        rts

; ------------------------------------------------------------------------
; Starting: both are there (the paddle lines read a mouse), the 1351
; first in the interrupt's list, as its priority is higher.
; ------------------------------------------------------------------------
start_checks:
        jsr     ext_start_all

        ; 18: the 1351's interrupt routine first.
        ldx     #2
        jsr     interrupt_of
        inc     check
        lda     hook_lo
        cmp     p
        bne     @fail
        lda     hook_hi
        cmp     p + 1
        bne     @fail

        ; 19: then JOY's.
        ldx     #0
        jsr     interrupt_of
        inc     check
        lda     hook_lo + 1
        cmp     p
        bne     @fail
        lda     hook_hi + 1
        cmp     p + 1
        bne     @fail
        rts
@fail:
        jmp     fail

; ------------------------------------------------------------------------
; The devices' state (devices.s) moved by both: the mouse's readings, the
; stick's lines; and the fire button as the left button.
; ------------------------------------------------------------------------
move_checks:
        lda     #1                      ; the first reading is where the mouse
        jsr     hooks_run               ; starts from
        jsr     input_read              ; nothing from before

        ; 20: the mouse's X reading up by 4 steps of 2: 2 pixels right
        ; (the stick not pushed: the 1351's start left port A at $7F).
        lda     #MOUSE_THERE + 4
        sta     SID_POT_X
        lda     #1
        jsr     hooks_run
        jsr     input_read
        EXPECT_A 2

        ; 21: the stick right: a pixel.
        lda     #%01110111
        sta     CIA1_PRA
        lda     #1
        jsr     hooks_run
        jsr     input_read
        EXPECT_A 1

        ; 22-23: up and left.
        lda     #%01111010
        sta     CIA1_PRA
        lda     #1
        jsr     hooks_run
        jsr     input_read
        sty     got_y
        EXPECT_A $FF
        lda     got_y
        EXPECT_A $FF

        ; 24: fire, in the frame's round: the left button held.
        lda     #%01101111
        sta     CIA1_PRA
        lda     #0
        jsr     hooks_run
        jsr     input_frame
        jsr     input_read
        txa
        EXPECT_A BUTTON_LEFT
        rts

; ------------------------------------------------------------------------
; The mouse pulled out and plugged in again: the pointer left alone while
; there is none, and not jumping when it comes back.
; ------------------------------------------------------------------------
plug_checks:
        lda     #%01111111              ; the stick let go
        sta     CIA1_PRA
        jsr     input_read

        ; 25: nothing on the paddle lines: no movement.
        lda     #$FF
        sta     SID_POT_X
        sta     SID_POT_Y
        lda     #1
        jsr     hooks_run
        jsr     input_read
        EXPECT_A 0

        ; 26: plugged in somewhere else: still none, it starts there.
        lda     #MOUSE_THERE + 30
        sta     SID_POT_X
        lda     #MOUSE_THERE
        sta     SID_POT_Y
        lda     #1
        jsr     hooks_run
        jsr     input_read
        EXPECT_A 0

        ; 27: moved 4 steps of 2 from there: 2 pixels right.
        lda     #MOUSE_THERE + 34
        sta     SID_POT_X
        lda     #1
        jsr     hooks_run
        jsr     input_read
        EXPECT_A 2
        rts

; ------------------------------------------------------------------------
; Adds the test storage extensions, and the drives' messages.
; ------------------------------------------------------------------------
add_storage:
        ADD     disk1541, disk1541_end
        ADD     anydisk, anydisk_end
        ADD     disk1581, disk1581_end
        ldx     #15
@message:
        lda     messages,x
        sta     drive_message,x
        dex
        bpl     @message
        lda     #0
        sta     WORKED
        sta     WORKED + 1
        sta     WORKED + 2
        rts

; ------------------------------------------------------------------------
; Devices: each drive taken by the first storage extension, by priority,
; that wanted it; one that took none was given back, and only those that
; took one do idle work.
; ------------------------------------------------------------------------
drive_checks:
        ; 28-31: 8 a 1541's; 9 refused by it, so any drive's; 10 any
        ; drive's; 11 none (it did not answer).
        lda     device_ext
        EXPECT_A DISK1541_SLOT
        lda     device_ext + 1
        EXPECT_A ANYDISK_SLOT
        lda     device_ext + 2
        EXPECT_A ANYDISK_SLOT
        lda     device_ext + 3
        EXPECT_A $FF

        ; 32: the 1581's given back.
        lda     ext_tag + DISK1581_SLOT * 2
        ora     ext_tag + DISK1581_SLOT * 2 + 1
        EXPECT_A 0

        ; 33-35: the idle routines of those taken.
        jsr     ext_idle
        lda     WORKED
        EXPECT_A 1
        lda     WORKED + 1
        EXPECT_A 1
        lda     WORKED + 2
        EXPECT_A 0
        rts

; ------------------------------------------------------------------------
; Requests: to the extension of their device, or IO_NO_DEVICE.
; ------------------------------------------------------------------------
request_checks:
        ; 36-37: drive 8's to DISK1541.
        lda     #8
        jsr     do_request
        EXPECT_A IO_OK
        lda     request + RQ_ACTUAL
        EXPECT_A $41

        ; 38-39: drive 9's to ANYDISK.
        lda     #9
        jsr     do_request
        EXPECT_A IO_OK
        lda     request + RQ_ACTUAL
        EXPECT_A $42

        ; 40-42: drive 11 has none, nor has device 3; done all the same.
        lda     #11
        jsr     do_request
        EXPECT_A IO_NO_DEVICE
        lda     request + RQ_DONE
        EXPECT_A 1
        lda     #3
        jsr     do_request
        EXPECT_A IO_NO_DEVICE
        rts

; ------------------------------------------------------------------------
; Replies: a request naming a view is delivered to it as CM_IO_DONE, once.
; ------------------------------------------------------------------------
reply_checks:
        ; 43: none waiting.
        jsr     io_deliver
        EXPECT_CC

        ; 44-48: begin_io to drive 10 for the fake view: delivered once.
        lda     #<fake_view
        sta     request + RQ_REPLY
        lda     #>fake_view
        sta     request + RQ_REPLY + 1
        lda     #10
        sta     request + RQ_DEVICE
        lda     #<request
        ldx     #>request
        jsr     begin_io
        jsr     io_deliver
        EXPECT_CS
        lda     got_type
        EXPECT_A EV_BROADCAST
        lda     got_command
        EXPECT_A CM_IO_DONE
        lda     got_info
        ldx     got_info + 1
        inc     check
        cmp     #<request
        bne     @fail
        cpx     #>request
        bne     @fail
        jsr     io_deliver
        EXPECT_CC
        rts
@fail:
        jmp     fail

; ------------------------------------------------------------------------
; While the system starts, an extension is refused, with nothing of it
; kept, until one of the kind it needs is there.
; ------------------------------------------------------------------------
need_checks:
        lda     #<icon
        ldx     #>icon
        jsr     o65_icons
        jsr     mem_largest
        sta     free
        stx     free + 1

        ; 49-52: no memory KEXT; given up in the header, before its text.
        ADD     needy, needy_end
        EXPECT_CS
        EXPECT_A LOAD_NOT_MET
        lda     left + 1                ; bytes left unread
        ora     left
        bne     @unread
        jmp     fail
@unread:
        jsr     mem_largest
        EXPECT_AX_VAR free
        lda     ext_count
        EXPECT_A 5

        ; 53-55: with one it is taken.
        ADD     lender, lender_end
        EXPECT_CC
        ADD     needy, needy_end
        EXPECT_CC
        lda     ext_count
        EXPECT_A 7
        jmp     o65_no_icons

; ------------------------------------------------------------------------
; Sends request to a device and waits for it, with no view to reply to.
;
; @param A  the device
; @return A  its RQ_ERROR
; ------------------------------------------------------------------------
do_request:
        sta     request + RQ_DEVICE
        lda     #0
        sta     request + RQ_REPLY
        sta     request + RQ_REPLY + 1
        lda     #<request
        ldx     #>request
        jmp     do_io

; ------------------------------------------------------------------------
; The fake view's handle_event: keeps the event.
; ------------------------------------------------------------------------
fake_handle_event:
        lda     event + EVENT_TYPE
        sta     got_type
        lda     event + EVENT_COMMAND
        sta     got_command
        lda     event + EVENT_INFO
        sta     got_info
        lda     event + EVENT_INFO + 1
        sta     got_info + 1
        rts

; ------------------------------------------------------------------------
; The version of the extension in slot 0.
;
; @return A  its version
; ------------------------------------------------------------------------
slot0_version:
        lda     ext_tag
        sta     p
        lda     ext_tag + 1
        sta     p + 1
        ldy     #TAG_VERSION
        lda     (p),y
        rts

; ------------------------------------------------------------------------
; Points p at the interrupt routine of an extension.
;
; @param X  its slot, times 2
; ------------------------------------------------------------------------
interrupt_of:
        lda     ext_tag,x
        sta     r0
        lda     ext_tag + 1,x
        sta     r0+1
        ldy     #TAG_INTERRUPT
        lda     (r0),y
        sta     p
        iny
        lda     (r0),y
        sta     p + 1
        rts

; ------------------------------------------------------------------------
; Puts the jump table at $0400, as the system has it: a JMP to each
; routine.
; ------------------------------------------------------------------------
make_jump_table:
        ldx     #0
        ldy     #0
@entry:
        lda     #$4C                    ; JMP
        sta     $0400,y
        lda     routines,x
        sta     $0401,y
        lda     routines + 1,x
        sta     $0402,y
        iny
        iny
        iny
        inx
        inx
        cpx     #routines_end - routines
        bne     @entry
        rts

; ------------------------------------------------------------------------
; The loader's reading routine: the next byte at src, left counting down.
;
; @return A  the byte; C set when there is none. Keeps X and Y.
; ------------------------------------------------------------------------
next_byte:
        lda     left
        ora     left + 1
        bne     @byte
        sec
        rts
@byte:
        lda     left
        bne     @low
        dec     left + 1
@low:
        dec     left
        sty     save_y
        ldy     #0
        lda     (src),y
        inc     src
        bne     @done
        inc     src + 1
@done:
        ldy     save_y
        clc
        rts

; ------------------------------------------------------------------------
; Ends the program with the failed check's number.
; ------------------------------------------------------------------------
fail:
        lda     check
        ldx     #0
        jmp     _exit

        .segment "CODE"

; ------------------------------------------------------------------------
; The desktop's pointer_set (src/desk/pointer.s), which modal views call:
; there is no pointer here.
;
; @param A  a POINTER_ shape
; ------------------------------------------------------------------------
pointer_set:
        rts

timer_deliver:
sound_follow:
app_break:
        rts

; The pointer's take_event (src/desk/pointer.s): with no pointer, the
; queue's event as it is.
take_event:
        jmp     queue_get

end_asked:
        .byte   0
