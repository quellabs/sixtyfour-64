; Events between views, as Turbo Vision's TProgram and TGroup::execView:
; getting and putting back events, messages, the command set, and running
; a view modally.

        .include "view.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "request.inc"

        .export get_event, put_event, post_command, message, message_owner, msg_info
        .export put_command
        .export enable_command, disable_command, command_enabled
        .export enable_all_commands, command_set, load_commands, save_commands
        .export execute, end_modal, exec_view
        .export cursor_start, cursor_stop, cursor_forget, send_message
        .export cursor_at, command_event, broadcast_event
        .import pointer_set
        .import end_asked, app_break    ; app.s
        .import cursor_on               ; shared.s
        .export pending, io_deliver, cursor_view, blink ; for the tests

        .importzp r1, self, target, event, ticks
        .import take_event, redraw, dirty_count, call_method, draw_view
        .import flip_cell               ; draw.s
        .import io_take_reply, ext_idle
        .import timer_deliver           ; timer.s
        .import sound_follow            ; sound.s
        .import insert, remove, set_current, set_it_of, clear_it_of
        .import with_view, with_owner, clear_event      ; view.s
        .import with_target
        .import self_to_target, link_to_target  ; group.s
        .export bits

        .segment "RODATA"

        ; end_modal shifts a view's state to find SF_MODAL.
        .assert SF_MODAL = $40, error

; A byte with bit n set, for n 0 to 7 (command_bit; cluster.s).
bits:   .byte   1, 2, 4, 8, 16, 32, 64, 128

COMMAND_SET_SIZE = 32           ; a bit for each of the 256 commands

BLINK = 20                      ; frames between changes of the cursor

        .segment "BSS"

cursor_view:    .res 2          ; the view whose cursor blinks, or 0

command_set:      .res COMMAND_SET_SIZE
pending:          .res 1        ; not 0 when put_event left one
pending_event:    .res EVENT_SIZE
msg_info:         .res 2        ; message's info, both ways

        .segment "CODE"

; ------------------------------------------------------------------------
; Delivers the oldest waiting reply (io.s), if any: its view (RQ_REPLY)
; gets CM_IO_DONE broadcast, the request as the info. Keeps self.
;
; @return C  set when there was one
; ------------------------------------------------------------------------
io_deliver:
        jsr     io_take_reply
        bcc     @done
        sta     r1
        sta     msg_info
        stx     r1 + 1
        stx     msg_info + 1
        jsr     @deliver
        sec
@done:
        rts

@deliver:
        ldy     #RQ_REPLY + 1
        lda     (r1),y
        tax
        dey
        lda     (r1),y
        jsr     with_view               ; the rest with self the view
        lda     #EV_BROADCAST
        ldx     #CM_IO_DONE
        jmp     message

; ------------------------------------------------------------------------
; Waits for the next event and puts it in event (TProgram::getEvent): one
; put back first, then the queue's. While there is none, a changed
; command set is broadcast, replies are delivered (CM_IO_DONE), the
; cursor blinks, the sound follows the active window, a timer event that
; is due is sent (CM_TIMER), dirty parts are drawn, and the extensions do
; a piece of work: last, as that may wait for a drive, and the screen
; should be right by then.
; ------------------------------------------------------------------------
get_event:
        ldy     end_asked               ; RUN/STOP+RESTORE, put off until now
        bne     @end
        lda     pending
        beq     @queue
        dec     pending                 ; 1 to 0
        ldx     #EVENT_SIZE - 1
@copy:
        lda     pending_event,x
        sta     event,x
        dex
        bpl     @copy
        rts

@queue:
        jsr     take_event
        bcc     @done
@commands_changed:
        lda     #0
        bne     @changed
        ; Each reply as its own event.
        jsr     io_deliver
        bcs     get_event
        jsr     blink
        jsr     sound_follow
        jsr     timer_deliver
        lda     dirty_count
        beq     @work
        jsr     redraw
@work:
        jsr     ext_idle
        jmp     get_event
@end:
        jmp     app_break
@done:
        rts

@changed:
        lda     #0
        sta     commands_changed
        lda     #CM_COMMAND_SET_CHANGED
        ; fall through

commands_changed = @commands_changed + 1 ; not 0 once the set changed

; ------------------------------------------------------------------------
; Makes event a broadcast, or (command_event) EV_COMMAND, with no info.
; Keeps Y.
;
; @param A  the command
; ------------------------------------------------------------------------
broadcast_event:
        ldx     #EV_BROADCAST
        .byte   $2C                     ; BIT abs: skips the LDX
command_event:
        ldx     #EV_COMMAND
        stx     event + EVENT_TYPE
        sta     event + EVENT_COMMAND
        lda     #0
        sta     event + EVENT_INFO
        sta     event + EVENT_INFO + 1
        rts

; ------------------------------------------------------------------------
; Shows the blinking cursor of self, which has the focus, on at first.
; Where it is, self's draw tells (cursor_at). Keeps self and X.
; ------------------------------------------------------------------------
cursor_start:
        lda     self
        sta     cursor_view
        lda     self+1
        sta     cursor_view + 1
        lda     #$FF                    ; not told yet
        sta     cursor_row
        lda     #1
        sta     cursor_on
        ; fall through

; ------------------------------------------------------------------------
; Notes the frame the cursor changed in.
; ------------------------------------------------------------------------
blink_now:
        lda     ticks
        sta     blink_from
        rts

; ------------------------------------------------------------------------
; Stops the blinking cursor, if it is self's. Keeps self and X.
; ------------------------------------------------------------------------
cursor_stop:
        jsr     has_cursor
        bne     cursor_kept
        ; fall through

; ------------------------------------------------------------------------
; Stops the blinking cursor, whosever it is.
;
; @return A  0
; ------------------------------------------------------------------------
cursor_forget:
        lda     #0
        sta     cursor_view + 1
cursor_kept:
        rts

; ------------------------------------------------------------------------
; Tells, in self's draw, the cell its cursor is in, which the draw shows
; reversed from what it is without the cursor while cursor_on is 1: when
; the cursor blinks, that cell is reversed on the screen, and self is
; not drawn. Until a draw has told, all of the view is drawn again for
; each blink. A cell outside self (OUT_OF_SIGHT as its row): the cursor
; is not shown, and nothing is done. From a view whose cursor is not the
; one blinking it does nothing. Keeps X.
;
; @param X  the column, in self
; @param A  the row
; ------------------------------------------------------------------------
cursor_at:
        jsr     has_cursor
        bne     cursor_kept
        stx     cursor_column
        sta     cursor_row
        rts

; Z set: self is the view whose cursor blinks. Keeps A and X.
has_cursor:
        ldy     self
        cpy     cursor_view
        bne     @no
        ldy     self+1
        cpy     cursor_view + 1
@no:
        rts

; ------------------------------------------------------------------------
; Toggles the blinking cursor when its time has come: its cell is
; reversed on the screen (flip_cell: not where a view in front covers
; it). While no draw has told where that is (cursor_at), its view is
; drawn again instead, through the dirty parts. Keeps self.
;
; The frames since the last change are counted in a byte, unsigned, so
; after a long wait without idling (a disk read) the next change comes
; within a blink's time.
; ------------------------------------------------------------------------
blink:
        lda     cursor_view + 1
        beq     no_blink
        lda     ticks
        sec
blink_from = * + 1                      ; ticks at the last change, its low byte
        sbc     #0
        cmp     #BLINK
        bcc     no_blink                ; not yet

        lda     cursor_on
        eor     #1
        sta     cursor_on
        jsr     blink_now
        lda     cursor_view
        ldx     cursor_view + 1
        jsr     with_view               ; the rest with self the view
cursor_row = * + 1                      ; the cursor's cell in its view
        ldy     #0                      ; (cursor_at); from 128 on: not told
        bmi     blink_all
cursor_column = * + 1
        ldx     #0
        jmp     flip_cell
blink_all:
        jmp     draw_view
no_blink:
        rts

; ------------------------------------------------------------------------
; Makes EV_COMMAND, with self as its info, the next event get_event gives
; (a button pressed, a frame's box clicked), and clears event, so that the
; views still handling it do not take the command at once as well.
;
; @param A  the command
; ------------------------------------------------------------------------
post_command:
        ldy     self
        ldx     self+1
        jsr     put_command
        jmp     clear_event

; ------------------------------------------------------------------------
; Makes a command the next event get_event gives, and leaves event as it
; is.
;
; @param A  the command
; @param Y  its info, low byte (X high byte)
; ------------------------------------------------------------------------
put_command:
        sta     pending_event + EVENT_COMMAND
        sty     pending_event + EVENT_INFO
        stx     pending_event + EVENT_INFO + 1
        lda     #EV_COMMAND
        sta     pending_event + EVENT_TYPE
        .assert EV_COMMAND <> 0, error
        bne     put_pending             ; always

; ------------------------------------------------------------------------
; Makes the event in event the next one get_event gives (putEvent).
; ------------------------------------------------------------------------
put_event:
        ldx     #EVENT_SIZE - 1
@copy:
        lda     event,x
        sta     pending_event,x
        dex
        bpl     @copy
put_pending:
        lda     #1
        sta     pending
        rts

; ------------------------------------------------------------------------
; Sends self an event at once, as message does (jump table).
;
; @param A   the type: EV_COMMAND or EV_BROADCAST
; @param X   the command
; @param r1  the info; afterwards, the info the receiver left
; @return C  set when the receiver took the event
; ------------------------------------------------------------------------
send_message:
        ldy     r1
        sty     msg_info
        ldy     r1 + 1
        sty     msg_info + 1
        jsr     message
        lda     msg_info
        sta     r1
        lda     msg_info + 1
        sta     r1 + 1
        rts

; ------------------------------------------------------------------------
; Sends self an event at once through its handle_event (message()),
; keeping event. Does nothing when self is 0.
;
; @param A         the type: EV_COMMAND or EV_BROADCAST
; @param X         the command
; @param msg_info  the info; afterwards, the info the receiver left
; @return C        set when the receiver took the event
; ------------------------------------------------------------------------
message:
        .assert EVENT_SIZE = 4, error
        tay                             ; the type
        lda     self+1                  ; 0 only for none: no view is in
        bne     @send                   ; page 0
        clc
        rts

@send:
        lda     event + 3               ; event, kept: its last byte first
        pha
        lda     event + 2
        pha
        lda     event + 1
        pha
        lda     event
        pha

        sty     event + EVENT_TYPE
        stx     event + EVENT_COMMAND
        lda     msg_info
        sta     event + EVENT_INFO
        lda     msg_info + 1
        sta     event + EVENT_INFO + 1
        METHOD  CLASS_HANDLE_EVENT

        ; Taken when it was cleared (EV_NOTHING, 0).
        .if EV_NOTHING <> 0
        .error "message needs EV_NOTHING as 0"
        .endif
        lda     event + EVENT_INFO
        sta     msg_info
        lda     event + EVENT_INFO + 1
        sta     msg_info + 1
        lda     #EV_NOTHING
        cmp     event + EVENT_TYPE      ; C set when taken

        ; X from -EVENT_SIZE up to 0: event's bytes from the first, as the
        ; zero page index wraps.
        ldx     #<-EVENT_SIZE
@restore:
        pla
        sta     event + EVENT_SIZE,x
        inx
        bne     @restore
        rts

; ------------------------------------------------------------------------
; Broadcasts a command to self's owner, self as the info (as when a view
; gets or loses the focus).
;
; @param A  the command
; ------------------------------------------------------------------------
message_owner:
        sta     @command + 1
        lda     self
        sta     msg_info
        lda     self+1
        sta     msg_info + 1
        jsr     with_owner              ; the rest with self the owner
@command:
        ldx     #0                      ; the command
        lda     #EV_BROADCAST
        bne     message                 ; always

; ------------------------------------------------------------------------
; Splits a command into its byte in command_set and its bit there.
;
; @param A  the command
; @return X  the byte
; @return A  the bit
; ------------------------------------------------------------------------
command_bit:
        pha
        lsr     a
        lsr     a
        lsr     a
        tax
        pla
        and     #7
        tay
        lda     bits,y
        rts

; ------------------------------------------------------------------------
; Enables a command, and notes the change.
;
; @param A  the command
; ------------------------------------------------------------------------
enable_command:
        jsr     command_bit
        ora     command_set,x
        bne     store_bits              ; always: the bit is in

; ------------------------------------------------------------------------
; Disables a command, and notes the change.
;
; @param A  the command
; ------------------------------------------------------------------------
disable_command:
        jsr     command_bit
        eor     #$FF
        and     command_set,x
        ; fall through

; ------------------------------------------------------------------------
; Stores a byte of command_set, noting when it changed.
;
; @param A  the new byte
; @param X  its place
; ------------------------------------------------------------------------
store_bits:
        cmp     command_set,x
        beq     change_noted
        sta     command_set,x
        ; Falls through to note_change.

; ------------------------------------------------------------------------
; Notes that the command set changed, to be broadcast.
; ------------------------------------------------------------------------
note_change:
        lda     #1
        sta     commands_changed
change_noted:
        rts

; ------------------------------------------------------------------------
; Tells whether a command is enabled (commandEnabled).
;
; @param A  the command
; @return C  set when it is
; ------------------------------------------------------------------------
command_enabled:
        jsr     command_bit
        and     command_set,x
        cmp     #1
        rts

; ------------------------------------------------------------------------
; Puts a command set in force (a window being selected), noting the
; change.
;
; @param r1  the set (32 bytes)
; ------------------------------------------------------------------------
load_commands:
        ldy     #COMMAND_SET_SIZE - 1
@byte:
        lda     (r1),y
        sta     command_set,y
        dey
        bpl     @byte
        bmi     note_change             ; always

; ------------------------------------------------------------------------
; Saves the command set in force (a window being deselected).
;
; @param r1  where to (32 bytes)
; ------------------------------------------------------------------------
save_commands:
        ldy     #COMMAND_SET_SIZE - 1
@byte:
        lda     command_set,y
        sta     (r1),y
        dey
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Enables every command.
; ------------------------------------------------------------------------
enable_all_commands:
        lda     #$FF
        ldx     #COMMAND_SET_SIZE - 1
@byte:
        sta     command_set,x
        dex
        bpl     @byte
        sta     commands_changed        ; $FF: changed
        rts

; ------------------------------------------------------------------------
; Runs the modal group self (TGroup::execute) until a view ends it
; (end_modal) with a command it agrees to (valid).
;
; @return A  that command
; ------------------------------------------------------------------------
execute:
        lda     #0
        ldy     #G_END
        sta     (self),y
@event:
        jsr     get_event
        METHOD  CLASS_HANDLE_EVENT
        ldy     #G_END
        lda     (self),y
        beq     @event

        METHOD  CLASS_VALID
        bcs     execute
        ldy     #G_END
        lda     (self),y
        rts

; ------------------------------------------------------------------------
; Ends the first modal view among self and its owners (endModal). Changes
; A, X and Y.
;
; @param A  the command it ends with; not 0
; ------------------------------------------------------------------------
end_modal:
        pha                             ; the command
        jsr     self_to_target
@view:
        beq     @done                   ; none is modal
        ldy     #V_STATE
        lda     (target),y
        asl     a
        bmi     @found                  ; SF_MODAL
        ldy     #V_OWNER
        jsr     link_to_target
        bne     @view                   ; else none is modal
@done:
        pla
        rts
@found:
        pla
        ldy     #G_END
        sta     (target),y
        rts

; Where exec_view keeps what it puts back, from the stack pointer after
; it saved them (TSX): the command set at the bottom.
F_CURRENT       = $0101 + COMMAND_SET_SIZE
F_OWNER         = F_CURRENT + 2
F_OPTIONS       = F_OWNER + 2
F_VIEW          = F_OPTIONS + 1

; Points target at one of exec_view's saved pointers.
.macro LOAD_TARGET place
        tsx
        lda     place,x
        sta     target
        lda     place + 1,x
        sta     target+1
.endmacro

; ------------------------------------------------------------------------
; Runs the view target modally in the group self (TGroup::execView) as
; the current view until it ends. A view in no group is put in self
; meanwhile. The current view, command set and target's options are
; restored afterwards. It waits for the user, so the pointer is the arrow.
;
; @return A  the command it ended with
; ------------------------------------------------------------------------
exec_view:
        lda     #POINTER_ARROW
        jsr     pointer_set

        ; Saves the view, its options and owner, self's current view and
        ; the command set on the stack (the F_ places).
        lda     target+1
        pha
        lda     target
        pha
        ldy     #V_OPTIONS
        lda     (target),y
        pha
        ldy     #V_OWNER + 1
        lda     (target),y
        pha
        dey
        lda     (target),y
        pha
        ldy     #G_CURRENT + 1
        lda     (self),y
        pha
        dey
        lda     (self),y
        pha
        ldx     #<-COMMAND_SET_SIZE     ; up to 0: from the first byte
@save:
        lda     command_set + COMMAND_SET_SIZE - $100,x
        pha
        inx
        bne     @save

        ; Modal, and current; not selectable meanwhile.
        ldy     #V_OPTIONS
        lda     (target),y
        and     #$FF ^ OF_SELECTABLE
        sta     (target),y
        lda     #SF_MODAL
        jsr     set_it_of
        lda     #SELECT_ENTER
        jsr     set_current
        tsx
        lda     F_OWNER + 1,x
        bne     @run
        jsr     insert                  ; not selectable: target stays

@run:
        jsr     @modal                  ; target is still the view
        tay

        ; Out of self again, if it was put in; then its state and options
        ; as they were, self's current view, the command set and the stack.
        LOAD_TARGET F_VIEW              ; leaves X the stack pointer
        tya
        sta     F_VIEW + 1,x            ; the command: the last one pulled
        lda     F_OWNER + 1,x
        bne     @back
        jsr     remove
@back:
        lda     #SF_MODAL
        jsr     clear_it_of
        tsx
        lda     F_OPTIONS,x
        ldy     #V_OPTIONS
        sta     (target),y
        LOAD_TARGET F_CURRENT
        lda     #SELECT_LEAVE
        jsr     set_current

        ldx     #COMMAND_SET_SIZE - 1
@set:
        pla
        sta     command_set,x
        dex
        bpl     @set
        jsr     note_change
        .repeat 7
        pla                             ; the last: the command
        .endrepeat
        rts
@modal:
        jsr     with_target             ; the rest with self the view
        jmp     execute
