; CALC64, the spreadsheet (docs/spreadsheet.md, "The first version"):
; one window with a sheet of 26 columns by 255 rows in it. The sheet
; view draws itself: the input line on its first row, the column letters
; on its second, then a row of cells each, the row numbers first. The
; cell cursor moves with the cursor keys or a click; typing replaces the
; cell's contents, F1 edits them; RETURN puts them in, RUN/STOP leaves
; the cell as it was, DEL takes the last character back (or clears the
; cell, when not typing). A cell holds a number (DECIMAL's, 12 digits),
; or text: what does not read as a number, or what starts with '.
;
; Only cells with something in them take memory: records in the order of
; their address (row, then column), one after the other in a handle of
; the system's, which grows as cells are filled (GROW bytes at a time)
; and shrinks again for a new sheet. The system may move it between
; events, so its address is read again at the start of each (get_base).
; The
; File menu reads and writes the sheet as a SEQ file of text lines, a
; cell each, through the file dialog (FILEDLG), on drive 8.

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
TOP_ROWS        = 2             ; the input line and the column letters
EDIT_MAX        = 30            ; the characters a cell's text may have
GROW            = 512           ; the records' room grows by this
NAME_MAX        = 16            ; a file name's characters
DEVICE          = 8
UNIT            = 2             ; the channel files go through
IO_SIZE         = 256           ; the bytes read or written at once

; A cell's record: its address, its kind, the length of what follows,
; and that: a number (DEC_SIZE bytes), or text (its characters).
REC_ROW         = 0
REC_COL         = 1
REC_KIND        = 2
REC_LEN         = 3
REC_DATA        = 4

KIND_NUMBER     = 1
KIND_TEXT       = 2

; Its own commands.
CM_NEW          = CM_USER
CM_OPEN         = CM_USER + 1
CM_SAVE         = CM_USER + 2
CM_SAVE_AS      = CM_USER + 3
CM_CALC_QUIT    = CM_USER + 4

        .segment "TAG"

        APPLICATION 1, init, quit, "CALC64", "DECIMAL", "FILEDLG"

        .segment "DATA"

window:     WINDOW_OF calc_class, 0, 1, 40, 23, title, 0, WF_ALL, file_list, commands
sheet:      VIEW   sheet_class, 1, 1, 38, 21, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN, GF_GROW_SIZE
decimal_name    = need_1        ; the tag's names
dialog_name     = need_2

; DECIMAL's entries and FILEDLG's, found at init.
dec_from_text:  jmp     $0000
dec_to_text:    jmp     $0000
fd_run:         jmp     $0000

; The requests: open, read, write and close a file.
open_rq:    REQUEST DEVICE, UNIT, IO_OPEN, command, 0, 0
read_rq:    REQUEST DEVICE, UNIT, IO_READ, io_buf, IO_SIZE, 0
write_rq:   REQUEST DEVICE, UNIT, IO_WRITE, io_buf, 0, 0
close_rq:   REQUEST DEVICE, UNIT, IO_CLOSE, 0, 0, 0

; The window's title: the file's name, or Untitled.
title:      .byte " Untitled", 0
            .res  NAME_MAX - 7

        .segment "RODATA"

calc_class:
        .word   view_draw, calc_handle_event, window_set_state
        .word   group_change_bounds, calc_valid, view_shutdown
sheet_class:
        .word   sheet_draw, sheet_handle_event, sheet_set_state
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
read_suffix:    .byte ",S,R"
write_prefix:   .byte "@0:"
write_suffix:   .byte ",S,W"
save_question:  .byte "Save the changes?", 0
not_read:       .byte "The file could not be read.", 0
not_found:      .byte "There is no file of that name.", 0
not_sheet:      .byte "That is not a Calc64 sheet.", 0
not_written:    .byte "The file could not be written.", 0
full_text:      .byte "The sheet is full.", 0
magic:          .byte "CALC64 1", 0
MAGIC_LEN       = 8
too_wide:       .byte "#######", 0

        .segment "BSS"

owner:      .res 1              ; init's: the owner the system gave
commands:   .res 32             ; the window's command set
name:       .res NAME_MAX       ; the file's name; name_length 0: none yet
name_length: .res 1
missing:    .res 1              ; 1 when open_command found no such file
chosen:     .res FD_NAME_MAX + 1 ; the file dialog's
command:    .res NAME_MAX + 8   ; what is opened: "@0:", the name, ",S,W"
changed:    .res 1              ; 1 when there are changes not saved

; The sheet.
handle:     .res 2              ; the records' handle, or 0
cells:      .res 2              ; where they are now (get_base)
cells_end:  .res 2              ; past the last record
capacity:   .res 2              ; the room the handle has
new_size:   .res 2              ; resize's: the size asked for
moved:      .res 2              ; resize's: the records' length
cur_row:    .res 1              ; the cell cursor, from 0
cur_col:    .res 1
top_row:    .res 1              ; the first row and column shown
left_col:   .res 1
vis_rows:   .res 1              ; how many are shown
vis_cols:   .res 1
width:      .res 1              ; the view's size
height:     .res 1

; Typing into a cell.
editing:    .res 1              ; 1 while the input line is typed into
edit_len:   .res 1
edit:       .res EDIT_MAX + 1   ; its text, ending in 0

; Finding and changing cells.
want_row:   .res 1              ; the cell asked for
want_col:   .res 1
at:         .res 2              ; its record, or where it would go
kind:       .res 1              ; set_cell's: the new contents
data_len:   .res 1
data_at:    .res 2              ; insert_record's: where its bytes are
number:     .res DEC_SIZE       ; a number read
size:       .res 1              ; a record's bytes
count:      .res 2              ; move_bytes's

; Drawing.
row:        .res 1              ; the row of the view being drawn
col:        .res 1              ; the column, from the first shown
scan:       .res 2              ; the records, worked through in order
look:       .res 1              ; the cell's REVERSED bit
text:       .res 32             ; a cell's or the input line's text
text_at:    .res 1

; The file.
io_buf:     .res IO_SIZE
io_at:      .res 1              ; the bytes in io_buf, or the next one
io_left:    .res 2              ; the bytes left in io_buf (reading):
                                ; up to 256
io_failed:  .res 1              ; 1 once reading or writing failed
first_line: .res 1              ; 1 while the first line is read
line_len:   .res 1


        .segment "CODE"

; ------------------------------------------------------------------------
; Starts CALC64: finds DECIMAL and the file dialog, empties the sheet,
; and puts the window together and opens it.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        jsr     find_libraries
        lda     #0
        sta     handle
        sta     handle + 1
        jsr     empty_sheet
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
        lda     #0
        jsr     select_next
        lda     #<window
        ldx     #>window
        ldy     owner
        jmp     open_window

; ------------------------------------------------------------------------
; Points the JMPs at DECIMAL's entries and FILEDLG's (the system read
; both for the tag).
; ------------------------------------------------------------------------
find_libraries:
        lda     #<decimal_name
        ldx     #>decimal_name
        jsr     lib_find
        sta     r2
        stx     r2 + 1
        LIB_ENTRY dec_from_text, DEC_FROM_TEXT
        LIB_ENTRY dec_to_text, DEC_TO_TEXT
        lda     #<dialog_name
        ldx     #>dialog_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_ENTRY fd_run, FD_RUN
        rts

; ------------------------------------------------------------------------
; Ends CALC64: nothing to do, the system takes its window and memory.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Empties the sheet: no cells, the cursor on A1, nothing typed, nothing
; changed.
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
; The window's events: the window's own, then the File menu's commands.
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
        lda     menu_routines,x
        sta     vector
        lda     menu_routines + 1,x
        sta     vector + 1
        jsr     clear_event
        jmp     (vector)
@done:
        rts

menu_routines:
        .word   new_sheet, open_file, save_file, save_as, quit_calc

; ------------------------------------------------------------------------
; File, Quit Calc64: ends it, when its window agrees (calc_valid).
; ------------------------------------------------------------------------
quit_calc:
        ldy     owner
        jmp     app_quit

; ------------------------------------------------------------------------
; Tells whether the window may close or CALC64 end: with unsaved
; changes, it asks whether to save them first.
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
; Asks whether to save the changes, if there are any, and saves them
; when the answer is yes.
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
; File, New: an empty sheet, without a name, once the changes are saved
; or let go.
; ------------------------------------------------------------------------
new_sheet:
        jsr     ask_save
        bcs     @done
        jsr     empty_sheet
        lda     #0
        sta     name_length
        ldx     #0
@title:
        lda     untitled,x
        sta     title,x
        beq     @shown
        inx
        bne     @title
@shown:
        jsr     draw_window
@done:
        rts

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
; Works out how many rows and columns of cells the view shows, from its
; size.
; ------------------------------------------------------------------------
measure:
        ldy     #V_W
        lda     (self),y
        sta     width
        iny
        lda     (self),y
        sta     height
        sec
        sbc     #TOP_ROWS
        sta     vis_rows

        ; The columns that fit after the row numbers, at least one.
        lda     width
        sec
        sbc     #HEAD_W
        ldx     #0
@column:
        cmp     #COL_W
        bcc     @counted
        sbc     #COL_W
        inx
        bne     @column
@counted:
        txa
        bne     @store
        lda     #1
@store:
        sta     vis_cols
        rts

; ------------------------------------------------------------------------
; Draws the sheet: the input line, the column letters, then the rows.
; ------------------------------------------------------------------------
sheet_draw:
        jsr     get_base
        jsr     measure
        jsr     draw_input
        jsr     draw_letters
        lda     cells
        sta     scan
        lda     cells + 1
        sta     scan + 1
        lda     #0
        sta     row
@row:
        lda     row
        cmp     vis_rows
        bcs     @done
        jsr     draw_row
        inc     row
        jmp     @row
@done:
        rts

; ------------------------------------------------------------------------
; Draws the input line: the cursor's cell, then what is being typed
; (with a block where the next character goes), or what the cell holds.
; ------------------------------------------------------------------------
draw_input:
        lda     #0
        sta     text_at
        lda     cur_col
        ldx     cur_row
        jsr     put_address
        lda     #':'
        jsr     put_char
        lda     #' '
        jsr     put_char
        lda     editing
        beq     @contents
        ldx     #0
@typed:
        cpx     edit_len
        beq     @line
        lda     edit,x
        jsr     put_char
        inx
        bne     @typed
@contents:
        lda     cur_row
        sta     want_row
        lda     cur_col
        sta     want_col
        jsr     find
        bcs     @line
        jsr     put_contents
@line:
        jsr     end_text
        lda     #0
        sta     buf_at
        lda     #' '
        ldx     #COLOR_WHITE
        ldy     width
        jsr     buf_fill
        lda     #0
        sta     buf_at
        jsr     text_to_r0
        lda     #0
        ldx     #COLOR_WHITE
        jsr     buf_text

        ; The block after what is typed.
        lda     editing
        beq     @write
        lda     text_at
        sta     buf_at
        lda     #' ' | REVERSED
        ldx     #COLOR_WHITE
        ldy     #1
        jsr     buf_fill
@write:
        lda     #0
        ldx     #0
        ldy     width
        jmp     write_row

; ------------------------------------------------------------------------
; Draws the column letters over the cells, reversed.
; ------------------------------------------------------------------------
draw_letters:
        lda     #0
        sta     buf_at
        lda     #' ' | REVERSED
        ldx     #COLOR_LIGHTBLUE
        ldy     width
        jsr     buf_fill
        lda     #0
        sta     col
@letter:
        lda     col
        cmp     vis_cols
        bcs     @write
        jsr     column_at
        clc
        adc     #COL_W / 2
        sta     buf_at
        lda     col
        clc
        adc     left_col
        cmp     #COLUMNS
        bcs     @write
        adc     #'A' | REVERSED
        ldx     #COLOR_LIGHTBLUE
        ldy     #1
        jsr     buf_fill
        inc     col
        jmp     @letter
@write:
        lda     #0
        ldx     #1
        ldy     width
        jmp     write_row

; ------------------------------------------------------------------------
; Gives where a column of cells starts in the view.
;
; @param col  the column, from the first shown
; @return A   its first character
; ------------------------------------------------------------------------
column_at:
        lda     col
        asl
        asl
        asl
        clc
        adc     #HEAD_W
        rts

; ------------------------------------------------------------------------
; Draws one row of cells: its number, reversed, then each cell shown;
; the cursor's reversed. The records are worked through in order from
; scan, which this moves on.
;
; @param row  the row of the view, from the first row of cells
; ------------------------------------------------------------------------
draw_row:
        lda     #0
        sta     buf_at
        lda     #' '
        ldx     #COLOR_WHITE
        ldy     width
        jsr     buf_fill

        ; The row's number, to the right of its HEAD_W - 1 characters.
        lda     row
        clc
        adc     top_row
        bcs     @write
        sta     want_row
        cmp     #ROWS
        bcs     @write
        jsr     draw_row_number

        ; The cells, from the first shown column on.
        lda     left_col
        sta     want_col
        jsr     find_from_scan
        lda     #0
        sta     col
@cell:
        lda     col
        cmp     vis_cols
        bcs     @write
        clc
        adc     left_col
        cmp     #COLUMNS
        bcs     @write
        sta     want_col
        jsr     draw_cell
        inc     col
        jmp     @cell

@write:
        lda     #0
        ldx     row
        inx
        inx
        ldy     width
        jmp     write_row

; ------------------------------------------------------------------------
; Puts a row's number into the buffer, reversed, at the row's start.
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
        jsr     text_to_r0
        lda     #REVERSED
        ldx     #COLOR_LIGHTBLUE
        jmp     buf_text

; ------------------------------------------------------------------------
; Puts one cell into the buffer: a number to the right, text to the
; left, cut to the column; reversed when it is the cursor's. scan is the
; first record at or after it, and moves past it.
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
        ; Its record, if scan is at it.
        jsr     scan_is_want
        bcs     @done
        lda     #0
        sta     text_at
        jsr     cell_text
        jsr     end_text
        jsr     scan_next

        ; Numbers to the right of the column's last but one character.
        jsr     column_at
        sta     buf_at
        lda     kind
        cmp     #KIND_NUMBER
        bne     @put
        lda     #COL_W - 1
        sec
        sbc     text_at
        clc
        adc     buf_at
        sta     buf_at
@put:
        jsr     text_to_r0
        lda     look
        jsr     cell_colour
        jmp     buf_text
@done:
        rts

; ------------------------------------------------------------------------
; Gives the colour a cell is drawn in: the cursor's light blue while the
; sheet does not have the focus.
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
; Puts the text a cell shows into text: its number, in the column's
; width less one, or its text, cut to that.
;
; @param scan  its record
; @return kind  its kind
; ------------------------------------------------------------------------
cell_text:
        lda     scan
        sta     at
        lda     scan + 1
        sta     at + 1
        jsr     at_to_r3
        ldy     #REC_KIND
        lda     (r3),y
        sta     kind
        cmp     #KIND_NUMBER
        beq     @number

        ; Text: its characters, as many as fit.
        ldy     #REC_LEN
        lda     (r3),y
        cmp     #COL_W - 1
        bcc     @length
        lda     #COL_W - 1
@length:
        sta     size
        ldy     #REC_DATA
@char:
        lda     text_at
        cmp     size
        bcs     @done
        lda     (r3),y
        jsr     put_char
        iny
        bne     @char
@done:
        rts

@number:
        lda     #COL_W - 1
        jmp     number_text

; ------------------------------------------------------------------------
; Puts at's number into text, in a width: as many digits as fit, or #s.
;
; @param A  the width
; ------------------------------------------------------------------------
number_text:
        pha
        jsr     at_to_r3
        lda     r3
        clc
        adc     #REC_DATA
        sta     r0
        lda     r3 + 1
        adc     #0
        sta     r0 + 1
        lda     #<text
        clc
        adc     text_at
        sta     r1
        lda     #>text
        adc     #0
        sta     r1 + 1
        pla
        pha
        jsr     dec_to_text
        pla
        bcs     @wide
        tya
        clc
        adc     text_at
        sta     text_at
        rts
@wide:
        tax
        lda     #<too_wide
        sta     r0
        lda     #>too_wide
        sta     r0 + 1
        ldy     #0
@char:
        lda     (r0),y
        beq     @done
        jsr     put_char
        iny
        dex
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Puts what a cell holds into text, as it would be typed: a number with
; all its digits, text with a ' first when it would read as a number or
; starts with '.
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
        ldy     #REC_LEN
        lda     (r3),y
        sta     size
        jsr     needs_quote
        bcc     @chars
        lda     #$27                    ; '
        jsr     put_char
@chars:
        jsr     at_to_r3
        ldy     #REC_DATA
@char:
        lda     size
        beq     @done
        lda     (r3),y
        jsr     put_char
        iny
        dec     size
        jmp     @char
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether at's text needs a ' before it to stay text when typed
; again: when it is empty, starts with ', or reads as a number.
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

        ; Copied into edit, as the number reader wants it ending in 0.
        ldx     #0
@copy:
        cpx     size
        beq     @end
        lda     (r3),y
        sta     edit,x
        iny
        inx
        bne     @copy
@end:
        lda     #0
        sta     edit,x
        stx     data_len
        jsr     reads_as_number
        bcc     @yes
        clc
        rts
@yes:
        sec
        rts

; ------------------------------------------------------------------------
; Puts a cell's address into text: its column's letter, its row's
; number.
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
        cpy     #31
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
; Ends text with a 0.
; ------------------------------------------------------------------------
end_text:
        ldy     text_at
        lda     #0
        sta     text,y
        rts

; ------------------------------------------------------------------------
; Points r0 at text.
; ------------------------------------------------------------------------
text_to_r0:
        lda     #<text
        sta     r0
        lda     #>text
        sta     r0 + 1
        rts

; ------------------------------------------------------------------------
; Draws the sheet again when it gets or loses the focus, which changes
; the cursor's colour.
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
        jmp     draw_view
@done:
        rts

; ========================================================================
; The sheet view: the keys and the mouse.
; ========================================================================

; ------------------------------------------------------------------------
; A click moves the cursor to the cell clicked; a key moves it, or types.
; ------------------------------------------------------------------------
sheet_handle_event:
        jsr     view_handle_event
        jsr     get_base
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

        ; Its column, from where the click was after the row numbers.
        lda     rel_x
        sec
        sbc     #HEAD_W
        bcc     @taken
        ldx     #0
@column:
        cmp     #COL_W
        bcc     @found
        sbc     #COL_W
        inx
        bne     @column
@found:
        cpx     vis_cols
        bcs     @taken
        txa
        clc
        adc     left_col
        cmp     #COLUMNS
        bcs     @taken
        sta     want_col

        jsr     commit
        lda     want_row
        sta     cur_row
        lda     want_col
        sta     cur_col
        jsr     draw_view
@taken:
        jmp     clear_event

; ------------------------------------------------------------------------
; The keys: the cursor keys and HOME move the cursor, putting in what is
; typed first; RETURN puts it in and moves down; RUN/STOP forgets it;
; DEL takes a character back, or clears the cell; F1 edits the cell; a
; character starts typing anew. With C= they are the menus'.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        lda     event + EVENT_CODE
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
        txa
        asl
        tax
        lda     key_routines,x
        sta     vector
        lda     key_routines + 1,x
        sta     vector + 1
        jsr     @call
@taken:
        jsr     draw_view
        jmp     clear_event
@call:
        jmp     (vector)
@done:
        rts

key_codes:
        .byte   KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_HOME
        .byte   KEY_RETURN, KEY_STOP, KEY_DELETE, KEY_F1
KEYS = * - key_codes
key_routines:
        .word   move_up, move_down, move_left, move_right, move_home
        .word   key_return, key_stop, key_delete, key_edit

; ------------------------------------------------------------------------
; Cursor up, after putting in what is typed.
; ------------------------------------------------------------------------
move_up:
        jsr     commit
        lda     cur_row
        beq     into_sight
        dec     cur_row
        jmp     into_sight

; ------------------------------------------------------------------------
; Cursor down, after putting in what is typed.
; ------------------------------------------------------------------------
move_down:
        jsr     commit
        lda     cur_row
        cmp     #ROWS - 1
        bcs     into_sight
        inc     cur_row
        jmp     into_sight

; ------------------------------------------------------------------------
; Cursor left, after putting in what is typed.
; ------------------------------------------------------------------------
move_left:
        jsr     commit
        lda     cur_col
        beq     into_sight
        dec     cur_col
        jmp     into_sight

; ------------------------------------------------------------------------
; Cursor right, after putting in what is typed.
; ------------------------------------------------------------------------
move_right:
        jsr     commit
        lda     cur_col
        cmp     #COLUMNS - 1
        bcs     into_sight
        inc     cur_col
        jmp     into_sight

; ------------------------------------------------------------------------
; HOME: to A1, after putting in what is typed.
; ------------------------------------------------------------------------
move_home:
        jsr     commit
        lda     #0
        sta     cur_row
        sta     cur_col
        ; fall through

; ------------------------------------------------------------------------
; Moves the first row and column shown so that the cursor is in sight.
; ------------------------------------------------------------------------
into_sight:
        ; Rows: above the first shown, it becomes the first; past the
        ; last shown, the last.
        lda     cur_row
        cmp     top_row
        bcs     @below
        sta     top_row
@below:
        lda     top_row
        clc
        adc     vis_rows
        bcs     @columns                ; past the last row: in sight
        cmp     cur_row
        beq     @past
        bcs     @columns
@past:
        lda     cur_row
        sec
        sbc     vis_rows
        clc
        adc     #1
        sta     top_row

@columns:
        lda     cur_col
        cmp     left_col
        bcs     @right
        sta     left_col
@right:
        lda     left_col
        clc
        adc     vis_cols
        cmp     cur_col
        beq     @past_right
        bcs     @done
@past_right:
        lda     cur_col
        sec
        sbc     vis_cols
        clc
        adc     #1
        sta     left_col
@done:
        rts

; ------------------------------------------------------------------------
; RETURN: what is typed goes in, and the cursor down.
; ------------------------------------------------------------------------
key_return:
        jmp     move_down

; ------------------------------------------------------------------------
; RUN/STOP: what is typed is forgotten.
; ------------------------------------------------------------------------
key_stop:
        lda     #0
        sta     editing
        rts

; ------------------------------------------------------------------------
; DEL: the last character typed taken back; when not typing, the cell
; cleared.
; ------------------------------------------------------------------------
key_delete:
        lda     editing
        beq     @clear
        lda     edit_len
        beq     @done
        dec     edit_len
@done:
        rts
@clear:
        lda     cur_row
        sta     want_row
        lda     cur_col
        sta     want_col
        lda     #0
        sta     kind
        jmp     set_cell

; ------------------------------------------------------------------------
; F1: typing starts with what the cell holds.
; ------------------------------------------------------------------------
key_edit:
        lda     editing
        bne     @done
        lda     #0
        sta     text_at
        lda     cur_row
        sta     want_row
        lda     cur_col
        sta     want_col
        jsr     find
        bcs     @start
        jsr     put_contents
@start:
        ldx     #0
@copy:
        cpx     text_at
        beq     @copied
        cpx     #EDIT_MAX
        beq     @copied
        lda     text,x
        sta     edit,x
        inx
        bne     @copy
@copied:
        stx     edit_len
        lda     #1
        sta     editing
@done:
        rts

; ------------------------------------------------------------------------
; A character typed: added to what is typed, which starts anew when the
; cell was not being typed into.
;
; @param A  the character
; ------------------------------------------------------------------------
type_char:
        ldx     editing
        bne     @add
        ldx     #0
        stx     edit_len
        inx
        stx     editing
@add:
        ldx     edit_len
        cpx     #EDIT_MAX
        bcs     @full
        sta     edit,x
        inc     edit_len
@full:
        rts

; ------------------------------------------------------------------------
; Puts what is typed into the cursor's cell, if anything is being typed.
; ------------------------------------------------------------------------
commit:
        lda     editing
        beq     @done
        lda     #0
        sta     editing
        lda     cur_row
        sta     want_row
        lda     cur_col
        sta     want_col
        ldx     edit_len
        lda     #0
        sta     edit,x
        jmp     enter_text
@done:
        rts

; ========================================================================
; Cells: reading what is typed, finding and changing records.
; ========================================================================

; ------------------------------------------------------------------------
; Puts a text into a cell, as typed: nothing clears it; ' makes the rest
; text; what reads as a number in full is one; anything else is text.
;
; @param edit, edit_len       the text, ending in 0
; @param want_row, want_col   the cell
; @return C  set when the sheet is full (said so)
; ------------------------------------------------------------------------
enter_text:
        lda     edit_len
        beq     @clear
        lda     edit
        cmp     #$27
        beq     @quoted
        lda     edit_len
        sta     data_len
        jsr     reads_as_number
        bcs     @text

        ; A number: its bytes.
        lda     #KIND_NUMBER
        sta     kind
        lda     #DEC_SIZE
        sta     data_len
        lda     #<number
        sta     r2
        lda     #>number
        sta     r2 + 1
        jmp     set_cell

@quoted:
        ; The text after the ', from edit + 1.
        ldx     #0
@shift:
        lda     edit + 1,x
        sta     edit,x
        inx
        cpx     edit_len
        bcc     @shift
        dec     edit_len
@text:
        lda     #KIND_TEXT
        sta     kind
        lda     edit_len
        sta     data_len
        lda     #<edit
        sta     r2
        lda     #>edit
        sta     r2 + 1
        jmp     set_cell

@clear:
        lda     #0
        sta     kind
        jmp     set_cell

; ------------------------------------------------------------------------
; Tells whether edit reads as a number all through, and reads it into
; number.
;
; @param data_len  edit's length
; @return C  set when it does not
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
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Sets a cell: its old record goes, and a new one comes in its place
; unless the cell is cleared. The sheet has changed.
;
; @param want_row, want_col  the cell
; @param kind                the new kind, or 0 to clear it
; @param r2, data_len        what it holds: the bytes, their number
; @return C  set when there was no room (said so)
; ------------------------------------------------------------------------
set_cell:
        lda     r2
        pha
        lda     r2 + 1
        pha
        lda     #1
        sta     changed
        jsr     get_base
        jsr     find
        bcs     @new
        jsr     remove_record
@new:
        pla
        sta     r2 + 1
        pla
        sta     r2
        lda     kind
        beq     @done
        jsr     insert_record
        bcc     @done
        lda     #<full_text
        ldx     #>full_text
        jmp     error_box
@done:
        clc
        rts

; ------------------------------------------------------------------------
; Takes the record at at out: the records after it move down over it.
; ------------------------------------------------------------------------
remove_record:
        jsr     at_to_r3
        ldy     #REC_LEN
        lda     (r3),y
        clc
        adc     #REC_DATA
        sta     size

        ; From at + size to cells_end, down to at.
        lda     at
        clc
        adc     size
        sta     r0
        lda     at + 1
        adc     #0
        sta     r0 + 1
        lda     at
        sta     r1
        lda     at + 1
        sta     r1 + 1
        jsr     bytes_to_end
        jsr     move_down_bytes
        lda     cells_end
        sec
        sbc     size
        sta     cells_end
        bcs     @done
        dec     cells_end + 1
@done:
        rts

; ------------------------------------------------------------------------
; Puts a new record in at at: the records from there move up to make
; room.
;
; @param want_row, want_col, kind  its address and kind
; @param r2, data_len              what it holds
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
        bcc     @room
        rts

@room:
        ; From at to cells_end, up by size.
        lda     at
        sta     r0
        lda     at + 1
        sta     r0 + 1
        lda     at
        clc
        adc     size
        sta     r1
        lda     at + 1
        adc     #0
        sta     r1 + 1
        jsr     bytes_to_end
        jsr     move_up_bytes
        lda     cells_end
        clc
        adc     size
        sta     cells_end
        bcc     @write
        inc     cells_end + 1

@write:
        ; Its head, then its bytes.
        lda     data_at
        sta     r2
        lda     data_at + 1
        sta     r2 + 1
        jsr     at_to_r3
        ldy     #REC_ROW
        lda     want_row
        sta     (r3),y
        iny
        lda     want_col
        sta     (r3),y
        iny
        lda     kind
        sta     (r3),y
        iny
        lda     data_len
        sta     (r3),y
        ldx     #0
@byte:
        cpx     data_len
        beq     @done
        txa
        tay
        lda     (r2),y
        pha
        tya
        clc
        adc     #REC_DATA
        tay
        pla
        sta     (r3),y
        inx
        bne     @byte
@done:
        clc
        rts

; ------------------------------------------------------------------------
; Makes room for size bytes more: the handle grows when they would not
; fit, and at moves with the records.
;
; @return C  set when there is no memory for it
; ------------------------------------------------------------------------
make_room:
        ; The records' length after it, against the room there is.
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

        ; More room: GROW past what is needed; at, as an offset, meanwhile.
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
        sta     count
        lda     count + 1
        adc     #>GROW
        sta     count + 1
        jsr     resize
        pla
        tax
        pla
        bcs     @full
        clc
        adc     cells
        sta     at
        txa
        adc     cells + 1
        sta     at + 1
@fits:
        clc
        rts
@full:
        sec
        rts

; ------------------------------------------------------------------------
; Gives the handle back its first size (GROW), or takes it if there is
; none yet. Failing to is no harm: it is tried again when needed.
; ------------------------------------------------------------------------
shrink:
        lda     #<GROW
        sta     count
        lda     #>GROW
        sta     count + 1
        ; fall through

; ------------------------------------------------------------------------
; Gives the records' handle a size, the records kept (the system's
; mem_set_size); with no handle yet, one is taken. The records may move:
; cells and cells_end follow.
;
; @param count  the size
; @return C  set when there is no memory for it (the records stay)
; ------------------------------------------------------------------------
resize:
        lda     count
        sta     new_size
        lda     count + 1
        sta     new_size + 1
        jsr     records_length
        lda     count
        sta     moved
        lda     count + 1
        sta     moved + 1

        ; The handle that size, or a new one.
        lda     handle + 1
        bne     @set
        lda     new_size
        ldx     new_size + 1
        ldy     owner
        jsr     mem_new_handle
        bcs     @done
        sta     handle
        stx     handle + 1
        jmp     @taken
@set:
        sta     r1 + 1
        lda     handle
        sta     r1
        lda     new_size
        ldx     new_size + 1
        jsr     mem_set_size
        bcs     @done

@taken:
        ; The room it has; cells and cells_end where the records are now.
        lda     new_size
        sta     capacity
        lda     new_size + 1
        sta     capacity + 1
        jsr     get_base_keep
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Reads where the records are now (the system may have moved them), and
; moves cells_end with them. Without a handle, there are none.
; ------------------------------------------------------------------------
get_base:
        jsr     records_length          ; their length, before cells changes
        jmp     base_at

; ------------------------------------------------------------------------
; Reads where the records are now, as get_base, with their length in
; moved (resize's: the handle was just given another size).
; ------------------------------------------------------------------------
get_base_keep:
        lda     moved
        sta     count
        lda     moved + 1
        sta     count + 1
        ; fall through

; ------------------------------------------------------------------------
; Reads the handle's address into cells, and cells_end count past it.
;
; @param count  the records' length
; ------------------------------------------------------------------------
base_at:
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
; Works out how many bytes there are from r0 to cells_end, into count.
; ------------------------------------------------------------------------
bytes_to_end:
        lda     cells_end
        sec
        sbc     r0
        sta     count
        lda     cells_end + 1
        sbc     r0 + 1
        sta     count + 1
        rts

; ------------------------------------------------------------------------
; Copies count bytes from r0 to r1, which is lower: from the first on.
; ------------------------------------------------------------------------
move_down_bytes:
        ldy     #0
@byte:
        lda     count
        ora     count + 1
        beq     @done
        lda     (r0),y
        sta     (r1),y
        inc     r0
        bne     @dst
        inc     r0 + 1
@dst:
        inc     r1
        bne     @count
        inc     r1 + 1
@count:
        lda     count
        bne     @low
        dec     count + 1
@low:
        dec     count
        jmp     @byte
@done:
        rts

; ------------------------------------------------------------------------
; Copies count bytes from r0 to r1, which is higher: from the last back.
; ------------------------------------------------------------------------
move_up_bytes:
        ; r0 and r1 to their last bytes + 1.
        lda     r0
        clc
        adc     count
        sta     r0
        lda     r0 + 1
        adc     count + 1
        sta     r0 + 1
        lda     r1
        clc
        adc     count
        sta     r1
        lda     r1 + 1
        adc     count + 1
        sta     r1 + 1
        ldy     #0
@byte:
        lda     count
        ora     count + 1
        beq     @done
        lda     r0
        bne     @src
        dec     r0 + 1
@src:
        dec     r0
        lda     r1
        bne     @dst
        dec     r1 + 1
@dst:
        dec     r1
        lda     (r0),y
        sta     (r1),y
        lda     count
        bne     @low
        dec     count + 1
@low:
        dec     count
        jmp     @byte
@done:
        rts

; ------------------------------------------------------------------------
; Finds a cell's record, searching from the first.
;
; @param want_row, want_col  the cell
; @return at  its record; or, with C set, where it would go
; ------------------------------------------------------------------------
find:
        lda     cells
        sta     at
        lda     cells + 1
        sta     at + 1
        jmp     find_on

; ------------------------------------------------------------------------
; Finds a cell's record, searching from scan, and leaves scan there (the
; drawing goes through the records in order).
;
; @param want_row, want_col  the cell
; @return as find
; ------------------------------------------------------------------------
find_from_scan:
        lda     scan
        sta     at
        lda     scan + 1
        sta     at + 1
        jsr     find_on
        lda     at
        sta     scan
        lda     at + 1
        sta     scan + 1
        rts

; ------------------------------------------------------------------------
; Finds a cell's record from at on: the first at or after its address.
;
; @param at  where to start
; @return as find
; ------------------------------------------------------------------------
find_on:
        jsr     compare_at
        bcc     @next
        beq     @found
        sec                             ; past it: where it would go
        rts
@found:
        clc
        rts
@next:
        jsr     next_at
        jmp     find_on

; ------------------------------------------------------------------------
; Compares the record at at with the cell wanted.
;
; @return C  clear when the record comes before it; else set, Z set
;            when it is the one. At the end, C set and Z clear.
; ------------------------------------------------------------------------
compare_at:
        lda     at
        cmp     cells_end
        bne     @record
        lda     at + 1
        cmp     cells_end + 1
        bne     @record
        lda     #1                      ; Z clear
        sec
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
; Moves at past its record.
; ------------------------------------------------------------------------
next_at:
        jsr     at_to_r3
        ldy     #REC_LEN
        lda     (r3),y
        clc
        adc     #REC_DATA
        adc     at
        sta     at
        bcc     @done
        inc     at + 1
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether scan is at the cell wanted.
;
; @return C  clear when it is
; ------------------------------------------------------------------------
scan_is_want:
        lda     scan
        sta     at
        lda     scan + 1
        sta     at + 1
        jsr     compare_at
        bne     @no
        bcc     @no
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Moves scan past its record.
; ------------------------------------------------------------------------
scan_next:
        lda     scan
        sta     at
        lda     scan + 1
        sta     at + 1
        jsr     next_at
        lda     at
        sta     scan
        lda     at + 1
        sta     scan + 1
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
        jsr     put_name
        ldy     #0
@suffix:
        lda     read_suffix,y
        sta     command,x
        inx
        iny
        cpy     #4
        bcc     @suffix
        jsr     open_command
        bcs     @failed

        jsr     empty_sheet
        jsr     read_sheet
        jsr     close_file
        jsr     arrow
        lda     #0
        sta     changed
        jsr     show_name
        lda     io_failed
        cmp     #2
        beq     @foreign
        lda     io_failed
        bne     @failed
@done:
        rts
@foreign:
        lda     #<not_sheet
        ldx     #>not_sheet
        jmp     error_box
@failed:
        jsr     arrow
        lda     missing
        bne     @missing
        lda     #<not_read
        ldx     #>not_read
        jmp     error_box
@missing:
        lda     #<not_found
        ldx     #>not_found
        jmp     error_box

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
        lda     read_rq + RQ_ACTUAL
        sta     io_left
        lda     read_rq + RQ_ACTUAL + 1
        sta     io_left + 1
        lda     #0
        sta     io_at
@byte:
        lda     io_left
        ora     io_left + 1
        beq     @end_of_block
        ldx     io_at
        lda     io_buf,x
        jsr     read_char
        inc     io_at
        lda     io_left
        bne     @low
        dec     io_left + 1
@low:
        dec     io_left
        lda     io_failed
        bne     @stop
        jmp     @byte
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
; Takes a character of the file: a line ends at a RETURN and goes into
; its cell.
;
; @param A  the character
; ------------------------------------------------------------------------
read_char:
        cmp     #KEY_RETURN
        beq     @line
        ldx     line_len
        cpx     #31                     ; text's room, less its 0
        bcs     @done
        sta     text,x
        inc     line_len
@done:
        rts
@line:
        lda     line_len
        beq     @done
        ldx     line_len
        lda     #0
        sta     text,x
        sta     line_len
        lda     first_line
        beq     read_line
        lda     #0
        sta     first_line
        jmp     check_magic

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
; Puts a line of the file into its cell: the address (a letter, a row
; number), a space, then what the cell holds. A line that is not so is
; left out.
; ------------------------------------------------------------------------
read_line:
        lda     text
        jsr     upper
        sec
        sbc     #'A'
        cmp     #COLUMNS
        bcs     @done
        sta     want_col

        ; The row's number, 1 to 255.
        ldx     #1
        lda     #0
        sta     want_row
@digit:
        lda     text,x
        sec
        sbc     #'0'
        cmp     #10
        bcs     @space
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
        inx
        bne     @digit
@space:
        lda     text,x
        cmp     #' '
        bne     @done
        lda     want_row
        beq     @done
        dec     want_row

        ; The rest is typed into the cell.
        inx
        ldy     #0
@copy:
        lda     text,x
        sta     edit,y
        beq     @copied
        inx
        iny
        cpy     #EDIT_MAX
        bcc     @copy
        lda     #0
        sta     edit,y
@copied:
        sty     edit_len
        jsr     enter_text
@done:
        rts

; ------------------------------------------------------------------------
; File, Save: writes the sheet to its file, or asks for a name first if
; it has none.
; ------------------------------------------------------------------------
save_file:
        lda     name_length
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
; Writes the sheet to the file named, replacing it ("@0:"); the changes
; are saved once that worked.
; ------------------------------------------------------------------------
write_file:
        ldx     #0
@prefix:
        lda     write_prefix,x
        sta     command,x
        inx
        cpx     #3
        bcc     @prefix
        jsr     put_name
        ldy     #0
@suffix:
        lda     write_suffix,y
        sta     command,x
        inx
        iny
        cpy     #4
        bcc     @suffix
        jsr     open_command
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
; Writes the sheet into the open file: the first line, then a line a
; record, through io_buf.
;
; @return io_failed  1 when writing failed
; ------------------------------------------------------------------------
write_sheet:
        lda     #0
        sta     io_failed
        sta     io_at
        ldx     #0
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
        lda     cells
        sta     at
        lda     cells + 1
        sta     at + 1
@record:
        lda     at
        cmp     cells_end
        bne     @write
        lda     at + 1
        cmp     cells_end + 1
        beq     @flush
@write:
        jsr     write_record
        jsr     next_at
        jmp     @record
@flush:
        jmp     flush

; ------------------------------------------------------------------------
; Writes one record's line: its address, a space, what it holds.
;
; @param at  the record
; ------------------------------------------------------------------------
write_record:
        lda     #0
        sta     text_at
        jsr     at_to_r3
        ldy     #REC_COL
        lda     (r3),y
        pha
        ldy     #REC_ROW
        lda     (r3),y
        tax
        pla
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
        jsr     flush_full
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
        sta     write_rq + RQ_LENGTH
        lda     #0
        sta     write_rq + RQ_LENGTH + 1
        beq     write_out

; ------------------------------------------------------------------------
; Writes all of io_buf (it is full) to the file.
; ------------------------------------------------------------------------
flush_full:
        lda     #<IO_SIZE
        sta     write_rq + RQ_LENGTH
        lda     #>IO_SIZE
        sta     write_rq + RQ_LENGTH + 1
write_out:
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
; Copies the name into command, from X on.
;
; @param X  where in command
; @return X  past the name
; ------------------------------------------------------------------------
put_name:
        ldy     #0
@char:
        cpy     name_length
        beq     @done
        lda     name,y
        sta     command,x
        inx
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Opens the file as command says (its length in X), and asks the drive
; whether it could. The pointer is the hourglass from here on.
;
; @return C  set when it could not (the file is closed again)
; ------------------------------------------------------------------------
open_command:
        stx     open_rq + RQ_LENGTH
        lda     #0
        sta     missing
        lda     #POINTER_BUSY
        jsr     pointer_set
        lda     #0
        sta     open_rq + RQ_LENGTH + 1
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_OK
        bne     @failed
        lda     #DEVICE
        jsr     dos_status
        bcc     @done
        jsr     not_there
        jsr     close_file
@failed:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Tells from the drive's status (r1, dos_status's) whether the file was
; not there: error 62, FILE NOT FOUND (the 1541's manual), into missing.
; ------------------------------------------------------------------------
not_there:
        ldy     #0
        lda     (r1),y
        cmp     #'6'
        bne     @done
        iny
        lda     (r1),y
        cmp     #'2'
        bne     @done
        lda     #1
        sta     missing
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
; Asks for a file name in the file dialog (FILEDLG), the current one put
; in first, with the SEQ files listed.
;
; @param A  the dialog's title, low byte (X high byte)
; @return C  set when it was cancelled
; ------------------------------------------------------------------------
ask_name:
        pha
        ldy     name_length
        lda     #0
        sta     chosen,y
@copy:
        dey
        bmi     @run
        lda     name,y
        sta     chosen,y
        jmp     @copy

@run:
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
        stx     name_length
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
        ldx     #0
@char:
        cpx     name_length
        beq     @end
        lda     name,x
        sta     title + 1,x
        inx
        bne     @char
@end:
        lda     #0
        sta     title + 1,x
        jmp     draw_window
