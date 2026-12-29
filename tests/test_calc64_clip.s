; Unit test of CALC64's selection and its Edit menu (apps/calc64.s,
; assembled in whole), run under sim65: keys and commands go to the sheet
; view as events, and the cells, the selection and the clipboard must
; come out as expected. Checked: selecting with C= and the cursor keys;
; Copy's text and own part; Paste of the own part with the references
; moved, $ parts kept, #REF for those off the sheet, and none moved after
; a cut; the cells a block covers emptied; another program's text put in
; as if typed; what does not fit refused whole; the three commands on the
; input line while typing; DEL on what is selected; the cell under the
; mouse; a clipboard without room.
;
; The bands are handles from the real allocator, in a heap of the test's
; own (memtable); DECIMAL is linked in. The desktop's entries are returns,
; but for the clipboard (one block here), error_box (counted, its text
; kept), upper, and enable_command and disable_command (noted).
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../libraries/decimal ../tests/memtable memory kext zp

        .include "../apps/calc64.s"

        .export _main
        .import _exit
        .import entries
        .import mem_table, mem_init

T_ROOM          = 16384         ; the heap the bands are in
T_OWNER         = 20            ; CALC64's owner
T_CLIP          = CL_DATA + 1024 ; the clipboard's room
RETURN          = KEY_RETURN

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table and
        .res    $0800 - MAIN_ROOM ; its shared bytes

        .segment "ZEROPAGE"

t_to:       .res 2

        .segment "RODATA"

t_other:    .byte "NOTEPAD", 0  ; another program's name

        .segment "BSS"

t_check:    .res 1              ; the number of the check running
t_errors:   .res 1              ; the boxes shown
t_said:     .res 2              ; the last one's text
t_enabled:  .res 3              ; Cut, Copy and Paste: 1 when enabled
t_clip:     .res T_CLIP         ; the clipboard
t_new:      .res 1              ; not 0 between clip_new and clip_done
t_open:     .res 1              ; not 0 between clip_open and clip_close
t_full:     .res 1              ; not 0: the clipboard has no room
t_length:   .res 1              ; a string's length
t_row:      .res 2              ; a cell: row, column
t_col       = t_row + 1
t_heap:     .res T_ROOM

        .segment "CODE"

; Fails unless the byte at address holds value.
.macro EXPECT address, value
        inc     t_check
        lda     address
        cmp     #value
        beq     :+
        jmp     t_fail
:
.endmacro

.macro POKE_JMP entry, to
        lda     #$4C
        sta     entry
        lda     #<to
        sta     entry + 1
        lda     #>to
        sta     entry + 2
.endmacro

; Calls a routine with a string: A/X its address, t_length its length.
.macro WITH routine, string
        .local  bytes, over
        lda     #over - bytes
        sta     t_length
        lda     #<bytes
        ldx     #>bytes
        jsr     routine
        jmp     over
bytes:  .byte   string
over:
.endmacro

; A cell for the next macro: a column's letter and a row from 1.
.macro CELL col, row
        lda     #row - 1
        sta     t_row
        lda     #col - 'A'
        sta     t_col
.endmacro

; Puts a text into a cell as typed, and works the formulas out.
.macro PUT col, row, string
        CELL    col, row
        WITH    t_put, {string}
.endmacro

; The cell holds the text, as typed; shows it; is empty.
.macro HOLDS col, row, string
        inc     t_check
        CELL    col, row
        lda     #'h'
        sta     t_what
        WITH    t_cell_is, {string}
.endmacro
.macro SHOWS col, row, string
        inc     t_check
        CELL    col, row
        lda     #'s'
        sta     t_what
        WITH    t_cell_is, {string}
.endmacro
.macro EMPTY col, row
        inc     t_check
        CELL    col, row
        lda     #'h'
        sta     t_what
        lda     #0
        sta     t_length
        jsr     t_cell_is
.endmacro

; Selects from one cell (the anchor) to another (the cursor).
.macro SELECT col, row, to_col, to_row
        lda     #row - 1
        sta     anc_row
        lda     #col - 'A'
        sta     anc_col
        lda     #to_row - 1
        sta     cur_row
        lda     #to_col - 'A'
        sta     cur_col
.endmacro
.macro AT col, row
        SELECT  col, row, col, row
.endmacro

; The cursor and the anchor are at these cells.
.macro CURSOR col, row
        EXPECT  cur_row, row - 1
        EXPECT  cur_col, col - 'A'
.endmacro
.macro ANCHOR col, row
        EXPECT  anc_row, row - 1
        EXPECT  anc_col, col - 'A'
.endmacro

; The sheet takes a key, with modifiers; a command.
.macro KEY code, mods
        lda     #code
        ldx     #mods
        jsr     t_key
.endmacro
.macro COMMAND command
        lda     #command
        jsr     t_command
.endmacro

; The clipboard's text is the string; its own part's lines are.
.macro CLIP_TEXT_IS string
        inc     t_check
        WITH    t_text_is, {string}
.endmacro
.macro CLIP_OWN_IS string
        inc     t_check
        WITH    t_own_is, {string}
.endmacro
; Its own part's head.
.macro CLIP_HEAD row, col, last_row, last_col, was_cut
        inc     t_check
        lda     #row
        ldx     #0
        jsr     t_head_is
        lda     #col
        ldx     #1
        jsr     t_head_is
        lda     #last_row
        ldx     #2
        jsr     t_head_is
        lda     #last_col
        ldx     #3
        jsr     t_head_is
        lda     #was_cut
        ldx     #4
        jsr     t_head_is
.endmacro

; Another program's text in the clipboard.
.macro FOREIGN string
        WITH    t_foreign, {string}
.endmacro

; A box was shown with this text since the last check of it; none was.
.macro SAID message
        EXPECT  t_errors, 1
        EXPECT  t_said, <message
        EXPECT  t_said + 1, >message
        lda     #0
        sta     t_errors
.endmacro
.macro SILENT
        EXPECT  t_errors, 0
.endmacro

; The input line while typing: its text and text cursor set; its text is.
.macro TYPING string, at
        WITH    t_typing, {string}
        lda     #at
        sta     edit_pos
.endmacro
.macro LINE_IS string
        inc     t_check
        WITH    t_line_is, {string}
.endmacro

; The mouse in the sheet view.
.macro MOUSE column, line
        lda     #<(column)
        sta     rel_x
        lda     #<(line)
        sta     rel_y
        jsr     mouse_cell
.endmacro

_main:
        lda     #<entries               ; DECIMAL's entries, as init does
        sta     dec_base
        lda     #>entries
        sta     dec_base + 1

        jsr     mem_table               ; the allocator, its heap t_heap
        lda     #<t_heap
        sta     r0
        lda     #>t_heap
        sta     r0 + 1
        lda     #<(t_heap + T_ROOM)
        sta     r1
        lda     #>(t_heap + T_ROOM)
        sta     r1 + 1
        jsr     mem_init

        lda     #<MAIN_ROOM             ; a return at each of the desktop's
        sta     t_to                    ; entries
        lda     #>MAIN_ROOM
        sta     t_to + 1
        ldy     #0
@room:
        lda     #$60
        sta     (t_to),y
        iny
        bne     @room
        inc     t_to + 1
        lda     t_to + 1
        cmp     #$08
        bne     @room
        POKE_JMP error_box, t_box
        POKE_JMP upper, t_upper
        POKE_JMP enable_command, t_enable
        POKE_JMP disable_command, t_disable
        POKE_JMP clip_new, t_clip_new
        POKE_JMP clip_done, t_clip_done
        POKE_JMP clip_open, t_clip_open
        POKE_JMP clip_close, t_clip_close
        lda     #CLIP_NONE
        sta     clip_type

        lda     #T_OWNER                ; an empty sheet, as init has it
        sta     owner
        jsr     empty_sheet
        lda     sheet + V_STATE
        ora     #SF_FOCUSED
        sta     sheet + V_STATE

        PUT     'A', 1, "2"
        PUT     'A', 2, "3"
        PUT     'A', 3, "hello"
        PUT     'A', 4, "'007"
        PUT     'B', 1, "=A1+A2"
        PUT     'B', 2, "=SUM(A1:A2)*2"
        PUT     'C', 1, "12.5"

        ; ---- Selecting: C= and a cursor key moves the cursor alone, a
        ; cursor key alone takes the anchor along.
        AT      'A', 1
        KEY     KEY_DOWN, MOD_CBM
        KEY     KEY_RIGHT, MOD_CBM
        CURSOR  'B', 2
        ANCHOR  'A', 1
        EXPECT  sel_lo, 0
        EXPECT  sel_lo + 1, 0
        EXPECT  sel_hi, 1
        EXPECT  sel_hi + 1, 1
        KEY     KEY_DOWN, 0
        CURSOR  'B', 3
        ANCHOR  'B', 3
        KEY     KEY_UP, MOD_CBM         ; backwards: the anchor is the last
        KEY     KEY_UP, MOD_CBM
        KEY     KEY_LEFT, MOD_CBM
        CURSOR  'A', 1
        ANCHOR  'B', 3
        jsr     select_box
        EXPECT  sel_lo, 0
        EXPECT  sel_lo + 1, 0
        EXPECT  sel_hi, 2
        EXPECT  sel_hi + 1, 1
        KEY     KEY_HOME, MOD_CBM       ; not a cursor key: the menus'
        ANCHOR  'B', 3
        KEY     'x', MOD_CBM
        EXPECT  editing, 0
        KEY     KEY_DOWN, MOD_CBM       ; typing: the cursor's cell alone
        KEY     'x', 0
        EXPECT  editing, 1
        CURSOR  'A', 2
        ANCHOR  'A', 2
        KEY     KEY_STOP, 0
        EXPECT  editing, 0
        SHOWS   'A', 2, "3"

        ; ---- The commands: Cut and Copy with the focus, Paste once the
        ; clipboard has text.
        jsr     set_commands
        EXPECT  t_enabled, 1
        EXPECT  t_enabled + 1, 1
        EXPECT  t_enabled + 2, 0

        ; ---- Copy: the values as text, then the own part.
        SELECT  'A', 1, 'B', 2
        COMMAND CM_COPY
        SILENT
        EXPECT  clip_type, CLIP_TEXT
        EXPECT  t_enabled + 2, 1
        CLIP_TEXT_IS {"2", TAB, "5", RETURN, "3", TAB, "10", RETURN}
        CLIP_HEAD 0, 0, 1, 1, 0
        CLIP_OWN_IS {"A1 2", RETURN, "B1 =A1+A2", RETURN, "A2 3", RETURN, "B2 =SUM(A1:A2)*2", RETURN}
        SHOWS   'A', 1, "2"             ; still there

        ; Backwards selected, the same block.
        SELECT  'B', 2, 'A', 1
        COMMAND CM_COPY
        CLIP_HEAD 0, 0, 1, 1, 0

        ; ---- Paste elsewhere: the references moved with it.
        AT      'D', 5
        COMMAND CM_PASTE
        SILENT
        HOLDS   'D', 5, "2"
        HOLDS   'E', 5, "=D5+D6"
        SHOWS   'E', 5, "5"
        HOLDS   'D', 6, "3"
        HOLDS   'E', 6, "=SUM(D5:D6)*2"
        SHOWS   'E', 6, "10"
        CURSOR  'D', 5
        EXPECT  changed, 1

        ; A sheet's last cells: the block just fits, with longer numbers.
        AT      'Y', 254
        COMMAND CM_PASTE
        SILENT
        HOLDS   'Z', 254, "=Y254+Y255"
        HOLDS   'Z', 255, "=SUM(Y254:Y255)*2"
        SHOWS   'Z', 255, "10"

        ; ---- Past the edge it is refused whole.
        AT      'Z', 1
        COMMAND CM_PASTE
        SAID    no_fit
        EMPTY   'Z', 1
        AT      'A', 255
        COMMAND CM_PASTE
        SAID    no_fit
        EMPTY   'A', 255

        ; ---- A $ keeps its part; either part, or both.
        PUT     'C', 3, "=$a$1+A$2+$A2+A1"
        HOLDS   'C', 3, "=$A$1+A$2+$A2+A1"
        SHOWS   'C', 3, "10"
        AT      'C', 3
        COMMAND CM_COPY
        CLIP_TEXT_IS {"10", RETURN}
        AT      'D', 4
        COMMAND CM_PASTE
        HOLDS   'D', 4, "=$A$1+B$2+$A3+B2"

        ; ---- Off the sheet: #REF, the formula's error; a range with a
        ; corner off it too.
        AT      'B', 1
        COMMAND CM_COPY
        AT      'A', 6
        COMMAND CM_PASTE
        SILENT
        HOLDS   'A', 6, "=#REF+#REF"
        SHOWS   'A', 6, "#REF"
        PUT     'C', 2, "=SUM(A1:A2)"
        AT      'C', 2
        COMMAND CM_COPY
        AT      'G', 1
        COMMAND CM_PASTE
        HOLDS   'G', 1, "=SUM(#REF:E1)"
        SHOWS   'G', 1, "#REF"
        ; As typed, or read from a file, it is a formula still.
        PUT     'G', 2, "=#REF+1"
        HOLDS   'G', 2, "=#REF+1"
        SHOWS   'G', 2, "#REF"
        PUT     'G', 3, "=#RE+1"        ; not one: text
        HOLDS   'G', 3, "'=#RE+1"
        PUT     'G', 4, "=G2+1"         ; its error is passed on
        SHOWS   'G', 4, "#REF"

        ; ---- Cut: the cell is emptied, and its references stay.
        PUT     'F', 1, "=A1*2"
        AT      'F', 1
        COMMAND CM_CUT
        SILENT
        EMPTY   'F', 1
        CLIP_HEAD 0, 5, 0, 5, 1
        AT      'G', 6
        COMMAND CM_PASTE
        HOLDS   'G', 6, "=A1*2"
        SHOWS   'G', 6, "4"

        ; ---- A block covers its cells: the empty ones are emptied.
        PUT     'E', 12, "old"          ; where B3, empty, comes
        PUT     'F', 12, "stays"
        SELECT  'A', 1, 'B', 3
        COMMAND CM_COPY
        CLIP_TEXT_IS {"2", TAB, "5", RETURN, "3", TAB, "10", RETURN, "hello", RETURN}
        AT      'D', 10
        COMMAND CM_PASTE
        HOLDS   'D', 12, "hello"
        EMPTY   'E', 12
        HOLDS   'F', 12, "stays"

        ; ---- The text: a number in full, an error, text without its ',
        ; an empty row, TABs only up to the last cell filled.
        PUT     'J', 1, "123456789012"
        PUT     'K', 1, "=1/0"
        PUT     'L', 3, "'=x"
        PUT     'J', 4, "'12"
        SELECT  'J', 1, 'L', 5
        COMMAND CM_COPY
        CLIP_TEXT_IS {"123456789012", TAB, "#DIV/0", RETURN, RETURN, TAB, TAB, "=x", RETURN, "12", RETURN, RETURN}
        CLIP_HEAD 0, 9, 4, 11, 0
        CLIP_OWN_IS {"J1 123456789012", RETURN, "K1 =1/0", RETURN, "L3 '=x", RETURN, "J4 '12", RETURN}

        ; ---- A formula too long once moved: refused whole.
        PUT     'M', 1, "=A1+A2+A3+A4+A5+A6+A7+A8+A9+A9"
        PUT     'N', 1, "7"
        SELECT  'M', 1, 'N', 1
        COMMAND CM_COPY
        AT      'M', 2
        COMMAND CM_PASTE
        SAID    too_long
        EMPTY   'M', 2
        EMPTY   'N', 2
        AT      'N', 1                  ; a column on: as long as it was
        COMMAND CM_PASTE
        SILENT
        HOLDS   'N', 1, "=B1+B2+B3+B4+B5+B6+B7+B8+B9+B9"
        HOLDS   'O', 1, "7"

        ; ---- Another program's text: as if typed, a line a row, a TAB
        ; the next column; nothing is moved.
        PUT     'H', 14, "9"
        FOREIGN {"1", TAB, "2", RETURN, "=A1+1", TAB, "x y", RETURN, "'12", RETURN}
        AT      'H', 11
        COMMAND CM_PASTE
        SILENT
        HOLDS   'H', 11, "1"
        HOLDS   'I', 11, "2"
        HOLDS   'H', 12, "=A1+1"
        SHOWS   'H', 12, "3"
        HOLDS   'I', 12, "x y"
        HOLDS   'H', 13, "'12"
        HOLDS   'H', 14, "9"            ; no row after the last RETURN
        ; An empty piece empties its cell; a last line without its end.
        PUT     'I', 16, "old"
        FOREIGN {"a", TAB, TAB, "b", RETURN, "c"}
        AT      'H', 16
        COMMAND CM_PASTE
        HOLDS   'H', 16, "a"
        EMPTY   'I', 16
        HOLDS   'J', 16, "b"
        HOLDS   'H', 17, "c"
        ; 30 characters go in, 31 are refused, and nothing is put in.
        FOREIGN {"ok", RETURN, "abcdefghijklmnopqrstuvwxyzabcd"}
        AT      'H', 20
        COMMAND CM_PASTE
        SILENT
        HOLDS   'H', 21, "abcdefghijklmnopqrstuvwxyzabcd"
        FOREIGN {"no", RETURN, "abcdefghijklmnopqrstuvwxyzabcde"}
        AT      'H', 23
        COMMAND CM_PASTE
        SAID    too_long
        EMPTY   'H', 23
        ; Past the edge: to the right, and below.
        FOREIGN {"a", TAB, "b"}
        AT      'Z', 30
        COMMAND CM_PASTE
        SAID    no_fit
        EMPTY   'Z', 30
        FOREIGN {"a", RETURN, "b"}
        AT      'A', 255
        COMMAND CM_PASTE
        SAID    no_fit
        EMPTY   'A', 255
        FOREIGN {"a", RETURN}           ; the last row itself takes a line
        COMMAND CM_PASTE
        SILENT
        HOLDS   'A', 255, "a"

        ; ---- While typing the commands are the input line's.
        TYPING  "ab", 1
        FOREIGN {"XY", TAB, "Z", RETURN, "W"}
        COMMAND CM_PASTE
        LINE_IS "aXYb"
        EXPECT  edit_pos, 3
        EXPECT  editing, 1
        EXPECT  edited, 1
        TYPING  "12345678901234567890123456789", 29
        FOREIGN "XYZ"
        COMMAND CM_PASTE                ; as far as it fits
        LINE_IS "12345678901234567890123456789X"
        COMMAND CM_COPY                 ; all of the line, nothing of its own
        CLIP_TEXT_IS "12345678901234567890123456789X"
        EXPECT  t_clip + CL_OWN, 0
        EXPECT  editing, 1
        TYPING  "=A1+", 4
        COMMAND CM_CUT
        CLIP_TEXT_IS "=A1+"
        EXPECT  edit_len, 0
        EXPECT  edit_pos, 0
        lda     #0
        sta     editing
        ; A line copied is text to the cells too.
        AT      'P', 1
        COMMAND CM_PASTE
        HOLDS   'P', 1, "'=A1+"

        ; ---- DEL empties what is selected, one cell or more.
        PUT     'Q', 1, "1"
        PUT     'Q', 2, "2"
        PUT     'R', 1, "=Q1+Q2"
        PUT     'R', 3, "keep"
        AT      'Q', 2
        KEY     KEY_DELETE, 0
        EMPTY   'Q', 2
        SHOWS   'R', 1, "1"
        SELECT  'R', 2, 'Q', 1
        KEY     KEY_DELETE, 0
        EMPTY   'Q', 1
        EMPTY   'R', 1
        HOLDS   'R', 3, "keep"
        CURSOR  'Q', 1                  ; and it stays selected
        ANCHOR  'R', 2

        ; ---- A clipboard without room: a box, and Cut takes nothing.
        PUT     'S', 1, "5"
        AT      'S', 1
        inc     t_full
        COMMAND CM_CUT
        SAID    no_room
        HOLDS   'S', 1, "5"
        dec     t_full

        ; ---- Without the focus the three are disabled.
        lda     sheet + V_STATE
        and     #<~SF_FOCUSED
        sta     sheet + V_STATE
        jsr     set_commands
        EXPECT  t_enabled, 0
        EXPECT  t_enabled + 1, 0
        EXPECT  t_enabled + 2, 0

        ; ---- The cell under the mouse: 4 columns of 8 after the row
        ; numbers, 19 rows under the letters; past an edge the next one
        ; that way.
        lda     #10
        sta     top_row
        lda     #2
        sta     left_col
        lda     #<input                 ; measured by the sheet's own size,
        sta     self                    ; whichever view self is: a drag
        lda     #>input                 ; goes on after the input line was
        sta     self + 1                ; drawn
        jsr     measure
        EXPECT  vis_rows, 19
        EXPECT  vis_cols, 4
        lda     #<sheet
        sta     self
        lda     #>sheet
        sta     self + 1
        MOUSE   4, 1                    ; the first cell shown
        EXPECT  outside, 0
        EXPECT  want_row, 10
        EXPECT  want_col, 2
        MOUSE   35, 19                  ; the last
        EXPECT  outside, 0
        EXPECT  want_row, 28
        EXPECT  want_col, 5
        MOUSE   2, 0                    ; on the row numbers and the letters
        EXPECT  outside, 2
        EXPECT  want_row, 9
        EXPECT  want_col, 1
        MOUSE   37, 21                  ; past the last column, below
        EXPECT  outside, 2
        EXPECT  want_row, 29
        EXPECT  want_col, 6
        MOUSE   -3, -2                  ; left of the view and above it
        EXPECT  want_row, 9
        EXPECT  want_col, 1
        lda     #0                      ; at the sheet's first cell: no
        sta     top_row                 ; further
        sta     left_col
        MOUSE   0, 0
        EXPECT  want_row, 0
        EXPECT  want_col, 0
        lda     #ROWS - 3               ; and at its last
        sta     top_row
        lda     #COLUMNS - 2
        sta     left_col
        MOUSE   30, 15
        EXPECT  want_row, ROWS - 1
        EXPECT  want_col, COLUMNS - 1

        ; ---- The scroll bars: where the sheet is, of what is left out of
        ; sight, a page what is shown. No further than the last row and
        ; column at the edge.
        jsr     show_place
        EXPECT  top_row, ROWS - 19
        EXPECT  left_col, COLUMNS - 4
        EXPECT  rows_bar + SB_VALUE, ROWS - 19
        EXPECT  rows_bar + SB_VALUE + 1, 0
        EXPECT  rows_bar + SB_MAX, ROWS - 19
        EXPECT  rows_bar + SB_MAX + 1, 0
        EXPECT  rows_bar + SB_PAGE, 19
        EXPECT  cols_bar + SB_VALUE, COLUMNS - 4
        EXPECT  cols_bar + SB_VALUE + 1, 0
        EXPECT  cols_bar + SB_MAX, COLUMNS - 4
        EXPECT  cols_bar + SB_MAX + 1, 0
        EXPECT  cols_bar + SB_PAGE, 4

        ; One moved: the sheet is shown from there, the cursor and the
        ; selection as they were, also while the file is read; another
        ; broadcast does nothing.
        lda     #5
        sta     cur_row
        sta     cur_col
        jsr     anchor_here
        lda     #100
        sta     rows_bar + SB_VALUE
        lda     #7
        sta     cols_bar + SB_VALUE
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_RELEASED_FOCUS
        sta     event + EVENT_COMMAND
        jsr     sheet_handle_event
        EXPECT  top_row, ROWS - 19
        EXPECT  left_col, COLUMNS - 4
        lda     #1
        sta     busy
        lda     #CM_SCROLLBAR_CHANGED
        sta     event + EVENT_COMMAND
        jsr     sheet_handle_event
        lda     #0
        sta     busy
        EXPECT  top_row, 100
        EXPECT  left_col, 7
        EXPECT  drawn_top, 100
        EXPECT  drawn_top + 1, 7
        EXPECT  cur_row, 5
        EXPECT  cur_col, 5
        EXPECT  sel_lo, 5
        EXPECT  sel_hi, 5

        ; The cursor moved: it comes in sight, and the bars follow.
        jsr     move_right
        jsr     refresh
        EXPECT  top_row, 5
        EXPECT  left_col, 6
        EXPECT  rows_bar + SB_VALUE, 5
        EXPECT  cols_bar + SB_VALUE, 6

        ; A window too low for a row: none shown, and nothing past it.
        lda     sheet + V_H
        pha
        lda     #0
        sta     sheet + V_H
        jsr     show_place
        EXPECT  vis_rows, 0
        EXPECT  rows_bar + SB_PAGE, 0
        EXPECT  top_row, 5
        pla
        sta     sheet + V_H

        ; Every band left again.
        EXPECT  nest, 0
        lda     #0
        tax
        jmp     _exit

t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Keeps a string for a routine: its address in t_to. Keeps A and X as
; t_to.
; ------------------------------------------------------------------------
t_string:
        sta     t_to
        stx     t_to + 1
        rts

; ------------------------------------------------------------------------
; Puts a string into a cell as typed (t_row, t_col), and works the
; formulas out.
; ------------------------------------------------------------------------
t_put:
        jsr     t_string
        jsr     t_to_edit
        jsr     t_want
        jsr     enter_text
        bcs     t_fail
        jmp     recalc

; Copies the string into edit, ending in 0.
t_to_edit:
        ldy     #0
@copy:
        cpy     t_length
        beq     @copied
        lda     (t_to),y
        sta     edit,y
        iny
        bne     @copy
@copied:
        lda     #0
        sta     edit,y
        sty     edit_len
        rts

t_want:
        lda     t_row
        sta     want_row
        lda     t_col
        sta     want_col
        rts

; ------------------------------------------------------------------------
; Fails unless the cell t_row, t_col holds the string as typed (t_what
; 'h') or shows it (in full); an empty string: it is empty.
; ------------------------------------------------------------------------
t_cell_is:
        jsr     t_string
        jsr     t_want
        lda     want_row
        jsr     enter_band
        lda     #0
        sta     text_at
        jsr     find
        bne     @made
        lda     t_what
        cmp     #'s'
        bne     @holds
        lda     #COL_W - 1
        jsr     cell_text
        jmp     @made
@holds:
        jsr     put_contents
@made:
        jsr     leave_band
        lda     text_at
        cmp     t_length
        bne     t_differ
        lda     #<text
        ldx     #>text
        ; fall through

; Fails unless t_length bytes at A/X are the string's.
t_same:
        sta     @byte + 1
        stx     @byte + 2
        ldy     #0
@char:
        cpy     t_length
        beq     @same
@byte:
        lda     $FFFF,y
        cmp     (t_to),y
        bne     t_differ
        iny
        bne     @char
@same:
        rts
t_differ:
        jmp     t_fail

        .segment "BSS"
t_what:     .res 1
        .segment "CODE"

; ------------------------------------------------------------------------
; Fails unless the clipboard's text is the string.
; ------------------------------------------------------------------------
t_text_is:
        jsr     t_string
        lda     t_clip + CL_LENGTH + 1
        bne     t_differ
        lda     t_clip + CL_LENGTH
        cmp     t_length
        bne     t_differ
        lda     #<(t_clip + CL_DATA)
        ldx     #>(t_clip + CL_DATA)
        jmp     t_same

; ------------------------------------------------------------------------
; Fails unless the clipboard's own part, after its head, is the string.
; ------------------------------------------------------------------------
t_own_is:
        jsr     t_string
        lda     t_clip + CL_OWN + 1
        bne     t_differ
        lda     t_clip + CL_OWN
        sec
        sbc     #OWN_HEAD
        cmp     t_length
        bne     t_differ
        jsr     t_own_at
        jmp     t_same

; Gives A/X where the own part's lines are: past the text and the head.
t_own_at:
        lda     #<(t_clip + CL_DATA + OWN_HEAD)
        clc
        adc     t_clip + CL_LENGTH
        pha
        lda     #>(t_clip + CL_DATA + OWN_HEAD)
        adc     t_clip + CL_LENGTH + 1
        tax
        pla
        rts

; Fails unless byte X of the own part's head is A.
t_head_is:
        pha
        txa
        pha
        jsr     t_own_at
        sec
        sbc     #OWN_HEAD
        sta     t_to
        txa
        sbc     #0
        sta     t_to + 1
        pla
        tay
        pla
        cmp     (t_to),y
        bne     t_differ
        rts

; ------------------------------------------------------------------------
; Puts another program's text in the clipboard.
; ------------------------------------------------------------------------
t_foreign:
        jsr     t_string
        lda     #CLIP_TEXT
        sta     t_clip + CL_TYPE
        sta     clip_type
        lda     t_length
        sta     t_clip + CL_LENGTH
        lda     #0
        sta     t_clip + CL_LENGTH + 1
        sta     t_clip + CL_OWN
        sta     t_clip + CL_OWN + 1
        ldx     #$FF
@name:
        inx
        lda     t_other,x
        sta     t_clip + CL_FROM,x
        bne     @name
        ldy     #0
@copy:
        cpy     t_length
        beq     @done
        lda     (t_to),y
        sta     t_clip + CL_DATA,y
        iny
        bne     @copy
@done:
        rts

; ------------------------------------------------------------------------
; Starts typing with the string on the input line.
; ------------------------------------------------------------------------
t_typing:
        jsr     t_string
        jsr     t_to_edit
        lda     #1
        sta     editing
        lda     #0
        sta     edited
        sta     edit_first
        rts

; Fails unless the input line is the string.
t_line_is:
        jsr     t_string
        lda     edit_len
        cmp     t_length
        bne     @differ
        lda     #<edit
        ldx     #>edit
        jmp     t_same
@differ:
        jmp     t_fail

; ------------------------------------------------------------------------
; The sheet view takes a key (A, with modifiers X), or a command (A).
; ------------------------------------------------------------------------
t_key:
        sta     event + EVENT_CODE
        stx     event + EVENT_MODS
        lda     #EV_KEY_DOWN
        bne     t_event                 ; always
t_command:
        sta     event + EVENT_COMMAND
        lda     #EV_COMMAND
t_event:
        sta     event + EVENT_TYPE
        lda     #<sheet
        sta     self
        lda     #>sheet
        sta     self + 1
        jmp     sheet_handle_event

; ------------------------------------------------------------------------
; The desktop's error_box: counted, its text kept. C set, as it gives.
; ------------------------------------------------------------------------
t_box:
        sta     t_said
        stx     t_said + 1
        inc     t_errors
        sec
        rts

; The desktop's upper: A in capitals if a letter. Keeps X and Y.
t_upper:
        cmp     #'a'
        bcc     @done
        cmp     #'z' + 1
        bcs     @done
        and     #$DF
@done:
        rts

; The desktop's enable_command and disable_command: noted for the three.
t_enable:
        ldx     #1
        bne     t_note                  ; always
t_disable:
        ldx     #0
t_note:
        sec
        sbc     #CM_CUT
        cmp     #3
        bcs     @other
        tay
        txa
        sta     t_enabled,y
@other:
        rts

; ------------------------------------------------------------------------
; The clipboard: one block, never both new and open. A new one's header
; is filled in as the desktop does, from CALC64; clip_done checks that
; exactly what was counted was written.
; ------------------------------------------------------------------------
t_clip_new:
        ldy     t_full
        bne     @no
        ldy     t_open
        bne     t_clip_wrong
        ldy     t_new
        bne     t_clip_wrong
        sta     t_clip + CL_LENGTH
        stx     t_clip + CL_LENGTH + 1
        lda     r0
        sta     t_clip + CL_OWN
        lda     r0 + 1
        sta     t_clip + CL_OWN + 1
        lda     #CLIP_TEXT
        sta     t_clip + CL_TYPE
        ldx     #$FF
@name:
        inx
        lda     app_name,x
        sta     t_clip + CL_FROM,x
        bne     @name
        jsr     t_clip_end              ; it has the room?
        lda     t_to
        cmp     #<(t_clip + T_CLIP)
        lda     t_to + 1
        sbc     #>(t_clip + T_CLIP)
        bcs     t_clip_wrong
        inc     t_new
        lda     #<t_clip
        ldx     #>t_clip
        clc
        rts
@no:
        sec
        rts

t_clip_done:
        dec     t_new
        bne     t_clip_wrong
        jsr     t_clip_end
        lda     t_to
        cmp     emit_to + 1
        bne     t_clip_wrong
        lda     t_to + 1
        cmp     emit_to + 2
        bne     t_clip_wrong
        lda     #CLIP_TEXT
        sta     clip_type
        rts

t_clip_open:
        lda     t_new
        ora     t_open
        bne     t_clip_wrong
        inc     t_open
        lda     #<t_clip
        ldx     #>t_clip
        clc
        rts

t_clip_close:
        dec     t_open
        bne     t_clip_wrong
        rts
t_clip_wrong:
        jmp     t_fail

; Points t_to past the clipboard's data: its text and own part.
t_clip_end:
        lda     #<(t_clip + CL_DATA)
        clc
        adc     t_clip + CL_LENGTH
        sta     t_to
        lda     #>(t_clip + CL_DATA)
        adc     t_clip + CL_LENGTH + 1
        sta     t_to + 1
        lda     t_to
        clc
        adc     t_clip + CL_OWN
        sta     t_to
        lda     t_to + 1
        adc     t_clip + CL_OWN + 1
        sta     t_to + 1
        rts
