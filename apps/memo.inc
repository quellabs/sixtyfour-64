; Notepad's text editor, after Turbo Vision's TMemo: multi-line text to
; edit in a view. The text is a block of M_SIZE bytes at M_TEXT, holding
; M_LENGTH bytes, lines ended by RETURN (13). There is one memo, the
; record memo in notepad.s, and its fields are used where they are; each
; routine called from outside this file holds the text there while it runs
; (begin).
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
; cursor key with C= held leaves it; a press of the mouse puts both down,
; and dragging (memo_drag) moves the cursor alone. Typing replaces what is
; selected, DEL deletes it.
; Cut and Copy are enabled while something is, Paste while the clipboard
; has text (update_commands).
;
; It has a vertical scroll bar (scroll, a SCROLLBAR widget view): its value
; is the first line shown, its highest the lines less the rows shown.
; Moving it moves the lines shown and leaves the cursor where it was.

; Its record.
M_TEXT          = VIEW_SIZE     ; 2: the text (while it is held)
M_SIZE          = VIEW_SIZE + 2 ; 2: its size: the most bytes it holds
M_LENGTH        = VIEW_SIZE + 4 ; 2: how many it holds
M_CURSOR        = VIEW_SIZE + 6 ; 2: the cursor, 0 to M_LENGTH
M_ANCHOR        = VIEW_SIZE + 8 ; 2: the selection's other end, as an offset
M_TOP           = VIEW_SIZE + 10 ; 2: the first line shown, as an offset
M_LEFT          = VIEW_SIZE + 12 ; 1: the first column shown
M_CHANGED       = VIEW_SIZE + 13 ; 1: not 0 once the text was changed

RETURN          = KEY_RETURN
TAB             = 9

; The view after its fields, and the variables that follow them in the same
; order (MEMO_FIELDS): pairs of bytes have a place in text, for the routines
; that take one as text + X or text + Y.
.macro MEMO_FIELDS
text:       .word 0             ; M_TEXT
size:       .word 0             ; M_SIZE
length:     .word 0             ; M_LENGTH
cursor:     .word 0             ; M_CURSOR
anchor:     .word 0             ; M_ANCHOR
top:        .word 0             ; M_TOP
left:       .byte 0             ; M_LEFT
changed:    .byte 0             ; M_CHANGED
from:       .word 0             ; what is selected (selection): its start,
to:         .word 0             ; and just past its end
pos:        .word 0             ; an offset in the text, being worked on
lines:      .word 0             ; RETURNs counted, or lines to go
span:       .word 0             ; a difference: bytes to count or to copy
gap:        .word 0             ; put_in's: the bytes to put in
was:        .word 0             ; memo_drag's: the cursor, then top, before
.endmacro
width       = memo + V_W        ; the view's size
height      = memo + V_H

        .segment "BSS"

pressed:    .res 1              ; not 0 once the mouse was pressed in the text

        .segment "CODE"

; ------------------------------------------------------------------------
; Begins a routine that works on the text: called first in it, it holds the
; text until the routine returns (which is then to let_go), and finds what
; is selected.
;
; @return C  clear when text is selected, set when none is
; ------------------------------------------------------------------------
begin:
        pla
        tax
        pla
        tay
        lda     #>(let_go - 1)
        pha
        lda     #<(let_go - 1)
        pha
        tya
        pha
        txa
        pha
        jsr     hold
        ; fall through

; ------------------------------------------------------------------------
; Finds what is selected: from and to, from the first of the cursor and
; the anchor to the other, and span, the bytes between them.
;
; @return C  clear when text is selected, set when none is
; ------------------------------------------------------------------------
selection:
        ldx     #cursor - text
        ldy     #anchor - text
        jsr     compare
        bcs     @order
        ldx     #anchor - text
        ldy     #cursor - text
@order:
        txa
        pha
        ldx     #from - text            ; Y: the first of the two
        jsr     copy_pair
        pla
        tay
        ldx     #to - text
        jsr     copy_pair
        ldy     #from - text
        jsr     difference
        lda     #0
        cmp     span
        sbc     span + 1
        rts

; ------------------------------------------------------------------------
; Starts the memo on new text: cursor and view at its start, nothing
; changed; and draws it. Called with self the memo.
; ------------------------------------------------------------------------
memo_reset:
        jsr     begin
        lda     #0
        ldx     #M_CHANGED - M_CURSOR
@clear:
        sta     cursor,x
        dex
        bpl     @clear
        ; fall through

; ------------------------------------------------------------------------
; Sets the scroll bar, and draws the memo.
; ------------------------------------------------------------------------
show_all:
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
        ldx     #span - text
        ldy     #top - text
        jsr     copy_pair
        jsr     count_lines
        ldy     #lines - text           ; the first line shown, kept
        jsr     field_to_pos
        ldx     #length - text
        ldy     #top - text
        jsr     difference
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
        lda     #<scroll
        sta     self
        lda     #>scroll
        sta     self + 1
        lda     pos
        ldx     pos + 1
        jsr     bar_set
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Adds the RETURNs in span bytes from r0 to lines; r0 is left after them.
; It is done over all the text at each change, so Y is r0's low byte (which
; is 0 meanwhile) and X counts.
; ------------------------------------------------------------------------
count_lines:
        ldy     r0
        lda     #0
        sta     r0
        inc     span + 1
        ldx     span
        beq     @page
@byte:
        lda     (r0),y
        cmp     #RETURN
        bne     @next
        inc     lines
        bne     @next
        inc     lines + 1
@next:
        iny
        bne     @count
        inc     r0 + 1
@count:
        dex
        bne     @byte
@page:
        dec     span + 1
        bne     @byte
        sty     r0
        rts

; ------------------------------------------------------------------------
; Puts pos into the cursor, or makes it the first line shown. Keeps C.
; ------------------------------------------------------------------------
pos_to_cursor:
        ldx     #cursor - text
        .byte   $2C                     ; BIT: skips the next
pos_to_top:
        ldx     #top - text
        ldy     #pos - text
        bne     copy_pair               ; always

; ------------------------------------------------------------------------
; Puts the anchor where the cursor is: nothing is selected.
; ------------------------------------------------------------------------
anchor_here:
        ldx     #anchor - text
        ldy     #cursor - text
        bne     copy_pair               ; always

; ------------------------------------------------------------------------
; Sets pos to the first line shown, or (field_to_pos) to the variable at
; text + Y; or (copy_pair) the one at text + X to it. Keeps Y and C.
; ------------------------------------------------------------------------
top_to_pos:
        ldy     #top - text
field_to_pos:
        ldx     #pos - text
copy_pair:
        lda     text,y
        sta     text,x
        lda     text + 1,y
        sta     text + 1,x
        rts

; ------------------------------------------------------------------------
; Adds the variable at text + Y to the one at text + X.
; ------------------------------------------------------------------------
add_pair:
        lda     text,x
        clc
        adc     text,y
        sta     text,x
        lda     text + 1,x
        adc     text + 1,y
        sta     text + 1,x
        rts

; ------------------------------------------------------------------------
; Takes one from the variable at text + X (pos_back: from pos), unless it
; is 0.
;
; @return Z  set when it was 0
; ------------------------------------------------------------------------
pos_back:
        ldx     #pos - text
less_one:
        lda     text,x
        bne     @low
        lda     text + 1,x
        beq     @done
        dec     text + 1,x
@low:
        dec     text,x
        txa                             ; not 0
@done:
        rts

; ------------------------------------------------------------------------
; @return A  the character at pos; Z set when it is a RETURN; keeps X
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
        cmp     #RETURN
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
; Sets span to the variable at text + X less the one at text + Y. Keeps X
; and Y.
;
; @return A  its high byte, Z set when that is 0
; @return C  set when it is not below 0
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
; Points r1 (point_r0: r0) into the text, at the offset in the variable at
; text + Y. Keeps Y.
; ------------------------------------------------------------------------
        .assert r1 = r0 + 2, error, "point_r1's X"
point_r1:
        ldx     #r1 - r0
        .byte   $2C                     ; BIT: skips the next
point_r0:
        ldx     #0
        lda     text
        clc
        adc     text,y
        sta     r0,x
        lda     text + 1
        adc     text + 1,y
        sta     r0 + 1,x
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
; Moves pos on by one. Keeps X and C, and leaves Z clear, as pos never
; reaches $FFFF.
; ------------------------------------------------------------------------
pos_next:
        inc     pos
        bne     @done
        inc     pos + 1
@done:
        rts

; ------------------------------------------------------------------------
; Moves pos to the start of its line.
; ------------------------------------------------------------------------
line_start:
        jsr     pos_back
        beq     @done
        jsr     char_at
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
        beq     @done
        jsr     pos_next
        bne     line_end                ; always
@done:
        rts

; ------------------------------------------------------------------------
; Moves pos on to the next line's start; at the last line, to the end.
; Keeps X.
;
; @return C  set at the last line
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
; @return C  set
; ------------------------------------------------------------------------
cursor_column:
        ldy     #cursor - text
        jsr     field_to_pos
        jsr     line_start
        ldx     #cursor - text
        ldy     #pos - text
        jsr     difference
        beq     @small
        lda     #255
        sta     span
@small:
        lda     span
        sta     column
        rts

; ------------------------------------------------------------------------
; Handles a key or a click. With C=, only the cursor keys are taken, which
; then select; the others are left to the menus. After a
; press, pressed is set: whoever called has memo_drag follow the mouse.
; ------------------------------------------------------------------------
memo_handle_event:
        jsr     begin
        jsr     view_handle_event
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
        jsr     show_all
        jmp     clear_event

; ------------------------------------------------------------------------
; Draws the memo with what is selected now: the cursor shown steadily, as
; while typing, or not at all; and the Edit menu's commands to match.
; ------------------------------------------------------------------------
show_selection:
        jsr     update_commands
        jsr     selection
        bcc     no_cursor
        jsr     cursor_start
        jmp     draw_view
no_cursor:
        jsr     cursor_stop
        jmp     draw_view

; ------------------------------------------------------------------------
; A broadcast. The scroll bar moved (the window has only the one): shows
; from the line it names.
; ------------------------------------------------------------------------
bar_moved:
        lda     event + EVENT_COMMAND
        cmp     #CM_SCROLLBAR_CHANGED
        bne     @done
        lda     scroll + SB_VALUE
        sta     lines
        lda     scroll + SB_VALUE + 1
        sta     lines + 1
        lda     #0
        sta     pos
        sta     pos + 1
@line:
        ldx     #lines - text
        jsr     less_one
        beq     @there
        jsr     next_line
        jmp     @line
@there:
        jsr     pos_to_top
        jmp     draw_view
@done:
        rts

; ------------------------------------------------------------------------
; Moves the cursor left or right by one, within the text.
;
; @return C  set
; ------------------------------------------------------------------------
cursor_left:
        ldx     #cursor - text
        jsr     less_one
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
        jsr     next_line
        bcc     cursor_along
        rts                             ; the last line

cursor_up:
        jsr     cursor_column           ; pos at its line's start
        jsr     pos_back
        beq     cursor_done             ; the first line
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
        ldx     #length - text          ; to less from fewer
        ldy     #span - text
        jsr     difference
        jsr     copy_pair
        ldy     #from - text            ; what is after it moves down
        jsr     point_r0
        ldy     #to - text
        jsr     point_r1
        ldx     #length - text
        ldy     #from - text
        jsr     difference
        jsr     copy_up
        ldx     #cursor - text
        ldy     #from - text
        jsr     copy_pair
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
; Puts the character typed (the event's) in the place of what is selected,
; or in at the cursor. When its handle is full the text is let go, so that
; it can grow; without memory for that the character is refused, and a box
; says so. At TEXT_SIZE it is refused without.
;
; @return C  set
; ------------------------------------------------------------------------
insert_char:
        jsr     selection
        bcc     @room
        ldx     #length - text
        ldy     #size - text
        jsr     compare
        bcc     @room
        lda     size + 1
        cmp     #>TEXT_SIZE
        bcs     edit_done
        jsr     let_go
        ldx     size + 1
        inx
        jsr     grow_to
        bcc     @grown
        jsr     no_room                 ; C set
@grown:
        php
        jsr     hold
        plp
        bcs     edit_done
@room:
        ldx     #1
        stx     gap
        dex
        stx     gap + 1
        lda     #<(event + EVENT_CODE)
        sta     clip_data
        lda     #>(event + EVENT_CODE)
        sta     clip_data + 1
        ; fall through

; ------------------------------------------------------------------------
; Puts the gap bytes at clip_data in the place of what is selected, or in
; at the cursor; there must be room.
;
; @return C  set
; ------------------------------------------------------------------------
put_in:
        jsr     selection
        bcs     @none
        jsr     delete_selection
@none:
        ; The text from the cursor on moves up, the last byte first.
        ldx     #length - text
        ldy     #cursor - text
        jsr     difference
        jsr     point_r1
        ldx     #cursor - text          ; after them
        ldy     #gap - text
        jsr     add_pair
        ldx     #length - text
        jsr     add_pair
        ldy     #cursor - text
        jsr     point_r0
        lda     r0 + 1                  ; the last page first, not a whole one
        clc
        adc     span + 1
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

        lda     clip_data
        sta     r1
        lda     clip_data + 1
        sta     r1 + 1
        ldy     #anchor - text          ; where the cursor was
        jsr     point_r0
        ldx     #span - text
        ldy     #gap - text
        jsr     copy_pair
        jsr     copy_up
        jmp     edited

; ------------------------------------------------------------------------
; Copies what is selected to clip_data.
; ------------------------------------------------------------------------
memo_copy:
        jsr     begin
        lda     clip_data
        sta     r0
        lda     clip_data + 1
        sta     r0 + 1
        ldy     #from - text
        jsr     point_r1
        jmp     copy_up

; ------------------------------------------------------------------------
; Deletes what is selected, and shows it.
; ------------------------------------------------------------------------
memo_delete:
        jsr     begin
        jsr     delete_selection
        jmp     show_change

; ------------------------------------------------------------------------
; Puts the gap bytes at clip_data in (put_in), and shows them.
; ------------------------------------------------------------------------
memo_paste:
        jsr     begin
        jsr     put_in
        jmp     show_change

; ------------------------------------------------------------------------
; Moves the cursor to the mouse, dragged with the button held; above or
; below the text shown, or left or right of it, that scrolls it.
; ------------------------------------------------------------------------
memo_drag:
        jsr     begin
        ldx     #was - text
        ldy     #cursor - text
        jsr     copy_pair
        jsr     click
        ldx     #cursor - text
        jsr     @differs
        beq     @done
        ldx     #was - text
        ldy     #top - text
        jsr     copy_pair
        jsr     into_sight
        ldx     #top - text             ; the bar counts all the text's
        jsr     @differs                ; lines: only when it must
        beq     @show
        jmp     show_all
@show:
        jmp     show_selection
@differs:                               ; Z clear when it does from was
        ldy     #was - text
        jsr     difference
        ora     span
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
        jsr     pos_back
        beq     @column                 ; the first line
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
        pha
        jsr     top_to_pos
        pla
        tax
        inx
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
        pla
        beq     @lost
        jmp     show_selection
@lost:
        sec                             ; disabled
        jsr     cut_and_copy
        lda     #CM_PASTE
        jsr     disable_command
        jmp     no_cursor

; ------------------------------------------------------------------------
; Enables Cut and Copy while text is selected, Paste while the clipboard
; has text, and disables them otherwise. The command set is the active
; window's, so only while the memo has the focus.
; ------------------------------------------------------------------------
update_commands:
        jsr     selection
        jsr     cut_and_copy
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
; Enables Cut and Copy, or disables them (C set).
; ------------------------------------------------------------------------
cut_and_copy:
        php
        lda     #CM_CUT
        jsr     set_command
        plp
        lda     #CM_COPY
        bne     set_command             ; always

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
        jsr     begin
        ror     marked                  ; C clear when text is selected
        lda     #0
        sta     row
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
; letter ($C1 to $DA, in other programs' files) shows as its capital: bit 7
; is left off here, and stays in the text.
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
        bit     marked
        bmi     @cursor
        ldy     #from - text
        jsr     pos_vs_field
        bcc     @done
        ldy     #to - text
        jsr     pos_vs_field
        bcc     @reverse
        rts
@cursor:
        lda     pos
        cmp     cursor
        bne     @done
        lda     pos + 1
        cmp     cursor + 1
        bne     @done
        lda     row
        jsr     cursor_at               ; X: the column (kept)
        lda     memo + V_STATE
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
