; Applications (docs/plan.md, "Applications", "Step 7e"): starting them
; from disk, their windows, the system menu's list of them, quitting them,
; and RUN/STOP+RESTORE.
;
; An application is a USR file whose tag says KIND_APPLICATION. app_start
; reads it from the drive through requests, into memory of an owner of
; its own (OWNER_FIRST_APP and on), and calls its init with that owner in
; A: it makes its windows and puts them on the desktop with open_window,
; which marks each with the owner (W_OWNER).
;
; An application ends when it is quit (the system menu's Quit, for the
; active window's; or app_quit, its own File menu's), after each of its
; windows agreed (valid with CM_QUIT); and when its last window closed.
; Either way the ending waits for its command to come round (CM_APP_QUIT,
; CM_APP_ENDED), so that none of its code is running or on the stack when
; it goes: its quit is called, its windows are taken off the desktop and
; its memory is given back, all of it, by owner.
;
; RUN/STOP+RESTORE (the NMI) ends the active window's application at
; once, without asking it: for one that hangs. The stack is started
; again, modal dialogs are taken off, the application ended, the screen
; drawn again, and the program's event loop goes on (desk_run).

        .include "event.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "commands.inc"
        .include "controls.inc"
        .include "request.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "hw.inc"

        .export app_start, open_window, app_quit, app_handle_event
        .export app_window_closed, app_nmi, app_brk, load_file, desk_menus
        .export app_load, app_run, start_load, app_open

        .importzp r0, r1, r2, r3, self, target, event, vector
        .import o65_load, o65_want, o65_text
        .import do_io, mem_dispose_owner, message_box, insert, remove
        .import select, set_state_of, draw_view, clear_event, put_event
        .import call_method, the_desktop, root_view, system_menu, quit_text
        .import redraw_menu_bar, desk_run, default_menus
        .import use_list, release_list, skip_name, send_message
        .import error_page, error_halt, mem_owner_of, shell_name, redraw

APPS_MAX        = 6             ; running at once
OWNER_FIRST_APP = 16            ; an application's owner: this, plus its slot
DEVICE          = 8             ; where applications are read from
UNIT            = 2             ; the channel they are read through
UNIT_STATUS     = 15            ; the drive's command channel
CHUNK           = 64            ; bytes read at a time
STATUS_MAX      = 40            ; the drive's status message
NAME_MAX        = 16

        .segment "DATA"

start_load: jmp     $0000         ; kxt_load while the system starts, or 0
desk_owner: .byte 0             ; the shell's owner, which never ends; or 0
desk_handler: .word 0           ; its routine for the desk's commands, or 0

; The requests: open the file, read it, close it; the drive's status.
open_rq:    REQUEST DEVICE, UNIT, IO_OPEN, open_name, 0, 0
read_rq:    REQUEST DEVICE, UNIT, IO_READ, chunk, CHUNK, 0
close_rq:   REQUEST DEVICE, UNIT, IO_CLOSE, 0, 0, 0
status_rq:  REQUEST DEVICE, UNIT_STATUS, IO_READ, status, STATUS_MAX, 0

        .segment "HIBSS"

app_tag_lo: .res APPS_MAX       ; each slot's application: its tag, or 0
app_tag_hi: .res APPS_MAX
slot:       .res 1              ; app_start's
owner:      .res 1              ; the application being started or ended
open_name:  .res NAME_MAX + 4   ; its name and ",U,R"
chunk:      .res CHUNK          ; app_byte's: what was read
chunk_len:  .res 1
chunk_at:   .res 1
ended:      .res 1              ; 1 once the file's end was read
saved_x:    .res 1
argument:   .res 1              ; init gets it in X: app_open's, or 0
saved_y:    .res 1
saved_r:    .res 8              ; r0 to r3, while a request is waited for
saved_event: .res EVENT_SIZE    ; post's
status:     .res STATUS_MAX
cannot:     .res 2 * NAME_MAX + 34 ; the message when one cannot start
load_owner: .res 1              ; load_file's
nmi_a:      .res 1              ; app_nmi's
nmi_x:      .res 1
nmi_y:      .res 1
nmi_r0:     .res 2
crash_at:   .res 2              ; app_brk's: where the BRK was

        .segment "RODATA"

app_name:   .byte ",U,R"
cannot_text: .byte KEY_RETURN, "could not be started.", 0
CANNOT_TEXT_SIZE = * - cannot_text
needs_text: .byte KEY_RETURN, "It needs "
NEEDS_TEXT_SIZE = * - needs_text
stopped_text: .byte KEY_RETURN, "has stopped at $"
ended_text: .byte ".", KEY_RETURN, "It has been ended.", KEY_RETURN, 0
system_text: .byte "The system has stopped at $"
reset_text: .byte ".", KEY_RETURN, "Switch the C64 off and on again.", 0
hex_digits: .byte "0123456789ABCDEF"
too_many:   .byte "Too many applications are", KEY_RETURN
            .byte "running. Quit one first.", 0

        .segment "HICODE"

; ------------------------------------------------------------------------
; Starts the application in the file named, from drive 8: loads it and
; calls its init. Says so in a message box when it cannot. Keeps self.
;
; @param A  the name, ending in 0, low byte (X high byte)
; @return C  set when it could not be started
; ------------------------------------------------------------------------
app_start:
        ldy     #0
        sty     argument
start_it:
        jsr     app_load
        bcs     @error
        jmp     app_run
@error:
        jmp     say_error

; ------------------------------------------------------------------------
; Has the application named open something (jump table): one that runs
; already gets CM_APP_OPEN, broadcast to the desktop's windows (info: its
; owner, then the argument; it brings the window forward itself); one
; that does not is started, its init getting the argument in X. Keeps
; self.
;
; @param A  the name, ending in 0, low byte (X high byte)
; @param Y  the argument: what to open, as the application understands
; @return C  set when it could not be started
; ------------------------------------------------------------------------
app_open:
        sty     argument
        sta     r1
        stx     r1 + 1
        jsr     running
        bcc     @tell
        lda     r1
        ldx     r1 + 1
        jmp     start_it

@tell:
        txa
        clc
        adc     #OWNER_FIRST_APP
        sta     r1
        lda     argument
        sta     r1 + 1
        PUSH_SELF
        jsr     desktop_to_self
        lda     #EV_BROADCAST
        ldx     #CM_APP_OPEN
        jsr     send_message
        POP_SELF
        clc
        rts

; ------------------------------------------------------------------------
; Finds a running application by its name.
;
; @param r1  the name, ending in 0
; @return X  its slot; C set when none of that name runs
; ------------------------------------------------------------------------
running:
        ldx     #APPS_MAX - 1
@slot:
        lda     app_tag_hi,x
        beq     @next
        sta     r0 + 1
        lda     app_tag_lo,x
        sta     r0
        ldy     #TAG_APPLICATION
@char:
        tya
        pha
        sec
        sbc     #TAG_APPLICATION
        tay
        lda     (r1),y
        sta     saved_y
        pla
        tay
        lda     (r0),y
        cmp     saved_y
        bne     @next
        iny
        cmp     #0
        bne     @char
        clc
        rts
@next:
        dex
        bpl     @slot
        sec
        rts

; ------------------------------------------------------------------------
; Reads an application and the widgets it needs, as app_start, without
; starting it: app_run does. At start (desk.s) the shell is read so, while
; the boot loader can read it fast.
;
; @param A  the name, ending in 0, low byte (X high byte)
; @return C  set when it cannot be started: A/X then the message saying so
; ------------------------------------------------------------------------
app_load:
        sta     r1
        stx     r1 + 1
        jsr     free_slot
        bcs     @too_many
        stx     slot
        txa
        clc
        adc     #OWNER_FIRST_APP
        sta     owner
        jsr     make_message

        ; Read it, as an application or not at all.
        lda     #KIND_APPLICATION
        ldy     owner
        jsr     load_file
        bcs     @cannot

        ; The widgets it needs, all of them or it does not start.
        lda     o65_text
        sta     r1
        pha
        lda     o65_text + 1
        sta     r1 + 1
        pha
        ldy     #TAG_APPLICATION
        jsr     skip_name
        jsr     use_list
        bcs     @no_widget

        ; Its slot.
        ldx     slot
        pla
        sta     app_tag_hi,x
        pla
        sta     app_tag_lo,x
        clc
        rts

@too_many:
        lda     #<too_many
        ldx     #>too_many
        sec
        rts
@no_widget:
        jsr     add_needs
        pla
        pla
        ldy     owner
        jsr     mem_dispose_owner
@cannot:
        lda     #<cannot
        ldx     #>cannot
        sec
        rts

; ------------------------------------------------------------------------
; Starts the application app_load read last: the system menu, then its
; init, which opens its windows. Keeps self.
;
; @return C  clear
; ------------------------------------------------------------------------
app_run:
        jsr     build_menu
        PUSH_SELF
        ldx     slot
        ldy     #TAG_INIT
        lda     owner
        jsr     call_entry
        POP_SELF
        clc
        rts

; ------------------------------------------------------------------------
; Shows an error in a message box.
;
; @param A  the text, low byte (X high byte)
; @return C  set
; ------------------------------------------------------------------------
say_error:
        sta     r1
        stx     r1 + 1
        lda     #MB_OK | MB_ERROR
        jsr     message_box
        sec
        rts

; ------------------------------------------------------------------------
; Finds a free slot.
;
; @return X  the slot; C set when there is none
; ------------------------------------------------------------------------
free_slot:
        ldx     #0
@slot:
        lda     app_tag_hi,x
        beq     @free
        inx
        cpx     #APPS_MAX
        bcc     @slot
        rts
@free:
        clc
        rts

; ------------------------------------------------------------------------
; Reads a program from drive 8: an application or a widget.
;
; @param r1  its name, ending in 0
; @param A   the kind it must be
; @param Y   the owner of its memory
; @return C  set when it could not be read; else o65_handle, o65_text and
;            o65_data say where it went. Changes r0 to r3.
; ------------------------------------------------------------------------
load_file:
        ldx     start_load + 2          ; at start: through the boot loader
        beq     @requests
        jmp     start_load
@requests:
        sta     o65_want
        sty     load_owner
        jsr     make_open_name
        jsr     open_file
        bcs     @done
        lda     #<app_byte
        ldx     #>app_byte
        ldy     load_owner
        jsr     o65_load
        php
        jsr     close_file
        plp
@done:
        lda     #WANT_ANY               ; keeps C
        sta     o65_want
        rts

; ------------------------------------------------------------------------
; Makes the name to open: the name and ",U,R".
;
; @param r1  the name, ending in 0
; ------------------------------------------------------------------------
make_open_name:
        ldy     #0
@char:
        lda     (r1),y
        beq     @end
        sta     open_name,y
        iny
        cpy     #NAME_MAX
        bcc     @char
@end:
        ldx     #0
@suffix:
        lda     app_name,x
        sta     open_name,y
        iny
        inx
        cpx     #4
        bcc     @suffix
        sty     open_rq + RQ_LENGTH
        lda     #0
        sta     open_rq + RQ_LENGTH + 1
        rts

; ------------------------------------------------------------------------
; Makes the message for when an application cannot be started: its name,
; then cannot_text.
;
; @param r1  the name, ending in 0
; ------------------------------------------------------------------------
make_message:
        ldy     #0
@char:
        lda     (r1),y
        beq     @end
        sta     cannot,y
        iny
        cpy     #NAME_MAX
        bcc     @char
@end:
        ldx     #0
@text:
        lda     cannot_text,x
        sta     cannot,y
        iny
        inx
        cpx     #CANNOT_TEXT_SIZE
        bcc     @text
        rts

; ------------------------------------------------------------------------
; Adds the widget missing to the message: "It needs" and its name, after
; the line that says it could not be started.
;
; @param A  the widget's name, low byte (X high byte)
; ------------------------------------------------------------------------
add_needs:
        sta     r1
        stx     r1 + 1
        ldy     #0
@end:
        lda     cannot,y                ; to the message's 0
        beq     @needs
        iny
        bne     @end
@needs:
        ldx     #0
@text:
        lda     needs_text,x
        sta     cannot,y
        iny
        inx
        cpx     #NEEDS_TEXT_SIZE
        bcc     @text
        sty     r2
        ldy     #0
@name:
        lda     (r1),y
        sty     r2 + 1
        ldy     r2
        sta     cannot,y
        inc     r2
        ldy     r2 + 1
        iny
        cmp     #0
        beq     @done
        cpy     #NAME_MAX
        bcc     @name
        lda     #0
        ldy     r2
        sta     cannot,y
@done:
        rts

; ------------------------------------------------------------------------
; Opens the file named in open_rq, to be read fast where the drive can;
; read the usual way, the drive is asked whether it could open it.
;
; @return C  set when it could not (the file is closed again)
; ------------------------------------------------------------------------
open_file:
        lda     #0
        sta     chunk_len
        sta     chunk_at
        sta     ended
        lda     #UNIT | UNIT_FAST
        sta     open_rq + RQ_UNIT
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_OK
        bne     @failed
        lda     open_rq + RQ_UNIT
        and     #UNIT_FAST
        beq     @status
        clc                             ; read fast: no status to ask
        rts

        ; The status starts "00" when all is well.
@status:
        lda     #<status_rq
        ldx     #>status_rq
        jsr     do_io
        cmp     #IO_END + 1
        bcs     @close
        lda     status
        cmp     #'0'
        bne     @close
        lda     status + 1
        cmp     #'0'
        bne     @close
        clc
        rts
@close:
        jsr     close_file
@failed:
        sec
        rts

; ------------------------------------------------------------------------
; Closes the file.
; ------------------------------------------------------------------------
close_file:
        lda     #<close_rq
        ldx     #>close_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Gives the file's next byte, for the o65 loader: from the chunk read,
; reading the next CHUNK bytes when it is used up. The loader's r0 to r3
; are kept round the request.
;
; @return A  the byte; C set when there is none. Keeps X and Y.
; ------------------------------------------------------------------------
app_byte:
        stx     saved_x
        sty     saved_y
@next:
        ldx     chunk_at
        cpx     chunk_len
        bcc     @have
        lda     ended
        bne     @none
        jsr     read_chunk
        jmp     @next
@have:
        lda     chunk,x
        inc     chunk_at
        ldx     saved_x
        ldy     saved_y
        clc
        rts
@none:
        ldx     saved_x
        ldy     saved_y
        sec
        rts

; ------------------------------------------------------------------------
; Reads the next chunk of the file; at its end, or after an error, ended
; is set.
; ------------------------------------------------------------------------
read_chunk:
        ldx     #7
@save:
        lda     r0,x
        sta     saved_r,x
        dex
        bpl     @save

        lda     #<CHUNK
        sta     read_rq + RQ_LENGTH
        lda     #>CHUNK
        sta     read_rq + RQ_LENGTH + 1
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        cmp     #IO_OK
        beq     @read
        inc     ended                   ; IO_END, or an error
@read:
        lda     read_rq + RQ_ACTUAL
        sta     chunk_len
        lda     #0
        sta     chunk_at

        ldx     #7
@restore:
        lda     saved_r,x
        sta     r0,x
        dex
        bpl     @restore
        rts

; ------------------------------------------------------------------------
; Calls an entry point of an application's tag.
;
; @param X  its slot
; @param Y  TAG_INIT or TAG_QUIT
; @param A  what it gets in A: its owner
; ------------------------------------------------------------------------
call_entry:
        pha
        lda     app_tag_lo,x
        sta     r0
        lda     app_tag_hi,x
        sta     r0 + 1
        lda     (r0),y
        sta     vector
        iny
        lda     (r0),y
        sta     vector + 1
        pla
        ldx     argument                ; init's, from app_open
        jmp     (vector)

; ------------------------------------------------------------------------
; Puts an application's window on the desktop, in front, with every
; command enabled in its command set, if it has one (jump table). Keeps
; self.
;
; @param A  the window, put together (window_init), low byte (X high byte)
; @param Y  its application's owner, as init got it
; ------------------------------------------------------------------------
open_window:
        sta     target
        stx     target + 1
        tya
        ldy     #W_OWNER
        sta     (target),y

        ; Its command set: every command enabled.
        ldy     #W_COMMANDS
        lda     (target),y
        sta     r1
        iny
        lda     (target),y
        sta     r1 + 1
        ora     r1
        beq     @state
        ldy     #31
        lda     #$FF
@enable:
        sta     (r1),y
        dey
        bpl     @enable

        ; Not yet selected, focused or active: it is put in front.
@state:
        ldy     #V_STATE
        lda     (target),y
        and     #<~(SF_SELECTED | SF_FOCUSED | SF_ACTIVE)
        sta     (target),y
        PUSH_SELF
        jsr     desktop_to_self
        jsr     insert
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Asks for an application to be quit, once its code is done (jump
; table): its windows are asked, and it ends if they agree.
;
; @param Y  its owner
; ------------------------------------------------------------------------
app_quit:
        lda     #CM_APP_QUIT
        jmp     post

; ------------------------------------------------------------------------
; A window of an application was closed (window.s): if it was its last,
; it ends, once its code is done.
;
; @param A  the application's owner
; ------------------------------------------------------------------------
app_window_closed:
        tay
        lda     #CM_APP_ENDED
        ; fall through

; ------------------------------------------------------------------------
; Puts a command for the system in front of the coming events, with an
; owner as its info; event is kept.
;
; @param A  the command
; @param Y  the owner
; ------------------------------------------------------------------------
post:
        ldx     #EVENT_SIZE - 1
@save:
        pha
        lda     event,x
        sta     saved_event,x
        pla
        dex
        bpl     @save

        sta     event + EVENT_COMMAND
        sty     event + EVENT_INFO
        lda     #0
        sta     event + EVENT_INFO + 1
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        jsr     put_event

        ldx     #EVENT_SIZE - 1
@restore:
        lda     saved_event,x
        sta     event,x
        dex
        bpl     @restore
        rts

; ------------------------------------------------------------------------
; The shell gives the desk's menus (jump table): those shown while no
; window has its own, and the routine their commands go to when no window
; took them. Its application never ends, but by RUN/STOP+RESTORE.
;
; @param A   the menu list, low byte (X high byte)
; @param r1  the routine, called with the command in event
; @param Y   its owner
; ------------------------------------------------------------------------
desk_menus:
        sta     default_menus
        stx     default_menus + 1
        sty     desk_owner
        lda     r1
        sta     desk_handler
        lda     r1 + 1
        sta     desk_handler + 1
        jmp     redraw_menu_bar

; ------------------------------------------------------------------------
; The system's commands for applications, after the program's views had
; the event (program_handle_event): Quit, an application's quitting or
; ending, and bringing one forward from the system menu.
; ------------------------------------------------------------------------
app_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_QUIT
        beq     @quit
        cmp     #CM_APP_QUIT
        beq     @app_quit
        cmp     #CM_APP_ENDED
        beq     @ended
        sec
        sbc     #CM_APP_FIRST
        cmp     #APPS_MAX
        bcc     @bring

        ; Any other the shell's, for its menus.
        lda     desk_handler + 1
        beq     @done
        jmp     (desk_handler)
@done:
        rts

@quit:
        jsr     clear_event
        jsr     active_owner
        beq     @done
        jmp     ask_to_end
@app_quit:
        lda     event + EVENT_INFO      ; before clear_event takes it
        pha
        jsr     clear_event
        pla
        jmp     ask_to_end
@ended:
        lda     event + EVENT_INFO
        pha
        jsr     clear_event
        pla
        pha
        jsr     first_window
        pla
        bcc     @done                   ; it has windows still
        jmp     end_app
@bring:
        clc
        adc     #OWNER_FIRST_APP
        pha
        jsr     clear_event
        pla
        jsr     first_window
        bcs     @done
        PUSH_SELF
        lda     target
        sta     self
        lda     target + 1
        sta     self + 1
        jsr     select
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Ends an application if each of its windows agrees (valid with CM_QUIT;
; one with unsaved work may ask first).
;
; @param A  its owner
; ------------------------------------------------------------------------
ask_to_end:
        cmp     desk_owner              ; the shell is not quit
        bne     @ask
        rts
@ask:
        sta     owner
        PUSH_SELF
        jsr     desktop_to_self
        ldy     #G_FIRST
        jsr     next_link
@view:
        beq     @agreed
        jsr     owns_self
        bne     @next
        lda     #CM_QUIT
        METHOD  CLASS_VALID
        bcs     @refused
@next:
        ldy     #V_NEXT
        jsr     next_link
        jmp     @view
@agreed:
        POP_SELF
        lda     owner
        jmp     end_app
@refused:
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Moves self along a link of its own: self becomes the view the field
; points at.
;
; @param Y  the field: G_FIRST or V_NEXT
; @return Z  set when there is none (self is then 0)
; ------------------------------------------------------------------------
next_link:
        lda     (self),y
        tax
        iny
        lda     (self),y
        sta     self + 1
        stx     self
        ora     self
        rts

; ------------------------------------------------------------------------
; Tells whether self is a window of the application owner.
;
; @return Z  set when it is
; ------------------------------------------------------------------------
owns_self:
        ldy     #V_OPTIONS
        lda     (self),y
        and     #OF_GROUP
        beq     @no
        ldy     #W_OWNER
        lda     (self),y
        cmp     owner
        rts
@no:
        lda     #1                      ; Z clear
        rts

; ------------------------------------------------------------------------
; Finds an application's frontmost window on the desktop. Keeps self.
;
; @param A  its owner
; @return target  the window; C set when it has none
; ------------------------------------------------------------------------
first_window:
        sta     owner
        PUSH_SELF
        jsr     desktop_to_self
        ldy     #G_FIRST
        jsr     next_link
@view:
        beq     @none
        jsr     owns_self
        beq     @found
        ldy     #V_NEXT
        jsr     next_link
        jmp     @view
@found:
        lda     self
        sta     target
        lda     self + 1
        sta     target + 1
        POP_SELF
        clc
        rts
@none:
        POP_SELF
        sec
        rts

; ------------------------------------------------------------------------
; Ends an application: calls its quit, takes its windows off the desktop,
; gives back its memory and its slot, and takes it off the system menu.
; Keeps self.
;
; @param A  its owner
; ------------------------------------------------------------------------
end_app:
        cmp     desk_owner              ; nor ended when its windows close
        bne     @end
        rts
@end:
        sta     owner
        sec
        sbc     #OWNER_FIRST_APP
        tax
        PUSH_SELF
        ldy     #TAG_QUIT
        lda     owner
        jsr     call_entry
        POP_SELF
        ; fall through

; ------------------------------------------------------------------------
; Ends the application owner without calling it: takes its windows off
; the desktop, gives back its memory and its slot, and takes it off the
; system menu. Keeps self.
; ------------------------------------------------------------------------
remove_app:
        lda     owner
        cmp     desk_owner
        bne     @not_desk
        jsr     forget_desk
@not_desk:
        PUSH_SELF
@window:
        lda     owner
        jsr     first_window
        bcs     @memory
        jsr     desktop_to_self
        jsr     remove
        lda     target
        sta     self
        lda     target + 1
        sta     self + 1
        METHOD  CLASS_SHUTDOWN
        jmp     @window

@memory:
        jsr     remove_owned_views

        ; Its widgets given back, while its tag is there to name them.
        lda     owner
        sec
        sbc     #OWNER_FIRST_APP
        tax
        lda     app_tag_lo,x
        sta     r1
        lda     app_tag_hi,x
        sta     r1 + 1
        ldy     #TAG_APPLICATION
        jsr     skip_name
        jsr     release_list
        ldy     owner
        jsr     mem_dispose_owner
        lda     owner
        sec
        sbc     #OWNER_FIRST_APP
        tax
        lda     #0
        sta     app_tag_lo,x
        sta     app_tag_hi,x
        jsr     build_menu
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Takes off the desktop every view left there that is in the memory of
; the application owner (the shell's drive icons), as its memory is
; about to go. Changes self, target and r0 to r2.
; ------------------------------------------------------------------------
remove_owned_views:
        jsr     desktop_to_self
@first:
        ldy     #G_FIRST
        lda     (self),y
        sta     target
        iny
        lda     (self),y
        sta     target + 1
@view:
        lda     target
        ora     target + 1
        beq     @done
        lda     target
        ldx     target + 1
        jsr     mem_owner_of
        bcs     @next
        cmp     owner
        bne     @next
        jsr     remove
        jmp     @first                  ; the list changed: from the start
@next:
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y
        sta     target + 1
        stx     target
        jmp     @view
@done:
        rts

; ------------------------------------------------------------------------
; The shell was removed (RUN/STOP+RESTORE, or it stopped): its menus and
; routine go with its code.
; ------------------------------------------------------------------------
forget_desk:
        lda     #0
        sta     desk_owner
        sta     desk_handler
        sta     desk_handler + 1
        sta     default_menus
        sta     default_menus + 1
        rts

; ------------------------------------------------------------------------
; Points self at the desktop.
; ------------------------------------------------------------------------
desktop_to_self:
        lda     the_desktop
        sta     self
        lda     the_desktop + 1
        sta     self + 1
        rts

; ------------------------------------------------------------------------
; Finds the application whose window is active: the frontmost selected
; window of an application (one under a modal dialog stays selected).
; Uses only r0, so the NMI may call it.
;
; @return A  its owner; Z set when there is none
; ------------------------------------------------------------------------
active_owner:
        lda     the_desktop
        sta     r0
        lda     the_desktop + 1
        sta     r0 + 1
        ldy     #G_FIRST
@link:
        lda     (r0),y
        tax
        iny
        lda     (r0),y
        sta     r0 + 1
        stx     r0
        ora     r0
        beq     @done
        ldy     #V_OPTIONS
        lda     (r0),y
        and     #OF_GROUP
        beq     @next
        ldy     #V_STATE
        lda     (r0),y
        and     #SF_SELECTED
        beq     @next
        ldy     #W_OWNER
        lda     (r0),y
        bne     @done
@next:
        ldy     #V_NEXT
        bne     @link
@done:
        rts

; ------------------------------------------------------------------------
; Writes the system menu again: About, then each running application
; (choosing one brings it forward), then Quit; and draws the bar.
; ------------------------------------------------------------------------
build_menu:
        lda     #<(system_menu + MENU_ITEMS + 2 * ITEM_SIZE)
        sta     r0
        lda     #>(system_menu + MENU_ITEMS + 2 * ITEM_SIZE)
        sta     r0 + 1
        lda     #2                      ; About and its line
        sta     system_menu + MENU_COUNT

        ldx     #0
@slot:
        lda     app_tag_hi,x
        beq     @next
        txa
        clc
        adc     #CM_APP_FIRST
        ldy     #ITEM_COMMAND
        sta     (r0),y
        lda     #0
        iny
        sta     (r0),y
        lda     app_tag_lo,x            ; the tag's name
        clc
        adc     #TAG_APPLICATION
        iny
        sta     (r0),y
        lda     app_tag_hi,x
        adc     #0
        iny
        sta     (r0),y
        jsr     next_item
@next:
        inx
        cpx     #APPS_MAX
        bcc     @slot

        ; A line after the applications, if there are any; then Quit.
        lda     system_menu + MENU_COUNT
        cmp     #3
        bcc     @quit
        ldy     #ITEM_SIZE - 1
        lda     #0
@line:
        sta     (r0),y
        dey
        bpl     @line
        jsr     next_item
@quit:
        ldy     #ITEM_COMMAND
        lda     #CM_QUIT
        sta     (r0),y
        iny
        lda     #'q'
        sta     (r0),y
        iny
        lda     #<quit_text
        sta     (r0),y
        iny
        lda     #>quit_text
        sta     (r0),y
        inc     system_menu + MENU_COUNT
        jmp     redraw_menu_bar

; ------------------------------------------------------------------------
; Moves r0 to the next item, and counts the one written.
; ------------------------------------------------------------------------
next_item:
        lda     r0
        clc
        adc     #ITEM_SIZE
        sta     r0
        bcc     @count
        inc     r0 + 1
@count:
        inc     system_menu + MENU_COUNT
        rts

; ------------------------------------------------------------------------
; The NMI (irq.s), with RUN/STOP held: when an application's window is
; active, it is ended at once (RUN/STOP+RESTORE); otherwise the NMI only
; returns. The stack is started again: whatever ran is left.
; ------------------------------------------------------------------------
app_nmi:
        sta     nmi_a
        stx     nmi_x
        sty     nmi_y
        lda     r0
        sta     nmi_r0
        lda     r0 + 1
        sta     nmi_r0 + 1
        jsr     active_owner
        sta     owner
        lda     nmi_r0
        sta     r0
        lda     nmi_r0 + 1
        sta     r0 + 1
        lda     owner
        bne     break_app
        lda     nmi_a
        ldx     nmi_x
        ldy     nmi_y
        rti

; ------------------------------------------------------------------------
; Ends the application owner, which may hang, from anywhere: a new stack,
; its modal dialogs off the desktop, the application removed, the screen
; drawn again, and the program's event loop started again.
; ------------------------------------------------------------------------
break_app:
        ldx     #$FF
        txs
        cld
end_owner:
        jsr     remove_modal
        jsr     remove_app
        lda     root_view
        sta     self
        lda     root_view + 1
        sta     self + 1
        ldy     #G_END
        lda     #0
        sta     (self),y
        jsr     draw_view
        jsr     redraw_menu_bar
        cli

        ; Without a shell nothing more can be started: it is read again,
        ; the desk painted first (the loop would paint it only after).
        lda     desk_owner
        bne     @run
        jsr     redraw
        lda     #<shell_name
        ldx     #>shell_name
        jsr     app_start
@run:
        jmp     desk_run

; ------------------------------------------------------------------------
; Takes every modal view off the desktop (the dialogs a broken
; application left running).
; ------------------------------------------------------------------------
remove_modal:
        jsr     desktop_to_self
        ldy     #G_FIRST
        lda     (self),y
        sta     target
        iny
        lda     (self),y
        sta     target + 1
@view:
        lda     target
        ora     target + 1
        beq     @done
        ldy     #V_STATE
        lda     (target),y
        and     #SF_MODAL
        bne     @modal
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y
        sta     target + 1
        stx     target
        jmp     @view
@modal:
        lda     #SF_MODAL
        ldx     #0
        jsr     set_state_of
        jsr     remove
        jmp     remove_modal
@done:
        rts

; ------------------------------------------------------------------------
; A BRK (irq.s, with A, X, Y and the 6510's three bytes on the stack):
; code was run where there is none. When it was in an application's
; memory, the error page says which one stopped, and the application is
; ended as RUN/STOP+RESTORE ends one (the shell then read again);
; anywhere else the system itself is broken, which cannot be gone on
; from: the page says so, and the machine stops.
; ------------------------------------------------------------------------
app_brk:
        ; Where the BRK was: the address pushed is the one after its
        ; second byte.
        tsx
        lda     $0105,x
        sec
        sbc     #2
        sta     crash_at
        lda     $0106,x
        sbc     #0
        sta     crash_at + 1
        ldx     #$FF
        txs

        ; Whose memory that is.
        lda     crash_at
        ldx     crash_at + 1
        jsr     mem_owner_of
        bcs     @system
        cmp     #OWNER_FIRST_APP
        bcc     @system
        sta     owner
        jsr     tag_name_to_r1
        jsr     make_stopped
        jsr     show_crash
        jmp     end_owner

@system:
        jsr     make_system_stopped
        lda     #<cannot
        ldx     #>cannot
        jmp     error_halt

; ------------------------------------------------------------------------
; Shows the error page with the message in cannot, the interrupt on (the
; keys come through it).
; ------------------------------------------------------------------------
show_crash:
        cli
        lda     #<cannot
        ldx     #>cannot
        jmp     error_page

; ------------------------------------------------------------------------
; Points r1 at the name in the tag of the application owner.
; ------------------------------------------------------------------------
tag_name_to_r1:
        lda     owner
        sec
        sbc     #OWNER_FIRST_APP
        tax
        lda     app_tag_lo,x
        clc
        adc     #TAG_APPLICATION
        sta     r1
        lda     app_tag_hi,x
        adc     #0
        sta     r1 + 1
        rts

; ------------------------------------------------------------------------
; Makes the message for an application that stopped: its name, where,
; and that it was ended.
;
; @param r1  the name, ending in 0
; ------------------------------------------------------------------------
make_stopped:
        ldy     #0
@char:
        lda     (r1),y
        beq     @end
        sta     cannot,y
        iny
        cpy     #NAME_MAX
        bcc     @char
@end:
        lda     #<stopped_text
        ldx     #>stopped_text
        jsr     add_text
        jsr     add_crash_at
        lda     #<ended_text
        ldx     #>ended_text
        jmp     add_text

; ------------------------------------------------------------------------
; Makes the message for the system stopping: where, and what to do.
; ------------------------------------------------------------------------
make_system_stopped:
        ldy     #0
        lda     #<system_text
        ldx     #>system_text
        jsr     add_text
        jsr     add_crash_at
        lda     #<reset_text
        ldx     #>reset_text
        jmp     add_text

; ------------------------------------------------------------------------
; Adds a text to the message in cannot, up to and with its 0, or up to
; its "$" (which is kept).
;
; @param A  the text, low byte (X high byte)
; @param Y  where in cannot it goes
; @return Y  where the next goes
; ------------------------------------------------------------------------
add_text:
        sta     r2
        stx     r2 + 1
        sty     saved_y
        ldx     saved_y
        ldy     #0
@char:
        lda     (r2),y
        sta     cannot,x
        beq     @done
        inx
        iny
        cmp     #'$'
        bne     @char
@done:
        txa
        tay
        rts

; ------------------------------------------------------------------------
; Adds crash_at to the message in cannot, as four hexadecimal digits.
;
; @param Y  where in cannot it goes
; @return Y  where the next goes
; ------------------------------------------------------------------------
add_crash_at:
        lda     crash_at + 1
        jsr     add_hex
        lda     crash_at
        ; Falls through to add_hex.

; ------------------------------------------------------------------------
; Adds a byte to the message in cannot, as two hexadecimal digits.
;
; @param A  the byte
; @param Y  where in cannot it goes
; @return Y  where the next goes
; ------------------------------------------------------------------------
add_hex:
        pha
        lsr
        lsr
        lsr
        lsr
        tax
        lda     hex_digits,x
        sta     cannot,y
        iny
        pla
        and     #$0F
        tax
        lda     hex_digits,x
        sta     cannot,y
        iny
        rts
