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
; The text between the cursor and the anchor (M_ANCHOR) is selected, none
; when they are the same; it is shown reversed, and the cursor not at all
; meanwhile. A key that moves the cursor takes the anchor along, but a
; cursor key with C= held leaves it; a press of the mouse puts both down, and dragging (memo_drag)
; moves the cursor alone. Typing replaces what is selected, DEL deletes it.
; Cut and Copy are enabled while something is, Paste while the clipboard
; has text (update_commands).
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
M_ANCHOR        = VIEW_SIZE + 8 ; 2: the selection's other end, as an offset
M_TOP           = VIEW_SIZE + 10 ; 2: the first line shown, as an offset
M_LEFT          = VIEW_SIZE + 12 ; 1: the first column shown
M_CHANGED       = VIEW_SIZE + 13 ; 1: not 0 once the text was changed
M_BAR           = VIEW_SIZE + 14 ; 2: its vertical scroll bar (SCROLLBAR)

RETURN          = KEY_RETURN
TAB             = 9

        .segment "BSS"

; The record's fields, in its order.
text:       .res 2
size:       .res 2
length:     .res 2
cursor:     .res 2
anchor:     .res 2
top:        .res 2
left:       .res 1
changed:    .res 1
bar:        .res 2
FIELDS = * - text

; Offsets too, for the routines that take a variable as text + Y.
from:       .res 2              ; what is selected (selection): its start,
to:         .res 2              ; and just past its end
pos:        .res 2              ; an offset in the text, being worked on
column:     .res 1              ; a column, or a count of lines
width:      .res 1              ; the view's size
height:     .res 1
row:        .res 1              ; draw_memo's
lines:      .res 2              ; set_bar's: RETURNs counted
span:       .res 2              ; bytes still to count, or to copy
gap:        .res 2              ; make_room's: the bytes to make room for
clip_data:  .res 2              ; the clipboard's text, to copy to or from
marked:     .res 1              ; draw_memo's: not 0 when text is selected
pressed:    .res 1              ; not 0 once the mouse was pressed in the text
was:        .res 2              ; memo_drag's: the cursor, then top, before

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
        jmp     show_selection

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
; Sets span to the variable at text + X less the one at text + Y.
; ------------------------------------------------------------------------
difference:
        lda     text,x
        sec
        sbc     text,y
        sta     span
        lda     text + 1,x
        sbc     text + 1,y
        sta     span + 1
        rts

; ------------------------------------------------------------------------
; Points r1 into the text, at the offset in the variable at text + Y.
; ------------------------------------------------------------------------
point_r1:
        lda     text
        clc
        adc     text,y
        sta     r1
        lda     text + 1
        adc     text + 1,y
        sta     r1 + 1
        rts

; ------------------------------------------------------------------------
; Copies span bytes from r1 to r0, the first byte first: r0 may be lower
; in the same text.
; ------------------------------------------------------------------------
copy_up:
        ldy     #0
        ldx     span + 1
        beq     @rest
@page:
        lda     (r1),y
        sta     (r0),y
        iny
        bne     @page
        inc     r1 + 1
        inc     r0 + 1
        dex
        bne     @page
@rest:
        cpy     span
        beq     @done
        lda     (r1),y
        sta     (r0),y
        iny
        bne     @rest                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Finds what is selected: from and to, from the first of the cursor and
; the anchor to the other.
;
; @return C  clear when text is selected, set when none is
; ------------------------------------------------------------------------
selection:
        ldx     #anchor - text
        ldy     #cursor - text
        jsr     compare
        bcc     @order
        ldx     #cursor - text
        ldy     #anchor - text
@order:
        lda     text,x
        sta     from
        lda     text + 1,x
        sta     from + 1
        lda     text,y
        sta     to
        lda     text + 1,y
        sta     to + 1
        ldx     #from - text
        ldy     #to - text
        jmp     compare

; ------------------------------------------------------------------------
; Puts the anchor where the cursor is: nothing is selected.
; ------------------------------------------------------------------------
anchor_here:
        lda     cursor
        sta     anchor
        lda     cursor + 1
        sta     anchor + 1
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
; Handles a key or a click. With C=, only the cursor keys are taken, which
; then select; the others are left to the menus. After a
; press, pressed is set: whoever called has memo_drag follow the mouse.
; ------------------------------------------------------------------------
memo_handle_event:
        jsr     view_handle_event
        jsr     load_fields
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @click
        cmp     #EV_BROADCAST
        beq     bar_moved
        cmp     #EV_KEY_DOWN
        bne     @done
        jsr     move_key
        lda     event + EVENT_MODS      ; keeps C
        and     #MOD_CBM
        bcc     @typed
        bne     show_change
        beq     @moved                  ; always
@typed:
        bne     @done
        jsr     edit_key
        bcs     show_change
@done:
        rts

@click:
        jsr     click
        inc     pressed
@moved:
        jsr     anchor_here
        ; fall through

; ------------------------------------------------------------------------
; Shows the memo after its variables changed, the cursor in sight, and
; takes the event.
; ------------------------------------------------------------------------
show_change:
        jsr     into_sight
        jsr     store_fields
        jsr     set_bar
        jsr     show_selection
        jmp     clear_event

; ------------------------------------------------------------------------
; Draws the memo with what is selected now: the cursor shown steadily, as
; while typing, or not at all; and the Edit menu's commands to match.
; ------------------------------------------------------------------------
show_selection:
        jsr     update_commands
        jsr     show_cursor
        jmp     draw_view

; ------------------------------------------------------------------------
; A broadcast. The scroll bar moved: shows from the line it names.
; ------------------------------------------------------------------------
bar_moved:
        lda     event + EVENT_COMMAND
        cmp     #CM_SCROLLBAR_CHANGED
        bne     @done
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
; Handles a key that moves the cursor; with C=, only the cursor keys.
;
; @return C  set when it was one
; ------------------------------------------------------------------------
move_key:
        lda     event + EVENT_CODE
        cmp     #KEY_LEFT
        beq     cursor_left
        cmp     #KEY_RIGHT
        beq     cursor_right
        cmp     #KEY_UP
        beq     cursor_up
        cmp     #KEY_DOWN
        beq     cursor_down
        tax
        lda     event + EVENT_MODS      ; HOME and CLR do not select
        and     #MOD_CBM
        bne     @not
        cpx     #KEY_HOME
        beq     @home
        cpx     #KEY_CLEAR
        beq     @clear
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
; Handles a key that changes the text.
;
; @return C  set when it was one
; ------------------------------------------------------------------------
edit_key:
        lda     event + EVENT_CODE
        cmp     #KEY_RETURN
        beq     insert_char
        cmp     #KEY_DELETE
        beq     delete_char
        cmp     #' '
        bcc     @done                   ; C clear: not taken
        cmp     #127
        bcc     insert_char
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Deletes what is selected, or else the character before the cursor.
;
; @return C  set
; ------------------------------------------------------------------------
delete_char:
        jsr     selection
        bcc     delete_selection
        jsr     cursor_left             ; the anchor stays: one selected, or
        jsr     selection               ; none at the start of the text
        bcs     edit_done
        ; fall through

; ------------------------------------------------------------------------
; Takes the text from from to to out, as selection left them. The cursor
; is where it was, nothing selected.
;
; @return C  set
; ------------------------------------------------------------------------
delete_selection:
        ldy     #from - text
        jsr     point_r1
        lda     r1
        sta     r0
        lda     r1 + 1
        sta     r0 + 1
        ldy     #to - text
        jsr     point_r1
        ldx     #length - text
        jsr     difference              ; Y still to's
        jsr     copy_up
        ldx     #to - text
        ldy     #from - text
        jsr     difference
        lda     length
        sec
        sbc     span
        sta     length
        lda     length + 1
        sbc     span + 1
        sta     length + 1
        ldy     #from - text
        jsr     field_to_pos
        jsr     pos_to_cursor
        ; fall through

; ------------------------------------------------------------------------
; Notes that the text changed, with nothing selected after it.
;
; @return C  set
; ------------------------------------------------------------------------
edited:
        jsr     anchor_here
        lda     #1
        sta     changed
        sec
edit_done:
        rts

; ------------------------------------------------------------------------
; Puts the character in A in the place of what is selected, or in at the
; cursor, if there is room.
;
; @return C  set
; ------------------------------------------------------------------------
insert_char:
        pha
        jsr     selection
        bcs     @none
        jsr     delete_selection
@none:
        ldx     #length - text
        ldy     #size - text
        jsr     compare
        bcs     @full
        lda     #1
        sta     gap
        lda     #0
        sta     gap + 1
        jsr     make_room
        ldy     #cursor - text
        jsr     point_r1
        ldy     #0
        pla
        sta     (r1),y
        jsr     cursor_right
        bcs     edited                  ; always: cursor_right sets C
@full:
        pla                             ; C set
        rts

; ------------------------------------------------------------------------
; Moves the text from the cursor on up by gap bytes, the last byte first;
; there must be room.
; ------------------------------------------------------------------------
make_room:
        ldx     #length - text
        ldy     #cursor - text
        jsr     difference
        jsr     point_r1                ; Y still the cursor's
        lda     r1
        clc
        adc     gap
        sta     r0
        lda     r1 + 1
        adc     gap + 1
        clc
        adc     span + 1                ; the last page first, not a whole one
        sta     r0 + 1
        lda     r1 + 1
        clc
        adc     span + 1
        sta     r1 + 1
        ldx     span + 1
        inx
        ldy     span
        beq     @page
@byte:
        dey
        lda     (r1),y
        sta     (r0),y
        tya
        bne     @byte
@page:
        dec     r1 + 1
        dec     r0 + 1
        dex
        bne     @byte
        lda     length
        clc
        adc     gap
        sta     length
        lda     length + 1
        adc     gap + 1
        sta     length + 1
        rts

; ------------------------------------------------------------------------
; Copies what is selected to clip_data.
; ------------------------------------------------------------------------
memo_copy:
        jsr     load_fields
        jsr     selection
        ldx     #to - text
        ldy     #from - text
        jsr     difference
        jsr     point_r1                ; Y still from's
        lda     clip_data
        sta     r0
        lda     clip_data + 1
        sta     r0 + 1
        jmp     copy_up

; ------------------------------------------------------------------------
; Deletes what is selected, and shows it.
; ------------------------------------------------------------------------
memo_delete:
        jsr     load_fields
        jsr     selection
        bcs     @done
        jsr     delete_selection
        jmp     show_change
@done:
        rts

; ------------------------------------------------------------------------
; Puts the gap bytes at clip_data in the place of what is selected, or in
; at the cursor, and shows them; there must be room.
; ------------------------------------------------------------------------
memo_paste:
        jsr     load_fields
        jsr     selection
        bcs     @none
        jsr     delete_selection
@none:
        jsr     make_room
        ldy     #cursor - text
        jsr     point_r1
        lda     r1
        sta     r0
        lda     r1 + 1
        sta     r0 + 1
        lda     clip_data
        sta     r1
        lda     clip_data + 1
        sta     r1 + 1
        lda     gap
        sta     span
        clc
        adc     cursor
        sta     cursor
        lda     gap + 1
        sta     span + 1
        adc     cursor + 1
        sta     cursor + 1
        jsr     copy_up
        jsr     edited
        jmp     show_change

; ------------------------------------------------------------------------
; Moves the cursor to the mouse, dragged with the button held; above or
; below the text shown, or left or right of it, that scrolls it.
; ------------------------------------------------------------------------
memo_drag:
        jsr     load_fields
        lda     cursor
        sta     was
        lda     cursor + 1
        sta     was + 1
        jsr     click
        lda     cursor
        cmp     was
        bne     @moved
        lda     cursor + 1
        cmp     was + 1
        beq     @done
@moved:
        lda     top
        sta     was
        lda     top + 1
        sta     was + 1
        jsr     into_sight
        jsr     store_fields
        lda     top                     ; the bar counts all the text's
        cmp     was                     ; lines: only when it must
        bne     @bar
        lda     top + 1
        cmp     was + 1
        beq     @show
@bar:
        jsr     set_bar
@show:
        jmp     show_selection
@done:
        rts

; ------------------------------------------------------------------------
; Puts the cursor where the pointer is, or at that line's end. Above the
; text shown that is in the line before it, below it in the line after;
; left of it in the column before.
; ------------------------------------------------------------------------
click:
        jsr     mouse_rel
        jsr     top_to_pos
        ldx     rel_y
        beq     @column
        bpl     @below
        lda     pos
        ora     pos + 1
        beq     @column                 ; the first line
        jsr     pos_back
        jsr     line_start
        jmp     @column
@below:
        cpx     height
        bcc     @row
        ldx     height
@row:
        jsr     next_line
        dex
        bne     @row
@column:
        lda     rel_x
        clc
        bmi     @left
        adc     left
        bcc     @along
        lda     #255
        bne     @along                  ; always
@left:
        lda     left
        beq     @along
        sbc     #0                      ; C clear: one less
@along:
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
; The memo's state: drawn again with the focus, its cursor blinking then,
; and the Edit menu's commands disabled without it.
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
        jsr     load_fields
        pla
        beq     @lost
        jmp     show_selection
@lost:
        ldx     #COMMANDS_EDIT - 1
@off:
        txa
        pha
        clc
        adc     #CM_CUT
        jsr     disable_command
        pla
        tax
        dex
        bpl     @off
        jsr     cursor_stop
        jmp     draw_view

; ------------------------------------------------------------------------
; Enables Cut and Copy while text is selected, Paste while the clipboard
; has text, and disables them otherwise. The command set is the active
; window's, so only while the memo has the focus.
; ------------------------------------------------------------------------
update_commands:
        jsr     selection
        php
        lda     #CM_CUT
        jsr     set_command
        plp
        lda     #CM_COPY
        jsr     set_command
        lda     clip_type
        eor     #CLIP_TEXT
        cmp     #1                      ; C clear when it is text
        lda     #CM_PASTE
        ; fall through

; ------------------------------------------------------------------------
; Enables or disables a command.
;
; @param A  the command
; @param C  clear to enable it, set to disable it
; ------------------------------------------------------------------------
set_command:
        bcs     @off
        jmp     enable_command
@off:
        jmp     disable_command

; ------------------------------------------------------------------------
; Shows the blinking cursor, on at first, or none while text is selected.
; ------------------------------------------------------------------------
show_cursor:
        jsr     selection
        bcc     @none
        jmp     cursor_start
@none:
        jmp     cursor_stop

; ------------------------------------------------------------------------
; Draws the memo: what is selected reversed, or else the cursor's cell,
; while it has the focus and the blinking cursor is in its shown half.
; It tells where that cell is (cursor_at), so the blink reverses it
; without the memo being drawn: nowhere, unless put_char passes it.
; ------------------------------------------------------------------------
draw_memo:
        ldx     #0
        lda     #OUT_OF_SIGHT
        jsr     cursor_at
        jsr     load_fields
        jsr     selection
        lda     #0
        sta     row
        rol                             ; C clear when text is selected
        eor     #1
        sta     marked
        jsr     top_to_pos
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
; is shown; reversed when pos is selected, or the cursor is there and
; showing, and the memo has the focus. A TAB shows as a blank. A shifted
; letter ($C1 to $DA, in other programs' files)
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
        cmp     #TAB
        bne     @code
        lda     #' '
@code:
        and     #$FF ^ REVERSED
        sta     buf_code,x
        lda     marked
        beq     @cursor
        ldy     #from - text
        jsr     pos_vs_field
        bcc     @done
        ldy     #to - text
        jsr     pos_vs_field
        bcc     @reverse
        rts
@cursor:
        jsr     pos_is_cursor
        bne     @done
        lda     row
        jsr     cursor_at               ; X: the column (kept)
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @done
        lda     cursor_on
        beq     @done
@reverse:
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
