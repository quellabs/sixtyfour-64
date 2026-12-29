# A spreadsheet for SIXTYFOUR/64 (being built)

Planned 2026-12-19. An application of our own design in the line of the
spreadsheets the C64 had (Multiplan, Calc Result, Busicalc), not a copy
of any of them.

Decided (user):

- numbers are **BCD decimals**, so that sums of money come out exact
  (0.1 + 0.2 is 0.3, as on paper), of **12 digits** (7 bytes);
- its name is **CALC64**;
- a sheet is **26 columns by 255 rows** (A to Z, 1 to 255), so a cell's
  address is two plain bytes;
- **a simple first version** (2026-12-20), below; the rest of this
  design comes after it.

## The first version

- A sheet in a window with column letters, row numbers and the cell
  cursor; the input line; numbers, text and formulas in cells.
- Formulas with `+ - * /`, unary minus, parentheses, references
  (`B7`), and the functions `SUM`, `AVG`, `COUNT`, `MIN` and `MAX` of a
  range (`A1:A10`).
- Recalculation after every change, of the formulas that depend on the
  cell changed, in passes, `#CYCLE` for a cycle; the errors `#DIV/0`,
  `#VALUE`, `#CYCLE`, `#OVER`.
- One column width for all; numbers shown with as many digits as fit.
- File: New, Open, Save, Save as, in the sheet's text format, through
  the file dialog, on the drive chosen there (drive 8 at first).
- The drawing in CALC64 itself; a `GRID` widget once a second program
  needs one.

Later: column widths and decimals, inserting and deleting rows and
columns, the other functions, CSV export, `GRID`.

Order of work: `DECIMAL` and its tests (built: `libraries/decimal.s`,
`sdk/decimal.inc`, `tests/test_decimal.s`, 38 checks); the sheet with
numbers and text, loading and saving (built: `apps/calc64.s`, checked
in VICE: typing, moving and scrolling, saving, a new sheet, opening a
sheet of more than one disk block); formulas and recalculation (built:
`apps/calc64.s`, with `tests/test_calc64.s`, 156 cases); selecting and
the Edit menu, with references moved and `$` (built: `apps/calc64.s`,
with `tests/test_calc64_clip.s`, 173 checks, and checked in VICE;
`plan.md`, *The clipboard*); a VICE test with a small budget.

The sheet as built: one column width (8), the cell's address and what it
holds on the top line (the input line, a view of its own), the column
letters under it. When not typing, the cursor keys move the cell cursor,
HOME goes to A1, DEL empties the cell, a character starts a new text for
the cell, and F1 or a click on the input line puts what the cell holds
there to edit (the text cursor at the end, or at the character clicked).
While typing, the input line is an ordinary text field with a blinking
text cursor: characters go in at the cursor (30 at most), LEFT and RIGHT
move it, HOME and CLR take it to the start and the end, DEL deletes the
character before it and INST (shift+DEL) the one under it, a click on
the input line puts it there; the line scrolls to keep it in sight when
the window is narrow. RETURN and DOWN put the text in the cell and move
down, UP puts it in and moves up, a click on a cell puts it in and goes
there, STOP drops it. What reads entirely as a number is a number
(right-aligned, `#######` when too wide), a leading `'` makes text, a
leading `=` a formula. A formula is kept in capitals without spaces
(`=sum( a1:a3 )` becomes `=SUM(A1:A3)`); one that does not read is
refused with a message, and the typing goes on where it was. Its cell
shows its value, right-aligned as a number, or its error, right-aligned
too; the top line shows the formula. Empty cells are 0 in a sum, text
there is `#VALUE`; the functions take only the numbers of their range
(an error in it is theirs), `AVG` of none is `#DIV/0`, `MIN` and `MAX`
of none 0. `(` may nest five deep. A file is a SEQ file of lines:
`64:CALC64 1`, then one line a cell (`A1 123.45`, `B2 'text`,
`C3 =SUM(C1:C2)`, the `'` only when needed); formulas' values are not saved
but worked out after loading, and a formula line that does not read
loads as text.

Selecting and the Edit menu as built: the cells between an anchor and
the cell cursor are selected and shown reversed, one cell when the two
are the same. C= with a cursor key moves the cursor alone, and so does
dragging the mouse; past an edge of the cells shown the sheet scrolls. A
cursor key alone or a click takes the anchor along. DEL empties all that
is selected. Edit has Cut (C=+X), Copy (C=+C) and Paste (C=+V). Copy
puts the cells in the clipboard twice: as text for every program (what
each cell shows, a number in full, a TAB between the cells of a row up
to its last filled one, a RETURN after each row), and as they were typed
for CALC64 itself. Paste starts at the first cell selected. A block of
CALC64's own replaces the cells it covers, and each formula's references
move as far as the formula did: `=A1+B1` a row down is `=A2+B2`. A `$`
before the letter or the number keeps that part (`=$A$1+A$2+$A2`), which
is all it does: the formula works out the same. A reference that would
leave the sheet becomes `#REF` in the formula; that reads as a reference
with no cell, and the formula's error is `#REF`. After a Cut the
references stay as they were. Text from another program goes in as if
typed, a line a row and a TAB the next column; an empty piece empties
its cell. A paste that would pass the sheet's edge, or that holds a
piece or a moved formula of more than 30 characters, is refused whole
with a message. While typing, the three commands are the input line's:
Copy and Cut take the whole line, Paste puts the clipboard's first line,
up to a TAB, in at the text cursor as far as it fits.

## What it does

- **A sheet in a window**: column letters along the top, row numbers
  down the side, a scroll bar each way. The cell cursor moves with the
  cursor keys or a click. Several sheets can be open, a window each.
- **The input line** at the top of the window shows the current cell as
  it was typed, and edits it as an ordinary text field (a blinking
  cursor, the cursor keys, DEL and INST); RETURN puts it in the cell,
  RUN/STOP leaves the cell as it was.
- **What a cell holds**: a number (`1250.75`, `-3`, `1.5E6`), text
  (anything that does not read as a number or a formula; a leading `'`
  makes digits text), or a formula: `=A1*B2+3`, `=SUM(A1:A10)/4`.
- **Formulas**: `+ - * /`, `^` to a whole power, unary minus,
  parentheses, cell references (`B7`) and ranges (`A1:C4`). Functions
  to begin with: `SUM`, `AVG`, `MIN`, `MAX`, `COUNT`, `ABS`, `INT`,
  `ROUND(x, n)`, `IF(c, a, b)` with `= <> < > <= >=`.
- **Errors in a cell** show in the cell: `#DIV/0`, `#REF` (a reference
  off the sheet), `#VALUE` (text where a number is needed), `#CYCLE` (a
  formula that needs its own value), `#OVER` (out of range).
- **Formats** per column: width (3 to 20), the decimals shown (0 to 9,
  or as needed), left or right aligned; text aligns left, numbers right
  unless told otherwise.
- **Menus**: File (New, Open, Save, Save as, Export CSV, Close), Edit
  (Cut, Copy, Paste of a cell or a range, Clear, Fill right, Fill down),
  Sheet (Column width, Decimals, Insert/Delete row or column, Go to,
  Recalculate).
- **Copying a formula** moves its references with it, as people expect
  (`=A1+1` copied one row down becomes `=A2+1`); `$` keeps a part fixed
  (`=$A$1+1`).

## Numbers: BCD decimal

A number is 7 bytes, a floating decimal as on a pocket calculator:

| Byte | What |
|---|---|
| 0 | bit 7 the sign; bits 0-6 the exponent, excess 64 (10^-64 to 10^63) |
| 1-6 | 12 digits, two to a byte (packed BCD), the first one not 0 unless the number is 0 |

- 12 significant digits: whole amounts up to 999 999 999 999 exactly,
  and money to the cent up to 9 999 999 999.99.
- The 6510 adds and subtracts BCD itself in decimal mode (`sed`), a byte
  for two digits; multiplication is repeated addition per digit, and
  division repeated subtraction per digit, as by hand. Rounding is half
  away from zero, to 12 digits.
- From and to text: digits, a point, `E` and an exponent; shown in the
  column's decimals, rounded, with `#OVER` filling the cell if it does
  not fit.
- The code is a library, `DECIMAL` (see *Libraries* in `plan.md`), so
  the calculator and other programs can use it too: add, subtract,
  multiply, divide, compare, from text, to text (as many digits as fit
  a width, rounded; with an exponent when the whole part does not fit)
  and from a byte (for `AVG`'s count). Built: 1.8 KB on the disk,
  packed. Rounding to a number of decimals and the whole part come
  with the column formats.

**A system fix this needed first** (done 2026-12-19): the 6510 does not
clear decimal mode when an interrupt comes, so the system's IRQ and NMI
handlers (and so the extensions' interrupt routines they call) start
with `cld`; the flag comes back by itself with `rti`.

## Cells in memory

Only cells with something in them take memory (a sparse sheet).

- **The sheet**: 26 columns (A to Z) by 255 rows, so a cell's address
  is two bytes: its row, then its column.
- **A cell** is a record: its address (2), its kind (1), its length (1),
  then by kind: a number (7); text (its characters); a formula (its
  value, 7, its status, 1: ok, an error or out of date, then its text
  with the `=`). 11 bytes for a number, 4 plus the text for text, 14
  to 43 for a formula: always under 256, as the record mover needs.
- **The records** are kept in order of address (row, then column) in
  bands of 4 rows, each band a handle from the system's allocator,
  marked swappable; a column's cells are found by a search in their
  band, and moving through the sheet row by row, as recalculation and
  the drawing do, reads them in order. A band's handle is taken with
  its first cell and grows by 128 bytes at a time with the kernel's
  `mem_set_size`, which keeps what it holds; a new sheet gives them all
  back. A band is entered (locked, its address read) before its records
  are read or changed and left (unlocked) after; CALC64 counts the
  enterings, so a band entered twice stays locked until left twice.
  None stays entered between events.
- **How many**: without an REU, what the code leaves of the heap holds
  a few hundred filled cells. With the REU (step 9) the bands not in
  use wait there while memory is short, so the whole sheet, 26 by 255,
  fits: a band of 4 rows of 26 numbers is about 1.2 KiB, small enough
  for the gaps the code leaves.

## Formulas

- **Kept as text** (built so, instead of the tokens first planned): on
  RETURN the formula is read once to see that it reads, then kept in
  capitals and without spaces. Recalculation reads the text again each
  time; it is short, and showing, editing and saving it need nothing
  more.
- **Evaluation** is by recursive descent over the text (expression,
  term, factor), the values on a stack of their own in memory, not the
  6510's; `(` may nest five deep, so the 6510's stack stays safe. The
  first error met, left to right, is the formula's.
- **A range** is walked once in the sorted records, from its first
  corner (either corner may be typed first). `COUNT` counts in 16
  bits, so all 6630 cells of a sheet count right.
- **References are relative when a formula is copied,** `$` parts
  absolute (`$A$1`, `A$1`, `$A1`): a paste reads the formula once more
  and writes each reference anew, moved. `#REF` stands for one that left
  the sheet.

## Recalculation

Built in passes (instead of the natural-order chain first planned):
after a change to a cell the formulas that depend on it are marked out
of date, after loading all of them. Then passes go over the records in
order: a formula whose cells and ranges hold no formula out of date is
worked out and marked up to date; one that needs a formula out of date
waits for the next pass. When a pass works none out, those still out of
date are in a cycle or behind one, and get `#CYCLE` (a range holding its
own formula is a cycle too). Nothing recurses across cells, so a long
chain cannot overflow the 6510's stack; a chain written backwards takes
a pass a cell.

After loading, and when a change is followed too far, every formula is
marked out of date. After a change to one cell only the formulas that
depend on it are (built 2026-12-21): each band keeps a box, the cells
the ranges of its formulas reach, all in one, made anew by a whole
recalculation and grown as formulas are typed in. The changed cell goes
into a queue; each band whose box holds it is looked through, and its
formulas whose ranges hold the cell (read again for their ranges only,
no cell read) are marked out of date and their cells queued in turn.
Past 32 cells queued, everything is worked out again. The passes then
pass by the bands with no formula out of date.

A range's function does only what it needs per cell: `SUM` and `AVG`
add, `MIN` and `MAX` compare, and the numbers are counted as a 16-bit
whole number, made a decimal once at the end (`COUNT`, `AVG`). Each
DECIMAL call costs some thousands of cycles; before, every cell had two
compares and two adds.

## Screen

- With 40 columns of text, the window shows the row numbers (4
  characters) and three or four columns of 8; a cell wider than its
  column is cut, a number that does not fit shows `####`.
- The scroll bars move the cells shown and leave the cell cursor where
  it is; when the cursor moves, it comes in sight again.
- **A widget, `GRID`**: the rows and columns with headers, the cursor,
  scrolling and drawing only what changed. It asks the program for a
  cell's text and colour, so a database or a hex viewer can use it too.

## Files

- **The sheet's own format**: a SEQ file of text lines, one a cell,
  `A1 123.45`, `B2 'Total`, `C3 =SUM(C1:C2)`, after a first line naming
  the format and its version, and a line per column format. Readable
  and fixable in the notepad.
- **Export**: CSV, the values only (what the cells show), so the data
  can leave the machine.

## Order of work

1. The libraries step (`plan.md`), as `DECIMAL` and `GRID` need it.
2. `cld` in the interrupt handlers (done).
3. `DECIMAL` with unit tests under sim65 (sums of money, rounding,
   division, text both ways, the edges of the range).
4. `GRID` and a sheet that holds only numbers and text; load and save.
5. Formulas, the functions, recalculation, the errors.
6. Formats, copy and paste with references moved (built), insert and
   delete of rows and columns, CSV export.
7. A VICE test: a household budget typed in, saved, loaded, changed.

## Decisions (step 0)

Taken 2026-12-20 (user): the name CALC64; the sheet 26 by 255; the
functions SUM, AVG, MIN and MAX in the first version; 12 digits.
