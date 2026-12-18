; Static text, label and button (docs/plan.md, "Step 6"), as Turbo
; Vision's TStaticText, TLabel and TButton; and what the controls share:
; texts with a shortcut letter marked by tildes, and the mouse in a view.
;
; The colours: text light blue, shortcut letters and what has the focus
; white, what cannot be used grey. A button is a reversed bar with a
; shadow; the default one has » and « at its ends. Pressed, it sinks into
; its shadow, as Turbo Vision's: one cell right and down, without it.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"
        .include "controls.inc"

        .export static_text_class, label_class, button_class, draw_static_text
        .export put_marked, marked_length, key_matches, owner_phase
        .export mouse_rel, rel_x, rel_y
        .export mark_ink, mark_hot, mark_bits, mark_end, focus_set_state

        .importzp r0, r1, self, event
        .import view_handle_event, view_set_state, view_change_bounds
        .import view_valid, view_shutdown, view_draw
        .import clear_event, draw_view, select, contains_mouse
        .import put_event, queue_get, command_enabled
        .import call_method, move_to, redraw
        .import buf_at, buf_fill, buf_code, buf_color, write_row
        .import view_origin, origin_x, origin_y

        .segment "RODATA"

static_text_class:
        .word   draw_static_text, view_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown
label_class:
        .word   draw_label, label_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown
button_class:
        .word   draw_button, button_handle_event, focus_set_state
        .word   view_change_bounds, view_valid, view_shutdown

        .segment "BSS"

mark_ink:   .res 1              ; put_marked's colours, code bits and end
mark_hot:   .res 1
mark_bits:  .res 1
mark_end:   .res 1
in_hot:     .res 1
key_want:   .res 1              ; key_matches'
rel_x:      .res 1              ; mouse_rel's: the mouse in self
rel_y:      .res 1
text_at:    .res 2              ; draw_static_text's
row:        .res 1
width:      .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Puts a text in the draw buffer from buf_at on, without its tildes: the
; letter between them in mark_hot, the rest in mark_ink, every code with
; mark_bits; not past mark_end. Moves buf_at past it.
;
; @param r1  the text
; ------------------------------------------------------------------------
put_marked:
        ldy     #0
        sty     in_hot
@char:
        lda     (r1),y
        beq     @done
        iny
        cmp     #'~'
        bne     @put
        lda     in_hot
        eor     #1
        sta     in_hot
        jmp     @char
@put:
        ldx     buf_at
        cpx     mark_end
        bcs     @done
        ora     mark_bits
        sta     buf_code,x
        lda     mark_ink
        ldx     in_hot
        beq     @ink
        lda     mark_hot
@ink:
        ldx     buf_at
        sta     buf_color,x
        inc     buf_at
        jmp     @char
@done:
        rts

; ------------------------------------------------------------------------
; The length of a text without its tildes.
;
; @param r1  the text
; @return A  it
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
; The shortcut letter of a text: the one after its first tilde, in
; capitals.
;
; @param r1  the text
; @return A  it, or 0 (Z set) when it has none
; ------------------------------------------------------------------------
hotkey:
        ldy     #0
@char:
        lda     (r1),y
        beq     @done
        iny
        cmp     #'~'
        bne     @char
        lda     (r1),y
        jmp     upper
@done:
        rts

; ------------------------------------------------------------------------
; A letter in capitals; anything else as it is.
;
; @param A  the character
; @return A  it, in capitals
; ------------------------------------------------------------------------
upper:
        cmp     #'a'
        bcc     @done
        cmp     #'z' + 1
        bcs     @done
        and     #$DF
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether event is the key of a text's shortcut letter: with C=, or
; alone while self's owner passes the event on after its current view
; (which did not take it: an input line takes letters).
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
; The phase self's owner is in, passing a focused event on: whether self
; gets it as the current view, or before or after it. Changes r0.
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
; A control's state: it is drawn again when it gets or loses the focus,
; which it shows.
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
; Points r1 at the text at offset Y of self.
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
; Fills the draw buffer across self's width with blanks in light blue,
; and starts it again at its first cell.
; ------------------------------------------------------------------------
blank_row:
        lda     #0
        sta     buf_at
        ldy     #V_W
        lda     (self),y
        sta     mark_end
        tay
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
        jsr     buf_fill
        lda     #0
        sta     buf_at
        rts

; ------------------------------------------------------------------------
; Writes the draw buffer across row 0 of self.
; ------------------------------------------------------------------------
write_first_row:
        ldy     #V_W
        lda     (self),y
        tay
        lda     #0
        tax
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
        ldy     #V_W
        lda     (self),y
        sta     width
        lda     #0
        sta     row

@row:
        ldy     #V_H
        lda     row
        cmp     (self),y
        bcs     @done
        jsr     blank_row
        jsr     put_line
        lda     #0
        ldx     row
        ldy     width
        jsr     write_row
        inc     row
        jmp     @row
@done:
        rts

; ------------------------------------------------------------------------
; Puts the line at text_at in the draw buffer, cut to the width, and moves
; text_at to the next line; at the end it stays there.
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
        cpy     width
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
        ; Its control gets or loses the focus?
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
; Draws a button: a reversed bar, white when it has the focus, grey when
; its command is disabled, with » and « at the ends of the default one,
; and its title in the middle.
; ------------------------------------------------------------------------
draw_button:
        jsr     button_colours
        lda     #0
        sta     buf_at
        ldy     #V_W
        lda     (self),y
        sta     mark_end
        tay
        lda     #' ' | REVERSED
        ldx     mark_ink
        jsr     buf_fill

        ldy     #BT_FLAGS
        lda     (self),y
        and     #BF_DEFAULT
        beq     @title
        lda     #CH_DEFAULT_L | REVERSED
        sta     buf_code
        ldx     mark_end
        lda     #CH_DEFAULT_R | REVERSED
        sta     buf_code - 1,x

@title:
        ; In the middle: (width - length) / 2, or 0.
        ldy     #BT_TITLE
        jsr     field_to_r1
        jsr     marked_length
        sta     width
        lda     mark_end
        sec
        sbc     width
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
        ldy     #BT_COMMAND
        lda     (self),y
        jsr     command_enabled
        bcs     @enabled
        lda     #COLOR_GREY
        sta     mark_ink
        sta     mark_hot
        rts
@enabled:
        ldx     #COLOR_WHITE
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @plain
        lda     #COLOR_WHITE
        ldx     #COLOR_LIGHTBLUE
        bne     @set
@plain:
        lda     #COLOR_LIGHTBLUE
@set:
        sta     mark_ink
        stx     mark_hot
        rts

; ------------------------------------------------------------------------
; A button's events (TButton::handleEvent): a click on it, SPACE or RETURN
; while it has the focus, or its letter press it; so does cmDefault when
; it is the default one. It is drawn again when the commands change.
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
; Follows the mouse until the button is let go: self is shown pressed
; while the pointer is on it, and pressed when it is let go on it.
; ------------------------------------------------------------------------
track_click:
        jsr     enabled
        bcs     @track
        rts
@track:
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
        jmp     @show

@up:
        jsr     over_self
        pha
        lda     #0
        jsr     show_down
        pla
        bne     @press
        rts
@press:
        jmp     press

; ------------------------------------------------------------------------
; Presses self from the keyboard: shown pressed for a moment first.
; ------------------------------------------------------------------------
key_press:
        jsr     enabled
        bcs     @press
        rts
@press:
        lda     #1
        jsr     show_down
        jsr     pause
        lda     #0
        jsr     show_down
        jmp     press

; ------------------------------------------------------------------------
; Tells whether the mouse in event is over self where it is let go or
; where it sinks to when pressed (one cell right and down), as Turbo
; Vision's button counts its shadow as its own. The same in both states,
; so it does not flicker at the edges.
;
; @return A  1 when it is, else 0
; ------------------------------------------------------------------------
over_self:
        jsr     contains_mouse
        bcs     @yes

        ; The other place: one cell left and up of a pressed button, right
        ; and down of one let go.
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
; Shows self pressed or not, and draws it at once: pressed, its shadow
; goes and it moves one cell right and down; let go, back.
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
        jmp     draw_now
@up:
        lda     #$FF
        jsr     move_by
        lda     #SF_SHADOW
        ldx     #1
        METHOD  CLASS_SET_STATE
        jmp     draw_now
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
; Draws the dirty parts now, not when the queue is next empty. Keeps
; self.
; ------------------------------------------------------------------------
draw_now:
        PUSH_SELF
        jsr     redraw
        POP_SELF
        rts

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
; Presses a button: puts its command in the queue, with the button as the
; info, if the command is enabled.
; ------------------------------------------------------------------------
press:
        ldy     #BT_COMMAND
        lda     (self),y
        pha
        jsr     command_enabled
        pla
        bcc     press_done
        sta     event + EVENT_COMMAND
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     self
        sta     event + EVENT_INFO
        lda     self+1
        sta     event + EVENT_INFO + 1
        jmp     put_event
press_done:
        rts
