; Events between views (docs/plan.md, "Step 3"), as Turbo Vision's
; TProgram and TGroup::execView: getting the next event (and drawing what
; is waiting while there is none), putting one back, sending a message to
; a view, the command set, and running a view modally until it ends.

        .include "view.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "request.inc"

        .export get_event, put_event, post_command, message, message_owner, msg_info
        .export enable_command, disable_command, command_enabled
        .export enable_all_commands, command_set, load_commands, save_commands
        .export execute, end_modal, exec_view
        .export cursor_start, cursor_stop, send_message
        .import pointer_set
        .import cursor_on               ; shared.s
        .export pending, io_deliver     ; for the tests

        .importzp r1, self, target, event, ticks
        .import queue_get, redraw, dirty_count, call_method, draw_view
        .import io_take_reply, ext_idle
        .import insert, remove, set_current, set_state_of

COMMAND_SET_SIZE = 32           ; a bit for each of the 256 commands

BLINK = 20                      ; frames between changes of the cursor

        .segment "BSS"

cursor_view:    .res 2          ; the view whose cursor blinks, or 0
blink_from:     .res 2          ; ticks at the last change

command_set:      .res COMMAND_SET_SIZE
commands_changed: .res 1        ; not 0 once the set changed
pending:          .res 1        ; not 0 when put_event left one
pending_event:    .res EVENT_SIZE
msg_info:         .res 2        ; message's info, both ways
msg_type:         .res 1
msg_command:      .res 1
handled:          .res 1
result:           .res 1        ; exec_view's

        .segment "CODE"

; ------------------------------------------------------------------------
; Delivers the oldest reply waiting (io.s), if there is one: its view
; (RQ_REPLY) gets CM_IO_DONE as a broadcast, with the request as the info.
; Called by get_event when there is no event. Keeps self.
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

        ; To its view.
        PUSH_SELF
        ldy     #RQ_REPLY
        lda     (r1),y
        sta     self
        iny
        lda     (r1),y
        sta     self+1
        lda     #EV_BROADCAST
        ldx     #CM_IO_DONE
        jsr     message
        POP_SELF
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Waits for the next event and puts it in event (TProgram::getEvent):
; first one put back with put_event, then the queue's. While there is
; none, a change of the command set is broadcast (cmCommandSetChanged),
; replies to requests are delivered to their views (CM_IO_DONE), the
; extensions do a piece of their work, and the parts of the screen
; waiting are drawn.
; ------------------------------------------------------------------------
get_event:
        lda     pending
        beq     @queue
        lda     #0
        sta     pending
        ldx     #EVENT_SIZE - 1
@copy:
        lda     pending_event,x
        sta     event,x
        dex
        bpl     @copy
        rts

@queue:
        jsr     queue_get
        bcc     @done
        lda     commands_changed
        beq     @idle
        lda     #0
        sta     commands_changed
        sta     event + EVENT_INFO
        sta     event + EVENT_INFO + 1
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_COMMAND_SET_CHANGED
        sta     event + EVENT_COMMAND
        rts

@idle:
        ; Replies to requests first, each as its own event; then a piece
        ; of the extensions' work.
        jsr     io_deliver
        bcs     get_event
        jsr     ext_idle
        jsr     blink
        lda     dirty_count
        beq     get_event
        jsr     redraw
        jmp     get_event
@done:
        rts

; ------------------------------------------------------------------------
; Shows the blinking cursor of self, which has the focus: steadily at
; first, then blinking while nothing happens. Keeps self.
; ------------------------------------------------------------------------
cursor_start:
        lda     self
        sta     cursor_view
        lda     self+1
        sta     cursor_view + 1
        lda     #1
        sta     cursor_on
        ; fall through

; ------------------------------------------------------------------------
; Notes the frame the cursor changed in.
; ------------------------------------------------------------------------
blink_now:
        lda     ticks
        sta     blink_from
        lda     ticks+1
        sta     blink_from + 1
        rts

; ------------------------------------------------------------------------
; Stops the blinking cursor, if it is self's. Keeps self.
; ------------------------------------------------------------------------
cursor_stop:
        lda     cursor_view
        cmp     self
        bne     @done
        lda     cursor_view + 1
        cmp     self+1
        bne     @done
        lda     #0
        sta     cursor_view + 1
@done:
        rts

; ------------------------------------------------------------------------
; Turns the blinking cursor on or off when its time has come, and has its
; view drawn again: through the dirty parts, so a view in front of it is
; never drawn over. Keeps self.
;
; The frames since the last change are counted in 16 bits and compared
; without sign, so a long wait without idling (a slow start, a disk read)
; only makes the next change come at once.
; ------------------------------------------------------------------------
blink:
        lda     cursor_view + 1
        beq     @done
        lda     ticks
        sec
        sbc     blink_from
        tax
        lda     ticks+1
        sbc     blink_from + 1
        bne     @change                 ; 256 frames or more
        cpx     #BLINK
        bcc     @done                   ; not yet

@change:
        lda     cursor_on
        eor     #1
        sta     cursor_on
        jsr     blink_now
        PUSH_SELF
        lda     cursor_view
        sta     self
        lda     cursor_view + 1
        sta     self+1
        jsr     draw_view
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Makes a command from self the next event get_event gives: EV_COMMAND,
; with self as its info (a button pressed, a frame's box clicked).
;
; @param A  the command
; ------------------------------------------------------------------------
post_command:
        sta     event + EVENT_COMMAND
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     self
        sta     event + EVENT_INFO
        lda     self+1
        sta     event + EVENT_INFO + 1
        ; Falls through to put_event.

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
        lda     #1
        sta     pending
        rts

; ------------------------------------------------------------------------
; Sends self an event at once, as message does, for the jump table.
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
; Sends self an event at once, through its handle_event (message()). The
; event being worked on is kept. Nothing happens when self is 0.
;
; @param A         the type: EV_COMMAND or EV_BROADCAST
; @param X         the command
; @param msg_info  the info; afterwards, the info the receiver left
; @return C        set when the receiver took the event
; ------------------------------------------------------------------------
message:
        sta     msg_type
        stx     msg_command
        lda     self
        ora     self+1
        bne     @send
        clc
        rts

@send:
        ldx     #EVENT_SIZE - 1
@save:
        lda     event,x
        pha
        dex
        bpl     @save

        lda     msg_type
        sta     event + EVENT_TYPE
        lda     msg_command
        sta     event + EVENT_COMMAND
        lda     msg_info
        sta     event + EVENT_INFO
        lda     msg_info + 1
        sta     event + EVENT_INFO + 1
        METHOD  CLASS_HANDLE_EVENT

        ; Taken when it was cleared.
        lda     event + EVENT_INFO
        sta     msg_info
        lda     event + EVENT_INFO + 1
        sta     msg_info + 1
        lda     event + EVENT_TYPE
        sta     handled

        ldx     #0
@restore:
        pla
        sta     event,x
        inx
        cpx     #EVENT_SIZE
        bne     @restore
        lda     handled
        beq     @taken
        clc
        rts
@taken:
        sec
        rts

; ------------------------------------------------------------------------
; Broadcasts a command to self's owner, with self as the info: how a view
; tells its owner it got or lost the focus.
;
; @param A  the command
; ------------------------------------------------------------------------
message_owner:
        tax
        lda     self
        sta     msg_info
        lda     self+1
        sta     msg_info + 1
        PUSH_SELF
        ldy     #V_OWNER
        lda     (self),y
        pha
        iny
        lda     (self),y
        sta     self+1
        pla
        sta     self
        lda     #EV_BROADCAST
        jsr     message
        POP_SELF
        rts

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
        lda     #1
@shift:
        dey
        bmi     @done
        asl     a
        bne     @shift
@done:
        rts

; ------------------------------------------------------------------------
; Enables a command, and notes the change.
;
; @param A  the command
; ------------------------------------------------------------------------
enable_command:
        jsr     command_bit
        pha
        ora     command_set,x
        jmp     store_bits

; ------------------------------------------------------------------------
; Disables a command, and notes the change.
;
; @param A  the command
; ------------------------------------------------------------------------
disable_command:
        jsr     command_bit
        eor     #$FF
        pha
        and     command_set,x
        ; fall through

; ------------------------------------------------------------------------
; Stores a byte of command_set, noting when it changed. The stack holds a
; byte to drop.
;
; @param A  the new byte
; @param X  its place
; ------------------------------------------------------------------------
store_bits:
        cmp     command_set,x
        beq     @same
        sta     command_set,x
        lda     #1
        sta     commands_changed
@same:
        pla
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
; Puts a command set in force, as a window does when it becomes the
; selected one, and notes the change.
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
        lda     #1
        sta     commands_changed
        rts

; ------------------------------------------------------------------------
; Keeps the command set in force, as a window does when it stops being
; the selected one.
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
        lda     #1
        sta     commands_changed
        rts

; ------------------------------------------------------------------------
; Runs the modal group self (TGroup::execute): gives it event after event
; until a view ends it (end_modal) with a command it agrees to.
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
; Ends the modal view that self is in (endModal): the first of self and
; its owners that runs modally.
;
; @param A  the command it ends with; not 0
; ------------------------------------------------------------------------
end_modal:
        tax
        lda     self
        sta     target
        lda     self+1
        sta     target+1

@view:
        lda     target
        ora     target+1
        beq     @done
        ldy     #V_STATE
        lda     (target),y
        and     #SF_MODAL
        bne     @found
        ldy     #V_OWNER
        lda     (target),y
        pha
        iny
        lda     (target),y
        sta     target+1
        pla
        sta     target
        jmp     @view
@found:
        txa
        ldy     #G_END
        sta     (target),y
@done:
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
; Runs the view target modally in the group self (TGroup::execView): it
; becomes the current view and gets every event until it ends. A view in
; no group is put in self meanwhile. The current view, the command set
; and target's options are as before afterwards. It waits for the user,
; so the pointer is the arrow meanwhile, whatever shape it had.
;
; @return A  the command it ended with
; ------------------------------------------------------------------------
exec_view:
        lda     #POINTER_ARROW
        jsr     pointer_set
        jsr     save_frame

        ; Modal, and current; not selectable meanwhile.
        ldy     #V_OPTIONS
        lda     (target),y
        and     #$FF ^ OF_SELECTABLE
        sta     (target),y
        lda     #SF_MODAL
        ldx     #1
        jsr     set_state_of
        lda     #SELECT_ENTER
        jsr     set_current
        tsx
        lda     F_OWNER + 1,x
        bne     @run
        jsr     insert

@run:
        LOAD_TARGET F_VIEW
        PUSH_SELF
        lda     target
        sta     self
        lda     target+1
        sta     self+1
        jsr     execute
        sta     result
        POP_SELF

        ; Out of self again, if it was put in.
        LOAD_TARGET F_VIEW
        tsx
        lda     F_OWNER + 1,x
        bne     @back
        jsr     remove
@back:
        jsr     restore_frame
        lda     result
        rts

; ------------------------------------------------------------------------
; exec_view's start: saves the view, its options and owner, self's current
; view and the command set on the stack, under the return address.
; ------------------------------------------------------------------------
save_frame:
        ; The return address, from under what is saved.
        pla
        sta     return_low
        pla
        sta     return_high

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
        ldx     #0
@set:
        lda     command_set,x
        pha
        inx
        cpx     #COMMAND_SET_SIZE
        bne     @set

        lda     return_high
        pha
        lda     return_low
        pha
        rts

; ------------------------------------------------------------------------
; exec_view's end: the old current view back, the view no longer modal,
; its options and the command set back, and the stack as it was.
; ------------------------------------------------------------------------
restore_frame:
        pla
        sta     return_low
        pla
        sta     return_high

        LOAD_TARGET F_CURRENT
        lda     #SELECT_LEAVE
        jsr     set_current
        LOAD_TARGET F_VIEW
        lda     #SF_MODAL
        ldx     #0
        jsr     set_state_of
        tsx
        lda     F_OPTIONS,x
        ldy     #V_OPTIONS
        sta     (target),y

        ldx     #COMMAND_SET_SIZE - 1
@set:
        pla
        sta     command_set,x
        dex
        bpl     @set
        lda     #1
        sta     commands_changed
        .repeat 7
        pla
        .endrepeat

        lda     return_high
        pha
        lda     return_low
        pha
        rts

        .segment "BSS"
return_low:  .res 1
return_high: .res 1
