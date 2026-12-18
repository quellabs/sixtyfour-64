; The input line (docs/plan.md, "Step 6"), as Turbo Vision's TInputLine:
; one line of text, scrolled within its width, with arrows at the ends
; when there is more to the left or right.
;
; It is a reversed bar, white while it has the focus, with the cursor as
; a cell that is not reversed, blinking while nothing is typed. The keys: characters are put in at the
; cursor, DEL takes away the one before it, left and right move it, HOME
; goes to the start, CLR empties the line. A click puts the cursor there.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "controls.inc"

        .export input_line_class

        .importzp self, event
        .import view_handle_event, view_change_bounds, view_valid
        .import view_shutdown, clear_event, draw_view
        .import buf_at, buf_fill, buf_code, write_row
        .import mouse_rel, rel_x, focus_set_state
        .import cursor_start, cursor_stop, cursor_on

        .segment "RODATA"

input_line_class:
        .word   draw_input_line, input_handle_event, input_set_state
        .word   view_change_bounds, view_valid, view_shutdown

        .segment "BSS"

width:  .res 1                  ; self's width
column: .res 1                  ; the column being drawn
len:    .res 1                  ; the text's length and the cursor, while
pos:    .res 1                  ; a key changes them
pos_offset: .res 1              ; the cursor's offset in self
state_bit:  .res 1              ; input_set_state's arguments
state_on:   .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Draws the line: the characters shown, the arrows, and the cursor.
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
; Puts the characters from the first one shown on, as far as they go.
; ------------------------------------------------------------------------
put_characters:
        lda     #0
        sta     column
@char:
        lda     column
        cmp     width
        bcs     @done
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
        ldx     column
        sta     buf_code,x
        inc     column
        jmp     @char
@done:
        rts

; ------------------------------------------------------------------------
; Puts an arrow at the left end when the text goes on to the left, and at
; the right end when it goes on to the right.
; ------------------------------------------------------------------------
put_arrows:
        ldy     #IL_FIRST
        lda     (self),y
        beq     @right
        lda     #CH_ARROWLEFT | REVERSED
        sta     buf_code
@right:
        ; More after the last cell: length - first > width.
        ldy     #IL_LEN
        lda     (self),y
        ldy     #IL_FIRST
        sec
        sbc     (self),y
        cmp     width
        beq     @done
        bcc     @done
        ldx     width
        lda     #CH_ARROWRIGHT | REVERSED
        sta     buf_code - 1,x
@done:
        rts

; ------------------------------------------------------------------------
; An input line's state: with the focus its cursor blinks, without it
; there is none.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
input_set_state:
        sta     state_bit
        stx     state_on
        jsr     focus_set_state
        lda     state_bit
        cmp     #SF_FOCUSED
        bne     @done
        lda     state_on
        beq     @stop
        jmp     cursor_start
@stop:
        jmp     cursor_stop
@done:
        rts

; ------------------------------------------------------------------------
; Shows the cursor, while the line has the focus and the cursor is in its
; shown half of the blink: the cell at it not reversed.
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
; An input line's events (TInputLine::handleEvent): a click moves the
; cursor; the keys edit. Keys with C= are left to others.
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
        bcc     @done
        jmp     @changed

@click:
        ; The cursor at the cell clicked, but not past the end.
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
; Stores len and pos back, and moves the first character shown so that
; the cursor can be seen.
; ------------------------------------------------------------------------
store_text:
        lda     len
        ldy     #IL_LEN
        sta     (self),y
        lda     pos
        iny
        sta     (self),y                ; IL_POS

        ; Before the first shown: it becomes the first.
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
        sec
        sbc     width
        clc
        adc     #1
        sta     (self),y
@done:
        rts

; ------------------------------------------------------------------------
; Acts on a key, in len and pos and the characters.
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
        bcs     @not
        jmp     insert_char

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
@not:
        clc
        rts

; ------------------------------------------------------------------------
; Puts the character in A at the cursor, if there is room, moving the
; ones after it up.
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

        ; From the end down to the cursor, each one place up.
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
        jmp     @up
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
; Takes away the character at the cursor, moving the ones after it down.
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
        jmp     @down
@done:
        dec     len
        sec
        rts

; ------------------------------------------------------------------------
; Sets pos_offset: where the character at the cursor is in self.
;
; @return A  it
; ------------------------------------------------------------------------
set_pos_offset:
        lda     pos
        clc
        adc     #IL_DATA
        sta     pos_offset
        rts
