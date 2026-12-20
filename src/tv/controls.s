; Static text, label and button, as Turbo Vision's TStaticText, TLabel
; and TButton; and what the controls share: texts with a shortcut letter
; between tildes, and the mouse in a view.
;
; Colours: text light blue, shortcut letters and the focus white, what
; cannot be used grey. Pressed, a button sinks into its shadow, as Turbo
; Vision's: one cell right and down, without the shadow.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"
        .include "controls.inc"

        .export draw_static_text, draw_label, label_handle_event
        .export draw_button, button_handle_event
        .export put_marked, marked_length, key_matches, owner_phase
        .export field_to_r1, upper
        .export mouse_rel
        .import rel_x, rel_y            ; shared.s
        .export mark_ink, mark_hot, mark_bits, mark_end, focus_set_state

        .importzp r0, r1, self, event
        .import view_handle_event, view_set_state, view_change_bounds
        .import view_valid, view_shutdown, view_draw
        .import clear_event, draw_view, select, contains_mouse
        .import post_command, queue_get, command_enabled
        .import call_method, move_to, redraw
        .import buf_at, buf_fill, buf_code, buf_color, write_row
        .import view_origin, origin_x, origin_y

        .segment "RODATA"


        .segment "BSS"

mark_ink:   .res 1              ; put_marked's colours, code bits and end
mark_hot:   .res 1
mark_bits:  .res 1
mark_end:   .res 1
colour:     .res 1              ; put_marked's current colour
key_want:   .res 1              ; key_matches'
text_at:    .res 2              ; draw_static_text's
row:        .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Puts a text in the draw buffer at buf_at, without its tildes: the letter
; between them in mark_hot, the rest in mark_ink, every code ORed with
; mark_bits, stopping at mark_end. Moves buf_at past it.
;
; @param r1  the text
; ------------------------------------------------------------------------
put_marked:
        lda     mark_ink
        sta     colour
        ldy     #0
@char:
        lda     (r1),y
        beq     @done
        iny
        cmp     #'~'
        bne     @put
        lda     colour                  ; a tilde swaps the colours
        eor     mark_ink
        eor     mark_hot
        sta     colour
        bcs     @char                   ; always: C set by the cmp
@put:
        ldx     buf_at
        cpx     mark_end
        bcs     @done
        ora     mark_bits
        sta     buf_code,x
        lda     colour
        sta     buf_color,x
        inc     buf_at
        bcc     @char                   ; always: C clear by the cpx
@done:
        rts

; ------------------------------------------------------------------------
; @param r1  a text
; @return A  its length without its tildes
; ------------------------------------------------------------------------
marked_length:
        ldy     #0
        ldx     #0
@char:
        lda     (r1),y
        beq     @done
        iny
        cmp     #'~'
        beq     @char
        inx
        bne     @char
@done:
        txa
        rts

; ------------------------------------------------------------------------
; The shortcut letter of a text: the one after its first tilde.
;
; @param r1  the text
; @return A  the letter in capitals, or 0 (Z set) when it has none
; ------------------------------------------------------------------------
hotkey:
        ldy     #0
@char:
        lda     (r1),y
        beq     upper_done
        iny
        cmp     #'~'
        bne     @char
        lda     (r1),y
        ; fall through

; ------------------------------------------------------------------------
; @param A  a character
; @return A  it in capitals, if a letter
; ------------------------------------------------------------------------
upper:
        cmp     #'a'
        bcc     upper_done
        cmp     #'z' + 1
        bcs     upper_done
        and     #$DF
upper_done:                             ; also hotkey's, with Z set
        rts

; ------------------------------------------------------------------------
; Tells whether event is a text's shortcut key: with C=, or alone in the
; post-process phase, so a current input line gets plain letters first.
;
; @param r1  the text
; @return C  set when it is
; ------------------------------------------------------------------------
key_matches:
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @no
        jsr     hotkey
        beq     @no
        sta     key_want
        lda     event + EVENT_CODE
        jsr     upper
        cmp     key_want
        bne     @no

        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @yes
        jsr     owner_phase
        cmp     #PH_POST_PROCESS
        bne     @no
@yes:
        sec
        rts
@no:
        clc
        rts

; ------------------------------------------------------------------------
; The phase in which self's owner is passing on a focused event. Changes r0.
;
; @return A  PH_FOCUSED, PH_PRE_PROCESS or PH_POST_PROCESS
; ------------------------------------------------------------------------
owner_phase:
        ldy     #V_OWNER
        lda     (self),y
        sta     r0
        iny
        lda     (self),y
        sta     r0+1
        ldy     #G_PHASE
        lda     (r0),y
        rts

; ------------------------------------------------------------------------
; Sets rel_x and rel_y to the mouse in event, from self's top left.
; ------------------------------------------------------------------------
mouse_rel:
        jsr     view_origin
        lda     event + EVENT_COLUMN
        sec
        sbc     origin_x
        sta     rel_x
        lda     event + EVENT_ROW
        sec
        sbc     origin_y
        sta     rel_y
        rts

; ------------------------------------------------------------------------
; A control's state: it is redrawn when it gets or loses the focus.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
focus_set_state:
        pha
        jsr     view_set_state
        pla
        cmp     #SF_FOCUSED
        bne     @done
        jmp     draw_view
@done:
        rts

; ------------------------------------------------------------------------
; Points r1 at the pointer at offset Y of self (a text, a list).
;
; @param Y  the field
; ------------------------------------------------------------------------
field_to_r1:
        lda     (self),y
        sta     r1
        iny
        lda     (self),y
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Fills the draw buffer across self's width with light blue blanks, or
; (fill_row) with the cell in A and X, and sets buf_at and mark_end to its
; start and self's width.
;
; @param A  the screen code (fill_row)
; @param X  its colour (fill_row)
; ------------------------------------------------------------------------
blank_row:
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
fill_row:
        pha
        lda     #0
        sta     buf_at
        ldy     #V_W
        lda     (self),y
        sta     mark_end
        tay
        pla
        jsr     buf_fill
        lda     #0
        sta     buf_at
        rts

; ------------------------------------------------------------------------
; Writes the draw buffer across row 0 of self, or (write_row_x) row X.
; ------------------------------------------------------------------------
write_first_row:
        ldx     #0
write_row_x:
        ldy     #V_W
        lda     (self),y
        tay
        lda     #0
        jmp     write_row

; ------------------------------------------------------------------------
; Draws static text: a line a row, each cut to the width.
; ------------------------------------------------------------------------
draw_static_text:
        ldy     #ST_TEXT
        lda     (self),y
        sta     text_at
        iny
        lda     (self),y
        sta     text_at + 1
        lda     #0
        sta     row

@row:
        ldy     #V_H
        lda     row
        cmp     (self),y
        bcs     @done
        jsr     blank_row
        jsr     put_line
        ldx     row
        jsr     write_row_x
        inc     row
        bne     @row                    ; always
@done:
        rts

; ------------------------------------------------------------------------
; Puts the line at text_at in the draw buffer, cut to the width (mark_end,
; from blank_row), and moves text_at to the next line; at the 0 at the end
; it stays.
; ------------------------------------------------------------------------
put_line:
        lda     text_at
        sta     r1
        lda     text_at + 1
        sta     r1+1
        ldy     #0
@char:
        lda     (r1),y
        beq     @end
        iny
        cmp     #KEY_RETURN
        beq     @end
        cpy     mark_end
        beq     @put
        bcs     @char                   ; past the width: left out
@put:
        sta     buf_code - 1,y
        jmp     @char

@end:
        tya
        clc
        adc     text_at
        sta     text_at
        bcc     @done
        inc     text_at + 1
@done:
        rts

; ------------------------------------------------------------------------
; Draws a label: its text, white while its control has the focus.
; ------------------------------------------------------------------------
draw_label:
        jsr     blank_row
        lda     #COLOR_WHITE
        sta     mark_hot
        ldy     #LB_LIGHT
        lda     (self),y
        bne     @ink
        lda     #COLOR_LIGHTBLUE
@ink:
        sta     mark_ink
        lda     #0
        sta     mark_bits
        ldy     #LB_TEXT
        jsr     field_to_r1
        jsr     put_marked
        jmp     write_first_row

; ------------------------------------------------------------------------
; A label's events (TLabel::handleEvent): a click or its letter selects
; its control; it lights up while that control has the focus.
; ------------------------------------------------------------------------
label_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @select
        cmp     #EV_BROADCAST
        beq     @focus
        ldy     #LB_TEXT
        jsr     field_to_r1
        jsr     key_matches
        bcc     @done
@select:
        jsr     select_link
        jmp     clear_event

@focus:
        ldy     #LB_LINK
        lda     (self),y
        cmp     event + EVENT_INFO
        bne     @done
        iny
        lda     (self),y
        cmp     event + EVENT_INFO + 1
        bne     @done
        ldx     #1
        lda     event + EVENT_COMMAND
        cmp     #CM_RECEIVED_FOCUS
        beq     @light
        ldx     #0
        cmp     #CM_RELEASED_FOCUS
        bne     @done
@light:
        txa
        ldy     #LB_LIGHT
        sta     (self),y
        jmp     draw_view
@done:
        rts

; ------------------------------------------------------------------------
; Selects a label's control.
; ------------------------------------------------------------------------
select_link:
        PUSH_SELF
        ldy     #LB_LINK
        lda     (self),y
        tax
        iny
        lda     (self),y
        sta     self+1
        stx     self
        jsr     select
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Draws a button: a reversed bar with its title in the middle, and > and
; < at the ends of the default one.
; ------------------------------------------------------------------------
draw_button:
        jsr     button_colours
        lda     #' ' | REVERSED
        ldx     mark_ink
        jsr     fill_row

        ldy     #BT_FLAGS
        lda     (self),y
        and     #BF_DEFAULT
        beq     @title
        lda     #'>' | REVERSED
        sta     buf_code
        ldx     mark_end
        lda     #'<' | REVERSED
        sta     buf_code - 1,x

@title:
        ; In the middle: (width - length) / 2, or 0.
        ldy     #BT_TITLE
        jsr     field_to_r1
        jsr     marked_length
        eor     #$FF                    ; mark_end less it
        sec
        adc     mark_end
        bcs     @fits
        lda     #0
@fits:
        lsr     a
        sta     buf_at
        lda     #REVERSED
        sta     mark_bits
        jsr     put_marked
        jmp     write_first_row

; ------------------------------------------------------------------------
; Sets a button's colours: grey when its command is disabled; else white
; with the focus, light blue without, its letter in the other one.
; ------------------------------------------------------------------------
button_colours:
        jsr     enabled
        bcs     @enabled
        lda     #COLOR_GREY
        sta     mark_ink
        sta     mark_hot
        rts
@enabled:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @plain
        lda     #COLOR_WHITE
        bne     @set
@plain:
        lda     #COLOR_LIGHTBLUE
@set:
        sta     mark_ink
        eor     #COLOR_WHITE ^ COLOR_LIGHTBLUE  ; the other one
        sta     mark_hot
        rts

; ------------------------------------------------------------------------
; A button's events (TButton::handleEvent): a click, SPACE or RETURN with
; the focus, its letter, or cmDefault for the default one press it. It is
; redrawn when the command set changes.
; ------------------------------------------------------------------------
button_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @click
        cmp     #EV_BROADCAST
        beq     @broadcast
        cmp     #EV_KEY_DOWN
        bne     @done

        ; SPACE or RETURN, while it is the current view.
        jsr     owner_phase
        cmp     #PH_FOCUSED
        bne     @letter
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @letter
        lda     event + EVENT_CODE
        cmp     #' '
        beq     @press
        cmp     #KEY_RETURN
        beq     @press
@letter:
        ldy     #BT_TITLE
        jsr     field_to_r1
        jsr     key_matches
        bcc     @done
@press:
        jsr     key_press
        jmp     clear_event

@click:
        jsr     track_click
        jmp     clear_event

@broadcast:
        lda     event + EVENT_COMMAND
        cmp     #CM_COMMAND_SET_CHANGED
        beq     @redraw
        cmp     #CM_DEFAULT
        bne     @done
        ldy     #BT_FLAGS
        lda     (self),y
        and     #BF_DEFAULT
        bne     @press
@done:
        rts
@redraw:
        jmp     draw_view

; ------------------------------------------------------------------------
; Follows the mouse until the button is let go, showing self pressed while
; the pointer is on it; let go on it, presses it.
; ------------------------------------------------------------------------
track_click:
        jsr     enabled
        bcc     @done
        lda     #1
@show:
        jsr     show_down
@event:
        jsr     queue_get
        bcs     @event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_UP
        beq     @up
        cmp     #EV_MOUSE_MOVE
        bne     @event
        jsr     over_self
        bpl     @show                   ; always: A is 0 or 1

@up:
        jsr     over_self
        pha
        lda     #0
        jsr     show_down
        pla
        beq     @done
        jmp     press
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the mouse in event is over self in either its up or its
; pressed place, as Turbo Vision's button counts its shadow as its own.
; The same in both states, so it does not flicker at the edges.
;
; @return A  1 when it is, else 0
; ------------------------------------------------------------------------
over_self:
        jsr     contains_mouse
        bcs     @yes

        ; The other place: one cell left and up of a pressed button, right
        ; and down of an up one.
        ldy     #BT_DOWN
        lda     (self),y
        beq     @down
        inc     event + EVENT_COLUMN
        inc     event + EVENT_ROW
        jsr     contains_mouse
        dec     event + EVENT_COLUMN
        dec     event + EVENT_ROW
        jmp     @answer
@down:
        dec     event + EVENT_COLUMN
        dec     event + EVENT_ROW
        jsr     contains_mouse
        inc     event + EVENT_COLUMN
        inc     event + EVENT_ROW
@answer:
        lda     #0
        rol     a
        rts
@yes:
        lda     #1
        rts

; ------------------------------------------------------------------------
; Shows self pressed (shadow off, one cell right and down) or not, and
; draws it at once.
;
; @param A  1 pressed, 0 not
; ------------------------------------------------------------------------
show_down:
        ldy     #BT_DOWN
        cmp     (self),y
        beq     @done
        sta     (self),y
        tax
        beq     @up

        lda     #SF_SHADOW
        ldx     #0
        METHOD  CLASS_SET_STATE
        lda     #1
        jsr     move_by
        jmp     redraw                  ; now, not when the queue is empty
@up:
        lda     #$FF
        jsr     move_by
        lda     #SF_SHADOW
        ldx     #1
        METHOD  CLASS_SET_STATE
        jmp     redraw                  ; now, not when the queue is empty
@done:
        rts

; ------------------------------------------------------------------------
; Moves self by a step right and down, or left and up.
;
; @param A  1 or $FF (-1)
; ------------------------------------------------------------------------
move_by:
        pha
        ldy     #V_Y
        clc
        adc     (self),y
        tax
        pla
        ldy     #V_X
        clc
        adc     (self),y
        jmp     move_to

; ------------------------------------------------------------------------
; Waits about a tenth of a second (100,000 cycles).
; ------------------------------------------------------------------------
pause:
        ldy     #78
@outer:
        ldx     #0
@inner:
        dex
        bne     @inner
        dey
        bne     @outer
        rts

; ------------------------------------------------------------------------
; Tells whether self's command is enabled.
;
; @return C  set when it is
; ------------------------------------------------------------------------
enabled:
        ldy     #BT_COMMAND
        lda     (self),y
        jmp     command_enabled

; ------------------------------------------------------------------------
; Presses self from the keyboard, shown pressed for a moment first.
; ------------------------------------------------------------------------
key_press:
        jsr     enabled
        bcc     press_done
        lda     #1
        jsr     show_down
        jsr     pause
        lda     #0
        jsr     show_down
        ; fall through

; ------------------------------------------------------------------------
; Presses a button: posts its command, with the button as the info, if
; the command is enabled.
; ------------------------------------------------------------------------
press:
        ldy     #BT_COMMAND
        lda     (self),y
        pha
        jsr     command_enabled
        pla
        bcc     press_done
        jmp     post_command
press_done:
        rts
