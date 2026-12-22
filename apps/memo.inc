; Notepad's text editor, after Turbo Vision's TMemo: multi-line text to
; edit in a view. The text is a block of M_SIZE bytes at M_TEXT, holding
; M_LENGTH bytes, lines ended by RETURN (13); notepad.s holds it there
; (hold) around every call into this file.
;
; It shows the text from the line at M_TOP and column M_LEFT, and keeps
; the cursor (M_CURSOR, an offset in the text) in sight. HOME goes to the
; start of the line, CLR to the start of the text. Each change sets
; M_CHANGED, which notepad.s clears once it has saved the text; after
; putting new text in, it calls memo_reset.
;
; It has a vertical scroll bar (M_BAR, a SCROLLBAR widget view): its value
; is the first line shown, its highest the lines less the rows shown.
; Moving it moves the lines shown and leaves the cursor where it was.
;
; The record's fields are copied into the variables below while an event
; is worked on, and back after.

; Its record.
M_TEXT          = VIEW_SIZE     ; 2: the text (while it is held)
M_SIZE          = VIEW_SIZE + 2 ; 2: its size: the most bytes it holds
M_LENGTH        = VIEW_SIZE + 4 ; 2: how many it holds
M_CURSOR        = VIEW_SIZE + 6 ; 2: the cursor, 0 to M_LENGTH
M_TOP           = VIEW_SIZE + 8 ; 2: the first line shown, as an offset
M_LEFT          = VIEW_SIZE + 10 ; 1: the first column shown
M_CHANGED       = VIEW_SIZE + 11 ; 1: not 0 once the text was changed
M_BAR           = VIEW_SIZE + 12 ; 2: its vertical scroll bar (SCROLLBAR)

RETURN          = KEY_RETURN

        .segment "BSS"

; The record's fields, in its order.
text:       .res 2
size:       .res 2
length:     .res 2
cursor:     .res 2
top:        .res 2
left:       .res 1
changed:    .res 1
bar:        .res 2
FIELDS = * - text

pos:        .res 2              ; an offset in the text, being worked on
column:     .res 1              ; a column, or a count of lines
width:      .res 1              ; the view's size
height:     .res 1
row:        .res 1              ; draw_memo's
lines:      .res 2              ; set_bar's: RETURNs counted
span:       .res 2              ; bytes still to count

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the memo on new text: cursor and view at its start, nothing
; changed; and draws it. Called with self the memo.
; ------------------------------------------------------------------------
memo_reset:
        lda     #0
        ldy     #M_CURSOR
@clear:
        sta     (self),y
        iny
        cpy     #M_CHANGED + 1
        bne     @clear
        jsr     load_fields
        jsr     set_bar
        jmp     draw_view

; ------------------------------------------------------------------------
; Sets the scroll bar: value the first line shown, highest the lines less
; the rows (or 0), a page the rows less one.
; ------------------------------------------------------------------------
set_bar:
        lda     text
        sta     r0
        lda     text + 1
        sta     r0 + 1
        lda     #0
        sta     lines
        sta     lines + 1
        lda     top
        sta     span
        lda     top + 1
        sta     span + 1
        jsr     count_lines
        lda     lines                   ; the first line shown, kept
        sta     pos
        lda     lines + 1
        sta     pos + 1
        lda     length
        sec
        sbc     top
        sta     span
        lda     length + 1
        sbc     top + 1
        sta     span + 1
        jsr     count_lines

        ; Highest: RETURNs plus one, less the rows; that is, the RETURNs
        ; less a page (the rows less one, which SB_SET gets in Y).
        ldy     height
        dey
        sty     r1
        lda     lines
        sec
        sbc     r1
        sta     r1
        lda     lines + 1
        sbc     #0
        sta     r1 + 1
        bcs     @call
        lda     #0
        sta     r1
        sta     r1 + 1
@call:
        PUSH_SELF
        lda     bar
        sta     self
        lda     bar + 1
        sta     self + 1
        lda     pos
        ldx     pos + 1
        jsr     bar_set
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Adds the RETURNs in span bytes from r0 to lines; r0 is left after them.
; ------------------------------------------------------------------------
count_lines:
        ldy     #0
@byte:
        lda     span                    ; one less to count, if any are left
        bne     @low
        lda     span + 1
        beq     @done
        dec     span + 1
@low:
        dec     span
        lda     (r0),y
        cmp     #RETURN
        bne     @next
        inc     lines
        bne     @next
        inc     lines + 1
@next:
        inc     r0
        bne     @byte
        inc     r0 + 1
        bne     @byte                   ; always: the text ends below $FFFF
@done:
        rts

; ------------------------------------------------------------------------
; Sets pos to the first line shown, or (field_to_pos) to the variable at
; text + Y. Keeps X.
; ------------------------------------------------------------------------
top_to_pos:
        ldy     #top - text
field_to_pos:
        lda     text,y
        sta     pos
        lda     text + 1,y
        sta     pos + 1
        rts

; ------------------------------------------------------------------------
; Puts pos into the cursor, or makes it the first line shown. Keeps X.
; ------------------------------------------------------------------------
pos_to_cursor:
        ldy     #cursor - text
        bne     pos_to_field            ; always
pos_to_top:
        ldy     #top - text
pos_to_field:
        lda     pos
        sta     text,y
        lda     pos + 1
        sta     text + 1,y
        rts

; ------------------------------------------------------------------------
; Copies the record's fields into the variables, and the view's size.
; ------------------------------------------------------------------------
load_fields:
        ldy     #M_TEXT + FIELDS - 1
        ldx     #FIELDS - 1
@copy:
        lda     (self),y
        sta     text,x
        dey
        dex
        bpl     @copy
        ldy     #V_W
        lda     (self),y
        sta     width
        iny
        lda     (self),y
        sta     height
        rts

; ------------------------------------------------------------------------
; Copies the variables back into the record.
; ------------------------------------------------------------------------
store_fields:
        ldy     #M_TEXT + FIELDS - 1
        ldx     #FIELDS - 1
@copy:
        lda     text,x
        sta     (self),y
        dey
        dex
        bpl     @copy
        rts

; ------------------------------------------------------------------------
; @return A  the character at pos (r0 points at it, Y is 0); keeps X
; ------------------------------------------------------------------------
char_at:
        lda     text
        clc
        adc     pos
        sta     r0
        lda     text + 1
        adc     pos + 1
        sta     r0 + 1
        ldy     #0
        lda     (r0),y
        rts

; ------------------------------------------------------------------------
; Compares pos with the end of the text, or (pos_vs_field) with the
; variable at text + Y. Changes Y.
;
; @return C  set when pos is at or past it
; ------------------------------------------------------------------------
pos_at_end:
        ldy     #length - text
pos_vs_field:
        lda     pos
        cmp     text,y
        lda     pos + 1
        sbc     text + 1,y
        rts

; ------------------------------------------------------------------------
; Compares the variable at text + X with the one at text + Y.
;
; @return C  set when the first is at or past the second
; ------------------------------------------------------------------------
compare:
        lda     text,x
        cmp     text,y
        lda     text + 1,x
        sbc     text + 1,y
        rts

; ------------------------------------------------------------------------
; Moves pos on by one, or back by one. Keeps X. pos_next leaves Z clear, as
; pos never reaches $FFFF.
; ------------------------------------------------------------------------
pos_next:
        inc     pos
        bne     @done
        inc     pos + 1
@done:
        rts

pos_back:
        lda     pos
        bne     @low
        dec     pos + 1
@low:
        dec     pos
        rts

; ------------------------------------------------------------------------
; Moves pos to the start of its line.
; ------------------------------------------------------------------------
line_start:
        lda     pos
        ora     pos + 1
        beq     @done
        jsr     pos_back
        jsr     char_at
        cmp     #RETURN
        bne     line_start
        jmp     pos_next
@done:
        rts

; ------------------------------------------------------------------------
; Moves pos to the end of its line: its RETURN, or the end of the text.
; ------------------------------------------------------------------------
line_end:
        jsr     pos_at_end
        bcs     @done
        jsr     char_at
        cmp     #RETURN
        beq     @done
        jsr     pos_next
        bne     line_end                ; always
@done:
        rts

; ------------------------------------------------------------------------
; Moves pos on to the next line's start; at the last line, to the end.
; Keeps X.
; ------------------------------------------------------------------------
next_line:
        jsr     line_end
        jsr     pos_at_end
        bcc     pos_next
        rts

; ------------------------------------------------------------------------
; Moves pos on along its line by column characters, at most to its end.
; ------------------------------------------------------------------------
along_line:
        lda     column
        beq     @done
@char:
        jsr     pos_at_end
        bcs     @done
        jsr     char_at
        cmp     #RETURN
        beq     @done
        jsr     pos_next
        dec     column
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Gives the cursor's column, at most 255, and leaves pos at its line's
; start.
;
; @return A  the column (also in column)
; ------------------------------------------------------------------------
cursor_column:
        ldy     #cursor - text
        jsr     field_to_pos
        jsr     line_start
        lda     cursor
        sec
        sbc     pos
        tax
        lda     cursor + 1
        sbc     pos + 1
        beq     @small
        ldx     #255
@small:
        stx     column
        txa
        rts

; ------------------------------------------------------------------------
; Handles a key or a click; a key with C= is left to the menus.
; ------------------------------------------------------------------------
memo_handle_event:
        jsr     view_handle_event
        jsr     load_fields
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @click
        cmp     #EV_BROADCAST
        beq     @broadcast
        cmp     #EV_KEY_DOWN
        bne     @done
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        jsr     edit_key
        bcs     @changed
@done:
        rts

@click:
        jsr     click
@changed:
        jsr     into_sight
        jsr     store_fields
        jsr     set_bar
        jsr     cursor_start            ; shown steadily while typing
        jsr     draw_view
        jmp     clear_event
@broadcast:
        lda     event + EVENT_COMMAND
        cmp     #CM_SCROLLBAR_CHANGED
        bne     @done
        ; fall through

; ------------------------------------------------------------------------
; The scroll bar moved: shows from the line it names.
; ------------------------------------------------------------------------
bar_moved:
        lda     event + EVENT_INFO
        cmp     bar
        bne     @done
        lda     event + EVENT_INFO + 1
        cmp     bar + 1
        bne     @done
        sta     r1 + 1
        lda     event + EVENT_INFO
        sta     r1
        ldy     #SB_VALUE
        lda     (r1),y
        sta     lines
        iny
        lda     (r1),y
        sta     lines + 1

        lda     #0
        sta     pos
        sta     pos + 1
@line:
        lda     lines                   ; one less to go, if any are left
        bne     @low
        lda     lines + 1
        beq     @there
        dec     lines + 1
@low:
        dec     lines
        jsr     next_line
        jmp     @line
@there:
        jsr     pos_to_top
        jsr     store_fields
        jmp     draw_view
@done:
        rts

; ------------------------------------------------------------------------
; Moves the cursor left or right by one, within the text.
;
; @return C  set
; ------------------------------------------------------------------------
cursor_left:
        lda     cursor
        bne     @low
        lda     cursor + 1
        beq     @done
        dec     cursor + 1
@low:
        dec     cursor
@done:
        sec
        rts

cursor_right:
        ldx     #cursor - text
        ldy     #length - text
        jsr     compare
        bcs     @done
        inc     cursor
        bne     @done
        inc     cursor + 1
@done:
        sec
        rts

; ------------------------------------------------------------------------
; Moves the cursor a line up or down, to the same column or the line's end.
;
; @return C  set
; ------------------------------------------------------------------------
cursor_down:
        jsr     cursor_column
        jsr     line_end
        jsr     pos_at_end
        bcs     cursor_done             ; the last line
        jsr     pos_next
        bne     cursor_along            ; always: pos_next leaves Z clear

cursor_up:
        jsr     cursor_column           ; pos at its line's start
        lda     pos
        ora     pos + 1
        beq     cursor_done             ; the first line
        jsr     pos_back
        jsr     line_start
cursor_along:
        jsr     along_line
        jsr     pos_to_cursor
cursor_done:
        sec
        rts

; ------------------------------------------------------------------------
; @return C  set when the key was taken
; ------------------------------------------------------------------------
edit_key:
        lda     event + EVENT_CODE
        cmp     #KEY_LEFT
        beq     cursor_left
        cmp     #KEY_RIGHT
        beq     cursor_right
        cmp     #KEY_UP
        beq     cursor_up
        cmp     #KEY_DOWN
        beq     cursor_down
        cmp     #KEY_RETURN
        beq     insert_char
        cmp     #KEY_DELETE
        beq     delete_char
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
@home:
        jsr     cursor_column           ; C set
        jmp     pos_to_cursor           ; which keeps C
@clear:
        lda     #0                      ; C set from the CMP
        sta     cursor
        sta     cursor + 1
        rts

; ------------------------------------------------------------------------
; Deletes the character before the cursor.
;
; @return C  set
; ------------------------------------------------------------------------
delete_char:
        lda     cursor
        ora     cursor + 1
        beq     cursor_done
@start:
        ldy     #cursor - text
        jsr     field_to_pos
@move:
        jsr     pos_at_end
        bcs     @moved
        jsr     pos_back
        jsr     char_at                 ; r0 the byte before pos
        iny
        lda     (r0),y
        dey
        sta     (r0),y
        jsr     pos_next
        jsr     pos_next
        bne     @move                   ; always
@moved:
        lda     length
        bne     @low
        dec     length + 1
@low:
        dec     length
        jsr     cursor_left
        ; fall through

; ------------------------------------------------------------------------
; Notes that the text changed.
;
; @return C  set
; ------------------------------------------------------------------------
edited:
        lda     #1
        sta     changed
        sec
        rts

; ------------------------------------------------------------------------
; Inserts the character in A at the cursor, if there is room.
;
; @return C  set
; ------------------------------------------------------------------------
insert_char:
        pha
        ldx     #length - text
        ldy     #size - text
        jsr     compare
        bcs     @full

        ; Each byte from the end down to the cursor one place up.
        ldy     #length - text
        jsr     field_to_pos
@move:
        jsr     pos_is_cursor
        beq     @put
        jsr     pos_back
        jsr     char_at
        iny
        sta     (r0),y
        bne     @move                   ; always: Y is 1

@put:
        jsr     char_at
        pla
        sta     (r0),y
        inc     length
        bne     @on
        inc     length + 1
@on:
        jsr     cursor_right
        bcs     edited                  ; always: cursor_right sets C
@full:
        pla                             ; C set
        rts

; ------------------------------------------------------------------------
; Puts the cursor where the pointer is, or at that line's end.
; ------------------------------------------------------------------------
click:
        jsr     mouse_rel
        jsr     top_to_pos
        ldx     rel_y
        beq     @column
@row:
        jsr     next_line
        dex
        bne     @row
@column:
        lda     rel_x
        clc
        adc     left
        sta     column
        jsr     along_line
        jmp     pos_to_cursor

; ------------------------------------------------------------------------
; Moves the first line and column shown so that the cursor is in sight.
; ------------------------------------------------------------------------
into_sight:
        ; Above the first line: its line becomes the first.
        ldx     #cursor - text
        ldy     #top - text
        jsr     compare
        bcs     @below
        jsr     cursor_column           ; pos at its line's start
        bcs     @top                    ; always: cursor_column sets C

        ; Below the last: the first moves down just enough.
@below:
        jsr     rows_to_cursor
        cmp     height
        bcc     @across
        sbc     height                  ; C set
        tax
        inx
        jsr     top_to_pos
@down:
        jsr     next_line
        dex
        bne     @down
@top:
        jsr     pos_to_top

        ; The columns, as the input line does.
@across:
        jsr     cursor_column
        cmp     left
        bcs     @right
        sta     left
        rts
@right:
        sbc     left                    ; C set
        cmp     width
        bcc     @done
        lda     column                  ; C set: column less width, plus one
        sbc     width
        adc     #0                      ; C set, as column is at least width
        sta     left
@done:
        rts

; ------------------------------------------------------------------------
; Counts the lines from the first shown to the cursor's, at most 255.
;
; @return A  how many
; ------------------------------------------------------------------------
rows_to_cursor:
        jsr     top_to_pos
        ldx     #0
@char:
        ldy     #cursor - text
        jsr     pos_vs_field
        bcs     @done
        jsr     char_at
        cmp     #RETURN
        bne     @next
        inx
        beq     @most
@next:
        jsr     pos_next
        bne     @char                   ; always
@most:
        dex
@done:
        txa
        rts

; ------------------------------------------------------------------------
; The memo's state: drawn again with the focus, its cursor blinking then.
;
; @param A  the SF_ bit; X 0 to clear it
; ------------------------------------------------------------------------
memo_set_state:
        cmp     #SF_FOCUSED
        beq     @focus
        jmp     view_set_state
@focus:
        txa
        pha
        lda     #SF_FOCUSED
        jsr     view_set_state
        jsr     draw_view
        pla
        beq     @stop
        jmp     cursor_start
@stop:
        jmp     cursor_stop

; ------------------------------------------------------------------------
; Draws the memo; the cursor's cell is reversed while it has the focus
; and the blinking cursor is in its shown half.
; ------------------------------------------------------------------------
draw_memo:
        jsr     load_fields
        jsr     top_to_pos
        lda     #0
        sta     row
@row:
        jsr     draw_line
        ldy     width
        lda     #0
        ldx     row
        jsr     write_row
        inc     row
        lda     row
        cmp     height
        bcc     @row
        rts

; ------------------------------------------------------------------------
; Puts the line at pos into the draw buffer, and moves pos to the next
; line's start (past the end once the text ends).
; ------------------------------------------------------------------------
draw_line:
        lda     #0
        sta     buf_at
        lda     #' '
        ldx     #COLOR_WHITE
        ldy     width
        jsr     buf_fill

        ; After the last line: blank.
        ldx     pos + 1
        inx
        beq     @done
        lda     #0
        sta     column
@char:
        jsr     pos_at_end
        bcs     @last
        jsr     char_at
        cmp     #RETURN
        beq     @return
        jsr     put_char
        inc     column
        jsr     pos_next
        bne     @char                   ; always
@return:
        ; The cursor may be on the RETURN, or just past the end: a blank.
        jsr     put_space
        jmp     pos_next
@last:
        jsr     put_space
        lda     #$FF                    ; no line after the last
        sta     pos + 1
@done:
        rts

; ------------------------------------------------------------------------
; Puts the character in A (put_space: a blank) at column, if that column
; is shown; reversed when the cursor is at pos and showing, and the memo
; has the focus. A shifted letter ($C1 to $DA, in other programs' files)
; shows as its capital: bit 7 is left off here, and stays in the text.
; ------------------------------------------------------------------------
put_space:
        lda     #' '
put_char:
        tay
        lda     column
        sec
        sbc     left
        bcc     @done
        cmp     width
        bcs     @done
        tax
        tya
        and     #$FF ^ REVERSED
        sta     buf_code,x
        jsr     pos_is_cursor
        bne     @done
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @done
        lda     cursor_on
        beq     @done
        lda     buf_code,x
        ora     #REVERSED
        sta     buf_code,x
@done:
        rts

; ------------------------------------------------------------------------
; @return Z  set when pos is the cursor; keeps X and Y
; ------------------------------------------------------------------------
pos_is_cursor:
        lda     pos
        cmp     cursor
        bne     @done
        lda     pos + 1
        cmp     cursor + 1
@done:
        rts
