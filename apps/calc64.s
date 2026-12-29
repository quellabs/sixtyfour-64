; CALC64, the spreadsheet: one window with a sheet of 26 columns by 255
; rows. A view of its own draws the input line (so that its blinking
; cursor redraws only that line); the sheet view draws the column
; letters, then the rows of cells. Two scroll bars (SCROLLBAR) say which
; cells are shown; they move those, not the cell cursor, which comes in
; sight again when it moves. The cursor keys or a click move the
; cell cursor; typing replaces a cell, F1 or a click on the input line
; edits it, RETURN puts it in, RUN/STOP cancels. While typing, LEFT,
; RIGHT, HOME and CLR move in the text, DEL and INST delete before and
; after the cursor; DEL clears the cell when not typing. A cell
; holds a DECIMAL number; a formula, typed with = first; or text:
; anything that does not read as a number, or starts with '.
;
; The cells between the cursor and the anchor are selected, one when they
; are the same, and drawn reversed. A cursor key or a click takes the
; anchor along; a cursor key with C= held, or dragging the mouse, moves
; the cursor alone; typing puts the anchor at the cursor. DEL empties
; what is selected. The Edit menu copies it to the desktop's clipboard
; (docs/plan.md, "The clipboard"): as text for everyone, the cells' values
; with a TAB between cells and a RETURN after each row; then CALC64's own
; part, the block's first and last cell, whether it was cut, and a line a
; cell as in a file. Paste puts CALC64's own part in from the first cell
; selected, the formulas' references moved as far as the block moved (a
; part after a $ stays, as in $A$1; one that ends up off the sheet is
; #REF; after a cut they all stay); another program's text goes in as if
; typed, a line a row and a TAB the next column. What does not fit is
; refused whole. While typing, the three work on the input line: Copy and
; Cut take all of it, Paste puts the clipboard's first line in at the text
; cursor, as far as it fits.
;
; A formula is kept as its text (in capitals, without spaces), with its
; value and how it came out (ok or an error). After a change to a cell
; only the formulas that depend on it are worked out again (recalc_cell);
; all of them after loading, or when too many cells change with it
; (recalc). Both go in passes over the records.
;
; Only filled cells take memory: records sorted by row then column, in
; bands of BAND_ROWS rows, each band a handle of its own that grows GROW
; bytes at a time, marked swappable: with an REU, the bands not in use
; wait there while memory is short, so a sheet may be larger than the
; C64's memory. A band is entered (enter_band) before its records are
; read or changed, which locks it, and left (leave_band) after; entering
; counts, so a band entered twice (a formula's range in its own band) is
; unlocked only when left twice. Nothing stays entered between events.
; The File menu reads and writes the sheet as a SEQ file, one line per
; cell, on the drive chosen in the file dialog (drive 8 at first); FILER
; opens one in it by its first line (document.inc). The window is a
; document window (docwindow.inc): the desktop has the File menu's commands,
; the name, the title and the questions, and CALC64 the file's lines (see
; "The file").

        .include "sixtyfour.inc"
        .include "rect.inc"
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
        .include "scrollbar.inc"
        .include "decimal.inc"
        .include "document.inc"
        .include "clipboard.inc"
        .include "docwindow.inc"

COLUMNS         = 26            ; A to Z
ROWS            = 255           ; 1 to 255
COL_W           = 8             ; a column's characters
HEAD_W          = 4             ; the row numbers' ("255 ")
TOP_ROWS        = 1             ; the sheet's column letters
EDIT_MAX        = 30            ; the characters a cell's text may have
TEXT_MAX        = 40            ; text's room: a line of the file, with 0
MAX_DEPTH       = 5             ; how deep a formula's ( may nest
GROW            = 128           ; a band's room is a multiple of this
BAND_SHIFT      = 2             ; a band holds 1 << BAND_SHIFT rows: small
BAND_ROWS       = 1 << BAND_SHIFT ; enough that a few fit where the C64's
                                ; code leaves room (a wide band of 26
                                ; numbers a row is some 1.2 KiB)
BANDS           = (ROWS + BAND_ROWS - 1) / BAND_ROWS
BAND_DEPTH      = 4             ; bands entered at once, at most
QUEUE           = 33            ; cells changed waiting to be followed, one
                                ; more than recalc_cell does
TAB             = 9             ; parts the cells of a row in the clipboard
OWN_HEAD        = 5             ; the clipboard's own part's head: the
                                ; block's first row and column, its last,
                                ; and 1 when it was cut
SCRATCH         = TEXT_MAX - 7  ; text's last characters, past any
                                ; formula: a reference written anew
        .assert SCRATCH > EDIT_MAX + 2, error, "moved_ref's room"
IO_SIZE         = 256           ; a part of the file: the bytes read at
                                ; once; a part written has at most 255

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
ERR_REF         = 5             ; #REF: a reference that was moved off the
                                ; sheet
STALE           = $80           ; out of date

; The functions, in the order of their names (names).
F_COUNT         = 0             ; (its number and AVG's are the DECIMAL
F_SUM           = 1             ; entries range_value ends them with)
F_MAX           = 2
F_AVG           = 3
F_MIN           = 4
F_REF           = 5             ; a plain reference: as SUM, text an error
        .assert F_COUNT = DEC_ADD && F_AVG = DEC_DIVIDE, error, "range_value's entries"

        .segment "TAG"

        .define APP_NAME "CALC64"
        APPLICATION 1, init, quit, APP_NAME, "DECIMAL", "FILEDLG", "SCROLLBAR"

        .segment "DATA"

            DOCUMENT_WINDOW window, 0, 0, 40, 24, file_list, commands, for_file, changed
file        = window + D_FILE
busy        = window + D_BUSY   ; not 0 while the file is read or written
input:      VIEW   input_class, 1, 1, 38, 1, SF_VISIBLE, 0, EV_MOUSE_DOWN, GF_GROW_HI_X
sheet:      VIEW   sheet_class, 1, 2, 37, 20, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_COMMAND | EV_BROADCAST, GF_GROW_SIZE
rows_bar:   SCROLL_BAR 38, 2, 1, 21, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
cols_bar:   SCROLL_BAR 1, 22, 37, 1, GF_GROW_LO_Y | GF_GROW_HI_Y | GF_GROW_HI_X
decimal_name    = need_1        ; the tag's names
bar_name        = need_3

; A byte of the record at at: the one at Y, or the one after it, or its
; status, kind or row. Keeps X, and Y as its place. (Each BIT skips what
; follows it.)
record_status:  ldy     #F_STATUS
                .byte   $2C
record_kind:    ldy     #REC_KIND
                .byte   $2C
record_row:     ldy     #REC_ROW
                .byte   $24
record_next:    iny
record:         lda     $FFFF,y
                rts
at              = record + 1    ; 2: a cell's record, or where it would go
; emit's: where the next byte goes; while only counting, how many there
; were. take's: where the next byte comes from.
emit_to:        sta     $FFFF
                rts
take_from:      lda     $FFFF
                rts

; draw_sheet_row's: a row to draw again; its first column stays 0.
part_r:         .res    RECT_SIZE

        .segment "RODATA"

for_file:                       ; the document window's (DE_)
        .word   read_sheet, write_sheet, part_done, empty_sheet
sheet_class:
        .word   sheet_draw, sheet_handle_event, sheet_set_state
        .word   sheet_bounds, view_valid, view_shutdown
input_class:
        .word   input_draw, input_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

views:      .word cols_bar, rows_bar, input, sheet ; the window's, the last first
VIEWS       = * - views

file_list:  .byte 2
            .word file_menu, edit_menu
file_menu:  .word file_title
            .byte 6
            ITEM  CM_NEW, 'n', new_text
            ITEM  CM_OPEN, 'o', open_text
            ITEM  CM_SAVE, 's', save_text
            ITEM  CM_SAVE_AS, 0, save_as_text
            SEPARATOR
            ITEM  CM_DOC_QUIT, 0, quit_text
edit_menu:  .word edit_title
            .byte COMMANDS_EDIT
            ITEM  CM_CUT, 'x', cut_text
            ITEM  CM_COPY, 'c', copy_text
            ITEM  CM_PASTE, 'v', paste_text
COMMANDS_EDIT = 3
        .assert CM_COPY = CM_CUT + 1 && CM_PASTE = CM_CUT + 2, error, "edit_command's order"

file_title:     .byte "File", 0
new_text:       .byte "New", 0
open_text:      .byte "Open...", 0
save_text:      .byte "Save", 0
save_as_text:   .byte "Save as...", 0
quit_text:      .byte "Quit Calc64", 0
edit_title:     .byte "Edit", 0
cut_text:       .byte "Cut", 0
copy_text:      .byte "Copy", 0
paste_text:     .byte "Paste", 0
not_sheet:      .byte "That is not a Calc64 sheet.", 0
no_room:        .byte "There is not enough memory.", 0
not_all:        .byte "There is not enough memory", KEY_RETURN
                .byte "for the whole sheet.", 0
not_formula:    .byte "That is not a formula.", 0
no_fit:         .byte "It does not fit on the sheet here.", 0
too_long:       .byte "A cell takes 30 characters at most.", 0
        .assert EDIT_MAX = 30, error, "too_long's text"
app_name:       .byte APP_NAME, 0
names:          .byte "COUNT(SUM(MAX(AVG(MIN(", 0
errors:         .byte "#DIV/0", 0, "#OVER", 0, "#VALUE", 0, "#CYCLE", 0
ref_text:       .byte "#REF", 0
error_at:       .byte 0, 7, 13, 20, ref_text - errors
        .define MAGIC .concat(DOC_MARK, "CALC64 1")
magic:          .byte MAGIC, 0
MAGIC_LEN       = .strlen(MAGIC)

        .segment "BSS"

; Cells, as pairs: the row, then the column. copy_pair copies one to
; another, by their places from vars; those together are cleared or kept as
; one (empty_sheet, keep_drawn).
vars:
cur_row:    .res 2              ; the cell cursor, from 0
cur_col     = cur_row + 1
anc_row:    .res 2              ; the anchor: the cells from it to the
anc_col     = anc_row + 1       ; cursor are selected
top_row:    .res 2              ; the first row and column shown
left_col    = top_row + 1
sel_lo:     .res 4              ; what is selected (select_box): its first
sel_hi      = sel_lo + 2        ; row and column, and its last
editing:    .res 1              ; 1 while the input line is typed into
changed:    .res 1              ; 1 when there are changes not saved
EMPTIED     = * - vars
drawn_top:  .res 2              ; top_row and left_col as last drawn,
drawn_lo:   .res 4              ; and what was selected then (as sel_lo)
drawn_hi    = drawn_lo + 2
DRAWN       = * - drawn_top
; want_row to data_len are a new record's first REC_DATA bytes.
want_row:   .res REC_DATA       ; the cell asked for
want_col    = want_row + REC_COL
kind        = want_row + REC_KIND ; set_cell's: the new contents
data_len    = want_row + REC_LEN
home:       .res 2              ; evaluate's: want_row and want_col, kept
lo_row:     .res 4              ; a range's first row and column
lo_col      = lo_row + 1
hi_row      = lo_row + 2        ; and its last
hi_col      = hi_row + 1
out_row:    .res 2              ; copy's: the cell its text is at
out_col     = out_row + 1

owner:      .res 1              ; init's: the owner the system gave
commands:   .res 32             ; the window's command set

; The sheet's bands.
cells:      .res 2              ; where the entered band's records are
cells_end:  .res 2              ; past the last record
band_lo:    .res BANDS          ; each band's handle (high byte 0: none),
band_hi:    .res BANDS
len_lo:     .res BANDS          ; its records' length: the handle has room
len_hi:     .res BANDS          ; for that, rounded up to GROW; bit 7: the
                                ; band may hold formulas out of date
cur_band:   .res 1              ; the band entered last
nest:       .res 1              ; how many are entered
entered:    .res BAND_DEPTH + 1 ; and which, from entered + 1 on
saved_nest: .res 1              ; evaluate's nest, for fail
which:      .res 1              ; the band a walk over all is at (fill's: the
                                ; one the next part written starts in)
place:      .res 2              ; at's place, from cells on (keep_at)
scan_row:   .res 1              ; scan's: the first row of its band
box_lor:    .res BANDS          ; each band's box: the cells its formulas'
box_loc:    .res BANDS          ; ranges reach, all in one (empty: the
box_hir:    .res BANDS          ; first row past the last); grown as
box_hic:    .res BANDS          ; formulas come, made anew by recalc
collect:    .res 1              ; not 0: evaluate reads no cells, it only
                                ; takes the ranges (refs_of_text)
box_lo:     .res 2              ; refs_of_text's: its ranges, all in one
box_hi:     .res 2
probe_row:  .res 2              ; recalc_cell's: hit is set when a range
probe_col   = probe_row + 1     ; holds this cell
hit:        .res 1
queue_len:  .res 1              ; recalc_cell's (queue_row)
queue_at:   .res 1
still:      .res 1              ; pass's: formulas still out of date in
                                ; the band
vis_rows:   .res 2              ; how many are shown
vis_cols    = vis_rows + 1
width:      .res 1              ; the view's

; Typing into a cell.
edited:     .res 1              ; 1 once its text was changed since
whole:      .res 1              ; 1 when the cells shown may have changed
sides:      .res 1              ; refresh's: not 0 when the columns
                                ; selected changed
show_row:   .res 1              ; and the row it is at,
rows_left:  .res 1              ; with the rows still to look at
extend:     .res 1              ; key's: not 0 when C= is held
outside:    .res 1              ; mouse_cell's: not 0 when the mouse is not
                                ; over a cell shown
clip_r:     .res RECT_SIZE      ; sheet_draw's: the part drawn
edit_len:   .res 1
edit_pos:   .res 1              ; the text cursor, 0 to edit_len
edit_first: .res 1              ; the first character shown

; Finding and changing cells.
data_at:    .res 2              ; set_cell's: its bytes, less REC_DATA
number:     .res DEC_SIZE       ; a number read
size:       .res 1              ; a record's bytes

; Drawing.
row:        .res 1              ; the row of the view being drawn
col:        .res 1              ; the column, from the first shown
look:       .res 1              ; the cell's REVERSED bit
limit:      .res 1              ; cell_text's: the most characters
; A formula's record data while it is entered: its value and status,
; then its text, which is in text.
formula:    .res DEC_SIZE + 1
text:       .res TEXT_MAX       ; a cell's, a formula's or a line's text
text_at:    .res 1

; Working a formula out (evaluate).
dec_base:   .res 2              ; DECIMAL's entries
saved_sp:   .res 1              ; the 6510's stack, for fail
pos:        .res 1              ; where in text
depth:      .res 1              ; the ( open
status:     .res 1              ; 0, or the first error
blocked:    .res 1              ; not 0 when a cell needed is out of date
func:       .res 1              ; the function (F_), or F_REF
counted:    .res 2              ; the numbers in a range: 255 times the high
                                ; byte and the low one
vsp:        .res 1              ; the values' stack: its bytes
vstack:     .res (2 * MAX_DEPTH + 6) * DEC_SIZE ; (3 for a count)
mode:       .res 1              ; pass's
progress:   .res 1              ; not 0 when a pass worked one out

; The clipboard.
cut:        .res 1              ; 1 while cells are cut, not copied
counting:   .res 1              ; bit 7: emit only counts
text_len:   .res 4              ; the clipboard's text's bytes,
own_len     = text_len + 2      ; and its own part's
from_at:    .res 2              ; paste's: where the text is
to_come:    .res 2              ; take's: the bytes still to come
ours:       .res 1              ; not 0 when CALC64's own part is pasted
putting:    .res 1              ; 0 while what is pasted is checked, 1
                                ; while it is put in
why:        .res 2              ; why it is refused, or a file not read: a
                                ; text (high byte 0: it is not)
head:       .res OWN_HEAD       ; the own part's head
shifting:   .res 1              ; not 0 while a formula's references are
                                ; moved (move_refs)
fixed:      .res 2              ; reference's: not 0 when the row, the
                                ; column has a $ before it
bad:        .res 1              ; not 0 when a corner of a range is #REF
flen:       .res 1              ; move_refs': the formula's length,
copied:     .res 1              ; its characters written anew so far,
ref_end:    .res 1              ; and where the reference being moved ends
upto:       .res 1              ; copy_to's

; The file.
io_buf:     .res IO_SIZE        ; a part of it
queue_row   = io_buf            ; while no file is read or written:
queue_col   = io_buf + QUEUE    ; recalc_cell's cells changed, to follow
        .assert 2 * QUEUE <= IO_SIZE, error, "recalc_cell's queue"
io_at:      .res 1              ; the bytes in io_buf, or the next one
first_line: .res 1              ; 1 until its first line says it is a
                                ; sheet: the sheet there stays till then
line_len:   .res 1              ; the characters in line

; Over the code of init, which is done once; none is read before it is
; written.
line        = init              ; the characters of a line of the file read
                                ; so far: a line may go on in the next part,
                                ; and the sheet be drawn before it comes
                                ; (which takes text)
edit        = line + TEXT_MAX - 1 ; EDIT_MAX + 2: the text typed, ending in 0;
                                ; a ' put first (needs_quote) may make it 1
                                ; longer
delta       = edit + EDIT_MAX + 2 ; 2, 2: how far the block pasted moved: rows,
delta_hi    = delta + 2         ; columns, as 16 bits each
OVER_INIT   = delta + 4

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts CALC64: points the JMPs at DECIMAL's entries (the system loaded it
; for the tag), empties the sheet and opens the window, with the document
; it is started with.
;
; @param A  its owner
; @param X  the drive of a document, its name in doc_name; 0: none
; ------------------------------------------------------------------------
init:
        sta     owner
        stx     window + D_DRIVE
        lda     #<decimal_name
        ldx     #>decimal_name
        jsr     lib_find
        sta     dec_base
        stx     dec_base + 1
        lda     #<io_buf
        sta     file + RQ_DATA
        lda     #>io_buf
        sta     file + RQ_DATA + 1
        jsr     empty_sheet
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        lda     #<bar_name
        ldx     #>bar_name
        jsr     widget_find
        WIDGET_CLASS rows_bar + V_CLASS, SCROLLBAR_CLASS
        sta     cols_bar + V_CLASS + 1
        lda     rows_bar + V_CLASS
        sta     cols_bar + V_CLASS
        ldx     #VIEWS - 2
@view:
        lda     views,x
        sta     target
        lda     views + 1,x
        sta     target + 1
        txa
        pha
        jsr     insert
        pla
        tax
        dex
        dex
        bpl     @view
        jsr     show_place
        lda     #0
        jsr     select_next
        ldy     owner
        jmp     doc_open
        .assert * >= OVER_INIT, error, "init is too short for the variables over it"

; ------------------------------------------------------------------------
; Empties the sheet: no cells, cursor on A1, nothing typed or changed.
; ------------------------------------------------------------------------
empty_sheet:
        lda     #BANDS - 1              ; every band's handle given back
        sta     cur_band
@band:
        jsr     band_handle
        beq     @none
        jsr     mem_dispose_handle
@none:
        ldx     cur_band
        lda     #0
        sta     band_hi,x
        sta     len_lo,x
        sta     len_hi,x
        dec     cur_band
        bpl     @band
        ldx     #EMPTIED - 1
@clear:
        sta     vars,x
        dex
        bpl     @clear
        stx     whole                   ; (not 0)
        ; fall through

; ------------------------------------------------------------------------
; Makes every band's box empty.
; ------------------------------------------------------------------------
empty_boxes:
        ldx     #BANDS - 1
@band:
        lda     #$FF
        sta     box_lor,x
        sta     box_loc,x
        lda     #0
        sta     box_hir,x
        sta     box_hic,x
        dex
        bpl     @band
        rts

; ------------------------------------------------------------------------
; Ends CALC64: stops the input line's cursor; the system takes its window
; and memory.
; ------------------------------------------------------------------------
quit:
stop_cursor:                            ; if it still blinks
        lda     #<cursor_stop
        ldx     #>cursor_stop
on_input:                               ; A/X on the input line's view
        pha
        lda     #<input
        sta     target
        lda     #>input
        sta     target + 1
        pla
        jmp     target_call

; ------------------------------------------------------------------------
; Draws the window again: its title, and the sheet; what is drawn is
; kept (refresh draws less when only the cursor moved).
; ------------------------------------------------------------------------
draw_window:
        lda     #0
        sta     whole
        jsr     show_place
        jsr     keep_drawn
        lda     #<window
        ldx     #>window
        jmp     draw_view_of

; ------------------------------------------------------------------------
; The sheet's size changes, and with it how far the bars go.
; ------------------------------------------------------------------------
sheet_bounds:
        jsr     view_change_bounds
        ; fall through

; ------------------------------------------------------------------------
; Measures the sheet and sets the scroll bars: the first row and column
; shown, of those there are less those shown, which is also the page. The
; last row or column is not shown before the edge: top_row is made less
; when it has to be. The bars are drawn with the window.
; ------------------------------------------------------------------------
show_place:
        jsr     measure
        ldx     #1                      ; the columns, then the rows
        ldy     #cols_bar - rows_bar
@axis:
        lda     past,x
        sec
        sbc     vis_rows,x
        sta     rows_bar + SB_MAX,y     ; (the high bytes stay 0)
        cmp     top_row,x
        bcs     @place
        sta     top_row,x
@place:
        lda     top_row,x
        sta     rows_bar + SB_VALUE,y
        lda     vis_rows,x
        sta     rows_bar + SB_PAGE,y
        ldy     #0
        dex
        bpl     @axis
        rts

; ========================================================================
; The sheet view: drawing.
; ========================================================================

; ------------------------------------------------------------------------
; Works out how many rows and columns of cells the sheet's view shows, and
; what is selected. The view's own size is read, whichever view self is:
; the input line, one cell wider, measures with it, and a drag goes on
; measured after the input line was drawn.
; ------------------------------------------------------------------------
measure:
        jsr     select_box
        lda     sheet + V_W
        sta     width
        lda     sheet + V_H
        sec
        sbc     #TOP_ROWS
        bcs     @rows
        lda     #0                      ; a window too low for the letters
@rows:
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
        lda     #<clip_r                ; only what is being drawn: the
        sta     r0                      ; rows' bands entered no more than
        lda     #>clip_r                ; needed
        sta     r0 + 1
        jsr     clip_of
        lda     clip_r + RECT_AY        ; the letters' row in it
        bne     @rows
        jsr     draw_letters
@rows:
        lda     #0
        sta     row
@row:
        lda     row
        cmp     vis_rows
        bcs     @done
        adc     #1                      ; its row in the view (C clear)
        cmp     clip_r + RECT_AY
        bcc     @next
        cmp     clip_r + RECT_BY
        bcs     @done                   ; past the part drawn
        jsr     draw_row
@next:
        inc     row
        bne     @row                    ; row < vis_rows: never 0
@done:
        rts

; ------------------------------------------------------------------------
; The input line's view: drawn as the sheet is measured.
; ------------------------------------------------------------------------
input_draw:
        jsr     measure
        inc     width                   ; over the scroll bar too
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

        ; The text cursor, reversed in the blink's shown half; where it
        ; is, told in the other half too (the blink reverses that cell).
        lda     editing
        beq     @write
        lda     sheet + V_STATE
        and     #SF_FOCUSED
        beq     @write
        ldx     col
        lda     #0                      ; the line's one row
        jsr     cursor_at               ; keeps X
        lda     cursor_on
        beq     @write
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
        jsr     no_text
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
        beq     write_line              ; always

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
; Draws one row: its number, then each cell shown, its band entered
; meanwhile; its records are worked through in order.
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
        jsr     enter_wanted
        lda     #0
        sta     col
@cell:
        lda     col
        cmp     vis_cols
        bcs     @left
        adc     left_col
        cmp     #COLUMNS
        bcs     @left
        sta     want_col
        jsr     draw_cell
        inc     col
        bne     @cell
@left:
        jsr     leave_band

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
        jsr     no_text
        ldx     want_row
        jsr     put_row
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
; to the column; reversed when it is selected. at is the first record at
; or after it, and moves past it.
;
; @param want_row, want_col  the cell
; @param col                 its column, from the first shown
; ------------------------------------------------------------------------
draw_cell:
        lda     #0
        sta     look
        ldx     #1                      ; the column, then the row: within
@within:                                ; what is selected?
        lda     want_row,x
        cmp     sel_lo,x
        bcc     @look
        lda     sel_hi,x
        cmp     want_row,x
        bcc     @look
        dex
        bpl     @within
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
        jsr     no_text
        lda     #COL_W - 1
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
; Gives a cell's colour: a selected one's is light blue while the sheet
; does not have the focus.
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
; Puts the text a cell shows into text: a formula shows its value or its
; error.
;
; @param at  its record
; @param A   the most characters of a text, and a number's width: the
;            column's less one, or EDIT_MAX for all of it
; @return kind  its kind
; ------------------------------------------------------------------------
cell_text:
        sta     limit
        jsr     record_kind
        sta     kind
        cmp     #KIND_NUMBER
        bcc     @text
        beq     @number
        jsr     record_status
        bne     @error
@number:
        lda     limit
        bne     number_text             ; always

@error:                                 ; out of date shows as #CYCLE
        cmp     #ERR_REF + 1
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
        jsr     record_next             ; REC_LEN
        cmp     limit
        bcc     @length
        lda     limit
@length:
        tax
        ldy     #REC_DATA
        ; fall through

; ------------------------------------------------------------------------
; Puts characters of at's text into text.
;
; @param X   how many
; @param Y   the first
; ------------------------------------------------------------------------
put_chars:
@char:
        dex
        bmi     @done
        jsr     record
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
        ldy     #DEC_TO_TEXT
        jsr     dec_entry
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
        jsr     record_kind
        cmp     #KIND_NUMBER
        bne     @text
        lda     #EDIT_MAX
        bne     number_text             ; always

@text:
        tax
        jsr     record_next             ; REC_LEN
        cpx     #KIND_FORMULA
        bne     @plain
        sbc     #F_TEXT - REC_DATA      ; C set by cpx
        tax
        ldy     #F_TEXT
        bne     put_chars               ; always
@plain:
        sta     size
        jsr     needs_quote
        bcc     @chars
        lda     #$27                    ; '
        jsr     put_char
@chars:
        ldx     size
        ldy     #REC_DATA
        bne     put_chars               ; always

; ------------------------------------------------------------------------
; Tells whether at's text needs a ' before it to stay text when typed
; again: when it is empty, starts with ' or =, or reads as a number.
;
; @param size  its length
; @return C    set when it does
; ------------------------------------------------------------------------
needs_quote:
        ldx     size
        beq     @yes
        ldy     #REC_DATA
        jsr     record
        cmp     #$27
        beq     @yes
        cmp     #'='
        beq     @yes

        ; Copied into edit, as the number reader wants it ending in 0.
        ldx     #0
@copy:
        jsr     record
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
; Empties text.
;
; @return A  0
; ------------------------------------------------------------------------
no_text:
        lda     #0
        sta     text_at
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
put_row:                                ; a row, X from 0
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
        ; fall through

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
; When the focus changes: what is selected is drawn again (its colour),
; the text cursor's blinking starts or stops, and the Edit menu's
; commands are set.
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
        jsr     set_commands
        lda     #$FF                    ; no column: all that is selected
        sta     drawn_hi + 1            ; counts as changed
        jmp     refresh
@done:
        rts

; ========================================================================
; The sheet view: the keys and the mouse.
; ========================================================================

; ------------------------------------------------------------------------
; The sheet's events: a click, a key, or one of the Edit menu's commands.
; None is taken while the file is read or written, but for those of the
; scroll bars.
; ------------------------------------------------------------------------
sheet_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        beq     bar_moved
        lda     busy                    ; the file is read or written: the
        bne     @done                   ; sheet stays as it is
        jsr     measure
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     click
        cmp     #EV_KEY_DOWN
        bne     @command
        jmp     key
@command:
        cmp     #EV_COMMAND
        bne     @done
        jmp     edit_command
@done:
        rts

; ------------------------------------------------------------------------
; A broadcast. A scroll bar moved (the window has only these two): shows
; the cells from where they are, also while the file is read or written.
; ------------------------------------------------------------------------
bar_moved:
        lda     event + EVENT_COMMAND
        cmp     #CM_SCROLLBAR_CHANGED
        bne     @done
        lda     rows_bar + SB_VALUE
        sta     top_row
        lda     cols_bar + SB_VALUE
        sta     left_col
        jmp     refresh
@done:
        rts

; ------------------------------------------------------------------------
; A click on a cell: what is typed goes in, and the cursor and the anchor
; go there. While the button is held the cursor follows the mouse, so the
; cells from the one clicked are selected; past an edge the sheet scrolls.
; Of moves waiting in a row only the last counts.
; ------------------------------------------------------------------------
click:
        jsr     mouse_cell
        lda     outside
        bne     event_taken

        ; The cell clicked, kept: commit asks for the cursor's own. The
        ; cursor stays when what is typed did not go in.
        lda     want_col
        pha
        lda     want_row
        pha
        jsr     commit
        pla
        tax
        pla
        ldy     editing
        bne     show_taken
        stx     cur_row
        sta     cur_col
        jsr     anchor_here
        jsr     refresh
@drag:
        jsr     get_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_UP
        beq     event_taken
        and     #EV_MOUSE_MOVE | EV_MOUSE_AUTO
        beq     @drag
        jsr     queue_peek
        bcs     @last
        and     #EV_MOUSE_MOVE | EV_MOUSE_AUTO
        bne     @drag
@last:
        jsr     mouse_cell
        lda     want_row
        cmp     cur_row
        bne     @moved
        lda     want_col
        cmp     cur_col
        beq     @drag
@moved:
        ldy     #want_row - vars
        ldx     #cur_row - vars
        jsr     copy_pair
        jsr     into_sight
        jsr     refresh
        jmp     @drag
show_taken:                             ; key's too
        jsr     refresh
event_taken:
        jmp     clear_event

; ------------------------------------------------------------------------
; Gives the cell the mouse is over. Past an edge of the cells shown it is
; the cell one further that way, within the sheet, so that dragging there
; scrolls.
;
; @return want_row, want_col  the cell
; @return outside             not 0 when the mouse is not over a cell shown
; ------------------------------------------------------------------------
mouse_cell:
        jsr     mouse_rel
        lda     #0
        sta     outside
        tax                             ; the row
        lda     rel_y
        sec
        sbc     #TOP_ROWS
        jsr     @axis
        lda     rel_x                   ; the column: 8 characters each
        sec
        sbc     #HEAD_W
        bmi     @column
        lsr
        lsr
        lsr
        .assert COL_W = 8, error, "mouse_cell's columns"
@column:
        ldx     #1
        ; fall through

        ; A: how many cells from the first shown, below 0 when before it.
@axis:
        cmp     #$80
        bcc     @forth
        inc     outside
        lda     top_row,x
        beq     @set                    ; the first: none before it
        sbc     #1                      ; C set
        bcs     @set                    ; always
@forth:
        cmp     vis_rows,x
        bcc     @shown
        inc     outside
        lda     vis_rows,x              ; one past the last shown
@shown:
        clc
        adc     top_row,x
        bcs     @last
        cmp     last,x
        bcc     @set
@last:
        lda     last,x
@set:
        sta     want_row,x
        rts

; ------------------------------------------------------------------------
; A key: while typing first those edit_key takes, then those in
; key_codes, or a character typed. The first MOVES of key_routines put in
; what is typed first, and take the anchor along. With C= held the cursor
; keys (the first ARROWS) move the cursor alone, which selects; the other
; keys are the menus' then.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        sta     extend
        lda     event + EVENT_CODE
        ldx     extend
        bne     @keys
        ldx     editing
        beq     @keys
        jsr     edit_key
        bcs     show_taken
@keys:
        ldx     #KEYS - 1
@find:
        cmp     key_codes,x
        beq     @routine
        dex
        bpl     @find

        ; A character to type.
        ldx     extend
        bne     @done
        cmp     #' '
        bcc     @done
        cmp     #$7F
        bcs     @done
        jsr     type_char
        jmp     show_taken

@routine:
        ldy     extend
        beq     @may
        cpx     #ARROWS
        bcs     @done
@may:
        jsr     @call
        jmp     show_taken

        ; The routine's address is pushed, for rts to go to; a move only
        ; once what is typed went in, and before it anchor_here's, to go
        ; to after it, unless C= is held.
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
        lda     extend
        bne     @go
        lda     #>(anchor_here - 1)
        pha
        lda     #<(anchor_here - 1)
        pha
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
; Puts the anchor at the cursor: its cell alone is selected.
; ------------------------------------------------------------------------
anchor_here:
        ldy     #cur_row - vars
        ldx     #anc_row - vars
        bne     copy_pair               ; always

; ------------------------------------------------------------------------
; Asks for the cursor's cell, or (to_want) the one at vars + Y; or copies
; the pair at vars + Y to vars + X (copy_pair). Keeps C and Y.
; ------------------------------------------------------------------------
want_cursor:
        ldy     #cur_row - vars
to_want:
        ldx     #want_row - vars
copy_pair:
        lda     vars,y
        sta     vars,x
        lda     vars + 1,y
        sta     vars + 1,x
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
; DEL when not typing: empties what is selected. One cell's formulas are
; followed from it; after more, all are worked out.
; ------------------------------------------------------------------------
key_delete:
        lda     cur_row
        cmp     anc_row
        bne     clear_selected
        lda     cur_col
        cmp     anc_col
        bne     clear_selected
        jsr     want_cursor
        jsr     clear_cell
        jmp     recalc_cell

; ------------------------------------------------------------------------
; Empties the cells selected, and works all the formulas out again.
; ------------------------------------------------------------------------
clear_selected:
        lda     #<clear_at
        ldx     #>clear_at
        jsr     each_selected
        jsr     sheet_changed
        jmp     recalc

; ------------------------------------------------------------------------
; scan's, for clear_selected: removes the record at at. The next one is
; at at then, so it goes on from there, not through scan's next_at.
; ------------------------------------------------------------------------
clear_at:
        jsr     remove_record
        pla
        pla
        jmp     scan_cell

; ------------------------------------------------------------------------
; F1: typing starts with what the cell holds, the text cursor at its end.
; ------------------------------------------------------------------------
key_edit:
        lda     editing
        bne     @done
        jsr     no_text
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
        pha
        ldx     #0
        stx     edit_len
        stx     edit_pos
        jsr     start_edit
        pla
        bne     insert_char             ; always

; ------------------------------------------------------------------------
; Starts typing, the text from its first character shown; the cursor's
; cell alone is selected.
; ------------------------------------------------------------------------
start_edit:
        jsr     anchor_here
        ldx     #0
        stx     edit_first
        stx     edited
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
        lda     #1
        sta     edited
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
        lda     #1
        sta     edited
@full:
        rts

; ------------------------------------------------------------------------
; Puts what is typed into the cursor's cell, if anything is being typed
; and its text was changed (else the cell stays as it is), and works the
; formulas out again. A formula that does not read is refused: it says
; so, and the typing goes on.
;
; @return editing  not 0 when it was refused
; ------------------------------------------------------------------------
commit:
        lda     editing
        beq     @done
        lda     edited
        bne     @changed
        sta     editing                 ; nothing changed: nothing put in
@done:
        rts
@changed:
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
        jsr     enter_text
        bcc     put_in
memory_box:                             ; the cell as it was
        lda     #<no_room
        ldx     #>no_room
        jmp     error_box
put_in:
        lda     #0
        sta     editing
        jmp     recalc_cell

; ------------------------------------------------------------------------
; Puts what the cursor's cell holds into text, as it would be typed.
; ------------------------------------------------------------------------
cursor_contents:
        jsr     want_cursor
        jsr     enter_wanted
        bne     @left
        jsr     put_contents
@left:
        jmp     leave_band

; ------------------------------------------------------------------------
; Starts the input line's blinking cursor while typing with the focus
; (shown at once, so steady while keys come), else stops it; then draws
; the window again.
; ------------------------------------------------------------------------
refresh:
        lda     sheet + V_STATE
        and     #SF_FOCUSED
        beq     @stop
        lda     editing
        beq     @stop
        lda     #<cursor_start
        ldx     #>cursor_start
        jsr     on_input
        jmp     @blinks
@stop:
        jsr     stop_cursor
@blinks:

        ; All of it when cells may have changed or it scrolled; else the
        ; input line, and the rows shown where what is selected changed:
        ; those selected before or now but not both, and those selected
        ; both times when its columns are others.
        lda     whole
        bne     @all
        ldx     #1
@same:
        lda     top_row,x
        cmp     drawn_top,x
        bne     @all
        dex
        bpl     @same
        bmi     @rows                   ; always
@all:
        jmp     draw_window
@rows:
        jsr     select_box
        ldx     #0
        lda     drawn_lo + 1
        cmp     sel_lo + 1
        bne     @others
        lda     drawn_hi + 1
        cmp     sel_hi + 1
        beq     @sides
@others:
        inx
@sides:
        stx     sides
        lda     vis_rows
        beq     @shown                  ; a window too low for a row
        sta     rows_left
        lda     top_row
        sta     show_row
@row:
        ldy     #0                      ; 1: it was selected, 2: it is now
        lda     show_row
        cmp     drawn_lo
        bcc     @now
        lda     drawn_hi
        cmp     show_row
        bcc     @now
        iny
@now:
        lda     show_row
        cmp     sel_lo
        bcc     @which
        lda     sel_hi
        cmp     show_row
        bcc     @which
        iny
        iny
@which:
        tya
        beq     @next
        cmp     #3
        bne     @draw
        lda     sides
        beq     @next
@draw:
        lda     show_row
        jsr     draw_sheet_row
@next:
        inc     show_row
        beq     @shown                  ; past the last row there can be
        dec     rows_left
        bne     @row
@shown:
        jsr     keep_drawn
        lda     #<input
        ldx     #>input
        jmp     draw_view_of

; ------------------------------------------------------------------------
; Keeps what is shown and selected as it is drawn now, for refresh.
; ------------------------------------------------------------------------
keep_drawn:
        .assert sel_lo = top_row + 2 && drawn_lo = drawn_top + 2, error, "keep_drawn's copy"
        ldx     #DRAWN - 1
@copy:
        lda     top_row,x
        sta     drawn_top,x
        dex
        bpl     @copy
        rts

; ------------------------------------------------------------------------
; Works out what is selected: sel_lo to sel_hi, the cells between the
; cursor and the anchor.
; ------------------------------------------------------------------------
select_box:
        ldx     #1
@axis:
        lda     cur_row,x
        sta     sel_lo,x
        sta     sel_hi,x
        lda     anc_row,x
        cmp     cur_row,x
        bcc     @first
        sta     sel_hi,x
        bcs     @next                   ; always
@first:
        sta     sel_lo,x
@next:
        dex
        bpl     @axis
        rts

; ------------------------------------------------------------------------
; Draws a row of the sheet again, all its width.
;
; @param A  the row, from 0 (top_row or after)
; ------------------------------------------------------------------------
draw_sheet_row:
        sec
        sbc     top_row
        bcc     @done                   ; above the view
        adc     #0                      ; C set: + 1, past the letters
        sta     part_r + RECT_AY
        adc     #1                      ; C clear: the row after
        sta     part_r + RECT_BY
        lda     width                   ; the view's (signed: not past 127
        sta     part_r + RECT_BX        ; on the screen)
        lda     #<part_r
        sta     r0
        lda     #>part_r
        sta     r0 + 1
        lda     #<sheet
        sta     target
        lda     #>sheet
        sta     target + 1
        lda     #<draw_part
        ldx     #>draw_part
        jmp     target_call
@done:
        rts

; ------------------------------------------------------------------------
; The input line's events: a click starts typing what the cursor's cell
; holds, as F1 does, and puts the text cursor at the character clicked,
; or at the end when past it.
; ------------------------------------------------------------------------
input_event:
        lda     event + EVENT_TYPE      ; not selectable: no view_handle_event
        cmp     #EV_MOUSE_DOWN
        bne     @done
        lda     busy                    ; nothing is typed while the file is
        bne     @done                   ; read or written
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
        jmp     show_taken
@done:
        rts

        .segment "RODATA"

key_codes:
        .byte   KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_HOME, KEY_RETURN
MOVES = * - key_codes
ARROWS = 4                              ; the cursor keys come first
        .byte   KEY_STOP, KEY_DELETE, KEY_F1
KEYS = * - key_codes
key_routines:                           ; less 1, for rts
        .word   move_up - 1, move_down - 1, move_left - 1, move_right - 1
        .word   move_home - 1, move_down - 1
        .word   key_stop - 1, key_delete - 1, key_edit - 1
last:   .byte   ROWS - 1, COLUMNS - 1   ; the cursor's last row and column
past:   .byte   ROWS, COLUMNS           ; and the ones after

        .segment "CODE"

; ========================================================================
; Cells: reading what is typed, finding and changing records.
; ========================================================================

; ------------------------------------------------------------------------
; Puts a text into a cell, as typed: empty clears it, a leading ' makes
; the rest text, = a formula (text when it does not read as one), a full
; number is a number, anything else is text.
;
; @param edit, edit_len       the text
; @param want_row, want_col   the cell
; ------------------------------------------------------------------------
enter_text:
        ldx     edit_len
        beq     clear_cell
        stx     data_len
        lda     #0
        sta     edit,x
        lda     edit
        cmp     #$27
        beq     @quoted
        cmp     #'='
        bne     @number
        jsr     read_formula
        bcs     @text
        lda     #STALE                  ; worked out by recalc
        sta     formula + DEC_SIZE
        lda     text_at
        adc     #F_TEXT - REC_DATA      ; C clear
        sta     data_len
        lda     #<(formula - REC_DATA)
        ldx     #>(formula - REC_DATA)
        ldy     #KIND_FORMULA
        bne     set_cell                ; always

@number:
        jsr     reads_as_number
        bcc     @text
        lda     #DEC_SIZE
        sta     data_len
        lda     #<(number - REC_DATA)
        ldx     #>(number - REC_DATA)
        ldy     #KIND_NUMBER
        bne     set_cell                ; always

@quoted:                                ; the text after the '
        dec     data_len
        lda     #<(edit + 1 - REC_DATA)
        ldx     #>(edit + 1 - REC_DATA)
        bne     @as_text                ; always: not in page 0
@text:
        lda     #<(edit - REC_DATA)
        ldx     #>(edit - REC_DATA)
@as_text:
        ldy     #KIND_TEXT
        .byte   $2C                     ; bit abs: skips the ldy

; ------------------------------------------------------------------------
; Clears a cell (as set_cell with kind 0).
; ------------------------------------------------------------------------
clear_cell:
        ldy     #0
        ; fall through

; ------------------------------------------------------------------------
; Sets a cell, replacing or removing its record, and marks the sheet
; changed. Without memory for it the cell stays as it was.
;
; @param want_row, want_col  the cell
; @param Y                   the new kind, or 0 to clear it
; @param A/X, data_len       what it holds: the bytes (less REC_DATA),
;                            their number
; @return C                  set when there was no memory for it
; ------------------------------------------------------------------------
set_cell:
        sta     data_at
        stx     data_at + 1
        sty     kind
        jsr     enter_wanted
        bne     @new
        lda     kind
        beq     @remove
        ldy     #REC_LEN                ; room for what the new record is
        jsr     record                  ; longer first
        sta     size
        lda     data_len
        sec
        sbc     size
        bcc     @remove
        beq     @remove
        sta     size
        jsr     make_room
        bcs     @full
@remove:
        jsr     remove_record
@new:
        lda     kind
        beq     @left
        jsr     insert_record
        bcs     @full
        lda     kind                    ; a formula (out of date): its
        cmp     #KIND_FORMULA           ; band's box takes its ranges (read
        bne     @left                   ; by read_formula)
        ldx     cur_band
        jsr     grow_box
        bne     @left                   ; always
@full:
        jsr     leave_band
        sec
        rts
@left:
        jsr     leave_band
        clc
sheet_changed:                          ; keeps C
        lda     #1
        sta     changed
        sta     whole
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
        beq     @all                    ; C set
@no:
        clc
@all:
        rts

; ------------------------------------------------------------------------
; Removes the record at at: the records after it move down over it.
; ------------------------------------------------------------------------
remove_record:
        jsr     record_size
        sta     size
        ldx     cur_band
        lda     len_lo,x
        sec
        sbc     size
        sta     len_lo,x
        bcs     @length
        dec     len_hi,x
@length:
        jsr     find_end
        jsr     at_to_r3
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
; @param data_at, data_len         what it holds (data_at less REC_DATA)
; @return C  set when there is no room
; ------------------------------------------------------------------------
insert_record:
        lda     data_len
        clc
        adc     #REC_DATA
        sta     size

        jsr     make_room
        bcs     @done

        ; From cells_end back to at, up by size.
        lda     cells_end
        sta     r0
        lda     cells_end + 1
        sta     r0 + 1
        ldx     cur_band
        lda     len_lo,x
        clc
        adc     size
        sta     len_lo,x
        bcc     @length
        inc     len_hi,x
@length:
        jsr     find_end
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
; Makes room for size more bytes (fewer than GROW), growing the band's
; handle by GROW when they do not fit in it, or taking one if there is none
; (marked swappable, and locked, as the band is entered). It is unlocked
; while it changes size, so that it may move; at moves with the records.
;
; @return C  set when there is no memory for it (the records stay)
; ------------------------------------------------------------------------
make_room:
        .assert GROW = 128, error, "make_room's rounding"
        ldx     cur_band
        ldy     len_lo,x                ; what the last GROW bytes hold, less
        dey                             ; one, and size: they fit?
        tya
        and     #GROW - 1
        clc
        adc     size
        bpl     @done                   ; C clear
        jsr     keep_at
        ldx     cur_band                ; the length rounded up, and GROW
        lda     len_lo,x
        clc
        adc     #$FF
        and     #GROW
        sta     new_size
        lda     len_hi,x
        and     #$7F
        adc     #0
        sta     new_size + 1
        jsr     band_handle
        beq     @new
        jsr     mem_unlock
        jsr     band_handle
        sta     r1
        stx     r1 + 1
        lda     new_size
        ldx     new_size + 1
        jsr     mem_set_size
        jmp     @sized
@new:
        lda     new_size
        ldx     new_size + 1
        ldy     owner
        jsr     mem_new_handle
        bcs     @done
        ldy     cur_band
        sta     band_lo,y
        pha
        txa
        sta     band_hi,y
        pla
        jsr     mem_swappable
        clc
@sized:
        php
        jsr     load_band               ; it may have moved
        jsr     find_kept
        plp
@done:
        rts

        .segment "BSS"
new_size:   .res 2
        .segment "CODE"

; ------------------------------------------------------------------------
; Gives the handle of the band entered last (cur_band).
;
; @return A/X  the handle; Z set when it has none
; @return Y    cur_band
; ------------------------------------------------------------------------
band_handle:
        ldy     cur_band
        lda     band_lo,y
        ldx     band_hi,y
        rts

; ------------------------------------------------------------------------
; Enters the band of a row: locks its handle, and makes it the band the
; records' routines work on (cur_band, cells, cells_end). Changes r0 to r3.
;
; @param A  the row
; ------------------------------------------------------------------------
enter_band:
        .repeat BAND_SHIFT
        lsr
        .endrepeat
        inc     nest
        ldx     nest
        sta     entered,x
        ; fall through

; ------------------------------------------------------------------------
; Points the records' routines at the band entered last, if any.
; ------------------------------------------------------------------------
load_band:
        ldx     nest
        beq     no_band
        lda     entered,x
        sta     cur_band
        jsr     band_handle
        beq     find_end                ; no handle yet: no records
        jsr     mem_lock                ; (once more does no harm)
        sta     cells
        stx     cells + 1
        ; fall through

; ------------------------------------------------------------------------
; Works out cells_end from the band's length.
; ------------------------------------------------------------------------
find_end:
        ldx     cur_band
        lda     cells
        clc
        adc     len_lo,x
        sta     cells_end
        lda     len_hi,x
        and     #$7F
        adc     cells + 1
        sta     cells_end + 1
no_band:
        rts

; ------------------------------------------------------------------------
; Leaves the band entered last: its handle unlocked when it is not entered
; more than once; the band entered before it is the one the records'
; routines work on again. Changes r0 to r3.
; ------------------------------------------------------------------------
leave_band:
        lda     cur_band
        ldx     nest
        dec     nest
@other:
        dex
        beq     @last
        cmp     entered,x
        bne     @other
        beq     load_band               ; always
@last:
        jsr     band_handle
        beq     load_band
        jsr     mem_unlock
        jmp     load_band

; ------------------------------------------------------------------------
; Keeps at as its place in the band, for when the records may move
; (find_kept; at_kept, the band which entered again first).
; ------------------------------------------------------------------------
keep_at:
        lda     at
        sec
        sbc     cells
        sta     place
        lda     at + 1
        sbc     cells + 1
        sta     place + 1
        rts

at_kept:
        jsr     enter_which
find_kept:
        lda     cells
        clc
        adc     place
        sta     at
        lda     cells + 1
        adc     place + 1
        sta     at + 1
        rts

enter_which:
        lda     which
        .repeat BAND_SHIFT
        asl
        .endrepeat
        jmp     enter_band

; ------------------------------------------------------------------------
; Finds a cell's record, searching from the first; enter_wanted enters its
; band first (enter_find: that of row A).
;
; @param want_row, want_col  the cell
; @return at  its record, with Z set; or, Z clear, where it would go
; ------------------------------------------------------------------------
enter_wanted:
        lda     want_row
enter_find:
        jsr     enter_band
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
        jsr     record_row
        cmp     want_row
        bne     @done
        jsr     record_next             ; REC_COL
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
; @return A  their number; C clear
; ------------------------------------------------------------------------
record_size:
        ldy     #REC_LEN
        jsr     record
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
        jsr     empty_boxes             ; made anew as all are marked
        lda     #0
        jsr     pass
work_all:
        lda     #0
        sta     progress
        lda     #1
        jsr     pass
        lda     progress
        bne     work_all
        lda     #2
        jsr     pass
        lda     #POINTER_ARROW
        jmp     pointer_set

; ------------------------------------------------------------------------
; Works the formulas out again after one cell changed (want_row,
; want_col): only those whose ranges hold it, then those whose ranges
; hold one of them, and so on, are marked out of date and worked out.
; The cells changed wait in a queue; a band is looked through only when
; its box holds the cell. When the queue overflows, all are worked out
; (recalc).
; ------------------------------------------------------------------------
recalc_cell:
        lda     #POINTER_BUSY
        jsr     pointer_set
        lda     #0
        sta     queue_len
        sta     queue_at
        jsr     queue_cell
@cell:
        ldx     queue_at
        cpx     queue_len
        bcs     work_all
        lda     queue_row,x
        sta     probe_row
        lda     queue_col,x
        sta     probe_col
        inc     queue_at
        lda     #0
        sta     which
@band:
        ldx     which                   ; its box holds the cell?
        ldy     #0
@holds:
        lda     probe_row,y
        cmp     box_lor,x
        bcc     @next
        lda     box_hir,x
        cmp     probe_row,y
        bcc     @next
        txa                             ; the row, then the column
        ora     #BANDS
        tax
        iny
        cpy     #2
        bne     @holds

        ; The formulas whose ranges hold it (and not out of date already)
        ; marked, and their cells queued.
        jsr     first_formula
        bcs     @marked
@formula:
        tay
        bmi     @on
        jsr     at_refs
        lda     hit
        beq     @on
        ldx     which
        jsr     band_stale
        jsr     set_stale
        jsr     record_row
        sta     want_row
        jsr     record_next             ; REC_COL
        sta     want_col
        jsr     queue_cell
@on:
        jsr     next_formula
        bcc     @formula
@marked:
        lda     queue_len               ; overflowed: all of them
        cmp     #QUEUE
        bcc     @next
        jmp     recalc
@next:
        inc     which
        lda     which
        cmp     #BANDS
        bcc     @band
        bcs     @cell                   ; always

; ------------------------------------------------------------------------
; Queues the cell want_row, want_col, if there is room.
; ------------------------------------------------------------------------
queue_cell:
        ldx     queue_len
        cpx     #QUEUE
        bcs     @done
        lda     want_row
        sta     queue_row,x
        lda     want_col
        sta     queue_col,x
        inc     queue_len
@done:
        rts

; ------------------------------------------------------------------------
; Goes through the formulas of the band which: the first, with the band
; entered, then the next. After the last the band is left.
;
; @return C  clear with a formula: at, and A its status; set after the last
; ------------------------------------------------------------------------
first_formula:
        jsr     enter_which
        jsr     at_first
        jmp     this_formula
next_formula:
        jsr     next_at
this_formula:
        jsr     at_end
        beq     @left
        jsr     record_kind
        cmp     #KIND_FORMULA
        bne     next_formula
        jsr     record_status
        clc
        rts
@left:
        jsr     leave_band
        sec
        rts

; ------------------------------------------------------------------------
; Gives at's formula a status, or marks it out of date (set_stale).
;
; @param A  the status
; @return Z  clear
; ------------------------------------------------------------------------
set_stale:
        lda     #STALE
set_status:
        pha
        jsr     at_to_r3
        pla
        ldy     #F_STATUS
        sta     (r3),y
        rts

; ------------------------------------------------------------------------
; Reads the ranges of at's formula (refs_of_text).
; ------------------------------------------------------------------------
at_refs:
        jsr     at_text
        beq     refs_of_text            ; always

; ------------------------------------------------------------------------
; Grows band X's box to hold box_lo..box_hi (refs_of_text's), and marks
; the band as holding a formula out of date (band_stale only that). Keeps X.
; ------------------------------------------------------------------------
grow_box:
        .assert BANDS = 64 && box_loc = box_lor + BANDS && box_hic = box_hir + BANDS, error, "grow_box's places"
        txa                             ; the column, then the row
        ora     #BANDS
        tax
        ldy     #1
@axis:
        lda     box_lo,y
        cmp     box_lor,x
        bcs     :+
        sta     box_lor,x
:       lda     box_hi,y
        cmp     box_hir,x
        bcc     :+
        sta     box_hir,x
:       txa
        and     #BANDS - 1
        tax
        dey
        bpl     @axis
band_stale:
        lda     len_hi,x
        ora     #$80
        sta     len_hi,x
        rts

; ------------------------------------------------------------------------
; Reads the formula in text for its ranges only (collect): no cell is
; read. They go into box_lo..box_hi, all in one; hit is set when one
; holds probe_row, probe_col.
;
; @return C  set when it is not a formula
; ------------------------------------------------------------------------
refs_of_text:
        lda     #$FF
        sta     box_lo
        sta     box_lo + 1
        lda     #0
        sta     box_hi
        sta     box_hi + 1
        sta     hit
        inc     collect
        jsr     evaluate
        dec     collect                 ; keeps C
        rts

; ------------------------------------------------------------------------
; Goes through the formulas, band by band: mode 0 marks each out of
; date (and makes the bands' boxes anew), 1 works out each out of date
; one it can, 2 gives those still out of date #CYCLE. Modes 1 and 2 pass
; the bands with none out of date by.
;
; @param A  the mode
; ------------------------------------------------------------------------
pass:
        sta     mode
        lda     #0
        sta     which
@band:
        ldx     which
        lda     mode
        beq     @enter
        lda     len_hi,x
        bpl     @passed
@enter:
        lda     #0
        sta     still
        jsr     first_formula
        bcs     @left
@formula:
        ldx     mode
        beq     @mark
        tay
        bpl     @next                   ; up to date
        dex
        bne     @cycle
        jsr     work_out
        beq     @next
        inc     still                   ; still out of date: waits
        bne     @next                   ; always
@cycle:
        lda     #ERR_CYCLE
        jsr     set_status
        bne     @next                   ; always
@mark:
        jsr     set_stale
        jsr     at_refs                 ; its ranges to its band's box
        ldx     which
        jsr     grow_box
@next:
        jsr     next_formula
        bcc     @formula
@left:
        lda     mode                    ; none left out of date (mode 2:
        beq     @passed                 ; none at all): none to look for
        lda     still
        bne     @passed
        ldx     which
        asl     len_hi,x
        lsr     len_hi,x
@passed:
        inc     which
        lda     which
        cmp     #BANDS
        bcc     @band
        rts

; ------------------------------------------------------------------------
; Works out at's formula, unless a formula it needs is out of date: its
; value and status go into its record. Its band (which, entered once by
; pass) is left meanwhile, so that only the band a range reads need be
; in: there may be room for one band only. Its records do not change
; meanwhile, but it may come back elsewhere.
;
; @return Z  clear when it waits
; ------------------------------------------------------------------------
work_out:
        jsr     keep_at
        jsr     at_text
        jsr     leave_band
        jsr     evaluate                ; it reads: it was read before
        jsr     at_kept
        lda     blocked
        bne     @done
        sec
        ror     progress                ; not 0, however many are worked out
        lda     status
        jsr     set_status
@store:
        dey
        lda     vstack - REC_DATA,y
        sta     (r3),y
        cpy     #REC_DATA
        bne     @store
@done:
        rts

; ------------------------------------------------------------------------
; Copies at's formula's text into text.
; ------------------------------------------------------------------------
at_text:
        jsr     record_size
        sta     size
        ldy     #F_TEXT
        ldx     #0
@copy:
        jsr     record
        sta     text,x
        inx
        iny
        cpy     size
        bne     @copy
        lda     #0
        sta     text,x
        rts

; ------------------------------------------------------------------------
; Reads what is typed as a formula: into text in capitals, without
; spaces, then read for its ranges (refs_of_text) to see that it reads.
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
        jmp     refs_of_text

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
        lda     nest
        sta     saved_nest
        ldy     #want_row - vars
        ldx     #home - vars
        jsr     copy_pair
        lda     #0
        sta     vsp
        sta     status
        sta     blocked
        sta     depth
        lda     #1
        sta     pos
        jsr     expression
        jsr     here
        cmp     #1                      ; C set when it does not end there
finish:
        ldy     #home - vars
        jmp     to_want

; ------------------------------------------------------------------------
; @return A  the character at pos (Z set at the end); Y pos. Keeps X.
; ------------------------------------------------------------------------
here:
        ldy     pos
        lda     text,y
        rts

; ------------------------------------------------------------------------
; Passes a character, if it is at pos.
;
; @param A   the character
; @return Z  set when it was there: pos is past it. Keeps X.
; ------------------------------------------------------------------------
accept:
        ldy     pos
        cmp     text,y
        bne     @no
        inc     pos
        lda     #0
@no:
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
        lda     ops,x
        jsr     accept
        beq     @found
        inx
        lda     ops,x
        jsr     accept
        bne     @none
@found:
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
        sbc     #DEC_SIZE               ; C still set
        jsr     to_stack                ; the first, and the result
        lda     r0                      ; the second
        clc
        adc     #DEC_SIZE
        sta     r1
        lda     r0 + 1
        adc     #0
        sta     r1 + 1
        pla
        jmp     dec_call

; ------------------------------------------------------------------------
; Reads a factor: a - before a value makes it negative (0 stays 0).
; ------------------------------------------------------------------------
factor:
        lda     #'-'
        jsr     accept
        php
        jsr     value
        plp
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
        lda     #0
        sta     bad
        jsr     reference
        ldy     #want_row - vars
        ldx     #lo_row - vars
        jsr     copy_pair
        ldx     #hi_row - vars
        jmp     copy_pair

; ------------------------------------------------------------------------
; Reads a ) at pos, else it is not a formula.
; ------------------------------------------------------------------------
close:
        lda     #')'
        jsr     accept
        bne     fail
        rts

; ------------------------------------------------------------------------
; Reads a reference at pos into want_row and want_col, else it is not a
; formula. A $ may come before its letter and before its number (fixed):
; that part stays when the formula is pasted elsewhere. While one is
; (shifting), the reference is written anew, moved (moved_ref). #REF,
; which such a move leaves for a reference off the sheet, reads as one
; with no cell (bad) and is the formula's error.
; ------------------------------------------------------------------------
reference:
        ldx     pos
        lda     #0
        sta     fixed
        sta     fixed + 1
        lda     text,x
        cmp     #'#'
        beq     @lost
        cmp     #'$'
        bne     @column
        inc     fixed + 1
        inx
@column:
        jsr     read_column
        bcs     fail
        lda     text,x
        cmp     #'$'
        bne     @row
        inc     fixed
        inx
@row:
        jsr     read_row
        bcs     fail
        lda     shifting
        beq     @read
        jsr     moved_ref
@read:
        stx     pos
        rts
@lost:
        ldy     #0
@name:
        lda     text,x
        cmp     ref_text,y
        bne     fail
        inx
        iny
        cpy     #4
        bne     @name
        stx     pos
        inc     bad
        lda     #ERR_REF
        jmp     set_error

; ------------------------------------------------------------------------
; Not a formula: back to evaluate's caller, however deep it is.
; ------------------------------------------------------------------------
fail:
        ldx     saved_sp
        txs
@unwind:                                ; the bands a range entered left
        lda     nest
        cmp     saved_nest
        beq     @left
        jsr     leave_band
        jmp     @unwind
@left:
        sec
        jmp     finish

; ------------------------------------------------------------------------
; Reads a value: ( expression ), a number, a function of a range or a
; reference; it goes on the stack.
; ------------------------------------------------------------------------
value:
        lda     #'('
        jsr     accept
        bne     @number
        inc     depth
        lda     depth
        cmp     #MAX_DEPTH + 1
        bcs     fail
        jsr     expression
        dec     depth
        jmp     close

@number:
        jsr     here
        cmp     #'.'
        beq     @digits
        eor     #'0'                    ; only '0' to '9' give 0 to 9
        cmp     #10
        bcs     @name
@digits:
        jsr     to_top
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
        lda     #':'
        jsr     accept
        bne     @close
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
        ldx     vsp                     ; 0 to start with
        ldy     #DEC_SIZE
        lda     #0
        sta     counted
        sta     counted + 1
@clear:
        sta     vstack,x
        inx
        dey
        bne     @clear
        lda     bad                     ; #REF: no cell is read
        bne     @read
        lda     #<take_cell
        ldx     #>take_cell
        jsr     scan_with
@read:
        lda     func
        beq     @count
        cmp     #F_AVG
        bne     pushed

        ; COUNT: the count added to 0; AVG: the sum by the count.
@count:
        jsr     pushed
        lda     counted
        jsr     push_byte
        lda     counted + 1
        beq     @counted
        jsr     push_byte
        lda     #255
        jsr     push_byte
        lda     #DEC_MULTIPLY
        jsr     combine
        lda     #DEC_ADD
        jsr     combine
@counted:
        lda     func
        jmp     combine

; ------------------------------------------------------------------------
; Puts a whole number on the stack.
;
; @param A  the number, 0 to 255
; ------------------------------------------------------------------------
push_byte:
        pha
        jsr     to_top
        pla
        ldy     #DEC_FROM_BYTE
        jsr     dec_entry
pushed:
        lda     vsp
        clc
        adc     #DEC_SIZE
        sta     vsp
        rts

; ------------------------------------------------------------------------
; Points r0, r1 and r2 at a place on the stack: the first free one, or
; (to_stack) the one A bytes on.
; ------------------------------------------------------------------------
to_top:
        lda     vsp
to_stack:
        clc
        adc     #<vstack
        sta     r0
        sta     r1
        sta     r2
        lda     #>vstack
        adc     #0
        sta     r0 + 1
        sta     r1 + 1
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
        jsr     read_column
        bcs     column_read
        ; fall through

; ------------------------------------------------------------------------
; Reads a row's number in text: 1 to 255.
;
; @param X  where
; @return want_row  the row, from 0
; @return X  past it
; @return C  set when there is none
; ------------------------------------------------------------------------
read_row:
        lda     #0
        sta     want_row
@digit:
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
        inx
        bcc     @digit                  ; always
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
; Reads a column's letter in text: A to Z (a small letter too).
;
; @param X  where
; @return want_col  the column, from 0
; @return X  past it
; @return C  set when there is none
; ------------------------------------------------------------------------
read_column:
        lda     text,x
        jsr     upper
        sec
        sbc     #'A'
        cmp     #COLUMNS
        bcs     column_read
        sta     want_col
        inx
column_read:
        rts

; ------------------------------------------------------------------------
; Takes the range lo_row..hi_row into box_lo..box_hi, and sets hit when
; it holds probe_row, probe_col (collect).
; ------------------------------------------------------------------------
take_range:
        ldx     #1
@axis:
        lda     lo_row,x
        cmp     box_lo,x
        bcs     :+
        sta     box_lo,x
:       lda     box_hi,x
        cmp     hi_row,x
        bcs     :+
        lda     hi_row,x
        sta     box_hi,x
:       dex
        bpl     @axis
        ldx     #1
@holds:
        lda     probe_row,x
        cmp     lo_row,x
        bcc     @done
        lda     hi_row,x
        cmp     probe_row,x
        bcc     @done
        dex
        bpl     @holds
        lda     #1
        sta     hit
@done:
        rts

; ------------------------------------------------------------------------
; Goes through the cells of the range lo_row..hi_row that are not empty,
; a band at a time, each entered meanwhile: each is given to a routine, at
; its record.
;
; @param A  the routine, low byte (X high byte)
; ------------------------------------------------------------------------
scan_with:
        sta     cell_do + 1
        stx     cell_do + 2
        lda     collect                 ; only the ranges: no cell read
        bne     take_range
        ldy     #lo_row - vars
        jsr     to_want
        lda     lo_row
        sta     scan_row
scan_band:
        lda     scan_row
        jsr     enter_find                ; from lo_row: a later band's first
scan_cell:
        jsr     at_end
        beq     scan_left
        jsr     record_row
        cmp     hi_row
        beq     @row
        bcs     scan_left                   ; past the last row
@row:
        jsr     record_next             ; REC_COL
        cmp     lo_col
        bcc     scan_next
        cmp     hi_col
        beq     cell_do
        bcs     scan_next
cell_do:
        jsr     $0000                   ; written by scan_with
scan_next:
        jsr     next_at
        jmp     scan_cell
scan_left:
        jsr     leave_band
        lda     scan_row                ; the next band's first row
        and     #<-BAND_ROWS
        clc
        adc     #BAND_ROWS
        bcs     @done                   ; past the last band
        sta     scan_row
        lda     hi_row
        cmp     scan_row
        bcs     scan_band
@done:
        rts

; ------------------------------------------------------------------------
; Takes a cell of the range into the sums, its count, largest and
; smallest. Text matters only to a plain reference (#VALUE); a formula's
; error becomes this one's; a formula out of date blocks it.
;
; @param at  the cell's record
; ------------------------------------------------------------------------
take_cell:
        jsr     record_kind
        cmp     #KIND_NUMBER
        beq     @number
        bcs     @formula
        lda     func                    ; text
        cmp     #F_REF
        bne     @done
        lda     #ERR_VALUE
        bne     set_error               ; always
@formula:
        jsr     record_status
        beq     @number
        bpl     set_error
        sta     blocked
@done:
        rts

        ; A number: counted, then only what the function needs (each
        ; DECIMAL call costs some thousands of cycles). What it is so far
        ; is on top of the stack.
@number:
        lda     status
        ora     blocked
        bne     @done
        inc     counted
        bne     @what
        inc     counted                 ; 256 is 255 and 1
        inc     counted + 1
@what:
        ldx     func
        beq     @done                   ; COUNT
        jsr     @places
        lda     #DEC_ADD                ; SUM, AVG, a reference: added
        cpx     #F_MAX
        beq     @compare
        cpx     #F_MIN
        bne     dec_call
@compare:
        lda     #DEC_COMPARE
        jsr     dec_call
        ldx     func
        cpx     #F_MIN
        bne     @more
        eor     #1 ^ $FF                ; less is what counts
@more:
        cmp     #1
        beq     @keep
        ldx     counted                 ; or the range's first
        dex
        txa
        ora     counted + 1
        bne     @done
@keep:
        jsr     @places
        ldy     #DEC_SIZE - 1
@byte:
        lda     (r0),y
        sta     (r2),y
        dey
        bpl     @byte
        rts
@places:
        jsr     to_top
        jmp     at_value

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
        tay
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
        ldy     #DEC_FROM_TEXT
        ; fall through

; ------------------------------------------------------------------------
; Calls a DECIMAL entry (decimal.inc).
;
; @param Y  the entry's number
; @param A  what the entry takes
; ------------------------------------------------------------------------
dec_entry:
        pha
        sty     @jump + 1
        tya
        asl
        adc     @jump + 1               ; times 3; C clear
        adc     dec_base
        sta     @jump + 1
        lda     #0
        adc     dec_base + 1
        sta     @jump + 2
        pla
@jump:
        jmp     $0000                   ; written above

; ========================================================================
; The Edit menu: what is selected to the clipboard, and back.
; ========================================================================

; ------------------------------------------------------------------------
; Cut, Copy or Paste, for the cells selected, or while typing for the
; input line. Cut takes away only what was copied.
; ------------------------------------------------------------------------
edit_command:
        lda     event + EVENT_COMMAND
        sec
        sbc     #CM_CUT
        cmp     #COMMANDS_EDIT
        bcs     no_command
        pha
        jsr     clear_event
        pla
        cmp     #CM_PASTE - CM_CUT
        beq     @paste
        eor     #1                      ; 1 for Cut, 0 for Copy
        sta     cut
        jsr     copy
        bcs     @shown
        lda     cut
        beq     @shown
        lda     editing
        beq     @cells
        lda     #0                      ; the line is empty
        sta     edit_len
        sta     edit_pos
        lda     #1
        sta     edited
        bne     @shown                  ; always
@cells:
        jsr     key_delete
        jmp     @shown
@paste:
        jsr     paste
@shown:
        jsr     set_commands            ; Paste, once there is something
        jmp     refresh
no_command:
        rts

; ------------------------------------------------------------------------
; Enables Cut and Copy while the sheet has the focus (something is always
; selected), Paste when the clipboard has text too, and disables them
; otherwise. The command set is the active window's.
; ------------------------------------------------------------------------
set_commands:
        ldx     #COMMANDS_EDIT - 1
@command:
        txa
        pha
        clc
        adc     #CM_CUT
        tay
        lda     sheet + V_STATE
        and     #SF_FOCUSED
        beq     @off
        cpy     #CM_PASTE
        bne     @on
        lda     clip_type
        cmp     #CLIP_TEXT
        bne     @off
@on:
        tya
        jsr     enable_command
        jmp     @next
@off:
        tya
        jsr     disable_command
@next:
        pla
        tax
        dex
        bpl     @command
        rts

; ------------------------------------------------------------------------
; Copies to the clipboard: what produce gives, first only counted, then
; written into the new clipboard, which then takes the old one's place.
;
; @return C  set when there was no room for it (a box said so)
; ------------------------------------------------------------------------
copy:
        lda     #0
        sta     emit_to + 1
        sta     emit_to + 2
        lda     #$80
        sta     counting
        jsr     produce
        lda     emit_to + 1             ; after the text: the own part
        sec
        sbc     text_len
        sta     r0
        lda     emit_to + 2
        sbc     text_len + 1
        sta     r0 + 1
        lda     text_len
        ldx     text_len + 1
        ldy     #CLIP_TEXT
        jsr     clip_new
        bcs     @full
        adc     #CL_DATA                ; C clear
        sta     emit_to + 1
        txa
        adc     #0
        sta     emit_to + 2
        lsr     counting
        jsr     produce
        jsr     clip_done
        clc
        rts
@full:
        jmp     memory_box              ; C set

; ------------------------------------------------------------------------
; Gives what is copied to emit. While typing: the input line, as text.
; Else the cells selected: as text their values, a TAB before each cell
; of a row but the first, up to the last one filled, and a RETURN after
; each row; then the own part: its head, and a line a cell as in a file.
;
; @return text_len  where the text ended (its length, while counting)
; ------------------------------------------------------------------------
produce:
        lda     editing
        beq     @cells
        ldx     #0
@typed:
        cpx     edit_len
        beq     text_ends
        lda     edit,x
        jsr     emit
        inx
        bne     @typed
@cells:
        ldy     #sel_lo - vars
        ldx     #out_row - vars
        jsr     copy_pair
        lda     #<text_cell
        ldx     #>text_cell
        jsr     each_selected
        ldx     sel_hi                  ; the rows after the last cell
        inx
        txa
        jsr     rows_to
        jsr     text_ends
        ldx     #0
@head:
        lda     sel_lo,x
        jsr     emit
        inx
        cpx     #OWN_HEAD - 1
        bne     @head
        lda     cut
        jsr     emit
        lda     #<own_cell
        ldx     #>own_cell
        ; fall through

; ------------------------------------------------------------------------
; Gives each filled cell selected to a routine, in order, as scan_with
; does: at its record, its band entered. The routine keeps want_row and
; want_col.
;
; @param A  the routine, low byte (X high byte)
; ------------------------------------------------------------------------
each_selected:
        pha
        ldy     #3
@box:
        lda     sel_lo,y
        sta     lo_row,y
        dey
        bpl     @box
        pla
        jmp     scan_with

; ------------------------------------------------------------------------
; Notes where the text ends.
; ------------------------------------------------------------------------
text_ends:
        lda     emit_to + 1
        sta     text_len
        lda     emit_to + 2
        sta     text_len + 1
        rts

; ------------------------------------------------------------------------
; Counts a byte of what is copied, or writes it into the clipboard and
; counts it. Keeps X, Y and r0 to r3.
;
; @param A  the byte
; ------------------------------------------------------------------------
emit:
        bit     counting
        bmi     @count
        jsr     emit_to
@count:
        inc     emit_to + 1
        bne     @done
        inc     emit_to + 2
@done:
        rts

; ------------------------------------------------------------------------
; A cell selected, as text: the rows before it ended, a TAB for each
; column up to its own, then what it shows, in full.
;
; @param at  its record
; ------------------------------------------------------------------------
text_cell:
        jsr     record_row
        jsr     rows_to
@tab:
        ldy     #REC_COL
        jsr     record
        cmp     out_col
        beq     @there
        lda     #TAB
        jsr     emit
        inc     out_col
        bne     @tab                    ; always
@there:
        jsr     no_text
        lda     #EDIT_MAX
        jsr     cell_text
        ; fall through

; ------------------------------------------------------------------------
; Gives text's characters to emit.
; ------------------------------------------------------------------------
emit_text:
        ldx     #0
@char:
        cpx     text_at
        beq     @done
        lda     text,x
        jsr     emit
        inx
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Ends the rows of the text up to a row with a RETURN each; the column
; is the block's first again.
;
; @param A  the row to get to: out_row or after
; ------------------------------------------------------------------------
rows_to:
        cmp     out_row
        beq     @done
        pha
        lda     #KEY_RETURN
        jsr     emit
        inc     out_row
        lda     sel_lo + 1
        sta     out_col
        pla
        bne     rows_to                 ; always: a row after another
@done:
        rts

; ------------------------------------------------------------------------
; A cell selected, for the own part: its line as in a file.
;
; @param at  its record
; ------------------------------------------------------------------------
own_cell:
        jsr     record_line
        jsr     emit_text
        lda     #KEY_RETURN
        bne     emit                    ; always

; ------------------------------------------------------------------------
; Edit, Paste. While typing: the clipboard's first line, up to a TAB, in
; at the text cursor, as far as it fits. Else from the first cell
; selected: all of it is checked first (walk), then the cells CALC64's
; own block covers are emptied, and it is put in; the formulas are worked
; out once, at the end. What is refused says why once the clipboard is
; closed.
; ------------------------------------------------------------------------
paste:
        lda     clip_type
        cmp     #CLIP_TEXT
        beq     @text
        rts
@text:
        jsr     clip_open
        bcc     @open
        jmp     memory_box
@open:
        sta     r0
        stx     r0 + 1
        clc
        adc     #CL_DATA
        sta     from_at
        txa
        adc     #0
        sta     from_at + 1
        ldy     #CL_OWN + 1             ; the text's length, the own part's
@length:
        lda     (r0),y
        sta     text_len - CL_LENGTH,y
        dey
        bne     @length
        .assert CL_LENGTH = 1 && CL_OWN = 3, error, "paste's lengths"
        sty     ours
        sty     putting
        sty     why + 1
        ldy     #CL_FROM - 1            ; CALC64's own, with an own part?
@name:
        iny
        lda     (r0),y
        cmp     app_name - CL_FROM,y
        bne     @other
        cmp     #0
        bne     @name
        lda     own_len
        ora     own_len + 1
        beq     @other
        inc     ours
@other:
        lda     editing
        beq     @cells
        jsr     rewind
@typed:
        jsr     take
        bcs     @close
        cmp     #' '
        bcc     @close                  ; the line's end, or a TAB
        cmp     #$7F
        bcs     @typed
        jsr     insert_char
        jmp     @typed

@cells:
        jsr     walk
        bcs     @no
        lda     ours
        beq     @put
        lda     #<clear_at              ; sel_hi is the block's last cell
        ldx     #>clear_at              ; here (walk)
        jsr     each_selected
@put:
        inc     putting
        jsr     walk
        bcc     @close
@no:
        sta     why
        stx     why + 1
@close:
        jsr     clip_close
        lda     putting
        beq     @said
        jsr     sheet_changed
        jsr     recalc
@said:
        ldx     why + 1
        beq     @done
        lda     why
        jmp     error_box
@done:
        rts

; ------------------------------------------------------------------------
; Points take at the clipboard's text.
; ------------------------------------------------------------------------
rewind:
        lda     from_at
        sta     take_from + 1
        lda     from_at + 1
        sta     take_from + 2
        lda     text_len
        sta     to_come
        lda     text_len + 1
        sta     to_come + 1
        rts

; ------------------------------------------------------------------------
; Takes the next byte of the clipboard's part being read. Keeps X and Y.
;
; @return A  the byte
; @return C  set when there are no more
; ------------------------------------------------------------------------
take:
        lda     to_come
        bne     @low
        lda     to_come + 1
        beq     @none
        dec     to_come + 1
@low:
        dec     to_come
        jsr     take_from
        inc     take_from + 1
        bne     @taken
        inc     take_from + 2
@taken:
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Goes through what is pasted, a cell at a time (piece), from the first
; cell selected: checking it, or putting it in (putting).
;
; Another program's text: a line a row, a TAB the next column; a piece
; is as if typed, an empty one empties its cell. Past the sheet's edge,
; or longer than EDIT_MAX, a piece is refused.
;
; CALC64's own part: its head says how large the block is (it must fit;
; sel_hi becomes its last cell here) and how far it moved (delta); then
; each line is a cell, that far on, its formula's references moved
; unless it was cut.
;
; @return C  set when it is refused: A/X the text that says why
; ------------------------------------------------------------------------
walk:
        jsr     rewind
        ldy     #sel_lo - vars
        jsr     to_want
        lda     #0
        sta     edit_len
        lda     ours
        bne     @own

@char:
        jsr     take
        bcs     @end
        cmp     #TAB
        beq     @cell
        cmp     #KEY_RETURN
        beq     @cell
        ldx     edit_len
        cpx     #EDIT_MAX
        bcs     @long
        sta     edit,x
        inc     edit_len
        bne     @char                   ; always
@cell:
        pha
        jsr     piece
        pla
        bcs     @refused
        ldx     #1                      ; a TAB: the next column
        cmp     #TAB
        beq     @on
        lda     sel_lo + 1              ; a RETURN: the next row, from the
        sta     want_col                ; first column
        dex
@on:
        lda     want_row,x              ; past the edge it stays there
        cmp     past,x
        bcs     @char
        inc     want_row,x
        bne     @char                   ; always
@end:
        lda     edit_len                ; a last line without its end
        beq     @none
        jmp     piece
@none:
        clc
@refused:
        rts
@long:
        lda     #<too_long
        ldx     #>too_long
        rts                             ; C set

@own:
        lda     take_from + 1           ; past the text
        clc
        adc     text_len
        sta     take_from + 1
        lda     take_from + 2
        adc     text_len + 1
        sta     take_from + 2
        lda     own_len
        sta     to_come
        lda     own_len + 1
        sta     to_come + 1
        ldx     #0
@head:
        jsr     take
        sta     head,x
        inx
        cpx     #OWN_HEAD
        bne     @head
        ldx     #1
@axis:
        lda     sel_lo,x                ; how far it moved
        sec
        sbc     head,x
        sta     delta,x
        lda     #0
        sbc     #0
        sta     delta_hi,x
        lda     head + 2,x              ; its last cell here
        sec
        sbc     head,x
        clc
        adc     sel_lo,x
        bcs     off_sheet
        cmp     past,x
        bcs     off_sheet
        sta     sel_hi,x
        dex
        bpl     @axis

@line:
        ldx     #0
@byte:
        jsr     take
        bcs     @all
        cmp     #KEY_RETURN
        beq     @whole
        cpx     #TEXT_MAX - 1
        bcs     @byte
        sta     text,x
        inx
        bne     @byte                   ; always
@whole:
        lda     #0
        sta     text,x
        jsr     line_parts
        bcs     @line
        ldx     #1
@move:
        lda     want_row,x
        clc
        adc     delta,x
        sta     want_row,x
        dex
        bpl     @move
        lda     head + OWN_HEAD - 1     ; cut: its references as they were
        bne     @as_is
        lda     edit
        cmp     #'='
        bne     @as_is
        jsr     move_refs
        bcc     @as_is
        jmp     @long
@as_is:
        jsr     piece
        bcc     @line
        rts
@all:
        clc
        rts
off_sheet:                              ; piece's too: C set
        lda     #<no_fit
        ldx     #>no_fit
        rts

; ------------------------------------------------------------------------
; A piece of what is pasted, in edit, for the cell want_row, want_col:
; checked to be on the sheet, or put in as if typed (putting). edit is
; empty for the next one.
;
; @return C  set when it is refused: A/X the text that says why
; ------------------------------------------------------------------------
piece:
        lda     putting
        bne     @put
        ldx     #1
@on:
        lda     want_row,x
        cmp     past,x
        bcs     off_sheet
        dex
        bpl     @on
        bmi     @done                   ; always
@put:
        jsr     enter_text
        bcc     @done
        lda     #<no_room
        ldx     #>no_room
        rts                             ; C set
@done:
        lda     #0
        sta     edit_len
        clc
        rts

; ------------------------------------------------------------------------
; Moves a formula's references as far as it moved itself (delta): =A1+B1
; a row down is =A2+B2. It is read into text, then read once more while
; each reference is written anew into edit (moved_ref), with what is
; between them. What does not read as a formula stays as it is.
;
; @param edit    the formula, ending in 0
; @return edit, edit_len  it, moved
; @return C      set when it is longer than EDIT_MAX now
; ------------------------------------------------------------------------
move_refs:
        jsr     read_formula
        bcs     @as_is
        lda     text_at
        sta     flen
        lda     #0
        sta     edit_len
        sta     copied
        inc     shifting
        jsr     refs_of_text
        dec     shifting
        ldy     flen
        jsr     copy_to
        lda     edit_len
        cmp     #EDIT_MAX + 1
        rts
@as_is:
        clc
        rts

; ------------------------------------------------------------------------
; A reference read while a formula is moved: what came before it goes
; into edit, then the reference, its row and its column moved by delta
; unless a $ fixes them; or #REF when that is off the sheet. It is made
; in text's last characters (SCRATCH), past the formula.
;
; @param pos   where it starts
; @param X     where it ends (kept)
; @param want_row, want_col, fixed  as read
; ------------------------------------------------------------------------
moved_ref:
        stx     ref_end
        ldy     pos
        jsr     copy_to
        ldx     #1
@axis:
        lda     fixed,x
        bne     @next
        lda     want_row,x
        clc
        adc     delta,x
        tay
        lda     delta_hi,x
        adc     #0
        bne     @off
        tya
        cmp     past,x
        bcs     @off
        sta     want_row,x
@next:
        dex
        bpl     @axis
        lda     #SCRATCH
        sta     text_at
        lda     fixed + 1
        jsr     @dollar
        lda     want_col
        clc
        adc     #'A'
        jsr     put_char
        lda     fixed
        jsr     @dollar
        ldx     want_row
        jsr     put_row
        ldx     #SCRATCH
@new:
        cpx     text_at
        bcs     @done
        lda     text,x
        jsr     out_char
        inx
        bne     @new                    ; always
@off:
        ldx     #0
@lost:
        lda     ref_text,x
        beq     @done
        jsr     out_char
        inx
        bne     @lost                   ; always
@done:
        ldx     ref_end
        stx     copied
        rts
@dollar:
        beq     @none
        lda     #'$'
        jmp     put_char
@none:
        rts

; ------------------------------------------------------------------------
; Copies the formula in text into edit, from where it was copied to
; (copied) up to a place.
;
; @param Y  the place
; ------------------------------------------------------------------------
copy_to:
        sty     upto
        ldx     copied
@char:
        cpx     upto
        bcs     @done
        lda     text,x
        jsr     out_char
        inx
        bne     @char                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Adds a character to the formula written anew in edit; past its room
; they are only counted. Keeps X.
;
; @param A  the character
; ------------------------------------------------------------------------
out_char:
        ldy     edit_len
        cpy     #EDIT_MAX + 1
        bcs     @count
        sta     edit,y
@count:
        inc     edit_len
        rts

; ========================================================================
; The file: a line "64:CALC64 1", then a line a cell: its address, a space,
; what it holds as it would be typed.
;
; The kernel reads and writes it a part at a time (FL_MORE in the file
; block), and the desktop tells CALC64 of each part (entries): the lines of
; a part read go into the sheet, or the next part to write is put
; together. The other applications go on meanwhile. Until the file is done
; (busy) the sheet takes no keys, clicks or commands: it does not change
; between two parts.
; ========================================================================

; ------------------------------------------------------------------------
; The document window's routines (DE_). A file is to be read, IO_SIZE
; bytes a part.
;
; @return C  clear
; ------------------------------------------------------------------------
read_sheet:
        lda     #0
        sta     why + 1
        sta     line_len
        sta     file + RQ_LENGTH
        lda     #1
        sta     first_line
        sta     file + FL_MORE          ; a part at a time
        sta     file + RQ_LENGTH + 1
        .assert IO_SIZE = 256, error, "read_sheet's length"
        clc
        rts

; ------------------------------------------------------------------------
; A part of the file is read or written, or could not be. After one
; written the next is put together. The lines of one read go into the
; sheet, until the file's end (IO_OK; IO_TOO_LONG: it goes on). A line that
; cannot be put in stops the reading, and the file is let go.
;
; @return C    set when there is a part after it
; @return A/X  why the file is not read, or not all of it, as read_done
; ------------------------------------------------------------------------
part_done:
        lda     busy
        cmp     #IO_READ
        beq     got
        lda     file + RQ_ERROR
        bne     @last
        ldx     file + FL_MORE
        beq     @last
        sta     io_at                   ; (A 0)
        jsr     fill
        sec
        rts
@last:
        clc
        rts

got:
        ldy     file + RQ_ERROR
        beq     @lines
        cpy     #IO_TOO_LONG
        bne     read_done               ; the desktop says why
@lines:
        lda     #0
        sta     io_at
        lda     file + RQ_ACTUAL
        ora     file + RQ_ACTUAL + 1
        beq     @read

        ; Up to RQ_ACTUAL, 1 to 256 (256 when io_at is 0 again).
@byte:
        ldx     io_at
        lda     io_buf,x
        jsr     read_char
        lda     why + 1
        bne     @stop
        inc     io_at
        lda     io_at
        cmp     file + RQ_ACTUAL
        bne     @byte
@read:
        lda     file + RQ_ERROR
        bne     @more                   ; the file goes on
        lda     #KEY_RETURN             ; a last line without its end
        jsr     read_char
        lda     first_line              ; not even a first line: no sheet
        beq     read_done
        jsr     no_sheet
        bne     read_done               ; always
@more:
        sec
        rts
@stop:
        lda     #<file
        ldx     #>file
        jsr     io_cancel
        ; fall through

; ------------------------------------------------------------------------
; The file is read, or as much of it as could be. A sheet that came has
; its formulas worked out, and is not changed. The sheet that was there
; stays when the file is not there, could not be read at all, or is no
; sheet.
;
; @return C    clear
; @return A/X  a text that says why what was read is not all, or no sheet;
;              X 0: what the file block says
; ------------------------------------------------------------------------
read_done:
        lda     first_line
        bne     @said                   ; the sheet there stays
        jsr     recalc
        lda     #0
        sta     changed
        jsr     draw_window
@said:
        lda     why
        ldx     why + 1
        clc
        rts

; ------------------------------------------------------------------------
; Takes a character of the file into line; at RETURN the line goes into
; text, ending in 0, and from there into its cell.
;
; @param A  the character
; ------------------------------------------------------------------------
read_char:
        cmp     #KEY_RETURN
        beq     @line
        ldx     line_len
        cpx     #TEXT_MAX - 1           ; text's room, less its 0
        bcs     @done
        sta     line,x
        inc     line_len
@done:
        rts
@line:
        ldx     line_len
        beq     @done
        lda     #0
        sta     line_len
@take:
        sta     text,x
        dex
        bmi     @taken
        lda     line,x
        bcs     @take                   ; always: C set since the cmp
@taken:
        lda     first_line
        beq     read_line
        ; fall through

; ------------------------------------------------------------------------
; Checks the first line: "64:CALC64 1". With it the file is a sheet: the
; one there goes, for the cells that follow.
;
; @return why  not_sheet when it is not that (no_sheet)
; ------------------------------------------------------------------------
check_magic:
        ldx     #MAGIC_LEN
@char:
        lda     text,x
        cmp     magic,x
        bne     no_sheet
        dex
        bpl     @char
        dec     first_line
        jmp     empty_sheet
no_sheet:
        lda     #<not_sheet
        ldx     #>not_sheet
leave_rest:                               ; the rest of the file is left
        sta     why
        stx     why + 1                 ; Z clear
no_cell:
        rts

; ------------------------------------------------------------------------
; Puts a line of the file into its cell: the address, a space, then the
; contents. Other lines are skipped.
; ------------------------------------------------------------------------
read_line:
        jsr     line_parts
        bcs     no_cell
        jsr     enter_text
        bcc     no_cell
        lda     #<not_all
        ldx     #>not_all
        bne     leave_rest                ; always

; ------------------------------------------------------------------------
; Takes a cell's line in text apart: the address, a space, then the
; contents.
;
; @return want_row, want_col  the cell
; @return edit, edit_len      what it holds, as typed, ending in 0
; @return C                   set when it is not a cell's line
; ------------------------------------------------------------------------
line_parts:
        ldx     #0
        jsr     read_address
        bcs     @done
        lda     text,x
        cmp     #' '
        bne     @other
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
        clc
@done:
        rts
@other:
        sec
        rts

; ------------------------------------------------------------------------
; The sheet is to be written. Its parts are put together once without
; being written, and counted: a part is less than a page, so their number
; is what the file takes at most (FL_ROOM), and a disk without room for it
; refuses the file before anything is written, the one there staying as it
; is. Then the first part again, which is written (part_done has the rest).
; ------------------------------------------------------------------------
write_sheet:
        lda     #0
        sta     file + FL_ROOM
        sta     file + FL_ROOM + 1
        jsr     first_part
@count:
        inc     file + FL_ROOM
        bne     @more
        inc     file + FL_ROOM + 1
@more:
        lda     file + FL_MORE
        beq     @counted
        lda     #0
        sta     io_at
        jsr     fill
        beq     @count                  ; always
@counted:
        ; fall through

; ------------------------------------------------------------------------
; Puts the file's first part into io_buf: the first line, and the cells'
; lines that fit with it.
; ------------------------------------------------------------------------
first_part:
        ldx     #0
        stx     which
        stx     place
        stx     place + 1
@magic:
        lda     magic,x
        beq     @end
        sta     io_buf,x
        inx
        bne     @magic
@end:
        lda     #KEY_RETURN
        sta     io_buf,x
        inx
        stx     io_at
        ; fall through

; ------------------------------------------------------------------------
; Puts the sheet's next lines into io_buf, after the io_at bytes there:
; a line a record, from the record the part before ended at (which,
; place) on, as many whole lines as fit. The part's length is set, and
; FL_MORE: 0 when the sheet's last record is in. No band stays entered,
; as the memory may move before the next part: where it goes on is kept
; as the bytes from the band's start.
; ------------------------------------------------------------------------
fill:
@band:
        lda     which
        cmp     #BANDS
        bcs     @all
        jsr     at_kept
@record:
        jsr     at_end
        beq     @left
        jsr     record_line
        lda     io_at
        sec                             ; and its RETURN
        adc     text_at
        bcs     @full                   ; past 255 bytes: in the next part
        ldx     #0
        ldy     io_at
@char:
        cpx     text_at
        beq     @end
        lda     text,x
        sta     io_buf,y
        iny
        inx
        bne     @char
@end:
        lda     #KEY_RETURN
        sta     io_buf,y
        iny
        sty     io_at
        jsr     next_at
        jmp     @record
@full:
        jsr     keep_at
        jsr     leave_band
        lda     #1                      ; more to come
        bne     @set                    ; always
@left:
        jsr     leave_band
        inc     which
        lda     #0
        sta     place
        sta     place + 1
        beq     @band                   ; always
@all:
        lda     #0
@set:
        sta     file + FL_MORE
        lda     io_at
        sta     file + RQ_LENGTH
        lda     #0
        sta     file + RQ_LENGTH + 1
        rts

; ------------------------------------------------------------------------
; Puts a record's line into text: its address, a space, what it holds.
;
; @param at  the record
; @return text_at  its characters
; ------------------------------------------------------------------------
record_line:
        jsr     no_text
        jsr     record_row
        tax
        jsr     record_next             ; REC_COL
        jsr     put_address
        lda     #' '
        jsr     put_char
        jmp     put_contents
