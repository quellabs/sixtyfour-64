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
        .include "overlay.inc"

        .export dialog_run, message_box, dialog_handle_event, make_box

        .import dialog_class
        .importzp r1, self, target, event
        .import window_handle_event, window_set_state, window_init, for_self
        .import view_draw, view_shutdown, group_change_bounds, group_valid
        .import message, msg_info, end_modal, exec_view, insert
        .import clear_event, with_desktop, select_target, full_owner
        .import with_view
        .import overlay                 ; overlay.s
        .import static_text_class, button_class, frame_class

        .segment "RODATA"

        ; dialog_handle_event shifts the state to find SF_MODAL.
        .assert SF_MODAL = $40, error

BUTTONS = 3
BUTTON_W = 9                    ; a button's width, and the room between two
BUTTON_GAP = 2

; For each MB_ value (OK; OK, Cancel; Yes, No; Yes, No, Cancel): where its
; buttons end, as an offset from the first; where their commands start;
; and how wide they are together.
.define SHOWN(n) n * BUTTON_SIZE
.define ROW(n) n * (BUTTON_W + BUTTON_GAP) - BUTTON_GAP
shown_end:      .byte SHOWN(1), SHOWN(2), SHOWN(2), SHOWN(3)
first_command:  .byte 0, 0, 2, 2
row_width:      .byte ROW(1), ROW(2), ROW(2), ROW(3)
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

        .segment "DATA"

; The message box; sizes and places are set for each message. The
; buttons follow each other, BUTTON_SIZE bytes apart.
box:            DIALOG 0, 0, 30, 8, information
box_text:       STATIC_TEXT 3, 2, 24, 1, 0
box_button1:    BUTTON 0, 0, BUTTON_W, ok_text, CM_OK, BF_DEFAULT
box_button2:    BUTTON 0, 0, BUTTON_W, cancel_text, CM_CANCEL, 0
box_button3:    BUTTON 0, 0, BUTTON_W, no_text, CM_NO, 0

BUTTON_SIZE = box_button2 - box_button1
.if box_button3 - box_button2 <> BUTTON_SIZE
        .error "message_box takes the buttons to be BUTTON_SIZE apart"
.endif

        .segment "BSS"

        OVERLAY OV_DIALOG
        OV      flags, 1                ; message_box's
        OV      lines, 1                ; the text's lines, and its longest one
        OV      longest, 1
        OV      shown, 1                ; where the buttons shown end
        OV      command_at, 1           ; the next button's command, in commands
        OV      column, 1
        OVERLAY_END OV_CONTROLS

        .segment "CODE"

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

        ; The text's lines, and its longest one; X counts the line's
        ; length.
        lda     #1
        sta     lines
        lda     #0
        sta     longest
        tax
        tay
@char:
        lda     (r1),y
        beq     @measured
        iny
        cmp     #KEY_RETURN
        bne     @more
        inc     lines
        ldx     #0
        beq     @char                   ; always
@more:
        inx
        cpx     longest
        bcc     @char
        stx     longest
        bcs     @char                   ; always
@measured:

        ; Where the buttons shown end, where their commands start, and
        ; how wide they are.
        lda     flags
        and     #3
        tax
        lda     shown_end,x
        sta     shown
        lda     first_command,x
        sta     command_at
        lda     row_width,x

        ; The box is sized to its text and buttons, and centred on the
        ; desktop: the text from row 2, a blank row, the buttons with
        ; their shadows, the frame. The width: the text or the buttons,
        ; whichever is wider, with 3 cells either side (frame, blank, and
        ; the shadow); at most 38.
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

        ; Each button gets its command, title and place, or is hidden. Y
        ; is the button's offset from the first.
        ldy     #0
@button:
        lda     box_button1 + V_STATE,y
        and     #$FF ^ (SF_VISIBLE | SF_SELECTED | SF_FOCUSED)
        cpy     shown
        bcs     @hidden
        ora     #SF_VISIBLE
@hidden:
        sta     box_button1 + V_STATE,y
        bcs     @next

        ldx     command_at
        inc     command_at
        lda     commands,x
        sta     box_button1 + BT_COMMAND,y
        asl     a                       ; C clear: the commands are small
        tax
        lda     button_titles - 2 * CM_OK,x
        sta     box_button1 + BT_TITLE,y
        lda     button_titles - 2 * CM_OK + 1,x
        sta     box_button1 + BT_TITLE + 1,y

        lda     column
        sta     box_button1 + V_X,y
        adc     #BUTTON_W + BUTTON_GAP  ; C clear, and after it too
        sta     column
        lda     lines
        adc     #3
        sta     box_button1 + V_Y,y
@next:
        tya
        clc
        adc     #BUTTON_SIZE
        tay
        cpy     #BUTTONS * BUTTON_SIZE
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
        lda     #<box_button1
        sta     target
        lda     #>box_button1
        sta     target+1
        jsr     select_target

        lda     #<box
        ldx     #>box
        ; fall through

; ------------------------------------------------------------------------
; Runs a dialog modally on the desktop (the desktop's execView). Keeps self.
;
; @param A  the dialog, low byte
; @param X  its high byte
; @return A  the command it ended with; CM_CANCEL at once while a full-screen
;            application runs, whose characters may be no letters
; ------------------------------------------------------------------------
dialog_run:
        ldy     full_owner
        bne     @cancel
        sta     target
        stx     target+1

        ; Clear the selection left by an earlier run.
        ldy     #V_STATE
        lda     (target),y
        and     #$FF ^ (SF_SELECTED | SF_FOCUSED | SF_ACTIVE)
        sta     (target),y

        jsr     with_desktop            ; the rest with self the desktop;
        jmp     exec_view               ; its A comes back
@cancel:
        lda     #CM_CANCEL
        rts

        .segment "ONCE"

; The message box's views, in the order message_box inserts them.
.define VIEWS box_text, box_button1, box_button2, box_button3
views_low:      .lobytes VIEWS
views_high:     .hibytes VIEWS

; ------------------------------------------------------------------------
; Puts the message box together: its frame, then its text and buttons.
; Keeps self. Called as the desktop starts (desk.s).
; ------------------------------------------------------------------------
make_box:
        lda     #<box
        ldx     #>box
        jsr     with_view               ; the rest with self the box
        jsr     window_init
        ldx     #0
@insert:
        lda     views_low,x
        sta     target
        lda     views_high,x
        sta     target+1
        txa
        pha
        jsr     insert
        pla
        tax
        inx
        cpx     #1 + BUTTONS
        bne     @insert
        rts

        .segment "CODE"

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
        ldy     #V_STATE
        lda     (self),y
        asl     a
        bpl     @window                 ; not SF_MODAL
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
        ldy     #V_STATE
        lda     (self),y
        asl     a
        bpl     @done                   ; not SF_MODAL
        jsr     clear_event             ; keeps X
        txa
        jmp     end_modal
@done:
        rts
