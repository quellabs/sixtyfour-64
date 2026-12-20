; CALC64, the spreadsheet: one window with a sheet of 26 columns by 255
; rows. A view of its own draws the input line (so that its blinking
; cursor redraws only that line); the sheet view draws the column
; letters, then the rows of cells. The cursor keys or a click move the
; cell cursor; typing replaces a cell, F1 or a click on the input line
; edits it, RETURN puts it in, RUN/STOP cancels. While typing, LEFT,
; RIGHT, HOME and CLR move in the text, DEL and INST delete before and
; after the cursor; DEL clears the cell when not typing. A cell
; holds a DECIMAL number; a formula, typed with = first; or text:
; anything that does not read as a number, or starts with '.
;
; A formula is kept as its text (in capitals, without spaces), with its
; value and how it came out (ok or an error). After every change all
; formulas are worked out again, in passes over the records (recalc).
;
; Only filled cells take memory: records sorted by row then column, in a
; system handle that grows GROW bytes at a time and shrinks for a new
; sheet. The system may move it between events, so its address is read
; again at the start of each (get_base). The File menu reads and writes
; the sheet as a SEQ file on drive 8, one line per cell.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "request.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "controls.inc"
        .include "filedlg.inc"
        .include "decimal.inc"

COLUMNS         = 26            ; A to Z
ROWS            = 255           ; 1 to 255
COL_W           = 8             ; a column's characters
HEAD_W          = 4             ; the row numbers' ("255 ")
TOP_ROWS        = 1             ; the sheet's column letters
EDIT_MAX        = 30            ; the characters a cell's text may have
TEXT_MAX        = 40            ; text's room: a line of the file, with 0
MAX_DEPTH       = 5             ; how deep a formula's ( may nest
GROW            = 512           ; the records' room grows by this
NAME_MAX        = 16            ; a file name's characters
DEVICE          = 8
UNIT            = 2             ; the channel files go through
IO_SIZE         = 256           ; the bytes read or written at once

; A cell's record: address, kind, data length, then the data: a number
; (DEC_SIZE bytes), text (its characters), or a formula: its value, its
; status, its text with the = (a number's value and a formula's are in
; the same place).
REC_ROW         = 0
REC_COL         = 1
REC_KIND        = 2
REC_LEN         = 3
REC_DATA        = 4
F_STATUS        = REC_DATA + DEC_SIZE
F_TEXT          = F_STATUS + 1

KIND_TEXT       = 1
KIND_NUMBER     = 2
KIND_FORMULA    = 3

; A formula's status: 0 when its value is right, or an error, or STALE.
ERR_DIV0        = DEC_ERR_DIV0  ; #DIV/0
ERR_OVER        = DEC_ERR_OVER  ; #OVER
ERR_VALUE       = 3             ; #VALUE: text where a number is needed
ERR_CYCLE       = 4             ; #CYCLE
STALE           = $80           ; out of date

; The functions, in the order of their names (names).
F_SUM           = 0
F_MAX           = 1
F_MIN           = 2
F_COUNT         = 3
F_AVG           = 4
F_REF           = 5             ; a plain reference: as SUM, text an error

CM_NEW          = CM_USER
CM_OPEN         = CM_USER + 1
CM_SAVE         = CM_USER + 2
CM_SAVE_AS      = CM_USER + 3
CM_CALC_QUIT    = CM_USER + 4

        .segment "TAG"

        APPLICATION 1, init, quit, "CALC64", "DECIMAL", "FILEDLG"

        .segment "DATA"

window:     WINDOW_OF calc_class, 0, 1, 40, 23, title, 0, WF_ALL, file_list, commands
input:      VIEW   input_class, 1, 1, 38, 1, SF_VISIBLE, 0, EV_MOUSE_DOWN, GF_GROW_HI_X
sheet:      VIEW   sheet_class, 1, 2, 38, 20, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN, GF_GROW_SIZE
decimal_name    = need_1        ; the tag's names
dialog_name     = need_2

; DECIMAL's and FILEDLG's entries, set at init; dec_jump at each call
; (dec_entry).
dec_to_text:    jmp     $0000
dec_jump:       jmp     $0000
fd_run:         jmp     $0000

; open_rq's length is set at each opening (its high byte stays 0).
open_rq:    REQUEST DEVICE, UNIT, IO_OPEN, command, 0, 0
read_rq:    REQUEST DEVICE, UNIT, IO_READ, io_buf, IO_SIZE, 0
write_rq:   REQUEST DEVICE, UNIT, IO_WRITE, io_buf, 0, 0
close_rq:   REQUEST DEVICE, UNIT, IO_CLOSE, 0, 0, 0

        .segment "RODATA"

calc_class:
        .word   view_draw, calc_handle_event, window_set_state
        .word   group_change_bounds, calc_valid, view_shutdown
sheet_class:
        .word   sheet_draw, sheet_handle_event, sheet_set_state
        .word   view_change_bounds, view_valid, view_shutdown
input_class:
        .word   input_draw, input_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

file_list:  .byte 1
            .word file_menu
file_menu:  .word file_title
            .byte 6
            ITEM  CM_NEW, 'n', new_text
            ITEM  CM_OPEN, 'o', open_text
            ITEM  CM_SAVE, 's', save_text
            ITEM  CM_SAVE_AS, 0, save_as_text
            SEPARATOR
            ITEM  CM_CALC_QUIT, 0, quit_text

file_title:     .byte "File", 0
new_text:       .byte "New", 0
open_text:      .byte "Open...", 0
save_text:      .byte "Save", 0
save_as_text:   .byte "Save as...", 0
quit_text:      .byte "Quit Calc64", 0
open_title:     .byte " Open ", 0
save_as_title:  .byte " Save as ", 0
untitled:       .byte " Untitled", 0
write_prefix:   .byte "@0:"
suffix:         .byte ",S,"         ; then R or W
save_question:  .byte "Save the changes?", 0
not_read:       .byte "The file could not be read.", 0
not_found:      .byte "There is no file of that name.", 0
not_sheet:      .byte "That is not a Calc64 sheet.", 0
not_written:    .byte "The file could not be written.", 0
full_text:      .byte "The sheet is full.", 0
not_formula:    .byte "That is not a formula.", 0
names:          .byte "SUM(MAX(MIN(COUNT(AVG(", 0
result_at:      .byte 0, 7, 14, 21, 21, 0 ; by function: its accumulator
one:            .byte $41, $10, 0, 0, 0, 0, 0 ; 1, in DECIMAL
errors:         .byte "#DIV/0", 0, "#OVER", 0, "#VALUE", 0, "#CYCLE", 0
error_at:       .byte 0, 7, 13, 20
magic:          .byte "CALC64 1", 0
MAGIC_LEN       = 8

        .segment "BSS"

owner:      .res 1              ; init's: the owner the system gave
commands:   .res 32             ; the window's command set
; The window's title: " ", then the file's name, or " Untitled".
title:      .res NAME_MAX + 2
name:       .res NAME_MAX + 1   ; the file's name, ending in 0; empty: none
missing:    .res 1              ; 1 when open_command found no such file
chosen:     .res FD_NAME_MAX + 1 ; the file dialog's
command:    .res NAME_MAX + 8   ; what is opened: "@0:", the name, ",S,W"
changed:    .res 1              ; 1 when there are changes not saved

; The sheet. The pairs of rows and columns are indexed by X (0 the row).
handle:     .res 2              ; the records' handle, or 0
cells:      .res 2              ; where they are now (get_base)
cells_end:  .res 2              ; past the last record
capacity:   .res 2              ; the room the handle has
new_size:   .res 2              ; resize's: the size asked for
cur_row:    .res 2              ; the cell cursor, from 0: row, column
cur_col     = cur_row + 1
top_row:    .res 2              ; the first row and column shown
left_col    = top_row + 1
vis_rows:   .res 2              ; how many are shown
vis_cols    = vis_rows + 1
width:      .res 1              ; the view's

; Typing into a cell.
editing:    .res 1              ; 1 while the input line is typed into
edit_len:   .res 1
edit_pos:   .res 1              ; the text cursor, 0 to edit_len
edit_first: .res 1              ; the first character shown
edit:       .res EDIT_MAX + 2   ; its text, ending in 0; a ' put first
                                ; (needs_quote) may make it 1 longer

; Finding and changing cells. want_row to data_len are a new record's
; first REC_DATA bytes.
want_row:   .res REC_DATA       ; the cell asked for
want_col    = want_row + REC_COL
kind        = want_row + REC_KIND ; set_cell's: the new contents
data_len    = want_row + REC_LEN
at:         .res 2              ; its record, or where it would go
data_at:    .res 2              ; insert_record's: its bytes, less REC_DATA
number:     .res DEC_SIZE       ; a number read
size:       .res 1              ; a record's bytes
count:      .res 2              ; the records' length

; Drawing.
row:        .res 1              ; the row of the view being drawn
col:        .res 1              ; the column, from the first shown
look:       .res 1              ; the cell's REVERSED bit
; A formula's record data while it is entered: its value and status,
; then its text, which is in text.
formula:    .res DEC_SIZE + 1
text:       .res TEXT_MAX       ; a cell's, a formula's or a line's text
text_at:    .res 1

; Working a formula out (evaluate).
dec_base:   .res 2              ; DECIMAL's entries
home:       .res 2              ; want_row and want_col, kept
saved_sp:   .res 1              ; the 6510's stack, for fail
pos:        .res 1              ; where in text
depth:      .res 1              ; the ( open
status:     .res 1              ; 0, or the first error
blocked:    .res 1              ; not 0 when a cell needed is out of date
func:       .res 1              ; the function (F_), or F_REF
lo_row:     .res 2              ; a range's first row and column
lo_col      = lo_row + 1
hi_row:     .res 2              ; and its last
hi_col      = hi_row + 1
acc_sum:    .res DEC_SIZE       ; a range's sum, largest, smallest and
acc_max:    .res DEC_SIZE       ; count (result_at)
acc_min:    .res DEC_SIZE
acc_count:  .res DEC_SIZE
vsp:        .res 1              ; the values' stack: its bytes
vstack:     .res (2 * MAX_DEPTH + 3) * DEC_SIZE
cur_at:     .res 2              ; recalc's: the formula being worked out
mode:       .res 1              ; pass's
progress:   .res 1              ; not 0 when a pass worked one out

; The file.
io_buf:     .res IO_SIZE
io_at:      .res 1              ; the bytes in io_buf, or the next one
io_failed:  .res 1              ; 1 once reading or writing failed
first_line: .res 1              ; 1 while the first line is read
line_len:   .res 1


        .segment "CODE"

; ------------------------------------------------------------------------
; Starts CALC64: points the JMPs at DECIMAL's and FILEDLG's entries (the
; system loaded both for the tag), empties the sheet, opens the window.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        lda     #<decimal_name
        ldx     #>decimal_name
        jsr     lib_find
        sta     r2
        stx     r2 + 1
        sta     dec_base
        stx     dec_base + 1
        LIB_ENTRY dec_to_text, DEC_TO_TEXT
        lda     #<dialog_name
        ldx     #>dialog_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_ENTRY fd_run, FD_RUN
        lda     #0
        sta     handle
        sta     handle + 1
        jsr     untitled_sheet
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        lda     #<sheet
        sta     target
        lda     #>sheet
        sta     target + 1
        jsr     insert
        lda     #<input
        sta     target
        lda     #>input
        sta     target + 1
        jsr     insert
        lda     #0
        jsr     select_next
        lda     #<window
        ldx     #>window
        ldy     owner
        jmp     open_window

; ------------------------------------------------------------------------
; Empties the sheet, without a name: the title says Untitled.
; ------------------------------------------------------------------------
untitled_sheet:
        jsr     empty_sheet
        lda     #0
        sta     name
        ldx     #$FF
@title:
        inx
        lda     untitled,x
        sta     title,x
        bne     @title
        rts

; ------------------------------------------------------------------------
; Empties the sheet: no cells, cursor on A1, nothing typed or changed.
; ------------------------------------------------------------------------
empty_sheet:
        lda     cells
        sta     cells_end
        lda     cells + 1
        sta     cells_end + 1
        jsr     shrink
        lda     #0
        sta     cur_row
        sta     cur_col
        sta     top_row
        sta     left_col
        sta     editing
        sta     changed
        rts

; ========================================================================
; The window: the File menu, and asking before unsaved changes are lost.
; ========================================================================

; ------------------------------------------------------------------------
; The window's events: the window's own, then the File menu's commands
; (the routine's address is pushed, for clear_event to return to).
; ------------------------------------------------------------------------
calc_handle_event:
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        sec
        sbc     #CM_NEW
        cmp     #CM_CALC_QUIT - CM_NEW + 1
        bcs     @done
        asl
        tax
        lda     menu_routines + 1,x
        pha
        lda     menu_routines,x
        pha
        jmp     clear_event
@done:
        rts

menu_routines:                          ; less 1, for rts
        .word   new_sheet - 1, open_file - 1, save_file - 1, save_as - 1
        .word   quit_calc - 1

; ------------------------------------------------------------------------
; File, Quit Calc64: ends it, when its window agrees (calc_valid).
; ------------------------------------------------------------------------
quit_calc:
        ldy     owner
        jmp     app_quit

; ------------------------------------------------------------------------
; Tells whether the window may close or CALC64 end, asking to save any
; changes first.
;
; @param A  the command: CM_CLOSE, CM_QUIT, ...
; @return C  set when it may not
; ------------------------------------------------------------------------
calc_valid:
        cmp     #CM_CLOSE
        beq     ask_save
        cmp     #CM_QUIT
        beq     ask_save
        clc
        rts

; ------------------------------------------------------------------------
; Asks whether to save any changes, and saves them on yes.
;
; @return C  set when the user cancelled, or the saving failed
; ------------------------------------------------------------------------
ask_save:
        lda     changed
        beq     @may
        lda     #<save_question
        sta     r1
        lda     #>save_question
        sta     r1 + 1
        lda     #MB_YES_NO_CANCEL | MB_CONFIRMATION
        jsr     message_box
        cmp     #CM_NO
        beq     @may
        cmp     #CM_YES
        bne     @may_not
        jsr     save_file
        lda     changed                 ; still changed: not saved
        bne     @may_not
@may:
        clc
        rts
@may_not:
        sec
        rts

; ------------------------------------------------------------------------
; File, New: an empty, unnamed sheet, once the changes are saved or let
; go.
; ------------------------------------------------------------------------
new_sheet:
        jsr     ask_save
        bcs     quit
        jsr     untitled_sheet
        jmp     draw_window

; ------------------------------------------------------------------------
; Ends CALC64: stops the input line's cursor; the system takes its window
; and memory.
; ------------------------------------------------------------------------
quit:
        lda     #<input                 ; its cursor no longer blinks, if it
        sta     target                  ; still did
        lda     #>input
        sta     target + 1
        lda     #<cursor_stop
        ldx     #>cursor_stop
        jmp     target_call

; ------------------------------------------------------------------------
; Draws the window again: its title, and the sheet.
; ------------------------------------------------------------------------
draw_window:
        lda     #<window
        ldx     #>window
        jmp     draw_view_of

; ========================================================================
; The sheet view: drawing.
; ========================================================================

; ------------------------------------------------------------------------
; Reads where the records are (get_base), and works out how many rows
; and columns of cells the view shows.
; ------------------------------------------------------------------------
measure:
        jsr     get_base
        ldy     #V_W
        lda     (self),y
        sta     width
        iny
        lda     (self),y
        sec
        sbc     #TOP_ROWS
        sta     vis_rows

        ; The columns that fit after the row numbers, at least one.
        lda     width
        sec
        sbc     #HEAD_W
        lsr
        lsr
        lsr
        bne     @store
        lda     #1
@store:
        sta     vis_cols
        rts

; ------------------------------------------------------------------------
; Draws the sheet: the column letters, then the rows.
; ------------------------------------------------------------------------
sheet_draw:
        jsr     measure
        jsr     draw_letters
        jsr     at_first
        lda     #0
        sta     row
@row:
        lda     row
        cmp     vis_rows
        bcs     @done
        jsr     draw_row
        inc     row
        bne     @row                    ; row < vis_rows: never 0
@done:
        rts

; ------------------------------------------------------------------------
; The input line's view: drawn as the sheet is measured.
; ------------------------------------------------------------------------
input_draw:
        jsr     measure
        ; fall through

; ------------------------------------------------------------------------
; Draws the input line: the cursor's cell, then what is being typed,
; scrolled so that the text cursor is in sight (blinking while the sheet
; has the focus), or what the cell holds.
; ------------------------------------------------------------------------
draw_input:
        jsr     put_head
        lda     editing
        beq     @contents

        ; The room after the head; the first shown moved so that the
        ; text cursor is within it.
        lda     width
        sec
        sbc     text_at
        sta     size
        lda     edit_pos
        cmp     edit_first
        bcs     @after
        sta     edit_first
@after:
        sec
        sbc     edit_first
        cmp     size
        bcc     @shown
        lda     edit_pos
        sbc     size                    ; C set: pos is size or more
        adc     #0                      ; C still set: + 1
        sta     edit_first
@shown:
        lda     edit_pos                ; where the text cursor is drawn
        sec
        sbc     edit_first
        clc
        adc     text_at
        sta     col
        ldx     edit_first
@typed:
        cpx     edit_len
        beq     @line
        lda     edit,x
        jsr     put_char
        inx
        bne     @typed
@contents:
        jsr     cursor_contents
@line:
        lda     #' '
        ldx     #COLOR_WHITE
        jsr     fill_line
        jsr     end_text
        lda     #0
        sta     buf_at
        ldx     #COLOR_WHITE
        jsr     buf_text

        ; The text cursor, reversed in the blink's shown half.
        lda     editing
        beq     @write
        lda     sheet + V_STATE
        and     #SF_FOCUSED
        beq     @write
        lda     cursor_on
        beq     @write
        ldx     col
        lda     buf_code,x
        eor     #REVERSED
        sta     buf_code,x
@write:
        ldx     #0
        jmp     write_line

; ------------------------------------------------------------------------
; Puts the cursor's cell's address into text, then ": ".
; ------------------------------------------------------------------------
put_head:
        lda     #0
        sta     text_at
        lda     cur_col
        ldx     cur_row
        jsr     put_address
        lda     #':'
        jsr     put_char
        lda     #' '
        jmp     put_char

; ------------------------------------------------------------------------
; Draws the column letters over the cells, reversed.
; ------------------------------------------------------------------------
draw_letters:
        lda     #' ' | REVERSED
        ldx     #COLOR_LIGHTBLUE
        jsr     fill_line
        lda     #0
        sta     col
@letter:
        lda     col
        cmp     vis_cols
        bcs     @write
        jsr     column_at               ; C clear
        adc     #COL_W / 2
        sta     buf_at
        lda     col
        adc     left_col
        cmp     #COLUMNS
        bcs     @write
        adc     #'A' | REVERSED
        ldx     #COLOR_LIGHTBLUE
        ldy     #1
        jsr     buf_fill
        inc     col
        bne     @letter
@write:
        ldx     #0
        jmp     write_line

; ------------------------------------------------------------------------
; Gives where a column of cells starts in the view.
;
; @param col  the column, from the first shown (under 32)
; @return A   its first character; C clear
; ------------------------------------------------------------------------
column_at:
        lda     col
        asl
        asl
        asl
        adc     #HEAD_W
        rts

; ------------------------------------------------------------------------
; Draws one row: its number, then each cell shown. The records are
; worked through in order from at, which this moves on.
;
; @param row  the row of the view, from the first row of cells
; ------------------------------------------------------------------------
draw_row:
        lda     #' '
        ldx     #COLOR_WHITE
        jsr     fill_line

        lda     row
        clc
        adc     top_row
        bcs     @write
        sta     want_row
        cmp     #ROWS
        bcs     @write
        jsr     draw_row_number

        lda     left_col
        sta     want_col
        jsr     find_on
        lda     #0
        sta     col
@cell:
        lda     col
        cmp     vis_cols
        bcs     @write
        adc     left_col
        cmp     #COLUMNS
        bcs     @write
        sta     want_col
        jsr     draw_cell
        inc     col
        bne     @cell

@write:
        ldx     row
        inx
        ; fall through

; ------------------------------------------------------------------------
; Writes the buffer into a row of the view, all its width.
;
; @param X  the row
; ------------------------------------------------------------------------
write_line:
        lda     #0
        ldy     width
        jmp     write_row

; ------------------------------------------------------------------------
; Fills the buffer, all the view's width, with one cell.
;
; @param A  the screen code
; @param X  the colour
; ------------------------------------------------------------------------
fill_line:
        ldy     #0
        sty     buf_at
        ldy     width
        jmp     buf_fill

; ------------------------------------------------------------------------
; Puts a row's number into the buffer, reversed and right-aligned in
; HEAD_W - 1 characters.
;
; @param want_row  the row, from 0
; ------------------------------------------------------------------------
draw_row_number:
        lda     #0
        sta     buf_at
        lda     #' ' | REVERSED
        ldx     #COLOR_LIGHTBLUE
        ldy     #HEAD_W - 1
        jsr     buf_fill
        lda     #0
        sta     text_at
        ldx     want_row
        inx
        txa
        jsr     put_decimal
        jsr     end_text
        lda     #HEAD_W - 1
        sec
        sbc     text_at
        sta     buf_at
        lda     #REVERSED
        ldx     #COLOR_LIGHTBLUE
        jmp     buf_text

; ------------------------------------------------------------------------
; Puts one cell into the buffer: numbers right-aligned, text left, cut
; to the column; reversed for the cursor. at is the first record at or
; after it, and moves past it.
;
; @param want_row, want_col  the cell
; @param col                 its column, from the first shown
; ------------------------------------------------------------------------
draw_cell:
        lda     #0
        sta     look
        lda     want_row
        cmp     cur_row
        bne     @look
        lda     want_col
        cmp     cur_col
        bne     @look
        lda     #REVERSED
        sta     look
        jsr     column_at
        sta     buf_at
        lda     #' ' | REVERSED
        jsr     cell_colour
        ldy     #COL_W
        jsr     buf_fill

@look:
        jsr     compare_at
        bne     @done                   ; not this cell's record
        lda     #0
        sta     text_at
        jsr     cell_text
        jsr     end_text
        jsr     next_at

        ; Numbers and formulas to the right of the column's last but one
        ; character.
        jsr     column_at               ; C clear
        ldx     kind
        dex
        beq     @put
        .assert KIND_TEXT = 1, error, "dex"
        adc     #COL_W                  ; and less 1, C clear
        sbc     text_at
@put:
        sta     buf_at
        lda     look
        jsr     cell_colour
        jmp     buf_text
@done:
        rts

; ------------------------------------------------------------------------
; Gives a cell's colour: the cursor's is light blue while the sheet does
; not have the focus.
;
; @return X  the colour. Keeps A.
; ------------------------------------------------------------------------
cell_colour:
        pha
        ldx     #COLOR_WHITE
        lda     look
        beq     @done
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        bne     @done
        ldx     #COLOR_LIGHTBLUE
@done:
        pla
        rts

; ------------------------------------------------------------------------
; Puts the text a cell shows into text, in the column's width less one:
; a formula shows its value or its error.
;
; @param at  its record
; @return kind  its kind
; ------------------------------------------------------------------------
cell_text:
        jsr     at_to_r3
        ldy     #REC_KIND
        lda     (r3),y
        sta     kind
        cmp     #KIND_TEXT
        beq     @text
        cmp     #KIND_NUMBER
        beq     @number
        ldy     #F_STATUS
        lda     (r3),y
        bne     @error
@number:
        lda     #COL_W - 1
        jmp     number_text

@error:                                 ; out of date shows as #CYCLE
        cmp     #ERR_CYCLE + 1
        bcc     @known
        lda     #ERR_CYCLE
@known:
        tax
        ldy     error_at - 1,x
@letter:
        lda     errors,y
        beq     @done
        jsr     put_char
        iny
        bne     @letter
@done:
        rts

@text:
        iny                             ; REC_LEN
        lda     (r3),y
        cmp     #COL_W - 1
        bcc     @length
        lda     #COL_W - 1
@length:
        tax
        ldy     #REC_DATA
        ; fall through

; ------------------------------------------------------------------------
; Puts characters of a record's text into text.
;
; @param r3  the record
; @param X   how many
; @param Y   the first
; ------------------------------------------------------------------------
put_chars:
@char:
        dex
        bmi     @done
        lda     (r3),y
        jsr     put_char
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Puts at's number into text, in a width: as many digits as fit, or #s.
;
; @param A  the width: COL_W - 1 or more
; ------------------------------------------------------------------------
number_text:
        pha
        jsr     at_value
        lda     #<text
        clc
        adc     text_at
        sta     r1
        lda     #>text
        adc     #0
        sta     r1 + 1
        pla
        jsr     dec_to_text
        bcs     @wide
        tya
        clc
        adc     text_at
        sta     text_at
        rts
@wide:
        ldx     #COL_W - 1              ; as many #s as the narrower width
@hash:
        lda     #'#'
        jsr     put_char
        dex
        bne     @hash
        rts

; ------------------------------------------------------------------------
; Points r0 at at's number, or its formula's value. Keeps X and Y.
; ------------------------------------------------------------------------
at_value:
        lda     at
        clc
        adc     #REC_DATA
        sta     r0
        lda     at + 1
        adc     #0
        sta     r0 + 1
        rts

; ------------------------------------------------------------------------
; Puts what a cell holds into text, as it would be typed: a number in
; full, a formula's text, text with a ' first when needs_quote says so.
;
; @param at  its record
; ------------------------------------------------------------------------
put_contents:
        jsr     at_to_r3
        ldy     #REC_KIND
        lda     (r3),y
        cmp     #KIND_NUMBER
        bne     @text
        lda     #EDIT_MAX
        jmp     number_text

@text:
        tax
        iny                             ; REC_LEN
        lda     (r3),y
        cpx     #KIND_FORMULA
        bne     @plain
        sbc     #F_TEXT - REC_DATA      ; C set by cpx
        tax
        ldy     #F_TEXT
        jmp     put_chars
@plain:
        sta     size
        jsr     needs_quote
        bcc     @chars
        lda     #$27                    ; '
        jsr     put_char
@chars:
        jsr     at_to_r3
        ldx     size
        ldy     #REC_DATA
        jmp     put_chars

; ------------------------------------------------------------------------
; Tells whether at's text needs a ' before it to stay text when typed
; again: when it is empty, starts with ' or =, or reads as a number.
;
; @param size  its length
; @return C    set when it does
; ------------------------------------------------------------------------
needs_quote:
        lda     size
        beq     @yes
        jsr     at_to_r3
        ldy     #REC_DATA
        lda     (r3),y
        cmp     #$27
        beq     @yes
        cmp     #'='
        beq     @yes

        ; Copied into edit, as the number reader wants it ending in 0.
        ldx     #0
@copy:
        lda     (r3),y
        sta     edit,x
        iny
        inx
        cpx     size
        bne     @copy
        lda     #0
        sta     edit,x
        stx     data_len
        jmp     reads_as_number
@yes:
        sec
        rts

; ------------------------------------------------------------------------
; Puts a cell's address into text, such as B12.
;
; @param A  the column, from 0
; @param X  the row, from 0
; ------------------------------------------------------------------------
put_address:
        clc
        adc     #'A'
        jsr     put_char
        inx
        txa
        ; fall through

; ------------------------------------------------------------------------
; Puts a number 0-255 into text, in decimal, without leading zeros.
;
; @param A  the number
; ------------------------------------------------------------------------
put_decimal:
        ldx     #0
@hundreds:
        cmp     #100
        bcc     @tens_from
        sbc     #100
        inx
        bne     @hundreds
@tens_from:
        pha
        txa
        beq     @no_hundreds
        ora     #'0'
        jsr     put_char
@no_hundreds:
        pla
        ldy     #0
@tens:
        cmp     #10
        bcc     @units
        sbc     #10
        iny
        bne     @tens
@units:
        pha
        tya
        bne     @ten
        cpx     #0
        beq     @no_tens
@ten:
        ora     #'0'
        jsr     put_char
@no_tens:
        pla
        ora     #'0'
        jmp     put_char

; ------------------------------------------------------------------------
; Adds a character to text, as long as there is room. Keeps X and Y.
;
; @param A  the character
; ------------------------------------------------------------------------
put_char:
        sty     size_y
        ldy     text_at
        cpy     #TEXT_MAX - 1
        bcs     @full
        sta     text,y
        inc     text_at
@full:
        ldy     size_y
        rts

        .segment "BSS"
size_y:     .res 1
        .segment "CODE"

; ------------------------------------------------------------------------
; Ends text with a 0, and points r0 at it.
; ------------------------------------------------------------------------
end_text:
        ldy     text_at
        lda     #0
        sta     text,y
        lda     #<text
        sta     r0
        lda     #>text
        sta     r0 + 1
        rts

; ------------------------------------------------------------------------
; Draws the window again when the focus changes (the cursor's colour),
; and starts or stops the text cursor's blinking.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
sheet_set_state:
        pha
        jsr     view_set_state
        pla
        cmp     #SF_FOCUSED
        bne     @done
        jmp     refresh
@done:
        rts

; ========================================================================
; The sheet view: the keys and the mouse.
; ========================================================================

; ------------------------------------------------------------------------
; The sheet's events: a click or a key.
; ------------------------------------------------------------------------
sheet_handle_event:
        jsr     view_handle_event
        jsr     measure
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     click
        cmp     #EV_KEY_DOWN
        beq     key
        rts

; ------------------------------------------------------------------------
; A click on a cell: what is typed goes in, and the cursor goes there.
; ------------------------------------------------------------------------
click:
        jsr     mouse_rel
        lda     rel_y
        sec
        sbc     #TOP_ROWS
        bcc     @taken
        clc
        adc     top_row
        bcs     @taken
        cmp     #ROWS
        bcs     @taken
        sta     want_row

        lda     rel_x
        sec
        sbc     #HEAD_W
        bcc     @taken
        lsr
        lsr
        lsr
        cmp     vis_cols
        bcs     @taken
        adc     left_col
        cmp     #COLUMNS
        bcs     @taken
        pha

        ; The cell clicked, kept: commit asks for the cursor's own. The
        ; cursor stays when what is typed did not go in.
        lda     want_row
        pha
        jsr     commit
        pla
        tax
        pla
        ldy     editing
        bne     @draw
        stx     cur_row
        sta     cur_col
@draw:
        jsr     refresh
@taken:
        jmp     clear_event

; ------------------------------------------------------------------------
; A key: while typing first those edit_key takes, then those in
; key_codes, or a character typed. With C= they are the menus'. The
; first MOVES of key_routines put in what is typed first.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        lda     event + EVENT_CODE
        ldx     editing
        beq     @keys
        jsr     edit_key
        bcs     @taken
@keys:
        ldx     #KEYS - 1
@find:
        cmp     key_codes,x
        beq     @routine
        dex
        bpl     @find

        ; A character to type.
        cmp     #' '
        bcc     @done
        cmp     #$7F
        bcs     @done
        jsr     type_char
        jmp     @taken

@routine:
        jsr     @call
@taken:
        jsr     refresh
        jmp     clear_event

        ; The routine's address is pushed, for rts to go to; a move only
        ; once what is typed went in.
@call:
        cpx     #MOVES
        bcs     @go
        txa
        pha
        jsr     commit
        pla
        tax
        lda     editing                 ; still typing: it did not
        bne     @done
@go:
        txa
        asl
        tay
        lda     key_routines + 1,y
        pha
        lda     key_routines,y
        pha
@done:
        rts

; ------------------------------------------------------------------------
; Cursor down (and RETURN) or right.
; ------------------------------------------------------------------------
move_down:
        ldx     #0
        beq     forth
move_right:
        ldx     #1
forth:
        lda     cur_row,x
        cmp     last,x
        bcs     into_sight
        inc     cur_row,x
        bne     into_sight              ; at most the last: not 0

; ------------------------------------------------------------------------
; HOME: to A1.
; ------------------------------------------------------------------------
move_home:
        lda     #0
        sta     cur_row
        sta     cur_col
        beq     into_sight

; ------------------------------------------------------------------------
; Cursor up or left.
; ------------------------------------------------------------------------
move_up:
        ldx     #0
        beq     back
move_left:
        ldx     #1
back:
        lda     cur_row,x
        beq     into_sight
        dec     cur_row,x
        ; fall through

; ------------------------------------------------------------------------
; Moves the first row and column shown so that the cursor is in sight.
; ------------------------------------------------------------------------
into_sight:
        ldx     #1                      ; the column, then the row
@axis:
        lda     cur_row,x
        cmp     top_row,x
        bcs     @below
        sta     top_row,x
@below:
        lda     top_row,x
        clc
        adc     vis_rows,x
        bcs     @next                   ; past the last row: in sight
        cmp     cur_row,x
        beq     @past
        bcs     @next
@past:
        lda     cur_row,x
        sec
        sbc     vis_rows,x
        adc     #0                      ; C set (vis_rows <= cur_row): 1 more
        sta     top_row,x
@next:
        dex
        bpl     @axis
        rts

; ------------------------------------------------------------------------
; RUN/STOP: what is typed is forgotten.
; ------------------------------------------------------------------------
key_stop:
        lda     #0
        sta     editing
        rts

; ------------------------------------------------------------------------
; DEL when not typing: clears the cell.
; ------------------------------------------------------------------------
key_delete:
        jsr     want_cursor
        jsr     clear_cell
        jmp     recalc

; ------------------------------------------------------------------------
; F1: typing starts with what the cell holds, the text cursor at its end.
; ------------------------------------------------------------------------
key_edit:
        lda     editing
        bne     @done
        lda     #0
        sta     text_at
        jsr     cursor_contents
        ldx     #0
@copy:
        cpx     text_at
        beq     @copied
        cpx     #EDIT_MAX + 1
        beq     @copied
        lda     text,x
        sta     edit,x
        inx
        bne     @copy
@copied:
        stx     edit_len
        stx     edit_pos
        bcs     start_edit              ; always: C set by cpx
@done:
        rts

; ------------------------------------------------------------------------
; A character typed when not typing: the text starts anew with it.
;
; @param A  the character
; ------------------------------------------------------------------------
type_char:
        ldx     #0
        stx     edit_len
        stx     edit_pos
        jsr     start_edit
        jmp     insert_char

; ------------------------------------------------------------------------
; Starts typing, the text from its first character shown. Keeps A.
; ------------------------------------------------------------------------
start_edit:
        ldx     #0
        stx     edit_first
        inx
        stx     editing
        rts

; ------------------------------------------------------------------------
; Acts on a key while typing: moves the text cursor, deletes before it
; (DEL) or after it (INST), or inserts a character there.
;
; @param A  the key's code
; @return C  set when it took the key
; ------------------------------------------------------------------------
edit_key:
        cmp     #KEY_DELETE
        beq     @delete
        cmp     #KEY_INSERT
        beq     @forward
        cmp     #KEY_LEFT
        beq     @left
        cmp     #KEY_RIGHT
        beq     @right
        ldx     edit_len
        cmp     #KEY_CLEAR
        beq     @to
        ldx     #0
        cmp     #KEY_HOME
        beq     @to
        cmp     #' '
        bcc     @not
        cmp     #$7F
        bcc     insert_char
@not:
        clc
        rts

@left:
        ldx     edit_pos
        beq     @taken
        dex
        bpl     @to                     ; always
@right:
        ldx     edit_pos
        cpx     edit_len
        bcs     @taken
        inx
@to:
        stx     edit_pos
@taken:
        sec
        rts

@delete:
        lda     edit_pos
        beq     @taken
        dec     edit_pos
@forward:
        ; Each one after the cursor one place down.
        ldx     edit_pos
        cpx     edit_len
        bcs     @taken
@down:
        lda     edit + 1,x
        sta     edit,x
        inx
        cpx     edit_len
        bcc     @down
        dec     edit_len
        rts                             ; C set by cpx

; ------------------------------------------------------------------------
; Inserts a character at the text cursor, if there is room.
;
; @param A  the character
; @return C  set: the key is taken
; ------------------------------------------------------------------------
insert_char:
        ldx     edit_len
        cpx     #EDIT_MAX
        bcs     @full
        pha

        ; Each one from the end down to the cursor one place up.
@up:
        cpx     edit_pos
        beq     @put
        lda     edit - 1,x
        sta     edit,x
        dex
        bne     @up                     ; at 0 the cursor is 0 too
@put:
        pla
        sta     edit,x
        inc     edit_len
        inc     edit_pos                ; C set by cpx
@full:
        rts

; ------------------------------------------------------------------------
; Puts what is typed into the cursor's cell, if anything is being typed,
; and works the formulas out again. A formula that does not read is
; refused: it says so, and the typing goes on.
;
; @return editing  not 0 when it was refused
; ------------------------------------------------------------------------
commit:
        lda     editing
        beq     @done
        jsr     want_cursor
        ldx     edit_len
        lda     #0
        sta     edit,x
        lda     edit
        cmp     #'='
        bne     @enter
        jsr     read_formula
        bcc     @enter
        lda     #<not_formula
        ldx     #>not_formula
        jmp     error_box
@enter:
        lda     #0
        sta     editing
        jsr     enter_text
        jmp     recalc
@done:
        rts

; ------------------------------------------------------------------------
; Puts what the cursor's cell holds into text, as it would be typed.
; ------------------------------------------------------------------------
cursor_contents:
        jsr     want_cursor
        jsr     find
        bne     @done
        jmp     put_contents
@done:
        rts

; ------------------------------------------------------------------------
; Asks for the cursor's cell.
; ------------------------------------------------------------------------
want_cursor:
        lda     cur_row
        sta     want_row
        lda     cur_col
        sta     want_col
        rts

; ------------------------------------------------------------------------
; Starts the input line's blinking cursor while typing with the focus
; (shown at once, so steady while keys come), else stops it; then draws
; the window again.
; ------------------------------------------------------------------------
refresh:
        lda     #<input
        sta     target
        lda     #>input
        sta     target + 1
        lda     sheet + V_STATE
        and     #SF_FOCUSED
        beq     @stop
        lda     editing
        beq     @stop
        lda     #<cursor_start
        ldx     #>cursor_start
        bne     @call                   ; always: the jump table is not in page 0
@stop:
        lda     #<cursor_stop
        ldx     #>cursor_stop
@call:
        jsr     target_call
        jmp     draw_window

; ------------------------------------------------------------------------
; The input line's events: a click starts typing what the cursor's cell
; holds, as F1 does, and puts the text cursor at the character clicked,
; or at the end when past it.
; ------------------------------------------------------------------------
input_event:
        lda     event + EVENT_TYPE      ; not selectable: no view_handle_event
        cmp     #EV_MOUSE_DOWN
        bne     @done
        jsr     measure
        jsr     key_edit
        jsr     put_head
        jsr     mouse_rel
        lda     rel_x
        sec
        sbc     text_at
        bcs     @in
        lda     #0                      ; on the address: the first shown
@in:
        clc
        adc     edit_first
        cmp     edit_len
        bcc     @at
        lda     edit_len
@at:
        sta     edit_pos
        jsr     refresh
        jmp     clear_event
@done:
        rts

        .segment "RODATA"

key_codes:
        .byte   KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_HOME, KEY_RETURN
MOVES = * - key_codes
        .byte   KEY_STOP, KEY_DELETE, KEY_F1
KEYS = * - key_codes
key_routines:                           ; less 1, for rts
        .word   move_up - 1, move_down - 1, move_left - 1, move_right - 1
        .word   move_home - 1, move_down - 1
        .word   key_stop - 1, key_delete - 1, key_edit - 1
last:   .byte   ROWS - 1, COLUMNS - 1   ; the cursor's last row and column

        .segment "CODE"

; ========================================================================
; Cells: reading what is typed, finding and changing records.
; ========================================================================

; ------------------------------------------------------------------------
; Puts a text into a cell, as typed: empty clears it, a leading ' makes
; the rest text, = a formula (text when it does not read as one), a full
; number is a number, anything else is text.
;
; @param edit, edit_len       the text, ending in 0
; @param want_row, want_col   the cell
; ------------------------------------------------------------------------
enter_text:
        lda     edit_len
        beq     clear_cell
        ldx     edit
        cpx     #$27
        beq     @quoted
        cpx     #'='
        bne     @number
        jsr     read_formula
        bcs     @text
        lda     #STALE                  ; worked out by recalc
        sta     formula + DEC_SIZE
        lda     text_at
        clc
        adc     #F_TEXT - REC_DATA
        sta     data_len
        lda     #<(formula - REC_DATA)
        sta     r2
        lda     #>(formula - REC_DATA)
        sta     r2 + 1
        ldx     #KIND_FORMULA
        bne     set_kind

@number:
        sta     data_len
        jsr     reads_as_number
        bcc     @text

        lda     #<(number - REC_DATA)
        sta     r2
        lda     #>(number - REC_DATA)
        sta     r2 + 1
        lda     #DEC_SIZE
        sta     data_len
        ldx     #KIND_NUMBER
        bne     set_kind

@quoted:                                ; the text after the '
        dec     edit_len
        lda     #<(edit + 1 - REC_DATA)
        ldx     #>(edit + 1 - REC_DATA)
        jmp     @data
@text:
        lda     #<(edit - REC_DATA)
        ldx     #>(edit - REC_DATA)
@data:
        sta     r2
        stx     r2 + 1
        lda     edit_len
        sta     data_len
        ldx     #KIND_TEXT
        bne     set_kind

; ------------------------------------------------------------------------
; Clears a cell (as set_cell with kind 0).
; ------------------------------------------------------------------------
clear_cell:
        ldx     #0
set_kind:
        stx     kind
        ; fall through

; ------------------------------------------------------------------------
; Sets a cell, replacing or removing its record, and marks the sheet
; changed. Says so when there is no room.
;
; @param want_row, want_col  the cell
; @param kind                the new kind, or 0 to clear it
; @param r2, data_len        what it holds: the bytes (less REC_DATA),
;                            their number
; ------------------------------------------------------------------------
set_cell:
        lda     #1
        sta     changed
        jsr     get_base
        jsr     find
        bne     @new
        jsr     remove_record
@new:
        lda     kind
        beq     @done
        jsr     insert_record
        bcc     @done
        lda     #<full_text
        ldx     #>full_text
        jmp     error_box
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether all of edit reads as a number, read into number.
;
; @param data_len  edit's length
; @return C  set when it does
; ------------------------------------------------------------------------
reads_as_number:
        lda     #<edit
        sta     r0
        lda     #>edit
        sta     r0 + 1
        lda     #<number
        sta     r2
        lda     #>number
        sta     r2 + 1
        jsr     dec_from_text
        bcs     @no
        cpy     data_len
        bne     @no
        rts                             ; C set: all of it
@no:
        clc
        rts

; ------------------------------------------------------------------------
; Removes the record at at: the records after it move down over it.
; ------------------------------------------------------------------------
remove_record:
        jsr     record_size             ; r3 at
        sta     size
        lda     cells_end
        sec
        sbc     size
        sta     cells_end
        bcs     @byte
        dec     cells_end + 1
@byte:
        lda     r3
        cmp     cells_end
        bne     @move
        lda     r3 + 1
        cmp     cells_end + 1
        beq     @done
@move:
        ldy     size
        lda     (r3),y
        ldy     #0
        sta     (r3),y
        inc     r3
        bne     @byte
        inc     r3 + 1
        bne     @byte                   ; never 0: an address in memory
@done:
        rts

; ------------------------------------------------------------------------
; Inserts a new record at at.
;
; @param want_row, want_col, kind  its address and kind
; @param r2, data_len              what it holds (r2 less REC_DATA)
; @return C  set when there is no room
; ------------------------------------------------------------------------
insert_record:
        lda     r2                      ; kept: the allocator changes r2
        sta     data_at
        lda     r2 + 1
        sta     data_at + 1
        lda     data_len
        clc
        adc     #REC_DATA
        sta     size

        jsr     make_room
        bcs     @done

        ; From cells_end back to at, up by size; cells_end moves with them.
        lda     cells_end
        sta     r0
        clc
        adc     size
        sta     cells_end
        lda     cells_end + 1
        sta     r0 + 1
        adc     #0
        sta     cells_end + 1
@gap:
        lda     r0
        cmp     at
        bne     @move
        lda     r0 + 1
        cmp     at + 1
        beq     @write
@move:
        lda     r0
        bne     @low
        dec     r0 + 1
@low:
        dec     r0
        ldy     #0
        lda     (r0),y
        ldy     size
        sta     (r0),y
        bne     @gap                    ; size is not 0

        ; The data from the last byte back, then the first four.
@write:
        lda     data_at
        sta     r2
        lda     data_at + 1
        sta     r2 + 1
        jsr     at_to_r3
        ldy     size
@byte:
        dey
        cpy     #REC_DATA
        bcc     @head
        lda     (r2),y
        sta     (r3),y
        bcs     @byte
@head:
        lda     want_row,y
        sta     (r3),y
        dey
        bpl     @head
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Makes room for size more bytes, growing the handle if needed; at moves
; with the records.
;
; @return C  set when there is no memory for it
; ------------------------------------------------------------------------
make_room:
        jsr     records_length
        lda     count
        clc
        adc     size
        sta     count
        bcc     @compare
        inc     count + 1
@compare:
        lda     capacity
        cmp     count
        lda     capacity + 1
        sbc     count + 1
        bcs     @fits

        ; Grow to GROW past what is needed; at is kept as an offset.
        lda     at
        sec
        sbc     cells
        pha
        lda     at + 1
        sbc     cells + 1
        pha
        lda     count
        clc
        adc     #<GROW
        sta     new_size
        lda     count + 1
        adc     #>GROW
        sta     new_size + 1
        jsr     resize
        pla
        tax
        pla
        bcs     @full
        adc     cells
        sta     at
        txa
        adc     cells + 1
        sta     at + 1
@fits:
        clc
@full:
        rts

; ------------------------------------------------------------------------
; Gives the handle back its first size (GROW), or takes it if there is
; none yet. Failing to is no harm: it is tried again when needed.
; ------------------------------------------------------------------------
shrink:
        lda     #<GROW
        sta     new_size
        lda     #>GROW
        sta     new_size + 1
        ; fall through

; ------------------------------------------------------------------------
; Gives the records' handle a size, taking one if there is none. The
; records may move: cells and cells_end follow.
;
; @param new_size  the size
; @return C  set when there is no memory for it (the records stay)
; ------------------------------------------------------------------------
resize:
        lda     new_size
        ldx     new_size + 1
        ldy     handle
        sty     r1
        ldy     handle + 1
        sty     r1 + 1
        bne     @set
        ldy     owner
        jsr     mem_new_handle
        bcs     @done
        sta     handle
        stx     handle + 1
        bcc     @taken
@set:
        jsr     mem_set_size
        bcc     @taken
@done:
        rts
@taken:
        lda     new_size
        sta     capacity
        lda     new_size + 1
        sta     capacity + 1
        ; fall through, C clear

; ------------------------------------------------------------------------
; Reads where the records are now (the system may have moved them), and
; moves cells_end with them.
;
; @return C  clear
; ------------------------------------------------------------------------
get_base:
        jsr     records_length          ; their length, before cells changes
        lda     handle + 1
        beq     @none
        sta     r3 + 1
        lda     handle
        sta     r3
        ldy     #MP_ADDRESS
        lda     (r3),y
        sta     cells
        iny
        lda     (r3),y
        sta     cells + 1
        jmp     @end
@none:
        lda     #0
        sta     cells
        sta     cells + 1
        sta     capacity
        sta     capacity + 1
@end:
        lda     cells
        clc
        adc     count
        sta     cells_end
        lda     cells + 1
        adc     count + 1
        sta     cells_end + 1
        rts

; ------------------------------------------------------------------------
; Works out the records' length: cells_end less cells, into count.
; ------------------------------------------------------------------------
records_length:
        lda     cells_end
        sec
        sbc     cells
        sta     count
        lda     cells_end + 1
        sbc     cells + 1
        sta     count + 1
        rts

; ------------------------------------------------------------------------
; Finds a cell's record, searching from the first.
;
; @param want_row, want_col  the cell
; @return at  its record, with Z set; or, Z clear, where it would go
; ------------------------------------------------------------------------
find:
        jsr     at_first
        ; fall through

; ------------------------------------------------------------------------
; Finds a cell's record from at on: the first at or after its address.
;
; @param at  where to start
; @return as find
; ------------------------------------------------------------------------
find_on:
        jsr     compare_at
        bcs     @done
        jsr     next_at
        jmp     find_on
@done:
        rts

; ------------------------------------------------------------------------
; Compares the record at at with the cell wanted.
;
; @return C  clear when the record comes before it; else set, Z set
;            when it is the one. At the end, C set and Z clear.
; ------------------------------------------------------------------------
compare_at:
        jsr     at_end
        bne     @record
        lda     #1                      ; Z clear; C set by at_end
        rts
@record:
        jsr     at_to_r3
        ldy     #REC_ROW
        lda     (r3),y
        cmp     want_row
        bne     @done
        iny
        lda     (r3),y
        cmp     want_col
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether at is at the end of the records.
;
; @return Z  set when it is (and C set)
; ------------------------------------------------------------------------
at_end:
        lda     at
        cmp     cells_end
        bne     @done
        lda     at + 1
        cmp     cells_end + 1
@done:
        rts

; ------------------------------------------------------------------------
; Moves at past its record.
; ------------------------------------------------------------------------
next_at:
        jsr     record_size             ; C clear
        adc     at
        sta     at
        bcc     @done
        inc     at + 1
@done:
        rts

; ------------------------------------------------------------------------
; Gives the bytes of at's record.
;
; @return A  their number; C clear; r3 at
; ------------------------------------------------------------------------
record_size:
        jsr     at_to_r3
        ldy     #REC_LEN
        lda     (r3),y
        clc
        adc     #REC_DATA
        rts

; ------------------------------------------------------------------------
; Points at at the first record.
; ------------------------------------------------------------------------
at_first:
        lda     cells
        sta     at
        lda     cells + 1
        sta     at + 1
        rts

; ------------------------------------------------------------------------
; Points r3 at at's record.
; ------------------------------------------------------------------------
at_to_r3:
        lda     at
        sta     r3
        lda     at + 1
        sta     r3 + 1
        rts

; ========================================================================
; Formulas: reading them, working them out, recalculation.
; ========================================================================

; ------------------------------------------------------------------------
; Works all the formulas out again: marks them out of date, then passes
; over them until a pass works none out. Those left are in a cycle, or
; need one: they get #CYCLE.
; ------------------------------------------------------------------------
recalc:
        lda     #POINTER_BUSY
        jsr     pointer_set
        jsr     get_base
        lda     #0
        jsr     pass
@again:
        lda     #0
        sta     progress
        lda     #1
        jsr     pass
        lda     progress
        bne     @again
        lda     #2
        jsr     pass
        jmp     arrow

; ------------------------------------------------------------------------
; Goes through the formulas: mode 0 marks each out of date, 1 works out
; each out of date one it can, 2 gives those still out of date #CYCLE.
;
; @param A  the mode
; ------------------------------------------------------------------------
pass:
        sta     mode
        jsr     at_first
@record:
        jsr     at_end
        beq     @done
        jsr     at_to_r3
        ldy     #REC_KIND
        lda     (r3),y
        cmp     #KIND_FORMULA
        bne     @next
        ldy     #F_STATUS
        lda     #STALE
        ldx     mode
        beq     @set
        lda     (r3),y
        bpl     @next                   ; up to date
        dex
        bne     @cycle
        jsr     work_out
        jmp     @next
@cycle:
        lda     #ERR_CYCLE
@set:
        sta     (r3),y
@next:
        jsr     next_at
        jmp     @record
@done:
        rts

; ------------------------------------------------------------------------
; Works out at's formula, unless a formula it needs is out of date: its
; value and status go into its record.
;
; @param r3  at
; ------------------------------------------------------------------------
work_out:
        lda     at
        sta     cur_at
        lda     at + 1
        sta     cur_at + 1
        ldy     #REC_LEN                ; its text into text
        lda     (r3),y
        clc
        adc     #REC_DATA
        sta     size
        ldy     #F_TEXT
        ldx     #0
@copy:
        lda     (r3),y
        sta     text,x
        inx
        iny
        cpy     size
        bne     @copy
        lda     #0
        sta     text,x
        jsr     evaluate                ; it reads: it was read before
        lda     cur_at
        sta     at
        lda     cur_at + 1
        sta     at + 1
        lda     blocked
        bne     @done
        sec
        ror     progress                ; not 0, however many are worked out
        jsr     at_to_r3
        ldy     #F_STATUS
        lda     status
@store:
        sta     (r3),y
        dey
        lda     vstack - REC_DATA,y
        cpy     #REC_DATA - 1
        bne     @store
@done:
        rts

; ------------------------------------------------------------------------
; Reads what is typed as a formula: into text in capitals, without
; spaces, then worked out once to see that it reads.
;
; @param edit  the text, = first, ending in 0
; @return C        set when it is not a formula
; @return text_at  its length
; ------------------------------------------------------------------------
read_formula:
        ldx     #0
        ldy     #0
@char:
        lda     edit,x
        beq     @end
        inx
        cmp     #' '
        beq     @char
        jsr     upper
        sta     text,y
        iny
        bne     @char
@end:
        sta     text,y
        sty     text_at
        ; fall through

; ------------------------------------------------------------------------
; Works out the formula in text: expression = term { (+|-) term }; term
; = factor { (*|/) factor }; factor = [-] (number | reference | function
; | ( expression )). Values go on a stack of their own (vstack). The
; first error is kept, and the sums after it left out.
;
; @param text  the formula, = first, ending in 0
; @return C        set when it is not a formula
; @return vstack   its value; status its error, or 0
; @return blocked  not 0 when a formula it needs is out of date
; ------------------------------------------------------------------------
evaluate:
        tsx
        stx     saved_sp
        ldx     #1
@keep:
        lda     want_row,x
        sta     home,x
        dex
        bpl     @keep
        lda     #0
        sta     vsp
        sta     status
        sta     blocked
        sta     depth
        lda     #1
        sta     pos
        jsr     expression
        ldy     pos
        lda     text,y
        cmp     #1                      ; C set when it does not end there
finish:
        ldx     #1
@back:
        lda     home,x
        sta     want_row,x
        dex
        bpl     @back
        rts

; ------------------------------------------------------------------------
; Reads an expression, and a term: their value goes on the stack.
; ------------------------------------------------------------------------
expression:
        jsr     term
@more:
        lda     #0                      ; + or -
        jsr     which_op
        bcs     no_op
        pha
        jsr     term
        pla
        jsr     combine
        jmp     @more

term:
        jsr     factor
@more:
        lda     #2                      ; * or /
        jsr     which_op
        bcs     no_op
        pha
        jsr     factor
        pla
        jsr     combine
        jmp     @more

; ------------------------------------------------------------------------
; Reads one of two operators at pos, if it is there.
;
; @param A  the first's place in ops: 0 for + and -, 2 for * and /
; @return C  clear when it was there (pos past it); A its DECIMAL entry
; ------------------------------------------------------------------------
which_op:
        tax
        ldy     pos
        lda     text,y
        cmp     ops,x
        beq     @found
        inx
        cmp     ops,x
        bne     @none
@found:
        inc     pos
        txa
        clc
        rts
@none:
        sec
no_op:
        rts

        .segment "RODATA"
ops:    .byte   "+-*/"                  ; as DECIMAL's entries
        .assert DEC_ADD = 0 && DEC_SUBTRACT = 1 && DEC_MULTIPLY = 2 && DEC_DIVIDE = 3, error, "ops"
        .segment "CODE"

; ------------------------------------------------------------------------
; Works out the two values on top of the stack with a DECIMAL entry; the
; result takes their place.
;
; @param A  the entry
; ------------------------------------------------------------------------
combine:
        pha
        lda     vsp
        sec
        sbc     #DEC_SIZE
        sta     vsp
        jsr     stack_r2                ; the second
        lda     r2
        sta     r1
        lda     r2 + 1
        sta     r1 + 1
        lda     vsp
        sec
        sbc     #DEC_SIZE
        jsr     stack_r2                ; the first, and the result
        pla
        jmp     dec_call

; ------------------------------------------------------------------------
; Reads a factor: a - before a value makes it negative (0 stays 0).
; ------------------------------------------------------------------------
factor:
        ldy     pos
        lda     text,y
        eor     #'-'
        pha                             ; 0 for a minus
        bne     @value
        inc     pos
@value:
        jsr     value
        pla
        bne     @done
        ldx     vsp
        lda     vstack - DEC_SIZE + 1,x ; the first digits: 0 only for 0
        beq     @done
        lda     vstack - DEC_SIZE,x
        eor     #$80
        sta     vstack - DEC_SIZE,x
@done:
        rts

; ------------------------------------------------------------------------
; Reads a reference at pos: both corners of the range are that cell.
; ------------------------------------------------------------------------
read_corner:
        jsr     reference
        ldx     #1
@copy:
        lda     want_row,x
        sta     lo_row,x
        sta     hi_row,x
        dex
        bpl     @copy
        rts

; ------------------------------------------------------------------------
; Reads a ) at pos, else it is not a formula.
; ------------------------------------------------------------------------
close:
        ldy     pos
        lda     text,y
        cmp     #')'
        bne     fail
        inc     pos
        rts

; ------------------------------------------------------------------------
; Reads a reference at pos into want_row and want_col, else it is not a
; formula.
; ------------------------------------------------------------------------
reference:
        ldx     pos
        jsr     read_address
        bcs     fail
        stx     pos
        rts

; ------------------------------------------------------------------------
; Not a formula: back to evaluate's caller, however deep it is.
; ------------------------------------------------------------------------
fail:
        ldx     saved_sp
        txs
        sec
        jmp     finish

; ------------------------------------------------------------------------
; Reads a value: ( expression ), a number, a function of a range or a
; reference; it goes on the stack.
; ------------------------------------------------------------------------
value:
        ldy     pos
        lda     text,y
        cmp     #'('
        bne     @number
        inc     pos
        inc     depth
        lda     depth
        cmp     #MAX_DEPTH + 1
        bcs     fail
        jsr     expression
        dec     depth
        jmp     close

@number:
        cmp     #'.'
        beq     @digits
        eor     #'0'                    ; only '0' to '9' give 0 to 9
        cmp     #10
        bcs     @name
@digits:
        lda     vsp
        jsr     stack_r2
        lda     pos
        clc
        adc     #<text
        sta     r0
        lda     #>text
        adc     #0
        sta     r0 + 1
        jsr     dec_from_text
        bcc     @read
        cmp     #DEC_ERR_SYNTAX
        beq     fail
        jsr     set_error               ; too large: #OVER (Y still read)
@read:
        tya
        clc
        adc     pos
        sta     pos
        jmp     pushed

@name:
        jsr     match_function          ; C clear: a function
        php
        jsr     read_corner
        plp
        bcs     range_value             ; a reference
        ldy     pos
        lda     text,y
        cmp     #':'
        bne     @close
        inc     pos
        jsr     reference               ; the other corner
        ldx     #1
@corner:
        lda     want_row,x
        cmp     lo_row,x
        bcs     @high
        ldy     lo_row,x
        sta     lo_row,x
        tya
@high:
        sta     hi_row,x
        dex
        bpl     @corner
@close:
        jsr     close
        ; fall through

; ------------------------------------------------------------------------
; Works out a function of the range lo_row..hi_row, or a reference, and
; puts its value on the stack.
;
; @param func  the function, or F_REF
; ------------------------------------------------------------------------
range_value:
        ldx     #4 * DEC_SIZE - 1
        lda     #0
@clear:
        sta     acc_sum,x
        dex
        bpl     @clear
        jsr     scan
        lda     func
        cmp     #F_AVG
        bne     @push
        lda     #<acc_sum               ; the sum by the count
        sta     r0
        lda     #>acc_sum
        sta     r0 + 1
        lda     #<acc_count
        ldx     #>acc_count
        ldy     #DEC_DIVIDE
        jsr     acc_op
@push:
        lda     vsp
        jsr     stack_r2
        ldx     func
        lda     result_at,x
        tax
        ldy     #0
@copy:
        lda     acc_sum,x
        sta     (r2),y
        inx
        iny
        cpy     #DEC_SIZE
        bne     @copy
pushed:
        lda     vsp
        clc
        adc     #DEC_SIZE
        sta     vsp
        rts

; ------------------------------------------------------------------------
; Points r0 and r2 at a place on the stack.
;
; @param A  the place, in bytes
; ------------------------------------------------------------------------
stack_r2:
        clc
        adc     #<vstack
        sta     r0
        sta     r2
        lda     #>vstack
        adc     #0
        sta     r0 + 1
        sta     r2 + 1
        rts

; ------------------------------------------------------------------------
; Reads a function's name and ( at pos, if they are there.
;
; @return C     clear when they were (pos past them)
; @return func  its number (F_), or F_REF when there were not
; ------------------------------------------------------------------------
match_function:
        ldx     #0
        stx     func
@name:
        ldy     pos
@char:
        lda     names,x
        beq     @none
        inx
        cmp     text,y
        bne     @skip
        iny
        cmp     #'('
        bne     @char
        sty     pos
        clc
        rts
@skip:                                  ; on to the next name
        cmp     #'('
        beq     @next
        lda     names,x
        inx
        bne     @skip
@next:
        inc     func
        bne     @name
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Reads a cell's address in text: A1 to Z255 (a small letter too).
;
; @param X  where
; @return want_row, want_col  the cell, from 0
; @return X  past it
; @return C  set when there is none
; ------------------------------------------------------------------------
read_address:
        lda     text,x
        jsr     upper
        sec
        sbc     #'A'
        cmp     #COLUMNS
        bcs     @done
        sta     want_col
        lda     #0
        sta     want_row
@digit:
        inx
        lda     text,x
        sec
        sbc     #'0'
        cmp     #10
        bcs     @end
        sta     size
        lda     want_row
        cmp     #26
        bcs     @done
        asl
        sta     want_row
        asl
        asl
        clc
        adc     want_row
        adc     size
        bcs     @done
        sta     want_row
        bcc     @digit
@end:
        lda     want_row                ; 1 to 255
        beq     @none
        dec     want_row
        clc
        rts
@none:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Goes through the cells of the range lo_row..hi_row that are not empty,
; in one walk over the records (take_cell).
; ------------------------------------------------------------------------
scan:
        ldx     #1
@from:
        lda     lo_row,x
        sta     want_row,x
        dex
        bpl     @from
        jsr     find
@cell:
        jsr     at_end
        beq     @done
        jsr     at_to_r3
        ldy     #REC_ROW
        lda     hi_row
        cmp     (r3),y
        bcc     @done                   ; past the last row
        iny                             ; REC_COL
        lda     (r3),y
        cmp     lo_col
        bcc     @next
        lda     hi_col
        cmp     (r3),y
        bcc     @next
        jsr     take_cell
@next:
        jsr     next_at
        jmp     @cell
@done:
        rts

; ------------------------------------------------------------------------
; Takes a cell of the range into the sums, its count, largest and
; smallest. Text matters only to a plain reference (#VALUE); a formula's
; error becomes this one's; a formula out of date blocks it.
;
; @param at, r3  the cell's record
; ------------------------------------------------------------------------
take_cell:
        ldy     #REC_KIND
        lda     (r3),y
        cmp     #KIND_NUMBER
        beq     @number
        bcs     @formula
        lda     func                    ; text
        cmp     #F_REF
        bne     @done
        lda     #ERR_VALUE
        jmp     set_error
@formula:
        ldy     #F_STATUS
        lda     (r3),y
        beq     @number
        bmi     @stale
        jmp     set_error
@stale:
        sta     blocked
@done:
        rts

@number:
        lda     status
        ora     blocked
        bne     @done
        lda     #<acc_max
        ldx     #>acc_max
        ldy     #DEC_COMPARE
        jsr     cell_op
        ldx     acc_count + 1           ; 0 before the first number: it is
        beq     @largest                ; the largest and the smallest
        cmp     #1                      ; greater
        bne     @smaller
@largest:
        ldx     #acc_max - acc_sum
        jsr     keep
@smaller:
        lda     #<acc_min
        ldx     #>acc_min
        ldy     #DEC_COMPARE
        jsr     cell_op
        ldx     acc_count + 1
        beq     @smallest
        cmp     #$FF                    ; less
        bne     @sum
@smallest:
        ldx     #acc_min - acc_sum
        jsr     keep
@sum:
        lda     #<acc_sum
        ldx     #>acc_sum
        ldy     #DEC_ADD
        jsr     cell_op
        lda     #<one
        sta     r0
        lda     #>one
        sta     r0 + 1
        lda     #<acc_count
        ldx     #>acc_count
        ldy     #DEC_ADD
        jmp     acc_op

; ------------------------------------------------------------------------
; Copies at's value into an accumulator.
;
; @param X  the accumulator, from acc_sum
; ------------------------------------------------------------------------
keep:
        jsr     at_value
        ldy     #0
@byte:
        lda     (r0),y
        sta     acc_sum,x
        inx
        iny
        cpy     #DEC_SIZE
        bne     @byte
        rts

; ------------------------------------------------------------------------
; Calls a DECIMAL entry on at's value (cell_op) or r0 (acc_op), and an
; accumulator, into the accumulator (dec_call).
;
; @param A, X  the accumulator
; @param Y     the entry
; ------------------------------------------------------------------------
cell_op:
        pha
        jsr     at_value
        pla
acc_op:
        sta     r1
        sta     r2
        stx     r1 + 1
        stx     r2 + 1
        tya
        ; fall through

; ------------------------------------------------------------------------
; Calls a DECIMAL entry on r0, r1 and r2, unless an error or a formula
; out of date came first; its error becomes the formula's.
;
; @param A  the entry
; @return A  as the entry gives it
; ------------------------------------------------------------------------
dec_call:
        ldx     status
        bne     no_call
        ldx     blocked
        bne     no_call
        jsr     dec_entry
        bcc     no_call
        ; fall through

; ------------------------------------------------------------------------
; Gives the formula an error, unless it has one already.
;
; @param A  the error
; ------------------------------------------------------------------------
set_error:
        ldx     status
        bne     no_call
        sta     status
no_call:
        rts

; ------------------------------------------------------------------------
; DEC_FROM_TEXT (decimal.inc).
; ------------------------------------------------------------------------
dec_from_text:
        lda     #DEC_FROM_TEXT
        ; fall through

; ------------------------------------------------------------------------
; Calls a DECIMAL entry (decimal.inc): dec_jump is pointed at it first.
;
; @param A  the entry's number
; ------------------------------------------------------------------------
dec_entry:
        sta     dec_jump + 1
        asl
        adc     dec_jump + 1            ; times 3; C clear, as A < 86
        adc     dec_base
        sta     dec_jump + 1
        lda     dec_base + 1
        adc     #0
        sta     dec_jump + 2
        jmp     dec_jump

; ========================================================================
; The file: a line "CALC64 1", then a line a cell: its address, a space,
; what it holds as it would be typed.
; ========================================================================

; ------------------------------------------------------------------------
; File, Open: asks for a name and reads that sheet, once the changes are
; saved or let go.
; ------------------------------------------------------------------------
open_file:
        jsr     ask_save
        bcs     @done
        lda     #<open_title
        ldx     #>open_title
        jsr     ask_name
        bcs     @done
        ldx     #0
        lda     #'R'
        jsr     open_name
        bcs     @failed

        jsr     empty_sheet
        jsr     read_sheet
        jsr     close_file
        jsr     recalc                  ; the arrow back after it
        lda     #0
        sta     changed
        jsr     show_name
        lda     io_failed
        beq     @done
        cmp     #2
        bne     @failed
        lda     #<not_sheet
        ldx     #>not_sheet
        jmp     error_box
@failed:
        jsr     arrow
        lda     #<not_read
        ldx     #>not_read
        ldy     missing
        beq     @box
        lda     #<not_found
        ldx     #>not_found
@box:
        jmp     error_box
@done:
        rts

; ------------------------------------------------------------------------
; Reads the open file a block at a time, and its lines into cells.
;
; @return io_failed  0, 1 when it could not be read, 2 when it is not a
;                    sheet
; ------------------------------------------------------------------------
read_sheet:
        lda     #0
        sta     io_failed
        sta     line_len
        lda     #1
        sta     first_line
@block:
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        cmp     #IO_END + 1
        bcs     @failed
        pha
        lda     #0
        sta     io_at
        lda     read_rq + RQ_ACTUAL
        ora     read_rq + RQ_ACTUAL + 1
        beq     @end_of_block

        ; Up to RQ_ACTUAL, 1 to 256 (256 when io_at is 0 again).
@byte:
        ldx     io_at
        lda     io_buf,x
        jsr     read_char
        lda     io_failed
        bne     @stop
        inc     io_at
        lda     io_at
        cmp     read_rq + RQ_ACTUAL
        bne     @byte
@end_of_block:
        pla
        cmp     #IO_END
        bne     @block
        lda     #KEY_RETURN             ; a last line without its end
        jmp     read_char
@stop:
        pla
        rts
@failed:
        lda     #1
        sta     io_failed
        rts

; ------------------------------------------------------------------------
; Takes a character of the file; at RETURN the line goes into its cell.
;
; @param A  the character
; ------------------------------------------------------------------------
read_char:
        cmp     #KEY_RETURN
        beq     @line
        ldx     line_len
        cpx     #TEXT_MAX - 1           ; text's room, less its 0
        bcs     @done
        sta     text,x
        inc     line_len
@done:
        rts
@line:
        ldx     line_len
        beq     @done
        lda     #0
        sta     text,x
        sta     line_len
        lsr     first_line              ; C: it was the first
        bcc     read_line
        ; fall through

; ------------------------------------------------------------------------
; Checks the first line: "CALC64 1".
;
; @return io_failed  2 when it is not that
; ------------------------------------------------------------------------
check_magic:
        ldx     #MAGIC_LEN
@char:
        lda     text,x
        cmp     magic,x
        bne     @foreign
        dex
        bpl     @char
        rts
@foreign:
        lda     #2
        sta     io_failed
        rts

; ------------------------------------------------------------------------
; Puts a line of the file into its cell: the address, a space, then the
; contents. Other lines are skipped.
; ------------------------------------------------------------------------
read_line:
        ldx     #0
        jsr     read_address
        bcs     @done
        lda     text,x
        cmp     #' '
        bne     @done
        inx
        ldy     #0
@copy:
        lda     text,x
        sta     edit,y
        beq     @copied
        inx
        iny
        cpy     #EDIT_MAX + 1
        bcc     @copy
        lda     #0
        sta     edit,y
@copied:
        sty     edit_len
        jsr     enter_text
@done:
        rts

; ------------------------------------------------------------------------
; File, Save: writes the sheet, asking for a name if it has none.
; ------------------------------------------------------------------------
save_file:
        lda     name
        bne     write_file
        ; fall through

; ------------------------------------------------------------------------
; File, Save as: asks for a name and writes the sheet to that file.
; ------------------------------------------------------------------------
save_as:
        lda     #<save_as_title
        ldx     #>save_as_title
        jsr     ask_name
        bcs     no_file
        jsr     show_name
        ; fall through

; ------------------------------------------------------------------------
; Writes the sheet to the file named, replacing it ("@0:").
; ------------------------------------------------------------------------
write_file:
        ldx     #2
@prefix:
        lda     write_prefix,x
        sta     command,x
        dex
        bpl     @prefix
        ldx     #3
        lda     #'W'
        jsr     open_name
        bcs     @failed

        jsr     write_sheet
        jsr     close_file
        lda     io_failed
        bne     @failed
        lda     #DEVICE
        jsr     dos_status
        bcs     @failed
        lda     #0
        sta     changed
        jmp     arrow
@failed:
        jsr     arrow
        lda     #<not_written
        ldx     #>not_written
        jmp     error_box
no_file:
        rts

; ------------------------------------------------------------------------
; Writes the sheet into the open file: the first line, then a line per
; record.
;
; @return io_failed  1 when writing failed
; ------------------------------------------------------------------------
write_sheet:
        lda     #0
        sta     io_failed
        sta     io_at
        tax
@magic:
        lda     magic,x
        beq     @end_magic
        jsr     write_char
        inx
        bne     @magic
@end_magic:
        lda     #KEY_RETURN
        jsr     write_char

        jsr     get_base
        jsr     at_first
@record:
        jsr     at_end
        beq     flush
        jsr     write_record
        jsr     next_at
        jmp     @record

; ------------------------------------------------------------------------
; Writes one record's line: its address, a space, what it holds.
;
; @param at  the record
; ------------------------------------------------------------------------
write_record:
        lda     #0
        sta     text_at
        jsr     at_to_r3
        ldy     #REC_ROW
        lda     (r3),y
        tax
        iny                             ; REC_COL
        lda     (r3),y
        jsr     put_address
        lda     #' '
        jsr     put_char
        jsr     put_contents
        ldx     #0
@char:
        cpx     text_at
        beq     @end
        lda     text,x
        jsr     write_char
        inx
        bne     @char
@end:
        lda     #KEY_RETURN
        ; fall through

; ------------------------------------------------------------------------
; Writes a character into io_buf, which goes to the file when full.
; Keeps X.
;
; @param A  the character
; ------------------------------------------------------------------------
write_char:
        ldy     io_at
        sta     io_buf,y
        inc     io_at
        bne     @done
        txa
        pha
        jsr     write_out
        pla
        tax
@done:
        rts

; ------------------------------------------------------------------------
; Writes what io_buf holds to the file.
; ------------------------------------------------------------------------
flush:
        lda     io_at
        beq     flushed
        ; fall through

; ------------------------------------------------------------------------
; Writes io_buf to the file: io_at bytes, or all 256 when it is 0.
; ------------------------------------------------------------------------
write_out:
        ldx     #0
        lda     io_at
        bne     @length
        inx
@length:
        sta     write_rq + RQ_LENGTH
        stx     write_rq + RQ_LENGTH + 1
        lda     #<write_rq
        ldx     #>write_rq
        jsr     do_io
        cmp     #IO_OK
        beq     @written
        lda     #1
        sta     io_failed
@written:
        lda     #0
        sta     io_at
flushed:
        rts

; ------------------------------------------------------------------------
; Opens the named file, for reading or writing, and checks the drive's
; status: the name goes into command from X on, then ",S," and the
; letter. The pointer is the hourglass from here on.
;
; @param A  'R' or 'W'
; @param X  where in command
; @return C  set when it could not (the file is closed again)
; ------------------------------------------------------------------------
open_name:
        pha
        ldy     #0
@name:
        lda     name,y
        beq     @named
        sta     command,x
        inx
        iny
        bne     @name
@named:
        ldy     #0
@suffix:
        lda     suffix,y
        sta     command,x
        inx
        iny
        cpy     #3
        bcc     @suffix
        pla
        sta     command,x
        inx

        stx     open_rq + RQ_LENGTH
        lda     #0
        sta     missing
        lda     #POINTER_BUSY
        jsr     pointer_set
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_OK
        bne     @failed
        lda     #DEVICE
        jsr     dos_status
        bcc     @done

        ; missing when the status (r1) is 62, FILE NOT FOUND.
        ldy     #0
        lda     (r1),y
        cmp     #'6'
        bne     @close
        iny
        lda     (r1),y
        cmp     #'2'
        bne     @close
        inc     missing
@close:
        jsr     close_file
@failed:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Closes the file.
; ------------------------------------------------------------------------
close_file:
        lda     #<close_rq
        ldx     #>close_rq
        jmp     do_io

; ------------------------------------------------------------------------
; The pointer as the arrow again, once the drive's work is done.
; ------------------------------------------------------------------------
arrow:
        lda     #POINTER_ARROW
        jmp     pointer_set

; ------------------------------------------------------------------------
; Asks for a file name in the file dialog, the current one put in first,
; with the SEQ files listed.
;
; @param A  the dialog's title, low byte (X high byte)
; @return C  set when it was cancelled
; ------------------------------------------------------------------------
ask_name:
        pha
        ldy     #$FF
@copy:
        iny
        lda     name,y
        sta     chosen,y
        bne     @copy

        lda     #<chosen
        sta     r1
        lda     #>chosen
        sta     r1 + 1
        pla
        ldy     #FD_SEQ
        jsr     fd_run
        cmp     #CM_OK
        bne     @no
        ldx     #0
@name:
        lda     chosen,x
        beq     @done
        sta     name,x
        inx
        cpx     #NAME_MAX
        bcc     @name
@done:
        lda     #0
        sta     name,x
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Puts the name in the window's title, and draws the window again.
; ------------------------------------------------------------------------
show_name:
        lda     #' '
        sta     title
        ldx     #$FF
@char:
        inx
        lda     name,x
        sta     title + 1,x
        bne     @char
        jmp     draw_window
