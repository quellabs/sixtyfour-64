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
; Draws the line.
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

        jsr     put_characters
        jsr     put_arrows
        jsr     put_cursor
        lda     #0
        tax
        ldy     width
        jmp     write_row

; ------------------------------------------------------------------------
; Puts the characters shown in the draw buffer.
; ------------------------------------------------------------------------
put_characters:
        ldx     #0                      ; the column
@char:
        cpx     width
        bcs     @done
        txa
        ldy     #IL_FIRST
        clc
        adc     (self),y
        ldy     #IL_LEN
        cmp     (self),y
        bcs     @done
        adc     #IL_DATA
        tay
        lda     (self),y
        ora     #REVERSED
        sta     buf_code,x
        inx
        bne     @char                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Puts an arrow at each end the text goes on past.
; ------------------------------------------------------------------------
put_arrows:
        ldy     #IL_FIRST
        lda     (self),y
        beq     @right
        lda     #CH_ARROWLEFT | REVERSED
        sta     buf_code
@right:
        ; Right arrow when length - first > width.
        ldy     #IL_LEN
        lda     (self),y
        ldy     #IL_FIRST
        sec
        sbc     (self),y
        clc
        sbc     width                   ; C set when more than width
        bcc     @done
        ldx     width
        lda     #CH_ARROWRIGHT | REVERSED
        sta     buf_code - 1,x
@done:
        rts

; ------------------------------------------------------------------------
; An input line's state, and a memo's (classes.inc): the cursor blinks
; only while it has the focus.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
input_set_state:
        tay
        txa
        pha                             ; X
        tya
        pha                             ; A
        jsr     focus_set_state
        pla
        tax                             ; the bit
        pla                             ; X as it came
        cpx     #SF_FOCUSED
        bne     @done
        tay                             ; X was 0: cleared
        beq     @stop
        jmp     cursor_start
@stop:
        jmp     cursor_stop
@done:
        rts

; ------------------------------------------------------------------------
; Shows the cursor as an unreversed cell, while the line has the focus
; and the blink is in its shown half.
; ------------------------------------------------------------------------
put_cursor:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @done
        lda     cursor_on
        beq     @done
        ldy     #IL_POS
        lda     (self),y
        ldy     #IL_FIRST
        sec
        sbc     (self),y
        cmp     width
        bcs     @done
        tax
        lda     buf_code,x
        and     #$FF ^ REVERSED
        sta     buf_code,x
@done:
        rts

; ------------------------------------------------------------------------
; An input line's events (TInputLine::handleEvent). Keys with C= are left
; to others.
; ------------------------------------------------------------------------
input_handle_event:
        jsr     view_handle_event
        jsr     load_text
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @click
        cmp     #EV_KEY_DOWN
        bne     @done
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        jsr     edit_key
        bcs     @changed
        rts

@click:
        ; The cursor to the cell clicked, at most the end.
        jsr     mouse_rel
        lda     rel_x
        ldy     #IL_FIRST
        clc
        adc     (self),y
        cmp     len
        bcc     @at
        lda     len
@at:
        sta     pos
@changed:
        jsr     store_text
        jsr     cursor_start            ; shown steadily while typing
        jsr     draw_view
        jmp     clear_event
@done:
        rts

; ------------------------------------------------------------------------
; Copies the length and the cursor into len and pos.
; ------------------------------------------------------------------------
load_text:
        ldy     #IL_LEN
        lda     (self),y
        sta     len
        iny
        lda     (self),y                ; IL_POS
        sta     pos
        rts

; ------------------------------------------------------------------------
; Stores len and pos back, and scrolls so that the cursor is in sight.
; ------------------------------------------------------------------------
store_text:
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
        rts
@after:
        ; Past the last cell: first = pos - width + 1.
        ldy     #V_W
        lda     (self),y
        sta     width
        lda     pos
        ldy     #IL_FIRST
        sec
        sbc     (self),y
        cmp     width
        bcc     @done
        lda     pos
        sbc     width                   ; C set: pos is width or more
        adc     #0                      ; C still set: + 1
        sta     (self),y
@done:
        rts

; ------------------------------------------------------------------------
; Acts on a key, on len, pos and the characters.
;
; @return C  set when it took the key
; ------------------------------------------------------------------------
edit_key:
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
        bcc     @not
        cmp     #127
        bcc     insert_char
@not:
        clc
        rts

@delete:
        lda     pos
        beq     @taken
        dec     pos
        jmp     delete_char
@left:
        lda     pos
        beq     @taken
        dec     pos
        sec
        rts
@right:
        lda     pos
        cmp     len
        bcs     @taken
        inc     pos
        sec
        rts
@clear:
        lda     #0
        sta     len
@home:
        lda     #0
        sta     pos
@taken:
        sec
        rts

; ------------------------------------------------------------------------
; Inserts a character at the cursor, if there is room.
;
; @param A  the character
; @return C  set: the key is taken
; ------------------------------------------------------------------------
insert_char:
        pha
        lda     len
        ldy     #IL_MAX
        cmp     (self),y
        bcs     @full

        ; Each one from the end down to the cursor one place up.
        jsr     set_pos_offset
        lda     len
        clc
        adc     #IL_DATA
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
        pla
        sta     (self),y
        inc     len
        inc     pos
        sec
        rts
@full:
        pla
        sec
        rts

; ------------------------------------------------------------------------
; Deletes the character at the cursor.
;
; @return C  set: the key is taken
; ------------------------------------------------------------------------
delete_char:
        jsr     set_pos_offset
        tay
@down:
        iny
        tya
        sec
        sbc     #IL_DATA
        cmp     len
        bcs     @done
        lda     (self),y
        dey
        sta     (self),y
        iny
        bne     @down                   ; always
@done:
        dec     len
        sec
        rts

; ------------------------------------------------------------------------
; Sets pos_offset to the cursor's character's offset in self.
;
; @return A  pos_offset
; ------------------------------------------------------------------------
set_pos_offset:
        lda     pos
        clc
        adc     #IL_DATA
        sta     pos_offset
        rts
