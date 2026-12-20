; Dialogs and message boxes, as Turbo Vision's TDialog and messageBox.
;
; There is only one message box dialog, as it runs modally: no second can
; open while it does.

        .include "hw.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"
        .include "window.inc"
        .include "controls.inc"

        .export dialog_run, message_box, dialog_handle_event

        .import dialog_class
        .importzp r0, r1, self, target, event
        .import window_handle_event, window_set_state, window_init, for_self
        .import view_draw, view_shutdown, group_change_bounds, group_valid
        .import message, msg_info, end_modal, exec_view, insert, select
        .import clear_event, the_desktop
        .import static_text_class, button_class, frame_class

        .segment "RODATA"


; For each MB_ value: how many buttons, and where their commands start
; (OK; OK, Cancel; Yes, No; Yes, No, Cancel).
button_counts:  .byte 1, 2, 2, 3
first_command:  .byte 0, 0, 2, 2
commands:       .byte CM_OK, CM_CANCEL, CM_YES, CM_NO, CM_CANCEL

; The buttons' titles, by command from CM_OK on.
button_titles:  .word ok_text, cancel_text, yes_text, no_text
ok_text:        .byte "O~K~", 0
cancel_text:    .byte "Cancel", 0
yes_text:       .byte "~Y~es", 0
no_text:        .byte "~N~o", 0

; The box titles, by kind.
box_titles:     .word information, warning, error, confirmation
information:    .byte " Information ", 0
warning:        .byte " Warning ", 0
error:          .byte " Error ", 0
confirmation:   .byte " Confirm ", 0

; The message box's views, in the order message_box inserts them.
views:          .word box_text
buttons:        .word box_button1, box_button2, box_button3
BUTTONS = 3
BUTTON_W = 9                    ; a button's width, and the room between two
BUTTON_GAP = 2

        .segment "DATA"

; The message box; sizes and places are set for each message.
box:            DIALOG 0, 0, 30, 8, information
box_text:       STATIC_TEXT 3, 2, 24, 1, 0
box_button1:    BUTTON 0, 0, BUTTON_W, ok_text, CM_OK, BF_DEFAULT
box_button2:    BUTTON 0, 0, BUTTON_W, cancel_text, CM_CANCEL, 0
box_button3:    BUTTON 0, 0, BUTTON_W, no_text, CM_NO, 0
box_made:       .byte 0         ; the views are inserted

        .segment "BSS"

flags:      .res 1              ; message_box's
lines:      .res 1              ; the text's lines, and its longest one
longest:    .res 1
line_len:   .res 1
count:      .res 1              ; the buttons shown
command_at: .res 1
button:     .res 1
column:     .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Runs a dialog modally on the desktop (the desktop's execView). Keeps self.
;
; @param A  the dialog, low byte
; @param X  its high byte
; @return A  the command it ended with
; ------------------------------------------------------------------------
dialog_run:
        sta     target
        stx     target+1

        ; Clear the selection left by an earlier run.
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
; A dialog's events (TDialog::handleEvent): in a modal one, the close box
; and RUN/STOP cancel, and cmOK to cmNo end it; RETURN presses the
; default button.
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
        jsr     clear_event             ; keeps X
        txa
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

        ; The text's lines, and its longest one.
        lda     #1
        sta     lines
        lda     #0
        sta     longest
        sta     line_len
        tay
@char:
        lda     (r1),y
        beq     @measured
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
@measured:

        ; The first time, the box's views are inserted.
        lda     box_made
        bne     @made
        inc     box_made
        PUSH_SELF
        lda     #<box
        sta     self
        lda     #>box
        sta     self+1
        jsr     window_init
        ldy     #0
@insert:
        lda     views,y
        sta     target
        lda     views + 1,y
        sta     target+1
        sty     button
        jsr     insert
        ldy     button
        iny
        iny
        cpy     #2 * (1 + BUTTONS)
        bne     @insert
        POP_SELF
@made:

        ; How many buttons, and where their commands start.
        lda     flags
        and     #3
        tax
        lda     button_counts,x
        sta     count
        lda     first_command,x
        sta     command_at

        ; The box is sized to its text and buttons, and centred on the
        ; desktop: the text from row 2, a blank row, the buttons with
        ; their shadows, the frame. The width: the text or the buttons,
        ; whichever is wider, with 3 cells either side (frame, blank, and
        ; the shadow); at most 38.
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
        cmp     longest
        bcs     @wide
        lda     longest
@wide:
        clc
        adc     #6
        cmp     #38
        bcc     @width
        lda     #38
@width:
        sta     box + V_W
        sta     box + W_FRAME + V_W
        sec
        sbc     #6
        sta     box_text + V_W

        lda     lines
        sta     box_text + V_H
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

        ; The buttons are centred in a row under the text and a blank
        ; row, less 1 for the shadow on the right.
        lda     box + V_W
        clc
        sbc     column
        lsr     a
        sta     column

        ; Each button gets its command, title and place, or is hidden.
        lda     #0
        sta     button
@button:
        ldx     button
        txa
        asl     a
        tay
        lda     buttons,y
        sta     r0
        lda     buttons + 1,y
        sta     r0+1
        ldy     #V_STATE
        lda     (r0),y
        and     #$FF ^ (SF_VISIBLE | SF_SELECTED | SF_FOCUSED)
        cpx     count
        bcs     @hidden
        ora     #SF_VISIBLE
@hidden:
        sta     (r0),y
        bcs     @next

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
@next:
        inc     button
        lda     button
        cmp     #BUTTONS
        bne     @button

        ; The title of its kind.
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

        ; The first button is the current view.
        PUSH_SELF
        lda     #<box_button1
        sta     self
        lda     #>box_button1
        sta     self+1
        jsr     select
        POP_SELF

        lda     #<box
        ldx     #>box
        jmp     dialog_run
