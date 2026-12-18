; Dialogs and message boxes (docs/plan.md, "Step 6"), as Turbo Vision's
; TDialog and messageBox.
;
; A dialog is a window that runs modally on the desktop (dialog_run): in
; it RUN/STOP and its close box cancel, RETURN presses the default button,
; and cmOK, cmCancel, cmYes and cmNo end it with that command.
;
; message_box shows a text and one to three buttons in a dialog of the
; system's, sized to the text and centred on the desktop. There is one,
; as a message box runs modally: no second can open while it does.

        .include "hw.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"
        .include "window.inc"
        .include "controls.inc"

        .export dialog_class, dialog_run, message_box

        .importzp r0, r1, self, target, event
        .import window_handle_event, window_set_state, window_init, for_self
        .import view_draw, view_shutdown, group_change_bounds, group_valid
        .import message, msg_info, end_modal, exec_view, insert, select
        .import clear_event, the_desktop
        .import static_text_class, button_class, frame_class

        .segment "RODATA"

dialog_class:
        .word   view_draw, dialog_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown

; The message box's buttons for each MB_ value: how many, and where their
; commands start in commands.
button_counts:  .byte 1, 2, 2, 3
first_command:  .byte 0, 1, 3, 5
commands:       .byte CM_OK, CM_OK, CM_CANCEL, CM_YES, CM_NO
                .byte CM_YES, CM_NO, CM_CANCEL

; The buttons' titles, by command from CM_OK on.
button_titles:  .word ok_text, cancel_text, yes_text, no_text
ok_text:        .byte "O~K~", 0
cancel_text:    .byte "Cancel", 0
yes_text:       .byte "~Y~es", 0
no_text:        .byte "~N~o", 0

; The titles, by kind.
box_titles:     .word information, warning, error, confirmation
information:    .byte " Information ", 0
warning:        .byte " Warning ", 0
error:          .byte " Error ", 0
confirmation:   .byte " Confirm ", 0

buttons:        .word box_button1, box_button2, box_button3
BUTTONS = 3
BUTTON_W = 9                    ; a button's width, and the room between two
BUTTON_GAP = 2

        .segment "DATA"

; The message box. Sizes and places are set for each message.
box:            DIALOG 0, 0, 30, 8, information
box_text:       STATIC_TEXT 3, 2, 24, 1, 0
box_button1:    BUTTON 0, 0, BUTTON_W, ok_text, CM_OK, BF_DEFAULT
box_button2:    BUTTON 0, 0, BUTTON_W, cancel_text, CM_CANCEL, 0
box_button3:    BUTTON 0, 0, BUTTON_W, no_text, CM_NO, 0
box_made:       .byte 0         ; the views are put together

        .segment "BSS"

flags:      .res 1              ; message_box's
lines:      .res 1              ; the text's lines, and its longest one
longest:    .res 1
line_len:   .res 1
count:      .res 1              ; the buttons shown
command_at: .res 1
button:     .res 1
column:     .res 1
result:     .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Runs a dialog modally on the desktop, as the desktop's execView, and
; takes it off again. Keeps self.
;
; @param A  the dialog, low byte
; @param X  its high byte
; @return A  the command it ended with
; ------------------------------------------------------------------------
dialog_run:
        sta     target
        stx     target+1

        ; As new: not selected from an earlier run.
        ldy     #V_STATE
        lda     (target),y
        and     #$FF ^ (SF_SELECTED | SF_FOCUSED | SF_ACTIVE)
        sta     (target),y

        PUSH_SELF
        lda     the_desktop
        sta     self
        lda     the_desktop + 1
        sta     self+1
        jsr     exec_view
        tax
        POP_SELF
        txa
        rts

; ------------------------------------------------------------------------
; A dialog's events (TDialog::handleEvent): the close box of a modal one
; cancels; then the window's; then RUN/STOP cancels, RETURN presses the
; default button, and the commands that end a dialog end it.
; ------------------------------------------------------------------------
dialog_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @window
        lda     event + EVENT_COMMAND
        cmp     #CM_CLOSE
        bne     @window
        jsr     is_modal
        beq     @window
        jsr     for_self
        bne     @window
        lda     #CM_CANCEL
        sta     event + EVENT_COMMAND
@window:
        jsr     window_handle_event

        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        beq     @command
        cmp     #EV_KEY_DOWN
        bne     @done
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        lda     event + EVENT_CODE
        cmp     #KEY_RETURN
        beq     @default
        cmp     #KEY_STOP
        bne     @done
        lda     #CM_CANCEL
        bne     @end

@default:
        jsr     clear_event
        lda     #0
        sta     msg_info
        sta     msg_info + 1
        lda     #EV_BROADCAST
        ldx     #CM_DEFAULT
        jmp     message

@command:
        lda     event + EVENT_COMMAND
        cmp     #CM_OK
        bcc     @done
        cmp     #CM_NO + 1
        bcs     @done
@end:
        tax
        jsr     is_modal
        beq     @done
        txa
        pha
        jsr     clear_event
        pla
        jmp     end_modal
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether self runs modally. Keeps X.
;
; @return Z  clear when it does
; ------------------------------------------------------------------------
is_modal:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_MODAL
        rts

; ------------------------------------------------------------------------
; Shows a message in a message box, and waits for one of its buttons
; (messageBox). Keeps self.
;
; @param r1  the text: lines ended by RETURN, the last by 0, at most 32
;            characters long
; @param A   MB_OK, MB_OK_CANCEL, MB_YES_NO or MB_YES_NO_CANCEL, plus
;            MB_INFORMATION, MB_WARNING, MB_ERROR or MB_CONFIRMATION
; @return A  the command of the button: CM_OK, CM_CANCEL, CM_YES or CM_NO;
;            CM_CANCEL also for RUN/STOP and the close box
; ------------------------------------------------------------------------
message_box:
        sta     flags
        lda     r1
        sta     box_text + ST_TEXT
        lda     r1+1
        sta     box_text + ST_TEXT + 1
        jsr     measure
        jsr     make_box
        jsr     set_buttons
        jsr     lay_out
        jsr     set_title
        jsr     focus_first_button
        lda     #<box
        ldx     #>box
        jmp     dialog_run

; ------------------------------------------------------------------------
; Counts the lines of the text r1 and finds its longest.
; ------------------------------------------------------------------------
measure:
        lda     #1
        sta     lines
        lda     #0
        sta     longest
        sta     line_len
        tay
@char:
        lda     (r1),y
        beq     @done
        iny
        cmp     #KEY_RETURN
        bne     @more
        inc     lines
        lda     #0
        sta     line_len
        beq     @char
@more:
        inc     line_len
        lda     line_len
        cmp     longest
        bcc     @char
        sta     longest
        bcs     @char
@done:
        rts

; ------------------------------------------------------------------------
; Puts the message box's views together, the first time.
; ------------------------------------------------------------------------
make_box:
        lda     box_made
        bne     @done
        inc     box_made
        PUSH_SELF
        lda     #<box
        sta     self
        lda     #>box
        sta     self+1
        jsr     window_init
        lda     #<box_text
        ldx     #>box_text
        jsr     insert_view
        ldx     #0
@button:
        stx     button
        jsr     button_to_r0
        lda     r0
        ldx     r0+1
        jsr     insert_view
        ldx     button
        inx
        cpx     #BUTTONS
        bne     @button
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Inserts a view in the group self.
;
; @param A  the view, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
insert_view:
        sta     target
        stx     target+1
        jmp     insert

; ------------------------------------------------------------------------
; Points r0 at button X of the message box.
;
; @param X  0 to 2
; ------------------------------------------------------------------------
button_to_r0:
        txa
        asl     a
        tay
        lda     buttons,y
        sta     r0
        lda     buttons + 1,y
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; Gives the buttons their commands and titles for the flags, and hides the
; ones not used.
; ------------------------------------------------------------------------
set_buttons:
        lda     flags
        and     #3
        tax
        lda     button_counts,x
        sta     count
        lda     first_command,x
        sta     command_at
        lda     #0
        sta     button

@button:
        ldx     button
        jsr     button_to_r0
        ldy     #V_STATE
        lda     (r0),y
        and     #$FF ^ (SF_VISIBLE | SF_SELECTED | SF_FOCUSED)
        cpx     count
        bcs     @hidden
        ora     #SF_VISIBLE
@hidden:
        sta     (r0),y
        bcs     @next

        ; Its command, and the title that goes with it.
        txa
        clc
        adc     command_at
        tax
        lda     commands,x
        ldy     #BT_COMMAND
        sta     (r0),y
        sec
        sbc     #CM_OK
        asl     a
        tax
        lda     button_titles,x
        ldy     #BT_TITLE
        sta     (r0),y
        lda     button_titles + 1,x
        iny
        sta     (r0),y
@next:
        inc     button
        lda     button
        cmp     #BUTTONS
        bne     @button
        rts

; ------------------------------------------------------------------------
; Sizes the message box to its text and buttons, and centres it on the
; desktop: the text from row 2, a blank row, the buttons with their
; shadows, the frame.
; ------------------------------------------------------------------------
lay_out:
        ; The width: the text with 3 cells either side, or the buttons
        ; with 3 (the frame, a blank, and on the right the shadow),
        ; whichever is more; at most 38.
        ldx     count
        lda     #0
@buttons:
        clc
        adc     #BUTTON_W + BUTTON_GAP
        dex
        bne     @buttons
        sec
        sbc     #BUTTON_GAP
        sta     column                  ; the buttons' width
        clc
        adc     #6
        tax
        lda     longest
        clc
        adc     #6
        stx     button
        cmp     button
        bcs     @wide
        txa
@wide:
        cmp     #38
        bcc     @width
        lda     #38
@width:
        sta     box + V_W
        sta     box + W_FRAME + V_W

        ; The height, and the place.
        lda     lines
        clc
        adc     #6
        sta     box + V_H
        sta     box + W_FRAME + V_H
        lda     #40
        sec
        sbc     box + V_W
        lsr     a
        sta     box + V_X
        lda     #24
        sec
        sbc     box + V_H
        lsr     a
        sta     box + V_Y

        ; The text, and the buttons in the middle of the row under it.
        lda     box + V_W
        sec
        sbc     #6
        sta     box_text + V_W
        lda     lines
        sta     box_text + V_H
        jmp     place_buttons

; ------------------------------------------------------------------------
; Puts the buttons in a row, in the middle of the message box, under the
; text and a blank row. column holds their width.
; ------------------------------------------------------------------------
place_buttons:
        lda     box + V_W
        sec
        sbc     column
        sec
        sbc     #1                      ; the shadow, on the right
        lsr     a
        sta     column
        lda     #0
        sta     button
@button:
        ldx     button
        cpx     count
        beq     @done
        jsr     button_to_r0
        ldy     #V_X
        lda     column
        sta     (r0),y
        clc
        adc     #BUTTON_W + BUTTON_GAP
        sta     column
        lda     lines
        clc
        adc     #3
        iny
        sta     (r0),y                  ; V_Y
        inc     button
        jmp     @button
@done:
        rts

; ------------------------------------------------------------------------
; Gives the message box the title of its kind.
; ------------------------------------------------------------------------
set_title:
        lda     flags
        lsr     a
        lsr     a
        lsr     a
        and     #6
        tax
        lda     box_titles,x
        sta     box + W_TITLE
        lda     box_titles + 1,x
        sta     box + W_TITLE + 1
        rts

; ------------------------------------------------------------------------
; Makes the first button the message box's current view. Keeps self.
; ------------------------------------------------------------------------
focus_first_button:
        PUSH_SELF
        lda     #<box_button1
        sta     self
        lda     #>box_button1
        sta     self+1
        jsr     select
        POP_SELF
        rts
