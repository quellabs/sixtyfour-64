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
        .include "overlay.inc"

        .export draw_static_text, draw_label, label_handle_event
        .export draw_button, button_handle_event
        .export put_marked, marked_length, key_matches, owner_phase
        .export field_to_r1, upper
        .import mouse_rel               ; view.s
        .export mark_ink, mark_hot, mark_bits, focus_set_state

        .importzp r0, r1, self, event
        .import view_handle_event, view_set_state, view_change_bounds
        .import view_valid, view_shutdown, view_draw
        .import clear_event, draw_view, select, contains_mouse
        .import post_command, command_enabled
        .import event_held              ; window.s
        .import is_focused              ; group.s
        .import call_method, redraw
        .import buf_at, buf_code, buf_color
        .import view_origin, origin_x   ; origin_y after it
        .import blank_row, fill_row, write_first_row, write_row_x, mark_end
        .import with_field, with_owner, rel_inside      ; view.s
        .import rel_x                   ; shared.s; rel_y after it
        .import overlay                 ; overlay.s

        .segment "BSS"

        OVERLAY OV_CONTROLS
        OV      mark_ink, 1             ; put_marked's colours and code bits; its
        OV      mark_hot, 1             ; end, mark_end, is view.s's
        OV      mark_bits, 1
        OV      colour, 1               ; put_marked's current colour
        OV      row, 1                  ; draw_static_text's
        OVERLAY_END OV_CLUSTER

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
        sta     @letter + 1
        lda     event + EVENT_CODE
        jsr     upper
@letter:
        cmp     #0                      ; the text's letter
        bne     @no

        .assert MOD_CBM = %100, error
        lda     event + EVENT_MODS
        lsr     a
        lsr     a
        lsr     a                       ; MOD_CBM
        bcs     @done
        jsr     owner_phase
        .if PH_POST_PROCESS <> 2 || PH_PRE_PROCESS >= 2 || PH_FOCUSED >= 2
        .error "key_matches needs the post-process phase as the last"
        .endif
        cmp     #PH_POST_PROCESS        ; C set only in that phase
@done:
        rts
@no:
        clc
        rts

; ------------------------------------------------------------------------
; The phase in which self's owner is passing on a focused event. Changes
; X and Y.
;
; @return A  PH_FOCUSED, PH_PRE_PROCESS or PH_POST_PROCESS
; ------------------------------------------------------------------------
owner_phase:
        jsr     with_owner              ; the rest with self the owner
        ldy     #G_PHASE
        lda     (self),y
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

static_row:
        ldy     #V_H
        lda     row
        cmp     (self),y
        bcs     static_done
        jsr     blank_row

        ; The line at text_at into the draw buffer, cut to the width
        ; (mark_end, from blank_row); text_at moves on to the next line,
        ; and stays at the 0 at the end.
        ldy     #0
static_char:
        lda     $FFFF,y                 ; text_at: the text from this row on
        beq     @end
        iny
        cmp     #KEY_RETURN
        beq     @end
        cpy     mark_end
        beq     @put
        bcs     static_char             ; past the width: left out
@put:
        and     #$FF ^ REVERSED         ; shifted letters: buf_text
        sta     buf_code - 1,y
        bpl     static_char             ; always: without that bit
@end:
        tya
        clc
        adc     text_at
        sta     text_at
        bcc     @write
        inc     text_at + 1
@write:
        ldx     row
        jsr     write_row_x
        inc     row
        bne     static_row              ; always
static_done:
        rts

text_at = static_char + 1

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
        bcc     label_done
@select:
        jsr     clear_event             ; taken, by the label
        ldy     #LB_LINK
        jsr     with_field              ; the rest with self its control
        jmp     select

@focus:
        ldy     #LB_LINK
        lda     (self),y
        cmp     event + EVENT_INFO
        bne     label_done
        iny
        lda     (self),y
        cmp     event + EVENT_INFO + 1
        bne     label_done

        ; cmReceivedFocus lights it (1), cmReleasedFocus not (0).
        .if CM_RELEASED_FOCUS <> CM_RECEIVED_FOCUS + 1
        .error "label_handle_event needs cmReleasedFocus after cmReceivedFocus"
        .endif
        lda     event + EVENT_COMMAND
        sec
        sbc     #CM_RECEIVED_FOCUS
        cmp     #2
        bcs     label_done
        eor     #1
        ldy     #LB_LIGHT
        sta     (self),y
redraw_self:                            ; also focus_set_state's, and a
        jmp     draw_view               ; button's
label_done:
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
        beq     redraw_self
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
        beq     redraw_self
        cmp     #CM_DEFAULT
        bne     @done
        ldy     #BT_FLAGS
        lda     (self),y
        lsr     a                       ; BF_DEFAULT
        bcs     @press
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
        ldy     #LB_TEXT
        jsr     field_to_r1
        lda     #0
        beq     put_title               ; always

; ------------------------------------------------------------------------
; Draws a button: a reversed bar with its title in the middle, and > and
; < at the ends of the default one. Grey when its command is disabled;
; else white with the focus, light blue without, its letter in the other
; one.
; ------------------------------------------------------------------------
draw_button:
        .assert BF_DEFAULT = 1, error
        jsr     enabled
        lda     #COLOR_GREY
        tax
        bcc     @inks
        jsr     is_focused
        beq     @plain                  ; 0 for light blue
        lda     #COLOR_WHITE ^ COLOR_LIGHTBLUE
@plain:
        eor     #COLOR_LIGHTBLUE
        tax
        eor     #COLOR_WHITE ^ COLOR_LIGHTBLUE  ; the other one
@inks:
        stx     mark_ink
        sta     mark_hot
        lda     #' ' | REVERSED
        jsr     fill_row                ; in the ink

        ldy     #BT_FLAGS
        lda     (self),y
        lsr     a                       ; BF_DEFAULT
        bcc     @title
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
put_title:                              ; draw_label's too, with A 0
        sta     mark_bits
        jsr     put_marked
        jmp     write_first_row

; ------------------------------------------------------------------------
; Tells whether the mouse in event is over self in either its up or its
; pressed place, as Turbo Vision's button counts its shadow as its own.
; The same in both states, so it does not flicker at the edges.
;
; @return A  1 when it is, else 0
; ------------------------------------------------------------------------
over_self:
        jsr     contains_mouse          ; rel_x and rel_y: the mouse in self
        bcs     @answer

        ; The other place: one cell left and up of a pressed button, so the
        ; mouse is 1 further right and down in it; right and down of an up
        ; one.
        ldy     #BT_DOWN
        lda     (self),y
        asl     a
        sbc     #0                      ; C clear: 1 when pressed, else -1
        ldx     #1
@axis:
        pha
        clc
        adc     rel_x,x
        sta     rel_x,x
        pla
        dex
        bpl     @axis
        jsr     rel_inside
@answer:                                ; C set when it is
        lda     #0
        rol     a
        rts

; ------------------------------------------------------------------------
; Shows self pressed (shadow off, one cell right and down) or not, and
; draws it at once.
;
; @param A  1 pressed, 0 not
; ------------------------------------------------------------------------
show_down:
        .assert V_Y = V_X + 1, error
        ldy     #BT_DOWN
        cmp     (self),y
        beq     @done
        sta     (self),y
        pha
        eor     #1                      ; the shadow: off when pressed
        tax
        lda     #SF_SHADOW              ; which has its old place, with
        METHOD  CLASS_SET_STATE         ; the shadow's, drawn again
        pla
        asl     a                       ; and C clear
        sbc     #0                      ; 1 when pressed, else -1
        ldy     #V_Y
@axis:
        pha                             ; a step down, then one right
        clc
        adc     (self),y
        sta     (self),y
        pla
        dey
        cpy     #V_X
        beq     @axis
        jsr     draw_view               ; its new place
        jmp     redraw                  ; now, not when the queue is empty
@done:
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
        jsr     event_held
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
        bne     press
@done:
        rts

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
        jsr     enabled
        bcc     press_done
        ldy     #BT_COMMAND
        lda     (self),y
        jmp     post_command
press_done:
        rts
