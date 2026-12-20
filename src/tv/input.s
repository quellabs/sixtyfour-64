; The input line, as Turbo Vision's TInputLine: one line of text,
; scrolled within its width, with arrows at the ends when there is more.
;
; It is a reversed bar, white while it has the focus; the cursor is a
; cell that is not reversed. HOME goes to the start, CLR empties the line.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "controls.inc"

        .export draw_input_line, input_handle_event, input_set_state

        .importzp self, event
        .import view_handle_event, view_change_bounds, view_valid
        .import view_shutdown, clear_event, draw_view
        .import buf_at, buf_fill, buf_code, write_row
        .import mouse_rel, rel_x, focus_set_state
        .import cursor_start, cursor_stop, cursor_on

        .segment "RODATA"


        .segment "BSS"

width:  .res 1                  ; self's width
len:    .res 1                  ; working copies of IL_LEN and IL_POS
pos:    .res 1
pos_offset: .res 1              ; the cursor's offset in self

        .segment "CODE"

; ------------------------------------------------------------------------
; Draws the line: the characters shown, an arrow at each end the text
; goes on past, and the cursor.
; ------------------------------------------------------------------------
draw_input_line:
        ldy     #V_W
        lda     (self),y
        sta     width
        lda     #0
        sta     buf_at
        ldx     #COLOR_LIGHTBLUE
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @ink
        ldx     #COLOR_WHITE
@ink:
        ldy     width
        lda     #' ' | REVERSED
        jsr     buf_fill
        pha                             ; the ink, from buf_fill

        ; The characters shown, until the text or the width ends. When
        ; the text goes on past the width, X is the width.
        ldx     #0                      ; the column
@char:
        txa
        ldy     #IL_FIRST
        clc
        adc     (self),y
        ldy     #IL_LEN
        cmp     (self),y
        bcs     @shown
        cpx     width
        bcs     @left
        adc     #IL_DATA                ; C clear
        tay
        lda     (self),y
        ora     #REVERSED
        sta     buf_code,x
        inx
        bne     @char                   ; always
@shown:
        ldx     #0                      ; no right arrow

        ; The arrows: the left one when the first shown is not the first,
        ; then the right one when X is not 0.
@left:
        ldy     #IL_FIRST
        lda     (self),y
        beq     @right
        lda     #CH_ARROWLEFT | REVERSED
        sta     buf_code
@right:
        txa
        beq     @cursor
        lda     #CH_ARROWRIGHT | REVERSED
        sta     buf_code - 1,x

        ; The cursor, an unreversed cell, while the line has the focus (it
        ; is white) and the blink is in its shown half.
@cursor:
        pla
        cmp     #COLOR_WHITE
        bne     @write
        lda     cursor_on
        beq     @write
        ldy     #IL_POS
        lda     (self),y
        ldy     #IL_FIRST
        sec
        sbc     (self),y
        cmp     width
        bcs     @write
        tax
        lda     buf_code,x
        and     #$FF ^ REVERSED
        sta     buf_code,x
@write:
        lda     #0
        tax
        ldy     width
        jmp     write_row

; ------------------------------------------------------------------------
; An input line's state, and a memo's (classes.inc): the cursor blinks
; only while it has the focus.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
input_set_state:
        cmp     #SF_FOCUSED
        beq     @focus
        jmp     focus_set_state
@focus:
        txa
        pha                             ; X: 0 when cleared
        lda     #SF_FOCUSED
        jsr     focus_set_state
        pla
        beq     @stop
        jmp     cursor_start
@stop:
        jmp     cursor_stop

; ------------------------------------------------------------------------
; An input line's events (TInputLine::handleEvent). Keys with C= are left
; to others. A key or click acts on len and pos, working copies of the
; length and the cursor, and on the characters; then they are stored back.
; ------------------------------------------------------------------------
input_handle_event:
        jsr     view_handle_event
        ldy     #IL_LEN
        lda     (self),y
        sta     len
        iny
        lda     (self),y                ; IL_POS
        sta     pos

        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        beq     @key
        cmp     #EV_MOUSE_DOWN
        bne     @done

        ; The cursor to the cell clicked, at most the end.
        jsr     mouse_rel
        lda     rel_x
        ldy     #IL_FIRST
        clc
        adc     (self),y
        cmp     len
        bcc     @at
        lda     len
        bcs     @at                     ; always

@key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        lda     event + EVENT_CODE
        cmp     #KEY_DELETE
        beq     @delete
        cmp     #KEY_LEFT
        beq     @left
        cmp     #KEY_RIGHT
        beq     @right
        cmp     #KEY_HOME
        beq     @home
        cmp     #KEY_CLEAR
        beq     @clear
        cmp     #' '
        bcc     @done
        cmp     #127
        bcc     @insert
@done:
        rts

        ; The keys taken, each with C as the compare that chose it left it.
@left:
        lda     pos
        beq     @changed
        dec     pos
        bcs     @changed                ; always
@right:
        lda     pos
        cmp     len
        bcs     @changed
        inc     pos
        bcc     @changed                ; always
@clear:
        lda     #0
        sta     len
@home:
        lda     #0
@at:
        sta     pos

@changed:
        ; Then len and pos are stored back, scrolled so that the cursor
        ; is in sight, and the line is shown with the cursor steady.
        lda     len
        ldy     #IL_LEN
        sta     (self),y
        lda     pos
        iny
        sta     (self),y                ; IL_POS

        ; Before the first shown: it becomes first.
        ldy     #IL_FIRST
        cmp     (self),y
        bcs     @after
        sta     (self),y
        bcc     @shown                  ; always
@after:
        ; Past the last cell, pos - width not below first: first becomes
        ; pos - width + 1.
        ldy     #V_W
        sbc     (self),y                ; C set: pos - width
        bcc     @shown                  ; pos is less than width
        ldy     #IL_FIRST
        cmp     (self),y
        bcc     @shown
        adc     #0                      ; C set: + 1
        sta     (self),y
@shown:
        jsr     cursor_start            ; shown steadily while typing
        jsr     draw_view
        jmp     clear_event

@delete:
        ; The character before the cursor goes, each after it one place
        ; down.
        lda     pos
        beq     @changed
        dec     pos
        adc     #IL_DATA - 2            ; C set: the new cursor's offset
        tay
@down:
        iny
        tya
        sec
        sbc     #IL_DATA
        cmp     len
        bcs     @deleted
        lda     (self),y
        dey
        sta     (self),y
        iny
        bne     @down                   ; always
@deleted:
        dec     len
@taken:
        bcs     @changed                ; always

@insert:
        ; A character, if there is room: each one from the end down to
        ; the cursor one place up, and the character at the cursor.
        tax                             ; the character
        lda     len
        ldy     #IL_MAX
        cmp     (self),y
        bcs     @changed                ; full: taken all the same
        lda     pos
        adc     #IL_DATA                ; C clear
        sta     pos_offset
        lda     len
        adc     #IL_DATA                ; C clear
        tay
@up:
        cpy     pos_offset
        beq     @put
        dey
        lda     (self),y
        iny
        sta     (self),y
        dey
        bne     @up                     ; always: Y is past IL_DATA
@put:
        txa
        sta     (self),y
        inc     len
        inc     pos
        bcs     @taken                  ; always: C set by the last compare
