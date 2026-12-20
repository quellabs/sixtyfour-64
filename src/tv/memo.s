; The memo, as Turbo Vision's TMemo: multi-line text to edit in a view.
; The text is the program's: a block of M_SIZE bytes at M_TEXT, holding
; M_LENGTH bytes, lines ended by RETURN (13).
;
; It shows the text from the line at M_TOP and column M_LEFT, and keeps
; the cursor (M_CURSOR, an offset in the text) in sight. HOME goes to the
; start of the line, CLR to the start of the text. Each change sets
; M_CHANGED, which the program clears once it has saved the text; after
; putting new text in, the program calls memo_reset.
;
; It may have a vertical scroll bar (M_BAR, a SCROLLBAR widget view, which
; the program then needs): its value is the first line shown, its highest
; the lines less the rows shown. Moving it moves the lines shown and
; leaves the cursor where it was.
;
; The record's fields are copied into the variables below while an event
; is worked on, and back after.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "controls.inc"

        .export draw_memo, memo_handle_event, memo_reset

        .importzp r0, r1, self, event
        .import view_handle_event, clear_event, draw_view
        .import lib_find
        .import cursor_start, cursor_on, mouse_rel, rel_x, rel_y
        .import buf_code, buf_at, buf_fill, write_row

RETURN          = KEY_RETURN
CM_SCROLLBAR_CHANGED = 53       ; commands.inc's
SB_VALUE        = VIEW_SIZE     ; scrollbar.inc's

        .segment "HIBSS"

; The record's fields, in its order (controls.inc's M_ fields).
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
mark:       .res 2              ; another
column:     .res 1              ; a column, or a count of lines
width:      .res 1              ; the view's size
height:     .res 1
row:        .res 1              ; draw_memo's
lines:      .res 2              ; set_bar's: RETURNs counted
span:       .res 2              ; bytes still to count
bar_set:    .res 3              ; JMP to SCROLLBAR's SB_SET, as found

        .segment "HICODE"

; ------------------------------------------------------------------------
; Starts the memo on new text: cursor and view at its start, nothing
; changed; and draws it (jump table).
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
; Sets the scroll bar, if the memo has one: value the first line shown,
; highest the lines less the rows (or 0), a page the rows less one.
; ------------------------------------------------------------------------
set_bar:
        lda     bar + 1
        bne     @has
        rts
@has:
        ; Found each time: once its last user goes, SCROLLBAR may be
        ; loaded again at another address.
        lda     #<bar_name
        ldx     #>bar_name
        jsr     lib_find
        bcc     @known
        rts
@known:
        sta     bar_set + 1
        stx     bar_set + 2
        lda     #$4C                    ; JMP
        sta     bar_set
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
        lda     lines + 1               ; the first line shown, kept
        pha
        lda     lines
        pha
        lda     length
        sec
        sbc     top
        sta     span
        lda     length + 1
        sbc     top + 1
        sta     span + 1
        jsr     count_lines

        ; Highest: RETURNs plus one, less the rows.
        lda     lines
        sec
        adc     #0
        sta     r1
        lda     lines + 1
        adc     #0
        sta     r1 + 1
        lda     r1
        sec
        sbc     height
        sta     r1
        bcs     @call
        dec     r1 + 1
        bpl     @call
        lda     #0
        sta     r1
        sta     r1 + 1
@call:
        lda     self + 1
        pha
        lda     self
        pha
        lda     bar
        sta     self
        lda     bar + 1
        sta     self + 1
        ldy     height
        dey
        tsx
        lda     $0103,x                 ; the first line shown
        pha
        lda     $0104,x
        tax
        pla
        jsr     bar_set
        pla
        sta     self
        pla
        sta     self + 1
        pla
        pla
        rts

; ------------------------------------------------------------------------
; Adds the RETURNs in span bytes from r0 to lines; r0 is left after them.
; ------------------------------------------------------------------------
count_lines:
        ldy     #0
@byte:
        lda     span
        ora     span + 1
        beq     @done
        lda     (r0),y
        cmp     #RETURN
        bne     @next
        inc     lines
        bne     @next
        inc     lines + 1
@next:
        inc     r0
        bne     @count
        inc     r0 + 1
@count:
        lda     span
        bne     @low
        dec     span + 1
@low:
        dec     span
        jmp     @byte
@done:
        rts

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
        lda     lines
        ora     lines + 1
        beq     @there
        jsr     next_line
        lda     lines
        bne     @low
        dec     lines + 1
@low:
        dec     lines
        jmp     @line
@there:
        jsr     pos_to_top
        jsr     store_fields
        jmp     draw_view
@done:
        rts

bar_name:
        .byte   "SCROLLBAR", 0

; ------------------------------------------------------------------------
; Sets pos to the first line shown. Keeps X and Y.
; ------------------------------------------------------------------------
top_to_pos:
        lda     top
        sta     pos
        lda     top + 1
        sta     pos + 1
        rts

; ------------------------------------------------------------------------
; Makes pos the first line shown. Keeps X and Y.
; ------------------------------------------------------------------------
pos_to_top:
        lda     pos
        sta     top
        lda     pos + 1
        sta     top + 1
        rts

; ------------------------------------------------------------------------
; Copies the record's fields into the variables, and the view's size.
; ------------------------------------------------------------------------
load_fields:
        ldy     #M_TEXT
        ldx     #0
@copy:
        lda     (self),y
        sta     text,x
        iny
        inx
        cpx     #FIELDS
        bne     @copy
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
        ldy     #M_TEXT
        ldx     #0
@copy:
        lda     text,x
        sta     (self),y
        iny
        inx
        cpx     #FIELDS
        bne     @copy
        rts

; ------------------------------------------------------------------------
; @return A  the character at pos (r0 points at it, Y is 0)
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
; @return C  set when pos is at or past the end of the text
; ------------------------------------------------------------------------
pos_at_end:
        lda     pos
        cmp     length
        lda     pos + 1
        sbc     length + 1
        rts

; ------------------------------------------------------------------------
; Moves pos on by one, or back by one.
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
        jmp     line_end
@done:
        rts

; ------------------------------------------------------------------------
; Moves pos on to the next line's start; at the last line, to the end.
; ------------------------------------------------------------------------
next_line:
        jsr     line_end
        jsr     pos_at_end
        bcs     @done
        jmp     pos_next
@done:
        rts

; ------------------------------------------------------------------------
; Moves pos on along its line by column characters, at most to its end.
; ------------------------------------------------------------------------
along_line:
        lda     column
        beq     @done
        jsr     pos_at_end
        bcs     @done
        jsr     char_at
        cmp     #RETURN
        beq     @done
        jsr     pos_next
        dec     column
        jmp     along_line
@done:
        rts

; ------------------------------------------------------------------------
; Gives the cursor's column, at most 255, and leaves pos at its line's
; start.
;
; @return A  the column (also in column)
; ------------------------------------------------------------------------
cursor_column:
        lda     cursor
        sta     pos
        lda     cursor + 1
        sta     pos + 1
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
; Puts pos into the cursor.
; ------------------------------------------------------------------------
pos_to_cursor:
        lda     pos
        sta     cursor
        lda     pos + 1
        sta     cursor + 1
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
        jmp     bar_moved
@done:
        rts

; ------------------------------------------------------------------------
; @return C  set when the key was taken
; ------------------------------------------------------------------------
edit_key:
        lda     event + EVENT_CODE
        cmp     #KEY_RETURN
        beq     @insert
        cmp     #KEY_DELETE
        beq     @delete
        cmp     #KEY_LEFT
        beq     @left
        cmp     #KEY_RIGHT
        beq     @right
        cmp     #KEY_UP
        beq     @up
        cmp     #KEY_DOWN
        beq     @down
        cmp     #KEY_HOME
        beq     @home
        cmp     #KEY_CLEAR
        beq     @clear
        cmp     #' '
        bcc     @not
        cmp     #127
        bcs     @not
@insert:
        jmp     insert_char
@delete:
        jmp     delete_char
@left:
        jmp     cursor_left
@right:
        jmp     cursor_right
@up:
        jmp     cursor_up
@down:
        jmp     cursor_down
@home:
        jsr     cursor_column
        jsr     pos_to_cursor
        sec
        rts
@clear:
        lda     #0
        sta     cursor
        sta     cursor + 1
        sec
        rts
@not:
        clc
        rts

; ------------------------------------------------------------------------
; Inserts the character in A at the cursor, if there is room.
;
; @return C  set
; ------------------------------------------------------------------------
insert_char:
        pha
        lda     length
        cmp     size
        lda     length + 1
        sbc     size + 1
        bcs     @full

        ; Each byte from the end down to the cursor one place up.
        lda     length
        sta     pos
        lda     length + 1
        sta     pos + 1
@move:
        lda     pos
        cmp     cursor
        bne     @byte
        lda     pos + 1
        cmp     cursor + 1
        beq     @put
@byte:
        jsr     pos_back
        jsr     char_at
        iny
        sta     (r0),y
        jmp     @move

@put:
        jsr     char_at
        pla
        sta     (r0),y
        inc     length
        bne     @on
        inc     length + 1
@on:
        jsr     cursor_right
        jmp     edited
@full:
        pla
        sec
        rts

; ------------------------------------------------------------------------
; Deletes the character before the cursor.
;
; @return C  set
; ------------------------------------------------------------------------
delete_char:
        lda     cursor
        ora     cursor + 1
        bne     @start
        sec
        rts
@start:
        lda     cursor
        sta     pos
        lda     cursor + 1
        sta     pos + 1
@move:
        jsr     pos_at_end
        bcs     @moved
        jsr     char_at
        pha
        jsr     pos_back
        jsr     char_at
        pla
        sta     (r0),y
        jsr     pos_next
        jsr     pos_next
        jmp     @move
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
; Moves the cursor left or right by one, within the text.
;
; @return C  set
; ------------------------------------------------------------------------
cursor_left:
        lda     cursor
        ora     cursor + 1
        beq     @done
        lda     cursor
        bne     @low
        dec     cursor + 1
@low:
        dec     cursor
@done:
        sec
        rts

cursor_right:
        lda     cursor
        cmp     length
        lda     cursor + 1
        sbc     length + 1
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
cursor_up:
        jsr     cursor_column           ; pos at its line's start
        lda     pos
        ora     pos + 1
        beq     @done                   ; the first line
        jsr     pos_back
        jsr     line_start
        jsr     along_line
        jsr     pos_to_cursor
@done:
        sec
        rts

cursor_down:
        jsr     cursor_column
        jsr     line_end
        jsr     pos_at_end
        bcs     @done                   ; the last line
        jsr     pos_next
        jsr     along_line
        jsr     pos_to_cursor
@done:
        sec
        rts

; ------------------------------------------------------------------------
; Puts the cursor where the pointer is, or at that line's end.
; ------------------------------------------------------------------------
click:
        jsr     mouse_rel
        jsr     top_to_pos
        ldx     rel_y
@row:
        beq     @column
        txa
        pha
        jsr     next_line
        pla
        tax
        dex
        jmp     @row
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
        lda     cursor
        cmp     top
        lda     cursor + 1
        sbc     top + 1
        bcs     @below
        jsr     cursor_column
        jsr     pos_to_top
        jmp     @across

        ; Below the last: the first moves down just enough.
@below:
        jsr     rows_to_cursor
        cmp     height
        bcc     @across
        sec
        sbc     height
        tax
        inx
        jsr     top_to_pos
@down:
        txa
        pha
        jsr     next_line
        pla
        tax
        dex
        bne     @down
        jsr     pos_to_top

        ; The columns, as the input line does.
@across:
        jsr     cursor_column
        cmp     left
        bcs     @right
        sta     left
        rts
@right:
        sec
        sbc     left
        cmp     width
        bcc     @done
        lda     column
        sec
        sbc     width
        clc
        adc     #1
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
        lda     pos
        cmp     cursor
        lda     pos + 1
        sbc     cursor + 1
        bcs     @done
        jsr     char_at
        cmp     #RETURN
        bne     @next
        inx
        beq     @most
@next:
        jsr     pos_next
        jmp     @char
@most:
        dex
@done:
        txa
        rts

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
        lda     pos + 1
        cmp     #$FF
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
        jsr     put_cursor
        inc     column
        jsr     pos_next
        jmp     @char
@return:
        jsr     put_cursor
        jmp     pos_next
@last:
        jsr     put_cursor
        lda     #$FF                    ; no line after the last
        sta     pos + 1
@done:
        rts

; ------------------------------------------------------------------------
; Puts the character in A at column, if that column is shown.
; ------------------------------------------------------------------------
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
        sta     buf_code,x
@done:
        rts

; ------------------------------------------------------------------------
; Reverses the cell at column when the cursor is at pos and showing, and
; the memo has the focus.
; ------------------------------------------------------------------------
put_cursor:
        lda     pos
        cmp     cursor
        bne     @done
        lda     pos + 1
        cmp     cursor + 1
        bne     @done
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @done
        lda     cursor_on
        beq     @done
        lda     column
        sec
        sbc     left
        bcc     @done
        cmp     width
        bcs     @done
        tax
        lda     buf_code,x
        ora     #REVERSED
        sta     buf_code,x
@done:
        rts
