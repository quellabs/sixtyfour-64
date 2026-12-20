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
- Formulas with `+ - * /`, parentheses, references (`B7`), and the
  functions `SUM`, `AVG`, `MIN` and `MAX` of a range (`A1:A10`).
- Recalculation in natural order after every change, `#CYCLE` for a
  cycle; the errors `#DIV/0`, `#VALUE`, `#CYCLE`, `#OVER`.
- One column width for all; numbers shown with as many digits as fit.
- File: New, Open, Save, Save as, in the sheet's text format, through
  the file dialog (drive 8 for now).
- The drawing in CALC64 itself; a `GRID` widget once a second program
  needs one.

Later: column widths and decimals, copy and paste with references moved
(`$`), inserting and deleting rows and columns, the other functions,
CSV export, `GRID`.

Order of work: `DECIMAL` and its tests (built: `libraries/decimal.s`,
`sdk/decimal.inc`, `tests/test_decimal.s`, 38 checks); the sheet with
numbers and text, loading and saving (built: `apps/calc64.s`, checked
in VICE: typing, moving and scrolling, saving, a new sheet, opening a
sheet of more than one disk block); formulas and recalculation; a VICE
test with a small budget.

The sheet as built: one column width (8), the cell's address and what it
holds on the top line, the column letters under it. Typing starts an
edit; RETURN puts it in the cell and moves down, the arrows put it in
and move, STOP drops it, DEL takes a character off or empties the cell,
F1 edits what the cell holds. What reads entirely as a number is a
number (right-aligned, `#######` when too wide), a leading `'` makes
text. A file is a SEQ file of lines: `CALC64 1`, then one line a cell
(`A1 123.45`, `B2 'text`, the `'` only when needed).

## What it does

- **A sheet in a window**: column letters along the top, row numbers
  down the side, a scroll bar each way. The cell cursor moves with the
  cursor keys or a click. Several sheets can be open, a window each.
- **The input line** at the top of the window shows the current cell as
  it was typed; RETURN puts it in the cell, ESC leaves the cell as it
  was.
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
  cached value, 7, then the formula as tokens). About 12 bytes for a
  number, 10 plus the text for text, 20 to 40 for a formula.
- **The records** are kept in order of address (row, then column) in
  one handle from the system's allocator, a column's cells being found
  by a search; moving through the sheet row by row, as recalculation
  and the drawing do, reads them in order. The handle starts at 512
  bytes and grows by 512 at a time with the kernel's `mem_set_size`,
  which keeps what it holds; a new sheet gives it back its first size.
  As a handle it may move between events, so its address is read again
  at the start of each.
- **How many**: the application's code is about 8 KB, the libraries are
  shared; what remains of the heap holds roughly 1000 to 1500 filled
  cells. With the REU (step 9) the records can live there and the sheet
  can grow.

## Formulas

- **Typed as text, kept as tokens**: on RETURN the formula is read into
  a short postfix form (a number, a reference, a range, an operator, a
  function with its argument count), so recalculation reads no text.
  The text is made again from the tokens to show or edit it; spaces are
  not kept.
- **References are relative** in the tokens (so many rows and columns
  from the cell itself), which makes copying a formula a plain copy;
  `$` parts are stored as absolute.
- **Evaluation** uses a stack of numbers in memory, not the 6510's own
  stack.

## Recalculation

After every change, every formula cell is marked out of date, then each
in turn is worked out: when it needs a cell that is out of date, that
one is worked out first (natural order, as later spreadsheets do it).
A cell being worked out is marked busy; meeting a busy cell means a
cycle, and the cells in it get `#CYCLE`. The chain of cells waiting on
each other is kept in a list in memory, not on the 6510's stack, so a
long chain cannot overflow it.

Later, if it is slow on big sheets: only the cells that depend on the
changed one are marked out of date.

## Screen

- With 40 columns of text, the window shows the row numbers (4
  characters) and three or four columns of 8; a cell wider than its
  column is cut, a number that does not fit shows `####`.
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
6. Formats, copy and paste with references moved, insert and delete of
   rows and columns, CSV export.
7. A VICE test: a household budget typed in, saved, loaded, changed.

## Decisions (step 0)

Taken 2026-12-20 (user): the name CALC64; the sheet 26 by 255; the
functions SUM, AVG, MIN and MAX in the first version; 12 digits.
