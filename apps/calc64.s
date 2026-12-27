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
; opens one in it by its first line (document.inc). The kernel reads and
; writes the file a part at a time while the other applications go on,
; and CALC64 waits for nothing: see "The file".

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
        .include "decimal.inc"
        .include "document.inc"
        .include "clipboard.inc"

COLUMNS         = 26            ; A to Z
ROWS            = 255           ; 1 to 255
COL_W           = 8             ; a column's characters
HEAD_W          = 4             ; the row numbers' ("255 ")
TOP_ROWS        = 1             ; the sheet's column letters
EDIT_MAX        = 30            ; the characters a cell's text may have
TEXT_MAX        = 40            ; text's room: a line of the file, with 0
MAX_DEPTH       = 5             ; how deep a formula's ( may nest
GROW            = 128           ; a band's room grows by this
BAND_SHIFT      = 2             ; a band holds 1 << BAND_SHIFT rows: small
BAND_ROWS       = 1 << BAND_SHIFT ; enough that a few fit where the C64's
                                ; code leaves room (a wide band of 26
                                ; numbers a row is some 1.2 KiB)
BANDS           = (ROWS + BAND_ROWS - 1) / BAND_ROWS
BAND_DEPTH      = 4             ; bands entered at once, at most
NO_BAND         = $FF           ; cur_band when none is entered
QUEUE           = 32            ; cells changed waiting to be followed
TAB             = 9             ; parts the cells of a row in the clipboard
OWN_HEAD        = 5             ; the clipboard's own part's head: the
                                ; block's first row and column, its last,
                                ; and 1 when it was cut
SCRATCH         = TEXT_MAX - 7  ; text's last characters, past any
                                ; formula: a reference written anew
        .assert SCRATCH > EDIT_MAX + 2, error, "moved_ref's room"
NAME_MAX        = 16            ; a file name's characters
DEVICE          = 8             ; the drive at first; then the file's
                                ; (the file block's)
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
F_SUM           = 0
F_MAX           = 1
F_MIN           = 2
F_COUNT         = 3
F_AVG           = 4
F_REF           = 5             ; a plain reference: as SUM, text an error

CM_NEW          = CM_USER + 4   ; the File menu's, in one byte of the
CM_OPEN         = CM_NEW + 1    ; command set (file_commands)
CM_SAVE         = CM_NEW + 2
CM_SAVE_AS      = CM_NEW + 3
CM_CALC_QUIT    = CM_NEW + 4
CM_DOCUMENT     = CM_NEW + 5    ; not in a menu: the document kept is read
FILE_COMMANDS   = 5             ; those in the File menu
FILE_BYTE       = CM_NEW / 8
FILE_BITS       = (1 << FILE_COMMANDS) - 1
        .assert CM_NEW & 7 = 0, error, "file_commands: the commands' bits from 0 on, and CM_NEW ored with their number"

        .segment "TAG"

        .define APP_NAME "CALC64"
        APPLICATION 1, init, quit, APP_NAME, "DECIMAL", "FILEDLG"

        .segment "DATA"

window:     WINDOW_OF calc_class, 0, 0, 40, 24, title, WF_ALL, file_list, commands
input:      VIEW   input_class, 1, 1, 38, 1, SF_VISIBLE, 0, EV_MOUSE_DOWN, GF_GROW_HI_X
sheet:      VIEW   sheet_class, 1, 2, 38, 21, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_COMMAND, GF_GROW_SIZE
decimal_name    = need_1        ; the tag's names
dialog_name     = need_2

; DECIMAL's and FILEDLG's entries, set at init; dec_jump at each call
; (dec_entry).
dec_to_text:    jmp     $0000
dec_jump:       jmp     $0000
fd_run:         jmp     $0000

; What scan gives each cell of its range to: take_cell, but another
; routine while the cells selected are copied or emptied (each_selected).
cell_do:        jmp     take_cell
; emit's: where the next byte goes; while only counting, how many there
; were. take's: where the next byte comes from.
emit_to:        sta     $FFFF
                rts
take_from:      lda     $FFFF
                rts

; The sheet's file, for the kernel to read or write a part at a time
; (read_file, write_file): its name, and the part in io_buf; the window
; is told of each part. Its drive is the last one a file was chosen on.
file:       FILE_BLOCK DEVICE, 'S', name, io_buf, 0, window
busy:       .byte 0             ; IO_READ or IO_WRITE while the file is read
                                ; or written; 0: none is
then:       .byte 0             ; the command the window gets once the
                                ; sheet is saved (ask), or 0
saying:     .word 0             ; what a box is still to say (settle); high
                                ; byte 0: nothing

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

file_list:  .byte 2
            .word file_menu, edit_menu
file_menu:  .word file_title
            .byte 6
            ITEM  CM_NEW, 'n', new_text
            ITEM  CM_OPEN, 'o', open_text
            ITEM  CM_SAVE, 's', save_text
            ITEM  CM_SAVE_AS, 0, save_as_text
            SEPARATOR
            ITEM  CM_CALC_QUIT, 0, quit_text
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
open_title:     .byte " Open ", 0
save_as_title:  .byte " Save as ", 0
untitled:       .byte " Untitled", 0
reading_title:  .byte " Reading...", 0
saving_title:   .byte " Saving...", 0
save_question:  .byte "Save the changes?", 0
not_read:       .byte "The file could not be read.", 0
not_found:      .byte "There is no file of that name.", 0
not_sheet:      .byte "That is not a Calc64 sheet.", 0
not_written:    .byte "The file could not be written.", 0
disk_full:      .byte "There is no room on the disk.", 0
no_room:        .byte "There is not enough memory.", 0
not_all:        .byte "There is not enough memory", KEY_RETURN
                .byte "for the whole sheet.", 0
not_formula:    .byte "That is not a formula.", 0
no_fit:         .byte "It does not fit on the sheet here.", 0
too_long:       .byte "A cell takes 30 characters at most.", 0
        .assert EDIT_MAX = 30, error, "too_long's text"
app_name:       .byte APP_NAME, 0
names:          .byte "SUM(MAX(MIN(COUNT(AVG(", 0
result_at:      .byte 0, 7, 14, 21, 21, 0 ; by function: its accumulator
two56:          .byte $43, $25, $60, 0, 0, 0, 0 ; 256
errors:         .byte "#DIV/0", 0, "#OVER", 0, "#VALUE", 0, "#CYCLE", 0
ref_text:       .byte "#REF", 0
error_at:       .byte 0, 7, 13, 20, ref_text - errors
        .define MAGIC .concat(DOC_MARK, "CALC64 1")
magic:          .byte MAGIC, 0
MAGIC_LEN       = .strlen(MAGIC)

        .segment "BSS"

owner:      .res 1              ; init's: the owner the system gave
document:   .res 1              ; and the drive of a document to open, or 0
commands:   .res 32             ; the window's command set
; The window's title: " ", then the file's name, or " Untitled".
title:      .res NAME_MAX + 2
name:       .res NAME_MAX + 1   ; the file's name, ending in 0; empty: none
chosen:     .res FD_NAME_MAX + 1 ; the file dialog's; or the document's name
changed:    .res 1              ; 1 when there are changes not saved

; The sheet. The pairs of rows and columns are indexed by X (0 the row).
handle:     .res 2              ; the entered band's handle, or 0
cells:      .res 2              ; where its records are (get_base)
cells_end:  .res 2              ; past the last record
capacity:   .res 2              ; the room the handle has
band_lo:    .res BANDS          ; each band's handle (high byte 0: none),
band_hi:    .res BANDS
len_lo:     .res BANDS          ; its records' length,
len_hi:     .res BANDS
cap_lo:     .res BANDS          ; its room,
cap_hi:     .res BANDS
locks:      .res BANDS          ; and how many times it is entered
cur_band:   .res 1              ; the band entered last, or NO_BAND
nest:       .res 1              ; how many are entered
outer:      .res BAND_DEPTH     ; the band entered before each
saved_nest: .res 1              ; evaluate's nest, for fail
which:      .res 1              ; the band a walk over all is at
scan_row:   .res 1              ; scan's: the first row of its band
box_lor:    .res BANDS          ; each band's box: the cells its formulas'
box_loc:    .res BANDS          ; ranges reach, all in one (empty: the
box_hir:    .res BANDS          ; first row past the last); grown as
box_hic:    .res BANDS          ; formulas come, made anew by recalc
stale:      .res BANDS          ; not 0: the band may hold formulas out of
                                ; date
collect:    .res 1              ; not 0: evaluate reads no cells, it only
                                ; takes the ranges (refs_of_text)
box_lo:     .res 2              ; refs_of_text's: its ranges, all in one
box_hi:     .res 2
probe_row:  .res 2              ; a cell (row $FF: none): hit set when a
probe_col   = probe_row + 1     ; range holds it
hit:        .res 1
queue_row:  .res QUEUE          ; recalc_cell's: cells changed, to follow
queue_col:  .res QUEUE
queue_len:  .res 1
queue_at:   .res 1
still:      .res 1              ; pass's: formulas still out of date in
                                ; the band
new_size:   .res 2              ; resize's: the size asked for
cur_row:    .res 2              ; the cell cursor, from 0: row, column
cur_col     = cur_row + 1
anc_row:    .res 2              ; the anchor: the cells from it to the
anc_col     = anc_row + 1       ; cursor are selected
sel_lo:     .res 4              ; what is selected (select_box): its first
sel_hi      = sel_lo + 2        ; row and column, and its last
top_row:    .res 2              ; the first row and column shown
left_col    = top_row + 1
vis_rows:   .res 2              ; how many are shown
vis_cols    = vis_rows + 1
width:      .res 1              ; the view's

; Typing into a cell.
editing:    .res 1              ; 1 while the input line is typed into
edited:     .res 1              ; 1 once its text was changed since
whole:      .res 1              ; 1 when the cells shown may have changed
drawn_top:  .res 2              ; top_row and left_col as last drawn,
drawn_lo:   .res 4              ; and what was selected then (as sel_lo)
drawn_hi    = drawn_lo + 2
sides:      .res 1              ; refresh's: not 0 when the columns
                                ; selected changed
show_row:   .res 1              ; and the row it is at,
rows_left:  .res 1              ; with the rows still to look at
extend:     .res 1              ; key's: not 0 when C= is held
outside:    .res 1              ; mouse_cell's: not 0 when the mouse is not
                                ; over a cell shown
clip_r:     .res RECT_SIZE      ; sheet_draw's: the part drawn
part_r:     .res RECT_SIZE      ; refresh's: a row to draw again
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
data_at:    .res 2              ; set_cell's: its bytes, less REC_DATA
number:     .res DEC_SIZE       ; a number read
size:       .res 1              ; a record's bytes
count:      .res 2              ; the records' length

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
home:       .res 2              ; want_row and want_col, kept
saved_sp:   .res 1              ; the 6510's stack, for fail
pos:        .res 1              ; where in text
depth:      .res 1              ; the ( open
status:     .res 1              ; 0, or the first error
blocked:    .res 1              ; not 0 when a cell needed is out of date
func:       .res 1              ; the function (F_), or F_REF
lo_row:     .res 4              ; a range's first row and column
lo_col      = lo_row + 1
hi_row      = lo_row + 2        ; and its last
hi_col      = hi_row + 1
acc_sum:    .res DEC_SIZE       ; a range's sum, largest, smallest and
acc_max:    .res DEC_SIZE       ; count (result_at)
acc_min:    .res DEC_SIZE
acc_count:  .res DEC_SIZE
counted:    .res 2              ; the numbers in it, as a 16-bit count
vsp:        .res 1              ; the values' stack: its bytes
vstack:     .res (2 * MAX_DEPTH + 3) * DEC_SIZE
cur_at:     .res 2              ; recalc's: the formula being worked out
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
why:        .res 2              ; why it is refused: a text (high byte 0:
                                ; it is not)
head:       .res OWN_HEAD       ; the own part's head
delta:      .res 2              ; how far the block moved: rows, columns,
delta_hi:   .res 2              ; as 16 bits each
out_row:    .res 2              ; copy's: the cell its text is at
out_col     = out_row + 1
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
io_at:      .res 1              ; the bytes in io_buf, or the next one
io_failed:  .res 1              ; why it is not read (FAILED_), or 0
first_line: .res 1              ; 1 until its first line says it is a
                                ; sheet: the sheet there stays till then
line_len:   .res 1              ; the characters of a line read so far,
line:       .res TEXT_MAX - 1   ; and they: a line may go on in the next
                                ; part, and the sheet be drawn before it
                                ; comes (which takes text)
next_band:  .res 1              ; fill's: the band the next part written
resume:     .res 2              ; starts in, and how far into its records


        .segment "CODE"

; ------------------------------------------------------------------------
; Starts CALC64: points the JMPs at DECIMAL's and FILEDLG's entries (the
; system loaded both for the tag), empties the sheet, opens the window,
; and the document it is started with.
;
; @param A  its owner
; @param X  the drive of a document, its name in doc_name; 0: none
; ------------------------------------------------------------------------
init:
        sta     owner
        stx     document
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
        jsr     forget_bands            ; none yet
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
        jsr     open_window
        lda     document
        beq     @none
        jsr     keep_document
        jmp     open_kept
@none:
        rts

; ------------------------------------------------------------------------
; Empties the sheet, without a name: the title says Untitled.
; ------------------------------------------------------------------------
untitled_sheet:
        jsr     empty_sheet
        ; fall through

; ------------------------------------------------------------------------
; Takes the sheet's name away: the title says Untitled, and Save asks for
; a name. Keeps Y.
; ------------------------------------------------------------------------
no_name:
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
        lda     #1
        sta     whole
        ldx     #BANDS - 1              ; every band's handle given back
@band:
        stx     which
        lda     band_hi,x
        beq     @none
        tay
        lda     band_lo,x
        pha
        tya
        tax
        pla
        jsr     mem_dispose_handle
        ldx     which
@none:
        dex
        bpl     @band
        jsr     forget_bands
        lda     #0
        sta     cur_row
        sta     cur_col
        sta     anc_row
        sta     anc_col
        sta     top_row
        sta     left_col
        sta     editing
        sta     changed
        rts

; ========================================================================
; The window: the File menu, and asking before unsaved changes are lost.
; ========================================================================

; ------------------------------------------------------------------------
; The window's events, then the File menu's commands (the routine's
; address is pushed, for clear_event to return to). They do nothing while
; the file is read or written. What waited for the window's focus comes
; first (settle), in the event's place. RUN/STOP stops a file that is
; being read.
; ------------------------------------------------------------------------
calc_handle_event:
        jsr     settle
        bcs     handled
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        beq     told
        cmp     #EV_KEY_DOWN
        beq     stop_key
        cmp     #EV_COMMAND
        bne     handled
        lda     busy
        bne     handled
        lda     event + EVENT_COMMAND
        sec
        sbc     #CM_NEW
        cmp     #COMMANDS
        bcs     handled
        asl
        tax
        lda     menu_routines + 1,x
        pha
        lda     menu_routines,x
        pha
        jmp     clear_event
handled:
        rts

; ------------------------------------------------------------------------
; A key the sheet did not take. RUN/STOP while the file is read cancels
; it: the window is not told of it any more, nothing of the file is kept
; (the sheet is empty and has no name), and nothing is said. A file that
; is written is not stopped: its start would be on the disk in the old
; file's place.
; ------------------------------------------------------------------------
stop_key:
        lda     event + EVENT_CODE
        cmp     #KEY_STOP
        bne     handled
        lda     busy
        cmp     #IO_READ
        bne     handled
        jsr     clear_event
        jsr     cancel_file
        jsr     untitled_sheet
        ldx     #0                      ; nothing to say
        jmp     show

; ------------------------------------------------------------------------
; A broadcast to the window (self). CM_IO_DONE: a part of the file is
; read or written (io_done). CM_APP_OPEN with CALC64's owner brings it
; forward and opens the document, once the changes are saved or let go;
; while the file is read or written it is only brought forward (ask).
; The document's name is kept, as doc_name is another's after this, and
; the sheet may first be saved.
; ------------------------------------------------------------------------
told:
        lda     event + EVENT_COMMAND
        cmp     #CM_IO_DONE
        beq     io_done
        cmp     #CM_APP_OPEN
        bne     handled
        lda     event + EVENT_INFO
        cmp     owner
        bne     handled
        lda     event + EVENT_INFO + 1
        sta     document
        jsr     clear_event
        jsr     select
        lda     #CM_DOCUMENT
        jsr     ask
        php
        jsr     keep_document           ; after ask, whose dialog has chosen too
        plp
        bcs     handled
        ; fall through

; ------------------------------------------------------------------------
; CM_DOCUMENT: reads the document kept (keep_document; its drive in
; document) into the sheet.
; ------------------------------------------------------------------------
open_kept:
        lda     document
        jsr     take_chosen
        jmp     read_named

; ------------------------------------------------------------------------
; CM_IO_DONE: a part of the file is read (got) or written (wrote), or
; could not be.
; ------------------------------------------------------------------------
io_done:
        lda     busy
        beq     handled                 ; none was begun
        jsr     clear_event
        lda     busy
        cmp     #IO_WRITE
        beq     @written
        jmp     got
@written:
        jmp     wrote

; ------------------------------------------------------------------------
; Does what waits for the window to have the focus, when it has: the File
; menu's commands are enabled if they are not, the box that is still to
; be shown is shown, or the window gets the command that waited for the
; sheet to be saved (then): it closes, CALC64 ends, or another sheet is
; opened or begun. The window is told of its file wherever events are
; waited for, which may be in a dialog: another application's, deep in
; the stack, or the system's, over this window. A box cannot be opened
; there, as the desktop has one message box, and the commands in force
; there are put back as they were when the dialog ends. With the focus no
; dialog is open. Nothing is done while the file is read or written: the
; commands stay off, and a box of the file before waits, until show puts
; the next in its place.
;
; @return C  set when a box was shown, or the command given: the event
;            is no longer looked at
; ------------------------------------------------------------------------
settle:
        lda     busy
        bne     settled
        lda     window + V_STATE
        and     #SF_FOCUSED
        beq     settled
        lda     #CM_OPEN
        jsr     command_enabled
        bcs     @box
        jsr     file_commands           ; (C clear: enabled)
@box:
        ldx     saying + 1
        beq     @then
        lda     #0
        sta     saying + 1
        lda     saying
        jmp     error_box               ; (C set)
@then:
        ldx     then
        beq     settled
        lda     #0
        sta     then
        lda     #<window                ; CM_CLOSE says which
        sta     r1
        lda     #>window
        sta     r1 + 1
        lda     #EV_COMMAND
        jsr     send_message
        sec
        rts
settled:
        clc
        rts

; ------------------------------------------------------------------------
; File, Quit Calc64: ends it, when its window agrees (calc_valid).
; ------------------------------------------------------------------------
quit_calc:
        ldy     owner
        jmp     app_quit

; ------------------------------------------------------------------------
; Tells whether the window may close or CALC64 end, offering to save
; unsaved changes first (ask). Neither may be while the file is read or
; written.
;
; @param A  the command: CM_CLOSE, CM_QUIT, ...
; @return C  set when it may not
; ------------------------------------------------------------------------
calc_valid:
        cmp     #CM_CLOSE
        beq     ask
        cmp     #CM_QUIT
        bne     may
        lda     #CM_CALC_QUIT
        ; fall through

; ------------------------------------------------------------------------
; Tells whether the sheet may go, offering to save unsaved changes first.
; A save is begun as any, and is not waited for: the answer is no for
; now, and the window gets the command again once the sheet is saved
; (then, settle), when the answer is yes.
;
; @param A  the command to give the window then: what was asked for
; @return C  set when the sheet may not go (yet)
; ------------------------------------------------------------------------
ask:
        ldx     busy
        bne     may_not
        ldx     changed
        beq     may
        pha
        lda     #<save_question
        sta     r1
        lda     #>save_question
        sta     r1 + 1
        lda     #MB_YES_NO_CANCEL | MB_CONFIRMATION
        jsr     message_box
        tax
        pla
        cpx     #CM_NO
        beq     may
        cpx     #CM_YES
        bne     may_not
        pha
        jsr     save_file
        pla
        ldx     busy
        beq     may_not                 ; no name was given: nothing is saved
        sta     then
may_not:
        sec
        rts
may:
        clc
        rts

; ------------------------------------------------------------------------
; File, New: an empty, unnamed sheet, once the changes are saved or let
; go.
; ------------------------------------------------------------------------
new_sheet:
        lda     #CM_NEW
        jsr     ask
        bcs     may_not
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
; Draws the window again: its title, and the sheet; what is drawn is
; kept (refresh draws less when only the cursor moved).
; ------------------------------------------------------------------------
draw_window:
        lda     #0
        sta     whole
        lda     top_row
        sta     drawn_top
        lda     left_col
        sta     drawn_top + 1
        jsr     select_box
        jsr     keep_drawn
        lda     #<window
        ldx     #>window
        jmp     draw_view_of

; ========================================================================
; The sheet view: drawing.
; ========================================================================

; ------------------------------------------------------------------------
; Works out how many rows and columns of cells the sheet's view shows, and
; what is selected. The view's own size is read, whichever view self is:
; the input line, as wide, measures with it, and a drag goes on measured
; after the input line was drawn.
; ------------------------------------------------------------------------
measure:
        jsr     select_box
        lda     sheet + V_W
        sta     width
        lda     sheet + V_H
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
        lda     want_row
        jsr     enter_band
        jsr     find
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
        lda     #0
        sta     text_at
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
        lda     limit
        jmp     number_text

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
        iny                             ; REC_LEN
        lda     (r3),y
        cmp     limit
        bcc     @length
        lda     limit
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
; None is taken while the file is read or written.
; ------------------------------------------------------------------------
sheet_handle_event:
        jsr     view_handle_event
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
; A click on a cell: what is typed goes in, and the cursor and the anchor
; go there. While the button is held the cursor follows the mouse, so the
; cells from the one clicked are selected; past an edge the sheet scrolls.
; Of moves waiting in a row only the last counts.
; ------------------------------------------------------------------------
click:
        jsr     mouse_cell
        lda     outside
        bne     @taken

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
        bne     @draw
        stx     cur_row
        sta     cur_col
        jsr     anchor_here
        jsr     refresh
@drag:
        jsr     get_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_UP
        beq     @taken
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
        lda     want_row
        sta     cur_row
        lda     want_col
        sta     cur_col
        jsr     into_sight
        jsr     refresh
        jmp     @drag
@draw:
        jsr     refresh
@taken:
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
        bcs     @taken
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
        jmp     @taken

@routine:
        ldy     extend
        beq     @may
        cpx     #ARROWS
        bcs     @done
@may:
        jsr     @call
@taken:
        jsr     refresh
        jmp     clear_event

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
; Puts the anchor at the cursor: its cell alone is selected. Keeps A and
; Y.
; ------------------------------------------------------------------------
anchor_here:
        ldx     cur_row
        stx     anc_row
        ldx     cur_col
        stx     anc_col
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
        lda     #1
        sta     changed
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
; Starts typing, the text from its first character shown; the cursor's
; cell alone is selected. Keeps A.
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
        bcc     @put
        lda     #<no_room               ; the cell as it was
        ldx     #>no_room
        jmp     error_box
@put:
        lda     #0
        sta     editing
        jmp     recalc_cell
@done:
        rts

; ------------------------------------------------------------------------
; Puts what the cursor's cell holds into text, as it would be typed.
; ------------------------------------------------------------------------
cursor_contents:
        jsr     want_cursor
        lda     want_row
        jsr     enter_band
        jsr     find
        bne     @left
        jsr     put_contents
@left:
        jmp     leave_band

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

        ; All of it when cells may have changed or it scrolled; else the
        ; input line, and the rows shown where what is selected changed:
        ; those selected before or now but not both, and those selected
        ; both times when its columns are others.
        lda     whole
        bne     @all
        lda     top_row
        cmp     drawn_top
        bne     @all
        lda     left_col
        cmp     drawn_top + 1
        beq     @rows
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
; Keeps what is selected as it is drawn now, for refresh.
; ------------------------------------------------------------------------
keep_drawn:
        ldx     #3
@copy:
        lda     sel_lo,x
        sta     drawn_lo,x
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
        lda     #0
        sta     part_r + RECT_AX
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
        jsr     refresh
        jmp     clear_event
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
        ldy     edit_len
        dey
        lda     #<(edit + 1 - REC_DATA)
        ldx     #>(edit + 1 - REC_DATA)
        jmp     @data
@text:
        ldy     edit_len
        lda     #<(edit - REC_DATA)
        ldx     #>(edit - REC_DATA)
@data:
        sta     r2
        stx     r2 + 1
        sty     data_len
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
; changed. Without memory for it the cell stays as it was.
;
; @param want_row, want_col  the cell
; @param kind                the new kind, or 0 to clear it
; @param r2, data_len        what it holds: the bytes (less REC_DATA),
;                            their number
; @return C                  set when there was no memory for it
; ------------------------------------------------------------------------
set_cell:
        lda     r2                      ; kept: entering changes r2
        sta     data_at
        lda     r2 + 1
        sta     data_at + 1
        lda     want_row
        jsr     enter_band
        jsr     find
        bne     @new
        lda     kind
        beq     @remove
        jsr     record_size             ; room for what the new record is
        sta     size                    ; longer first
        lda     data_len
        clc
        adc     #REC_DATA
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
        jmp     @left
@full:
        jsr     leave_band
        sec
        rts
@left:
        jsr     leave_band
        lda     #1
        sta     changed
        sta     whole
        clc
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
; Gives the entered band's handle a size, taking one if there is none
; (marked swappable, and locked, as the band is entered). It is unlocked
; while it changes size, so that it may move; the records follow.
;
; @param new_size  the size
; @return C  set when there is no memory for it (the records stay)
; ------------------------------------------------------------------------
resize:
        lda     handle + 1
        beq     @new
        lda     handle
        ldx     handle + 1
        jsr     mem_unlock
        lda     handle
        sta     r1
        lda     handle + 1
        sta     r1 + 1
        lda     new_size
        ldx     new_size + 1
        jsr     mem_set_size
        php
        lda     handle
        ldx     handle + 1
        jsr     mem_lock
        plp
        bcc     @taken
        jsr     get_base                ; it may have moved all the same
        sec
        rts

@new:
        lda     new_size
        ldx     new_size + 1
        ldy     owner
        jsr     mem_new_handle
        bcs     @done
        sta     handle
        stx     handle + 1
        jsr     mem_swappable
        lda     handle
        ldx     handle + 1
        jsr     mem_lock
@taken:
        lda     new_size
        sta     capacity
        lda     new_size + 1
        sta     capacity + 1
        jmp     get_base                ; C clear
@done:
        rts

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
; Enters the band of a row: locks its handle, the first time it is
; entered, and makes it the band the records' routines work on (cells,
; cells_end, capacity, handle), the one before kept. Changes r0 to r3.
;
; @param A  the row
; ------------------------------------------------------------------------
enter_band:
        .repeat BAND_SHIFT
        lsr
        .endrepeat
        pha
        jsr     keep_band
        ldx     nest
        lda     cur_band
        sta     outer,x
        inc     nest
        pla
        sta     cur_band
        tax
        inc     locks,x
        lda     locks,x
        cmp     #1
        bne     load_band
        lda     band_hi,x
        beq     load_band               ; no handle yet: no records
        tay
        lda     band_lo,x
        pha
        tya
        tax
        pla
        jsr     mem_lock
        ; fall through

; ------------------------------------------------------------------------
; Points the records' routines at cur_band, if any.
; ------------------------------------------------------------------------
load_band:
        ldx     cur_band
        cpx     #NO_BAND
        beq     @done
        lda     band_lo,x
        sta     handle
        lda     band_hi,x
        sta     handle + 1
        lda     cap_lo,x
        sta     capacity
        lda     cap_hi,x
        sta     capacity + 1
        lda     #0                      ; cells_end less cells: its length
        sta     cells
        sta     cells + 1
        lda     len_lo,x
        sta     cells_end
        lda     len_hi,x
        sta     cells_end + 1
        jmp     get_base
@done:
        rts

; ------------------------------------------------------------------------
; Leaves the band entered last: its length kept, its handle unlocked when
; this was its last entering; the band entered before it is the one the
; records' routines work on again. Changes r0 to r3.
; ------------------------------------------------------------------------
leave_band:
        jsr     keep_band
        ldx     cur_band
        dec     locks,x
        bne     @back
        lda     band_hi,x
        beq     @back
        tay
        lda     band_lo,x
        pha
        tya
        tax
        pla
        jsr     mem_unlock
@back:
        dec     nest
        ldx     nest
        lda     outer,x
        sta     cur_band
        jmp     load_band

; ------------------------------------------------------------------------
; Keeps the entered band's length, handle and room, after changes.
; ------------------------------------------------------------------------
keep_band:
        ldx     cur_band
        cpx     #NO_BAND
        beq     @done
        jsr     records_length
        lda     count
        sta     len_lo,x
        lda     count + 1
        sta     len_hi,x
        lda     handle
        sta     band_lo,x
        lda     handle + 1
        sta     band_hi,x
        lda     capacity
        sta     cap_lo,x
        lda     capacity + 1
        sta     cap_hi,x
@done:
        rts

; ------------------------------------------------------------------------
; Forgets every band: none has a handle or records, none is entered.
; ------------------------------------------------------------------------
forget_bands:
        lda     #0
        ldx     #BANDS - 1
@band:
        sta     band_lo,x
        sta     band_hi,x
        sta     len_lo,x
        sta     len_hi,x
        sta     cap_lo,x
        sta     cap_hi,x
        sta     locks,x
        sta     stale,x
        dex
        bpl     @band
        jsr     empty_boxes
        lda     #0
        sta     nest
        sta     handle
        sta     handle + 1
        sta     cells
        sta     cells + 1
        sta     cells_end
        sta     cells_end + 1
        sta     capacity
        sta     capacity + 1
        lda     #NO_BAND
        sta     cur_band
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
        lda     #1                      ; values may change anywhere
        sta     whole
        lda     #POINTER_BUSY
        jsr     pointer_set
        jsr     empty_boxes             ; made anew as all are marked
        lda     #0
        jsr     pass
work_all:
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
; Works the formulas out again after one cell changed (want_row,
; want_col): only those whose ranges hold it, then those whose ranges
; hold one of them, and so on, are marked out of date and worked out.
; The cells changed wait in a queue; a band is looked through only when
; its box holds the cell. When the queue overflows, all are worked out
; (recalc).
; ------------------------------------------------------------------------
recalc_cell:
        lda     #1
        sta     whole
        lda     #POINTER_BUSY
        jsr     pointer_set
        lda     #0
        sta     queue_len
        sta     queue_at
        jsr     queue_cell
@cell:
        ldx     queue_at
        cpx     queue_len
        bcs     @work
        lda     queue_row,x
        sta     probe_row
        lda     queue_col,x
        sta     probe_col
        inc     queue_at
        lda     #0
        sta     which
@band:
        ldx     which                   ; its box holds the cell?
        lda     probe_row
        cmp     box_lor,x
        bcc     @next
        lda     box_hir,x
        cmp     probe_row
        bcc     @next
        lda     probe_col
        cmp     box_loc,x
        bcc     @next
        lda     box_hic,x
        cmp     probe_col
        bcc     @next
        jsr     mark_band
        lda     queue_len               ; overflowed: all of them
        cmp     #QUEUE + 1
        bcc     @next
        lda     #$FF
        sta     probe_row
        jmp     recalc
@next:
        inc     which
        lda     which
        cmp     #BANDS
        bcc     @band
        bcs     @cell                   ; always
@work:
        lda     #$FF                    ; no cell tested any more
        sta     probe_row
        jmp     work_all

; ------------------------------------------------------------------------
; Marks out of date the formulas of band which whose ranges hold the
; cell probe_row, probe_col (and not out of date already), and queues
; their cells.
; ------------------------------------------------------------------------
mark_band:
        lda     which
        .repeat BAND_SHIFT
        asl
        .endrepeat
        jsr     enter_band
        jsr     at_first
@record:
        jsr     at_end
        beq     @left
        jsr     at_to_r3
        ldy     #REC_KIND
        lda     (r3),y
        cmp     #KIND_FORMULA
        bne     @next
        ldy     #F_STATUS
        lda     (r3),y
        bmi     @next                   ; out of date already
        jsr     at_text
        jsr     refs_of_text
        lda     hit
        beq     @next
        jsr     at_to_r3
        ldy     #F_STATUS
        lda     #STALE
        sta     (r3),y
        ldx     which
        sta     stale,x
        ldy     #REC_ROW
        lda     (r3),y
        sta     want_row
        iny
        lda     (r3),y
        sta     want_col
        jsr     queue_cell
@next:
        jsr     next_at
        jmp     @record
@left:
        jmp     leave_band

; ------------------------------------------------------------------------
; Queues the cell want_row, want_col; past QUEUE, queue_len only counts
; (it overflowed).
; ------------------------------------------------------------------------
queue_cell:
        ldx     queue_len
        cpx     #QUEUE
        bcs     @over
        lda     want_row
        sta     queue_row,x
        lda     want_col
        sta     queue_col,x
@over:
        cpx     #QUEUE + 1
        bcs     @done
        inc     queue_len
@done:
        rts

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
; Grows band X's box to hold box_lo..box_hi (refs_of_text's), and marks
; the band as holding a formula out of date. Keeps X.
; ------------------------------------------------------------------------
grow_box:
        lda     box_lo
        cmp     box_lor,x
        bcs     :+
        sta     box_lor,x
:       lda     box_lo + 1
        cmp     box_loc,x
        bcs     :+
        sta     box_loc,x
:       lda     box_hir,x
        cmp     box_hi
        bcs     :+
        lda     box_hi
        sta     box_hir,x
:       lda     box_hic,x
        cmp     box_hi + 1
        bcs     :+
        lda     box_hi + 1
        sta     box_hic,x
:       lda     #1
        sta     stale,x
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
        lda     stale,x
        bne     @enter
        jmp     @passed
@enter:
        lda     #0
        sta     still
        lda     which
        .repeat BAND_SHIFT
        asl
        .endrepeat
        jsr     enter_band
        jsr     at_first
@record:
        jsr     at_end
        beq     @left
        jsr     at_to_r3
        ldy     #REC_KIND
        lda     (r3),y
        cmp     #KIND_FORMULA
        bne     @next
        ldy     #F_STATUS
        ldx     mode
        beq     @mark
        lda     (r3),y
        bpl     @next                   ; up to date
        dex
        bne     @cycle
        jsr     work_out
        jsr     at_to_r3                ; still out of date: waits
        ldy     #F_STATUS
        lda     (r3),y
        bpl     @next
        inc     still
        bne     @next                   ; always
@cycle:
        lda     #ERR_CYCLE
        sta     (r3),y
        bne     @next                   ; always
@mark:
        lda     #STALE
        sta     (r3),y
        jsr     at_text                 ; its ranges to its band's box
        jsr     refs_of_text
        ldx     which
        jsr     grow_box
@next:
        jsr     next_at
        jmp     @record
@left:
        jsr     leave_band
        ldx     which
        lda     mode                    ; none left out of date (mode 2:
        beq     @passed                 ; none at all): none to look for
        lda     still
        bne     @passed
        sta     stale,x
@passed:
        inc     which
        lda     which
        cmp     #BANDS
        bcs     @done
        jmp     @band
@done:
        rts

; ------------------------------------------------------------------------
; Works out at's formula, unless a formula it needs is out of date: its
; value and status go into its record. Its band (which, entered once by
; pass) is left meanwhile, so that only the band a range reads need be
; in: there may be room for one band only. Its records do not change
; meanwhile, but it may come back elsewhere: at is kept as its offset.
;
; @param r3  at
; ------------------------------------------------------------------------
work_out:
        lda     at
        sec
        sbc     cells
        sta     cur_at
        lda     at + 1
        sbc     cells + 1
        sta     cur_at + 1
        jsr     at_text
        jsr     leave_band
        jsr     evaluate                ; it reads: it was read before
        lda     which
        .repeat BAND_SHIFT
        asl
        .endrepeat
        jsr     enter_band
        lda     cur_at
        clc
        adc     cells
        sta     at
        lda     cur_at + 1
        adc     cells + 1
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
; Copies at's formula's text into text.
;
; @param r3  at
; ------------------------------------------------------------------------
at_text:
        ldy     #REC_LEN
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
        lda     #0
        sta     bad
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
        sta     counted
        sta     counted + 1
        lda     bad                     ; #REF: no cell is read
        bne     @read
        jsr     scan
@read:
        lda     func
        cmp     #F_COUNT
        beq     @count
        cmp     #F_AVG
        bne     @push
@count:
        jsr     count_value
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
; Puts the count into acc_count as a number: its high byte times 256,
; and its low byte (acc_min, unused by COUNT and AVG, in between).
; ------------------------------------------------------------------------
count_value:
        lda     #<acc_count
        sta     r2
        lda     #>acc_count
        sta     r2 + 1
        lda     counted + 1
        beq     @low
        jsr     from_byte
        lda     #<two56
        sta     r0
        lda     #>two56
        sta     r0 + 1
        lda     #<acc_count
        ldx     #>acc_count
        ldy     #DEC_MULTIPLY
        jsr     acc_op
        lda     #<acc_min
        sta     r2
        lda     #>acc_min
        sta     r2 + 1
        lda     counted
        jsr     from_byte
        lda     #<acc_min
        sta     r0
        lda     #>acc_min
        sta     r0 + 1
        lda     #<acc_count
        ldx     #>acc_count
        ldy     #DEC_ADD
        jmp     acc_op
@low:
        lda     counted
        ; fall through

; ------------------------------------------------------------------------
; DECIMAL's DEC_FROM_BYTE: a whole number into r2 (dec_entry takes the
; entry in A, this entry its number).
;
; @param A   the number, 0 to 255
; @param r2  where to
; ------------------------------------------------------------------------
from_byte:
        pha
        lda     #3 * DEC_FROM_BYTE
        clc
        adc     dec_base
        sta     dec_jump + 1
        lda     dec_base + 1
        adc     #0
        sta     dec_jump + 2
        pla
        jmp     dec_jump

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
; a band at a time, each entered meanwhile: each is given to cell_do
; (take_cell, unless each_selected set another), at and r3 its record.
; ------------------------------------------------------------------------
scan:
        lda     collect                 ; only the ranges: no cell read
        beq     @cells
        jmp     take_range
@cells:
        ldx     #1
@from:
        lda     lo_row,x
        sta     want_row,x
        dex
        bpl     @from
        lda     lo_row
        sta     scan_row
scan_band:
        lda     scan_row
        jsr     enter_band
        jsr     find                    ; from lo_row: a later band's first
scan_cell:
        jsr     at_end
        beq     @left
        jsr     at_to_r3
        ldy     #REC_ROW
        lda     hi_row
        cmp     (r3),y
        bcc     @left                   ; past the last row
        iny                             ; REC_COL
        lda     (r3),y
        cmp     lo_col
        bcc     @next
        lda     hi_col
        cmp     (r3),y
        bcc     @next
        jsr     cell_do
@next:
        jsr     next_at
        jmp     scan_cell
@left:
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

        ; A number: counted, then only what the function needs (each
        ; DECIMAL call costs some thousands of cycles).
@number:
        lda     status
        ora     blocked
        bne     @done
        inc     counted
        bne     @what
        inc     counted + 1
@what:
        lda     func
        cmp     #F_MAX
        beq     @max
        cmp     #F_MIN
        beq     @min
        cmp     #F_COUNT
        beq     @done
        lda     #<acc_sum               ; SUM, AVG, a reference: added
        ldx     #>acc_sum
        ldy     #DEC_ADD
        jmp     cell_op
@max:
        lda     #<acc_max
        ldx     #>acc_max
        ldy     #DEC_COMPARE
        jsr     cell_op
        jsr     first                   ; the first: the largest so far
        beq     @largest
        cmp     #1                      ; greater
        bne     @done
@largest:
        ldx     #acc_max - acc_sum
        jmp     keep
@min:
        lda     #<acc_min
        ldx     #>acc_min
        ldy     #DEC_COMPARE
        jsr     cell_op
        jsr     first
        beq     @smallest
        cmp     #$FF                    ; less
        bne     @done
@smallest:
        ldx     #acc_min - acc_sum
        jmp     keep

; ------------------------------------------------------------------------
; Tells whether the number counted last was the range's first. Keeps A.
;
; @return Z  set when it was
; ------------------------------------------------------------------------
first:
        ldx     counted + 1
        bne     @done                   ; Z clear
        ldx     counted
        dex
@done:
        rts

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
        lda     #<no_room
        ldx     #>no_room
        jmp     error_box               ; C set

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
        lda     sel_lo
        sta     out_row
        lda     sel_lo + 1
        sta     out_col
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
; Gives each filled cell selected to a routine, in order, as scan does:
; at and r3 its record, its band entered. The routine keeps want_row and
; want_col.
;
; @param A  the routine, low byte (X high byte)
; ------------------------------------------------------------------------
each_selected:
        sta     cell_do + 1
        stx     cell_do + 2
        ldx     #3
@box:
        lda     sel_lo,x
        sta     lo_row,x
        dex
        bpl     @box
        jsr     scan
        lda     #<take_cell
        sta     cell_do + 1
        lda     #>take_cell
        sta     cell_do + 2
        rts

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
; @param at, r3  its record
; ------------------------------------------------------------------------
text_cell:
        ldy     #REC_ROW
        lda     (r3),y
        jsr     rows_to
@tab:
        ldy     #REC_COL
        lda     (r3),y
        cmp     out_col
        beq     @there
        lda     #TAB
        jsr     emit
        inc     out_col
        bne     @tab                    ; always
@there:
        lda     #0
        sta     text_at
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
        lda     #<no_room
        ldx     #>no_room
        jmp     error_box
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
        sta     changed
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
        ldx     #1
@first:
        lda     sel_lo,x
        sta     want_row,x
        dex
        bpl     @first
        inx
        stx     edit_len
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
        cmp     last,x
        beq     @step
        bcs     @char
@step:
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
        bcs     @off
        cmp     last,x
        beq     @fits
        bcs     @off
@fits:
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
@off:
        lda     #<no_fit
        ldx     #>no_fit
        sec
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
        lda     last,x
        cmp     want_row,x
        bcc     @off
        dex
        bpl     @on
        bmi     @done                   ; always
@off:
        lda     #<no_fit
        ldx     #>no_fit
        sec
        rts
@put:
        ldx     edit_len
        lda     #0
        sta     edit,x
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
        cmp     last,x
        beq     @on
        bcs     @off
@on:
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
        inx
        txa
        jsr     put_decimal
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
; The kernel reads and writes it a part at a time (read_file, write_file,
; with FL_MORE in the file block) and tells the window of each part
; (CM_IO_DONE: io_done): the lines of a part read go into the sheet, or
; the next part to write is put together, and the kernel is asked for
; the part after. CALC64 waits for none of it, and the other applications
; go on meanwhile. Until the file is done (busy) the title says what goes
; on, the File menu's commands are disabled, and the sheet takes no keys,
; clicks or commands: it does not change between two parts.
; ========================================================================

; ------------------------------------------------------------------------
; File, Open: asks for a name and reads that sheet, once the changes are
; saved or let go.
; ------------------------------------------------------------------------
open_file:
        lda     #CM_OPEN
        jsr     ask
        bcs     no_file
        lda     #<open_title
        ldx     #>open_title
        jsr     ask_name
        bcs     no_file
        ; fall through

; ------------------------------------------------------------------------
; Begins reading the file named, IO_SIZE bytes a part (got has the rest).
; ------------------------------------------------------------------------
read_named:
        lda     #0
        sta     io_failed
        sta     line_len
        sta     file + RQ_LENGTH
        lda     #1
        sta     first_line
        sta     file + FL_MORE          ; a part at a time
        sta     file + RQ_LENGTH + 1
        .assert IO_SIZE = 256, error, "read_named's length"
        lda     #IO_READ
        ; fall through

; ------------------------------------------------------------------------
; Begins reading or writing the file named, from its start: the kernel
; is asked for the first part. Until the file is done the title says
; what goes on and the File menu's commands are disabled.
;
; @param A  IO_READ or IO_WRITE; the part's length and FL_MORE are set
; ------------------------------------------------------------------------
start:
        sta     busy
        lda     #0
        ldx     #3
@place:
        sta     file + RQ_POSITION,x
        dex
        bpl     @place
        jsr     next_part
        lda     #<reading_title
        ldx     #>reading_title
        ldy     busy
        cpy     #IO_READ
        beq     @begun
        lda     #<saving_title
        ldx     #>saving_title
@begun:
        ldy     file + RQ_DONE          ; done already (a RAM disk): the
        bne     no_file                 ; window is told before it shows
        sec
        jmp     retitle
no_file:
        rts

; ------------------------------------------------------------------------
; Asks the kernel for the file's next part: it follows the one before,
; as the kernel has moved the block's place on past that.
; ------------------------------------------------------------------------
next_part:
        lda     #<file
        ldx     #>file
        ldy     busy
        cpy     #IO_READ
        bne     @write
        jmp     read_file
@write:
        jmp     write_file

; ------------------------------------------------------------------------
; Lets the file go that is being read: the kernel closes it, and the
; window is not told of it any more.
; ------------------------------------------------------------------------
cancel_file:
        lda     #<file
        ldx     #>file
        jmp     io_cancel

; ------------------------------------------------------------------------
; A part of the file was read, or could not be: its lines go into the
; sheet, and the part after it is asked for (IO_TOO_LONG: the file goes
; on) until the file's end (IO_OK). A line that cannot be put in stops
; the reading, and the file is let go.
; ------------------------------------------------------------------------
got:
        ldy     file + RQ_ERROR
        beq     @lines
        cpy     #IO_TOO_LONG
        beq     @lines
        ldx     #FAILED_READ
        cpy     #IO_NO_FILE
        bne     @failed
        ldx     #FAILED_FOUND
@failed:
        stx     io_failed
        bne     read_done               ; always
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
        lda     io_failed
        bne     @stop
        inc     io_at
        lda     io_at
        cmp     file + RQ_ACTUAL
        bne     @byte
@read:
        lda     file + RQ_ERROR
        bne     next_part               ; the file goes on
        lda     #KEY_RETURN             ; a last line without its end
        jsr     read_char
        lda     first_line              ; not even a first line: no sheet
        beq     read_done
        lda     #FAILED_SHEET
        sta     io_failed
        bne     read_done               ; always
@stop:
        jsr     cancel_file
        ; fall through

; ------------------------------------------------------------------------
; The file is read, or as much of it as could be. A sheet that came has
; its formulas worked out, and is not changed. One read in whole gets the
; file's name; else the sheet has none (Save would put what is there in
; the file's place) and a box says why. The sheet that was there stays
; when the file is not there, could not be read at all, or is no sheet.
; ------------------------------------------------------------------------
read_done:
        lda     first_line
        bne     @said                   ; the sheet there stays
        jsr     recalc
        lda     #0
        sta     changed
@said:
        ldy     io_failed
        bne     @why
        jsr     set_title
        ldx     #0                      ; nothing to say
        beq     show                    ; always
@why:
        jsr     no_name                 ; (keeps Y)
        lda     unread_lo - 1,y
        ldx     unread_hi - 1,y
        ; fall through

; ------------------------------------------------------------------------
; The file is done with: the window gets its title and commands back, and
; a box says what there is to say once the window has the focus (settle).
; What was still to be said of a file before is not said any more.
;
; @param A  the box's text, low byte (X high byte; 0: nothing)
; ------------------------------------------------------------------------
show:
        sta     saying
        stx     saying + 1
        lda     #0
        sta     busy
        jsr     own_title
        jmp     settle

; ------------------------------------------------------------------------
; A part of the file was written, or could not be. The part after it is
; put together and written; after the last the sheet is no longer
; changed. When a part could not be written a box says so, or that the
; disk has no room for the file (IO_FULL), and what was to follow the
; save does not.
; ------------------------------------------------------------------------
wrote:
        lda     file + RQ_ERROR
        bne     @failed
        ldx     file + FL_MORE          ; (X 0 after the last: nothing to
        beq     @all                    ; say)
        sta     io_at                   ; (A 0)
        jsr     fill
        jmp     next_part
@all:
        sta     changed                 ; (A 0)
        beq     show                    ; always
@failed:
        ldx     #0
        stx     then
        cmp     #IO_FULL
        beq     @full
        lda     #<not_written
        ldx     #>not_written
        bne     show                    ; always: not in page 0
@full:
        lda     #<disk_full
        ldx     #>disk_full
        bne     show                    ; always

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
; @return io_failed  FAILED_SHEET when it is not that
; ------------------------------------------------------------------------
check_magic:
        ldx     #MAGIC_LEN
@char:
        lda     text,x
        cmp     magic,x
        bne     @foreign
        dex
        bpl     @char
        dec     first_line
        jmp     empty_sheet
@foreign:
        lda     #FAILED_SHEET
        sta     io_failed
        rts

; ------------------------------------------------------------------------
; Puts a line of the file into its cell: the address, a space, then the
; contents. Other lines are skipped.
; ------------------------------------------------------------------------
read_line:
        jsr     line_parts
        bcs     @done
        jsr     enter_text
        bcc     @done
        lda     #FAILED_MEMORY          ; the rest not read
        sta     io_failed
@done:
        rts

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
; File, Save: writes the sheet, asking for a name if it has none.
; ------------------------------------------------------------------------
save_file:
        lda     name
        bne     write_named
        ; fall through

; ------------------------------------------------------------------------
; File, Save as: asks for a name and writes the sheet to that file.
; ------------------------------------------------------------------------
save_as:
        lda     #<save_as_title
        ldx     #>save_as_title
        jsr     ask_name
        bcs     not_named
        jsr     set_title
        ; fall through

; ------------------------------------------------------------------------
; Begins writing the sheet to the file named, in the place of one of
; that name. Its parts are put together once without being written, and
; counted: a part is less than a page, so their number is what the file
; takes at most (FL_ROOM), and a disk without room for it refuses the
; file before anything is written, the one there staying as it is. Then
; the first part again, which is written (wrote has the rest).
; ------------------------------------------------------------------------
write_named:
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
        jmp     @count
@counted:
        jsr     first_part
        lda     #IO_WRITE
        jmp     start
not_named:
        rts

; ------------------------------------------------------------------------
; Puts the file's first part into io_buf: the first line, and the cells'
; lines that fit with it.
; ------------------------------------------------------------------------
first_part:
        ldx     #0
        stx     next_band
        stx     resume
        stx     resume + 1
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
; a line a record, from the record the part before ended at (next_band,
; resume) on, as many whole lines as fit. The part's length is set, and
; FL_MORE: 0 when the sheet's last record is in. No band stays entered,
; as the memory may move before the next part: where it goes on is kept
; as the bytes from the band's start.
; ------------------------------------------------------------------------
fill:
@band:
        lda     next_band
        cmp     #BANDS
        bcs     @all
        .repeat BAND_SHIFT
        asl
        .endrepeat
        jsr     enter_band
        clc
        lda     cells
        adc     resume
        sta     at
        lda     cells + 1
        adc     resume + 1
        sta     at + 1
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
        sec
        lda     at
        sbc     cells
        sta     resume
        lda     at + 1
        sbc     cells + 1
        sta     resume + 1
        jsr     leave_band
        lda     #1                      ; more to come
        bne     @set                    ; always
@left:
        jsr     leave_band
        inc     next_band
        lda     #0
        sta     resume
        sta     resume + 1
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
        jmp     put_contents

; ------------------------------------------------------------------------
; The pointer as the arrow again, once the formulas are worked out.
; ------------------------------------------------------------------------
arrow:
        lda     #POINTER_ARROW
        jmp     pointer_set

; ------------------------------------------------------------------------
; Keeps the name of the document to open: doc_name is another's once the
; event is done.
; ------------------------------------------------------------------------
keep_document:
        ldx     #DOC_NAME_MAX
@char:
        lda     doc_name,x
        sta     chosen,x
        dex
        bpl     @char
        rts
        .assert NAME_MAX = DOC_NAME_MAX, error
        .assert FD_NAME_MAX >= DOC_NAME_MAX, error, "a document's name is kept in chosen"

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
        lda     file + RQ_DEVICE        ; the file's drive first
        sta     r2
        pla
        ldy     #FD_SEQ
        jsr     fd_run
        cmp     #CM_OK
        bne     not_chosen
        lda     r2                      ; the drive chosen
        ; fall through

; Makes the name in chosen the sheet's, and a drive the file's.
;
; @param A  the drive
; @return C  clear
take_chosen:
        sta     file + RQ_DEVICE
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
not_chosen:
        sec
        rts

; ------------------------------------------------------------------------
; Puts the name in the window's own title: " ", then the name.
; ------------------------------------------------------------------------
set_title:
        lda     #' '
        sta     title
        ldx     #$FF
@char:
        inx
        lda     name,x
        sta     title + 1,x
        bne     @char
        rts

; ------------------------------------------------------------------------
; Gives the window its own title back, with the File menu's commands; or
; (retitle) the title A/X, with them enabled when C is clear and disabled
; when it is set. The window is drawn again.
; ------------------------------------------------------------------------
own_title:
        lda     #<title
        ldx     #>title
        clc
retitle:
        sta     window + W_TITLE
        stx     window + W_TITLE + 1
        jsr     file_commands
        jmp     draw_window

; ------------------------------------------------------------------------
; Enables the File menu's commands, or disables them. The set in force is
; the window's only while it is selected (its commands are then changed
; as any are); else its own waits in commands. Selected under a dialog,
; what is enabled does not last: settle does it again.
;
; @param C  set to disable them
; ------------------------------------------------------------------------
file_commands:
        lda     window + V_STATE
        and     #SF_SELECTED
        bne     @in_force
        lda     commands + FILE_BYTE
        ora     #FILE_BITS
        bcc     @store
        eor     #FILE_BITS
@store:
        sta     commands + FILE_BYTE
        rts
@in_force:
        ldx     #FILE_COMMANDS - 1
@each:
        php
        txa
        pha
        ora     #CM_NEW                 ; (keeps C)
        jsr     set_command
        pla
        tax
        plp
        dex
        bpl     @each
        rts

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

        .segment "RODATA"

; The File menu's commands, from CM_NEW on (less 1, for rts), and the one
; no menu has.
menu_routines:
        .word   new_sheet - 1, open_file - 1, save_file - 1, save_as - 1
        .word   quit_calc - 1, open_kept - 1
COMMANDS = (* - menu_routines) / 2
        .assert CM_OPEN = CM_NEW + 1 && CM_SAVE = CM_NEW + 2 && CM_SAVE_AS = CM_NEW + 3, error, "commands in the routines' order"
        .assert CM_CALC_QUIT = CM_NEW + 4 && CM_DOCUMENT = CM_NEW + 5, error, "commands in the routines' order"

; What a box says of a file that was not read, or not all of it, by
; io_failed.
FAILED_READ     = 1             ; it could not be read
FAILED_SHEET    = 2             ; it is not a sheet
FAILED_MEMORY   = 3             ; no memory for all of it
FAILED_FOUND    = 4             ; it is not there
unread_lo:      .byte <not_read, <not_sheet, <not_all, <not_found
unread_hi:      .byte >not_read, >not_sheet, >not_all, >not_found
