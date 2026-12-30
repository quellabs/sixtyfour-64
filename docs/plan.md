# Plan: SIXTYFOUR/64, a Turbo Vision OS for the real C64

Status: steps 1 to 7 (the skeleton through the shell and its
applications), the boot loader, the libraries (with packed programs),
the REU and the RAM disk of step 9 and the split of step 10 (the kernel
and the desktop apart) built; the spreadsheet (`docs/spreadsheet.md`) and
the clipboard under way; step 8 (real hardware) and swapping applications
(step 9) are plan, and so is *Robustness*, from a review on 2026-12-26.
Each part says what of it is built.

An operating system for the real Commodore 64 whose user interface is
Turbo Vision: a desktop with windows you can move, size, zoom and close,
a menu bar at the top, and dialogs with buttons, input lines, check boxes,
radio buttons and lists. It is written in 6510 machine code and runs in
the VIC-II's text mode, 40 by 25 characters.

The menu bar works as on the Apple Lisa and the Macintosh, not as in
Borland's Turbo Vision: it shows the menus of the window that is active,
and changes when another window becomes active. With no window active it
shows the system's own menus.

The C and BASIC ports in [SIXTYFOUR OS](https://github.com/quellabs/sixtyfour-pc)
(`src/tvision`, `disk/BASIC/TVISION`,
[docs/tvision.md](https://github.com/quellabs/sixtyfour-pc/blob/master/docs/tvision.md)) are the reference for how views, groups,
events and commands behave. The C64 version keeps that design and cuts
everything a 1 MHz machine with 64 KiB cannot afford. Nothing of the C
code is translated line by line: the data layouts and the drawing are
designed for the 6510 from the start.

## An earlier attempt, and what it teaches

[quellabs/c64](https://github.com/quellabs/c64) was a graphical system
for the C64 in hires bitmap mode, written in Signalize, a language of
our own with a compiler in PHP. It was given up because it was too slow,
and the compiler is not continued: making it generate tight 6510 code
proved very hard. This plan is written in assembly for that reason.

**Why it was slow:** every pixel went through `plot_pixel`, which checked
16-bit bounds, loaded its window's record, tested the point against each
of up to eight occlusion rectangles with `PtInRect`, and then jumped
through a callback to plot it, into an 8,000-byte bitmap. A window's
worth of pixels is tens of thousands of such calls. This plan avoids
each part of that:

- text mode: 1,000 cells instead of 64,000 pixels, a character one byte;
- clipping a row once against the views in front, as `writeView` does,
  and copying the visible runs whole, instead of testing every point;
- 8-bit coordinates: 40 by 25 fits in a byte.

**What is borrowed from it:**

- **The 1351 mouse driver** (`mouse_driver`), the basis of the `1351`
  extension
  (step 3). Its decoding is right and works well: the difference of two
  pot readings modulo 128, the noise bit dropped, a step of -1 ignored as
  jitter, and acceleration above a threshold. What changes:
  - it becomes the extension's `interrupt` entry instead of chaining
    through `$0314`, which is gone with the KERNAL;
  - the sprite pointer moves from `$83F8` (VIC bank 2) to `$C3F8`;
  - the position stays in pixels, for a smooth pointer, but events carry
    cells (`x/8`, `y/8`), and moves and buttons go into the event queue
    instead of only moving the sprite;
  - two fixes: the button routine writes `$FF` to `$DC02`, which is
    port A's direction register, not port B's as its comment says; and
    the SID reads the paddle lines of the port that CIA 1's port A bits
    6 and 7 select, which the keyboard scan also writes. So the IRQ
    selects the mouse's port, reads `$D419` and `$D41A`, and only then
    scans the keyboard, and the port stays selected for the 512 cycles
    the SID needs to read it again.
- **The keyboard scan** (`keyboard_driver`) as a starting point (step 1):
  the table-driven scan of the 8 by 8 matrix, the shift test and the
  table of special keys. It needs more than it has: several keys at once
  and key-up events, auto-repeat, C= as a modifier, and screen codes in
  place of ISO-8859-15.
- **The rectangle routines** (`IntersectRect`, `UnionRect`, `PtInRect`,
  `IsRectEmpty`, `InflateRect`, `MoveRect`), whose logic is Turbo
  Vision's `TRect` (`intersect`, `union`, `contains`, `grow`, `move`).
  Rewritten for signed 8-bit coordinates (step 2), as windows may hang
  over the screen's edge, they become much smaller and faster.
- **Small pieces:** `detect_video_standard` for PAL and NTSC (built as `find_rate`),
  `disable_basic_rom`, and the virtual registers `r0` to `r3` in zero
  page, the same idea as this plan's calling convention.

**Not borrowed:** the bitmap graphics library and the occlusion lists
(bitmap machinery that text mode does not need), and the fixed array of
four windows (Turbo Vision's linked views have no such limit).

## The machine, and what follows from it

- **The CPU:** a 6510 at about 1 MHz (985 kHz PAL, 1.02 MHz NTSC); 19,656
  cycles a PAL frame. Three 8-bit registers, a 256-byte stack, 16-bit
  pointers only in zero page. Every routine has a cycle budget.
- **Memory:** 64 KiB of RAM, with the BASIC ROM, the KERNAL ROM, the
  character ROM and the I/O chips banked over parts of it (`$01`). The
  system banks out both BASIC and the KERNAL, and keeps only the I/O
  chips in (`$01` = `$35`). It brings its own disk routines, keyboard
  scan and interrupt vectors.
- **The screen:** 1,000 bytes of screen codes, and 1,000 colour nibbles in
  colour RAM at `$D800`, which cannot move. In standard text mode each cell
  has its own **ink** colour, but the **paper** (`$D021`) is one colour for
  the whole screen. That is the biggest difference from Turbo Vision, which
  gives every cell a background of its own (see "Colours").
- **The character set:** 256 screen codes; codes 128 to 255 are drawn
  reversed by convention, so there are 128 shapes. A character set of our
  own (2 KiB) holds the frames, scroll bars, check marks and desktop
  pattern that PETSCII lacks.
- **The mouse pointer:** a hardware sprite. Moving it draws nothing.
- **Input:** the keyboard matrix through CIA 1, the 1351 mouse through the
  SID's pot registers, or a joystick in port 2 moving the pointer (the
  pointing devices through extensions, below).
- **Disks:** the 1541 and its kin on the serial bus: slow, so programs and
  resources are loaded seldom and kept small.

## Colours: one paper colour, ink or reversed per cell

In text mode a cell can be either:

- **normal:** ink colour C (from colour RAM) on the paper colour P; or
- **reversed:** the same shape with bit 7 of its screen code set, drawn in
  the paper colour P on a field of colour C.

So every cell shows P and one other colour C, in either order. Turbo
Vision's classic theme (white on blue windows on a grey desktop, black on
grey menus) cannot be shown that way. The theme is the C64's own
start-up colours (decision of step 0):

- paper **blue**, border light blue; window contents light blue on blue,
  white for what stands out;
- the menu bar blue on light blue (reversed, C light blue), a chosen menu
  item blue on white (reversed, C white);
- an active window's title bar blue on white (reversed, C white), an
  inactive one light blue on blue;
- buttons blue on light blue (reversed), the default one blue on white;
  a selected item in a list reversed the same way;
- the desktop a pattern in light blue on blue.

A theme is a table of colour C and normal or reversed for each kind of
cell (frame active, frame inactive, menu, menu chosen, button, button
default, input line, selected list item, shadow, ...). Turbo Vision's palette
chains (each view mapping its colours onto its owner's) are dropped: a
view takes its kinds of cell straight from the theme.

### Drop shadows

Windows, dialogs and menu boxes keep Turbo Vision's drop shadow, one
column right of the view and one row below it, offset by one (`sfShadow`).
On an 80-column screen Turbo Vision uses two columns, because its cells
are twice as tall as wide; the C64's cells are square, so one column looks
the same.

A shadow cannot darken a cell's background, because the background is
the shared paper colour, and making only the ink darker would leave a
shadow over plain paper (a space) invisible. So a cell in a shadow is
drawn **reversed, in the theme's shadow colour (black)**, keeping its
shape:

- a normal cell (ink C on paper) becomes its shape in paper colour on a
  black field: text under a shadow stays readable, blue on black, and
  empty paper becomes solid black;
- a reversed cell (paper on C) keeps its shape, on black instead of C.

Shadows are drawn the way Turbo Vision 1.0 drew them, while cutting a row
against the views in front: where a view in front covers the row with
its body, nothing is written; where it covers it only with its shadow,
the row's cells are written with the shadow's rule above. A shadow is part
of its view's place when the view is marked for drawing again
(`tv_mark_view` takes the shadow in, as in the C port).

Extended colour mode (four papers, but only 64 shapes) and the multicolour
modes (4 by 8 pixel characters) were considered and dropped: too few
shapes, or too few columns.

## What stays from Turbo Vision

- **Views and groups:** a view has a place and size in its owner, state
  flags, options and an event mask; a group holds views in front-to-back
  order; the current view of each group, focus, and selecting a view by
  click or key.
- **Events:** key, mouse down, mouse up, mouse move (while a button is
  held), mouse auto-repeat, command, broadcast; positional events to the
  view under the mouse, focused ones down the chain of current views, and
  the pre- and post-process phases for menus and default buttons.
- **Commands:** 8-bit command numbers, a command set that enables and
  disables them (32 bytes), and `cmCommandSetChanged`.
- **Modal views:** `execView` runs a dialog until a view ends it with a
  command.
- **The desktop and windows:** a frame with a title, window number, close
  box and zoom box; moving by dragging the title; sizing by dragging the
  corner; zooming; closing; ALT+number becomes C=+number.
- **Menus:** the menu bar, pull-down menu boxes, submenus one level deep,
  shortcut letters, keys shown beside items, separator lines, disabled
  items.
- **Controls in the system:** button (with default button), static
  text, label (which selects its control), input line (with scrolling
  within its width), check boxes, radio buttons, and a message box.
- **Controls as widgets:** scroll bar, list viewer and list box, and the
  file dialog, are loaded from files when an application needs them
  (see "Widgets" below).
- **Drawing only what changed,** in up to four parts of the screen, as
  the C port does now (`tv_mark_dirty`), and not drawing views hidden
  behind one that covers the part.
- **Drop shadows** under windows, dialogs and menu boxes (see "Drop
  shadows" above).

## What goes, or changes

- **The menu bar follows the active window** (below). Turbo Vision's one
  menu for the whole program, with commands disabled where they do not
  apply, goes.
- **The status line** goes. Its keys move into the menus, as on the Mac;
  25 rows are too few to give one away. A window or the shell may still
  show a line of its own.
- **Palettes** go (see "Colours").
- **Streams, resources, collections, validators, history lists, the help
  system, `TOutline`, `TColorDialog`, `TEditor` in the core** go. A small
  text editor can be an application.
- **The file dialog** becomes a simple one for a disk drive's directory:
  one list of names (16 characters), the drive number, and an input line.
  It is a widget, with the list box it is made of.
- **Writing to the screen:** the C port paints into a screen buffer and
  copies it out. On the C64 that would cost 2 KiB and a copy. Borland's
  Turbo Vision 1.0 wrote straight into video memory instead, cutting each
  row against the views in front (`TView::writeView`): no buffer, no
  drawing over a cell twice, so no flicker. The C64 version does that.
- **Moving a window** draws only its outline while the mouse button is
  held, as the Mac did, and moves the window when it is let go. The
  outline is the cells along the window's edge reversed, as the Mac drew
  it in XOR; reversing them again puts them back, so nothing is saved.
  The outline has no shadow; the window gets its shadow back where it is
  let go.
- **Menus save what is under them:** a pull-down menu saves the cells it
  and its shadow cover (characters and colours, at most a few hundred
  bytes) and puts
  them back when it closes, so the windows under it are not drawn again.
  Everything else is redrawn, not saved.
- **Coordinates and sizes** are bytes: x and y signed (a window may hang
  off the screen), width and height unsigned.

## The menu bar, Lisa and Mac style

- At the left is always the **system menu**, a ≡ shape: About, the
  applications that are running (choosing one brings its frontmost window
  forward), and Quit for the active window's application. The shell is
  not listed (the user's decision, 2026-12-23): it is an application, but
  to the user it is the desktop.
- After it come the menus of the **active window**. A window carries a
  pointer to its menu list; an application gives its windows menus when
  it makes them, and windows of one application may share a list.
- **When another window becomes active** (`cmReceivedFocus` reaching the
  desktop), the menu bar takes that window's menus and draws itself
  again: one row, 40 cells. With no window active it shows the shell's
  menus (File, View, Special, in the Finder's manner).
- **A menu command goes to the active window first,** down its chain of
  current views, then to the desktop and the system, as Turbo Vision's
  focused events do. A window with no handler for it lets it pass on.
- **Commands are enabled per window:** each window's command set is the
  one in force while it is active, so a menu shows Cut and Paste greyed in
  one window and not in another without the application doing anything
  when focus moves.
- **Mouse:** press on a title and drag down to an item and let go, as on
  the Mac; or click a title and click an item, as in Turbo Vision. Both
  work.
- **Keyboard, Mac style** (decision of step 0): F1 opens the menu bar
  (Turbo Vision's F10); the cursor keys and RETURN choose; C=+letter is
  an item's shortcut, as the Command key was on the Mac; RUN/STOP closes
  a menu or cancels a dialog, as ESC does in Turbo Vision.

The system's own actions are C= shortcuts shown in its menus, as on the
Mac, and F2 to F8 are left to applications:

| Keys | What |
|---|---|
| F1 | the menu bar |
| C=+W | close the window |
| C=+Q | quit the active window's application |
| C=+M | zoom |
| C=+number | window number 1 to 9 |
| ← and SHIFT+← | next and previous control in a dialog (the C64 has no TAB key) |
| RUN/STOP | cancel: close a menu, a dialog's Cancel |

Windows are moved and sized with the mouse only, and there is no key for
the next window: a window comes forward by a click or C=+its number
(user's decisions in step 4).

The system numbers the windows (user's decision, 2026-12-26). An
application's window gets the lowest number from 1 to 9 that no window
on the desktop has as it opens (`open_window`), and gives it up as it
closes; one that opens while all nine are taken has none, and neither
have dialogs and the About window. Until then an application wrote the
number into its window's declaration, as a Turbo Vision program passes
it to `TWindow`. That fits one program that owns the desktop. Here
`FILER` took 1 to 5 for its drives and `NOTEPAD` 5 for itself, so the
RAM disk's window and `NOTEPAD`'s shared a key, and the applications
that took none (`CALC64` among them) had no key at all. `FILER` knew a
window's drive by its number; it keeps that in a byte of its own now.
The window macros have no number any more. `tests/test_numbers.s`
checks it (49 checks).
As ← moves between controls, an input line takes the underscore as
SHIFT+minus, which the keyboard table maps to it.

## Memory

With BASIC and the KERNAL banked out, all of the RAM is the system's
except where the I/O chips sit. The VIC-II sees one 16 KiB bank; the
system puts the screen and its character set in bank 3:

| Address | What |
|---|---|
| `$0002`–`$00FF` | zero page ([its layout](zero-page.md)): the kernel's to `$5F`, the main program's from `$60` (the desktop's to `$6F`, programs' from `$70`) |
| `$0100`–`$01FF` | the stack |
| `$0200`–`$03FF` | the KERNAL's work area during the start (the copier runs at `$0340`); after it, the heap's first free block |
| `$0400`–`$04FF` | the kernel's jump table (with the main program's room a fixed block of the system's, its header at `$03FA`) (the old screen at `$0400` is free, as the screen moves to bank 3) |
| `$0500`–`$07FF` | the main program's room (step 10): the desktop's jump table, its class tables at `$0600`, its draw buffer at `$06C0` |
| `$0800`–`$C7FF` | the heap (from `$0200` after the start): the main program (`DESKTOP`, 16 KiB), extensions, libraries and applications, 48 KiB, round the screen and the pointer's sprite (`$C000`–`$C43F`, a fixed block of the system's). During the start, the kernel's start code (`BOOT`, 2.7 KiB) sits at `$A500`, and the boot loader above it; both become the heap's at the start's end (2026-12-20; the kernel's first part, its code and data, was at `$0800`–`$11FF` before) |
| `$C000`–`$C3E7` | screen RAM (sprite pointers at `$C3F8`), in the heap's system block |
| `$C400`–`$C43F` | the mouse pointer's sprite, in the same block; after it, to `$C7FF`, the heap |
| `$C800`–`$CFFF` | the character set |
| `$D000`–`$DFFF` | I/O and colour RAM; under them 4 KiB of the system's data (below) |
| `$E000`–`$FFF9` | the kernel: its code, constant data, data and variables (`HIBSS`, `BSS`), where the KERNAL ROM was (0.8 KiB free) |
| `$FFFA`–`$FFFF` | the NMI, reset and IRQ vectors, now in RAM: the system's own |

**The RAM under the I/O chips** can only be reached with the chips banked
out (`$01` = `$34`), with interrupts off for the moment, as the
interrupt handler needs the chips. So it holds data the system copies in
and out now and then, never code and nothing the interrupt touches:

- the save-under for menu boxes and their shadows, and for the outline
  while a window is dragged;
- the list of running applications;
- the snapshots of swapped-out applications' windows that are on the
  screen, while the REU is busy (step 9);
- a cache of the last directory read from each drive.

None of these is there yet: nothing uses this RAM (2026-12-29). What it could
do is in *Idea: more memory for applications*.

The second part of the system, at `$E000`, is code like the first; the
VIC-II's bank 3 covers it too, but the VIC only shows what its registers
point at, so that costs nothing. The program that starts the system is
loaded at `$0801` by the KERNAL, still banked in then, loads the rest,
writes the second part into the RAM under the KERNAL ROM (writes go to
the RAM even while the ROM is in), sets the vectors and banks the ROMs
out.

The area from `$0800` (`$4E00` before step 10, `$1300` before 10g, `$1200` and `$1000` before the kernel's variables, then its code and data, left it) is one heap of blocks, as the first Macintosh's
(built in step 7a, `src/kernel/memory.s`). Each block has a header of 6 bytes:
its size, its kind (free, fixed or a handle's), whether it is locked,
purgeable or never moved, its owner (the system, an extension or an
application), and for a handle where its master pointer is. There is no
page table: a block says whose it is. Extensions take theirs at start
and keep them. An application has three kinds of memory:

- **Its code**, with its class tables and constant data, in a handle
  whose data starts a page (the o65 loader relocates by pages), never
  moved by compacting; the system may move it after loading (see
  *Applications*, step 7h).
- **Fixed blocks** for its views and its variables, which point at each
  other (owner, next, previous) and so must stay where they are: first
  fit with a 2-byte header, as a plain heap.
- **Handles** for its data, as on the first Macintosh: the application
  keeps a handle, the address of a *master pointer* the system keeps, and
  reaches the block through it. So the system may **move** a block, to
  close the gaps that loading and quitting applications leave, and
  change only the master pointer. A block may also be **purgeable**: the
  system may throw it away when memory runs short and set its master
  pointer to 0, and the application loads or builds it again when it
  needs it (a resource, a menu list, a directory listing, a cached file).
  The first Macintosh, with 128 KiB, managed its memory this way.
- **The rule that comes with handles:** while an application works with a
  block's address, the block must not move. It **locks** the handle
  (a flag in the master pointer's entry) for as long as it uses the
  address, and unlocks it after. The system moves and purges blocks only
  inside its own calls that allocate, never in the middle of an
  application's code, so a handler that makes no such call between
  reading the master pointer and using it needs no lock.
- Master pointers sit in groups of 16, each group a fixed block of the
  system's: 4 bytes each, the block's data address (0 once purged), the
  owner, and when the handle was last locked. A handle stays valid until
  it is disposed of, through moves and purges.
- **One allocator for everything:** applications' blocks and handles,
  the code of applications, extensions and widgets, and the system's own
  buffers all come from this one allocator and go back to it; nothing
  keeps memory of its own beside it (user's decision). Its one rule for
  purgeable blocks holds for all of them: when an allocation finds no
  room, it moves blocks to close gaps, then throws away purgeable ones,
  the one used longest ago first, until there is room. (So a block
  carries a mark of when it was last used; how, is settled in step 7a.)

**Size budget for the system,** to be measured after every step:

| Part | Budget |
|---|---|
| start-up, IRQ, NMI and reset vectors, banking, theme | 1 KiB |
| drawing: writing rows, cutting against views in front, shadows, dirty parts | 3 KiB |
| views, groups, events, commands, focus, modal views | 3.5 KiB |
| keyboard, the pointer sprite | 1 KiB |
| extensions: loading, tags, matching drives, requests and their pieces, the interrupt chain, files and devices through them | 1.5 KiB |
| desktop, windows, frame, moving and sizing | 2.5 KiB |
| menu bar and menu boxes | 2.5 KiB |
| controls: button, static text, label, input line, check boxes and radio buttons | 3 KiB |
| message box | 0.5 KiB |
| widgets: loading, sharing, counting their users | 0.5 KiB |
| heap, strings, jump table | 1 KiB |
| handles: moving, locking and purging blocks | 1 KiB |
| applications: pages, loading, relocating and moving code, the list, quitting | 2 KiB |
| the shell: directory window, starting applications | 2 KiB |
| **total** | **25 KiB** |

Extensions and widgets are not in this table: they are loaded into the pages from
`$4E00`, and only the ones the machine needs. The usual set, the standard
serial bus extension and a 1351 mouse, takes about 2 KiB. Swapping to a RAM
Expansion Unit (step 9, about 1 KiB) is loaded the same way, only when an
REU is there.

## Objects in machine code

- **A view** is a record: a pointer to its class's table (2 bytes), owner,
  next and previous view (2 each, so a group can be walked from back to
  front without a stack array), origin and size (4), state, options and
  event mask (1 each), the cursor (2), help or command data (2): about 20
  bytes. A class's own fields follow, as the C port's structs extend
  their base's.
- **A class's table** has the entry points `draw`, `handleEvent`,
  `setState`, `changeBounds`, `valid` and `shutdown`, with the base
  class's entries copied in where a class does not override them. A call
  reads the entry with `LDA (class),Y` into a zero-page vector and jumps
  through it with `JMP (vector)` (the 6510 has no indexed indirect jump;
  the vector must not lie across a page boundary, `$xxFF`).
- **Calling convention:** the view being worked on in a zero-page pointer
  (`self`), the event in a fixed zero-page record, small arguments in A,
  X and Y. Every routine says in its header which registers and zero-page
  bytes it changes.
- **The jump table:** applications call the system through a table at a
  fixed address (`$0400` onwards: `JMP` entries), as the KERNAL does at
  `$FFxx`, so the system can change without breaking them. Its entries
  are listed once, in `sdk/jumptab.inc`: the system makes the JMPs from
  the list, programs the addresses. The zero page programs share (`r0`
  to `r3`, `self`, the event) sits at fixed addresses from `$02`.

## Applications

Several applications run at once, with their windows side by side on one
desktop.

- **Running together through the event loop.** Turbo Vision is driven by
  events: an application is its windows, their views and their handlers,
  and the system's one event loop calls whichever view an event is for.
  So running several at once needs no task switching, no second stack and
  no timer taking the CPU away: each handler does its work and returns.
  Work that takes long (copying a file, sorting a list) is done in pieces,
  a piece each time the system is idle (Turbo Vision's `idle`), so the
  other applications keep going.
- **Every window belongs to an application:** a byte in the window record
  says which. Quitting an application asks its windows whether they may
  close (`valid(cmQuit)`, for unsaved work), closes them, and frees every
  block and handle of its number.
- **Loading anywhere:** the free room differs from one load to the next,
  so applications are relocatable. ld65 writes them in the o65 format
  (code with a table of the addresses in it, `cfg/program.cfg`), and the
  loader (`src/io/o65.s`) puts the text (code and constant data, the tag
  first) in a code handle starting a page, the data and the bss in one
  fixed block, and fixes the addresses as it reads them. It reads a byte
  at a time through a routine it is given, so the same loader reads from
  memory, from the KERNAL at start and from a drive. Programs have no
  zero page of their own and leave no references open: they reach the
  system through the jump table, and share its zero page at fixed
  addresses (`sdk/sixtyfour.inc`).
- **Moving after loading,** within limits, as the Macintosh moved its
  applications' code segments while their globals stayed put. The system
  keeps an application's relocation table (in a purgeable block: if it is
  thrown away, it is read again from the file), so it can move the
  application's **code** to other pages and fix its addresses again:
  - addresses inside the code and its class tables are in the table;
  - the class pointer in each of its views, and the routines it gave the
    system (its `idle`, its entry points), the system knows of and fixes;
  - the rule for application writers: no address of its own code is
    kept in its variables. It names actions by command numbers and
    behaviour by class tables, as Turbo Vision already does.

  Its **views and variables** do not move: the system cannot tell which
  of their bytes are addresses. They are usually the smaller part, and
  its **data in handles** moves anyway.
- **When code moves:** only between events, when none of the
  application's code is running or on the stack (not while it has a
  modal dialog open). The system moves code to close gaps when an
  application quits, so a large one still finds room; and with an REU,
  code coming back from it goes to whatever pages are free (below).
- **An application file** starts with a header: its name, the jump table
  version it needs, its sizes, and two entry points: `init` (make its
  windows and menus) and `quit`.
- **Zero page:** an application uses the system's scratch bytes only
  and `$70` to `$FF` inside a handler ([the layout](zero-page.md)).
  Nothing of its own lives in zero page between events,
  so no zero page is saved or swapped.
- **Switching:** clicking any window of an application, the window keys,
  or the system menu's list of running applications; the menu bar follows
  the window that becomes active.
- **Modal dialogs** stop every application while they are open, as on the
  first Macintosh: `execView` runs a second event loop on the one stack.
  Dialogs that stop only their own window (the Mac's later sheets) are a
  possible later addition.
- **Small programs** (calculator, notepad, clock, key caps) are
  applications like any other; there is no separate kind of desk
  accessory.
- **The shell** is an application that is always running: a window per
  disk drive with the directory as a list, double click or RETURN to start
  a program, and menus to format, rename, delete and copy.
- **No protection:** the 6510 cannot keep an application out of another's
  memory or the system's. RUN/STOP+RESTORE (the NMI) is the way out of a
  hung or broken application: the system ends the active window's
  application, frees its windows and pages, and draws the screen again,
  as CTRL+ESC ends a program on SIXTYFOUR OS.
- **How many fit** depends on their size: 28.5 KiB, less about 2 KiB of
  extensions, holds the shell's data, an editor of 8 KiB and a few small
  tools of 1 to 2 KiB. Purgeable blocks stretch that; with an REU,
  applications that are not in use make room (below).

### Timer events (built 2026-12-23)

(Decided with the user, 2026-12-23.) An application gets an event only
when the user does something, or a request of its own is done, so
nothing in it moves by itself. A timer event changes that, for windowed
applications (a clock) and full-screen ones (falling blocks) alike.

- An application asks for one every so many frames (1 to 255), and may
  change that or stop it: `timer_set` (jump table, API 16), with a view
  of its own. One timer an application, found by the memory the view is
  in.
- The view gets the broadcast `CM_TIMER`, whether it has the focus or
  not, from the event loop (`get_event`, `src/desk/timer.s`): no code of
  the application runs in the interrupt.
- It never waits in the queue: `ticks` is compared with the last one's,
  once no other event waits. Frames missed (a disk read, a slow redraw)
  make one event, with the frames since the last as its info, so that a
  clock can keep time.
- One event a round, each application in turn, and dirty parts are drawn
  between them, so an application too slow for its timer stops neither
  the others nor the drawing.
- None is sent while a menu is open or a window is dragged, as those
  have loops of their own (`take_event`), so a game pauses by itself.
- While a dialog is open the other applications' timers go on, not that
  of the application that opened it. Nor is one sent while its last is
  still handled, as a dialog opened from there runs the loop again.
- To come with full-screen applications: the others' timers stop.
- The timer ends with its application.
- 264 bytes of code, 37 of variables. In VICE, two applications at once:
  every 50 frames gave 54 events in 2,730 frames; every frame, with a
  line drawn at each, one in 2.2 frames. `tests/test_timer.s`.

### The pointer entering and leaving a view (designed, not built)

(The user's idea, 2026-12-23; left for later, until something needs it.)
A view is told when the pointer comes
over it and when it goes: to light up a button, to change the pointer's
shape over text (`pointer_set`), to explain an item in a line of text.

- **Two broadcasts,** `CM_MOUSE_ENTER` and `CM_MOUSE_LEAVE`, sent to the
  view alone, as `CM_IO_DONE` is. Not event types: all eight bits of
  `EVENT_TYPE` are taken.
- **Every view gets them** (the user's decision): there is nothing to
  ask for, unlike a timer. A view that does not care ignores them, as it
  does any broadcast it does not know.
- **When:** the pointer already sends `EV_MOUSE_MOVE` when it is in
  another cell, and the group finds the view under it. The desktop keeps
  the last view and compares.
- **Views in each other:** going from a window onto a button in it is an
  enter for the button, and no leave for the window, as the pointer is
  still over it. A group does not pass them on to its views.
- **A view can come or go under a pointer that stands still:** a window
  opened, closed, moved, or brought forward. So it is looked at again
  once such a change is drawn, not only when the pointer moves.
- **A view taken away** is forgotten at once, without a leave: it must
  never be called after its window or application is gone.
- **Modal dialogs and menus:** views outside an open dialog get no enter,
  and one the pointer was over gets its leave when the dialog opens. An
  open menu reads the events itself, so all is looked at again when it
  closes.

### One move waiting at most (built 2026-12-26)

The pointer sent a move for every cell it came into, into the kernel's
queue of 63 events. A main program that is behind (a file loads, a
redraw is slow) takes none, so less than one sweep across the screen
filled the queue, and the presses, releases and keys after that were
lost. Found when the user asked what a queue of 32 events would cost;
the queue stays at 64 (the user, 2026-12-26), and this is done whichever
size it has.

- **A move goes only into an empty queue** (`pointer_frame`,
  `src/desk/pointer.s`: `queue_peek`, in both rounds). The pointer
  compares its cell with the one its last mouse event told
  (`mouse_event`, no variable more), so a move that could not go is made
  up for in the first round the queue is empty, with the cell of then:
  the cells crossed meanwhile are not told.
- **No count of moves waiting is kept,** which a `queue_flush` or a
  taker that forgot it would leave wrong, with no move ever after.
- **The move that waits gets the cell of the moment it is taken** (the
  user's idea: update it, do not leave it as it was). The desktop cannot
  reach the queue's bytes, and a call for that would cost the kernel
  room, so it is done where the event comes out: `take_event`
  (`pointer.s`), which the event loop, the menu, the window's drag and
  the tracking of a button call in place of `queue_get`. A move with
  nothing behind it gets the pointer's cell of now, which is then the
  cell told. Without it a program that redraws slowly while something is
  dragged acts on where the pointer was a redraw ago: the move goes in
  right after the last one is taken, and waits through the redraw.
- **With an event behind it the move stays as it was:** that event came
  later, where the pointer was by then (a press at its own cell, a
  repeat), and a move to a newer cell before it would be out of order.
  A press or a release is never changed.
- **A press or a release is always sent,** after a move when its cell
  was not told. So what programs may count on stays: no press or release
  comes at a cell that no move told of (the window's drag drops the
  outline where the last move put it).
- **A held button's repeat is left as it was,** sent whatever waits; it
  tells its cell itself. Limiting it the same way was built and taken
  out: a list redraws when the queue is empty, so every step was drawn
  before the next came, and FILER's list went 6 steps where it goes 14
  (the arrow held for 57 frames). As it is, 3 steps come after the
  button is let go.
- **Checked** in `test_mouse` (the moves, a press and a release with
  events waiting, the repeat, a move taken with and without an event
  behind it), and in VICE: the pointer swept a cell a
  frame while CALC64 loads leaves 1 event waiting, the click's own
  release, where it was 63 within the first second; a window dragged,
  the menu, and the arrow of a list held go as before.

### The cursor's blink in one cell (noted 2026-12-26, built 2026-12-27)

A blink marks the whole view that has the cursor, to change one cell. For
an input line or CALC64's line that is one row. For a memo it is all its
rows: NOTEPAD's, 38 by 18, takes 4 frames to draw, in every 20 (measured
in VICE; a zoomed one some 5, going by its size). Left for later (the
user, 2026-12-26), until what it costs matters:

- **A fifth of the main program's time** while a memo has the cursor and
  nothing is typed. It is taken from what the idle round does: requests
  moved on, replies delivered, the timers of other applications, which
  may come up to 4 frames late. Not measured: how much longer a load or
  a save takes with the cursor blinking; a fifth at most.
- **A key that comes while a blink is being drawn** shows 4 or 5 frames
  later, where it shows in the next frame otherwise. A run of keys is
  not held up: each key starts the blink anew.

**As built (2026-12-27),** when it came to matter: a file read or saved
in the background took a quarter to a half longer with the cursor
blinking. The view says where its cursor is, as noted below
(`cursor_at`); but the desktop then reverses that cell on the screen
itself, and the view is not drawn at all. So the memo leaves out no rows,
and the input line and CALC64 tell as well, in a few bytes each. A blink
takes 4 to 8 ms, where the memo's took 116 to 290. *Loading and saving in
the background*, "The cursor's blink", says how and what it cost. Not
built: marking only the line that changed for a key typed.

What it was thought to take:

- **The view says where its cursor is:** a call of the desktop's, one
  more entry in its jump table, with the cell in the view. `blink` then
  marks that cell alone, as `draw_part` does. A view that does not say
  has all of itself marked, as now, so the input line and CALC64 need
  no change.
- **The memo leaves out the rows that are not drawn** (`clip_of`). Its
  draw makes every line and `write_row` drops those outside the part,
  so with one cell marked it would still fill 18 rows. A line left out
  must still be walked to its end, for the start of the next.
- The same serves a key typed: the memo marks all of itself for each
  key, 4 frames again. Marking the line that changed, when the text
  does not move, draws one row.

Looked at and not built, for any view: a row written faster. `buf_fill`
takes 30 cycles a cell, and `put_cells` 38 after 14 to clear the mask;
a view with nothing in front of it needs no mask. Going by the cycle
counts, not measured, that is a quarter to a third of a row in sight.

### Full-screen applications (built 2026-12-23)

(Talked over and built on 2026-12-23: `screen_take`, jump table, API 19,
`src/desk/fullscreen.s`; *As built* below.) A game, say, wants characters of its own,
but every window shares the one character set and all of it is in use.
So an application may take the whole screen but the menu bar.

**Decided with the user:**

- It is a regular application, started from the filer. The desktop and
  the running applications stay in memory. No expansion memory is used:
  few users have it, and a game needs memory it can count on.
- The menu bar stays visible, with one thing to choose: Quit.
- It may redefine the characters the bar does not need. When it closes,
  the font is restored and the windows are drawn again.
- No message boxes or dialogs: it draws its own messages, and asks
  itself about what is not saved.
- No other application can be brought forward while it runs.
- It is run through events, the timer's among them; it hooks nothing
  into the interrupt.
- The mouse pointer stays, moved by the mouse or the joystick as on the
  desktop. A game steered by joystick is therefore not possible. These
  limits on the kinds of game are accepted; one that needs more is a
  main program (*The kernel on its own*) with a disk of its own.

**How:**

- **The screen:** a window without a frame over rows 1 to 24, in front
  of all others. Those are then hidden, and drawing leaves hidden cells
  alone, so other applications need not know.
- **The keys** that bring windows forward (C=+1 to C=+9) are off, and so
  are the system menu's applications and About. C=+Q quits the
  full-screen application, not the system.
- **The characters:** the bar and its menu need about 12: the system
  menu's mark, the letters of Quit, the C= logo and the box's six lines.
  The application has the rest, some 240; those it leaves alone it can
  use for its text. The bar, the chosen item and a box's shadow are
  reversed cells today: here they are drawn without, plain letters on
  the paper colour, the chosen item white among light blue, no shadow.
  (Or some more characters are kept, for the bar to look as it does.)
  A box already saves the cells under it and puts them back.
- **Restoring the font:** `FONT` builds it again. It is kept in memory,
  not purgeable, while the application runs (704 bytes), so that ending
  never needs a disk.
- **Restoring the desktop's pattern:** `FONT` leaves `CH_DESKTOP` empty,
  as its shape is the user's (*Settings*). So `look_set`
  (`src/desk/settings.s`) comes after it, as at the start: it draws the
  character again from `desk_pattern`, its reversed one too, and gives the
  border its colour back. `desk_pattern` stays in memory, so this needs no
  disk either.
- **Sprites:** the pointer keeps sprite 0 and its shape at `$C400`; the
  application takes others (`sprite_take`). Their shapes must be in the
  VIC-II's bank 3, where only the application's own characters are free:
  8 of them given up are one shape. `$C440` to `$C7FF` would hold 15,
  but programs' data lies there now.
- **Memory:** a header option gives how much it needs, checked before
  any is taken; too little, and a box asks to close other applications.
  An amount that is always there with the others closed is promised to
  programmers, set once it is measured on the built system. On
  2026-12-23, without an REU and with only the shell: 30,250 bytes free,
  the largest piece 21,311.
- **Ending:** closing, Quit, RUN/STOP+RESTORE and a crash all go through
  the system's own ending of an application, which restores the font
  first, before any box or window is drawn. A message of the system's
  (no memory, say) comes after that, on the desktop.
- **A call for a box or a dialog** (`message_box`, `error_box`,
  `dialog_run`) made all the same must do no harm: it returns at once,
  as if cancelled.

**As built**, where it differs from the above:

- The bar looks as it does on the desktop, by the design's second way:
  the seven characters it shows are kept reversed too. With the box's
  six lines that is 20 kept, 236 the application's. No shadow under the
  box, as the cells there may be any shape.
- The header option for the memory is **not built**. The loader already
  refuses, before `init`, a file that does not fit with its bss, so a
  game that has its memory there needs no more. To be added when one
  takes much from the heap.
- The paper's colour, the pointer's and the sprites taken are put back
  too. On white paper the menu's chosen item is black.
- **The first one: `KLONDIKE`** (`apps/klondike.s`, 12 blocks). The paper
  is white, the cards', and the table is drawn in green: so red, black,
  green, blue and white show, with one colour a cell. Cards are dragged
  by an outline of five sprites (user's choice). One card at a time from
  the stock, as often as wished; Undo for 255 moves. Tests:
  `tests/test_klondike.s`; in VICE dragging, a game won, the desktop
  afterwards.
- **The second: `MINESWEEPER`** (`apps/minesweeper.s`, 8 blocks), user's
  request. Fields of 2 by 2 characters, three sizes: 9 by 9 with 10
  mines, 14 by 10 with 22, 19 by 10 with 38, the most that fits. The
  mines are laid at the first field opened, none at or around it. Flags
  with the right button, or F for a joystick. Tests:
  `tests/test_minesweeper.s`; in VICE games won and lost, on PAL and
  NTSC.
- **The third: `CHESS`** (`apps/chess.s`, 19 blocks; the rules and the
  search in `chesseng.inc`, the shapes in `chess.inc`: half silhouettes,
  from which it makes the 104 characters of the pieces), user's request.
  Squares of 2 by 2 characters, clear of the menu bar (user's choice). A
  piece pressed shows where it can go: green dots, red for what it can
  take; then a click or a drag. All the rules, the draws too. Either side
  can be the computer's, at four levels, 1 to 4 half-moves deep and
  further for captures. It thinks in slices of 4 frames, so the menu goes
  on working. In VICE, against itself: medium 2 seconds a move over a
  whole game, 5 at most; in the opening, hard about 12, expert about 30,
  46 at most. Its settings and Undo are lines beside the board. Tests:
  `tests/test_chess.s`, with the moves of four positions counted against
  the known numbers; in VICE clicks, dragging, promotion, a game to mate
  and the desktop afterwards, on PAL.
- **The fourth: `SOKOBAN`** (`apps/sokoban.s`, 22 blocks; the shapes in
  `sokoban.inc`), user's request, 2026-12-29, on a branch of its own, for
  after the beta. Tiles of 2 by 2 characters on black paper, 20 by 11 of
  them under two rows of text. These touch the menu bar: a free row there
  would cut 13 of the levels off at the bottom, so there is none (user's
  choice). The levels (`soklevel.inc`, drawn as text
  in the XSB form; 1.7 KB in memory) are the 139 of David
  W. Skinner's Microban that fit, of 155: he allows distribution with
  credit, which the list of levels and the README give. Microban II to IV
  have some 270 more that fit. Cursor keys or W, A, S, D walk and push;
  the mouse is for the words, the list of levels and the menu bar, not for
  the board (user's choice: a click that walked was taken out). Undo for
  1024 moves. What is solved, and the level to go on with, is in
  `SOKOBAN.DAT`
  on the system drive, read and written while the game goes on; Quit
  waits until it is written (`valid`), and a file that could not be read
  is never written over. Tests: `tests/test_sokoban.s`, every level too;
  in VICE a level solved, saved and gone on with, on PAL and NTSC.
  Swept for size (user's request, the same day): 10,188 bytes in memory
  became 4,942. The levels went from 4,693 to 1,691: their edges are not
  kept, a tile is a few ones and a 0 (one bit for floor after floor, or
  wall after wall), and they are found by reading on from every eighth.
  The buffers went from 2,244 to 323 of bss and 512 of data: two
  moves to take back share a byte, and the shapes and `init`, needed once,
  lie where those moves go. A wall shows
  only where it touches a free tile (marked once, `WALL`), so loose wall in five levels' drawings
  is not shown, and open corners in one are closed. Opening a level takes
  some 80 to 160 ms.
  Steps slide (user's request, the same day), for 366 bytes. The crate
  is a sprite while a step lasts, 4 frames of 4 pixels, the player always; the
  game waits those out with `frame_wait`, so it needs no frame hook, and
  keys wait in the queue. A key held walks on from the timer, 16 frames
  after its first step, not by the kernel's repeat; `key_down` tells when
  it was let go unseen, in a menu. Undo and Restart do not slide.
  The look is after two pictures of the user's (the same day): bricks in
  light blue with a chequered shadow below and to the right, yellow crates
  with an X, green when home, white goals, no dots on the floor, and a
  player in four colours, a sprite for each. Multicolour characters are
  out: they would take the menu bar's light blue for theirs, and the one
  place to change the mode (`HOOK_FIRST`, the sixth row) is below the
  board's top. The pictures' title, stripes, frame and mountains have no
  room in the highest levels: not done.
  Swept again (user's request, the same day): 5,243 bytes in memory became
  4,824. The board lies in characters nothing shows (`cells`; 256 bytes),
  as the kernel leaves an application all but 20 of them. A file must not
  be read into those: a read can go on while the desktop's font is put
  back. It is read into the end of the moves' memory. The levels, 1,627
  bytes with their index: a tile that is what the three before it say (the
  edge of a wall goes on) is one bit. An arithmetic decoder would save some
  90 bytes more and take twice as long: not done. Opening a level takes
  160 to 250 ms since the shadows, a step 8.
  Animation (user's request, the same day), for 285 bytes: 5,109 in
  memory. The player's legs change half-way a step, he blinks now and then,
  and torches burn on the walls, one or two in each level. The torches are
  sprites over the bricks: as characters they were holes in the wall
  (user's remark). With them all eight sprites are in use. One timer does it
  all: every frame while a key is held, every sixth otherwise.
- **The fifth: `PAIRS`** (`apps/pairs.s`, 12 blocks, 3,195 bytes in memory;
  the shapes in `pairs.inc`, a line of bits for each row of pixels), the
  user's idea, 2026-12-30, on a branch of its own, for after the beta. The
  game is Memory; that name sounds like a tool beside `MEMMAP`, and is a
  trademark. 6, 12 or 16 pairs, of 16 pictures, everyday things and the
  C64's own (user's choice). Cards of 5 by 5 characters with a picture of 3
  by 3, each character in a colour of its own: 16 pictures are 144
  characters, the cards' rims and back 12. The paper is the cards' white and
  the table green, as in `KLONDIKE`. A card turns in four steps of 3 frames,
  from its side in the middle. One found stays, with a rim in the colour of
  who found it.
  Alone, two players, or the computer. Alone nothing is counted: the turns
  and the best were shown at first, and taken out (user's choice). The
  computer knows only cards that were turned, and
  forgets each with a chance of 90, 24 or 0 in 256 whenever two are turned
  back. Simulated with 16 pairs against a player who forgets 50 in 256, it
  wins some 8, 77 and 96 of 100 games.
  Tests: `tests/test_pairs.s`, with whole games at each level; in VICE a game
  alone and one against the computer, the menu and the desktop afterwards,
  on PAL.
  Swept for size (user's request, the same day), with no more zero page:
  3,874 bytes in memory became 3,195. The shapes are needed once, so the
  variables lie there after it (260 bytes of bss became 6). The rims'
  characters are in an order that makes them a sum, not a table; the
  pictures' colours are two to a byte; a card found keeps its finder's
  colour as its state; the texts end with a reversed character, and "wins"
  is said once. The pictures of a game are every so many-th of the 16, an odd
  number on from any one, not a free choice: 64 sets.
- **PAL or NTSC** (user's question, from `MINESWEEPER`'s clock): the start
  measures it once (`find_rate`, `system.s`) and leaves the frames in a
  second at `FRAME_RATE` (`$04FE`). The game and the double click's half
  second use it. The mouse is still read at half a PAL frame.
- With `FONT` not to be read, `screen_take` says so and the application
  ends.
- Checked in VICE with `tests/files/takeall.s`, which changes all 236
  but the reversed box lines: ended by the menu, by itself, by a BRK and
  hanging, each time all 256 characters, the colours and the sprites were
  as before, and it started again.

**Later: menus of its own** (talked over 2026-12-25; not built). With Quit
alone the bar turned out very limiting (user). An application need not keep
the whole alphabet for more, only the characters its own menus use:

| Menus | Kept | Its own |
|---|---|---|
| Quit alone, as now | 20 | 236 |
| `KLONDIKE`: Game (New game, Undo) | 41 | 215 |
| `MINESWEEPER`: Game (New game, Easy, Medium, Hard) | 47 | 209 |
| A large one: 4 menus, 15 items, separators | 81 | 175 |

Counted with Quit, `CH_SYSTEM`, `CH_CBM` and the box's lines, the letters
plain and reversed. `KLONDIKE` redefines 132, `MINESWEEPER` 105. The letters
kept can be used for the application's own text too.

- `FULL_WINDOW` takes a menu list, if wanted, as `WINDOW` does; without
  one the bar is as now. (`active_list` must then not fall back on the
  desktop's default menus.)
- The system menu keeps Quit alone; the application's menus come after it,
  with their C= shortcuts. `collect_menus` (`src/tv/menu.s`) now stops after
  the system menu; the rest of the menu code can stay.
- The separator's ends, `CH_TEELEFT` and `CH_TEERIGHT`, are kept too when a
  menu has one.
- `KLONDIKE`'s pictures lie over `G`, `U` and `a`: three of the seven move
  to other codes. `MINESWEEPER`'s characters are clear of its menu.
- A letter redefined by mistake shows as garbage in the menu: the games'
  unit tests are to check for that.
- If one runs short: the chosen item shown by its colour alone, not
  reversed, keeps 28 instead of 41 for `KLONDIKE`, 59 instead of 81 for the
  large one, but looks different from the desktop's menus.

**Weighed and not taken:** a game as a main program in place of the
desktop (*The kernel on its own*; it stays for games with a disk of
their own); the desktop and applications copied to an REU and back;
dropping the desktop's code while the game runs and reading it again:
with the menus kept that gives only some 3.5 KB, costs seconds of
reading and the system disk in the drive, and a failed read would lose
the documents not saved.

## Libraries

(Planned and built 2026-12-19; user's decision: libraries, of which a
widget is one kind; packed files the user's idea.)

A **library** is code that programs share, loaded when the first one
needs it, as a Windows DLL. Widgets (below) are already built this way:
read on demand, counted, locked while used, purgeable after the last
user, with their own needs loaded depth first. Nothing in that is about
views. So the mechanism becomes the libraries', and a widget is a
library that also gives view classes.

- **What a library is:** an o65 file of kind `KIND_LIBRARY`, with the
  widget's tag less its class tables: an entry table (a JMP each), its
  name, the libraries it needs. A widget (`KIND_WIDGET`) keeps the tag
  it has, with its class tables. One loader takes both. A program that
  names one gets either kind, as it needs no more than the entries.
- **Names in programs:** `lib_find`, `lib_use` and `lib_release` are the
  jump table's `widget_find`, `widget_use` and `widget_release` under a
  new name: the same entries, both names in `sdk/jumptab.inc`, so no
  program built before changes. `LIB_ENTRY` is `WIDGET_ENTRY`'s other
  name; `WIDGET_CLASS` stays the widgets' own. A tag's list of what it
  needs names libraries and widgets alike.
- **Like a DLL, unlike one.** Imports by name in the tag, entries by
  number (ordinals), relocated at load (base relocations), counted users
  (`LoadLibrary`/`FreeLibrary`). But a DLL's data is per process, and a
  library's is one block for every caller. So the widgets' rules hold
  for all libraries: set up the variables on each call, keep nothing of
  a caller's between calls (the caller's state lives in its own memory,
  as a list box's in its view), and find another library on each call.
- **The table** of what is loaded is the widgets' (`WIDGETS_MAX`, 8
  now), shared by both kinds; probably larger.
- **An owner for each entry** (planned 2026-12-22 with *Segments*, not
  built): none for a shared library, found by name by any program; an
  application for a segment, its own library, found by number by it
  only and thrown away when it quits. A segment has its own data block
  as any library, and a new call, `lib_app_data`, gives in r0 the data
  block of the application that owns the library it is called from
  (none for a shared library). The rest, loading, counting, locking,
  purging, is one code for both.
- **A first plain library:** the directory reader. FILEDLG has one
  (`FD_READ`), and the extension manager now has its own. As a library
  (say `DIRECTORY`), both use the one copy: FILEDLG becomes a widget that
  needs it, and the extension manager names it instead of reading
  `LOAD"$"` itself.
- **Decided (user, 2026-12-19):**
  - Extensions do not become libraries: they stay loaded at start and
    matched to devices.
  - No data per caller: a library has its one data block.
  - The kind number says which kind of library a file is: a plain
    library is `KIND_LIBRARY` (18), a widget keeps `KIND_WIDGET` (17),
    and where a library is asked for, both are taken. Widget files
    built before work as they are.
  - **Packed** (the user's idea; applications too, user 2026-12-19,
    extensions not): one bit of the kind, bit 7
    (`KIND_PACKED`), in the copy of the tag in the file's header, says
    the file is packed; the system unpacks it with the routine the
    system is unpacked with at start (exomizer's decruncher).
- **How packing works** (as built 2026-12-20; before, all after the
  header was one stream, unpacked whole into a block of its own, about
  twice the file's size in memory at once): the build packs the text
  and the data with exomizer's `level -f`, each a stream of its own
  (none for an empty part), the address each starts with left off. The
  loader, taking each part's room in turn, unpacks each stream as it
  reads it (the decruncher reads through the caller's reading routine)
  straight into its place, so a packed file takes no more memory
  while it loads than a plain one. The references
  and the relocation tables after them stay plain, or are packed as a
  third stream, with its size unpacked in a header option
  (`O65_PACKED`): the loader unpacks that
  into a block of its own, reads the tables from there and gives the
  block back. Libraries and widgets pack them (1 to 3 blocks smaller
  each); main programs (DESKTOP) do not, as they load while the boot
  loader is in memory and the heap is shortest, and since 2026-12-26
  applications do not either: an application is read while others run,
  and the block for its tables (3,188 bytes for `CALC64`, 1,359 for
  `NOTEPAD`) was the room that ran out first (*The clipboard*, *Building
  it*). That costs 19 blocks on the disk over all the applications. The
  packed bytes never sit in memory.
  The decruncher writes wherever a stream takes it, so a garbled one
  (2026-12-20: the disk rewritten under a running VICE) unpacked
  FILER's tables 3 bytes past their block, onto the next block's
  header, and the heap walk then looped for ever. Since then the
  loader checks every stream: what it writes is counted, and the stream
  must end at the part's end exactly; else `O65_BAD`. Until 2026-12-26
  the decruncher was checked each time it asked for a byte; between two
  bytes it could still write 96 bytes (exomizer packs with `-M 32`,
  sequences of at most 32 bytes, some 12 bytes more over all the
  programs, and a stream whose table could give one of 64 or more was
  refused), so each part was unpacked into a block 96 bytes longer, cut
  back once read. Now it asks before it writes: each literal and each
  sequence is counted off what is left of the part first, and one that
  would go past the end fails with nothing written, so a part is
  unpacked into a block of its own size (*Packed parts in blocks of
  their own size*). The table a stream starts with is no longer
  checked (2026-12-27, *The table check gone*): whatever lengths it
  gives, each is counted before it is written.
  Packing all saves 35-45% of a library (the text alone only some 22%:
  the relocation tables pack well); FILEDLG went from 7 blocks to 5
  (4 once DIRECTORY was out of it), LISTBOX from 6 to 4, SCROLLBAR from
  5 to 4. Each file still costs about 1.2 s to find, so a library split
  off pays only where it is loaded without the one it left: the filer
  reads 11 blocks in 3 files instead of 18 in 3; the file dialog 15 in 4
  instead of 18 in 3, about the same time. The decruncher costs the
  system 453 bytes (156 of them its table), the loading around it about
  230.

## Widgets

Widgets are libraries (above) that also give view classes. All of Turbo
Vision's controls in the system would cost too much of the
RAM applications need, and most applications use only a few of them. So
the system has the controls nearly every dialog uses: button, static
text, label, input line, check boxes and radio buttons, and the message
box built from them (which the system needs for its own questions and
errors). The others are **widgets**: files with controls in them, loaded
when an application needs one. To begin with: the scroll bar, the list
viewer and list box, and the file dialog (with the list box it uses).
Later ones, as they are wanted: a history list, an outline, a colour
picker. (The multi-line input became the memo, in the system, in 7e;
since 2026-12-23 it is NOTEPAD's own, as no other program uses it.)

Which controls are in the system can change: one that turns out to be in
nearly every application can move in, one that is seldom used can move
out (user's decision).

A control is a class table and its routines, and a view only holds a
pointer to its class (see "Objects in machine code"), so a control works
the same wherever its code is:

- **The widget file** is built and relocated like an application (o65),
  into pages of its own. Its tag gives its class tables and its entry
  table (a JMP each), then its name and the widgets it needs (the file
  dialog needs the list box).
- **Loading:** an application's tag names the widgets it uses after its
  own name (user's decision: inline, no pointer). The system loads each
  one when the first application that needs it starts, and counts its
  users. An application may also ask for a widget while it runs, and
  give it back.
- **Reaching it:** an application asks the system where a widget is, by
  name (`widget_find`, user's decision), and gets its entry table and
  class tables: it puts the classes in its views and points JMPs of its
  own at the entries, at `init`.
- **Not loaded:** if a widget cannot be found or does not fit, the
  application does not start, with a message saying which widget it
  needs. (An extension that cannot load is skipped silently: the system
  can do without it; an application cannot do without its widgets.)
- **Unloading:** a widget's code is a block from the same allocator as
  everything else (see "One allocator for everything" under Memory),
  owned by the system: **locked** while anyone uses it, as views point
  to its classes, and **purgeable** once its last user is done, as an
  application marks a resource it can build again (the first Macintosh
  handled code segments the same way: `UnloadSeg` made them purgeable).
  So an unused widget stays in memory until the allocator needs the
  room, and goes by the allocator's rule, like any purgeable block; one
  that is wanted again after that is loaded again from its file. There
  is no unloading of widgets of their own (user's decision).
- **Moving:** a widget in use can move as applications' code does: the
  system knows every view and can fix their class pointers.

## Segments

(Built 2026-12-24, *The kernel's part* and *The desktop's part* below;
no application has segments yet. Planned 2026-12-22; the user's yes to designing it, after
GEOS's VLIR applications: a resident core, and modules read into memory
when called. Revised the same day with the user: a segment is an
application's own library.)

An application's code is one handle that never moves and is never
thrown away, all of it in memory from start to quit. Most of it is idle
most of the time: loading and saving, printing, an import, a dialog
seldom opened. A **segment** is a part of an application's code that
is read when it is called and thrown away when the room is needed, as
the first Macintosh's code segments (`LoadSeg`, `UnloadSeg`) and GEOS's
VLIR modules.

**A segment is a library that belongs to one application.** Libraries
already are code read on demand, counted, locked while used and
purgeable after (*Libraries*). A segment uses the same loader, the same
table, the same count and the same rule for purging; what differs is
who owns it and where it is kept: a shared library is a file of its
own, found by name by any program; a segment is a **record of its
application's file**, found by number, by its application only. So
the application's file is as GEOS's VLIR application: its first record
the core, always in memory; the others segments, read in and thrown
away. Unlike GEOS's modules a segment has no fixed overlay area: it
goes wherever the allocator finds room.

Libraries do this already, but each is a file, and each file costs
about 1.2 s to find on a 1541 (*Loading fast after boot*), which is why
splitting a library off seldom pays. So segments come with the second
half of the idea: **one file, its parts reached directly**, as GEOS
reached a VLIR file's records through the file's index without searching
the directory.

### Segments in an application

- **The core** is the application as it is now: tag, code, data and
  BSS, loaded at start. Its views' classes, its handlers, its `idle`,
  its menus' routines: everything the system or another program holds
  an address of stays in the core.
- **A segment** is a library in all but its owner: an entry table (a
  JMP each) at its start, its own data and BSS in a block of its own,
  the libraries it needs in its tag. It is built, packed, loaded and
  relocated as a library is. Its entry in the libraries' table names
  the application as its **owner** (*Libraries*): no other program
  finds it, and it goes when the application quits.
- **The application's data:** a segment reaches its application's
  variables through `lib_app_data`, which gives the owner's data block
  in r0. The application publishes the layout of its variables as an
  include of offsets (a `.struct`), and the segment reads them with
  `(r0),y`. What must outlive a call of the segment is written there:
  the application's data is the object's state, its segments its
  methods, loaded when called. Reaching a variable this way costs a
  byte and a cycle or two more than an absolute address, and Y; fit for
  what goes into segments, which is seldom a tight loop.
- **Its own data lasts as long as it is held,** and is thrown away with
  its code: the next read sets it up afresh, as a library's.
- **Calling one:** a macro in the SDK, `SEG_CALL segment, entry`, is a
  `jsr seg_call` followed by the two numbers as bytes. `seg_call` (the
  desktop's jump table) reads the segment in if it is not there, locks
  it, calls the entry, unlocks it on the way back and returns behind
  the two bytes. A, X, Y, the carry and r0 to r3 pass through both
  ways, so an entry takes and gives arguments as any routine. Held this
  way, a segment and its data last one call: right for work done in one
  go (loading a file, printing).
- **Holding one:** `seg_use segment` reads it in if needed and counts
  it held; `seg_release segment` counts it free. Between the two,
  `SEG_CALL` finds it there and its data stays as it was between calls:
  for work spread over many calls (an import run over idle ticks, a
  tool active while its window is open). These are `lib_use` and
  `lib_release` with a record's number instead of a name.
- **One segment in use at a time** (the user's decision): in use is a
  segment in a call or held. A segment never calls another segment;
  and while one is in use, no other may start from anywhere, for a
  segment that opens a modal dialog runs the event loop, whose handlers
  in the core could call another segment while the first one's code is
  still on the stack. Either stops the application (`MAIN_BRK`, the
  "has stopped" page): a fault of the program, which programs need not
  check. **The same segment may be entered again** (a modal dialog in
  it whose handler calls it): nothing is swapped, and `seg_call`
  counts the calls under way, as CALC64 counts its bands' enterings;
  only the last return unlocks it. Segments may use shared libraries,
  which are not segments. So an application never needs more than its
  core and data, one segment and its data, and the libraries they use;
  the price is that a held segment keeps every other one out until it
  is released, so work spread over calls goes into the core, or holds
  its segment briefly.
- **One in use, not one in memory** (the user's decision): a segment
  no longer in use stays in memory, purgeable, as a widget whose last
  user is done, and goes by the allocator's rule (the one locked
  longest ago first) when the room is wanted. Calling it again while
  it is there costs nothing; it takes only room that is free, and goes
  before any allocation fails. Its code cannot move, so one left in
  the middle of the heap can stand in the way of a large block until
  it is purged: that costs time, not room. Whatever shows free memory
  counts purgeable blocks as free.
- **Read again, never swapped:** code is relocated for its address, so
  a purged segment is never swapped to the REU: it is read again, from
  the disk or, with an REU, from the RAM disk or the file cache.
- **The rules for a segment** are the library's, for the same reason:
  nothing outside it may keep an address into it after it returns. No
  class tables, no routines handed to the system (handlers, `idle`,
  frame hooks, menus), no address of its own left in a variable. A
  dialog it builds uses the system's and the widgets' classes; one that
  needs a class of the application's own has that class in the core.
- **When a segment cannot be read** (no room even after purging, or the
  disk gone): no room stops the application as a `mem_lock` with no room
  does (`MAIN_BRK`, a message box), so programs need not check.
  A missing disk asks for it first, in a message box: "Insert the disk
  with CALC64 in drive 8", Retry or Cancel; Cancel stops it.

### One file, reached by place

- **The file:** the core as an o65 file, then each segment as an o65
  file of its own, each starting a new block of the file (the build pads
  to 254 bytes). The core's header carries an option, `O65_SEGMENTS`:
  for each segment the number of its first block in the file. Loading
  the core reads only the core and closes the file, as now. It is a
  file of records as *Idea: files of records in one chain* has them,
  written whole by the build and never changed: one chain, so the
  DOS's validate and copy see all of it.
- **A stamp against the wrong file:** the build writes a random 16-bit
  number into the core's option and into each segment's header, with the
  segment's number. The loader checks both before taking any memory (as
  it checks `O65_TAG`), so a disk changed or a file rewritten while the
  application runs gives an error, never someone else's code.
- **Opening at a block** (built for the 1541, with places of 4 bytes,
  told at the close instead: *Reading by place* in step 7): `IO_OPEN`
  gets two flags for its unit, beside `UNIT_FAST`, and uses `RQ_POSITION`, which drives do not use yet:
  - `UNIT_AT`: the file by its name, from its block `RQ_POSITION` on.
    The extension finds that block however its device allows and gives
    back its **place** (2 bytes) in `RQ_POSITION`.
  - `UNIT_PLACE`: no name: the reading starts at the place given.
  Programs still reach files by device, never by extension: what a
  place is, only the extension that gave it knows.
- **The system remembers places:** the table of segments, a block the
  application owns, made from `O65_SEGMENTS` at start, holds for each
  segment its place (0 until known) and its entry in the libraries'
  table (none while it is not in memory), with the application's
  device and file name. A segment's place, once known, is read with
  `UNIT_PLACE`, with no directory search. A stamp that does not match
  drops every place of the file, and the read is tried once more by
  name.
- **Places learnt while reading** (the user's decision): on closing a
  file opened at a place or by name, the extension gives back in
  `RQ_POSITION` the place of the block after the last one read: the
  link of that last block, which the drive has read anyway. As every
  part starts a new block, reading the core gives segment 1's place,
  and reading any segment to its end gives the next one's, for free.
  A segment whose place is not known yet is opened with `UNIT_PLACE`
  at the nearest known place before it and a count of blocks to pass
  over first (in the request, beside `RQ_POSITION`); only with no
  place known at all (a stamp that did not match) is it found from the
  file's start with `UNIT_AT`. So a walk crosses only segments not yet
  read, never the core.
- **What each extension does:**
  - **IEC.KXT on a drive that runs a 1541's DOS:** the drive program
    takes a track and sector instead of a name and sends from there
    (`d_file` already does, after the directory search). For `UNIT_AT`
    it finds the file by its name, follows the links of the blocks
    before the one asked for without sending them, and sends that
    block's track and sector first; for `UNIT_PLACE` with a count, it
    follows that many links from the place the same way. It sends the
    last block's link with it, for the place after. Following links costs a read per
    block in the drive (the interleave puts a block about half a turn
    from the one before it) but nothing on the bus.
  - **IEC.KXT on other drives** (1581, CMD drives, an SD2IEC with
    disk images): the standard protocol, the blocks read by `U1` into a
    buffer channel; following links reads only each block's first two
    bytes (`B-P`). The place is a track and sector there too.
  - **An SD2IEC on its own file system** has no tracks and sectors: to
    be checked whether it positions in an ordinary file (its `P`
    command); if not, `UNIT_AT` reads up to the block and throws away
    what it reads, and places are not kept.
  - **The RAM disk:** a place is the page where the block starts, found
    by following the file's chain of pages in the REU.

### The kernel's part (built 2026-12-24)

Where it differs from the design above, this holds.

- **The table of segments** (`sdk/segment.inc`) is a block of the
  program's owner, made by `load_file` for a program whose header has
  `O65_SEGMENTS`, its address put in the program's tag (`TAG_SEGMENTS`).
  A main program's the same. At most 8 segments, all before block 256.
- **The libraries' calls are the segments' too** (the user's idea):
  `lib_use`, `lib_find` and `lib_release` take a segment's name, its
  number and its program's tag (`SEGMENT_NAME`), and `lib_use` says why
  it failed. One call is new, **`lib_end`** (now part of
  `owner_end`): it forgets an owner's segments before its memory is given
  back.
- **A segment is an entry in the libraries' table** with an owner, its
  name its number; loading, counting, locking and purging are the
  libraries' code. The table has 12 entries (8 before).
- **No `lib_app_data`:** the kernel writes the address of the program's
  data block into the segment's tag, and the `SEGMENT` macro gives the
  segment a routine, `app_data`, that puts it in r0. No search of the
  heap for whose code is calling.
- **Reading one:** from its own place, or the nearest known before it
  with blocks passed over; else by the file's name with `UNIT_AT`; else,
  on a drive that does not know places (1581, the RAM disk), by
  name, reading over the blocks before it. So segments work on every
  drive, slowly on those.
- **Places learnt:** a close tells one place, not two. The program's
  tells its first segment's, a segment's its own.
- **The stamp** is worked out from the parts (`Join-Segments` in
  `build.ps1`), not random: the same program gets the same one.
- The kernel's reader reads 127 bytes at a time.
- **Cost:** 690 bytes of the high area, 1,805 free after it.
- **Tests:** `test_segments`, a stand-in drive with and without places.
  In VICE (PAL), a segment of 3 blocks behind a program of 4: 1.1 s on a
  1541, by its place; 4.9 s on a 1581, reading over the program.

### The desktop's part (built 2026-12-24)

- **`src/desk/seg.s`:** `seg_call` (`SEG_CALL` in the SDK), `seg_hold`
  and `seg_let_go`, the design's `seg_use` and `seg_release`, with the
  segment in use counted for each application's slot. The application is
  told by the return address (`mem_owner_of`, a walk of the heap's
  blocks at each call).
- **When a segment is read** the pointer is an hourglass, then the shape
  it was.
- **The missing disk's box** has OK and Cancel, as `message_box` has no
  Retry. While an application has the whole screen no box can open: it
  is ended, and the box after it says that its file could not be read.
- **`app_stop`** (`app.s`) ends an application and says why; a BRK, a
  `mem_lock` without room and a segment's failures all go through it.
- **An application's segments** are the sources in the folder of its name
  in `apps`; `build.ps1` checks their numbers and joins them.
- **Cost:** some 810 bytes of the desktop.
- **Tests:** `test_seg`, with stand-ins. In VICE, an application with two
  segments on a 1541 and a 1581; its file missing; a second segment
  called while one is held; ended with one held.

### CALC64's files as a segment (measured 2026-12-24, not done)

Its code for opening and saving, split off in a trial copy (it was built,
packed and read, not run as a spreadsheet):

- **Memory:** CALC64 takes 7,764 bytes; without that part 6,520. Less
  the table of segments and the JMPs through which the segment would
  reach the 16 routines of the core it calls, some 1,100 bytes gained
  while it is away. The segment takes 1,306, so with it in memory at
  least 190 more than now.
- **Time** (VICE, PAL) to read it: 1.4 s on a 1541, 14.3 s on a 1581,
  which reads over the 19 blocks before it.
- **Saving must not need room.** With a sheet that fills the memory there
  is none for the segment: CALC64 would be ended at Save, and the sheet
  lost. Returning an error instead would keep it, but not save it.

So saving a document stays in an application's core. Segments are for
what can fail without loss.

### Building

- An application with segments names its sources by segment in
  `build.ps1`. The core links with `cfg/program.cfg`; each segment
  links as a library does, of the kind `KIND_SEGMENT` (its tag without
  a name: a segment is found by its number). The application's
  variables are laid out as a `.struct` in an include both the core and
  its segments use, so the core's data and the segments' offsets agree
  by construction. The build packs each part as files are packed now,
  pads, writes the option and the stamp, and joins them.
- **A main program** (a game, *The kernel on its own*) gets the same:
  its rooms and overlays as segments of its own file, read by place,
  with no directory search between levels.

### What it costs, and what it gains

- **Costs:** in the desktop (not in the kernel's high area, which has
  some 112 bytes left), `seg_call`, `seg_use`, `seg_release`, the check
  of one segment in use, and the table of segments; in the libraries'
  code, the owner of an entry and `lib_app_data`; in the loader, the
  stamp check, in its high area, to be measured before building; in
  IEC.KXT, the drive program's second start and the walk, and `U1`
  reading; a few bytes in every application per call, and the indirect
  reaching of the application's variables in each segment. The drive
  program is shared with the boot loader and sits in the drive's
  buffers, so its size is a limit.
- **Gains, to be measured:** a call to a segment not in memory costs a
  head move and its blocks, not 1.2 s of directory search; a segment
  in memory costs only the call. Candidates: CALC64 (4.7 KiB of code:
  reading and writing sheets, the formula parser, its functions),
  FILER's copying, the word processor to come. Applications without
  segments are as now.

### Settled with the user (2026-12-22)

- **Places are learnt while reading** (*Places learnt while reading*
  above), not by walking at a segment's first call: the core's last
  block gives segment 1's place.
- **No variant of `seg_call` that returns with the carry set:** a
  segment that cannot be read for want of room stops the application.
  One is added only when a real program needs to go on without a
  segment.
- **A missing disk is asked for** in a box from `seg_call`, Retry or
  Cancel, as above; Cancel stops the application.
- **Libraries and widgets do not get places** (tried, not worth it:
  *Reading by place* in step 7).

## KERNAL extensions

The hardware around a C64 varies: a 1351 mouse or a joystick, a 1541, an
SD2IEC or a CMD hard drive, an REU or a GeoRAM, a real-time clock, an
RS-232 cartridge. The support for each is an **extension**, a USR file
with no suffix (`1351`, `JOY`, `IEC`), designed as SIXTYFOUR OS's are ([docs/extensions.md](https://github.com/quellabs/sixtyfour-pc/blob/master/docs/extensions.md)): from the
Amiga a tag in the file, a table of entry points into the system and
requests answered when done; from macOS's kexts matching each extension
to the hardware it is for. Only the parts the 6510 cannot afford, or the
C64 has no use for, change.

### Built in and loaded

As Kickstart kept its ROM modules, the system keeps what must work when
loading fails: the keyboard (needed for RUN/STOP+RESTORE, and Turbo
Vision works by keyboard alone), the VIC-II screen (the only one there
is) and the error page (`src/kernel/error.s`). Everything else is an extension.

**No suffixes** (decided with the user): a C64 has no file suffixes but
the types its DOS gives (PRG, SEQ, USR), and a suffix costs four of a
name's sixteen characters. So extensions, applications and widgets are
plain USR files, and the kind is in the file: the build copies the
start of its tag (below) into the first option of its o65 header
(`O65_TAG`), so a file's kind is known from its first 33 bytes, and what
an extension needs from its first 35. The o65
loader checks it there when asked for a kind (`o65_want`), before it
takes any memory, and the fast loader can leave a file after its first
block.

**The list** (decided with the user): the start does not search the disk
for extensions, which on a real 1541 would mean opening every file at
every start. A list on the disk names the extensions to load (first a
SEQ file `EXTENSIONS`, now a record of `SETTINGS`); the build
writes it with the extensions it makes, but for
`RAMDISK` (2026-12-22, the user's decision): it takes 4.4 KB, which an
REU's owner may need more, so it is on the disk and turned on in
EXTMANAGER by who wants it. Later a
driver manager in the system finds the extensions on a disk (by their
tags, when asked), lets the user choose, and writes the list, as GEOS
had its input and printer drivers chosen once and remembered. The list
is one record of the system's settings file, `SETTINGS` (*Settings*,
below).

The system loads the extensions at start itself (`src/io/kxt.s`): those
the boot disk's list names (or, later, those in an `EXTENSIONS` folder on
a drive with folders, CMD, SD2IEC), straight into the o65 loader, read
by the boot loader in the way the drive allows (`boot/reader.s`, through
the loader's table). So no disk
extension is needed to load the disk extensions, as SIXTYFOUR OS's UEFI
loader hands over its extensions, and the C64's KERNAL is not used once
the kernel runs. Matching and `probe` decide what serves what.
An extension that cannot be loaded (not on the disk, not an extension,
no room) is left out, and the system starts without it: that is no
error (the user's decision), so nothing is shown. The error page is kept
for real errors: in the manner of a blue screen, a red border, the
system's name reversed at the top, what happened, and "Press any key to
continue" with a C64 BASIC cursor blinking (`error_page`).

It is used for crashes (user, 2026-12-19). Code run where there is none
reaches a BRK (memory that is 0 is BRKs), which comes through the IRQ's
vector; the IRQ tells it by the B bit of the status pushed and goes to
`app_brk` (`app.s`). The allocator says whose block the address is in
(`mem_owner_of`, a walk of the heap that stops at a broken block):

- **An application's:** the page says "SHELL has stopped at $5C17. It
  has been ended.", and after the key the application is ended as
  RUN/STOP+RESTORE ends one. Every view on the desktop in its memory goes
  with it (the shell's drive icons stayed before, their code gone), and
  when it was the shell, the shell is read again, so things can be
  started.
- **Anywhere else** (the system, an extension, a widget): the system is
  broken and cannot be gone on from (user). `error_halt` shows the page
  without the key ("The system has stopped at $16EE. Switch the C64 off
  and on again."), the pointer gone, the interrupt off, and stops.

The IRQ and NMI handlers clear decimal mode first (`cld`): the 6510
keeps it on in an interrupt, and programs will use it (the spreadsheet's
BCD numbers). Tested in VICE with a BRK put in the shell's code and in
the system's. RUN/STOP+RESTORE is to say so in a plain message box
(user), not built yet.

Two files with the same name in their tags are one extension: the higher
version is kept.

### The boot loader

The boot loader comes in two stages (decided with the user: a character
screen, an icon parade, the KERNAL for loading, the logo the user's art).
The first file on the disk is the first stage (`boot/stage1.s`), so
`LOAD"*",8` and `RUN` start it; it is small (2 blocks), as the KERNAL
loads it slowly. Right after RUN it shows the splash's colours, the name
and a dot for each step, so something is seen to happen at once (the
user's wish). Then it loads the second stage, `LOADER`, one file in two
parts. The KERNAL reads the first (5 blocks: the fast loader and its drive
program), and the first stage puts the fast loader at the end of
`$AC00`-`$BFFF`. A drive that takes the program sends the second part fast;
from any other the KERNAL reads on. That part (`boot/loader.s`) runs at
`$AC00`, under BASIC's ROM. That reads the list
of extensions (which it hands the system through its table, `BOOT_KXTS`,
so the system reads it no more; it is in `SETTINGS` now) and the directory (the units: the
blocks of SYSTEM, of the extensions listed, and of the main program and
what its boot reads, whose names the build writes into the loader,
`BOOT_NAMES` in `build/main.inc`: DESKTOP, FONT and SHELL in the
desktop's build), and shows the splash
screen in the system's VIC bank:

- the logo (`boot/logo.txt`, ANSI Shadow lettering 71 characters wide),
  each pair of its characters one character of the C64's, so it fits in
  36 columns; each pair of rows in its colour;
- a row of icons, one for each part loaded, left-aligned with the bar,
  as the Mac's extensions parade at start: the system's, then each
  extension's (from its `.icn`, 24x24, carried in an o65 header option,
  `O65_ICON`, and never kept in memory), or a chip for one without;
- the name of what is loading, and a progress bar of units: a block of
  each file to load (counted from the directory) and the drives' asking.

It loads `SYSTEM`, in the way the drive allows, and starts it. The system
goes on with the splash through the loader's table at `$AC00`
(`src/include/boot.inc`) while it loads the extensions and asks the drives who
they are; the heap stays below `$AC00` until then. Then it fills the
bar, clears the table's magic and gives `$AC00`-`$BFFF` to the heap
(`mem_grow`). The kernel needs the boot loader (since step 10a's drives,
the user's decision): it takes the extensions' list and the system
drive from it, and loaded on its own (`LOAD"SYSTEM"`, `RUN`) it only
says so on the error page and stops.

Loading through the KERNAL's serial routines is slow: about 400 bytes a
second, a minute for the system and the extensions on a 1541. So a drive
that runs a 1541's DOS (asked with M-R: a 1541, 1541-II or 1571)
gets a small program
(`boot/fast.s`, written in with M-W, started with M-E for each file)
that finds the file and sends it a byte per handshake, two bits at a time
on CLK and DATA, as Michael Steil's fastboot1541 does; the C64 waits for
a moment without a bad line, so the splash stays on. The drive reads the
next block while it sends one. The system and the extensions then load
in about 20 seconds instead of 60; other drives (1581, SD2IEC) are read
over the standard serial bus. Read through the DOS's job queue, a block still often
waits a turn of the disk; a reader of its own in the drive would gain
more.

SYSTEM is packed with exomizer (Magnus Lind's, the user's suggestion;
a simpler packer of our own saved 14% against exomizer's 36%):
`pack/unpack.s` puts the unpacking in front, so the file still starts on
its own. Unpacking takes about 2.7 seconds; loading 27 fewer blocks
saves about 5.

A 1571 runs the 1541's program as it is, in its 1541 mode, which it is in
after a reset. A C128 gone to its C64 mode leaves it in its own, with its
processor twice as fast, so the first stage sends it `U0>M0` first.
`IEC.KXT` does not: the kernel resets every drive as it starts. Measured
2026-12-24 in VICE, from `LOAD` to the main program: 49.5 s, against
112.7 s over the standard bus (a 1541: 48.6 s). Checked too on NTSC, from
the 1571's own mode, and with files saved between fast loads. A 1570
(`1570` in its ROM) is still read the usual way.

The routines that recognise the drive and write the program into it are
the first stage's alone (`STARTCODE`); 211 bytes of the loader's
resident part are free.

### The extension file

Built and relocated like an application (o65), into pages of its own
from `$4E00`. It starts with its **tag** (the Amiga's RomTag)
(`sdk/tag.inc`): five bytes every loaded file has, then its kind's own
fields, then its name as text, so each kind carries only what it uses.

| Field | Size | What |
|---|---|---|
| magic | 2 | `64` |
| api | 1 | the version of the system's table it was built for |
| kind | 1 | input, storage, memory expansion, clock, printer, serial; application, widget |
| version | 1 | of two copies of one extension, the higher is kept |

An extension's own fields, 16 bytes:

| Field | Size | What |
|---|---|---|
| priority | 1 | the higher starts first |
| needs | 1 | the kind of KEXT it cannot do without, or 0 (*What an extension needs*, below) |
| `start` | 2 | start; a storage extension takes its devices (`device_take`) |
| `stop` | 2 | let it go (not called until unloading comes) |
| `probe` | 2 | is its hardware there? may be 0 |
| `begin_io` | 2 | a request (below), or with X 0 none: a program ends, `io_drop` its queue; 0 for one no one sends requests to |
| `idle` | 2 | a piece of a request's work, when the system is idle; may be 0 |
| `interrupt` | 2 | called from the IRQ each frame, or the NMI; may be 0 |

An application's are its `init` and `quit` and the names of the widgets
it needs (6 bytes); a widget's its class tables and the widgets it needs
(4 bytes). Then the name, ending in 0 (`1351`). So the tag is 21 bytes
and the name for an extension, 11 for an application, 9 for a widget.
The loader checks the magic and that the api is not newer than the
system's. The build copies the five common bytes, and an extension's
priority and need, into the file's first header option (`O65_TAG`), so
they can be checked from the start of
the file (above).

### What an extension needs

(Built 2026-12-23, the user's idea: the system knows which extensions
depend on one another, so it should use that.) An extension's tag names
the **kind** of KEXT it needs (`TAG_NEEDS`, `KIND_MEMORY` for the RAM
disk), not a file, so another KEXT for expansion memory will do as well
as the REU's.

- **At start** (`kxt_load_all`), an extension whose need is not among
  those loaded is given up inside the file's header (`LOAD_NOT_MET`),
  before memory is taken: without an REU the RAM disk's 23 blocks are
  no longer read. It is tried again after the others, as long as a round
  brought any, so the order of the list does not matter.
- **The extension manager** shows it grey, its box not to be toggled,
  while no extension of the kind it needs is checked (the user's design).
  What counts is the check boxes, not what runs now: an REU can be there
  while its KEXT was off or could not be loaded, and both can then be
  turned on at once. Neither turns the other on or off: a RAM disk that
  was on keeps its check while grey, also in the file, and is back with
  the REU's. Those that need a KEXT are written last, so one round is
  enough.
- **Cost:** nothing resident but 2 bytes of BSS; the code is start-only.
  API 17: an extension's fields moved up by one, so files built before
  are refused.
- Tested: `test_ext` 49 to 55; in VICE with a list naming RAMDISK before
  REU, with an REU and without one, what was loaded; the extension
  manager's grey line, its box refused and then taken as REU is checked,
  and what it saves.

### Matching

The C64 has no PCI or USB to walk, and cartridges do not say what they
are, so matching works where the hardware can answer:

- **Drives say what they are.** At start the system asks each device from
  8 to 15 for its start-up message on the command channel (after `UJ`, a
  reset: `73,CBM DOS V2.6 1541,00,00`, and an SD2IEC's or a CMD drive's
  own; on a 1541 `UI` only sets the bus's speed). It first finds which
  devices answer, then resets them all and waits three seconds before it
  reads the messages: a drive that is starting holds DATA while ATN is
  down and misses the ATN, so any bus traffic then hangs the bus.
- **Storage extensions take their devices** (2026-12-21, the user's
  design, in place of the kernel matching texts to the messages): the
  extensions start in one sweep by priority, and a storage extension
  takes the devices it serves in its start with `device_take`, which
  puts it in the kernel's table of devices; requests for a device go to
  the extension there. One that knows a drive (an SD2IEC with a fast
  protocol) reads the drive's message (`device_message`) and takes only
  what it knows, and has a higher priority than the standard serial
  bus's (IEC), which takes every drive that answered and is still free.
  A device not on the bus is taken the same way: the RAM disk takes 16.
  A storage extension that took none is given back. What one extension
  needs of another (the RAM disk the memory KEXT) is in its tag (below);
  the KEXT's priority is higher, so it has started.
- **Everything else is probed.** A pointer, memory expansion, clock or
  serial extension's `probe` looks for its own hardware: the REU's
  registers at `$DF00`, a SwiftLink at `$DE00`. The first that finds it,
  by priority, gets it. It is probed as it is loaded (`ext_add`), before
  its icon is on the splash: one whose hardware is not there is given
  back at once (`LOAD_NOT_THERE`), so the splash shows only what was
  found (2026-12-20, the user's wish; before, every listed extension's
  icon showed and the probe came later). One with no `probe` is always
  kept. The 1351 has none: a mouse can be plugged in later, and the
  pointer has the joystick (JOY, port 2) meanwhile. While its lines read
  nothing it leaves the pointer alone, and the first reading after takes
  it up from there, without a jump.

A device's identity is its device number for drives, its kind and
address for the rest; a later `SHOW DEVICES` window in the shell lists
each with the extension that took it.

### The system's table

SIXTYFOUR OS hands an extension a pointer to its table at `start`, as
the Amiga's `SysBase`. On the 6510 every call through a handed-over
pointer costs an indirect jump through zero page, and the system sits at
a fixed address anyway, so here the table is the jump table at `$0400`
that applications use, with a part of its own for extensions: allocating
pages, adding a device (a drive, a pointer), pushing pointer moves and
buttons into the event queue, replying to a request. The `api` in the
tag says which version an extension needs; entries are only ever added
at the end, and the system refuses an extension built for a version it
does not have.

### Requests

The system reaches an extension's code only through its tag. To have it
do something it fills in a **request** (the Amiga's IORequest), 19
bytes (`sdk/request.inc`), and calls `begin_io` with its address in A
and X:

| Field | Size | What |
|---|---|---|
| actual | 2 | how much was done |
| error | 1 | set by the extension |
| done | 1 | set by the extension when it replies |
| reply to | 2 | the view to tell when done, or 0 |
| next | 2 | the link of the list it waits in |
| device, unit | 2 | the device it is for, and which part of it |
| command | 1 | open, read, write, close, and the kind's own |
| position | 4 | as the command says |
| length | 2 | how much to do |
| data | 2 | where the data is or goes (a name, for open) |

A drive needs only four commands: open, read, write and close of a unit
(a secondary address). The directory is `$` opened on unit 0, read as
`LOAD"$"` gives it; a drive command is a write to unit 15, its status a
read from it, with no open.

The extension either does the work at once and replies, or starts it
and does it **in pieces**, in its `idle`, each piece bounded in time
(about a frame), and replies when the last is done. A reply is a Turbo
Vision event: `cmIoDone` sent to the view the request names, with the
request's address. So an application that loads a file sends the
request, goes back to the event loop and gets an event when the file is
there, and every other window keeps working meanwhile. An application
that needs the result at once calls `do_io`, which waits, but runs the
pieces and keeps the pointer moving while it does.

This matters most on the C64's slowest part: the standard serial bus
moves about 400 bytes a second, a few bytes per frame. Loading does not
get faster this way, but the machine stops standing still for it.

Requests carry everything the extension needs. An extension never calls
another's code: a fast protocol's extension that needs the standard
protocol for part of its work (sending the drive its code) sends that
extension requests.

### What else holds

- **Extensions never move and are never swapped out:** they run in the
  interrupt, which cannot wait for them to come back.
- **Interrupts:** the system's IRQ handler calls each extension's
  `interrupt` that has one, in a chain (the input extension reads the
  mouse each frame); the NMI goes to a serial extension first, then to
  RUN/STOP+RESTORE.
- **Device independence:** applications reach files and devices through
  the jump table by device number, never an extension. Whichever
  extension took the device does the work, so an application loads as
  well from a 1541 as from an SD2IEC with a fast protocol, without
  knowing.
- **Loading and unloading while running,** from the shell, is a later
  step: `stop` lets the device go and the pages are freed; loading is
  what start does, followed by matching for the devices no one took.

## Settings

(The user's decisions: one binary file, `SETTINGS`, for the system's
settings only; safe defaults when it is damaged; applications keep their
own settings, and may use the same library for them; 2026-12-23: a
program for each part, started from the filer, without a control panel;
the desktop's look takes effect at once; and the double click's time is
fixed, not a setting. **Built 2026-12-23:** the file, its reading at start,
`RECORDS`, the extension manager on it, `settings_use`, and
`APPEARANCE`. **Not yet:** record 3, which has only its tag.)

Before it, the extension list `EXTENSIONS` was the only setting the
system kept between starts; everything else a user might want to choose
was a constant in the code. A second setting would have meant a second
file, a second safe way of writing it, and a second name for the
directory to hide. So the list became one record of a file for all the
system's settings, as the Amiga's `ENVARC:` kept Preferences and GEOS
its chosen drivers in its kernal file: read once at start, written only
by the programs that change a setting.

### The file

- **`SETTINGS`**, a SEQ file on the system drive, **at most one block**:
  254 bytes on a 1541. One block is one read, at start and after; a
  fixed buffer of 256 bytes holds it whole, and no one handles a file
  longer than its buffer.
- **Binary, in records** (the user's decision): the C64 code reads it
  without parsing text, and the extension manager and the other system
  programs are its editors, not a text editor.

| Bytes | What |
|---|---|
| 2 | `64`, the magic |
| 1 | the file's kind: `S` for the system's settings |
| tag, length, data | a record, again and again |
| 1 | 0, the end |

- **A record** is its tag (1 byte, not 0), the length of its data
  (1 byte) and the data. A program walks the file by the lengths and
  takes the records whose tags it knows. A record shorter than its
  reader expects is ignored (its default is used); a longer one is
  taken for its first bytes, so a setting can grow fields at its end.
- **Unknown records are kept.** Whoever writes the file copies the
  records it does not know as they are, so the extension manager never
  drops what a later program set.
- **The first records:**

| Tag | Name | Data |
|---|---|---|
| 1 | extensions | the names of the extensions to load, each ending in 0, at most `BOOT_KXT_MAX` |
| 2 | desktop | the pattern's 8 rows of pixels, its colour, the screen's border |
| 3 | an extension's | the extension's name ending in 0, then its own bytes (the 1351's port, the RAM disk's size); one record for each extension that has options |

  An extension's options are keyed by its name, not by a tag of its own,
  so no one hands out tags to extensions. More tags are added as
  settings come; only the system's programs and extensions add them.
- **Room:** eight names of 16 characters take 138 bytes with their
  record's head; the rest of the block (some 110 bytes) is for the
  system's other settings. Applications' settings are never kept here
  (the user's decision).

### Reading it at start

The boot loader reads `SETTINGS`, fast or with the KERNAL, whole, into a
block of its own (in the page and a bit that was free between the fast
loader's variables and its buffer, `boot/loader.s`), and **checks** it:
the magic and the kind, every record within what was read, the end's 0
within it. A file that fails any check, or a missing one, is taken as no
file. Then the loader uses **the build's defaults**: the same bytes the
build writes as `SETTINGS` on the disk (`disk/settings.s`, with
`BOOT_EXTENSIONS` from `build/main.inc`), which the loader includes. So
whatever is on the disk, what the system gets is a checked block, and a
damaged file starts the system with the build's extensions (its storage
extension among them), never without a disk.

- **The table hands over two addresses:** `BOOT_KXTS`, record 1's length
  and names, which the loader finds anyway to count the units, and
  `BOOT_SETTINGS`, the whole block. `src/io/kxt.s` walks the names from
  the first; the kernel knows nothing of records. The desktop takes
  its record in its boot (`src/desk/settings.s`).
  Later each extension may look for its own record 3 in its `start`. All
  this happens before `$B000` is given to the heap, so no one reads the
  file again, and what each needs it copies into its own variables.
- **A record that is missing** (in a good file) gives its reader's own
  default (`sdk/settings.inc`); for the extensions, the build's list.
- **The file cut short by a save** (below): when `SETTINGS` is missing
  or fails, the loader reads `SETTINGS.TMP`, checked like any other. A
  save scratches the old file only after the new one is closed, so a
  `SETTINGS.TMP` without a `SETTINGS` is always whole.

### Using a changed setting at once

`settings_use` (jump table, API 18) takes a buffer as `RECORDS` reads
it, takes the desktop's record from it, and draws the desktop again in its new look, the border too. A program calls it after
saving, or before, to show a choice. The extensions' record waits for
the next start: extensions load only then. The pattern and its colour
are among the variables programs share (`desk_pattern`, `desk_color`),
the pattern always the character `CH_DESKTOP`, whose shape is the user's,
as the shell's icons lie on it.

### The library

The extension manager's safe writing became a library's, **`RECORDS`**
(`libraries/records.s`, `sdk/records.inc`), for any file of this shape:
the system's settings, and an application's own settings file when it
wants one (the user's decision: applications look after their own
settings, in their own files, and may use the library to). Its file kind
(the third byte) tells a program's file from another's. Each call takes
the caller's buffer of 256 bytes, so the library keeps nothing of its
own between calls:

- `REC_READ`: a file by name on a drive into the buffer, checked as the
  loader checks it, with its kind; `<name>.TMP` when it is missing or
  fails; the carry set when both do, the buffer then holding an empty
  file of that kind.
- `REC_FIND`: the next record with a tag, from a place in the buffer.
- `REC_PUT`: a record in place of the one found, or a new one, at the
  end; the carry set when the block has no room, nothing changed.
- `REC_DROP`: a record taken out.
- `REC_SAVE`: the buffer written as `<name>.TMP`, then the old file
  scratched and the new renamed into its place; an old `.TMP` scratched
  first; on any error the old file is left as it was.

A program that changes a setting reads the file, changes its record,
saves, all at once: two programs that save at nearly the same time can
lose the slower one's change, never damage the file.

`tests/test_records.s` cuts a save off at each of its steps and reads a
good file back after every one. Checked in VICE: a start from the
build's file, from one changed, from a damaged one (the defaults), from
a `.TMP` alone, and from a 1581 (the KERNAL's path); the extension
manager saving, the other records kept, an extension's among them;
`settings_use` changing the pattern, its colour and the border on the
running desktop.

### The programs

(The user's decisions, 2026-12-23: a small program for each part; no
control panel, as its parts would be applications, which the filer
starts; no Mouse program, as the double click's time is not for users
to change.)

- **Extensions** (`EXTMANAGER`), record 1.
- **Appearance** (`APPEARANCE`, `apps/appearance.s`), record 2: the
  pattern, its colour and the border's. The user draws the pattern (the
  user's decision: no list of patterns to choose from): one character, 8
  by 8 pixels, as a grid of cells. A press changes a pixel and dragging
  gives the others the same; or the cursor keys and SPACE. A pixel goes
  straight into the character, so the whole desktop shows it with nothing
  drawn again. The colours are rows of swatches, the chosen one
  underlined, shown with `settings_use` on a file of that one record.
  Ended without Save, its `quit` puts the old look back. The name
  `DESKTOP` is the main program's.
- **Every window gets every event** (`WINDOW_EVENTS`), the pointer's
  moves too, as Turbo Vision's groups do; its views choose with their own
  masks. Before, dragging inside a view of a window could not work.
- Each reads `SETTINGS` with `RECORDS`, puts its own record and saves;
  the others' it leaves as they are.
- `tests/test_appearance.s`. In VICE: drawing by clicks and by
  dragging, the colours, Cancel putting the old look back, Save kept through a
  restart, the extensions' record as it was.

## The memory map

`MEMMAP` (`apps/memmap.s`, built 2026-12-25; the user's idea) shows the
heap: a cell for each 128 bytes, a row for each 4 KiB, in the colour of
whose block it is (the system, a library, the desktop, an application, or
free). A block picked with a click or the cursor keys is described under
it: its place, its size, its program, and whether it is fixed, locked,
purgeable or swappable.

- **It needs nothing from the kernel.** The heap runs from `HEAP_LOW` to
  `HEAP_END` (`sdk/memory.inc`), its blocks end to end, so the program goes
  from header to header. It only reads, and only the main loop allocates.
- **The names come from the memory itself**: a program's code starts with
  its tag, its data block names the handle of its code (`H_MASTER`), and
  its other blocks have its owner.
- A cell shows the block its middle is in, so a block of less than 128
  bytes may not show; the cursor keys reach it. Free blocks side by side,
  which the allocator joins only when it needs them, count as one.
- It looks twice a second (`timer_set`) and draws only when something
  changed.
- **What is not in the heap** (built 2026-12-26, *Seeing it*): a library's
  users, the REU's units, and the handles out in it.
- `tests/test_memmap.s`. In VICE each cell compared with the heap, as
  applications were started and ended.

## Memory beyond 64 KiB

The 6510 has no memory management unit: no page tables and no page
faults. Code that touches an address whose contents are not there is not
stopped; it reads whatever is there. So there is no virtual memory in the
PC sense, paged in when touched. The system can only move memory in and
out itself, at moments it chooses. And a disk is far too slow to page to:
the 1541 moves about 400 bytes a second with the standard protocol and 5 to 10
KiB with a fast loader, so swapping an application of 8 KiB would take
seconds to tens of seconds.

**A RAM Expansion Unit** is fast enough. The 1764 and 1750 (256 and 512
KiB), and today's cartridges and their emulations of up to 16 MiB, copy
by DMA at about a byte a cycle, 1 MB a second: 8 KiB in about 8 ms, under
a frame. With one, the system swaps **whole applications**:

- **Out:** when memory is short, an application none of whose windows is
  active is copied to the REU, with its pages and its handles' blocks,
  and its pages become free. The one least recently active goes first.
  An application whose header says it must keep running (a clock, a
  terminal) is never swapped out.
- **Coming back:** its code goes to whatever pages are free and is moved
  there with its relocation table (see *Applications*). Its views and
  variables must come back to the very pages they were in, as their
  addresses are kept in them; whoever holds those pages then has its
  code moved aside, or is swapped out itself. The blocks' headers say
  who is where.
- **Its windows stay on the screen:** a swapped-out application's code is
  not there to draw its windows when they are uncovered. So when it goes
  out, the system keeps a snapshot of its windows' cells (screen codes
  and colours: 400 bytes for a window of 20 by 10) in the REU, and draws
  those windows from the snapshot while it is out, without calling it.
  Text mode is what makes this cheap.
- **Suspended while out:** it gets no events and no idle time. A click on
  one of its windows, the window keys or the system menu bring it back
  (a few milliseconds) and then hand it the event.
- **Purgeable blocks first:** before swapping anyone out, the system
  throws away purgeable blocks, which costs nothing to bring back but a
  reload.

**Without an REU** the system works as described in the sections before:
loading an application with too little memory says so in a message box.

**Disks as backing store** only make sense for devices that are RAM, or
nearly: a RAMLink, a CMD RAMDrive, or an SD2IEC with a fast loader. The
swapping code reads and writes through one small set of routines, so such
a device can take the REU's place later.

**Direct use of the REU:** the jump table also has calls to copy a block
between an application's memory and the REU, so an application can keep
large data there (a long text, a big list) and bring in only the part it
shows, whether swapping is on or not.

## Sound

Designed and built 2026-12-25; the desktop and the games use it.
**Effects only** for now (user's choice): short sounds a program starts and
forgets. Songs come later (below).

Sound is a kernel extension of kind `KIND_SOUND` (*The kernel on its
own*, decision 4), the first one the file `SOUND` (`ext/sound.s`). A program
finds it with `kext_find` and calls its entries directly, as it does
`REU`'s. Without one there is no sound: programs check C and go on.

**An extension never calls a program's code** (user's rule). Programs call
the extension and give it data; it never takes a routine's address.

### Who is heard

**The active window's application has the sound, nobody else** (user's
rule). Clicking another application's window stops what plays at once.

- An effect cut off is not taken up again when its application comes
  back; the next one it starts is heard.
- An application that is not active starts nothing: its effects are
  dropped, not kept for later.
- Another window of the same application, its dialogs, and the menus
  change nothing. With no application's window active, no application has
  the sound.
- **The main program is always heard:** a game that runs instead of the
  desktop, and the desktop itself, for the chord it starts with. Message
  boxes make no sound (user's decision).

The desktop's event loop compares `active_owner` with the last one it
told the extension, and calls `SND_FOCUS` when it changed
(`sound_follow`). That one place covers a click, the keys, the menus and a
window that closes. A window that is selected tells it at once besides
(`sound_gained`, from `window_set_state`), so an application may play
something as it opens its window, before the loop comes round. The moment
between two windows, when none is selected, is left to the loop: else a
click on another window of the same application would stop its sound. The
kernel knows nothing of it.

### An effect

A description, not a recording: the SID makes the sound. It is data in
the program's source, at most 64 bytes.

| Part | Bytes | |
|---|---|---|
| Header | 5 | priority; attack and decay; sustain and release; pulse width (its high 8 of 12 bits); its sweep |
| Steps | 4 each, at most 14 | frames (1 to 255); waveform; note; slide |
| End | 1 | 0 |

- **The note** is a number, not a SID frequency: the extension has the 12
  notes of the top octave for PAL and for NTSC and halves them for the
  others: C0 to B6. With `NOTE_TIED` added it only changes the pitch,
  striking nothing. Two are special: `NOTE_REST` is silence, `NOTE_HOLD` goes on
  with the pitch as it is, without striking a new note, for another slide
  or waveform.
- **The waveform** is each step's own: a shot is a burst of noise, then a
  tone.
- **The slide** is added to the pitch each frame: -128 to 127, in units of
  8 of the SID's frequency. The pitch stops at the lowest and the highest.
- **The sweep** is added to the pulse width each frame, -128 to 127, which
  keeps a pulse from sounding flat. It stops at the narrowest and the
  widest.
- **Frames** are fiftieths of a second everywhere: with `FRAME_RATE` 60
  the extension passes over every sixth frame.

`sdk/sound.inc` has macros for it:

```
explosion:                              ; 10 bytes
        EFFECT  40, $09, $00, 0, 0
        STEP    40, WAVE_NOISE, NOTE_C4, -12    ; sliding down
        EFFECT_END

chime:                                  ; 14 bytes
        EFFECT  20, $09, $00, 0, 0
        STEP    5, WAVE_TRIANGLE, NOTE_E5, 0    ; two notes, one after
        STEP    15, WAVE_TRIANGLE, NOTE_A5, 0   ; the other
        EFFECT_END
```

**It is copied when it starts,** into a buffer of 64 bytes the extension
has for each voice. The interrupt reads the effect, and a block of the
heap may have moved or gone by then. So a program may also make an effect
in memory and use that memory again after the call.

### The entries

| Entry | | |
|---|---|---|
| 0 | `KEXT_ENDED` | the kernel's: the effects of owners that ended stop |
| 1 | `SND_PLAY` | A/X an effect; C when it is not played. Returns at once |
| 2 | `SND_STOP` | the caller's effects stop |
| 3 | `SND_FOCUS` | A the owner that has the sound, 0 for none; the others' effects stop. The desktop's only |
| 4 | `SND_VOLUME` | A the volume of everything, 0 to 15 |

Whose effect it is, `SND_PLAY` and `SND_STOP` tell by the return address
(`mem_owner_of`), as segments and timers do, so they change `r0` and `r1`.
Both are for the main loop, not for a frame hook.

### The voices

An effect takes one of the SID's three:

1. a free one;
2. else the one whose effect has the lowest priority, if that is not
   higher than the new one's: of equals the new one wins;
3. else none, and C is set. An effect never waits: late is worse than
   not at all.

As only one application is heard, priorities matter within one program,
and between it and the desktop's own sounds.

The extension's interrupt routine, in the frame's round alone, moves each
playing voice on: counts the step's frames, adds the slide, starts the
next step. At the end it lets the note go, so the release is heard, and
the voice is free. It is short and uses no zero page. `SND_PLAY` fills the
buffer first and marks the voice as started last, so the interrupt never
sees half an effect, and interrupts stay on.

### Left out

- **Repeating sounds** (user's decision): every effect ends by itself. So
  none needs stopping apart from the others, nor its pitch changed while
  it plays.
- **Recorded sound** (samples): thousands of interrupts a second, which
  cost most of the processor's time and disturb the disk.
- **Filter, ring modulation, sync:** not until an effect asks for them.
- **Songs**, for later. The rule above holds for them too: no player of a
  program's is handed to the extension. So a song it plays is data, as an
  effect is, and the player is the extension's own.

### Building it

1. `KIND_SOUND` in `tag.inc`, `sdk/sound.inc`, `ext/sound.s`, and `SOUND` on
   the disk and in the list of extensions, after the pointing devices.
   There is no probe to do: every C64 has a SID. Tests on the numbers it
   writes: notes on PAL and NTSC, slides and their ends, the voice chosen,
   an owner that ends. **Built 2026-12-25** (`tests/test_sound.s`): 779
   bytes of code and 235 of variables, 5 blocks on the disk. The kernel
   had only its count of kinds to change, and `error_halt` now turns the
   sound off, as nothing would end a note there.
2. The desktop (`src/desk/sound.s`). **Built 2026-12-25:** the sound
   follows the active window (`tests/test_desksound.s`; in VICE with two
   applications of two windows each: another one chosen, a menu, windows
   closed, one ended). A chord as the desktop appears (user's request), C3, G3 and E4 over the three voices,
   dying away in three seconds, each a single step, so reading the shell
   from the disk meanwhile does not disturb it.
3. Effects in `MINESWEEPER`, `KLONDIKE` and `CHESS`, with `SOUND_PLAYER`
   (`sdk/sound.inc`) for finding the extension and playing one. **Built
   2026-12-25**, still to be tuned by ear. `MINESWEEPER`: a field, a piece
   of the board, a flag put and taken away, a mine (two voices), won.
   `KLONDIKE`: a card home on a foundation (the same for every card), the
   shuffle, won; the stock, moves on the table and Undo are silent
   (user's decisions). `CHESS`: a
   move, a capture, and after it check, won, lost to the computer, a draw.
   The games' tests check which effects each action gives
   (`tests/sounds.inc`).

**Measured** in VICE (2026-12-25), its sound recorded, on PAL and NTSC:

- The pitches are right (440, 659 and 880 Hz) and effects last as long on
  both.
- Three voices, each with a slide and a sweep, take some 530 cycles a
  frame, under 3%.
- While `FILEDLG` was read from a 1541, of 14 steps of half a second one
  lasted 80 ms longer on PAL, 100 on NTSC; the others were right. Other
  drives were not tried.
- A note struck while another dies away starts some 30 ms late: the SID's
  envelope counter has to come round. `NOTE_TIED` is there for quick steps.

**Open:** where the user sets the volume, or turns sound off, and whether
`SETTINGS` keeps it.

## The clipboard

Designed 2026-12-25 with the user; the clipboard itself is built, and
`NOTEPAD` and `CALC64` use it (*Building it*). Cut, copy and paste within
an application and between them: `NOTEPAD` first, then `CALC64`, then the
input lines of dialogs.

**The desktop keeps one clipboard,** a block of its own. Copy puts a copy
of the data in at once, Paste takes a copy out, the next Copy replaces
what was there. As the block is the desktop's (`OWNER_MAIN`), it outlives
the application it came from. It is gone at the next start.

**No application is ever called for its data.** Turbo Vision and the
Macintosh copy at once too; Windows can ask the source when something is
pasted, which needs the source still there, and its code called.

### What is in it

A header, then the data:

| Field | Bytes | |
|---|---|---|
| `CL_TYPE` | 1 | `CLIP_TEXT` (1), the only one for now; 0 when empty |
| `CL_LENGTH` | 2 | the text's bytes |
| `CL_OWN` | 2 | the bytes after the text that are the source's own, 0 for none |
| `CL_FROM` | 17 | the program it came from: its tag's name, ending in 0 |
| `CL_DATA` | | the text, then the source's own part |

- **The text** is for everyone: ASCII, lines ended by RETURN, cells of a
  row parted by a TAB (9).
- **The own part** is for the program named in `CL_FROM`; the others leave
  it alone. `CALC64` needs it for its formulas (below).
- **The type** costs a byte and leaves room for a picture, say. A program
  pastes only the types it knows.
- **The name** the desktop fills in itself.

### The entries

Four at the end of the desktop's jump table. The data is written and read
where it lies, so neither side needs a buffer of its own:

| Entry | Takes | Gives |
|---|---|---|
| `clip_new` | A/X the text's bytes, r0 the own part's, Y the type | A/X a new clipboard's header, filled in and locked, to write the data after; C no room |
| `clip_done` | | the new one takes the old one's place |
| `clip_open` | | A/X the header, locked; C when it is empty |
| `clip_close` | | the clipboard let go again |

- **The old contents stay until `clip_done`.** With no room for a new one
  Copy says so, and the old one is still there. The price: for a moment
  both are in memory.
- The program knows the size first: `CALC64` goes over its cells twice, to
  count and to write.
- A program does both calls within one event, so nobody else comes between
  them. The desktop lets go of what an application that crashed left
  locked, and drops a new one that was never done.
- **The block moves, but is not swappable:** `mem_lock` ends the program
  when a block has no room to come back. The REU is used in another way
  (below).

**What is in it** a program reads from `clip_type`, a byte at a fixed place
beside the desktop's other shared ones: the type, 0 when it is empty. So
greying Paste needs no call, and does not fetch it from the REU.

### In the REU

The clipboard is a very good candidate for the REU (the user, 2026-12-25):
it can be large, lies unused nearly all the time, and is read and written
whole, at moments the user chooses. With an REU it need take no memory of
the C64's between a Copy and a Paste. The entries stay as they are, so
programs notice nothing:

- **`clip_done`** copies the block to the REU through the memory extension
  (`XM_ALLOC`, `XM_STASH`), as the desktop's, and gives the C64's back. Only
  its type stays behind, for greying Paste.
- **`clip_open`** takes a block in the C64 and fetches it back; with no room
  it gives C, Paste says so, and the clipboard is still whole in the REU.
  `clip_close` gives the block back.
- **Copying again** needs room for the new one only, as the old one is not
  in the C64.
- **Without an REU,** or with a full one, it stays in the C64 as above.

The REU is lent in units of 4 KiB, so a small clipboard takes a whole one:
of the 32 in the smallest REU that is no loss. A program still needs room
in the C64 for all of it at once while it copies or pastes; doing that in
pieces, for more than fits there, is for when something needs it.

### The commands and the keys

An **Edit** menu in each program that has it: Cut (C=+X), Copy (C=+C),
Paste (C=+V), with system commands (`CM_CUT`, `CM_COPY`, `CM_PASTE`), so
that input lines can take them too. (`FILER` copies files with a
command of its own, `CM_COPY_FILE`, also C=+C.)

- Cut and Copy are grey while nothing is selected, Paste while the
  clipboard is empty or holds a type the program does not know.
- The set of commands is one for all, so a view that edits sets the three
  when it gets the focus and when its selection changes, as Turbo Vision's
  editor does.

**Selecting with the keys** is **C= with a cursor key.** SHIFT, as other
systems have it, is taken: on a C64 SHIFT makes DOWN into UP and RIGHT into
LEFT. So C=+RIGHT selects to the right and C=+SHIFT+RIGHT to the left. The
menu bar sees every key with C= first and passes on those without an item.
Tried in VICE on 2026-12-25, the keys held down in the scan: all four, with
either SHIFT, come through the menu bar to `NOTEPAD`'s memo as they are
(`KEY_RIGHT`, `KEY_LEFT`, `KEY_DOWN`, `KEY_UP` with `MOD_CBM`), and repeat.

### NOTEPAD

The memo gets an anchor (`M_ANCHOR`): the text between it and the cursor
is selected, none when they are the same.

- **Mouse:** a press puts anchor and cursor there, dragging moves the
  cursor, at the edge the text scrolls. The cursor keys alone, or a click,
  end the selection.
- Selected text is drawn reversed. Its cursor does not blink meanwhile.
- Typing, RETURN and Paste replace the selection; DEL deletes it.
- **A paste that does not fit** (3,072 characters) is refused whole, with a
  message, and the selection stays.
- A TAB is kept in the text and shown as one blank, so cells pasted here
  and copied again still go back into columns.

### CALC64

The sheet gets an anchor cell: the cells between it and the cell cursor are
selected, one when they are the same. So Copy always has something.

- **Selecting:** C= with a cursor key moves the cursor and leaves the
  anchor; a press of the mouse puts both at a cell, and dragging moves the
  cursor, the sheet scrolling past an edge. A cursor key alone, or a click,
  takes the anchor along. The cells selected are drawn reversed; DEL
  empties them all.
- **The text** has the cells as they are: numbers whole, not cut to the
  column, formulas' **values**, as that is what a text wants (an error as
  its name), and text without the `'` that makes it one. A TAB comes
  before each cell of a row but the first, up to the row's last filled
  cell, and a RETURN after every row, the last one too.
- **The own part** has what a paste into `CALC64` needs: five bytes (the
  block's first row and column, its last row and column, 1 when it was
  cut), then a line a filled cell as in a file (`B2 =A1+A2`), formulas as
  they were typed. It is what is pasted when `CL_FROM` is `CALC64`.
- **A formula copied** has its references moved by as many rows and columns
  as it moved itself: `=A1+B1` a row down is `=A2+B2`. A **`$`** before the
  letter or the number keeps that part (`=$A$1+A$2+$A2`, spreadsheet.md);
  it changes nothing else. One that ends up off the sheet is written
  **`#REF`**, which reads as a reference with no cell: the formula stays a
  formula, in a file too, and its error is `#REF`. After a **cut** they
  stay as they were.
- **Text from elsewhere** is put in as if typed: a line a row, a TAB the
  next column, an empty piece emptying its cell. A piece of more than 30
  characters (`EDIT_MAX`), a formula that long once moved, or a block past
  the sheet's edge, refuses the whole paste, with a message: all of it is
  gone through once before a cell changes.
- A paste starts at the first cell selected and replaces the cells it
  covers, the empty ones too, and works out the sheet once, at its end.
  What is selected stays as it was. With no room for a cell midway, what
  went in stays, and a message says so.
- **While typing** the three commands are the input line's, by the rule
  for *Input lines* below: Copy and Cut take the whole line, Paste puts the
  clipboard's first line, up to a TAB, in at the text cursor as far as it
  fits.

### Input lines

Paste puts the text's first line in at the cursor, as far as it fits; Copy
and Cut take the whole line, as an input line has no selection. In a dialog
C= and a letter chooses a button first, where one has it.

### Building it

1. The clipboard (`src/desk/clip.s`) and its entries. Tests: replaced only
   when done, no room, the own part, a program that ended or crashed; with
   the REU (a stand-in, as `test_ramdisk`'s) and without. **Built
   2026-12-25** (API 22, `sdk/clipboard.inc`, `tests/test_clip.s`): 469 bytes
   of the desktop's. The name is the active window's application's. In VICE,
   with an REU and without, `tests/files/cliptry.s` copied 2,300 bytes, was
   quit, and read them back when started again; with the REU nothing of them
   was in the heap meanwhile.
2. `NOTEPAD`: selecting, then the Edit menu. **Built 2026-12-26**
   (`apps/memo.inc`, `apps/notepad.s`, `tests/test_notepad.s`): the file is
   3,278 bytes on the disk, 791 more. `CM_CUT`, `CM_COPY` and `CM_PASTE` are
   24 to 26. While the mouse drags, the text is locked only during each step,
   and of moves waiting in a row only the last is drawn. A typed character
   shows as fast as before (12 frames). Checked in VICE with an REU and
   without: selecting with the keys and by dragging, scrolling past the
   edge, the three commands, and a paste in a `NOTEPAD` started again.
3. `CALC64`: selecting, text in and out, then the own part with references
   moved. **Built 2026-12-26** (`apps/calc64.s`,
   `tests/test_calc64_clip.s` with 173 checks): 1,801 bytes more in memory
   (text 6,145 to 7,887, data and bss 1,685 to 1,744). Checked in VICE on
   the usual and the debug build: selecting with the keys and by dragging,
   scrolling past an edge both ways, the Edit menu by key and by mouse and
   its greying, a block copied with its references moved, a cut, a paste
   while typing, `NOTEPAD`'s text into cells and cells into `NOTEPAD`.
   - **The room while loading** was what gave way, not the 1,801 bytes
     alone: with `FILER` open, `CALC64` and `NOTEPAD` no longer started
     beside each other, in either order. A program's packed relocation
     tables are unpacked into a block of their own while it loads, 3,188
     bytes for `CALC64` (2,472 before) and 1,359 for `NOTEPAD`, and after
     the code and the data that block had 345 bytes too few (`NOTEPAD`
     last) or 527 (`CALC64` last). So applications keep their tables plain
     now, as the main program does (*How packing works*): `CALC64`'s file
     is 36 blocks (29 with them packed, 22 before the Edit menu),
     `NOTEPAD`'s 16 for 14, all the applications 19 blocks more, 322 free
     on the disk; `CALC64`'s file loads in 10.3 s for 8.5 (a 1541 in
     VICE). With all three running 3,077 bytes are free (`CALC64` started
     first) or 2,955; before the Edit menu 4,878 and 4,756.
   - **Found in VICE:** the input line's view measured itself where the
     sheet's size was wanted, which left no rows shown until the next
     event; a drag draws the input line and goes on, so each move scrolled
     the sheet by a row. The sheet's own size is read now, whichever view
     is drawn (`measure`).
   - `CALC64`'s window had no number then, so no key brought it forward,
     only the system menu: the system numbers the windows since (*The
     menu bar, Lisa and Mac style*).
4. The input lines.

### Left out, and later

- **Linking, later** (the user's idea, a simple OLE): what is pasted
  follows its source, after the Macintosh's *Publish and Subscribe*. A
  program publishes a block under a name, the desktop keeps its text, and
  when the program hands over a new one the subscribers get an event and
  fetch it. Only data and events pass; no program calls another's code. It
  waits for a program that needs it: a chart of a sheet's numbers, or one
  sheet using another's. In `NOTEPAD` it has no use: nothing in a plain text
  says where a linked part ends.
- **Embedding, left out:** a sheet inside a text, edited in place. The text
  would need the sheet's code in memory to draw it, and files of another
  kind than plain text to keep it in, and there are two programs that would
  use it.
- **Several clipboards,** a window showing what is in it, and keeping it on
  disk: not until asked for.

## The kernel on its own

(Planned 2026-12-19, not built; the user's idea: the kernel as a base
for anything, a game as much as the desktop.)

The system is two things in one file: a **kernel** that any program on
a C64 could use, and the **desktop** (Turbo Vision and the shell's
applications) built on it. Measured on 2026-12-19, code and variables:

| Part | Size | What |
|---|---|---|
| `src/kernel` | 5.3 KiB | memory manager, interrupts, keyboard, pointer, events, arithmetic, error page |
| `src/io` | 4.6 KiB | requests, extensions, the o65 loader and unpacking |
| `src/tv` | 13.0 KiB | views, groups, windows, menus, dialogs, controls, the memo |
| `src/desk` | 3.5 KiB | applications, libraries, the desk |

About 10 KiB is the kernel; the desktop is two thirds of the whole. A
program that is not a desktop application, an adventure game say, has
no use for windows and menus, but every use for the rest: loading
packed and relocated files, libraries on demand, purgeable memory as a
cache, requests that read a drive while the program goes on,
extensions with entry tables, the error page. An isometric adventure on
the sea (the user's idea) would read the next area while the player
sails towards it, keep the areas behind purgeable, and load its renderer
and sound as libraries.

So the kernel is made to stand alone, and the desktop becomes the first
of the programs that run on it.

- **The main program.** The kernel runs one main program, of a new
  kind, `KIND_PROGRAM`: the one its build names (decision 1). Its tag
  has one routine, `run`, called once it is loaded. The desktop is the
  main program of the desktop's build: `DESKTOP`, Turbo Vision and the
  desk (`src/tv`, `src/desk`'s desk and applications), whose `run`
  starts the shell. A game is the main program of its own build. The
  kernel keeps what every program needs: memory, loading, libraries,
  requests, extensions, interrupts, the input's state, the error
  page; it knows nothing of the desktop. (The pointer leaves it in
  10c: *Input, not a pointer*.)
- **Two jump tables, at fixed addresses** (the user's choice of the
  three ways weighed, 2026-12-19):
  - **the kernel's**, at `$0400`, with the kernel's entries only;
  - **the main program's**, at a fixed address of its own after it,
    with the main program's entries. The main program's tag names its
    entry table; the loader copies it there when the main program is
    loaded. The kernel only keeps the room free.

  Programs call both as they call the jump table now: `jsr
  open_window` is a JMP at a fixed address, so a desktop application
  costs no more than today. The desktop's applications, widgets and
  libraries call the desktop's table; a game's own parts (its rooms, its
  overlays, read as they are needed) call the game's, which holds what
  the game's engine offers them. The class tables at `$0340` are the
  desktop's: they move into the main program's room. So does the zero
  page the desktop alone uses (`self`, `target`, `vector`): the kernel
  keeps a range of the zero page for the main program, which uses it as
  it likes.

  Weighed and not taken: the desktop's entries in the kernel's table,
  filled when it loads (the kernel would know the desktop, and a game's
  kernel carry 45 dead entries); `DESKTOP` as a library reached through
  `LIB_ENTRY` (some 18 bytes a routine in every application) or through
  imports the loader binds (a dynamic linker in the kernel, and
  libraries that may never move while used).

  The kernel's entries are numbered afresh without the desktop's, so
  every program is built again and `API_VERSION` goes up: files built
  before are refused, not run.
- **Frames, not only events.** A game runs once a frame. The kernel's
  raster interrupt stays as it is (the user's decision, 2026-12-19):
  the kernel's own, twice a frame at fixed lines (below the text area
  for the whole round: the extensions' chain, the keyboard scan,
  `ticks`; half a frame later the chain again, so the 1351 is read
  twice and a fast mouse never moves 32 steps or more between two
  readings, which modulo 64 would look like the other way). Programs
  get:
  - a counter of frames (`ticks`, which is there) and `frame_wait`,
    which returns at the next frame, for a main loop;
  - **frame hooks**: routines the kernel calls from its interrupt, at
    its own lines, with no line of their own. `frame_hook` (a routine,
    and the round: the whole one, or both) adds one; `frame_unhook`
    takes it out. The desktop's pointer hooks into both, so it moves as smoothly as now; a game may hook
    its own (a timer, its logic once a frame). It is the chain the
    extensions have, opened to libraries and the main program; a main
    program's hooks (and its libraries') go when it ends;
  - hooks run in the interrupt with the kernel's rules: short, and
    nothing that waits.
  For keys held, as a game wants them, `key_down` (A a key) reads the
  keyboard's matrix as it was last scanned. For events: *Events, the
  kernel's*.
- **No raster splits** (the user's decision, 2026-12-19). A program
  gets no raster line of its own: no splits (a status line in another
  mode, a scrolling playfield under a still one, colour bars), no
  sprite multiplexer, nothing timed to the beam. One that needs them
  does not use this kernel. (Weighed and dropped: a raster list of
  lines and routines, with the kernel's own work as entries the program
  moves or puts in the lines no screen shows; those lines are where
  scrolling games race the beam shifting colour RAM, and every rule
  the list needed made it harder to explain than to leave out.)
  Raster entries with a stated guarantee (a routine starts within so
  many cycles of its line, except just after the kernel's two lines and
  while a file is written), for a sprite multiplexer, may come later:
  they would be added (new entries at the end of the kernel's table,
  `API_VERSION` raised), not changed, so nothing built before breaks;
  taking splits out once given would. Until then the kernel's own
  interrupt work is kept short and, from 10c on, measured: what such a
  guarantee would rest on.
- **The screen is the program's.** Today the kernel puts the screen,
  the character set and the pointer's sprite in the VIC-II's bank 3 at
  fixed places. A program that runs alone chooses the bank, the mode
  (text, multicolour text, bitmap, multicolour bitmap) and where the
  screen and the graphics go, through the kernel (`video_mode`), which
  keeps the interrupt's lines right for it. The memory it needs at a
  fixed place (a bank for the VIC-II) it takes with `mem_reserve`
  (A/X the start, Y pages): a fixed block at that address, or C set
  when something is there; taken first, before much is loaded, it is
  always free.
- **Input, not a pointer** (the user's decision, 2026-12-19). The
  pointer (its sprite, its place, double clicks, and the mouse events in
  text cells the desktop gets: `src/kernel/pointer.s`, 527 bytes) is
  the desktop's and goes into `DESKTOP`. The KEXTs (`1351`, `JOY`)
  only report what their device does: how far it moved and which
  buttons are held, as they do now. The kernel keeps that as state (the
  movement since it was last read, the buttons held), and the main
  program reads it each frame (`input_read`: the movement, the
  buttons). The desktop moves its pointer by it, from either device; a
  game uses the mouse or the joystick as plain input, or draws a pointer
  of its own, in its own mode and in pixels. A game's build has no
  pointer code at all.
- **Events, the kernel's** (the user's decision, 2026-12-25). A game
  need not have an event loop: many read the joystick and the keys held
  once a frame and nothing more. So the queue was a library, `EVENTS`,
  from step 10c on, which a game could leave out. Taken back: events
  are only one of the things a game may not need, and the library cost
  the desktop some 730 bytes of the heap, while the kernel's own room at
  `$E000`, outside the heap, had 1.8 KiB nobody could use.
  - **the kernel** (`src/kernel/events.s`) keeps the input's state
    (`key_down`, `key_matrix`, `input_read`) and, after each frame's
    scan, puts keys going down and up and a held key's repeat into the
    ring of 63 events: no start or stop, no frame hook. `queue_get`,
    `queue_peek`, `queue_put` (from the main loop or a frame hook) and
    `queue_flush` are in its jump table. A program that reads the state
    leaves the queue be. When a main program ends its events are
    forgotten; keys pressed while the next is read are kept, and the
    desktop flushes them as it starts.
  - **calling the views' methods is `DESKTOP`'s:** `get_event` with its
    idle work, the modal loop and the routing to the views'
    `handle_event`. So are the mouse events, made by its pointer.
  - **A kernel configured by its build** (the user's idea, not built;
    what to do with it is still to be decided): switches that leave
    parts out of a game's own build. The room gained is at `$E000`, so
    it is worth something only if the build also gives it to the
    program.
- **Sprites:** the kernel hands them out (`sprite_take`), so the
  desktop's pointer and a program's sprites do not fight. Eight at
  most: a multiplexer needs raster lines (*No raster splits*).
- **Sound** is the extensions' (`KIND_SOUND`): a SID, two SIDs, or a
  later sound cartridge, matched as drives are, with its player called
  each frame by the interrupt chain extensions already have. Programs
  play effects, and later music, through the extension's own entries,
  found by its kind (decision 4); the kernel itself makes no sound. The
  design is in *Sound*.
- **Drawing stays out of the kernel.** The kernel owns the hardware
  (modes, banks, frame hooks, sprites, sound devices); what is drawn
  with it (tiles, isometric rooms, a text window, a scroller) is
  libraries' work (or the main program's: the desktop draws its own
  windows), so a program loads only the drawing it uses.
- **Memory gained.** Without `DESKTOP`, a program has the kernel's 10
  KiB against the system's 26 today: some 16 KiB more, about 44 KiB of
  heap. With the shell, the desktop costs what the system costs now,
  plus a program's header.

- **The boot loader stays, its look is the program's** (the user's
  point, 2026-12-19). A game is booted as the desktop is: the first
  stage, the fast loader, the directory read once, the system (here the
  kernel with the game's build) loaded packed, the extensions after it.
  What it shows is the game's own: a title screen instead of the logo
  and the icon parade. So the boot loader is split in two:
  - **the mechanism**, the same for every build: `stage1.s`'s loading,
    `fast.s`, reading the directory and `EXTENSIONS`, loading `SYSTEM`,
    and the table at `$B000`'s reading routines (`BOOT_OPEN`,
    `BOOT_BYTE`, `BOOT_CLOSE`, `BOOT_KXTS`);
  - **the splash**, chosen by the build: what stage 1 shows right after
    RUN, the screen while loading, and the table's showing routines
    (`BOOT_NAME`, `BOOT_TICK`, `BOOT_ICON`, `BOOT_FINISH`), which the
    kernel already calls and nothing else does. The desktop's splash is
    today's; a game's draws its title, a bar of its own or none, and may
    ignore the icons.

  The splash has the room the loader has: `$B000`-`$BFFF` less the
  fast loader, and the screen and characters at `$C000`. A title in
  bitmap or multicolour graphics needs more (8 KiB for a bitmap); the
  splash may then take a part of the heap's room below `$B000` until
  `boot_end`, as long as the kernel's start-up is told where (the
  table, a field of its own).

What a C64 can do bounds the games: an isometric world moves well a
screen at a time (flip-screen), as the C64's isometric games did, not
in a smooth scroll of the whole screen, which costs more time than a
frame has. A sea of screens, the next read while the player is on this
one, fits.

**Step 0 decisions (user, 2026-12-19):**

1. **The first program is the kernel's build.** A game is built with
   the kernel, so the build names the program the kernel starts:
   `DESKTOP` in the desktop's build (which starts the shell), the game
   in the game's. Nothing on the disk names it.
2. **The desktop as it is now.** `DESKTOP`, the main program, holds what is used most
   (views, windows, menus, dialogs, buttons and the controls the system
   has today) and stays in memory while the desktop runs; the rest are
   widgets and libraries, read when needed and purgeable after, as now.
3. **A program that ends goes back to the desktop.** A `KIND_PROGRAM`
   need not offer a way to end; one that does returns from `run`, and
   the kernel starts its build's main program again: `DESKTOP` (and with
   it the shell) when a game was started from the desktop. A game's own
   build, which has no desktop, resets the machine instead.
4. **Sound is a KERNAL extension** (`KIND_SOUND`), not a library:
   loaded at start from `EXTENSIONS` and matched to the hardware (a SID,
   two SIDs, a sound cartridge) as drives are. Programs reach it
   through its own entry table, named in its tag, not through requests.
   They ask the kernel for the sound extension by its kind (`kext_find`,
   A the kind: A/X its entries), not by its name: which one took the
   hardware depends on the machine.
5. **The demo** (a frame loop, a sprite moved by the joystick, a
   sound) is wanted, but not required for the step. (It had a raster
   split, before splits were left out.)

## Tools and tests

- **Assembler:** ca65 and ld65 from the cc65 suite: segments, macros,
  object files and a linker file that places the segments by the table
  above.
- **The emulator:** VICE (`x64sc`), started by a build script with the
  disk image; its remote monitor gives screenshots and memory dumps for
  tests, as `tools/qemu-test.py` does for SIXTYFOUR OS.
- **Unit tests** of logic that does not touch the hardware (rectangles,
  cutting rows, dirty parts, menu lists, the command set, the heap) run
  under `sim65` from cc65, on the PC.
- **Disk images:** `c1541` from VICE builds the `.d64`.
- **Real hardware:** a C64 with a 1541 or SD2IEC and a 1351 mouse, from
  step 8; PAL and NTSC.

## Step 0: decisions

Made on 2026-12-18:

1. **The repo:** its own, apart from SIXTYFOUR OS; it shares only the
   design. The name is SIXTYFOUR/64 (`quellabs/sixtyfour-64`), the C64
   member of the family, distinct from the PC's SIXTYFOUR OS.
2. **The look:** blue paper, the C64's start-up colours (above), not a
   white Lisa and Mac paper.
3. **The keys:** Mac style (above): F1 the menu bar, the system's actions
   as C= shortcuts, F2 to F8 free for applications, RUN/STOP as cancel.
4. **The assembler:** ca65 and ld65 (not 64tass).
5. **Relocation:** the o65 format from ld65 (not the page trick).
6. **The REU:** last, step 9 after real hardware in step 8.
7. **The first extensions:** the standard serial bus, the 1351 and the
   joystick; fast protocols, CMD drives, GeoRAM, clocks and serial ports
   later.

## Step 1: the skeleton

- The build script, the linker file, a `.d64` with an autostarting
  program, VICE started on it.
- Start-up: the starting program at `$0801` loads the system, puts its
  second part under the KERNAL ROM, sets the IRQ, NMI and reset vectors
  at `$FFFA` and banks BASIC and the KERNAL out; VIC bank 3, screen at
  `$C000`, the character set copied to `$C800`, the theme's paper and
  border, an IRQ on the raster that reads the mouse and then scans the
  keyboard (our own scan, built from quellabs/c64's, with C= and SHIFT,
  several keys, key-up and auto-repeat).
- Until step 7 the system is loaded whole by the starting program and
  needs no disk routines of its own; the input extensions are linked into
  it at fixed addresses, but called through their tags as later.
- The character set: 128 shapes (ASCII letters and digits, punctuation,
  single and double frame lines, scroll bar parts, check and radio marks,
  close and zoom boxes, ≡, the desktop pattern).
- `sim65` running a first unit test.

## Step 2: drawing

- The rectangle routines in signed 8-bit coordinates, from quellabs/c64's.
- Writing a row of cells (screen codes with reversal, and colours) into a
  view, cut to the view, its owners and the screen.
- Cutting a row against the views in front, as `TView::writeView` does:
  only the parts of the row no view in front covers are written, and the
  parts only a shadow covers are written with the shadow's rule.
- Dirty parts (up to four, merged as in the C port) and redrawing them.
- Tests: in `sim65` the cutting and the parts; in VICE screenshots of
  overlapping views.

## Step 3: views, groups and events

- The view record, the class tables, insert and remove, front to back
  order, `makeFirst`, current view and focus, `select`.
- The event queue filled by the IRQ: keys (with C= and SHIFT), mouse
  buttons and moves in cells; auto-repeat of a held button.
- Positional and focused events, the phases, broadcasts, commands, the
  command set, modal views.
- The pointer sprite following the mouse or the joystick: the 1351
  extension from quellabs/c64's mouse driver, with the two fixes above.

## Step 4: the desktop and windows

- The desktop and its pattern; windows with frame, title, number, close
  and zoom boxes, active and inactive frames.
- Moving by the title (outline while dragging); sizing by the corner;
  zoom; close; a window by its number.

## Step 5: the menu bar

- Menu lists and menu boxes, saving and restoring what is under a box.
- The bar showing the active window's menus, changing with focus; the
  system menu.
- Mouse: drag through a menu and let go, or click and click; keyboard: F1,
  the cursor keys, RETURN, C=+letter shortcuts, RUN/STOP.
- A window's own command set, in force while it is active.

## Step 6: dialogs and controls

- Dialog, button and default button, static text, label, input line,
  check boxes, radio buttons, message box; ← and SHIFT+← between
  controls, shortcut letters. Only the controls in the system: the
  others are widgets (step 7).
- A test application with one of each, in VICE.

## Step 7: the shell and applications

Step 7 is built in eight parts, each ending in something that works and
is tested, each needing only the ones before it.

### 7a: memory

- One heap of blocks (`$4E00`–`$BFFF`), no page table: fixed blocks and
  handles, moving, locking, purging; the one allocator everything else
  uses, with its rule for purging (the handle locked longest ago first).
- Unit tests in `sim65` of the blocks and the handles (moving blocks to
  close gaps, purging, locked blocks staying put, code starting a page).
  Nothing visible.

### 7b: relocatable files and the jump table

- The o65 loader: the text into a code handle starting a page, the data
  and bss into a fixed block, its addresses fixed as it loads.
- The jump table at its fixed address; the headers of extensions,
  applications and widgets; the zero page programs share at fixed
  addresses; `sdk/` for building programs.
- Tested in `sim65` by loading small o65 files held in memory, running
  one, and refusing broken ones without keeping anything of them.

### 7c: extensions as files

- The tag, loading every `.KXT` at start with the KERNAL (`OPEN` and
  `CHRIN`) while it is banked in for each call, the system's table,
  probing, starting by priority, the higher version of two copies kept,
  the interrupt chain.
- The input extensions taken out of the system into files: `1351.KXT`
  (`ext/1351.s`) and `JOY.KXT` (`ext/joy.s`). The pointer itself stays
  in the system (`src/kernel/pointer.s`): the extensions report movement and
  buttons through the jump table (`input_move`, `input_buttons`,
  `input_port1`) from their interrupt routines, which get the round
  in A (0 for the frame's, 1 for the half-way one) and use no zero page.
- Visible: the demo as before, its pointer coming from a file, which
  proves the loader on a real boot.
- Matching drives by their start-up message moves to 7d, with the first
  storage extension it serves.

### 7d: requests and the serial bus

- Requests: `begin_io`, `do_io`, work in pieces in `idle`, replies as
  `cmIoDone` events.
- Matching drives by their start-up message (moved here from 7c).
- The standard serial bus storage extension, in place of the KERNAL's disk
  routines: talk, listen, sending and receiving bytes with EOI through
  CIA 2, opening, reading, writing and closing files, reading a
  directory, drive commands and their status, all as requests, in
  pieces. Files and devices in the jump table, through it. Tested on the
  1541 in VICE with true drive emulation, which runs the drive's own ROM.
- Visible: a demo window with a disk's directory.
- The riskiest part: the serial bus's timing, without the KERNAL.
- Writing files is part of 7d (decided; the notepad needs it).

Built:

- `src/io/io.s`: `begin_io` hands a request to the extension that took its
  device (`IO_NO_DEVICE` when none did), `do_io` waits for one while
  running the extensions' `idle` routines, `io_reply` marks one done.
  Replies naming a view wait in a list; `get_event`, when there is no
  event, delivers the oldest as a `CM_IO_DONE` broadcast with the request
  as its info, then gives the extensions their `idle` turn.
- `src/io/kxt.s` asks drives 8 to 15 for their start-up message, as
  "Matching" says; `src/io/ext.s` gives each drive its storage extension by
  that rule and gives back those no drive took.
- `IEC.KXT` (`ext/iec.s`, for any drive) works off one request at a time,
  eight bytes a piece. Reading never stops the machine between bytes:
  the drive waits for the C64, which looks once a turn. Writing
  waits for the drive, which may open a file or store a sector meanwhile
  (up to a few seconds), and so do the bytes under ATN; since 2026-12-22
  with interrupts on (*Saving without stopping the pointer*). Timeouts use CIA 1's
  timer B.
- The demo's Test menu has Directory: drive 8's directory in a window,
  read in the background.
- Tested in VICE with true drive emulation: the directory; a 300-byte SEQ
  file written and read back byte for byte with `c1541`; `I0` sent and
  the status read. In `sim65` (`test_ext`): matching by message, score
  over priority, a probe declining a drive, unused extensions given
  back, the idle chain, routing, `IO_NO_DEVICE`, and replies delivered
  once.

### 7e: applications

- Loading and relocating an application file from disk, its `init` and
  `quit` entry points; every window belongs to an application; the list
  of running applications in the system menu; quitting one (asking its
  windows, `valid(cmQuit)`); RUN/STOP+RESTORE ending the active one.
- Visible: an example notepad, started from a demo menu for now.
- Application files have no suffix, as extensions (decided): the kind is
  in the tag.

Built:

- The system's class tables at `$0340` (`sdk/classes.inc`), and the
  routines of views, groups, windows, dialogs, commands and the cursor in
  the jump table: an application builds its windows and its own classes
  on the system's.
- `src/desk/app.s`: `app_start` reads an application from drive 8 through
  requests, as o65 with `KIND_APPLICATION` wanted, into memory of an
  owner of its own (16 and on, six at once), and calls its `init` with
  that owner; `open_window` (jump table) marks a window with it
  (`W_OWNER`) and puts it on the desktop. The system menu lists the
  running applications by their tag's name; choosing one brings its
  front window forward. Quit asks the active window's application's
  windows (`valid(CM_QUIT)`) and ends it if they agree; so does
  `app_quit` (jump table), for its own menu. An application whose last
  window closed ends too. Ending waits for its command to come round, so
  none of its code is running: its `quit` is called, its windows taken
  off, its memory given back by owner.
- RUN/STOP+RESTORE: the NMI reads RUN/STOP in the keyboard matrix; with
  an application's window active, it starts the stack again, takes modal
  dialogs off, ends the application without asking, draws the screen
  and goes on with the event loop.
- `src/tv/memo.s`: the memo (`TMemo`), text of several lines in a block the
  program gives, lines ended by RETURN: typing, DEL, RETURN, the cursor
  keys, HOME, CLR, a click places the cursor; it scrolls to keep the
  cursor in sight, grows with its window, and notes changes
  (`M_CHANGED`). `memo_reset` after new text. (Since 2026-12-23 in
  NOTEPAD, `apps/memo.inc`: see "NOTEPAD first" under the memory plan.)
- `apps/notepad.s`: the example, in Test's Notepad. File: Open, Save,
  Save as (a name dialog with an input line), Quit Notepad; SEQ files on
  drive 8, replaced with `@0:`, the drive's status read after opening and
  writing. Asks to save unsaved changes before its window closes or it
  ends.
- The menu bar shows the menus of the frontmost window that has some: a
  dialog, which has none, leaves the bar to the window behind it, as on
  the Mac.
- Found on the way: the raster IRQ could stop for good at start, as
  `screen_on` wrote back $D011's raster bit 8 as read; the cursor's
  blink froze after a long wait (a signed comparison); and the event
  queue, 15 events, lost keys typed fast while a view was drawn: now 63.
- Tested in VICE with true drive emulation: starting Notepad, typing,
  Save as, quitting it, starting it again and Open; the question before
  unsaved changes are lost; a missing application's message.

### 7f: widgets

- The widget file, loading and sharing widgets, counting their users;
  a widget's code locked while used, purgeable after, through the
  allocator of 7a.
- The scroll bar, list viewer and list box; then the file dialog, which
  reads directories through 7d.

Built:

- Tags: an application's and a widget's name the widgets they need after
  their own name, each ending in 0, the list in another 0 (`NEEDS` in
  `sdk/tag.inc`); a widget's tag gives `TAG_CLASSES` and `TAG_ENTRIES`.
- `src/desk/widget.s`: `use_list` takes an application's widgets into use
  before its `init`, reading each from drive 8 (`app.s`'s `load_file`,
  as o65 with `KIND_WIDGET` wanted) into the system's memory with the
  widgets it needs, and counting users; `release_list` gives them back
  when the application ends. In use, a widget's code is locked; after its
  last user, purgeable; one asked for after its code was thrown away is
  read again. Eight known at once. Jump table: `widget_find` (A/X its
  entries, r1 its classes), `widget_use`, `widget_release`; SDK macros
  `WIDGET_CLASS` and `WIDGET_ENTRY`.
- For views of programs' own: the draw buffer, `buf_at`, the mouse in a
  view and `cursor_on` at fixed addresses from `$C440` (`src/kernel/shared.s`,
  `sdk/sixtyfour.inc`); `buf_fill`, `buf_text`, `write_row`,
  `mouse_rel`, `get_event` and `send_message` in the jump table.
- The system's variables moved from the top of memory to `$C440` (after
  the pointer's sprite, free until now), so the code at `$E000` has room.
- Double clicks: a press in the same cell within 25 frames of the last
  has `BUTTON_DOUBLE` in its buttons (Turbo Vision's `meDoubleClick`).
- `SCROLLBAR` (`widgets/scrollbar.s`, `sdk/scrollbar.inc`): vertical or
  horizontal; arrows step and repeat while held, the track pages, the
  thumb drags; changes broadcast to its owner (`CM_SCROLLBAR_CHANGED`).
- `LISTBOX` (`widgets/listbox.s`, `sdk/listbox.inc`), needing SCROLLBAR:
  texts from a table, the bar's value the focused item as in Turbo
  Vision's `TListViewer`; clicks, the cursor keys, HOME, CLR and a
  letter move the focus (`CM_LIST_ITEM_FOCUSED`), a double click or
  SPACE selects (`CM_LIST_ITEM_SELECTED`).
- `FILEDLG` (`widgets/filedlg.s`, `sdk/filedlg.inc`), needing LISTBOX:
  `FD_RUN` with a title, a name and a file type; drive 8's directory
  read into a block while it is open, the system's own files
  (EXTENSIONS) left out; a focused file's name goes into the line.
- The notepad uses FILEDLG for Open and Save as, in place of its own
  name dialog.
- The memo may have a vertical scroll bar (`M_BAR`), as Turbo Vision's
  editor: the first line shown its value, the lines less the rows its
  highest; moved by hand, it scrolls the text and the cursor stays. The
  notepad has one along its window's right edge. The memo's cursor is
  now drawn over the character under it, so it blinks on text too.
- Tested in VICE: the notepad starting with its three widgets; Save as
  and Open through the file dialog; the scroll bar's arrows; a click
  focusing an item; a double click opening a file; EXTENSIONS not
  listed. Not yet: dragging the thumb, a list longer than its box.

### 7g: the shell

- The directory window for each drive, made with the list box widget,
  and starting a program from it. The shell takes the demo's place at
  start.
- The extension manager (user's decision, 7f; called the driver manager
  at first): lists the extensions and writes the EXTENSIONS list the
  system loads at start.
- Two example applications running at once (a notepad and a
  calculator), and the jump table documented for application writers.

Built:

- The desk (`src/desk/desk.s`): the program, menu bar, desktop and
  background the shell runs on, painted as soon as the boot loader is
  done; the system menu's About. The demo and its directory window
  moved to `tests/`, where `test_demo` still uses them.
- `SHELL` (`apps/shell.s`), an application the system starts and that
  never ends (`ask_to_end` and `end_app` pass over the desk's owner). At
  first it held the drive windows itself; the user found it loaded too
  much at start, so it keeps small (some 800 bytes, no widgets): an
  icon on the desktop for each drive that answered at start, down the
  right edge, put there with `desk_add`. A click picks an icon (shown
  reversed), a double click opens the drive in FILER (`app_open`).
  (The Special menu, which started EXTMANAGER, was removed on
  2026-12-20: it is started from the filer.)
- The icons are a 2 by 2 floppy in the character set (`CH_DRIVE_TL` to
  `CH_DRIVE_BR`): every printable ASCII code is typeable and the upper
  128 codes are the reversed copies shadows need, so the user chose to
  give up code 31 (free), 127 (DEL, never typed) and the default button's
  » « (now `>` `<`).
- `FILER` (`apps/filer.s`), as Windows Explorer: one application holding
  every drive's window. `app_open` (A/X a name, Y an argument) starts an
  application with the argument in X at `init`, or, when it runs
  already, broadcasts `CM_APP_OPEN` (info: its owner, the argument) to
  the desktop's windows; FILER opens or brings forward that drive's
  window. It ends when its last window closes. A window a drive (8 to
  11), its directory in a list box, read with FILEDLG's new `FD_READ` (A the drive, Y the files listed, X the owner:
  a block of names, each with its type's letter after its 0, and a
  table of them). The desktop's icons open the others (its Drives menu
  did too, until 2026-12-22, the user's decision). A double click, SPACE or File's
  Open starts an application (a USR file on drive 8); other files do
  nothing. File's Rename, Delete (after asking) and Copy work on the
  focused file with the drive's DOS commands (`R0:`, `S0:`, `C0:`), or,
  copying to another drive, a block of 254 bytes at a time; the drive's
  error is shown as it gives it, and the directory read again.
  Each file has its size in blocks beside it (2026-12-22: DIRECTORY keeps
  them, 2 bytes a file; the list box calls FILER's routine, `LB_DETAIL`,
  to add a column). The files are listed by name; View's By name, By
  type, By size (the largest first) and On disk choose the order, for every window, until FILER ends. The
  table of names is sorted (a Shell sort, capitals, small and shifted
  letters alike), not the names, which stay in the disk's order: another
  order needs no reading (2026-12-22). DIRECTORY does it (`DIR_SORT`, its
  version 2; `tests/test_dirsort.s`), and FILEDLG lists by name with it
  too. A shifted letter in a name ($C1 to $DA) shows as its capital
  (2026-12-22; reversed before): lists, message boxes and titles leave
  bit 7 of a character off as they draw it, so the name itself keeps the
  byte the drive needs. NOTEPAD draws a document's the same way, and
  saves them as they were (2026-12-23).
- The shell is the desk (`desk_menus`, so it is neither quit nor
  ended), with no menus or command routine of its own (both 0): with no
  window active the bar has only the system menu. Jump table: `app_start`, `desk_menus`, `drive_known`,
  `app_open`, `desk_add`.
- FILER and its three widgets (34 blocks) are read through IEC, without
  the fast loader: its first start takes some 35 s. Loading through the
  fast loader after boot (saved for later) would help: done after 7h,
  about 14 s now.
- Widgets, checked with their dependencies (FILEDLG needs LISTBOX, which
  needs SCROLLBAR): counted users confirmed in VICE (2/2/1 with the
  shell's widgets, 3/2/2 with the notepad too, back after it quit).
  Fixed: a dependency that could not be read was given back twice; a
  widget given back once too often wrapped its count; a widget needing
  itself through others is refused (it would never be freed); a slot
  whose code was purged is taken first, so its data block goes too.
  FILEDLG and LISTBOX found their widgets once and kept the addresses,
  which go stale when a widget waits unused in memory while one it needs
  is purged and read elsewhere: they find them on each call now
  (documented in `src/desk/widget.s` and applications.md).
- The boot loader loads the shell with the extensions (`kxt_load`, the
  fast loader), so it counts in the progress bar; `LOADER` grew to
  `$0B00` and `RESIDENT` moved to `$BB00`.
- Drives are reset and asked who they are one at a time: resetting them
  all first hung the bus with two drives (a 1541 holds DATA while it
  starts again).
- `EXTMANAGER` (`apps/extmanager.s`), started from the filer (since
  2026-12-22 it lists by name, and looks at every USR file, not only the
  first 16: the system disk has 20):
  the USR files on drive 8 whose tag is an extension's (read from the
  first header option, as the system does), as check boxes, checked as
  EXTENSIONS names them. Save writes `EXTENSIONS.TMP` first, then
  scratches the list and renames the new one into its place; it refuses
  a list without a storage extension. Changes take effect at the next
  start.
- The extension manager reworked (user, after the fast loading): a list
  as the filer's, one extension a line with a check box in front
  ("[✓] IEC"), and a scroll bar (LISTBOX), instead of a cluster of check
  boxes; up to 16 shown. A press on a line's box checks or clears it,
  as do SPACE and a double click on the line. It reads the directory
  itself, as LOAD"$" gives it, so it needs no FILEDLG. Save refuses
  more than 8 checked, as many as the system loads. The
  scroll bar is grey, with no thumb, when there is nothing to scroll
  (2026-12-23, the user's idea, after seeing it hidden): SCROLLBAR does
  so at a highest value of 0, so the notepad's too. Tested in VICE:
  the list, a box clicked, SPACE, the refusal, a save read back.
- `CALCULATOR` (`apps/calculator.s`): whole numbers from -2^31 to
  2^31 - 1; a keypad of buttons that cannot be selected (so every key
  comes to the window) and the keyboard; Error on overflow and division
  by 0.
- Arithmetic in the kernel (`src/kernel/math.s`): `mul8`, `mul32`,
  `div32` in the jump table, used by rectangles, the scroll bar and the
  calculator; `tests/test_math.s`.
- The sources in folders: `src/kernel`, `src/io`, `src/tv`, `src/desk`,
  `src/include`; the include files programs use moved to `sdk/`. A
  test's `; links:` names a source wherever in `src` it is.
- [Writing applications](applications.md): the file, the tag, starting
  and ending, views and classes, events and commands, menus, dialogs,
  memory, drives, widgets, arithmetic, and every jump table entry.
- Tested in VICE: the drive icons, picking one, FILER from an icon and a
  second drive's window in the same FILER, starting NOTEPAD and
  CALCULATOR, the missing-drive message, Rename, Delete, Copy on one
  drive and to drive 9, a DOS error, the extension manager reading and
  saving the list, the calculator's keys and errors.

### 7h: moving code (moved to step 9)

Looked at after 7g and moved to step 9 (user's decision, 2026-12-19):
it gains less than hoped, and nothing runs short of memory yet.

- Only the code would move. An application's views and variables stay
  in their fixed block, so the gap a quitting application leaves closes
  only in part.
- It brings a rule nothing can check: an application keeps no address
  of its own code in its variables. One that breaks it crashes only
  after another application quits.
- The REU needs moving anyway (code coming back goes wherever there is
  room), so it is built in step 9. The design first written here (a
  purgeable table, moving only after an application ended) was replaced
  on 2026-12-20: see *Step 9, before the REU: the heap made ready*.

### Loading fast after boot

Done after 7h was moved (user's choice, 2026-12-19).

- **A lost byte.** Programs read after boot failed now and then ("could
  not be started", "It needs FILEDLG"). The drive got the name or a
  command without its last byte, and answered `62, FILE NOT FOUND` or
  `32, SYNTAX ERROR`. That byte goes with EOI, which the drive answers
  by pulling DATA for only some 60 microseconds. IEC.KXT's polling loop
  took some 37 cycles a pass, and a bad line adds 40, so it sometimes
  missed the pulse, waited 10 s for it and gave up on the byte. Now a
  pulse not seen within a millisecond counts as missed, and the bits
  follow (the drive is already waiting for them). Found with a log of
  the bus; a breakpoint in the drive changed the timing enough to hide
  it.
- **Reading fast.** `UNIT_FAST`, added to an `IO_OPEN`'s unit, asks for
  a file to be read fast (`sdk/request.inc`). IEC.KXT asks the drive
  once whether it runs a 1541's DOS (M-R). If so it writes the boot
  loader's drive program into it and starts it with the file's name,
  and reads the first block at once, so a missing file gives
  `IO_NO_FILE`. After that, a block comes in each piece of work. Any
  other drive, or a program that does not start, gets the usual
  `IO_OPEN`, and `UNIT_FAST` is taken away. The system's loader
  (`load_file`) asks for it for applications and widgets. Interrupts are
  off only for a byte and its handshake. A byte waits for a raster line
  where the VIC-II takes no cycles: no bad line, and not the pointer
  sprite's lines.
- **A program could fail to load while the pointer moved** ("could not be
  started"): two bits came late, now and then, for two reasons. The
  interrupt moves the sprite while it is being drawn, and the VIC-II goes
  on at the old lines; `byte_in` now waits 32 lines once the sprite has
  moved. And the VIC-II compares only 8 bits of the line, so on PAL a
  sprite in the top six lines is fetched again from line 306 on, into
  lines 0 to 19 of the next frame; those are refused too then. Found by
  comparing each byte with the disk, with its raster line. Sprites 1 to 7
  are not looked at: a program that shows them must not read a file fast
  meanwhile.
- **The drive program is shared:** `ext/fast1541.inc` holds the
  constants and `ext/fastdrive.inc` the program, which both the boot
  loader and IEC.KXT include. What must fit its timing on the C64's side
  is in `fast1541.inc` too, as macros: the bad line check and reading a
  byte's four pairs. It now finds the disk's ID itself (a SEEK
  job on the directory's track): after the system resets the drives,
  the DOS no longer knows it, and every block read failed with job error
  `$0B`.
- **Written once per run of loads.** Writing the program (358 bytes
  through the drive's command channel) took about 2 s. IEC.KXT
  remembers that it is still in the drive until another request uses
  that drive, so an application and its widgets need it written once.
- **Measured in VICE:** FILER with its three widgets in about 14 s
  instead of 35. Each file still costs about 1.2 s to find, and each
  block about 240 ms, more than a turn of the disk. The 1541 reads ahead
  in its interrupt, which waits for the sector, so it sends nothing
  meanwhile. A reader of the drive's own (*The boot loader*) is the next
  gain. IEC.KXT grew from 1.6 to 3.3 KB on disk.

### Saving fast

(Planned 2026-12-22; tried the same day and not built, in favour of
*Saving without stopping the pointer* below, which is.)

The plan was a writing part of the drive program: the DOS opens the
file, the program takes its bytes fast and hands each to the DOS's own
routine (`$CFB7`, the byte in `$85`, the channel by `$83` and `$84`),
and the DOS closes it. Tried in VICE with a drive program that makes the
bytes itself:

- **It works for new files:** 10 to 5,000 bytes right, the DOS's errors
  (72, 26) left in its error channel. An error never returns to the
  program: the DOS sets its stack again and goes to its idle loop, so
  the C64 would have to notice by a timeout.
- **Two buffers cannot be taken.** With buffers 2 and 3 marked in use,
  replacing a file (`@0:`, as NOTEPAD and CALC64 save) ends in `70, NO
  CHANNEL` at the close, and the saves after it cross-link blocks: a
  damaged disk. The standard protocol does the same with two buffers
  gone, so it is the DOS that needs them. With only buffer 3 taken every
  replace was right, but then the writing part has 256 bytes, and cannot
  stay in the drive with the reading program (358).
- **It gains little.** 5,000 bytes to a new file took 16.0 s by the
  standard protocol and 12.8 s this way, before sending the bytes and
  writing the program into the drive (some 1.4 s, estimated) are
  counted: most of the time is the DOS writing its blocks.

### Saving without stopping the pointer

(Built 2026-12-22, `send_byte` in `ext/iec.s`.) What was wrong with
saving was less its time than that everything stood still: IEC.KXT
waited for a busy drive with interrupts off, as a listener that is
ready takes 200 microseconds without the bits for EOI. Now it waits with
them on:

- **A byte that is not the last:** CLK is let go for a moment only
  (some 200 cycles, interrupts off) and pulled again when the drive did
  not answer. A drive that saw it just then lets DATA go all the same
  and takes the CLK pulled for the start of the bits, for which it waits
  without a limit; `send_byte` sees DATA let go and sends them.
- **The last byte** waits with CLK let go and interrupts on: an
  interrupt only makes longer the pause that tells EOI.
- **Under ATN every drive listens.** One that is ready waits for the
  others to let DATA go before it looks at CLK again, so it takes none
  of those moments for a bit. Read in the ROMs of the 1541, 1541-II,
  1570, 1571 and 1581; the 1540's lacks it.
- **Nothing in the drive,** so it is the same for every drive, and
  covers opening and closing too.
- **Measured in VICE** (PAL; a main program saving through `do_io`, a
  frame hook timing the longest the interrupt was held up; a 1541 as
  drive 9 beside each): the saves take as long as before, and

  | Drive 8 | Longest without interrupts, before | Now |
  |---|---|---|
  | 1541 | 7.3 s | 21 ms (a frame) |
  | 1571 | 8.7 s | 22 ms |
  | 1581 | 2.7 s | 22 ms |

  Every file was read back right, also with one drive spoken to while
  the other was busy opening a file. Not tried: real drives, an SD2IEC.
- The other windows still wait while a drive is busy: `send_byte` does
  not come back to the main loop.

**Found on the way:**

- **Saving after a fast load failed on a 1541** when something was saved
  before it: `71, DIRECTORY ERROR`, and the file was not written. The
  DOS keeps the disk's BAM in a buffer, which the reading program may
  write over. Fixed the same day: the program tells the DOS that the
  disk was changed (`$1C`, `D_CHANGED`), so it reads the BAM again
  before it next opens a file or obeys a command. 4 bytes in the drive,
  nothing on the bus. Checked in VICE on a 1541 and a 1541-II: saves,
  a replace and a rename, each after fast loads.
- **On NTSC the disk did not start** with a 1541: LOADER came in
  garbled. An NTSC C64 is 4% faster than a PAL one, so it read the
  drive's bits too early. Tried in VICE, starting the desktop, the
  first pair may be read 10 to 14 cycles after DATA is let go on PAL
  and 12 to 15 on NTSC; it was 11. Fixed the same day: 13 for both
  (`FIRST_PAIR` in `ext/fast1541.inc`, for the boot loader and
  IEC.KXT). Checked in VICE: starting, saves and fast loads on a 1541,
  1571 and 1581, PAL and NTSC, and with the older NTSC VIC-II (6567R56A)
  on a 1541. Real machines are still to be tried.

### Reading by place

(Built 2026-12-22 for drives that run a 1541's DOS; the first part of
*Segments*, "One file, reached by place". Segments are read by it.)

- **A place** is 4 bytes: track, sector, a count of the times the disk
  may have been changed, and the number of the upload of the drive
  program. The drive program compares the last two with its own and
  refuses a place that does not have them (`IO_NO_FILE`).
- **A disk changed** is noticed whatever its ID: the DOS writes 1 in
  `$1C` when its write protect sensor changes, as it does when a disk
  goes in or out. The drive program leaves `$81` there; when it does
  not find that at its next start, it counts one up. Bit 0 set makes the
  DOS read the BAM again, as before; it then puts 0 there, so a file
  opened the usual way ends the places too. The disk's ID, tried
  first, let the wrong file be loaded from a copy with the same ID.
- **The requests** (`sdk/request.inc`), beside `UNIT_FAST`: `UNIT_PLACE`
  opens at a place (`RQ_PLACE`) with no name, `RQ_SKIP` blocks passed
  over; `UNIT_AT` opens a file by its name from block `RQ_BLOCK` on. An
  `IO_CLOSE` with `UNIT_PLACE` gives the place of the first block read,
  with `UNIT_AT` that of the block after the last one read (0: none, or
  not known). So a place is asked for at the close, by those who want
  it; it costs an `M-R`, some 35 ms.
- **The drive program:** a name that starts with 0 is a place, and one
  byte more says how many blocks to pass over. The disk's ID is read
  from the place's own track, so the head does not go to the directory.
  The program is now 482 of the 512 bytes it can have.
- **Not for libraries** (tried, taken out; the user's decision): the
  kernel kept the places of the last eight files `load_file` read. In
  VICE on a 1541 a library read again took 1.1 to 1.4 s instead of 2.5
  to 3.5, but it cost 321 of the 715 bytes free in the high area, helped
  only until the drive was used otherwise, and nothing but the drive's
  sensor told that a place was right. Segments keep their places in the
  application's own table, and have the stamp as a second check.
- **Libraries near the directory instead:** the build writes the
  libraries and widgets first, after the boot loader's first stage, so
  they are on the tracks beside the directory's and early in it. Always
  read by name. In VICE on a 1541 one loads in 1.70 s instead of 2.41
  (the mean of the seven; NTSC 1.76 for 2.51); the start is 0.25 s
  longer, CALC64 0.35 s. A 1581 gains nothing, so its disk has them last.
  Nor does a disk the files were copied to in another order.
- **Other drives and the RAM disk** answer `IO_BAD_COMMAND` to an open
  with a place or a block, and give no places, so their files are always
  read by name: still to be built, `U1` for the drives, the page for the
  RAM disk.
- **For whoever reads parts:** the place after counts from the last block
  a byte was asked of. So the kernel's reader asks for 127 bytes at a
  time (`CHUNK`, `src/io/file.s`), two a block, never crossing into the
  next.
- **Tests:** `test_ramdisk` (refused). In VICE on a 1541 (PAL, NTSC) and
  a 1541-II, the places told compared with the blocks on the disk image,
  the data with the file's; while the kernel kept places, the disk
  changed for one with another ID and with the same one, another file
  loaded first.

### Idea: writing in place

**An idea, not decided** (talked over on 2026-12-22, while exploring
ways to random access). Nothing here is approved design; it needs the
user's yes before it is built. Of the ways talked over (reading by
place only, as planned; this; the DOS's relative files; the system
owning the BAM and the directory), it was the one written down.

Reading by place (*Segments*) reaches any block of a file without the
directory. Writing at a place is as cheap, as long as nothing is
allocated: a block that already belongs to a file can be overwritten,
its two link bytes kept, and the BAM and the directory stay as the DOS
left them. So **the DOS still makes and grows files** (a save, an
append with `,A`), and a program that wants a file it can change
anywhere makes it at its size, or grows it by appending, then reads
and rewrites any block. A database, a sheet kept in pages of fixed
size, a swap file, an index.

- **A new command, `IO_REWRITE`:** a block's data (up to its 254
  bytes; the last block's no more than it already holds) written at the
  place in `RQ_POSITION`, as `UNIT_AT` gives it. The link bytes are kept
  as they are, so no file grows, shrinks or changes its chain. No open
  and no close: the place is the whole address.
- **The check against a wrong place:** a stale place (the file
  rewritten, scratched, the disk changed) would overwrite another file,
  which no stamp on reading can undo. So a block written in place
  carries its own check: **its first four bytes of data** are the
  program's (a stamp of the file and the block's number, for example),
  and `IO_REWRITE` writes only when the block on the disk starts with
  the same four bytes; else it writes nothing and answers `IO_STALE`.
  The program then finds the block again by name (`UNIT_AT`). The check
  costs a read before the write, at most a turn of the disk.
- **What each extension does:**
  - **IEC.KXT on a drive that runs a 1541's DOS:** a third entry of the
    drive program (only IEC.KXT writes it, not the boot loader): the block received fast into buffer 0, the block on the
    disk read into buffer 1 and compared, buffer 0 given the old link
    bytes and written by the job queue's write job. A write-protected
    disk or a job error comes back as the error.
  - **IEC.KXT on other drives:** the standard protocol: `U1` reads the
    block into a buffer channel, `B-P` and four bytes read for the
    check, `B-P` to byte 2, the data written, `U2` writes the block.
  - **An SD2IEC on its own file system** has no places (*Segments*):
    `IO_REWRITE` answers `IO_BAD_COMMAND`, and the program writes the
    file whole instead.
  - **The RAM disk:** the place is the page; the data copied into the
    REU after the check.
- **What it is not:** no inserting, no allocation of our own. Those
  need the system to own the BAM, which it does not; were something to
  need them, that is another plan. A file of parts that stays one chain
  is the next idea.

### Idea: files of records in one chain

**An idea, not decided** (talked over on 2026-12-22, after GEOS's VLIR
files). Nothing here is approved design; it needs the user's yes before
it is built. It builds on *Segments* (reading by place) and *Idea:
writing in place*, and needs both.

A VLIR file is a set of records, each its own chain of blocks, found
through an index block the directory entry points at. To the DOS only
the index block belongs to the file: a validate frees every record and
a copier copies one block. **A file of records** gives what VLIR gives
(records by number, any record reached at once, one record changed
without rewriting the others) and stays **one ordinary chain**, so the
DOS's validate, copy and scratch see all of it.

- **The file:** an ordinary `USR` file made by the DOS. Block 0 is the
  **header**: a stamp, then for each record the number of its first
  block in the file and its length in bytes, then a list of free runs
  (below). Every record starts a new block. A record's place in the
  file is a block number, never a track and sector, so the header is
  still right after the file is copied.
- **Every block carries the check of *writing in place*:** its first
  four bytes are the file's stamp (2 bytes) and the block's number (2
  bytes), leaving 250 bytes of data a block. `IO_REWRITE` writes only
  over the block it means, and a reader knows it has the right one.
- **Reading a record:** the header's table gives its first block; the
  block is opened with `UNIT_AT` the first time and with `UNIT_PLACE`
  after, as segments are. The places learnt are kept in memory, in a
  table the program owns (or the library's, below), never in the file:
  a file copied, or rewritten by the DOS, has new places, and a stamp
  or block number that does not match drops the places and finds the
  block again by name.
- **Changing a record in its room:** a record that keeps to its blocks
  (the same count, or fewer) is written over in place with
  `IO_REWRITE`, then the header for its new length. Blocks it no longer
  needs go into the free runs.
- **Growing a record past its room,** with the DOS doing all the
  allocating: the record is written in a free run of the file if one is
  long enough, else **appended to the end of the file** (`,A`, the DOS
  growing the chain), and the header rewritten in place to point at
  its new first block. Its old blocks become a free run. Nothing is
  inserted into the chain, so nothing outside the DOS ever allocates.
- **Free runs are given back when the file is written whole:** a save
  of the whole file (or a "compact" the library offers) writes the
  records one after another with no runs between. Until then a file
  only grows; a file changed often wastes some blocks, which the
  header's list shows.
- **The header's room:** 250 bytes, 4 a record, so some 60 records
  with a short list of runs. A file that needs more gives the header a
  second block, named in the first. GEOS's VLIR had 127.
- **A library, `RECORDS`,** not the kernel: open a file of records,
  read a record into a handle, write a handle as a record, add and
  remove records, compact. It owns the table of places and the header
  in memory. Candidates: a sheet kept as a record per page, a word
  processor's document by page, a database, settings.
- **On drives with no places** (an SD2IEC on its own file system):
  reading by place falls back to reading up to the block (*Segments*),
  and `IO_REWRITE` answers `IO_BAD_COMMAND`; the library then writes
  the file whole on every change. Slow, but the same file.
- **What it costs:** half a block wasted a record on average (as
  VLIR), 4 bytes of each block for the check, and a file that only
  grows between compactions.
- **Applications' files are files of records already** (*Segments*):
  record 0 the core, the others its segments, an application's own
  libraries. They are written whole by the build and never changed, so
  they need none of the growing and rewriting above, nor the check in
  each block (the o65 stamp does its work), and their table is the
  core's option `O65_SEGMENTS`, not a header block.
- **Settled with the user (2026-12-22):**
  - **The two forms keep their own tables:** applications' files in
    the core's o65 option, so they stay o65 files from their first byte
    and start with nothing more to read; data files in a header block,
    read by `RECORDS`, which is loaded only by the programs that use
    it. One reader for both would sit in the loader's resident high
    area and save only a few dozen bytes.
  - **No splicing:** a record that grows is moved to a free run or to
    the end, never given blocks in the middle of the chain. The DOS
    does all the allocating; a file's holes go when it is written
    whole.

### Libraries (built)

As *Libraries* above; built 2026-12-19.

- `KIND_LIBRARY` and the `LIBRARY` tag macro (`sdk/tag.inc`); the
  loader and `library.s` (was `widget.s`) take both kinds; the jump
  table's entries are `lib_find`, `lib_use`, `lib_release`, with the
  `widget_` names beside them in `sdk/sixtyfour.inc`.
- `DIRECTORY` (`libraries/directory.s`), the directory reader, out of
  FILEDLG into a library: FILEDLG, the filer and EXTMANAGER use it. The
  filer needed FILEDLG only for reading and no longer loads it; FILEDLG's
  `FD_READ` stays, passed on to DIRECTORY, for programs built before.
- Packed applications, libraries and widgets (*Libraries* above):
  `src/io/decrunch.s` and the loader's `unpack` (since 2026-12-20
  `read_into` and `unpack_rest`); `Pack-O65` in
  `build.ps1`. The applications went from 41 blocks to 29 (the filer
  from 14 to 9, the extension manager from 11 to 8); the shell, read at
  start through the boot loader, unpacks as the rest. Extensions are
  not packed: the extension manager reads their kind from the header,
  where packing sets bit 7.
- `docs/applications.md`: libraries first, widgets as the kind with
  classes; the rules for both.
- Unit tests: `test_library` (a packed library without classes, a
  widget needing it, read once and taken again from memory, a library
  missing, a file of another kind) and a packed sample in `test_o65`
  (loaded as the plain one, cut short, nothing kept); in VICE, the filer,
  the file dialog and the extension manager with DIRECTORY and the
  packed widgets.

### A spreadsheet (being built)

Designed in `docs/spreadsheet.md` (2026-12-19): CALC64, BCD decimal
numbers (user's decision) in a `DECIMAL` library, formulas worked out
in natural order. A simple first version comes first (2026-12-20): a
sheet of 26 by 255, `SUM`, `AVG`, `MIN` and `MAX`, one column width.
`DECIMAL` is built, with its unit tests; the sheet with numbers and
text, loading and saving, is built and checked in VICE (2026-12-20).
Next: formulas.

Later, on the list (2026-12-21):
- **Undo** of the last change (C= Z): the cell as it was before each
  change kept aside, one record, so a cell cleared or changed by
  mistake can be taken back. CALC64 has no separate edit mode, as Excel
  has; with undo a slip costs nothing.
- **The Open dialog's drive** (built 2026-12-21, designed with the
  user): FILEDLG read only drive 8 (`DEVICE = 8`), so files on the RAM
  disk (device 16) could not be opened from CALC64 or NOTEPAD. Now the
  dialog (36 columns) has the drives as radio buttons beside the list,
  8 to 11 and the RAM disk, as the filer's Copy dialog; a drive that did
  not answer at start (`drive_known`) lists nothing, its label reading
  "Files: not there", without a box, as the radio buttons choose while
  the cursor moves over them. The radio buttons tell no one of a
  change, so the dialog compares them with the drive listed after each
  event it handles. `FD_RUN` takes the drive to show first in r2 and
  gives the one chosen back there (FILEDLG version 3). NOTEPAD and
  CALC64 keep the file's drive in their requests (`open_rq`'s
  `RQ_DEVICE`, `set_drive`), Save writing where Open read. Tests:
  `test_filedlg` (FILEDLG whole, the jump tables stand-ins). In VICE:
  the dialog drawn, drives 9 to 11 not there, the RAM disk read.
  Drives are named `#8` to `#11` and `REU` (the user's terms), in the
  dialog and in the filer's titles, Drives menu and Copy dialog.
  - **DIRECTORY in pieces:** with the filer open, BIG copied to the REU
    did not show in the dialog: DIRECTORY took 2304 bytes in one piece
    (a 2 KB listing and a table for 128 names), and the largest free
    piece was 2079, the filer holding such a block a window. Now it
    reads the listing 128 bytes at a time, keeps only the names and
    types in a handle grown as they come, and gives a block just as
    large (some 20 bytes a file); the dialog's label says "no room"
    when even that fails. Tests: `test_directory` (a stand-in drive
    giving the listing 7 bytes a read).
  - **The RAM disk's types:** a file opened ",S,W" (as the filer
    copies) was kept as type W, listed USR, so the dialog (SEQ only)
    left it out: after ",W" a branch meant always taken was not (the
    flags were the compare's). `test_ramdisk` now checks the listed
    type.
- **Scrollbars for CALC64** (the user's request): a vertical one for
  the 255 rows and a horizontal one for the 26 columns, as NOTEPAD and
  the filer have (`scrollbar.inc`); today the sheet scrolls only as the
  cursor moves.
- **An idle routine for applications** (the user's note): not built;
  long work goes in pieces through requests.

## Step 8: real hardware

- The 1351 in proportional mode and the joystick; NTSC timing; the 1541,
  1571, 1581 and SD2IEC; a stock C64 and a C64C.
- The size budget checked against the table; what is over is cut or
  made optional.
- Done in VICE (2026-12-19): the 1571 (from the `.d64`) and the 1581
  (from `sixtyfour64.d81`, which the build now writes too) boot and run
  the filer and the extension manager, by the usual bus (the fast loader
  is for 1541 DOS only). Boot takes about 70 s on either, against 38 s
  with the fast loader. On the 1581 IEC.KXT missed the drive turning
  round after TALK now and then: the drive holds CLK so briefly that a
  poll a bad line held up passed it by, and the wait then timed out.
  As with the EOI pulse, a turn not seen within a millisecond counts
  as missed. Checked 3 times on the 1581, twice on the 1571 and the
  1541.

## Step 9: the REU

### Before the REU: the heap made ready

(Planned 2026-12-20, not started; the user's decision: keep the
relocation table, so that code can be moved at any time.)

**The heap today.** Its blocks lie back to back, each with a header of
6 bytes (its whole size, kind and flags, owner, master pointer), so the
next block is at a block's address plus its size; free room is blocks of
kind free in the same chain. A block is exactly the bytes asked for and
the header (code alone starts a page); there is no unit to round to.
Every block is placed first fit. When none fits, the heap is compacted
(`mem_compact`): each unlocked handle's block moves down over the free
room before it, its master pointer set again, and purgeable handles go,
the one locked longest ago first. Everything else is a wall the
compaction stops at: fixed blocks (programs' data blocks, the system's,
master pointer groups, applications' own), code (`BF_STAYS`) and locked
handles. With several programs loaded, their code and data cut the heap
into pieces, and free room between two walls cannot come together.

A handle's block is moved, not relocated: its bytes are copied as they
are and only its master pointer changes, so a handle holds offsets, not
addresses into itself. Code needs relocating to move, as it is full of
addresses into itself; hence the table below.

That works, but it is also in the way of swapping later: an
application's views and variables must come back to the very address
they had, and a block that can never move, sitting in those pages,
keeps it out for good. Four changes, made before any REU code:

1. **Blocks that never move at the bottom.** (Built 2026-12-20.) What
   the start loads (the desktop, the extensions, their master pointer
   groups) is taken first fit, as before, and so lies together at the
   bottom of the heap, which reaches only up to the boot loader then.
   Master pointer groups made later are taken first fit too
   (`new_group`), so they stay low, as applications hold their
   addresses and a group can never move. The pool planned for them was
   not needed: with the data zone at the top (item 4), a group low among
   the handles is in nobody's way but the handles', and they move round
   it.
2. **The loader keeps the relocation table.** (Tried 2026-12-20 and
   dropped, with item 3: see there.) Code moves by whole pages,
   so a low byte never changes and a word changes only in its high
   byte; addresses into the data block do not change at all, as data
   does not move. So the table keeps only the entries that hold the high
   byte of an address into the code (a word's second byte, or a `HIGH`
   entry), in the code and the data, one byte each (o65's step
   encoding). Measured on 2026-12-20, linked unpacked:

   | Program | Code | Entries into the code | Of the code |
   |---|---|---|---|
   | CALC64 | 4,668 | 271 | 5.8% |
   | FILER | 1,553 | 120 | 7.7% |
   | EXTMANAGER | 1,641 | 82 | 5.0% |
   | DECIMAL | 1,499 | 103 | 6.9% |
   | LISTBOX | 823 | 29 | 3.5% |
   | NOTEPAD | 780 | 42 | 5.4% |
   | all 13 programs | 15,755 | 824 | 5.2% |

   So 4 to 8% of the code, some 0.8 KiB for everything there is now.
   The table is the application's (or library's), kept as long as its
   code, and not purgeable: thrown away, it would pin the code without
   anyone noticing.
3. **Code a handle that moves by pages.** (Tried 2026-12-20 and
   dropped.)
   It was built for applications: the kernel moved an application's
   code down by whole pages between the desktop's events
   (`mem_move_code`) and fixed frame hooks into it; the desktop fixed the
   table's places, the tag, the shell's routine and menus and every
   view's class; library and widget code went to the top. It crashed in
   VICE, and the cost was judged too high whatever the bug:
   - **No one can say where all the addresses are.** Anything a program
     keeps at run time that points into moved code breaks it: an
     address of its own code or constants put in its variables, or
     another program holding one (a library's entry or class kept in an
     application's own data is the same trap the other way round).
     Nothing checks the rule, and a miss crashes some programs, some of
     the time.
   - **The kernel's room:** the kept tables and the move took some 740
     bytes of the kernel's high area, which was left with 24.
   - **The gain is for later:** it serves swapping applications to the
     REU, which is far off; the REU's own steps (A, and B for handles)
     do not need it, and item 4 already keeps the free room together.

   So code stays `BF_STAYS` and tables are not kept. What follows is the
   plan as it was.

   No longer `BF_STAYS`: a
   handle whose data starts a page and moves by whole pages, with its
   table. Compaction can then close gaps round code as round any
   handle, with or without an REU, and code in the pages an
   application's data must come back to can be moved aside.
   - **Only at a safe moment.** An application may allocate from its own
     handler (`mem_new_handle`), and moving its code then would pull it
     from under itself. So allocating never moves code; a compaction of
     its own, run from the main event loop (`desk_run`) when no
     application's code is on the stack (never in a modal dialog's
     loop), does.
   - **Checked before changing.** A byte is changed only when it still
     lies in the old code's pages, so an operand the code changed
     itself, or a data byte set at run time to point elsewhere, is
     left alone.
   - **What the system fixes itself:** the addresses into the code it
     holds outside the table: the application's tag (its `init` and
     `quit`), the class pointer of every view of its windows (walking
     the desktop), class pointers copied from widgets at run time
     (`WIDGET_CLASS`), its menus (the bar drawn again), the shell's
     `desk_handler`, and frame hooks.
   - **The rule for applications** stays as before: no address of their
     own code kept in their variables at run time.
   - Unit tests in `sim65`: moving a loaded file, an operand changed at
     run time left alone, the safe compaction closing a gap round code.
4. **Data blocks in a zone of their own.** The loader makes one fixed
   block for a program's data and BSS together (`mem_new_block`, beside
   the code's handle from `mem_new_code`); it holds all of its views and
   variables, and cannot move (below). It is not a space set aside but
   a rule of placement:

   ```
   low  [what the start loaded][code, handles ->    free    <- fixed blocks]  high
   ```

   - **Placed at the top.** (Built 2026-12-20.) Once the start is over
     (`mem_fixed_high`, from `boot_done`), a fixed block is taken from
     the top of the highest free block that fits (`find_high`): data
     blocks, and the fixed blocks applications ask for. Handles and code
     are still taken first fit from the bottom. First planned the other
     way round, data low; turned when built, as compacting moves handles
     down: with data low it would pull handles into the gaps between
     data blocks, with data high it packs them away from the data. The
     walls then lie together at the top, and the free room below them
     stays in one piece; an application coming back (see *Swapping
     applications*) mostly meets only other data blocks in its pages,
     and the headers say whose they are.
   - **Starting a page, rounded to whole pages:** left until swapping is
     built. It costs memory now (up to a page for each program) and
     gains only once data blocks go out and come back.
   - **The packed loader's slack:** a packed program's data block is
     taken 96 bytes longer while it is read and cut afterwards
     (`mem_cut_block`), which leaves those bytes free just above it.
     Since 2026-12-23 the bss, cleared later, is that room as far as it
     goes, and a program without data needs none: most data blocks lie
     together with nothing between (672 bytes lost to these gaps with
     NOTEPAD and CALC64 open before, some 70 after). Since 2026-12-26
     there is no slack: the decruncher's writes are counted before they
     are made, the block is taken at its size and `mem_cut_block` is
     gone.
   - **Marked:** (built 2026-12-23) a program's data block has its
     code's handle in `H_MASTER`, 0 in the fixed blocks a program asks
     for itself (*Data goes with its code*).
   - **Kept small: large buffers in handles.** Everything in the data
     block is fixed; a buffer in a handle can move, and later go to the
     REU by itself. The rule for applications: the data block holds
     views and small variables, anything large is a handle, and a handle
     holds offsets, not addresses. Fixed blocks an application asks for
     are for what is short-lived (FILER's and DIRECTORY's directory
     buffers, given back again).
   - **NOTEPAD first** (built 2026-12-22): its text was a buffer of
     3,072 bytes in its BSS, taken in full even when empty. Now it is a
     handle that grows by 256 bytes as the text does (`mem_set_size`)
     and may move between events. The memo (`src/tv/memo.s`) is as it
     was: NOTEPAD gives it a class of its own, the system's with the
     handle locked while it draws or takes an event. Without memory a
     character is refused with a box, the text kept. The handle is not
     marked swappable: with no room to come back, `mem_lock` ends the
     program, and the text not saved would be lost. A text still ends
     at 3,072 bytes (`TEXT_SIZE`): the memo counts all its lines at
     every key, so a much longer one would type slowly. A file longer
     than that, or than memory allows, is read in part and left
     Untitled, so Save does not replace it with the part; and Open asks
     about unsaved changes first. `tests/test_notepad.s`. The word
     processor needs the same.
   - **The memo out of the desktop** (built 2026-12-23): only NOTEPAD
     uses it, so it is part of NOTEPAD now (`apps/memo.inc`), its class
     too, and takes memory only while NOTEPAD runs: 1,188 bytes more
     free without it, 50 more with it open. A widget would be one file
     more to find for NOTEPAD, some 1.2 s; it can become one when a
     second program needs an editor. The desktop's entries after
     `memo_reset` and classes after `memo_class` moved, so
     `API_OLDEST` is 15.

**What can go to the REU and come back, once code moves:**

| In memory | Comes back |
|---|---|
| Code (applications, libraries, widgets) | anywhere, relocated with its table |
| Handles | anywhere: the master pointer is set again |
| An application's data block (views, variables), and other fixed blocks | only to the very same address |
| The kernel, the desktop, extensions | never out: they do the swapping, and take the interrupts |

The data block cannot be relocated as code is: besides the addresses the
table knows (the code's references to it), it is pointed at by addresses
set at run time that no table holds: the links between its views
(owner, next, previous), the desktop's list of windows and its current
view, the menus, the I/O requests' replies, the blinking cursor's view,
a modal view's saved frame on the stack, and the application's own
variables. Nothing records which bytes those are.

Deciding where the data goes is not the trouble: the loader does, and
relocates every address the file holds before the code runs. Moving it
afterwards is, as by then copies of those addresses are in the places
above.

**An idea, not decided: data that may move.** In part it could be done:
the system sets its own pointers into the data again (its lists, menus,
cursor, requests), walks the application's views for their links, uses
the whole relocation table rather than the entries into the code (some
15% of the code rather than 5%), and an application that says so in its
tag gets a message that its data moved, and sets its own variables
again. That last part cannot be checked: one pointer forgotten works
until the data happens to move, and then fails somewhere else. Left
until returns to the same address turn out to clash often.

### The REU itself

(Talked over on 2026-12-20, the user's order: first A, the REU's own
allocator; then B, the REU inside the heap's allocator. A built on
2026-12-20, as a KEXT. B redrawn the same day: handles that may live
in the REU, below.)

- **A: the base.** A memory expansion extension, `REU.KXT`, loaded only
  when its probe finds an REU. (Planned as calls in the kernel's jump
  table; built as a KEXT, below, with these as its entries.)

  | Entry | Arguments | Result |
  |---|---|---|
  | `XM_SIZE` | none | A/X: free units |
  | `XM_ALLOC` | A/X units, Y owner | A/X handle; C set when no room |
  | `XM_FREE` | A/X handle | none |
  | `XM_ENDED` | Y first owner, A last | none; the kernel's, when an owner's memory goes |
  | `XM_STASH`, `XM_FETCH` | r0 C64 address, r1 handle, r2 offset, A/X length | none |

  - **Finding it:** reading `$DF00` is not enough, as with nothing there
    a read gives whatever the VIC-II fetched last. The probe writes the
    address registers (`$DF02`-`$DF05`) and reads them back, then copies
    a pattern to the REU and back into another buffer and compares.
  - **Its size:** a mark in bank 0, then writes at banks 1, 2, 4, 8 and on
    until bank 0 changes (the address wrapped); the bytes there saved
    first and put back, so the REU's contents survive.
  - **Copying in pieces** of about 512 bytes, so the raster interrupts
    stay on time while the DMA holds the processor.
  - **Units of 4 KiB,** each with an owner, as the heap's blocks; the
    table of owners in the REU's first unit (4,096 of them cover 16 MiB),
    read only when allocating or freeing.
  - Tests: the allocator in `sim65` with a stand-in that copies in plain
    RAM; finding it and its size in VICE (`-reu -reusize` 128, 512,
    16384), its contents unchanged afterwards.
  - **Built** 2026-12-20, as a KEXT, not as calls of the kernel's:
    - **KEXTs with entry tables** (the user's idea): a kernel extension
      (KEXT) of a kind that programs call directly. Its tag has its
      entry table (`TAG_TABLE`, before its name); once it has started,
      the kernel takes the table for its kind, the first of a kind only.
      A program asks for the kind (`kext_find`, jump table, API 10: the
      table and the version of its entries, C set when there is none),
      keeps the address and calls through JMPs of its own, as a
      library's (`LIB_ENTRY`). So it asks for expansion memory, not for
      an REU, and a GeoRAM KEXT could take REU's place. KEXTs keep
      their kind and their probe at the start, are the system's and
      never go, so the address holds.
      Entry 0 of every kind is the kernel's: when owners' memory goes
      (`mem_dispose_owner`, `mem_dispose_owners`) each KEXT is told and
      gives back what it holds for them, so no one else needs to know
      about expansion memory. A kind's entries are only added to at the
      end; the byte before the table is their version (`KEXT_TABLE`).
      The new tag field moved the name: extensions built before API 10
      are refused (`EXT_OLDEST`). `src/kernel/kext.s`; some 150 bytes
      of kernel for step A in all. First built as seven `xm_` calls in
      the kernel's jump table, then with a `driver_add` call from the
      KEXT's start; turned into this at the user's word before it was
      committed.
    - The memory kind's entries (`sdk/xmem.inc`): `XM_SIZE`, `XM_ALLOC`,
      `XM_FREE`, `XM_STASH`, `XM_FETCH`, after `XM_ENDED`.
    - `ext/reu.s` (the file `REU`, `KIND_MEMORY`): the probe and the size
      as planned; a handle is the number of its first unit; the table's
      byte for a block's first unit is its owner, for the units after it
      `$FF`. The offset for copying is 24 bits (r2, and r3's low byte),
      so a block of more than 64 KiB can be reached; it is not checked
      against the block's size.
    - Checked in VICE with an REU of 128 KiB, 512 KiB, 2 MiB and 16 MiB,
      and none (no memory KEXT then): the units found right, and an REU image filled at random
      unchanged afterwards but for the table. Copying is tested in
      `sim65` only, as nothing uses it yet.
- **B: handles that may live in the REU** (2026-12-20, the user's design;
  built 2026-12-21). More memory for programs, larger documents for
  CALC64 and a future word processor, from the kernel's allocator
  itself: a program asks the heap for memory as now, and the allocator
  keeps in the REU what is not in use when room runs out.
  - **How it goes:** a program has handles A to F, the heap room for
    three. Asking for D, the heap being full, the allocator copies A
    (unlocked, locked longest ago) to the REU, A's master pointer says
    `MP_OUT`, and D gets the room A had. Locking A later brings it back,
    to wherever there is room, another block going out for it. The
    handles never change, only what their master pointers say: the
    program keeps track of its handles (what each holds), the kernel
    of where each block is.
  - **Marked by the program** (the user's choice, 2026-12-21, after
    first choosing every handle: the reason given against a mark, no
    free register, was wrong, as r0 to r3 carry arguments as GEOS's
    virtual registers do): `mem_swappable` marks a handle, beside
    `mem_purgeable`; `mem_unswappable` takes the mark back, the block
    back first. Only marked handles go out, so unmarked ones, and
    every program that marks none, are exactly as before: CALC64
    reads its handle without locking and is unchanged until it opts
    in. A marked handle is locked before its address is read. Code
    (`BF_STAYS`) is never marked. The names are working names.
  - **`mem_lock`** pins the block and stamps it as used, as before, and
    now also brings it back when out and returns its address in A/X.
    When there is no room for it (what is locked, fixed or unmarked
    fills the heap), the program is stopped as by a BRK where it called
    (`MAIN_BRK`), so programs need not check. The desktop ends the
    application and says so in a message box ("CALC64 has been ended.
    There is not enough memory."; since 2026-12-22, the "has stopped"
    page before): `app_brk` tells it from a crash by the instruction at
    the address, a JSR and not a BRK. What was not saved is lost; a lock
    that reports it, for the program to go on, was weighed and not taken
    (user).
  - **What it costs nothing for:** master pointers stay 4 bytes. The
    mark is a header flag, `BF_SWAP`, which only a block with a place
    has: marking gives the place at once, and without an REU, or with
    no place free, the mark is refused and the handle stays as any.
    A block out has `MP_OUT` ($0001, never a block's address) for its
    address. So without an REU nothing changes and nothing is spent.
  - **The KEXT keeps the places** (the user's choice, 2026-12-21):
    the memory KEXT's entries version 2 (`sdk/xmem.inc`): `XM_TAKE`
    and `XM_GIVE` lend pages of 256 bytes, packed in pool units (a bit
    per page), a place of more than a unit's pages getting units of
    its own; `XM_PLACE`, `XM_UNPLACE`, `XM_OUT`, `XM_LOOK` and `XM_IN`
    keep a table of places (up to 128 marked handles: master pointer,
    place, pages, owner) and copy blocks out and back. When an owner's
    memory goes, `XM_ENDED` gives its places back. All this is in the
    KEXT, in the heap only when there is an REU.
  - **The kernel's part:** choosing what goes out (with purgeable
    handles: the one locked longest ago, a marked one out, a purgeable
    one thrown away), bringing blocks back, `mem_set_size` on a block
    out bringing it back first and giving it a place for its new size:
    374 bytes of code, 7 of data, in its high area (188 bytes left
    there). API 11.
  - **Where it changed from the plan:** master pointers were to grow to
    6 bytes, then 7, and every handle was to have a place reserved, a
    full REU answering no room; with the mark, places are only for
    marked handles, kept by the KEXT, and a full REU only refuses the
    mark.
  - **Tests:** `test_swap` (the allocator, the KEXTs' entry tables and the
    REU KEXT against a stand-in REU: a mark doing nothing without a
    KEXT, a block going out for a new one, coming back whole on a
    lock, an unmarked one staying, an owner's places going with its
    memory, a lock with no room stopping the program where it called);
    `test_reu`'s page checks. In VICE: the KEXT found as version 2,
    the desktop starting with and without an REU. No program marks a
    handle yet, so nothing goes out in VICE: CALC64 opting in, with its
    records split in handles, is the next use.
  - **Not the way:** a document store library with calls of its own,
    dropped: memory is the kernel allocator's.
  - **Revised: the place in the master pointer** (2026-12-21, the
    user's choice, over numbered "REU handles" with tables and a cache
    of their own, and over programs copying to the REU themselves). The
    table of places and the pool's fixed size limited step B to 128
    marked handles and 256 KiB of small blocks; both go:
    - A block out keeps its place in its own master pointer: the
      address's high byte `MP_OUT` ($01, the stack's page, never a
      block's), the place (its first page's number, 16 bits: 256-byte
      pages cover 16 MiB) in the address's low byte and `MP_USED`,
      which a block out does not need (locking stamps it again).
    - The place is taken when the block goes out, not when it is
      marked: `mem_swappable` only sets `BF_SWAP`, and `mem_set_size`
      reserves nothing. With no KEXT, or the REU full, the block
      stays and loses the mark, as a refused mark did before.
    - The KEXT's entries, version 3: `XM_OUT` (r0 the block: a place
      taken, the block copied there, header and all; A/X the place),
      `XM_LOOK` (A/X a place: the block's size and flags), `XM_IN` (A/X
      a place, r0 a block as large: the data back, the place given
      back), `XM_DROP` (A/X a place given back). `XM_PLACE` and
      `XM_UNPLACE` go, and so does the table of places.
    - The pool grows as needed: its map, a word a unit (a bit a page,
      $FFFF for a unit not the pool's or full), lies in the REU after
      the table of owners, the two taking the first units. Taking
      pages reads the map a piece at a time; giving them back reads
      one word. Only the REU's size limits it.
    - An owner's places go with its master pointers: freeing them, the
      kernel gives back the place of each that is out (`XM_DROP`).
      `XM_ENDED` is only for units again.
    - What is left: master pointers stay in the C64, 4 bytes a handle:
      a few MiB of marked handles in practice, not the whole 16 MiB.
    - **Built** the same day. The kernel 10 bytes larger (122 left in
      its high area); the KEXT's code 20 bytes larger, its tables
      (1 KiB) gone. Tests: `test_swap` (no place taken by marking, a
      place taken going out and given back coming in, the marks going
      with no KEXT), `test_reu` (its page checks unchanged, and a
      16 MiB REU's start: 3 units the system's, the map all $FF). In
      VICE, the RAM disk opening with an REU of 512 KiB and of 16 MiB.
    - **Cleanup checked** (the user's request before merging): every
      way a block out is given up gives its place back, and no failure
      leaves pages taken or a master pointer half changed. Going out,
      only taking the pages can fail, and then nothing is taken; the
      master pointer changes only after the copy. Coming back, only
      finding room can fail, before anything changes: the block stays
      out with its place. `test_swap` checks a handle out given back
      (`mem_dispose_handle`), filled anew (`mem_reallocate`), failing
      to come back (`mem_set_size` with the rest locked) and then its
      owner's memory going, and a full REU (nothing taken, the marks
      gone, the data where they were); `test_reu` a block of more than
      a unit's pages out, back whole and dropped, and a small one
      dropped, every unit free after each. Each cleanup path taken out
      on purpose made `test_swap` fail. One slip found and fixed: a
      block brought back other than by `mem_lock` kept its place's byte
      as its "last used" stamp.
    - **The mark kept when the REU is full** (2026-12-21, the user's
      choice): a block that cannot go out stays, still marked; for the
      rest of that allocation only purgeable blocks go, and the next one
      short of room tries again. Before, the mark went for good. 10
      bytes (112 left in the kernel's high area). `test_swap` checks the
      marks staying, with no KEXT and with the REU full, and a block
      going out once the REU has room again.
    - **Programs using the KEXT too** (the user's question): they
      share the REU with the allocator and the RAM disk through the one
      table of units, so nothing overlaps; nothing keeps room for any of
      them. The rules for programs are in `sdk/xmem.inc`. Checked:
      owners cannot be mixed up when a program ends. Programs' owners
      are 2, 3 and 16 to 31, the table's "more" byte $FF, and every
      unit the system holds (table, map, pool, large places, the RAM
      disk's) is `OWNER_SYSTEM` (1), which the kernel never ends: the
      widest end (`mem_dispose_owners`, a new main program) starts at
      `OWNER_LIBRARY`. A program's swapped blocks lie in system units
      and go through its master pointers instead.
    - **CALC64 the first program to use it** (2026-12-21, the user's
      choice): its records in bands of 4 rows, each a handle of its own
      marked swappable, growing 128 bytes at a time. A band is entered
      before its records are read or changed and left after; CALC64
      counts the enterings, as the kernel's lock is a flag, so a band
      entered twice (a range in the formula's own band) stays locked
      until left twice; at most two are entered at once (the band being
      worked out and the band a range is read from), none between
      events, and a formula that fails leaves those its ranges entered.
      Bands of 16 rows came first: in VICE, with the desktop, CALC64 and
      the libraries in memory, the heap is nearly all code that never
      moves, 3 KiB free in pieces under 1 KiB, and the largest room a
      band could have was about 4.3 KiB: a band of 16 rows of 26 numbers
      (4.8 KiB) could not grow, and the sheet was full. Bands of 4 rows
      are about 1.2 KiB. In VICE with an REU of 512 KiB a sheet of 26
      by 255 (some 76 KiB of records) loads and works out; a snapshot
      showed 61 of its 64 bands in the REU and every cell as in the
      file. Loading now stops at the first cell with no room, saying so
      once (before, a box came for every line left). Such a sheet is
      Untitled (since 2026-12-22; also when the file could not be read to
      its end), so Save asks for a name and does not replace the whole
      file with the part. `test_calc64` runs
      on the real allocator and checks after every case that no band is
      left entered or locked; `test_calc64_swap` loads a sheet three
      times its heap through `read_sheet`, with the REU KEXT on a
      stand-in, and checks a SUM and a COUNT of every cell, a band out,
      and editing a cell whose band is out. Two cells went missing in
      VICE after the user clicked about the sheet; the snapshot showed
      they were put in after loading, by a commit. So a commit now puts
      the text in only when it was changed: clicking the input line and
      then a cell no longer writes the cell, even should the line come
      up empty.
    - **Drawing only what changed** (2026-12-21, the user's request): a
      click near the sheet's end took about a second, as every click
      drew the whole view again, entering every band on screen (six
      near row 250, where three fit). Now a cursor move draws the row
      the cursor left, its new row and the input line; all of it only
      when cells changed or the view scrolled. For that the desktop has
      two entries more (API_VERSION 13): `draw_part` (a part of a view
      drawn again) and `clip_of` (in a draw, the part being drawn, as
      Turbo Vision's getClipRect); CALC64's draw leaves out the rows
      outside it, so their bands are not entered. `rect.inc` moved to
      the SDK for them.
    - **Recalculating only what changed** (2026-12-21, the user's
      request): editing A19 of BIG took 30 seconds to a minute, as every
      change worked out every formula, each cell of a range costing two
      DECIMAL compares and two adds. Now each function does only its own
      part (the count a 16-bit number), and a change marks out of date
      only the formulas depending on it, found through a box a band of
      the cells its formulas reach (see spreadsheet.md, Recalculation).
      Measured under sim65 on `test_calc64_swap` (a 26 by 30 sheet, its
      bands swapped through a stand-in REU, two edits): reading and
      working out 66.2M cycles before, 38.7M with the functions, 25.9M
      with both; the two edits 85.9M, 41.6M, 15.6M (half of that the
      stand-in REU copying byte by byte, and most of the rest the sum of
      all 780 cells, which each edit does change).
      With the code and data that took, loading BIG said "The sheet is
      full" again: growing a band that has a block after it moves it,
      and the move needs the old block and the new one at once, more
      than the room between the desktop's fixed block and CALC64's data
      (2320 bytes for a band of 1.2 KB). So the allocator now grows a
      swappable block it cannot move through its place: out to the REU,
      its room given back, then in at the new size (`move_block`, in
      memory.s; test_swap checks 41-42).
      Then working the formulas out stopped CALC64 (a lock with no room):
      a formula's band stayed entered while its ranges' bands came in,
      and two bands of 1.2 KB did not fit. Now the formula's band is
      left while it is worked out (its place kept as an offset, as it
      may come back elsewhere), so only one band need be in at a time.

### The RAM disk

(Talked over on 2026-12-20. First planned as a file cache, filling
itself, below; the user would rather it worked like a RAM disk: a drive
the user fills. Designed with the user and approved on 2026-12-21, and
built the same day: see "As built".)

- **What:** the REU as a drive of its own, served by a storage
  extension (`KIND_STORAGE`, as `IEC.KXT` serves the 1541s), with its
  own drive icon and window in the filer. Nothing goes there by itself:
  the user copies onto it the applications (and their widgets, or
  documents) wanted at hand, with the filer's Copy, and starts them
  from there.
- **Why it works for code:** a file on it is the file as on a disk,
  relocation table and all, so starting a program from it is loading
  it as from a disk, to wherever there is room. Only starting goes
  through it, never a program that runs.
- **What it gains:** loading is the slowest part of the system (FILER
  takes some 14 s from a 1541); from the RAM disk a fraction of a
  second. And the user decides what is there, and sees it.
- **Its contents go when the power goes.** The originals stay on the
  real disks; a file saved only on the RAM disk is lost. An REU keeps
  its contents through a reset while the power stays on: the boot
  could find a RAM disk still there and keep it.
- **It acts as a drive** for the filer and programs: opening files by
  name to read and write, the directory, and the commands the filer
  sends (rename `R`, scratch `S`, copy `C`), with errors as a drive
  gives them. So the filer and the loader need no change for it.
- **Settled with the user** (2026-12-21):
  - **A fixed device number, shown as "REU":** the desktop's icon and
    the filer's window call it REU, with an icon of its own, not "#n".
    Device 16 (the user's yes), outside the 8 to 15 a real drive can be
    set to, so it never clashes (nothing on the serial bus is involved);
    the kernel's tables of drives (`device_ext`, `drive_message`) and
    the filer's windows grow by one. A storage extension says in its
    tag that it needs no drive on the bus and takes its number itself,
    once the drives are matched.
  - **It grows as needed:** it takes units from the memory KEXT as
    files are written and gives them back as files are deleted,
    sharing the REU with swappable handles (step B). Its free blocks
    are what the REU has left.
  - **Not kept through a reset, for now:** a reset starts it empty.
    Keeping it (the KEXT finding its old table at start) is a later
    step.
- **Design** (approved by the user, 2026-12-21):
  - **Files in pages:** the RAM disk's units are pages of 256 bytes; a
    file is a chain of pages, the chain in a table of next pages kept
    in the REU (2 bytes a page), so files grow while written, any page
    reached by following the chain, no page wasted but a file's last.
    Reading and writing go through a buffer of a page in the C64.
  - **The directory:** entries in the REU: the name (16 characters),
    the type (PRG, SEQ, USR), the length in bytes, the first page. It
    is given as a drive gives `$` (a BASIC listing: the disk's name,
    an entry a line with its blocks, the blocks free), so the filer's
    directory reading needs no change; a block there is a page.
  - **As a drive's DOS, as far as the system uses it:** opening by name
    (`NAME,S,R`, `,W`, `@:` to replace, `$`), reading, writing, closing;
    on channel 15 the commands the filer sends (`S:` scratch, `R:`
    rename, `C:` copy) and the status (`00, OK,00,00`, `62,FILE NOT
    FOUND`, `63,FILE EXISTS`, `72,DISK FULL`, `30,SYNTAX ERROR`). No
    relative files, no partitions. `UNIT_FAST` is taken away: it is
    fast anyway.
  - **Programs on it:** started as from any drive. A program looks for
    its widgets first on its own drive, then the system drive, so
    they are found either way; copied too, they load faster.
  - **Its cost:** the extension in the heap, with an REU only (without
    one its probe declines, as the REU KEXT's does).
- **As built** (2026-12-21): `ext/ramdisk.s`, the file `RAMDISK`.
  - **Device 16 in the kernel** (`src/io/ext.s`, `io.s`): the device
    table has a ninth place, device 16's, and the RAM disk takes it in
    its start (`device_take`), as every storage extension now takes its
    devices (see "Matching"): no tag field and no made-up message for
    it, as the design and a first version had. Its priority is below
    the memory KEXT's (REU's, 20), so the KEXT has started and is
    found (`kext_find`); without one the RAM disk declines and is
    given back. API 12; extensions from before it (EXT_OLDEST 12) are
    refused, the tag having lost its match texts. The kernel's matching
    code went: 326 bytes less.
  - **The map:** made at start, in the REU, all 0: 2 bytes for every
    page of the REU (0 free, 1 a file's last, else the next) and a byte
    for every unit (0 not the RAM disk's, else 1 and its pages in use),
    so 33 bytes a unit of the REU: 2 units of a 512 KiB REU, 33 of a
    16 MiB one. The memory KEXT's `XM_SIZE` now also gives all the
    REU's units (in r0), to size it. Pages are taken from the RAM
    disk's units, a new unit (owner the system's) when none has one
    free; a unit whose pages are all free goes back to the KEXT.
  - **No buffer in the C64:** reads and writes go straight between the
    REU and the request's memory, a page's piece at a time; a page is
    buffered only to copy a file (`C:`) and to read the units' states.
  - **The DOS:** four files open at once; names up to 16 characters,
    `*` and `?` in them matching as a drive's; `S:` scratches every
    file a name matches (the status counting them). Not done: appending
    (`,A`), formatting (`N:`), relative files. A file is listed with a
    `*` while it is being written.
  - **The desktop:** the shell's icon for it, a box and "REU", shown
    only when there is a RAM disk; the filer's fifth window, "REU", in
    its Drives menu and among the copy dialog's drives.
  - **Tests:** `test_ramdisk` (the extension over the REU KEXT and a
    stand-in REU: a file written and read back, in pieces and whole,
    the listing, copy, rename, replace with `@0:`, scratch and its
    status, a full disk, units given back). In VICE with a 512 KiB REU:
    its icon on the splash and the desktop (none without an REU); the
    filer opening it, empty; CALC64 copied onto it from drive 8 with
    the filer's Copy, listed there, and started from it.
- The plan had it as a later idea, after a clipboard and a trash can
  (*Other uses*); the user put it first.

**The file cache** (the first plan for this step): files read from a
disk kept in the REU by themselves and read from there the next time,
the copy dropped when the disk changes. Set aside for the RAM disk;
kept here as the other way to do it.

- **What:** files read from a disk are kept in the REU as they are on
  the disk, and read from there the next time instead of from the
  drive. Much like a RAM disk, but a copy, not a drive: the file stays
  on the disk, the user never sees the cache, saves nothing to it and
  loses nothing when the power goes. (The RAM disk, above, is a drive
  of its own.)
- **Why it works for code:** the copy is the file as on the disk, its
  relocation table included, so loading it is loading the file: the
  program starts afresh and the loader relocates it wherever there is
  room. Only starting a program goes through it, never one that runs,
  so the limit of moving code (the addresses a running program holds,
  *Before the REU*) does not come in.
- **What it gains:** loading is the slowest part of the system (FILER
  takes some 14 s from a 1541). The first time a file is read it comes
  from the disk; after that in a fraction of a second. Applications,
  libraries, widgets (read again after being purged), the desktop.
- **Keeping it right:** the copy must never differ from the disk.
  - A file written, renamed or deleted through the system drops what
    is cached of that drive.
  - A disk changed behind the system's back: to be designed, for
    instance checking the disk's ID (its directory header) before
    trusting the cache, at the cost of a short read.
  - When the REU is full, the copy used least recently goes.
- **Without an REU** (no memory KEXT), everything is read from the
  disk, as now.
- **To settle when designing:**
  - where it sits: under the file reading (the storage extensions'
    requests, `IEC.KXT`), so every reader gains, or under loading
    programs only;
  - which files: programs, libraries and widgets only, or every file
    read (documents too);
  - how a copy is found: drive, name, and the disk it came from;
  - the boot filling it with what it reads, and whether an REU's
    contents surviving a reset may be trusted;
  - how it shares the REU with the handles in the REU and applications'
    own memory (it is only a copy, so it should give way);
  - its cost in kernel or extension memory.

### Swapping applications

(Talked over on 2026-12-20; the details below are design to be
settled when swapping is built. Not to be built as things are: it needs code
that moves, and the way without, code coming back to its own address, was
dropped on 2026-12-29: *Idea: more memory for applications*.)

- **When an application goes out:** only when memory has run out (an
  allocation finds no room after compacting and purging) and there is
  an REU. Not when it quits: quitting frees its memory, and there is
  nothing to keep. The one whose windows were active least recently
  goes, never the active one, one whose header says it must keep
  running (a clock, a terminal, one with frame hooks), nor one in the
  middle of something (an I/O request, a modal dialog). As long as
  everything fits, nothing goes out and nothing moves.
- **Why suspending it does not show:** the multitasking is cooperative;
  an application runs only when it is handed an event or idle time, and
  an inactive NOTEPAD, CALC64 or FILER waits for a key or click that
  comes only once it is switched to. Those that work in the background
  are the ones that say they must keep running.
- **Its pages while it is out** are lent, not kept: they must be free
  again for its data when it comes back. Code and handles may always
  use them, as they can be moved aside then. Another application's data
  block goes there only when there is no other room; bringing the first
  back then sends that one out (a cascade, its order to be designed:
  code and handles moved aside first, a data block sent out last, the
  least recently active first). Without an REU none of this happens, and
  the data zone only keeps the heap in fewer pieces.

- Swapping applications out and back (code to any free pages, views and
  variables to their own), the window snapshots, and suspending; the
  header flag that keeps an application in memory.
- Moving code after loading, as designed in *Before the REU* above, for
  code coming back from the REU and to close gaps.
- Tests in VICE (which emulates REUs of every size): more applications
  started than fit, switching between them, a swapped-out window
  uncovered and drawn from its snapshot.

**Other uses: ideas, not decided.** Talked over on 2026-12-20; none of
this is approved design yet, nor is the order. Each needs its own
design, and the user's yes, before it is built. An REU is large (128 KiB to
16 MiB, against a heap of 43 KiB) and copies by DMA at about a byte a
cycle, where the 6510 needs 8 to 10 cycles a byte; so it helps as a
copier inside the C64 too. Every use needs a way to work without one:
reading from the disk again, or going without. Roughly by what they
would gain:

1. **A cache of loaded files** (*The file cache*, above, set aside for
   the RAM disk). Each file the system reads (the extensions, the
   desktop, libraries, widgets, applications) is kept in the REU as it
   is on the disk, and read from there the next time: milliseconds
   instead of the 14 s FILER takes now. The boot fills it with what it
   reads. A file written, or a disk changed, drops what is cached of
   that drive.
2. **A clipboard.** Copy and paste between applications (Notepad, the
   spreadsheet), large, and kept after the application that copied
   has quit. Without an REU, a small one in a block of the system's.
   Now designed (*The clipboard*), with the REU and without.
3. **Swapping applications** (above), which needs moving code first.
4. **Fast fills and scrolling.** The REU fills memory with one value
   (its address held fixed) and copies blocks, faster than the 6510:
   clearing a window, scrolling a text view (Notepad, the memo, list
   boxes) by copying its rows through the REU. Worth measuring against
   the drawing code (`src/tv`), which writes rows itself today.
5. **Moving memory** through the REU: closing gaps in the heap and
   moving code, both faster than with the 6510.
6. **Undo** for Notepad and the spreadsheet. (**Documents larger than
   memory** were here too; now step B, handles that may live in the
   REU, above.)
7. **Resources:** character sets, icons, help texts, read once and
   fetched when needed.
8. **Restarting fast:** an REU keeps its contents through a reset while
   the power stays on, so the boot loader could find a copy of the
   system there and start from it.
9. **Rarely used parts of the system** (the error page, checking the
   drives) kept in the REU and brought in when needed.
10. **Several desktops,** switched by copying whole screens.

Left out: saving and restoring screen areas (behind menus and dialogs)
through the REU: not worth it (the user's judgement).

**Later, also an idea: a RAM disk** (now *The RAM disk*, above, put
first by the user). The REU as a drive of its own, through a storage
extension like IEC.KXT, with a drive icon and the filer working on it.
It needs other things in place first: the clipboard, a trash can, and
whatever else makes working with files on it comfortable.

## Step 10: the kernel on its own

As *The kernel on its own* above; planned 2026-12-19, step 0 decided;
10a built 2026-12-19.

- **10a: the split.** Two jump tables: the kernel's at `$0400`, the
  main program's at its fixed address, `sdk/jumptab.inc` in two files;
  `KIND_PROGRAM`, its `run` and its entry table copied into place; the
  main program's zero page range and the class tables in its room.
  Turbo Vision and the desk built as the main program `DESKTOP`, whose
  `run` starts the shell; every program built again for the new
  `API_VERSION`. The kernel's memory map redrawn: its code under the
  KERNAL ROM and a small low part, the heap from there on. Everything
  that runs now runs the same, checked in VICE (the shell, the filer,
  the notepad, the extension manager, the calculator, crashes and the
  error page).

  Built 2026-12-19:
  - The kernel is `src/kernel` and `src/io`: 11.1 KiB in `SYSTEM`
    (packed 7.7 KiB), 2.7 KiB of it from `$0800`, the rest under the
    KERNAL ROM; the heap starts at `$1300`. `DESKTOP` is `src/tv` and
    `src/desk`, linked with `cfg/desktop.cfg` against the kernel's
    table (`src/desk/kernel.s`), not the kernel: 15.5 KiB loaded, 10.9
    KiB on the disk, packed. A desktop build has as much heap free as
    before (about 28 KiB with the shell).
  - The kernel's table (`sdk/kernel.inc`, 39 entries) has what the
    desktop needed of the kernel besides: `load_file` (file reading,
    moved from `app.s` into `src/io/file.s`), `use_list`,
    `release_list`, `skip_name`, `mem_owner_of`, `mem_dispose_owner`,
    `queue_get`, `ext_idle`, `io_take_reply` (the kernel takes a reply
    off its list; the desktop's `get_event` gives it to its view),
    `error_page`, `error_halt` and `system_crash` (a BRK outside any
    application: "The system has stopped at"). The desktop's table
    (`sdk/desktop.inc`, 54 entries) starts with `app_nmi` and
    `app_brk`, which the kernel's NMI and BRK jump to (`MAIN_NMI`,
    `MAIN_BRK`); until a main program is there they go to the kernel's
    own (an NMI ignored, `system_crash`).
  - `KIND_PROGRAM`'s tag: `boot` (called while the boot loader still
    reads fast: the desktop reads the shell then), `run`, its room and
    the room's size (`TAG_ROOM`, `TAG_ROOM_SIZE`), its name and the
    libraries it needs. The room (`src/desk/main.s`) is the desktop's
    table, then its class tables at `CLASS_TABLE` (`$0600`); the
    desktop refers to its classes there too, so a class is one address
    for all. The draw buffer and `cursor_on` sit after them, at
    `$06C0` (`src/desk/shared.s`).
  - `API_VERSION` 4 and `API_OLDEST` 4: the loader refuses a file built
    for an older table (`O65_TOO_OLD`), as it refuses a newer one.
  - Drives (the user's point, after the split): programs are read from
    the drive the caller names, not from drive 8. The system drive is
    the one booted from: the boot loader takes it from the KERNAL's last
    device (`$BA`) as before, 8 when that is none: the one place that
    decides. It hands it on in its table (`BOOT_DEVICE`), and the kernel
    copies it to `SYSTEM_DRIVE` (`$04FF`, after its jump table) as it
    is; everything after takes it as it is. The kernel no longer starts
    without the boot loader (the user's decision): the extensions'
    KERNAL path for that (reading `EXTENSIONS` itself, its own `$BA`)
    is gone; loaded on its own, it says to load `SIXTYFOUR/64`. `load_file` takes the drive in X; `use_list` the
    drive to look on first (a library is looked for on its program's
    drive, then on the system drive); `app_start` the application's
    drive in Y (the filer gives its window's; `app_open` and the shell
    the system drive). `DESKTOP`, the shell and the extension manager's
    `EXTENSIONS` are the system drive's. Checked in VICE: a boot from
    drive 9 (the shell, the filer and the calculator from there), and
    `NOTEPAD` started from a drive 9 that has no libraries (they came
    from the system drive). Documents (the notepad's file dialog) are
    still drive 8's: choosing a drive there is the dialog's to do.
- **10b: the build's main program.** The build names it (decision 1);
  the kernel started with a main program that is not the desktop; back
  to the build's main program (or a reset without one) when `run`
  returns.

  Built 2026-12-19:
  - `build.ps1 -Main <name>` names it (`DESKTOP` when not given) in
    `build/main.inc`, which `src/kernel/mainprog.s` takes; nothing on
    the disk names it. The other main programs are in `programs/`,
    linked with `cfg/desktop.cfg` (its segments now optional) and all
    written to the disk. `HELLO`, the first, uses the kernel alone:
    it clears the screen, counts its runs in its zero page
    (`MAIN_ZP`), and ends at a key.
  - When `run` returns, the main program is started again from the
    disk (one that cannot be read stops on the error page): its
    entries for the kernel go back to the kernel's own, the libraries
    are forgotten and the replies waiting (their variables are in
    `MAINBSS`, cleared then), all memory from `OWNER_LIBRARY` on is given back
    (`mem_dispose_owners`), the screen is set up as at start
    (`screen_reset`), and it is read through requests, booted and run.
    New owners: `OWNER_LIBRARY` (2) for libraries and widgets, which
    were the system's, and `OWNER_MAIN` (3) for the main program.
  - `load_file` now says why it failed: A an `O65_` error (0 when the
    drive could not open the file), X the file's kind for
    `O65_WRONG_KIND`, so a program can tell a main program it cannot
    start.
  - Checked in VICE: a `-Main HELLO` disk runs it, and after two keys
    shows run 3 (read again each time); the desktop's disk as before
    (the filer, the calculator, the notepad's dialog). Unit test:
    `mem_dispose_owners` keeps the system's block. The pointer still
    shows over `HELLO`: it moves into `DESKTOP` in 10c.
- **10c: frames and the screen.** `frame_wait`, frame hooks
  (`frame_hook`, `frame_unhook`; the kernel's interrupt stays as it
  is, *No raster splits*), `key_down`, `key_char`, `video_mode`,
  `mem_reserve`, `sprite_take`; the pointer moved into `DESKTOP`, the
  kernel keeping only the devices' input (`input_read`); the event
  queue moved into the `EVENTS` library, which the desktop takes
  (back in the kernel since 2026-12-25: *Events, the kernel's*). The pointer and `EVENTS` both run from frame
  hooks, so they come together.

  Built 2026-12-19, part 1 (frames):
  - `src/kernel/frame.s`: `frame_wait` (until `ticks` changes) and frame
    hooks, 8 at most: `frame_hook` (A/X the routine, Y `HOOK_FRAME` or
    `HOOK_BOTH`, tag.inc; C when full) and `frame_unhook` (A/X). The
    IRQ calls them after its own work in each round (`hooks_run`), with
    the round in A. An entry is written before it is counted, and one
    taken out moves the rest with interrupts off, so the IRQ never
    calls half of one. When the main program ends its hooks go first
    (`hooks_forget`, mainprog.s), before its memory.
  - The three are the kernel's table's entries 40 to 42;
    `API_VERSION` 5 (`API_OLDEST` stays 4).
  - Unit test `test_frame`: the rounds, taking out, the ninth refused.
    Checked in VICE: `HELLO` changes one character from a hook and one
    after `frame_wait`, both once a frame, and after it is started
    again still once (its old hook gone); the desktop as before.

  Built 2026-12-19, part 2 (input and events):
  - The kernel keeps the input's state only. `keyboard.s` scans the
    matrix and the modifiers; `key_down`, `key_char` (the tables stay
    in the kernel, so a game can type too) and `key_matrix` (the 8
    rows, then the `MOD_` bits, for one who reads it all each frame).
    `devices.s` (the pointer's half that stayed): the KEXTs report
    through `input_move` and `input_buttons` as before, the
    movement adds up (kept to -128..127) until `input_read`, the
    buttons are taken each frame (`input_frame`). The error page waits
    on that state (nothing held, then something). `queue.s` and
    `pointer.s` left the kernel: it is 668 bytes smaller (10,947 bytes).
  - `EVENTS` (`libraries/events.s`, `sdk/events.inc`): the ring of 63,
    `EV_START`, `EV_STOP`, `EV_GET`, `EV_PEEK`, `EV_PUT` (A/X an
    event's 4 bytes; its head moves with interrupts off, so from the
    main loop and a hook alike), `EV_FLUSH`. Its frame hook makes key
    events of `key_matrix`, as the kernel did. One change from the
    plan: the mouse events (cells, presses, double clicks, repeat) are
    made by the desktop's pointer, not by `EVENTS`, as they need the
    pointer's place: the pointer puts them in with `EV_PUT` (the "other
    sources" the plan names). A game with a mouse reads `input_read`.
  - `DESKTOP` names `EVENTS` in its tag; `desk_start` links it
    (`src/desk/evlink.s` points the JMPs in `evstubs.s` at its entries)
    and starts it, then the pointer (`src/desk/pointer.s`, moved from
    the kernel), a frame hook in both rounds that reads `input_read`.
    Turbo Vision calls `queue_get` as before. The main program's
    restart turns the sprites off (`screen_reset`).
  - The kernel's table: `queue_get` out; `key_down`, `key_char`,
    `key_matrix`, `input_read` in, entries 42 to 45 (the frames' moved
    up one, to 39 to 41); `API_VERSION` and `API_OLDEST` 6.
  - `HELLO` takes no `EVENTS`: it reads `key_matrix` and ends when a key
    goes down after none was held.
  - Unit tests: `test_events` (a key down and up, a modifier alone,
    SHIFT, the repeat's timing, with the kernel's `key_char`),
    `test_queue` on the library, `test_ext` on the devices' state;
    `test_view`, `test_demo`, `test_mouse` link the library. Checked in
    VICE: two hooks (`EVENTS`, the pointer); the pointer moves when the
    devices' movement is written; the desktop through `EVENTS`' queue
    (the filer, the calculator); `HELLO` without a pointer. Not in
    VICE: real keys (the test script cannot press them; `test_events`
    covers the hook); the user tried them, and the mouse: they work.

  Built 2026-12-19, part 3 (the screen and the sprites):
  - `video_mode` (`src/kernel/video.s`, `sdk/video.inc`): A the mode
    (`VM_TEXT`, `VM_MULTI_TEXT`, `VM_BITMAP`, `VM_MULTI_BITMAP`,
    `VM_EXTENDED`), X the bank (0 to 3), Y where in it the screen and
    the characters or the bitmap are (`VIDEO_MEMORY(screen, graphics)`,
    `$D018`'s value); C when the mode or bank is not one. It sets
    CIA 2's two bank bits (the serial bus's kept), `$D018`, and the
    mode's bits of `$D011` and `$D016`; the raster's bit 8 stays clear,
    as the kernel's lines are below 256. Nothing in the interrupt
    depends on the bank, so there was nothing more to keep right.
    The start-up sets the kernel's own screen with it (`video_kernel`:
    bank 3, text, `$C000` and `$C800`).
  - The error page shows the kernel's screen whatever the program's is:
    it keeps the program's (`video_save`: bank, the three registers,
    the sprites shown), shows its own without sprites, and puts the
    program's back (`video_restore`) when a key is pressed.
  - `mem_reserve` (`memory.s`): A/X an address, Y pages: a fixed block
    of `OWNER_MAIN` whose data starts there (its header just before),
    given back with `mem_dispose_block` or when the main program ends.
    Handles in the way are moved and purgeable ones thrown away, as for
    any block; C when something fixed or locked is there, or the
    address is not in the heap.
  - `sprite_take` (A a sprite, or `SPRITE_ANY` for the lowest free; C
    when taken) and `sprite_give` (free, and off). The desktop's pointer
    takes sprite 0, in front of the others. When the main program ends
    every sprite is free and off again (`main_run`, mainprog.s).
  - The kernel's table: the four are entries 46 to 49; `API_VERSION` 7
    (`API_OLDEST` stays 6). The kernel is 11,413 bytes (466 more).
  - `HELLO` uses all three: it reserves `$8000` to `$87FF`, shows its
    own screen in bank 2 (the screen at `$8400`, the ROM's characters,
    which the VIC-II sees at `$9000` there), and moves a sprite of its
    own with `input_read`.
  - Unit tests: `test_video` (the registers for each mode and bank,
    refusals, the screen kept and put back, the sprites taken, refused
    and given back), `test_memory` (`mem_reserve` outside the heap,
    free, taken already, and a handle in the way moved down with its
    bytes kept). Checked in VICE: `HELLO`'s screen in bank 2 with its
    sprite moving with the devices' movement; the desktop's pointer
    holds sprite 0 and moves as before.
- **10d: sound.** `KIND_SOUND`, an extension's entry table in its tag,
  finding it by kind, and a SID extension (decision 4). Skipped then
  (the user, 2026-12-19). The table and `kext_find` came with the REU;
  the extension came later (*Sound*, 2026-12-25).
- **10e: the boot loader in two.** The mechanism and the splash apart
  (*The kernel on its own*); the build takes a splash per product,
  today's for the desktop; the table's field for room a splash takes
  below `$B000`. A second splash, plain (a title and a bar), proves the
  split.

  Built 2026-12-19:
  - The mechanism stays in `boot/`: `stage1.s`, `fast.s` and
    `loader.s`, which reads the directory and `EXTENSIONS`, loads
    `SYSTEM`, keeps the progress (the units spread over 0 to 255) and
    the table at `$B000`. A splash is a folder in `boot/` with a
    `splash.s` (and a `logo.txt` and `*.icn`, which the build turns into
    data, when it has them). It exports what the mechanism calls:
    `splash_early` and `splash_step` (in the first stage, segment
    `SPLASH1`: right after RUN, and a step done; the KERNAL's screen
    stays for its messages), `splash_screen` (the loader's first call),
    `splash_name` (what is loading), `splash_error` (`SYSTEM` could not
    be loaded), `splash_progress` (A 0 to 255), `splash_system`
    (`SYSTEM` loaded), `splash_frame` (once a frame, in the interrupt),
    `splash_icon`, `splash_finish`,
    `splash_icon_data` (the icon the system puts there for
    `splash_icon`), and `SPLASH_LOW`. The table's showing entries point
    at the splash's routines; `BOOT_TICK` stays the mechanism's, which
    calls `splash_progress`.
  - A splash may move: `BOOT_FRAME` (`$B000` + 31) is called once a
    frame the whole boot long, in the interrupt, using no zero page.
    The loader turns the KERNAL's timer interrupt off and sets a raster
    interrupt at line 251 (`BOOT_FRAME_LINE`) through `$0314`, which
    also serves the kernel's KERNAL calls; the kernel keeps it on
    (`irq_boot`: while `booting`, its IRQ only calls `BOOT_FRAME`) and
    turns it off in `boot_end`, before the loader's memory goes to the
    heap. `error_halt` turns interrupts off, so a failure stops it.
  - `SPLASH_LOW` is the table's new field, `BOOT_LOW` (`$B000` + 29):
    the lowest address the splash uses below the table, `BOOT_TABLE`
    when none. `SYSTEM` must end below it, and the kernel's heap ends
    there until the boot is done (`heap_init`), then grows to `$BFFF`
    as before. Both splashes use none; a splash with a picture would
    read it there with the table's `BOOT_OPEN`, `BOOT_BYTE` and
    `BOOT_CLOSE` (not built: no splash needs it yet).
  - `boot/desktop/`: today's splash, moved (the logo, the icons, the
    bar), unchanged to see (its `splash_frame` does nothing).
    `boot/plain/`: black, the main program's name (`MAIN_NAME`,
    build/main.inc) in large letters (the ROM's, four times their size,
    made of quarter blocks; a name of more than 9 letters at its own
    size), and a wait icon: a ring of eight dots, one bright with a
    fading trail, turned a dot each 4 frames by `splash_frame` (colour
    RAM only). No names of what is loading, no bar, no icons (the
    user's wish: the point is not to have a bar); only the loader's
    failure is written, and the icon then stands still, dim.
  - `build.ps1 -Splash <name>` chooses it; when not given, the main
    program's own folder (`boot/desktop` for `DESKTOP`), else `plain`:
    `HELLO` has the plain one.
  - Checked in VICE: the desktop's boot as before (the first stage's
    dots, the logo, the bar, the desktop); `HELLO`'s with the plain
    splash, the icon turning through the loader's part and the kernel's
    until `HELLO` shows; a disk without `SYSTEM`: the failure written,
    the icon standing. The boot loader is 1,382 + 2,402 bytes with the
    desktop's splash, 1,379 + 1,661 with the plain one.
- **10f: the demo** (wanted, not required). A `KIND_PROGRAM` using only the kernel: a frame
  loop, a sprite moved by the joystick, a sound; its
  graphics read packed. Measured: the heap it has, the time a frame
  leaves it. Skipped (the user, 2026-12-19); `HELLO` shows the kernel's
  parts in use.
- Unit tests: a file for an older table refused (10a; the room's copy
  is the start-up's, checked in VICE); `mem_reserve` (10c); frame hooks added and taken out. Docs:
  `docs/applications.md` split into what every program has (the kernel)
  and what desktop applications have. Built 2026-12-19: the unit tests
  are `test_o65` (checks 46-48), `test_memory` and `test_frame`; the
  kernel's part is `docs/programs.md` (a main program, the zero page,
  memory, frames, input and events, the screen and sprites, drives,
  libraries, arithmetic, the error page, the kernel's jump table),
  `docs/applications.md` keeps the desktop's (the file, the tag,
  starting and ending, views, events, menus, dialogs, drawing, the
  desktop's jump table) and points there.
- **After step 10** (2026-12-19, the user's wishes): a window's title
  starts one space after its close box instead of in the middle; and a
  pointer whose shape the program chooses. The desktop's `pointer_set`
  (entry at the end of its table, `API_VERSION` 8): A a shape
  (`POINTER_ARROW`, `POINTER_BUSY`, an hourglass, or `POINTER_OWN` with
  r1 the program's 63 bytes); it stays until changed. Loading is not
  the kernel's business to show: the program sets the hourglass before
  it reads and the arrow after (the user's decision, after weighing
  events from the kernel, events through `EVENTS` and loads running
  alongside the event loop: a load inside a handler keeps the loop from
  fetching any event until it is done, and loads running alongside
  would be slower, larger and open to the user acting meanwhile). The
  desktop sets the hourglass while it starts an application, the arrow
  in modal views (`exec_view`: dialogs and message boxes wait for a
  click) and when an application ends; the filer, Notepad, the
  extension manager and the file dialog set it around their reads and
  writes. Checked in VICE: the hourglass while the filer and Notepad
  load and the filer reads the directory, the arrow after.
  Then a file can ask for no icon on the splash screen: `NO_ICON = 1`
  before its tag makes `TAG` add `KIND_NO_ICON` (bit 6) to its kind;
  the build moves the bit into the header's copy of the tag only (the
  tag in memory never has it, as `KIND_PACKED`), the loader leaves it
  out when it checks the kind, and the kernel skips `BOOT_ICON` for it
  (`o65_no_icon`). FONT has it. Checked in VICE: JOY and EVENTS
  hidden in turn, both still loaded. DESKTOP and SHELL got icons of their
  own instead of the default chip: two overlapping windows
  (`src/desk/main.icn`, which the build adds to DESKTOP's header) and a
  folder (`apps/shell.icn`).

- **10g: the character set to DESKTOP** (planned 2026-12-20, not
  built). The font is the desktop's, not the kernel's: `charset.s`
  (191 bytes of code and a 489-byte table, in the kernel's low part,
  so taken from the heap) moves to DESKTOP, which builds it in its
  `run`; `screen_reset` no longer sets a font, and a main program
  brings its own or uses the ROM's. The kernel keeps what its own text
  screens need (the crash page, "load SIXTYFOUR/64 and RUN it"): the
  character ROM's second set copied as it is, and the page's ASCII
  turned into screen codes as it is written. Those texts are letters,
  digits and punctuation only, so they need none of the desktop's own
  shapes. The splash screens (`boot/`) write their own characters and
  do not change.

  Built 2026-12-20, a little otherwise than planned: the kernel's font
  (`video.s`'s `video_text`) is the ROM's second set copied as it is,
  with its 26 lowercase letters copied to their ASCII codes, plain and
  reversed; the ROM's screen codes are ASCII's already for capitals,
  digits and punctuation, so the kernel's pages need no conversion and
  read the same in either font. Before writing it, `video_text` waits
  for the picture to be off (the VIC-II reads that bit at line `$30`
  only) and empties the screen, so neither the font half made nor the
  splash screen's cells show for a frame. The desktop's font
  (`charset.s`) is a library, `FONT` (`libraries/font.s`, one entry),
  not part of DESKTOP: DESKTOP takes it in its boot, while the loader
  reads fast, calls it in `desk_start` and releases it, so its code and
  shapes, used once, are purgeable after start; without it the kernel's
  font stays. The kernel's low part is 680
  bytes smaller less `video_text`'s 59 (which does not fit under
  `$E000`): the heap starts at `$1200` (was `$1400`). DESKTOP is no
  longer packed: a packed file is unpacked whole into a block of its
  own while its parts are taken, about twice its size at once, and
  with the font in it DESKTOP needed more than the heap has while the
  boot loader is in memory. Unpacked it is 79 blocks on the disk (was
  50), a boot some 5 seconds longer, and loading it no longer comes
  near that limit. With the font a library, a desktop has 512 bytes
  more heap than before 10g once FONT is purged. A main program that cannot be read for want
  of memory now says so (`kxt_load` keeps the loader's reason).

  The kernel's variables out of the low part (2026-12-20, from a review
  of the kernel): its `BSS` (556 bytes) now follows `HIBSS` at `$C506`,
  in `$C440`-`$C7FF`, of which the kernel used 198 bytes and nothing
  else any. The heap starts at `$1000` (was `$1200`): 512 bytes more.
  `clear_bss` clears the one area. The same review found that the
  extensions' icons kept being copied after boot: `o65_icon` still
  pointed at the splash's buffer, in the boot loader's memory, which is
  the heap's by then, so reading SHELL again (after it ended) wrote up
  to 73 bytes into whatever block was there. `kxt_finish` clears it.

  The start code freed (2026-12-20, the user's call): code only the
  start runs is the segment `BOOT` (2.2 KiB) at `$A600`: `kxt.s`, most
  of `ext.s`, `system_start` and its helpers, and the init routines.
  `boot_done` gives it and the boot loader's memory to the heap. With
  2 KiB freed under `$E000`, the overflow and the kernel's data moved
  up, so the heap starts at `$0800`. `memory.s` is 238 bytes shorter,
  `kxt.s` 238 (KERNAL called directly, BOOT being seen with it in).
  Free after boot (desktop, shell): 25,861 bytes (was 23,813).

  The kernel's variables under the ROM (2026-12-20): `HIBSS` and `BSS`
  follow the data at `$E000`, and the heap runs to `$C7FF`, going round
  the screen and the pointer's sprite, a fixed block of the system's
  (`mem_grow_fixed`). The KERNAL is never banked in over them. Free after
  boot: 26,815 bytes (954 more).

  The kernel's code shortened further (2026-12-20): `o65.s` by 201
  bytes (its steps chained, the deltas set as each part is placed),
  `library.s` by 59, `error.s` by 123 (one `print`, the title stored
  reversed), `video.s`, `file.s`, `io.s` and `mainprog.s` by 39. The
  kernel now ends at `$FD60`, 665 bytes below the vectors.

  The heap from `$0200` (2026-12-20): after the start the KERNAL is
  never banked in again, so `boot_done` grows the heap down over its
  work area (`mem_grow_down`), the jump table and the main program's
  room a fixed block of the system's. `memory.s` 259 bytes shorter
  again (`split` for taking and cutting, `first_group`/`next_group`,
  walks ending in `at_end`). Free after boot: 27,321 bytes (506 more);
  the kernel ends at `$FC9E`.

  The zero page laid out anew (2026-12-22, the user's design): the
  kernel lowest, the unpacker with it, then the desktop, and `$70` to
  `$FF` for programs ([the layout](zero-page.md)).
  - **A rule from it: the zero page is not a way to make the kernel
    smaller.** The size pass below had put 169 bytes of variables there
    for the shorter code alone, arrays too. Making code smaller means
    better code: tables, shared routines, less to do. A variable goes to
    the zero page only when it is used in place as a pointer, in an
    inner loop, for each byte of a file, or throughout a module (the
    allocator's).
  - 66 bytes stay: the allocator's, the o65 loader's working values, the
    file reader's, arithmetic's. The other 103 are back in high memory:
    256 bytes more there, 1,426 free.
  - Exomizer's decruncher has its addresses fixed in its source;
    `build.ps1` moves them to `$10` in the copy the kernel is built with.
    The start no longer keeps bytes it shared with the boot loader.
  - `API_VERSION` and `API_OLDEST` 14: `event`, `ticks`, `self`,
    `target` and `vector` moved, so files built before are refused
    (`EXT_OLDEST` went, being older).
  - **Designed, not built: zero page an application keeps between
    events,** handed out on request, like memory. To be built when an
    application needs it; no address moves for it.
    - An application's file says how many bytes it needs (the o65
      header's zero page length, `O_ZLEN`; the loader now refuses a file
      where it is not 0); most ask for none. At most 16 each, to be
      settled then.
    - The loader finds a free stretch from `$70` up, relocates the
      application's zero page references to it (o65 has a segment for
      them), and frees it when the application ends, or is ended after
      a crash.
    - The rest stays scratch for all, so how much of it is always left
      has to be settled too: programs may use all of `$70` to `$FF` as
      scratch now.
    - With no stretch left, the application does not start, and the
      system says so, as when memory runs out.
    - To find out first: the bytes it takes in the loader.
    - Weighed and not taken: an equal piece for each of the `APPS_MAX`
      (6) that can run at once (it ties the zero page to that number,
      and wastes a piece on each that needs none); the same 16 bytes for
      all, swapped when another application's handler runs (no limit,
      but each handler has to call for it, and one that does not fails
      only beside another application).

  **Shorter headers** (built 2026-12-23): `build.ps1` takes ld65's own
  options (name, assembler, linker, date) out of each program's header,
  as the loader only skipped them: some 73 bytes a file, 6 blocks on
  the disk. The tests' files keep them, so skipping stays tested.
  - Considered: a format of our own instead of o65, converted from it by
    the build. Some 120 to 170 bytes of the loader (an estimate), against
    a format to describe and tools to write; not done.

  **Data goes with its code** (built 2026-12-23): a library thrown away
  left its data block behind, until another library was read into its
  slot: memory lost just when it was short (618 bytes with `FILEDLG`,
  what it needs and `FONT`). Now the loader takes the block with
  `mem_new_data`, which puts the code's handle in the block's header
  (`H_MASTER`), and the allocator gives back every block that names a
  handle when that is purged or given back (`forget`, memory.s). So the
  library table, the extensions and `o65_give_back` keep no data block
  of their own to give back: 38 bytes less, 2,373 free in the high area.
  - Considered: code and data in one block, which would be simpler
    still. But data blocks fill the room above the screen (`$C440` on),
    where most code does not fit, and would then take it from below.
  - Checked in VICE: five libraries given back, then a block of 26,000
    bytes asked for: all five went with their data. Unit tests:
    `test_library` (all the heap can be had again) and `test_memory`.

  **One interrupt list** (built 2026-12-23): the extensions' interrupt
  routines and the frame hooks were two tables with a loop each, and are
  now one list (`src/kernel/frame.s`). 21 bytes of code less, 9 of table
  more: 2,335 free in the high area.
  - An extension's interrupt routine is put in with `frame_hook`
    (`HOOK_BOTH`) as it starts. The kernel's own work in the frame's
    round, keyboard and buttons (`input_round`, irq.s), is an entry
    after them, so the order is as it was: the 1351 is read before the
    keyboard scan, and programs' hooks see the keys just read.
  - `hooks_kept` is how many entries the system's are; `hooks_forget`
    goes back to it when the main program ends.
  - There is room for 17: every extension's (8), the kernel's and 8 for
    programs, which may use what the extensions leave.
  - The idle chain (ext.s) stays apart: it is not the interrupt's, and
    may be entered again while it runs.
  - Checked in VICE by tracing each entry: both rounds twice a frame,
    the frame's once, in order; the main program ended and started again
    leaves each hook in once.

  Hidden views are not drawn, and a view marks its own cells
  (2026-12-26, the user's call after the size pass below found it):
  with NOTEPAD open over FILER's window, each blink of the cursor took
  some 22 frames to draw, longer than the 20 between two blinks, so the
  desktop never idled and a key typed showed up to 22 frames later.
  Drawing one blink now takes 4 frames, and a key shows in the frame
  after it: 26 keys, each typed when the last had shown, take 25 frames
  in all where they took 535. A key that comes while a blink is being
  drawn shows 4 or 5 frames later.
  - **`paint` does not draw a view that one in front hides** in all of
    the part it may write in (`clip`): the front list is being made
    there anyway, and a view in it whose body covers `clip` ends the
    work. Before, the view's draw filled and wrote every row, and
    `write_row` left every cell out: FILER's window, the desktop under
    both and NOTEPAD's frame were drawn so for each blink. What reaches
    the screen is the same.
  - **`draw_view` marks the shadow's column and row only for a view
    that has a shadow.** It marked them for every view, so a memo drawn
    again took the scroll bar and the frame beside it along. Taking a
    shadow away or giving one (`SF_SHADOW` through the class) still
    marks them either way.
  - **A window sized past its own top left corner keeps the smallest
    size.** `follow` compared the new size unsigned, so a negative one
    passed and the window was gone from the screen.
  - DESKTOP is 48 bytes larger for it (33 in `draw.s`, 13 in `view.s`, 2
    in `window.s`), and its file 13,497 bytes packed: 54 blocks, one
    more than after the size pass.
  - Checked: test_draw (a view behind another's body is not drawn; one
    the part reaches past, or under the shadow's column or row, is) and
    test_view (which cells a view marks, with a shadow, without one and
    when it is taken away); test_demo takes 6,266,797 cycles under
    sim65, where it took 7,841,532. In VICE the round of 37 screens,
    compared cell by cell with their colours, differs from before the
    size pass only in DESKTOP's size in the directory and in where the
    blinking cursor is in its turn; a button pressed, dragged off and
    let go gives the same cells as before; a window sized with the
    pointer left of and above it is 12 by 4.
  - Left as it is: a blink still draws the whole memo to change one
    cell, 4 frames in every 20 (*The cursor's blink in one cell*,
    under *Applications*, says what it costs and what it takes).

  A DESKTOP size pass (2026-12-26): 1,094 bytes of its code (12,338 to
  11,244: 835 of the low part's, 259 of the part above it), 14 of
  constant data and 34 of variables: 1,142 bytes less in memory. The
  file on the disk went from 14,188 bytes to 13,455 packed, 56 blocks to
  53. No zero page was added, and programs see nothing of it: the jump
  table is as it was.
  - **Code that runs with another view as `self`** (`with_view`,
    `with_owner`, `with_field`, `with_target`, `with_desktop`): what
    follows the call runs as a subroutine with the other view, then the
    caller returns with `self` back and the A and C it left. `pop_self`
    is their shared end, and that of the routines that keep `self`.
  - **`each_view`** runs what follows the call once for each of a
    group's views, until one sets C: drawing, the view under the
    pointer, `valid`, the shutdown, and what an ending application's
    views are taken out with. Passing an event on keeps a loop of its
    own, and `target_method` its own push and pop of `self`: every event
    goes through them at each group on its way, and the shared forms
    cost test_view 6% of its cycles.
  - **Variables in the operands of the code that reads them:**
    `target_method`'s A, `message_owner`'s command, the key a control
    waits for, a static text's address, where a BRK was (`crash_at`),
    the state bits an ending application's views keep, the entry
    `call_entry` calls.
  - **Tables and loops for what was written out:** one table of bits
    for the commands and the timers; `draw_part`, `view_change_bounds`
    and `clip_of` each one loop over a rectangle; the bar and the
    desktop set up from a table; the system menu built by index, its
    last items copied from a table; a hex digit from arithmetic, not
    from a table.
  - **Shared ends:** `put_title` (labels and buttons), `put_command`
    (`post_command` and the desk's Quit), `fill_row`, `redraw_self`,
    `mark_new` for a part that is already in screen coordinates.
    `move_to`, `move_by`, `is_modal`, `button_colours`, `select_link`
    and `next_item` are gone, and so are the variables `message` kept
    the type and the command in (they wait in Y and X) and the one for
    `exec_view`'s result (it waits on the stack).
  - What changed in what it does: the cursor's blink is counted in a
    byte, so after a long wait without idling the next change comes
    within a blink's time (it came at once); a button pressed is moved
    by its fields, not through its class's change of bounds; an input
    line stops or starts its cursor before its state changes, not
    after.
  - Checked: the tests (41); in VICE a round of 37 screens (the menus,
    windows dragged, zoomed, sized and scrolled, FILER, CALCULATOR and
    NOTEPAD started, switched between and ended, a message box, the
    Rename dialog) gives the same screens as before the pass, but for
    DESKTOP's size in the directory; a BRK put into NOTEPAD gives the
    error page with its address, ends it and leaves FILER. Under sim65
    test_demo takes 7,841,532 cycles (7,884,895 before), test_view
    112,502 (114,341), test_ending 5,691,298 (5,680,584); 26 keys typed
    into NOTEPAD show after 530 frames in all (535). Not checked:
    RUN/STOP+RESTORE in VICE (test_ending covers it), and nothing on a
    real C64.
  - Found on the way, as before the pass, and put right after it
    (above):
    - **The blink of NOTEPAD's cursor kept the desktop drawing.** The
      blink marked the whole memo, and drawing that part through all the
      views took some 22 frames with FILER's window behind it: longer
      than the 20 between two changes. So the desktop never idled while
      the memo had the cursor, and a key typed showed only when the
      drawing under way was done, up to 22 frames later.
    - **A window sized past its own top left corner disappeared:**
      `follow` compared the new size with the smallest one unsigned, so
      a negative size passed, and dropping the outline there left the
      window with it.

  Packed tables read no further than their block (2026-12-27): the
  loader stops reading relocation tables it unpacked into a block at
  the block's end. 13 bytes of the kernel (1,210 free in the high area
  after); the zero page as it was.
  - **What was wrong** (left open the same day, *Relocation kept to its
    part*): `mem_byte` read the unpacked rest up to the end mark of the
    data's table, uncounted, so tables that had lost that mark were
    read on in the memory after their block. That memory was only
    read, and what it had the loader fix stayed in the part; but
    whether such a file was refused or loaded hung on what lay there.
  - **Now** `mem_byte` counts each byte off the rest's size before it
    reads it, and with none left it fails (`O65_BAD`), as a plain
    file's reading routine does at the file's end. It counts in
    `packed_size` itself: `read_parts` makes each of its two bytes one
    more once the rest is unpacked, and the counting is then two DECs,
    the low byte's and, when that gets to 0, the high byte's, which
    fails at 0. 10 bytes for the counting, 6 for the two INCs.
  - `mem_byte` reads at `r1` now, not through an address written into
    its own code, and lies in the code within a branch of `bad`, not
    in the data: 3 bytes back. `r1` is free by then: the code handle
    it held is no longer needed, and the reading routine keeps it
    while the rest is unpacked. `mem_byte` changes Y, which nothing
    that reads the tables needs kept; the decruncher, which does,
    never reads through it.
  - Measured as before (sim65, the packed sample, one load a run):
    3,000 garbled loads over the three streams, none with the heap
    broken or a byte written outside it, none running on. The counts
    are those of the loader before, but for one file, which loaded
    right there and loads with wrong bytes now: a trace shows 4 bytes
    of its tables copied by a sequence from below the heap, from the
    test program's own memory, which lies elsewhere in this build (a
    sequence may copy from anywhere, *Packed parts in blocks of their
    own size*). No reading leaves the block in it.
  - Tests: the build makes two more copies of the packed sample, their
    tables shorter (`build\rest_*.o65`): up to the end mark of the
    data's table and no further, which must load, the mark being the
    block's last byte; and without the mark, which must be refused.
    Their bss is made so long that the data block is 256 bytes with
    its header, and `test_o65` loads them with fixed blocks going to
    the heap's top: the data block, taken first, then lies right after
    the tables' block, and its header starts with a 0, which would do
    for the mark. On the loader before this the copy without the mark
    loads. 45 of 45 tests pass; the debug build builds.
  - In VICE, as before the change: with FILER, CALC64 and NOTEPAD 5,034
    bytes free in 19 pieces, the largest 3,163; CALC64 quit and started
    again lies where it was, its library kept. Both orders of loading,
    and with an REU. Not on a real C64.

  Relocation kept to its part (2026-12-27): a relocation table can no
  longer have the loader change a byte outside the part it is for. 17
  bytes of the kernel's code (1,223 free in the high area after); the
  zero page as it was.
  - **What was wrong** (found the same day, *The table check gone*):
    `relocate` fixed the byte each entry pointed at wherever that was,
    so a garbled or damaged table could step past the part's end and
    change the next block's header or another program.
  - **Now** `relocate` gets the part's length (`start_part`, which sets
    `left`) and counts each distance off it before it fixes anything
    there, with `take_sequence`, the routine that counts a sequence for
    the decruncher (the distance goes in `zp_len_lo`, which is at rest
    by then). `left` is the bytes the part has after the last address;
    a word must have one more for its high byte. A table that leaves
    its part fails (`O65_BAD`). The data's table is held to the data,
    not the bss after it.
  - **Not done with this:** a table unpacked into a block (libraries,
    widgets, segments) was still read up to its end mark, unchecked
    (`mem_byte`), so one that had lost it was read on in the memory
    after the block. Done the same day (*Packed tables read no further
    than their block*). Inside its part a garbled table still fixes
    wrong bytes.
  - Measured as before (sim65, the packed sample, one load a run): of
    300 loads with one random byte of the tables' stream changed, and
    300 with two, none broke the heap or ran on (before: 2 and 2); the
    four files that did are refused now. 3,000 garbled loads over the
    three streams in all, none with the heap broken or a byte written
    outside it.
  - Tests: `test_o65` garbles the tables' stream too now (400 rounds
    over the three streams), and loads four copies of the plain sample
    with another table for its text, which the build makes
    (`build\reloc_*.o65`): a fix in the byte after the text and a word
    on the text's last byte are refused, the heap whole; a fix in the
    last byte alone and a word in the last two bytes load. On the
    loader before this the first two are loaded and the garbling breaks
    the heap. 45 of 45 tests pass.
  - In VICE, as before the change: with FILER, CALC64 and NOTEPAD 5,034
    bytes free in 19 pieces, the largest 3,163; CALC64 quit and started
    again lies where it was, its library kept. Both orders of loading,
    and with an REU. Not on a real C64.

  The table check gone (2026-12-27): the loader no longer checks the
  table a stream starts with. 41 bytes of the kernel's code (1,240 free
  in the high area after) and a zero page byte (49 in use).
  - **What it was for:** `table_made`, called by the decruncher once
    its table was built, refused a stream whose length entries did not
    rise or reached 64 or more. That bounded what the decruncher could
    write between two bytes read, while reading was what the loader
    counted. Since *Packed parts in blocks of their own size* every
    literal and every sequence is counted before it is written, and
    the check only kept a length at 1 to 63.
  - **Now** `take_sequence` takes a length of 0 for the 256 bytes the
    decruncher's loop copies for it: a page off `left`. `table_made`,
    its zero page byte (`got`), `MAX_SEQUENCE` and the build's check
    of every stream's table (`Get-TableReach`) are gone, and the
    decruncher no longer exports its table. Packing stays at `-M 32`:
    the decruncher keeps a length in one byte, and longer sequences
    would gain some 12 bytes over all the programs. The files on the
    disk are the same.
  - **What a garbled table does now:** nothing is written past the
    part, as before. The stream is refused (`O65_BAD`) when it does not
    end at the part's end or the file runs out first; when it happens
    to end there the part is loaded with wrong bytes, as a stream
    garbled after its table always was. Measured on the packed sample
    (sim65, one load a run), with one random byte of the 26 the text's
    stream starts with changed, 300 times, and with two, 300 times:
    wrong text was loaded 52 times (two bytes: 58) of 300; with the
    check 52 (38). What the check refused more of was mostly harmless:
    158 (233) refused with it, 108 (171) without, the others loading
    right (entries the stream does not use). Of the 1,800 loads with
    the text's or the data's stream garbled none broke the heap or
    wrote outside it.
  - **Found by the new test, and older than this change: a relocation
    table is trusted.** `relocate` fixes the byte each entry points at
    without checking that it lies in the part, and a table unpacked
    into a block is read on past the block's end (`mem_byte`). So a
    garbled stream of relocation tables that still unpacks to its
    size, or a damaged plain table, can have the loader change bytes
    anywhere. Of 300 loads with one random byte of the tables' stream
    changed 2 broke the heap, and 2 of 300 with two (one of them fixed
    bytes all through memory); the same files did the same with the
    table check in. Not changed with this; done the same day
    (*Relocation kept to its part*).
  - Tests: `test_o65` garbles the packed sample 400 times (two random
    bytes: in the text's stream's first 32 bytes, anywhere in the
    data's stream, anywhere in the text's), loads it, gives it back
    when it loaded, and checks each time that the heap is whole, all
    of it free again, and the 16 bytes after it as they were. The
    tables' stream is left as it is there (above). The build writes
    where the three streams start (`build\packed_rest.at`). 45 of 45
    tests pass.
  - In VICE, as before the change: with FILER, CALC64 and NOTEPAD 5,034
    bytes free in 19 pieces, the largest 3,163; CALC64 quit and started
    again lies where it was, its library kept. Both orders of loading,
    and with an REU. Not on a real C64.

  Packed parts in blocks of their own size (2026-12-26): a packed
  program loads into room of just its size. The kernel is 102 bytes
  smaller for it (code; 1,199 free in the high area after), the zero
  page has 2 bytes fewer (50), and the file on the disk is 87 bytes
  smaller packed.
  - **What was wrong:** a packed part was unpacked into a block 96 bytes
    longer than it, cut back once read, as the decruncher was checked
    only when it asked for a byte and could write 96 bytes between two.
    So a program did not fit back into the room it had left when that
    room was hemmed in. CALC64, quit with FILER and NOTEPAD open and
    started again, found 7,936 bytes where it had been and needed 7,989
    (its code's 7,893 and the 96): the allocator threw out two
    libraries kept for later, one of them CALC64's own, 1,505 bytes,
    which was then read from the disk again; that one did not fit its
    old place either and went into the middle of the largest free
    piece, 1,579 bytes after, 3,057 before. With nothing to throw out
    the load would have failed (`O65_NO_ROOM`) with room enough.
  - **The decruncher asks before it writes.** The build puts two more
    calls into the kernel's copy of exomizer's decruncher: a literal
    comes from `get_literal`, and `take_sequence` gives a sequence's
    length before it is copied. Each counts what is about to be written
    off `left`, the bytes the part still has, and fails (`O65_BAD`)
    when there are not that many, with nothing written. The stream must
    end with none left. `get_crunched_byte` only reads. Nothing can be
    written past a part, so no room is taken for it: the code handle
    and the data block are taken at their size (the loader no longer
    calls `mem_set_size`; `mem_cut_block` is gone), `add_slack`,
    `new_block` and `data_size` are gone, and a part's end is no longer
    worked out. A text too short for a tag is refused before any memory
    is taken.
  - `table_made` stayed then: with no sequence of 64 bytes or more a
    length was 1 to 63, which `take_sequence` counted on (a length of 0
    would copy 256 bytes). It no longer bounded what was written, and
    went the day after (*The table check gone*).
  - Unpacking takes about as long: a sequence costs some 26 cycles more
    (the call), each byte asked for some 20 fewer (no check there). Not
    timed.
  - Tests: `test_o65` loads a packed file, takes every other free
    block, gives the file back and loads it again into the room it left
    (on the loader before this, `O65_NO_ROOM`); two more spoilt files,
    a stream one byte longer than its part (the text, the tables). A
    part's block has no room to spare now, so a write past it would
    spoil the next block's header, which those checks walk. `test_memory`
    loses `mem_cut_block`'s checks.
  - In VICE: with FILER, CALC64 and NOTEPAD 5,034 bytes are free in 19
    pieces, the largest 3,163 (5,033 in 21, the largest 3,057, before:
    the data blocks lie together, nothing cut off between them). CALC64
    quit and started again lies where it was, its library kept, the
    largest piece 3,163 still. Both orders of loading, and with an REU.
    Not on a real C64.

  An eighth kernel size pass (2026-12-26): 61 bytes of the high area
  (67 of code, less 6 of constant data added), 1,097 free in it after.
  No zero page was added (52 bytes, as before) and the start code is as
  large as it was; the file on the disk is 29 bytes smaller packed.
  Seven passes had been over this code: what was left is small. What
  programs see of it: a request's fields lie in another order (the
  `REQUEST` macro and the `RQ_` names are as they were, so a program is
  only built again), and a file with no tag, or one built for another
  jump table, is refused once its text is read, before its data.
  - **The loader** (23): the tag is checked when the text is read, in
    `take_room`, where the text's length is in A and X already (no
    relocation changes the tag's first bytes), so `check_tag` and the
    jump to it are gone and `relocate_all` goes on into `relocate` for
    the data. Fixing a value is part of `relocate`'s loop (`fix` and
    `add_low` are gone): the low byte is added in one place for a low
    byte and for a word, the kind kept on the stack, its bit 7 telling
    the word. The errors' ladder ends with `no_room`, next to
    `take_room`, and `table_made` stands before `read_header`, so both
    fail by a branch: of three trampolines one `jmp bad` is left.
  - **Requests** (10): what `begin_io` clears (`RQ_ACTUAL`, `RQ_ERROR`,
    `RQ_DONE`) is a request's first four bytes, cleared in one loop;
    `RQ_REPLY` and `RQ_NEXT` follow, then what the program fills in.
    `do_io` and `io_reply` step from one field to the next. The sixth
    pass left this out because programs lay requests out; they all do
    it with `REQUEST`.
  - **The allocator** (10): `mem_cut_block` takes the block in A and X,
    its size given to `set_want` first (the loader has both at hand);
    `bring_sized` sets `r1` with `set_r1`; `join` and `next_block` test
    for the heap's end in one place (`past_end`); `first_group` loads
    `groups` itself.
  - **The screen** (9): `video_text` sets `copy_down`'s three words
    from a table of 6 bytes; `screen_ready` is in `video.s` and goes on
    into it; `video_mode` takes bit 7 of `$D011` from the mode, which
    has none, in the merge it does anyway.
  - **Keys** (4): CTRL and C= become two bits of `modifiers` by one
    add, which carries CTRL's bit up beside C='s, and four shifts.
  - The rest (5): `main_entry` reads its entry with `word_at_r1`;
    `kexts_ended` calls a KEXT's entry by an address written into its
    `jsr` (`call_r0` is gone); `file_byte` clears `chunk_at` where A is
    0 already.
  - The tests follow: `test_memory` (`mem_cut_block`). `sixtyfour-docs`
    follows: the request's table, the loader's order of reading.
  - Checked in VICE, driven through its monitor: the desktop starts,
    FILER lists the disk, CALC64 loads and takes keys; FILER, CALC64 and
    NOTEPAD together, in both orders; an application that ends gives
    back its memory to the byte (CALC64's 9,788, FILER's 3,600), also
    with an REU and its extensions loaded; `modifiers` out of
    `keyboard_scan`'s own code, the row written just before it reads it
    (CTRL 2, C= 4, both 6, with SHIFT 7); a BRK in the system's memory
    shows the error page with its address. Not checked: blocks going
    out to the REU and back in VICE (the unit tests do that), and
    nothing on a real C64.
  - Looked at and not done: the round given to hooks as `$00` and `$80`
    (2 bytes: a program's hook sees another number); `keyboard_scan`
    in front of `key_frame` (3 bytes: the scan out of its module);
    `key_frame`'s two working bytes in the zero page (7 bytes: there
    for the size alone); one walk of the blocks for all eight (8 bytes:
    a call through a pointer for every block); `div32` by trial
    subtraction (3 bytes, slower); a queue of requests with no last
    one (3 bytes: every request walks the queue); `new_group` through
    `mem_new_block` (1 byte: the groups would go to the heap's top with
    the fixed blocks); the bank set by one routine for `video_mode` and
    `video_restore` (1 byte); a BRK told by the VIC-II's flag and not
    the B flag (3 bytes: with interrupts off and a raster interrupt
    waiting, a BRK would pass for it); shorter texts on the error page
    (the words are the user's). `key_frame`, `queue_put`, the hooks,
    the libraries and the arithmetic were read again and gave nothing.

  A seventh kernel size pass (2026-12-26): 166 bytes of the high area
  (161 of code, 5 of variables), 1,036 free in it after; it had 870 left
  once the requests, hooks and libraries of an ending program and the
  NMI were built. 1 byte fewer in the zero page, and none added. The
  start code grew by 17 bytes; the file on the disk is 65 bytes smaller
  packed. What programs see of it: `MAIN_NMI` gets the keys with C set
  and the call it put off with C clear, where it was the other way
  round.
  - **Holding the NMI off** (`nmi_hold`, 40 bytes to 9): CIA 2's timer A
    counts 1 and may cause an NMI from the start on (`cias_off`), so
    `nmi_hold` only starts it. The timer's control register, read back,
    is 0 at all other times: that is how the kernel knows of the hold,
    with no variable (`nmi_held` is gone). The vector is left alone: the
    NMI's handler does nothing while held, which it looks at after the
    RUN/STOP key, so RESTORE alone takes no cycle more. The wait for the
    timer's NMI is a call of its own `rts`, 12 cycles in 3 bytes.
  - **`nmi_asked` taken out with two shifts,** no register kept:
    `NMI_KEYS` is 3 and `NMI_LATER` 1, the second shift's carry says
    which, and `nmi_later` is one `inc`. Keys that come between the two
    shifts still give the keys' carry, and leave one call more asked: a
    press is never lost there, nor taken for the call put off.
  - **The owners that end are noted once,** with the allocator
    (`owners_to_end`), in the operands of its own range check. `owned`
    says whether an address is in their memory, for the hooks and the
    requests; the libraries and the KEXTs read them there. `io.s`'s own
    check with its two operands, `hooks_end`'s compare, the allocator's
    `req_last` in the zero page and what `kexts_ended` kept are gone.
    A main program's end is `owners_end` from `OWNER_LIBRARY` to `$FF`
    once `MAINBSS` is cleared: `io_end_from` and `mem_dispose_from` are
    gone (`mem_dispose_owners` takes the first and the last).
  - **`io_drop`** keeps the queue in `r3` and the request in `r2`, puts
    the request's view and the one after it on the stack in one loop,
    and tells there what goes (`request_ended` and the variables `queue`
    and `at` are gone); it changes `r3` too now, as `begin_io` may.
    `io_end` reaches an extension the way `begin_io` does
    (`to_extension`). `do_io` gives Z by a `tay`.
  - **`mem_owner_of`** turns away what is below the heap, or past where
    it ever ends, before it walks, looks at a size of 0 first, and steps
    with `next_block`. A block that runs past the heap's end no longer
    ends the walk: an address in it is its owner's.
  - **`hooks_end`** keeps its place in an operand and starts again from
    the last hook when it took one out.
  - **Libraries** (42): `why` is cleared for every call where the asker
    is found (`whose`); the drive to look on first is kept for a whole
    call, `use_list`'s or the one `find` reads from a segment's program,
    with nothing saved round the list (`take_names` and `seg_drive` are
    gone); an application's bit comes from the keyboard's table of
    bits; a program with no segments is looked for as any other, and
    not found; `slot_tag` reads through `r1`; an empty slot keeps the
    owner it had.
  - The tests follow: `test_frame`, `test_kext`, `test_memory`,
    `test_segments`, `test_library`, `test_ending`.
  - Checked in VICE, driven through its monitor: the desktop starts, a
    drive's window lists the disk, CALC64 loads through the fast loader
    (a checkpoint at the NMI's handler shows the timer's NMI arriving in
    `nmi_hold`, before its `rts`); `nmi_asked` written as the handler
    does, the desktop puts it off and then ends CALC64, which loads
    again and closes; with HELLO as the main program, a key ends it and
    it starts again, three times. Not checked: RESTORE itself, which the
    monitor cannot press (the handler reads the key as before), and
    nothing on a real C64.
  - Looked at and not done: `reset` (8 bytes, the guide's way to start
    the C64 again); the `MAIN_NMI` call after `do_io` as if it came at
    an `rts` of the kernel's (2 bytes: the desktop needs the caller's
    address there); the owners that end kept in the allocator's zero
    page (9 bytes: an extension that makes a handle when told of the end
    would change them); `kext_find` with the versions in a table (the
    table is as large as the gain). A search of the listings for
    instructions that repeat found two runs of 9 bytes, one taken
    (`r2_at_r1`); no code left in the high area is the start's alone.
  - Entries no program calls (`mem_reallocate`, `mem_purgeable`,
    `mem_unpurgeable`, `key_down` and others) stay: the plan counts on
    them (purgeable memory as a cache, keys held for a game).
  - What earlier passes left for the user to decide: another unpacker
    and the character set under the I/O chips are declined (the user,
    2026-12-26). The event queue stays at 64 events for now; the
    desktop's pointer no longer fills it ("One move waiting at most").

  A sixth kernel size pass (2026-12-26): 203 bytes of the high area
  (199 of code, 1 of constant data, 3 of variables), 1,415 free in it
  after. No zero page was added, and programs see nothing of it. The
  start code grew by 1 byte; the file on the disk is 106 bytes smaller
  packed.
  - **Keys and the queue** (62): the key matrix is compared a row at a
    time by shifting what changed and what is down, with no table of
    bits and no row and column kept; a held key's repeat ends in
    `send_key`, which goes on into `queue_put`; `queue_put` copies from
    an address written into its loop; `queue_get` and `queue_peek` give
    C from their compare; `queue_flush` is two instructions.
  - **The unpacker's table is 140 bytes, was 156:** with no sequence
    over 256 bytes the high bytes of the 16 length entries are read
    only while those entries are made, so they lie where the low bytes
    of the last 16 entries are written after them (`build.ps1` changes
    exomizer's source so). `table_made` checks instead that each length
    entry starts after the one before it, which says the same.
  - **Self-modifying code:** the interrupt's raster line for the next
    round is its own operand, flipped by an EOR, and says which round it
    is (no table, no `phase`); the name `take_list` failed on is the
    operand of `use_list`'s last two instructions; `seg_drive` is an
    operand; the segment a place is counted from waits on the stack.
  - **Shared:** `set_r1` (the allocator's `r1_from_handle`) for whoever
    points `r1` at A and X; `r1_at_r0` and `word_at_r1` for a word read
    through a pointer; `r1_past_y` for the error page's text after a
    call and a library list's next name; one closing-and-failing end
    for `open_unit` and `load_segment`; the character ROM is copied by
    `copy_down`; a new group's entries are cleared and its link set in
    one loop.
  - **Left out:** `o65_want` is set by whoever reads a file, so no one
    sets it back (the start reads its extensions as any kind, and
    `ext_add` turns away what is none: `WANT_EXTENSION` is gone); the
    tag's magic is compared in place, with no table for it; the kept
    header options go by a table of where each is put; the keyboard
    scan goes on into the keys' events (`key_frame`), with no
    `frame_work` calling both; control port 2's lines are set to
    outputs once, at the start; `do_io` no longer leaves the request in
    `r0`; the place in the file buffer needs no reset when a file is
    opened.
  - **A fault of the fifth pass, put right:** the queue of replies is 4
    bytes in a row (`first`, `last`), which that pass put in two
    segments, so a reply queued wrote over the first library's handle.
    Both are in `MAINBSS` now, with an assert. Only `tv/program.s` and
    `tests/test_ext.s` ask for replies, so nothing showed it.
  - Checked in VICE, driven through its monitor: the desktop starts, a
    drive's window lists the disk, CALC64 and its file dialog load, keys
    come through with their repeat, a BRK shows the error page.
  - Looked at and not done: the keyboard's shifted codes by rule
    (again: it renumbers `KEY_` codes for 13 bytes); `purge_one`
    without its tie-break (it changes what is thrown away first); the
    request's fields in another order (programs lay them out).
  - For the user to decide, not done (the fifth pass's two stand):
    - **The event queue at 32 events, not 64:** 128 bytes of variables,
      for half the room for keys typed ahead.
    - **The character set under the I/O chips** (`$D000`, which the
      VIC-II sees as RAM in bank 3): `$C800`–`$CFFF` becomes heap, 2 KiB
      more for programs. What writes characters itself (CHESS, KLONDIKE,
      MINESWEEPER, APPEARANCE, FONT) would need a call for it, and the
      4 KiB of system data under the chips would lose half its room.

  A fifth kernel size pass (2026-12-24): 131 bytes of the high area
  (122 of code, 9 of variables), 2,495 free in it after; 2 bytes fewer
  in the zero page. No zero page was added, and programs see nothing of
  it. The start code grew by 135 bytes for it, so `BOOT` starts a page
  lower, at `$A500`; the file on the disk is 13 bytes smaller packed.
  - **What is settled at the start is written into the code then.**
    - The allocator calls the memory KEXT's four entries (`XM_OUT`,
      `XM_LOOK`, `XM_IN`, `XM_DROP`) where it needs them: `kext_take`
      hands the table to `mem_xm`, which writes each JSR's address;
      until then each calls a routine that only fails. No `kext_find`,
      no entry worked out for every call (33 bytes).
    - A request goes to its extension's `begin_io` by a table of where
      that is for each drive (`io_lo`, `io_hi`, the address less 1 for
      an RTS), filled as each extension starts. The extensions' tags and
      who took which drive are the start's alone now, in `BOOT`
      (29 bytes). `drive_known` gives C alone.
    - `load_file` has one instruction for the start: a BIT, made a JMP
      to `kxt_load` while the main program is read then (8 bytes).
    - Fixed blocks from the top: the kind taken there is the operand of
      `find_fit`'s compare, none before the start's end (4 bytes).
  - **`MAINBSS`:** what the kernel knows of a main program's (the
    libraries read, the replies waiting, the sprites taken) lies
    together in a segment of its own, which `main_run` clears in one
    loop when the main program ends, where each module had a routine
    for it (23 bytes).
  - **Shared:** the border's and the paper's colours are set where the
    screen is cleared (`screen_paint`), for the start and the error
    page; the keyboard scan goes on into taking the devices' buttons,
    with no routine calling both; the interrupt counts the frame before
    the frame's routines run (they see `ticks` moved on already); a
    library's code stays marked purgeable while it is locked, as a
    locked block is never thrown away; the loader's failure exit is
    where the options' loop ends.
  - Tests: `tests/clear_bss.s` clears `HIBSS` and `MAINBSS` before
    every test, as the start does. Checked in VICE: the desktop starts,
    `load_file` is back to requests, the REU's entries and drive 8's
    `begin_io` are written in.
  - Looked at and not done: one request for `dos_status` and
    `dos_command` (the code to set it up is as long as the second
    request); `video_save` and `video_restore` as one swap (2 bytes);
    the hooks as one array of records (3 bytes, and the tests name the
    three); the keyboard's shifted codes by rule (the exceptions take
    the table's room).
  - For the user to decide, not done:
    - **Another unpacker.** Exomizer's takes 382 bytes (its table 156
      of them) and 62 of checks: a third of what there is left to
      gain. ZX0 or LZSA2 need no table and some 150 to 190 bytes, at a
      few percent larger files; the build's packer, the checks against
      a garbled stream and the loading times would all change.
    - **Entries no program calls:** `mem_largest`, `mem_reallocate`,
      `mem_purgeable`, `mem_unpurgeable`, `mem_unswappable` (some 55
      bytes together; the tests use the first).

  A fourth kernel size pass (2026-12-23): 59 bytes, 2,323 free in the
  high area after it, 1 byte fewer in the zero page and 2 of the
  unpacker's.
  - **The decruncher** writes at the loader's `r0`, with no address of
    its own to be handed a byte at a time, and calls `table_made` itself
    once its table is there (`build.ps1` changes both in its copy), where
    the loader told that by the stack.
  - The border's colour is kept with the VIC-II's other registers for the
    error page; the libraries use the allocator's flag routines.
  - Looked at and not done: `HOOK_FRAME` gone, each hook looking at the
    round itself (the user's decision: the kernel is not made smaller by
    giving programs more to do); a shorter `div32` (2 bytes, but
    slower).

  A third kernel size pass (2026-12-23), by the same rule: 331 bytes
  from shorter code, 2,264 free in the high area after it, and 7 bytes
  fewer in the zero page.
  - **The allocator** (some 105): a block's kind says how it is to lie
    (on a page, or at an address: `BK_AT_TARGET`), with no alignment kept
    beside it; the handle worked on is kept once (`master`); cutting a
    block no longer swaps pointers; a BRK and a lock without room take
    the address off the stack itself.
  - **The error page:** the title is copied to its place, a RETURN adds a
    row's 40 cells, and the cursor blinks by a bit of `ticks` (every 16
    frames, was 17).
  - **Libraries:** a list is taken by a routine that calls itself, so
    giving back those before one that failed needs no second pointer
    (they go last first now); `TAKING` in `users` replaces an array.
  - **The loader and file reading:** calls through an address written
    into them are where they are made, not a `JMP` elsewhere; the bss
    starts where reading the data ended; the reader's state is in its
    request. A reading routine given to `o65_load` keeps `r0` and `r1`.
  - **The screen:** the `VM_` modes are the VIC-II's own bits, so their
    tables went.

  A second kernel size pass (2026-12-22), by the rule above: 539 bytes
  from shorter code, 1,965 free in the high area after it. The zero page
  got no variables (it has 3 fewer).
  - **The allocator** (some 400): compacting lets a free block and the
    movable one after it change places, with no gap kept beside the
    heap's chain; one routine for what a block has over the size wanted
    (`rest_of_r0`), one for copying a block, one for a master pointer; a
    block that grows joins the free ones after it, and its old size
    parts them again when that is not enough; an owner's handles go the
    way one handle does; the memory KEXT's entries are called by their
    place in its table. Its `XM_VERSION` is no longer checked.
  - **Self-modifying code:** a variable read in one place is the operand
    there (`phase`, `border`, `main_why`, `look_first`, ...), which saves
    the variable and a byte of the instruction.
  - **Shared:** the interrupt and idle chains are called by one loop
    (each routine kept as its address less 1, for an RTS); the loader
    reads its two header options in the loop that skips the others;
    a BRK and a lock without room end in one routine (`brk_at`);
    clearing the text screen sets its colours too.
  - Looked at and not done: the keyboard's shifted codes worked out
    instead of a second table (11 bytes, and harder to read).
  - `tests/test_heap.s` came with it: 1,400 random calls on 16 blocks,
    the whole heap and every block's bytes checked after each.

  A kernel size pass (2026-12-22): 967 bytes, 715 free in the high area
  before it and 1,682 after.
  - **Variables in the zero page** (603; most taken back, above): `$20` to `$8F` and `$C0` to
    `$FA` were no one's. The busiest variables are there (`KERNELZP`,
    `KERNELZP2` in `cfg/system.cfg`), each access a byte shorter. The
    KERNAL uses `$90` to `$BF` while the start loads, and of the rest
    only what its screen and keyboard need, which nothing calls then.
  - **What only the start needs, in `BOOT`:** `device_take`,
    `device_message` (their jump table entries only fail once the start
    is over: `ext_start_over`, which gives the drives' messages back
    to the heap), `kext_take`, the splash's interrupt, the
    copying of icons, keeping the zero page the boot loader shares.
  - **The unpacker without literal sequences and offsets used again**
    (exomizer's `-c -P 7`): packed files are some 1% larger (DESKTOP
    12,912 to 13,024 bytes) and load as fast or slightly faster.
  - **Shared:** one request in `file.s`, its name in the buffer read
    into; one table of bits; `copy_down`; `end_of_r0`; the drive's
    status text in the jump table's page, which has room for 16 more
    entries.
  - Looked at and not done, the user's decision: the allocator and the
    loader in the RAM under the I/O chips.

  A size pass (2026-12-20): DESKTOP 1,034 bytes smaller on disk (about
  1.3 KiB of code and data in memory), the kernel's smaller files 190
  bytes (`ext.s`'s start-only variables into `BOOT`). Free after boot:
  28,724 bytes (1,403 more).

  CALC64 and DECIMAL shortened (2026-12-20): CALC64 719 bytes less code
  and data in memory (calc64.app 3,450 to 3,114 bytes), DECIMAL 861 less
  (decimal.app 1,784 to 1,515). DECIMAL was checked against the old
  library on some 19,700 random calls under sim65, with no difference;
  test_decimal has 24 more cases.

  DESKTOP packed again (2026-12-20, the user's question): a packed
  file's text and data are now unpacked straight into their places,
  each its own stream, and its relocation tables may stay plain (*How
  packing works*). DESKTOP keeps them plain, so loading it takes no
  more memory than loading it unpacked: 58 blocks on the disk (79
  unpacked, 48 with its tables packed too, which would take 4.5 KiB
  more while it loads). The loader's code in the low part went from
  186 bytes to 181; `test_o65` loads the sample packed both ways.
  Checked in VICE: the desktop starts, with its font.

- **10h: loading without the C64's KERNAL** (planned 2026-12-20, built
  2026-12-24, *As built* below). Before it the kernel used the C64's
  KERNAL ROM at start:
  `kxt.s` loads the extensions, the main program and its start-up
  libraries through the boot loader's table (`BOOT_OPEN`, `BOOT_BYTE`:
  fast on a 1541, else the ROM's `OPEN` and `CHRIN`), and asks each
  drive who it is with the ROM's `LISTEN`, `OPEN` and `CHRIN`, banking
  the ROM in for each call and each byte. That is a major flaw: the
  kernel must not depend on the C64's KERNAL. The serial bus routines
  become the kernel's own (from start, before `IEC.KXT` is loaded), and
  the KERNAL ROM is banked out for good once the boot loader hands
  over.

  **The design** (approved 2026-12-24):
  - **One source for the bus, `ext/bus.inc`:** `IEC.KXT`'s routines from
    `address` to `data_high` (some 560 bytes), moved out of `iec.s`
    unchanged. `IEC.KXT` includes it, and so does the kernel's start.
  - **The kernel keeps none of it.** Its copy is in `BOOT`, the heap's
    once started; from then on the bus is `IEC.KXT`'s, as now. So a
    system on the RAM disk alone still needs no bus code in memory.
  - **`kxt.s` on top of it:** opening a file is LISTEN, `$F0` and the
    channel, the name, UNLISTEN, then TALK; a byte is `receive_byte`,
    waited for (up to 10 s, where the ROM waits for ever); closing is
    UNTALK, LISTEN, `$E0` and the channel, UNLISTEN. A drive's message is
    read from channel 15 by TALK alone. `kernal_in`, `kernal_out` and
    `kernal_byte` go.
  - **The boot loader's fast reader** calls four of the ROM's routines
    after the hand-over too (LISTEN, SECOND, CIOUT, UNLSN: a file's name
    to the drive, and stopping part way). They become four JMPs in the
    loader's table, to the ROM at first; the kernel writes its own
    routines' addresses in as it starts. These keep what the ROM's
    promise: X and Y kept by CIOUT, a byte held back so that the last
    goes with EOI, no device in bit 7 of `STATUS`.
  - **The boot loader itself keeps using the ROM** up to the hand-over:
    BASIC and the ROM start it, and its slow path (any drive but a 1541)
    loads `LOADER`, `SETTINGS` and `SYSTEM` with it.
  - **Not chosen:** loading `IEC.KXT` first and the rest through it. The
    kernel would still need a way to load that one, and could not start
    without it.
  - **Room:** `BOOT` has 128 bytes free, so it starts lower, at `$A300`
    or so: the heap is that much smaller during the start only. No high
    area, no heap after the start; `SYSTEM` a block or two longer.
  - **What is lost:** a C64 with a faster KERNAL in its place (JiffyDOS)
    loads the extensions and the desktop at the standard speed from a
    drive that is not read fast.
  - **Order:** `ext/bus.inc` first, `iec.kxt` byte for byte the same;
    then the kernel's start; then the table's four JMPs.
  - **Checks:** the KERNAL's bank never set once `system_start` runs (a
    VICE checkpoint on writes to `$01`); starts from a 1541, 1571 and
    1581, PAL and NTSC, with a second drive, with a listed extension
    missing; the start's time on a 1541 and a 1581 against today's.

  **As built:**
  - `ext/bus.inc` has the bus's lines, times and commands,
    `ext/buscode.inc` the routines; `src/io/startbus.s` is what the start
    adds to them. The table's new field is `BOOT_BUS`: where the fast
    reader's four JMPs are (in its resident part, as the first stage
    calls them too).
  - A drive is there when it still holds DATA a millisecond after ATN is
    let go: under ATN every device answers.
  - **A fault in `IEC.KXT` found by it:** a device not called takes a
    byte sent under ATN and lets DATA go again some 45 cycles later.
    `send_byte` could miss that and waited 10 seconds. It now waits a
    millisecond, as the KERNAL does; a drive that was called holds DATA.
  - `BOOT` is at `$A300`, 24 bytes free. `SYSTEM` is some 430 bytes longer
    on the disk; the high area is as it was; `iec.kxt` 16 bytes longer.
  - **Checked in VICE:** `$01` never has the KERNAL's bit set from
    `system_start` to the main program; six starts at different moments;
    a 1541, 1571 and 1581, PAL, and NTSC with a 1541 and a 1581; a 1581
    as second drive; a listed extension missing. After the start,
    applications loaded with `IEC.KXT` from a 1541 and a 1581.
  - **The whole start,** before and after: 1541 51.2 and 51.6 s, 1571
    113.7 and 115.9 s, 1581 90.3 and 91.6 s (PAL, from switching on in
    VICE, its own wait before loading included).

  It bears on the kernel's room less than it did: `kxt.s` and the rest
  of the start code are in `BOOT` now, given to the heap after start
  (see 10g's notes), so whatever 10h adds for the start costs no heap
  either, as long as `BOOT` (3.2 KiB at `$A300`) holds it.

- **10i: the boot loader does all the reading** (approved 2026-12-24;
  built the same day; the user's idea). Each stage gets one job: the first
  shows at once that something happens, `LOADER` sets the system up and
  reads whatever the start needs, in the way the drive allows, and the
  kernel only asks it for files. No file is added to the disk.

  **All reading in `LOADER`:**
  - `src/io/startbus.s` moves to `boot/`, with the shared routines
    (`ext/buscode.inc`). `BOOT_OPEN`, `BOOT_BYTE` and `BOOT_CLOSE` then
    read from any drive: fast, or over the standard bus. `BOOT_OPEN` no
    longer answers "not this way", and `BOOT_BUS` goes.
  - `LOADER` reads `SETTINGS`, the directory and `SYSTEM` the same way, so
    its own reading through the C64's KERNAL goes. That KERNAL is then
    used by the first stage alone (and its interrupt, until the kernel's).
  - Asking the drives moves too. Two new entries: `BOOT_DRIVES` (a bit for
    each device from 8 to 15 that is there) and `BOOT_ASK` (resets one,
    waits, gives its message in the loader's memory). The kernel keeps
    what needs its heap: a block for each message, `drive_message`.
  - A drive with a fast reader of its own (the 1581) then needs work in
    `LOADER` and `IEC.KXT` only, not in the kernel.

  **`LOADER` in two parts, one file:**
  - The first part, padded to whole blocks, has the fast reader, its drive
    program and what recognises the drive (some 1,250 bytes); the second
    the rest: the bus routines, the splash, the mechanism.
  - The first stage shows the text, opens `LOADER` with the KERNAL and
    reads the first part. If the drive takes the fast reader, it closes
    the file and has it sent from the second part on (`d_skip`, which the
    drive program has already); otherwise it reads on.
  - The first stage is then at most two blocks (508 bytes), now seven.

  **Room:** the kernel's start gets some 1,100 bytes shorter, `LOADER`
  some 970 longer, of which 450 fit in what is free there. So the boundary
  between them moves down, `BOOT_TABLE` from `$B000` to `$AC00`; `BOOT`
  still starts at `$A300` or so. All of it is the heap's after the start,
  as now: nothing changes in the kernel's high area.

  **Expected** (PAL, from `LOAD`; to be measured before it is merged):

  | | 1541, 1571 | 1581 |
  |---|---|---|
  | First text | 5.5 to 2.7 s | 3.2 to 1.0 s |
  | Logo | 9.2 to some 11.5 s | 8.7 to some 10 s |
  | Desktop | 1 to 2 s later | about the same |

  **Order:** the reading first, with the files as they are; then the
  drives' asking; then `LOADER` in two parts, so that each can be checked,
  and the last left out if its times disappoint.

  **Checks:** starts from a 1541, 1571 and 1581, PAL and NTSC, at different
  moments; a second drive; `SETTINGS`, `SYSTEM` or a listed extension
  missing; `HELLO` with the plain splash; the times above.

  **As built, the reading and the asking:**
  - `boot/reader.s` opens, reads and closes a file in either way;
    `boot/drives.s` asks the drives. A file is opened by its name only, no
    type given. The KERNAL is out of use once `LOADER` runs.
  - `BOOT` is 2,115 bytes at `$A300`, 189 free. `LOADER` is 3,439 bytes
    (237 free up to the fast reader). `SYSTEM` is 9,303 bytes, 7,158 packed.
  - **A fault in the shared bus routines found by it** (`ext/buscode.inc`,
    in `IEC.KXT` as well): their waits used CIA 1's timer B as a one-shot
    timer and took its start bit, cleared, for the end. A timer that runs
    out just as it is started again stops the new one at once. A wait of
    1,024 cycles for each byte, with bytes about as far apart, met that now
    and then: a byte taken for the last one, or a command cut short. The
    timer now goes on counting, and a bit of its count tells the end.
  - Receiving a byte could wait without an end, interrupts off, for a bit
    that was missed (a start from a 1581, NTSC, hung so). Each wait has an
    end now, some 3 ms, and the first is a shorter loop.
  - **Checked in VICE:** starts from a 1541, 1570, 1571 and 1581 (PAL), 1541
    and 1581 (NTSC); a 1581 as second drive; `SETTINGS` and a listed
    extension missing (the desktop), `SYSTEM` missing (its message);
    `HELLO` with the plain splash. An application with segments and a
    library, through `IEC.KXT`: six moments on a 1541, three on a 1581 PAL
    and three NTSC.
  - **PAL or NTSC** is measured by `LOADER` too (the user's request): the
    frames in a second, 50 or 60, are in its table (`BOOT_RATE`), and the
    kernel copies them to `FRAME_RATE`.
  - **Times** (PAL, from `LOAD`), before and after, logo and main program:
    1541 9.2 and 10.0 s, 48.6 and 48.8 s; 1581 8.7 and 10.9 s, 88.1 and
    89.5 s. The 1571's main program 49.5 and 49.6 s. The logo is later as
    `LOADER` is longer.

  **As built, `LOADER` in two parts:**
  - The first stage is 424 bytes. `LOADER`'s first part is 5 blocks
    (`PART1_BLOCKS`), loaded at `$0A00`, 44 bytes of it free. The drive
    program is written into the drive with `d_skip` set, for its first file
    only; the file open through the KERNAL is closed before.
  - When the drive program does not answer, the first stage reads `LOADER`
    again, all of it with the KERNAL.
  - **Checked in VICE:** the starts above again; `LOADER` missing (its
    message, and BASIC); a drive program that does not answer (made so for
    the test).
  - **Times** (PAL, from `LOAD`), in one part and in two:

    | | 1541 | 1571 | 1581 |
    |---|---|---|---|
    | First text | 5.7, 2.9 s | 2.7 s in two | 3.3, 1.2 s |
    | Logo | 10.0, 12.1 s | 10.8, 13.0 s | 10.8, 11.2 s |
    | Main program | 48.8, 51.4 s | 49.6, 52.1 s | 89.5, 89.8 s |

### For the adventure game (built 2026-12-28)

The first game's engine (it and its design have a repository of their own,
`sixtyfour-adventure`) asked what the kernel lacks. Two things, both small:

- **Placed files** (`KIND_PLACED`, `src/io/o65.s`): a file's data goes
  where it was linked for, unpacked straight there. A room's picture (9 KB
  with its colours) would else need a block of its size on the way to the
  screen, the most a game has free at any time. Only `load_file` asked for
  that kind does so; for any other caller the file is refused, or its data
  put in a block.
- **`HOOK_FIRST`** (`src/kernel/frame.s`): a program's hook before the
  extensions' routines. The list's first place is always there, an `rts`
  while no program has a hook in it.

**Raster splits, once more.** *No raster splits* stands: no lines of a
program's own, nothing timed to the cycle. The user agreed to one change
of mode a frame for this game, in the half-way round there is. An ordinary
hook came at line 106 with the mouse, the joystick and the sound loaded,
and later when a device moved; this one at 97.

**Cost:** 46 bytes of the high area and 3 of variables; 365 are free after
it. No jump table entry. `API_VERSION` 34.

**Tests:** `test_placed`, new; `test_frame`, with the first place. Eleven
ways of breaking the code each fail one of them. All 49 unit tests pass,
in the debug build too. In VICE (PAL, 1541) a picture of 9,024 bytes, 15
blocks packed, read twice: 7.0 s, then 5.5 s, its bytes' sum right and the
heap as before; the hook at line 97 in each of 200 frames; the desktop
starts.

**Then on six machines** (VICE; PAL, NTSC and the older NTSC VIC-II, each
with a 1541 and a 1581; run twice). Every picture was read right, the heap
as before. The mouse's and the joystick's movement was made by the test
program, in what `1351` and `JOY` read; 250 frames each:

| | `HOOK_FIRST` | An ordinary hook |
|---|---|---|
| Nothing moved | 97 | 109 |
| The mouse moved | 97 | 112 |
| The joystick moved | 97 | 109 |
| Both | 97 | 112 to 113 |
| Both, 8 sprites on the line | 97 to 98 | 115 to 116 |

The picture's first bad line is 99. (The ordinary hook's lines include the
test's own work in the first.) **While a file is read the switch does not
hold:** the bus keeps interrupts off, and it came after line 98 in 2 to 5
frames of a read on a 1541, 75 to 208 on a 1581. A game hides its picture
then. **The 1581 is slower:** 10.3 to 10.7 s for the 15 blocks, for 7.0 to
7.2 and then 5.1 to 5.5 on a 1541. Not tested: real machines.

**The build** takes a main program from another repository: `-Programs`
and `-BuildIn` ([A program elsewhere](programs.md)). Its disk leaves the
desktop, the applications, the libraries and the widgets out: 541 blocks
free on a 1541's disk with a small program and one picture, for 314.

**Weighed and left:** reading fast with every sprite shown, and reading
ahead in the background (a large piece of work, for a later game); a
kernel with parts left out (the room gained is not the heap's); the block
at `$BFFA` moved (bank 1 does).

## Idea: office applications

**Ideas, not decided** (talked over on 2026-12-25). Nothing here is
approved design; each part needs its own design, and the user's yes, before
it is built.

A small set that works together, rather than many programs:

| Application | What there is | What is wanted |
|---|---|---|
| **Word processor** | `NOTEPAD`: plain text, 3,072 characters | word wrap, longer documents (in handles that may wait in the REU), bold, underline, centring, find and replace, page numbers, a preview. A program of its own: `NOTEPAD` stays small, for text files. On the screen bold and underline are colours |
| **Spreadsheet** | `CALC64` | column widths, more functions (`docs/spreadsheet.md`) |
| **Card file** | nothing | addresses, a collection, a stock; later letters to every address in it |
| **Agenda** | nothing | a month and its days' entries, birthdays (*The agenda*) |

What ties them together is *The clipboard*. A possible order: the
clipboard, the word processor, the rest of `CALC64`, the card file.

Not now: a drawing program (the desktop is text), presentations. A
calendar was here too, as the C64 forgets the date when it is off; *The
agenda* below has a way around that.

### The word processor

After WordPerfect 5.1 (the user's idea, 2026-12-25), a text-mode program
too. The direction is agreed; how it is built is still to be designed.

**Taken from it:**

- **Codes in the text:** bold on, bold off, centre are each a byte or two
  between the letters, so reading from the start gives the formatting.
- **Reveal Codes:** the window split, the text above and the same text with
  its codes below (`[BOLD]Dear[bold]`), where a code can be deleted.
- **Colours for formatting:** bold in one, underline in another.
- **A nearly empty screen:** the text, and one line at the bottom with the
  page, the line and the position.
- **Soft and hard returns:** the program breaks the lines, and only the
  user's own RETURN is in the text.
- **Undelete:** the last three pieces deleted can be brought back.
- **A preview** of the page's layout.
- **Merge:** a letter to every address in the card file.

**Lines wrap to the window.** A printed line has some 65 characters, the
screen 40. The whole text is in sight while writing, and the lines break
elsewhere on paper: the bottom line and the preview tell where the pages
end.

**Few shortcuts** (the user's wish; WordPerfect had some 40): only for what
is done while typing. The menus have everything, each shortcut beside its
item.

| Keys | |
|---|---|
| C=+O, S, X, C, V, Q, C= with a cursor key | as in the other programs |
| C=+B, C=+U | bold, underline: on or off for the selection, else for what is typed next |
| C=+F | find |
| C=+Z | brings back what was deleted (`CALC64`'s undo is to have it too) |
| F3 | Reveal Codes |

Only in the menus: New, Save as, replace, centring, page breaks, margins,
page numbers, the preview, merge, printing. No keys of their own for
deleting a word or a line: select, then DEL.

**In the clipboard** other programs find the plain text; its codes go in the
own part (`CL_OWN`).

**Not at first:** a spelling checker (a large dictionary, a slow drive),
tables, columns, footnotes, pictures, macros.

### The agenda

**An idea, not decided** (the user's, 2026-12-28), for after the beta.

**Today's date,** the best there is:

1. *A clock in the hardware,* through a `KIND_CLOCK` extension (the kind is
   there, no extension yet). CMD drives, and SD2IECs with a clock chip, can
   be asked over the serial bus, so one extension might do for both. How an
   Ultimate's clock is read is to be looked up; the network is another
   source (*Idea: networking*).
2. *The user.* Without a clock it opens on the last date used, and the user
   steps on or types today's. Looking and planning work without it.

**A first version:**

- **The month:** 7 columns by 6 rows, the days with entries in a colour,
  today reversed.
- **The day:** its entries in a `LISTBOX` beside or below the month, each a
  line of text with a time if wanted.
- **Repeats:** every year (birthdays) and every week.
- **The file:** a document of its own, opened and saved as `NOTEPAD`'s and
  `CALC64`'s are. Not with `RECORDS`, whose files have 254 bytes at most.
  At some 30 bytes an entry (a guess), 200 are 6 KB, kept in memory.

**Not at first:** alarms. They need the time, and the agenda running.

The sums with dates (the weekday, leap years, a month's days) are in the
program, and become a library once a second one needs them.

It is smaller than the word processor and does not wait for printing. The
card file is much like it, short entries and a form to change one, and
could take over what works. Whether it comes first is open.

### Printing: open

**How is the user's to decide; nothing of it is built before that.** No
Commodore printers (the user: nobody has one any more). What was talked
over:

- **A PDF file.** Uncompressed, a page of text in a PDF is itself nearly
  all text. The standard fonts (Courier, Helvetica, Times) are only named,
  bold and italic with them. It can be written to disk a page at a time;
  only where each part begins is kept until the end. Courier is simplest,
  its letters all as wide; the others need a table of widths to wrap
  lines. The file goes to a PC on an SD card or in a disk image, or over a
  network. It works on every C64 with a drive.
- **A network laser printer,** straight from the C64: a connection to port
  9100 and the page in the printer's language, PCL or PostScript; the
  latter is much like a PDF inside, so one library might write both. Not
  for printers with USB alone, nor for host-based ones, which want the page
  drawn by the PC in a format of their own. Printers differ: a report has
  one that lists these languages and still did not print reliably what was
  sent to that port. To try first from a PC, with a test page.
- **The network for it** is the next idea's: an Ultimate cartridge opens
  TCP connections for the C64; whether a WiC64 does is to be looked up.

It would be two parts: a library that makes the pages, for the word
processor and `CALC64` alike, and an extension that sends them.

## Idea: charts

**An idea, not decided** (talked over on 2026-12-29). Nothing here is
approved design; it needs its own design, and the user's yes, before
it is built. Nothing of it has been tried, and the numbers are estimates.

`CALC64`'s figures as a pie, bars or a line. Two ways to draw one:

**1. In characters** (the one to start with): a small program of its own,
`CHART`, that takes the screen (*Full-screen applications*) and makes its
own shapes.

- The figures come by *The clipboard*: cells copied in `CALC64`, pasted
  in `CHART`. So `CALC64` does not grow.
- A full-screen application has 236 characters. In a pie of 15 by 15
  cells only the edge and the lines between slices need shapes of their
  own, some 100 to 150 for six slices; inside a slice every cell is the
  same solid one.
- It needs no REU and no 8 KiB.
- **Its weak point is colour:** a cell has one colour and the paper all
  share, so slices look ragged where they meet. Lines in the paper's
  colour between them hide part of that.

**2. In a bitmap,** which has two colours of its own in each cell. It
takes 8 KiB, and 1 KiB for the colours, lent by whatever is there:

- The figures are worked out into a small buffer, the 9 KiB copied to the
  REU (some 9 ms), the chart drawn and shown (`video_mode`), and at a key
  the same bytes copied back to the same place. Nothing is relocated, as
  nothing else runs meanwhile.
- **Where:** the bitmap at `$6000` or `$A000`, its colours in the same
  bank, at `$5C00` or `$8C00`, say. Bank 3 is the kernel's and the text
  screen's; banks 0 and 2 show the character ROM at `$1000` and `$9000`,
  so nothing the VIC-II reads can be there.
- **Nothing lent may run or be read** while the chart is up: not the
  drawing code, its buffer, nor what the interrupt uses (extensions,
  frame hooks). The drawing code as a library could take whichever of the
  two places it is not in.
- **The desktop stands still** until the chart is closed: no events,
  timers or disk work. The pointer's shape is in bank 3, so it is hidden.
- **Without an REU** only when the memory happens to be free
  (`mem_reserve`); else it refuses.
- **To settle:** what RUN/STOP+RESTORE or a crash does while the memory is
  lent, as it must be put back before anything else runs.

## Idea: networking

**An idea, not decided** (talked over on 2026-12-20). Nothing here is
approved design; it needs its own design, and the user's yes, before
it is built.

**On the system as it is:**

- The network card is a KERNAL extension (`.KXT`) like IEC.KXT, of a new
  kind (`KIND_NETWORK`, say), matched and started the same way.
- The protocols and the sockets are a library, like DIRECTORY,
  loaded only by programs that use the network.
- The calls are asynchronous, as requests already are: `begin_io`
  returns at once, the work goes on in pieces from `ext_idle`, and the
  reply comes as `CM_IO_DONE` (or `io_take_reply` without the desktop).
- The REU ideas of step 9 could hold larger buffers and caches.

**The hardware, both emulated by VICE 3.8:**

- **RR-Net** (and ETH64), a CS8900A Ethernet chip: the C64 runs the whole
  stack itself (ARP, IPv4, ICMP, UDP, DHCP, DNS, TCP). VICE passes its
  frames to the PC's network; on Windows that needs Npcap.
- **WiC64,** on the user port: an ESP32 does Wi-Fi and TCP/IP, and the C64
  asks it for connections or whole URLs. It does TLS itself.

**What weighs most:**

- **TLS.** Most of the internet needs it (HTTPS and most services), and
  on a 6510 it is out of reach: the encryption is far too slow and the
  certificates far too large. A stack of the C64's own reaches plain
  HTTP, Telnet, IRC, Gopher, NTP and servers on the local network; a
  WiC64 reaches the rest.
- **Answering in time.** TCP must answer while `ext_idle` only runs when
  the desktop's loop is idle, and `do_io` holds everything for seconds
  during a load. The CS8900A buffers about 4 KiB of incoming frames and
  TCP sends again what was lost, so a connection survives, slowly.
- **Memory.** A small stack with its buffers is some 5 to 8 KiB, against
  a heap of 43 KiB the desktop takes 15.5 of: a library loaded when
  needed, with two connections at a time.

**The ways to go:**

1. **WiC64 first:** the quickest to something useful (HTTP and HTTPS,
   the time, downloads): an extension and a small library.
2. **RR-Net with a stack of the system's own:** the larger project, in
   steps that can each be tested (frames, ARP, IPv4, ping, UDP, DHCP,
   DNS, TCP, an HTTP GET), reaching less without TLS.
3. **Both under one socket API,** designed before either is built.

IP65 (cc65's 6502 TCP/IP stack) is worth reading; the system would have
code of its own, not a copy (its licence not checked).

**First uses:** setting the clock from the network (a `KIND_CLOCK`
extension), a Telnet or IRC client, and fetching a URL to a file in the
filer.

## Idea: preemptive multitasking

**An idea, not decided, and not something to work towards** (noted
2026-12-29, after a look at GordonOS, a kernel for a C64 with an REU:
`github.com/besimatalay/gordon-os-binaries`, its docs and its binary).
The multitasking here stays cooperative (*Applications*).

**How GordonOS does it:** a timer interrupt, about 60 a second, counts
down the running task's slice (its "priority", 1 to 5 ticks). When it is
up, the used part of the stack page, the zero page range the task asked for
and 16 bytes of call parameters go to the REU by DMA, and the next task's
come back: 1,115 cycles by its docs, 1,403 with 64 bytes of zero page.
Code and data stay where they were loaded. The REU makes the switch
quick, but it does not take one: the 6510 could copy the same bytes in
perhaps 2,000 to 3,000 cycles (an estimate). Each task has a screen of its
own, a lock guards it, and the kernel's calls turn interrupts off.

**Between whole applications it does not fit this system,** which counts
on a handler running until it returns:

- the kernel's and the desktop's calls are not reentrant: they share
  `r0` to `r3`, the kernel's variables and the one event being handled;
- applications share `$70` to `$FF`, and nothing of theirs is kept there
  between events;
- windows overlap on one screen, so drawing would need a lock;
- code moves, and applications are to be swapped out, only while none of
  their code is on the stack. Code cut off halfway always is.

**What would fit: a worker.** An application gives the system one routine
that only computes, and it runs in the time the event loop is idle:

- The event loop itself is never cut off, only the worker: the frame's
  interrupt goes back to the loop when there is something to do, and the
  loop goes on with the worker when it is idle again. So the kernel, the
  desktop and every handler stay as they are.
- The worker calls nothing in the system, and reads and writes only its
  application's fixed memory. It returns when it is done, and the
  application then gets an event.
- It needs a part of the stack page, and its zero page (`r0` to `r3` and
  what it uses of `$70` to `$FF`) saved and put back at each switch. One
  worker at a time keeps that small. No REU is needed.
- Its application's code may not move or be swapped out until it is done,
  and ending the application ends the worker.

**What it would gain:** long calculations written straight on, not cut into
pieces for `idle`. Disk work gains nothing: a worker cannot call the
kernel, and files are already loaded and saved in the background. Without
a program that needs it, it is not worth its bytes.

## Idea: more memory for applications

Talked over on 2026-12-29. **Decided by the user the same day:** code at any
address is to be built; the RAM under the I/O chips is to be used, but only as
a cache that frees memory elsewhere. Swapping applications is dropped. The
measurements are from the built system; what is an estimate says so. Nothing
here is built or tried.

**What there is.** The heap walked in VICE (PAL, a 1541, no REU, the usual
extensions), each program started from `FILER` after the one before:

| Running | Free | Largest piece |
|---|---|---|
| the desktop and the shell | 28,478 | 26,308 |
| and `FILER` | 21,059 | 18,504 |
| and `CALC64` | 10,426 | 7,654 |
| and `NOTEPAD` | 7,761 | 5,148 |

`FONT`, 695 bytes, is purgeable and not counted as free. The largest
holders: `DESKTOP` 14,076 bytes, `CALC64` 7,832, `FILER` 4,492, `IEC` 3,642,
`NOTEPAD` 2,665, `SOUND` 928.

**In this order:** code at any address, then the RAM under the I/O chips.
Neither needs an REU. The first might give some 1.5 KB in the last row, the
second some 500 bytes with one window of 30 files, more with full disks or a
large clipboard, and 695 bytes while a full-screen application runs
(the first two are estimates).

### Code at any address (to be built)

A program's code starts a page (`mem_new_code`), so before each lies a gap of
up to a page. With the three programs open these are some 1,500 bytes, the
extensions' not counted. Small blocks fill some of them; code cannot.

- The loader should not need the page: a data block does not start one, and
  is relocated by the same `relocate`, which handles low bytes and the carry
  of a `HIGH` entry. So the change is mostly the allocator's, where the
  placing on a page may become shorter.
- **Extensions keep their page:** `IEC` has code timed to the cycle, and a
  branch or an indexed read over a page's end takes one more. So a file has
  to say which it is, or its kind does.
- **To find out first:** which programs count on where a page begins (tables
  read with one high byte, `.align`, a `JMP ()` whose vector could lie over a
  page's end), and what else does (`BF_STAYS`, the debug build's checks).

### The RAM under the I/O chips as a cache (to be built)

The 4 KiB at `$D000` are used by nothing. *Memory* keeps them for menus'
save-under (which got a place in `DESKTOP`, `src/desk/overlay.s`), the list
of applications, the snapshots of windows and a cache of directories; none of
those is there. It is to be a cache only, for what frees memory elsewhere
(the user, 2026-12-29). The character set does not go there: that stays
declined.

**What goes there** (the user, 2026-12-29), in this order:

1. *The desktop's characters, while a full-screen application runs*, in 4
   fixed pages. `screen_take` copies the first 128 from `$C800`, 1 KB, before
   the application changes any; `full_end` copies them back and reverses them
   into the other half, and `look_set` does the pattern and the border, as
   now. So `FONT` is needed at boot only: its 695 bytes are not kept in the
   heap while the application runs, starting one reads no disk for it, and the
   message that it could not be read goes. Ending needs no heap and no disk.
   `font_take` and `font_build` can go to `DESKTOP`'s start code, which may
   pay for the copying (an estimate).
2. *The clipboard.* With an REU it waits there already (`XM_STASH`,
   `src/desk/clip.s`); without one it stays in the heap. It frees what was
   copied. When it does not fit it stays in the heap, as now with a full REU.
   Opening it to paste needs room in the heap, as with an REU.
3. *`FILER`'s listings*, some 16 bytes a file (an estimate): 500 for 30
   files, 2 KB for a full disk, for each window. The only copy, read a row at
   a time as it is drawn, never brought back whole. The most work: `FILER` and
   `LISTBOX` follow pointers to the names now, and `DIRECTORY` gathers and
   sorts them in the heap, so reading a disk needs the room for a moment still.

**Not `CALC64`'s bands** (the user, 2026-12-29). So the allocator's swappable
blocks do not go there, `XM_OUT` to `XM_DROP` are not needed, and nothing a
program has to save lies there.

- **What it needs:** a place taken and given back, and bytes copied in and
  out, a part at a time. Not as `KIND_MEMORY`: the RAM disk needs that kind,
  and programs take units from it, which this has not. It can be
  `DESKTOP`'s, as only `DESKTOP` itself and `FILER` use it, so the kernel's high
  area (365 bytes free) is left alone.
- **How the 12 pages left are shared** between the clipboard and the listings
  is to be settled: one large copy must not leave a listing without a place.
  What finds none stays in the heap.
- **With an REU** the clipboard goes there; the characters and the listings are here.
- **Copying** is with the chips out and interrupts off, in short pieces: at
  some 16 cycles a byte (an estimate), 64 bytes hold the interrupt up by 1,000
  cycles, 16 lines. `HOOK_FIRST` (line 97, *For the adventure game*) would
  come late by that, so a piece may have to be shorter still.
- **RESTORE:** `sei` does not stop the NMI, and its handler would read and
  write this RAM for the CIAs' registers. `nmi_hold` holds it off (*The NMI
  held off*), so a copy goes between it and `nmi_free`; whether it may be
  called while a caller holds it already is to be looked at.

Not there, as they save time and free nothing: a second copy of a directory's
listing, and libraries thrown away.

**Not `FONT` itself:** as code it would have to come back into the heap to
run, when the application ends and there may be no room. The pages for the
characters are fixed, not taken when an application starts: they could be
full then, and `FONT` would have to stay as the other way.

**Not `IEC`'s drive program** (the user, 2026-12-29), 482 bytes. Some 400
would be gained (an estimate), for 2 pages taken for good, from a main program
without `DESKTOP` too, and more code in an extension every machine needs.

### Swapping applications, to the same address (dropped)

**Dropped on 2026-12-29,** for the user's objection: applications differ in
size, so one coming back overlaps whatever was loaded there since. One click
can push two or three out, and going back to one of those pushes the first
out again; and one may have to leave while there is room enough elsewhere, as
it cannot come back at another address. Blocks that cannot leave at all come
on top (below), and it would serve only those with an REU. Code coming back
anywhere (step 9) has none of this, but needs code that moves, dropped before.
What follows is the idea as it was.

The largest gain, with an REU: from 2.7 KB (`NOTEPAD`) to 7.8 KB (`CALC64`)
for each application out. *Swapping applications* (step 9) has code come back
anywhere, which needs code that moves after loading: tried and dropped
(*Before the REU*, items 2 and 3).

**Simpler:** the code comes back to its own address, as the data block has to
anyway. No table is kept, no address set again, and no rule for programs
about what they may keep. Its handles still come back anywhere.

**When its memory is another's by then** (the user's question), the two change
places: the other is copied to the REU whole, and then the first comes back.
So of two applications in the same place only one is in memory at a time, and
each switch between them copies both. That works only when all that lies in
the place can leave it; what cannot is the unsolved part, below.

- **What it costs:** more clashes. What lies in its place has to go first: a
  handle moves, a purgeable block is thrown away, another application goes
  out. A library in use by an application that stays, or a fixed block of the
  system's (a group of master pointers), cannot; so where those are placed
  while something is out has to be designed.
- Libraries it holds stay in, or are read again and may then lie elsewhere,
  while the application keeps their addresses. So at first they stay.
- The rest of the design stands: the snapshots, who may go, when.
- **To find out first:** how often two applications clash in ordinary use.

### Weighed again

- **Segments** are built, and no application has them: `seg.s` is 620 bytes
  of `DESKTOP`. They stay, for programs with parts seldom used, as the word
  processor (preview, printing, find). `CALC64` gains too little.
- **Moving code to close gaps** stays dropped: code at any address has part of
  the gain and none of the risk. **Data that may move** likewise.
- **A kernel with parts left out** gives applications nothing: its room is not
  the heap's.
- **`FILEDLG` only while its dialog is open: declined** (the user,
  2026-12-29). `NOTEPAD` and `CALC64` hold it from start to quit, 1,216 bytes,
  and with what it needs (`DIRECTORY`, `LISTBOX`, `SCROLLBAR`) up to 4,096.
  Taken only for the dialog, Save as could fail for want of room, and the risk
  of not being able to save is too high. *Saving must not need room* stands.
- **A game as the main program** is not one of these ways. It takes the
  desktop's place for good, a program of its own on the kernel (*The kernel on
  its own*), and the desktop is never loaded back. That it has the 14 KB
  `DESKTOP` would take gives the desktop's applications nothing.

## Robustness

Planned 2026-12-26; the ending of an application (holes 1 to 4, and the
test) and the debug build built the same day. From an outside review of the
architecture (ChatGPT's, brought by the user), each point held against the
code: what was there already is under *Already there* below, what is left
is this. No new mechanism for its own sake: it makes what there is hold
when something goes wrong.

### An application ended by force

Closing and Quit wait until none of an application's code runs.
RUN/STOP+RESTORE and a crash did not: they ended it wherever it was
(`app_break`, `app_stop`), which left these holes:

1. **A request went on after its application** (built). `do_io` was left,
   but `IEC.KXT` worked on in the memory given back: `NOTEPAD` ended while
   saving, its request went on from 75 to all 500 bytes. Ended while it
   loaded a program, `FILER` could not be started again.
   `io_end` (`io.s`) forgets an owner's requests before its
   memory goes: among the replies waiting, and at the drives, by calling
   each storage extension's `begin_io` with X 0; one that has a queue
   calls `io_drop` on it. A request goes when it, or the view it replies
   to, is in the owner's memory (`mem_owner_of`); and the one `do_io`
   waited for, whoever made it (the kernel, reading a file), as the stack
   is gone. `IEC` keeps the request it works on at the head of its queue,
   lets go of the bus when that goes, and tells the drive when a file was
   being read fast. The kernel's main program ends the same way.
   The file on the disk stays as it is: one being saved is left open
   (`*SEQ` in the directory), its blocks lost until the disk is validated.
2. **The NMI came in the middle of the system's own work** (built): in
   the allocator while it cuts or moves blocks, in the desktop while it
   links views, in the kernel while it takes a library (one left `TAKING`
   was refused from then on), and in `IEC` while it reads a block fast.
   The last was shown in VICE: `FILER` ended while a block came (98 of its
   254 bytes in), the drive waited for ever to send the rest, and nothing
   more could be read from it. It cannot be mended afterwards, as the drive
   goes on by itself. So the ending waits for a safe moment (*The NMI held
   off*, below).
3. **The events for it stayed** (built). A quit asked for and not come
   round was carried out on an empty slot; and the keys in the queue, that
   which closed the error page too, went to the window that came forward:
   SPACE started the file chosen in `FILER`, `NOTEPAD` once more after it
   had crashed. An ending by force empties the queue and forgets the event
   put back; `end_app` does nothing for a slot that is free.
4. **The ending called the application's own code** (built), its views'
   `set_state` and `shutdown`, through classes in its memory. An ending by
   force calls nothing of it now, the first time either: its views are
   made invisible and taken out, the cursor is forgotten, the view in
   front made current. (Simpler than calling it once, and only not when it
   stops again; nothing is lost, as all it has goes by its owner.)
5. **What the system does not know an owner of** (built): a frame hook
   would call memory given back, and a library taken with `lib_use` while
   running kept its user for ever. The ending takes back both: *Hooks and
   libraries given back*, below.

**Tests:** `test_ending`, over the real `app.s`, allocator, libraries and
requests: an application asked to quit, its window closed, ended by force
and by the system, with a dialog open, an event waiting, a request at the
drive, answered, or waited for by `do_io`. After each, nothing of it is
left and it starts again. Each fix taken out makes it fail (but forgetting
the event put back, which the slot's check covers too). Not in it: a
segment in use, the clipboard open, handles in the REU, which
`test_segments`, `test_clip` and `test_swap` end an owner with. In VICE,
with and without an REU: `NOTEPAD` ended while saving, in a dialog and at a
BRK, then started and saving again.

### Hooks and libraries given back

(Talked over with the user and built on 2026-12-26.) An application may
have frame hooks and take libraries while it runs, as the system gives
back what is left of them at every ending, forced or not.

**No destructor.** The user's first thought was a routine of the
application's that the kernel calls when it ends. At a normal ending
`quit` is that already. At a forced one the application's code cannot be
trusted: it may be overwritten, its variables half changed, and a routine
that hangs would stop the ending itself (hole 4). So the system does it,
from what it knows.

**One call, `owner_end`** (`owner.s`, jump table, Y the owner). The user
did not like a list of clean-ups, each to be called, and in the right
order, by whoever ends a program. The kernel does them all: the frame
hooks, the requests (`io_end`), the segments and libraries (`lib_end`),
then the memory. `io_end` and `lib_end` have left the jump table. The
desktop does what is its own first (windows, timers, the clipboard).

- **Frame hooks.** The routine's address tells whose it is
  (`mem_owner_of`), so no table is needed. `hooks_end` stays a call too,
  for an ending that cannot wait for `owner_end`: after a crash, before
  the error page lets the interrupts in, as a hook that crashed would
  crash again; and before the screen is put back after a full-screen
  application, whose hook may draw on it.
- **Libraries.** The kernel remembers who has what: a byte for each of the
  12 libraries, a bit in it for each application (`marks`). The tag's and
  those of `lib_use` are the same: an application has a library once,
  however often it asks, and its ending gives back those with its bit.
  Where the *name* is tells who asks, so the desktop takes the tag's list
  for the application without saying so. The main program's uses are only
  counted; so are a library's own needs, and a segment's, though its tag
  is in the application's memory.
- **`lib_release`** of what an application does not have is ignored. It
  lowered the count before, and another's library could be thrown away.
- **Not from a hook:** it runs in the interrupt, perhaps while the heap or
  the libraries' list is being changed. It sets a flag, and the
  application calls `lib_release` in its event handling.
- **No frame hooks in a library** (the user's rule, in the guides): its
  memory is no application's, so an ending would leave the hook, and it
  may be thrown away under it. The application puts in the hook, and that
  may call the library.

**A hook that hangs** stops all interrupts, so `ticks` too. While its
application was not the active one, the machine stayed locked: the keys
asked for the end of the active one, and pressed again they were taken
for RESTORE bouncing. Now `app_nmi` looks for this first: interrupts off,
the code an application's, and the next raster interrupt waiting already
(`VIC_IRQ`), half a frame later at least. That application is ended at
once, whichever is active. A hook that does well is never that long, so a
bounce in one does nothing. A hook that hangs in a routine of the
system's it called is not found so.

**What is not covered:** a library cut short by a forced ending while it
is taking its own needs is let go, but those it had got already keep a
user, as which they were is not known.

**Size:** the kernel is 195 bytes larger than before the hooks.

**Tests:** `test_frame`, an owner's hooks taken out from between others';
`test_ending`, an application with hooks and libraries ended in each way,
a library both in the tag and taken, one given back early and too often
beside another user, a hook that hangs in the background and one that
does well; `test_segments`, a library that both a segment and its
application use. In VICE, with `tests/files/hooktry.s`: Quit, its window
closed, RUN/STOP+RESTORE, a BRK in its code and in the hook, a hook that
hangs, active or not, a library taken three times.

### The NMI held off

(For hole 2; designed and built 2026-12-26.)

**What is safe is told by where the interrupt came,** so the allocator and
the desktop's lists need no flag of their own, and nothing is added to
their work. The address it interrupted is on the stack:

- **In the application's own code:** it is ended at once. None of the
  system's work is half done then: the allocator, the loader and the
  serial bus call no application, and the desktop's lists are whole when
  it calls a view. This is the usual hang: a loop in the application.
- **Anywhere else:** the interrupted work goes on, and the application is
  ended at the first of these:
  - an interrupt (some 100 a second) that finds its code running;
  - `do_io` returning to it: one that only reads and writes in a loop
    spends almost no time in its own code;
  - `get_event`, when it is called: an application waiting in a dialog,
    or one that has nothing to do.

**The same keys again** while it waits end it wherever that is: the way
out when the system itself does not come back. RESTORE bounces, so a
second press counts only 15 frames after the first.

- **The kernel's part:** the NMI only notes the keys (`nmi_asked`), and the
  next interrupt, when it ends, goes to `MAIN_NMI` with the stack as it
  found it, C set. `nmi_later`, in place of its `rti`, has it called again,
  C clear.
  With interrupts off nothing would come: the keys again then go there
  from the NMI itself.
- **The desktop's part:** `app_nmi` looks at the address, and tells a
  second press by the time. The application is the one the event loop
  noted last (`heard`), as the windows' list may be half linked, and it is
  chosen when the keys are pressed: a load they came in may have opened
  another window by the time it is ended.
- **What a second press leaves** is cleared at the ending: the memory of a
  program half loaded, and the library being taken (let go again).

**Found while testing it:**

- **RESTORE alone broke a load,** without RUN/STOP, and always had: the fast
  loader takes four pairs of bits 12 cycles apart, and the NMI's 45 cycles
  came between them, which `sei` does not prevent. The program "could not
  be started". `nmi_hold` holds the NMI's line down through CIA 2's timer
  A while `IEC` takes a block's bytes, and `nmi_free` lets it go. A press
  meanwhile is lost: about one in three during a load.
- **The standard bus** has bits of some 60 cycles: `app_nmi` working in the
  NMI itself (250 cycles) lost some, and loads from a 1581 failed. So the
  NMI only notes the keys.
- **A drive that stops in the middle of a block** hung the system for good
  (`byte_in`). It is waited for 5 seconds now, and the load fails.

**What it does not cover:** a library's private state, when it was calling
an application or was cut short by a second press; what the allocator was
doing at a second press; and the boot loader's own fast loading, which
RESTORE can still disturb.

**What it cost:** 129 bytes in the kernel, 142 in the desktop, against some
110 thought in all.

**Tests:** `test_ending`: the keys in the application's code, in the
system's, at `do_io`, at `get_event`, twice, bouncing, with none active;
a program half loaded, a library half taken. In VICE: once and twice at
some 60 moments of a load from a 1541, once at some 10 from a 1581, in a
save, a loop, a dialog, with a menu open; each time the application ended
and the drive could be read again. RESTORE alone, 60 times in a load and in
a save: the program started, the file right to the byte.

### A build that shows mistakes

*Risks* has had the idea since the start: the system moves every block that
may move at every allocation, so an address kept too long fails at once
instead of some day. Built as a switch of `build.ps1` and `run.ps1`
(`-Debug`, which assembles the kernel with `DEBUG`); nothing of it is in
the usual build, which is the same byte for byte. The guide for programs
has what a programmer sees of it (`docs/programs.md`, *Memory*).

- **Every block that may move, moves** before each allocation (`shake`,
  `memory.s`). Compacting first, as was planned, is not enough: once the
  heap is compact it moves nothing, so most allocations would leave every
  block where it was. Each handle's block that is not locked and does not
  stay is copied to other free room instead, and marked (`BF_MOVED`) so a
  round moves it once; what it leaves is filled with `$FF`. Before that,
  whatever may be purged is purged and whatever may go to the REU goes.
  Nothing is compacted there: after a move that could put a block back
  where it was. A block with no other room to go to stays.
- **The heap is checked** before and after each call that changes it
  (`debug.s`). The jump table sends ten entries through a wrapper
  (`debug.inc`): `mem_new_block`, `mem_dispose_block`, `mem_new_handle`,
  `mem_dispose_handle`, `mem_reallocate`, `mem_set_size`, `mem_lock`,
  `mem_unlock`, `mem_dispose_owner`, `owner_end`. Six checks: the groups
  of master pointers, the blocks one after the other up to the heap's end,
  known kinds and flags, each handle's block and master pointer naming
  each other, as many of the one as of the other, no owner without code.
  A fault stops the system with the error page: the check, the block, the
  caller's address, and whether the heap was whole before the call (so
  whether the call broke it or something written since the last one).
- **Room.** The debug kernel is some 950 bytes larger, more than the high
  area has free since the kernel reads and writes whole files (2026-12-27).
  So the checks' code and texts (`debug.s`, 713 bytes) have a segment of
  their own, `DEBUG`, at `$C440`, above the pointer's sprite: the last 960
  bytes of what is heap in the usual build, which the debug build's heap
  does not take (`boot_done`, `system.s`). The start copies it there
  (`start.s`). The debug build leaves 561 bytes of the high area. Room
  was scarce before that (77 bytes), which is why the entries that only set a flag
  (`mem_set_purgeable` and the like) are not wrapped, why owners are told
  apart by their low five bits, and why a master pointer is not checked
  to lie in a group. `mem_owner_of` must stay unwrapped: the NMI asks it
  while the heap may be half changed.
- **In VICE**, reading the same from outside through the monitor was to be
  tried first, for the room. It was not: moving the blocks has to be in
  the kernel anyway, the room was there, and a check in the kernel gives
  the caller's address on any emulator and on the C64 itself.
- Moving applications' code (*Risks*) is not part of it: code stays where
  it is (`BF_STAYS`).
- **Tests:** `tests/test_debug.s` (blocks move with their contents, each
  check fails on a heap broken for it, the page names the right call) and
  `tests/test_heap_debug.s` (the allocator's stress test through the
  wrappers). In VICE the debug build ran the desktop, `FILER`, `CALC64`,
  `NOTEPAD` (typing, copying and pasting, Save as), `MEMMAP` and
  `MINESWEEPER` without a fault, and showed the page for a heap broken by
  hand.

### What the calls promise

The guides give each entry's arguments and results, how it fails, and the
rule for registers. Two things they left to be guessed are written down now
(built 2026-12-26, in the guides and on the documentation site):

- **Marks in the jump tables' lists.** **M**: the call may move or throw
  away the blocks of handles that are not locked. **R**: it may run the
  code of views, or of other programs, after which `$70` to `$FF` is lost
  and blocks may have moved too.
- **An event's life,** in one place: what is in the queue, how long `event`
  and an address in its info are good, the one place for an event put
  back, which the system uses too, and what a forced ending does.

The marks come from the sources: which entries reach `mem_compact`, and
which a class's routine or an application's. That gave more than was known:

- **A call to a drive may move memory:** `IEC` takes a block's buffer
  (256 bytes) when it opens a file fast. So `do_io`, `ext_idle`,
  `dos_status` and `dos_command` have an M. No program had an address of
  an unlocked block across one.
- **`mem_lock`** has one, for a block that has to come back from the REU.
- **Drawing** has none: `draw_view` only notes the place, and the event loop
  draws.

A new entry gets its marks with its line in the lists.

### Seeing it

`MEMMAP` shows every block, whose it is, whether it can move, what is free
and the largest piece. Built 2026-12-26, to find a leak with:

- **The REU:** how much of it is free, and how many handles' blocks are out
  in it. For the block picked, how much its owner took itself (its units)
  and how many blocks of its handles are out. Those lie in the system's
  units, so they count there. Without an REU: "No expansion memory".
- **A library's users,** at its code. One with none may be thrown away.

Handles out need nothing new: the groups of master pointers are blocks of
the heap, the only ones of the kind `BK_GROUP`. The rest took two entries:
`lib_users` (the kernel's 66th, API version 25), and `XM_OWNED` in `REU`'s
table (version 4), an owner's units, so no program reads the REU's table of
owners. `XM_OWNED` has a loop of its own: the general one took half a
second for the 4096 units of 16 MiB. `MEMMAP` asks it only when something
changed.

### Already there, or not wanted

- **Owners** for all memory, the REU's units, segments, timers, sound and
  the screen, given back together; **failures undone** in loading (a list
  of libraries is taken whole or not at all, `use_list`) and in swapping
  (`tests/test_swap.s`).
- **The allocator's rules** are written down and tested, with a stress test
  that checks the heap after every one of its random calls.
- **Libraries' dependencies:** a tag names what a library needs; it is
  taken with it, given back with it, and a circle is refused.
- **A segment** is never thrown away while it is called or held.
- **A full queue** loses the new event.
- **A stable ABI for older programs:** not wanted (the user).

### Order

1. The test of ending an application, with holes 1, 3 and 4 (built).
2. The NMI (hole 2) (built).
3. The debug build (built), before `CALC64`'s copying and pasting: that
   is where much is allocated with addresses at hand.
4. `MEMMAP` (built). The guides' marks (built).

## Idea: applications that work together

(Ideas, not decided: from design notes of ChatGPT's the user brought on
2026-12-26, held against what there is. Each needs its own design and the
user's yes.) Their main point: what makes several programs an environment
is that they work together, above all on documents.

**What the notes ask, and what there is:**

| The notes | Now | Left |
|---|---|---|
| Applications' life: states, cleaning up, a reason for the end | loading, running and ending; all an application has goes with its owner; the user is told why (*Robustness*) | suspended: *Swapping applications*. Named states only when that needs them |
| Talking to each other | the clipboard; broadcasts to the desktop's windows; `app_open`, which starts an application or tells the running one, with one byte, and a document's name beside it (built, below) | Messages between two applications: when two need them |
| Services outside the applications | the clipboard, settings, file dialogs, starting programs, libraries, documents to applications (below) | printing (*Printing: open*). No notification service: a message box does |
| Documents | file dialogs; `FILER` opens a document in its application (built, below) | |
| Requests that do not wait | `begin_io`, queues, `CM_IO_DONE`, errors, time limits, cancelling one request or all of a program's (`io_cancel`); `NOTEPAD` reads and writes its files with them (built, below) | the other applications wait in `do_io`. `IEC` stands still while a drive is busy |
| Seeing the system | `MEMMAP`: memory and the REU by owner, libraries' users (*Seeing it*) | requests out |

**1. Opening a document.** A double click on one in `FILER` starts the
application that made it, or tells the running one. It needs:

- *a name handed over*: a drive and a file name, in place of `app_open`'s
  one byte; kept by the desktop until the application has taken it, as
  the caller may go meanwhile;
- *which application*: Commodore DOS has only SEQ, PRG, USR and REL, so
  the type alone says too little when two applications save SEQ. To
  settle: by the type with one application for each, by an ending of the
  name, or by the file's first bytes (sure, but the file is opened to
  look);
- *where that is written down*: in each application's tag (only known
  once it is read from the disk) or in the settings (`SETTINGS`);
- the applications' part: opening a file they did not ask for, with
  unsaved work in the window, as their Open does.

Built: *Opening a document*, below.

**2. Loading and saving without standing still,** with what is there:
first `NOTEPAD`, as its files are small and its code is short. The window
must refuse to close and its text to change meanwhile, and a request of
its own be dropped when the user cancels. On a 1541 the gain is that the
other applications go on; the file comes no sooner, rather later.

Built for `NOTEPAD`: *Loading and saving in the background*, below; for
`CALC64` and `FILER`: *Files in parts*, after it.

**Not wanted** (the notes agree): permissions, protected processes, users,
a manager of services.

**Order, a proposal:** *Robustness* first, then opening documents (built),
then loading and saving in the background (built for `NOTEPAD`, `CALC64`
and `FILER`). The rest when something needs it.

### Opening a document

(Designed and built 2026-12-26, with the three choices at the end as
proposed.)

A double click, SPACE or File, Open on a SEQ file in `FILER` opens it in
the application that made it: started if it does not run, told if it does.
A USR file starts as before, and a PRG or REL file does nothing.

**Which application: the file says so.** A document begins with a line of
its own: `64:`, the file name of its application, a space and the version
of the format, then RETURN.

    64:CALC64 1
    A1 123.45

`CALC64` wrote such a line already, without the `64:`. A file that begins
otherwise is plain text, and goes to `NOTEPAD`. So there is no table to
keep, in `SETTINGS` or anywhere: a new application's documents open the
day it is on the disk, and a file copied, renamed or brought from another
disk still knows what it is. `64` is how
the system's other files begin too; the character after it is the kind
in a file of `RECORDS`' (`S` in `SETTINGS`), so `:` is a kind no such file
may have.

Not chosen:

- *by type, one application each*: `NOTEPAD` and `CALC64` both save SEQ,
  and the word processor would be a third;
- *by an ending of the name*: it takes some of the 16 characters, and a
  user who forgets it, or renames the file, loses the link;
- *`CALC64 1` as it is, without `64:`*: a text whose first line is
  `CHAPTER 1` would ask for an application `CHAPTER`.

**What it costs:** `FILER` opens the file, reads its first 20 bytes (the
three characters, a name of 16, the space) and closes it, before the
application opens it again. On a 1541 in VICE the application is known
after 2 to 3 seconds (102 to 151 frames from the double click); the
document is shown some 4 seconds after it when `NOTEPAD` runs, and 13 when
`NOTEPAD` has to be read too.

**The name handed over.** `app_open` keeps its one byte, which is the
document's drive (8 to 11, 16; never 0). The name goes in a variable
applications share, `doc_name`, 17 bytes at `$071F`, in the main program's
room after `clip_type`:

1. `FILER` copies the file's name there and calls `app_open` with the
   application's name and the drive;
2. a new application gets the drive in X in its `init`, as `FILER` does
   when the shell opens a drive; a running one gets `CM_APP_OPEN` with its
   owner and the drive;
3. the application asks about unsaved work, takes the name and reads the
   file.

All of it happens within `app_open`, and the question is a dialog, which
keeps every other window from getting events; so no second document can
come between, and `doc_name` may be read after the question. It is a copy,
so it does not matter that loading the application may move memory. The
desktop needs no code for it, and the jump table no entry. Only a caller
that wants a document opened writes `doc_name`; the shell's call to
`FILER` stays as it is. An application that opens no documents ignores the
argument.

**In the application** (`NOTEPAD` and `CALC64`), its Open in two parts:
asking for a name, and reading the file named. The second serves both.

- *In `init`*, with X not 0: the window opened first, then the file read,
  so that a message about the file has its window behind it. The window
  stays, Untitled, when the file could not be read.
- *At `CM_APP_OPEN`* with its owner: it takes the event, brings its window
  forward (`select`), and asks about unsaved work as Open does (its
  `valid` with `CM_CLOSE`). At Cancel, or a save that failed, the old
  document stays, with its name and drive.
- One window, so one document: the new one takes the old one's place. The
  document that is open already is no exception: it is read again.

**When it goes wrong:**

- *The application's file is not there*: `app_open`'s message, as for any
  application that cannot start. With one drive this will happen: the
  application is read from the system drive, and the user's disk is in it.
  Started first, from the system's disk, the application then opens
  documents from any disk, as it runs already. Asking for the disk, as a
  segment does, would mean two changes of disk for each document; it can
  be added when it is missed.
- *The document's disk was changed*: `FILER` shows the drive's error when
  it looks at the first bytes, as for its other work.
- *A newer format*: `64:CALC64 2` starts `CALC64`, which says it is not
  a sheet it knows, as now.
- *Too many applications, no memory*: the messages there are.
- *A full-screen application runs*: `FILER` gets no events then.

**The stack.** `FILER`'s handler calls `app_open`, which calls
`NOTEPAD`'s handler, which opens a dialog with a loop of its own and then
writes to a drive. Measured in VICE, the stack painted before: 55 of its
256 bytes are left at the deepest, an unnamed text saved through the file
dialog before the document is read. The same from the system menu's Quit
leaves 113. `CALC64` told of a sheet leaves 73 when it asks, more when it
works out the formulas. That is enough, but the guides say to keep what
runs there shallow. Were it to become too little, the application would
note the document and open it from a command it posts itself.

**What it costs in bytes,** in the files as packed: `FILER` 158, `NOTEPAD`
56, `CALC64` 50; nothing in the system. Sheets saved before are not read
any more, until their first line gets its `64:` in `NOTEPAD`.

**Tests.** `test_filer`: first lines of each shape, and what `app_open` and
`doc_name` then get. `test_notepad` and `test_calc64_open`: started with a
document and without; told of one with changes, for each answer; a file
that is not there; another's owner. In VICE, both applications: started
and told, and Yes at the question (No and Cancel with `NOTEPAD`); from
drive 8, from a second 1541 and (`NOTEPAD`) from the RAM disk; a file whose application is not on the disk;
`CALC64` ended with RUN/STOP+RESTORE while its question was open, after
which `FILER` opened another document in `NOTEPAD`. Not tested: real
drives, a disk changed in between.

**The user's choices:**

1. *The first line* names the application.
2. *A SEQ file without such a line* opens in `NOTEPAD`. Binary files are
   SEQ files too; `NOTEPAD` shows those as nonsense, but changes nothing
   unless the user saves.
3. *One drive*: the message, and the application started first; no box
   that asks for the disks.

### Loading and saving in the background

(Built 2026-12-27 for `NOTEPAD`, twice. The first build had `NOTEPAD`
hand four requests to the drive and work out the result, and kept the
waiting call for the save before a window closes. The user's objection:
a file in the background is one kernel call pointed at a buffer and an
event when it is done or failed, and it is only worth having if the
waiting way goes. So the kernel got `read_file` and `write_file` (one
call at first, `begin_file`, with the command in the block; two at the
user's choice, as the names say what is done), `NOTEPAD` was rebuilt
on them with no waiting call left, and the serial bus extension no longer
stands still for a busy drive. No interrupt does the work, the user's
choice: it is done in the idle time of the event loop. Along the way the
kernel got `io_cancel`, the user's idea: the call that drops a program's
requests takes the one to cancel, and without one cancels all; and the
desktop reverses the blinking cursor's cell itself, where it drew the
cursor's whole view.)

**What the user sees.** Open and Save come back at once. The window's
title says `Reading...` or `Saving...` until the file is done, and its
name after; the other windows work meanwhile. Until then the text takes
no keys, clicks or paste, the File menu's four commands are grey, and the
window does not close: Quit from the system menu is refused without a
question. RUN/STOP stops a file that is being read, at once. *Save the
changes?* answered with Yes saves in the background too, and what was
asked for (the window closed, `NOTEPAD` ended, another file opened, a
document from `FILER` taken) follows when the text is saved; when it
could not be saved, the box says so and the window stays. What went wrong
is said in a box once the window has the focus: at once when it is the
one in use, else when it is brought forward; what follows a save waits
for the focus the same way.

**The kernel's calls: `read_file` and `write_file`** (jump table,
entries 67 and 68, `API_VERSION` 29; `src/io/dos.s`). The program fills
in a *file block* (`sdk/request.inc`, macro `FILE_BLOCK`): a request with
the drive, the buffer and its length and the view to tell, and behind it
the name (a pointer, up to 16 characters) and the type (`S`, `P` or
`U`): 22 bytes. `read_file` reads the file into the buffer, `write_file`
writes the buffer as the file; each notes in the block's `RQ_COMMAND`
which it is and returns at once, and the two are one routine from there
on. When the
file is done or could not be, the view gets `CM_IO_DONE` with the block:
`RQ_ERROR` says which and `RQ_ACTUAL` how many bytes. The program holds
no request of its own, waits for nothing and measures no time.

- *What the kernel does.* It makes the name the drive wants in its status
  buffer (`@0:` before it for a file that is written, the type and `R` or
  `W` after) and hands four requests to the drive's extension at once:
  its own open on unit 14, the block itself, its own close, and its
  status request on unit 15. Nothing of another program comes between
  them, which the fast loader needs: it does not know of files open on
  the drive. The extension's reply for the block is held back; when the
  status is in, the idle work (`file_work`, from `ext_idle`) works out
  the result and tells the view.
- *The result.* `IO_OK`; `IO_NO_FILE` (the drive's status 62);
  `IO_DRIVE` (any other status from 20 on: a full or protected disk);
  `IO_TOO_LONG` (a read that filled the buffer with the file going on:
  both storage extensions end a read that got the whole file with
  `IO_END`, so no byte more is read to find out); or what the bus said
  (`IO_NO_DEVICE`, `IO_TIMEOUT`).
- *One file at a time.* A second file, of any program, waits in
  a queue and is begun the idle time after the first was told. The
  status call that waits (`dos_status`, which `FILER` and the others
  use) waits until no file is in flight: the status buffer and unit 15
  are the file's until then.
- *A drive that does it at once* (the RAM disk, or no drive at all): the
  result is worked out inside the call, `RQ_DONE` is 1 when it
  returns, and the event comes at the loop's next turn. `NOTEPAD` leaves
  its title alone then.
- *Cancelling.* `io_cancel` takes a file block as it takes a request. A
  file that waits is not begun; one in flight is left where it is, and
  the kernel's close and status still run, so the drive has no file left
  open. Neither is told of. A program that ends has its files dropped the
  same way (`file_drop`, from `io_end`).
- *Two rules for programs.* The buffer must not move while the file is in
  flight (a handle is locked), and a block is not begun again before its
  program was told of it.

**`NOTEPAD`** has one file block and no waiting call. `start` locks the
text's handle, points the block at it and calls `read_file` or
`write_file`; `io_done` takes the reply. For a read the old text goes first, after the question
about its changes, and the handle is made as large as the largest free
block allows (`mem_largest`), up to the 3,072 bytes a text may have; it
is shrunk to the file's length after. A file that is not there leaves an
empty Untitled text.

- *The save that is offered.* `valid` has to answer at once whether the
  window may close, and a save is not done at once: so Yes starts the
  save, answers no, and notes the command that asked (`then`:
  `CM_CLOSE`, Quit, Open, or the document `FILER` sent). When the text is
  saved and the window has the focus, `NOTEPAD` sends itself that
  command; the text is unchanged by then, so no question comes. A save
  that fails forgets the command.
- *RUN/STOP while a file is read* cancels the block, lets the handle go,
  drops what was read, and the window is empty and Untitled at once, with
  no event to wait for. **A file that is written is not stopped:** its
  start would be on the disk in the old file's place.
- *The File commands* are disabled in the set in force while the window
  is selected, else in the window's own set, which is loaded when it is
  selected again.
- *A box only with the focus.* A reply is delivered wherever events are
  waited for, in another application's dialog too. `NOTEPAD` takes the
  result there, but keeps what it has to say, and the command that
  follows a save, until its window has the focus and gets an event: the
  desktop has one message box, and the stack may be deep there.

**The serial bus extension no longer stands still.** A 1541 that makes a
file, closes one or stores a sector does not take the next byte for up
to some seconds, and `IEC` waited for it inside the idle work with the
desktop standing still: 13.1 of a save's 17.4 s. Now `send_byte` offers
the byte for some 4 ms and says `NOT_READY`; the extension leaves the
bus as it is and comes back to the same step the next idle time
(`retry`; `state` says which step), for as long as a drive may take
(`ROUNDS` times `PATIENCE` ticks, 15 s). Reading already worked so: the
C64 looks whether the drive has its next byte for up to 4 ms (`MOMENT`),
which makes a piece of 8 bytes take 20 ms, the bus's own speed. Only a
file's last byte is waited for, and all of reading fast (programs), where
the caller waits anyway.

- *An answer that comes late.* The byte is offered by letting CLK go for
  a moment. A drive that sees it at the very end of the last moment lets
  DATA go just after the C64 stopped looking, and then waits for the
  bits. When the extension came back, DATA let go looked like no drive
  at all: a save in the debug build ended with `IO_NO_DEVICE` after
  2,097 of 2,543 bytes. `send_byte` now notes that the byte was offered
  (`offered`): DATA let go then means the drive is ready, and the bits
  are sent. A step under ATN that comes back starts with its first byte
  again, which a drive that answered takes as one more command byte.
  With the moments made five times shorter, so that every byte is
  offered more often, a save failed at its first byte without this and
  goes well with it.

**The desktop's event loop.** `get_event` draws the dirty parts before
the extensions' piece of work, where it drew them after: the title that
says a file is written shows before the bus has its turn.

**Stopping a request: `io_cancel`.** The kernel dropped all of a
program's requests when it ends (`io_end`), and no single one. Now
`io_cancel` (jump table, entry 66) takes a request and cancels that one,
wherever it is: in an extension's queue, being worked on, or done and
not yet told of. No reply comes for it, and its `RQ_DONE` stays 0.
Without a request (X 0) all of the owner in Y go, which is what
`owner_end` does.

- *One way for both.* `io_drop`, which extensions call for their queues,
  took out the requests in an ending owner's memory and the one `do_io`
  waited for. A single request is cancelled as that one: the kernel
  notes it as waited for, with an owner no block has. So `io_drop` and
  the extensions are unchanged: `IEC` lets the bus go when the request it
  worked on is gone, as it did. 19 bytes in the kernel.
- *None is waited for after.* That is cleared when the call ends, also
  after a program was ended by force inside `do_io`, where it was left
  standing until the next `do_io`.

**What it gives on a 1541,** measured in VICE as turns of the event loop
(each one event, or one round of idle work) on the emulator's clock, with
a file of 2,541 bytes, near the longest a text may be:

| | waited for (one `do_io`) | in the background |
|---|---|---|
| read | 10.1 s, the desktop standing still | 10.6 s in some 800 turns |
| saved | 17.0 s, standing still | 17.3 s in some 1,960 turns |

- *The longest turn* is the first, 0.42 to 0.44 s, and it is the
  desktop's: the window drawn again as the dialog closes or the title
  changes (0.41 to 0.43 s), with 0.02 s of the extension's. After it no
  turn of a save takes more than 0.03 s, and none of a read more than
  0.11 s (the text drawn when it is there). So the pointer, the menus
  and the other windows answer all through a file.
- *Against waiting:* 5 percent more on a read and 2 on a save, the
  desktop's own turn of the loop between pieces.
- *A file that is not there:* the box after 2.4 s.
- *RUN/STOP* two seconds into a read: the window is free at once, the
  kernel has closed the file 0.8 s later, and the file is read whole
  after it.
- *The save before Quit,* answered with Yes: 15.2 s in the background,
  then `NOTEPAD` ends.
- *The RAM disk:* a text saved, read back, and a file that is not there,
  each done inside the call; the title never changes.

**The cursor's blink: `cursor_at`.** `blink` called `draw_view` for the
view with the cursor: all of it marked, and drawn through its class at
the next turn. A text view draws every row for that, one cell of which
changes: 0.12 s for an empty text and 0.29 s for a full window of it, of
every 0.4 s, which made the first build's files half again as slow as
waiting. Now the desktop reverses that cell on the screen itself, and the
view is not drawn:

- *The view tells where its cursor is.* In its draw it calls `cursor_at`
  (the desktop's jump table, entry 66) with the column and row of the
  cell, in its own coordinates, or with `OUT_OF_SIGHT` as the row when
  the cursor is not shown (scrolled away, or text is selected). It tells
  in both halves of the blink. From a view that does not have the
  blinking cursor the call does nothing, so a draw need not ask.
- *What the cell must be.* While `cursor_on` is 1 the draw shows the cell
  reversed from what it is without the cursor: bit 7 of its code changed,
  the colour the same. The input line, `NOTEPAD`'s text and `CALC64`'s
  input row all did.
- *The blink* (`flip_cell`, draw.s) runs `paint` for the view with the
  paint area that one cell, so the clip, the owners and the list of views
  in front are worked out as for any draw; in place of the view's draw,
  the cell is read from the screen and written back reversed through the
  mask. A cell under a window in front is left; one under a shadow stays
  as the shadow shows it.
- *A view that never tells* is drawn whole for each blink, as before
  (`tests/demo.s` does). `cursor_start` forgets what was told.
- *Why not a dirty cell drawn by the view.* That was built first: the
  blink marked the one cell, and the text view drew only the rows asked
  for. A blink then took 31 ms with an empty text and 96 ms with the
  cursor in the last row of a full window, as the view passes over every
  line above the cursor to find it; and each view with a cursor needed
  such code, 86 bytes in `NOTEPAD`.

A blink takes 4 to 8 ms now, wherever the cursor is (116 to 290 ms
before): in `NOTEPAD`'s text, in a dialog's input line and in `CALC64`
exactly one cell of the screen changes. It costs 124 bytes in the
desktop, 13 in `NOTEPAD` and 5 in `CALC64`.

**What it costs.** The kernel 378 bytes for the two calls and what goes
with them (more than the 200 to 250 first reckoned; 13 of them for two
calls in place of one) and 19 for
`io_cancel`: the system is 10,015 bytes, 7,775 packed, and 807 bytes of
the kernel's high area are free (1,191 before the file calls). The debug
build no longer fitted there with them; its checks moved out of the high
area (*A build that shows mistakes*). `NOTEPAD` is 4,097 bytes on the
disk (4,298 with its four requests, 4,014 before any of this) and has 63
bytes fewer variables. `IEC` 3,979 bytes on the disk (3,877 before it
stopped standing still). The desktop 124 bytes and 2 of variables, all
for the blink; `CALC64` 5. With `FILER`, `CALC64` and `NOTEPAD` 4,811
bytes are free, the largest piece 2,908. While a file is read the text's
handle takes up to 3 KB of what is free. Two jump table entries are
left before the status buffer.

**Tests.** `test_file`, new, 224 checks of the kernel's part with a
scripted drive in the extension's place: the four requests, their order,
drive and unit; a block read, written and read again, the call saying
which; each result (a status of 62, of 26, an error at the
open, in the data, at the status; a read that ends, one that fills the
buffer); the names made, with and without `@0:`, 16 characters and
more; two and three files in turn, of two drives; a drive that does it
at once; `dos_status` waiting for a file in flight; cancelled while it
waits, in flight and done; an owner that ends. Fifty-one ways of
breaking the kernel's code each fail a check; one found a real mistake,
a status of 62 that could fall through to the data's error.
`test_notepad`, reworked, with stand-ins for the two calls: a slow drive
while reading and while saving (the title, the text held, the commands
in both sets, keys, paste and clicks not taken, close and quit refused);
the reply; each result and its box; the save before closing, before
Quit, before Open and before a document, with a named and an unnamed
text, the command sent once the text is saved and not after a save that
failed, and waiting for the focus; RUN/STOP while reading, while saving
and with no file, and a reply that comes after it; a file done at once.
Fifty-seven ways of breaking `NOTEPAD` each fail a check. `test_view`, 28
checks of the blink, fifteen ways of breaking it each failing one.
`test_ending`: one request cancelled at the drive (the first, one in the
middle, the only one, one that is not there), one done and not told of,
all of an owner's, and that another's stay whatever Y holds; five ways
of breaking `io_cancel` each fail a check. All 46 unit tests pass.

In VICE with a 1541, on the final code: a file that is not there; the
long file read; two letters typed and the text saved; RUN/STOP two
seconds into a read and the file read again; a letter typed, Quit, Yes;
the file on the disk read back with c1541 and the same as what was
typed; the three applications started together, `CALC64` ended and
started again. With an REU and the RAM disk: saved, read back, a file
that is not there. The debug build: started, the long file read, changed
and saved, the file on the disk right (run before the last three lines
of the bus code changed). Not tested: real drives, a 1571 or 1581, a
disk that cannot be written or is full, a disk changed in between, two
programs with a file each, the depth of the stack at the box (114 to 121
bytes below the main loop with the first build).

**Left.** `FILER` and `CALC64` followed (*Files in parts*, below).
`EXTMANAGER` and the directory and records libraries still wait for
their files. With those on `read_file` and `write_file` the kernel's
waiting call could go. A window whose title changes is drawn whole, 0.4 s
for a full text: the longest turn there is.

### Files in parts: `CALC64` and `FILER`

(Built 2026-12-27. The user's direction: `read_file` and `write_file`
read and write a file in parts, as `fopen`, `fseek` and `fread` do; that
is the kernel's work, and the program only decides which part. `FILER`
first copied a file whole through memory; the user met its box about
memory with a large file and asked for the copy to go in blocks, so the
kernel keeps two files open at a time.)

**A part of a file.** The file block has a byte more, `FL_MORE` (23
bytes), and the request's `RQ_POSITION` counts: the part is the
`RQ_LENGTH` bytes from `RQ_POSITION` on. With `FL_MORE` 0 the call is as
it was: the file is opened, the part read or written, the file closed
and the status read, and the program told.

- *More to follow* (`FL_MORE` not 0): the file stays open after the
  part. A read is told `IO_TOO_LONG` while the file goes on and `IO_OK`
  at its end, which closes it; a part written is told `IO_OK`, and the
  last one is the part written with `FL_MORE` 0. The kernel moves
  `RQ_POSITION` on past the part, so the same call with the block as it
  is gives the next one.
- *Another place.* A part further on: the bytes between are passed over,
  40 at a time into the status buffer. A part before where the file
  stands: the file is closed and begun again. A file is written from its
  start to its end only: a part elsewhere ends it with `IO_BAD_COMMAND`.
- *What ends a file.* An error, a read that reaches the end, a part
  without `FL_MORE`: the file is closed and the drive's status read
  before the program is told, so a full or protected disk shows in the
  part that met it.
- *A file left open.* `io_cancel` with the block closes it, and tells no
  one. A program that ends has its open files closed the same way: the
  place is marked (`file_drop`), and the idle work closes it.

**Two files open at a time** (`FILES_MAX`, `src/io/dos.s`). Each open
file has a place: where it stands (4 bytes), its block and its drive, 7
bytes; the first place is channel 14, the second 13 (a program's own
channels are 0 to 12). One file is worked on at a time. All that is
asked for waits in one queue, new files and the next parts of open ones
alike, and goes in that order. A new file that finds both places taken
goes to the queue's end again until a file is closed; the parts of the
open files pass it. `dos_status` waits only for the file being worked
on, not for one that is open.

- *Why two.* A copy reads one file and writes another in turns. `FILER`
  is the one program that holds two, and it copies one file at a time.
- *The limit.* A third file waits until one of the two is closed. Two
  programs that each held a file open and each wanted a second would
  wait for ever. Only a second `FILER` can do that now (*No second
  `FILER`*, below).

**The serial bus extension.** Reading fast (an application's file, with
the drive program) takes the buffers of the drive's DOS, an open file's
among them. `IEC` notes, per drive and channel, the files the kernel
has open (`IO_OPEN` and `IO_CLOSE` on channels 13 and 14), and reads
the usual way while there is one: an application started from that
drive meanwhile is read about twice as slowly (`CALCULATOR` in 9.4 to
10.6 s, 5.2 s with no file open).

**`CALC64`** reads and saves a sheet in parts of 256 bytes through one
buffer. Read: each part's lines go into the sheet as it comes, and the
next part is asked for; a line that ends in the next part waits in a
buffer of its own (`line`). Saved: a part is filled with cells' lines and
written, the last with `FL_MORE` 0. The window behaves as `NOTEPAD`'s:
the title says `Reading...` or `Saving...`, the sheet takes nothing, the
File commands are grey, the window does not close, RUN/STOP stops a
read, and what was asked for follows a save that was offered.

- *The mistake VICE found.* The half line was first kept in `text`,
  which every draw of a cell uses: an application started during a read
  made the window draw between two parts, and a cell was lost (the sum
  showed 158066 for 158280). The test's stand-in for the kernel now
  fills `text` between parts.

**`FILER`.** A document's first bytes are read with `read_file` (a
buffer of 20 bytes; `IO_TOO_LONG` is the usual answer). A file copied to
another drive goes through two file blocks and one block of 254 bytes of
memory: a part read, the same part written, in turns, each step when the
window is told of the one before. The file may be any length. The
window's title says `Copying...`; no window of `FILER`'s closes
meanwhile and no second file is copied (a box says so). At the end, or
when a part failed, both blocks go to `io_cancel` (which closes the one
still open), the memory is given back, the other drive's window is
listed again, and a box says when the file could not be read or
written.

- *Told, not looked up.* `FILER` goes on with a file when its window
  gets `CM_IO_DONE` with that block, not when the block's `RQ_DONE`
  reads 1: the kernel marks a block done when it queues the reply, and
  other events may come before the reply does. A block begun again by
  then would be in two queues. (The first build looked the byte up.)

**The desktop: a window without a command set** has every command while
it is selected (`switch_commands`, `src/tv/window.s`; 3 bytes). `NOTEPAD`
and `CALC64` turn their File commands off in the set in force while a
file is under way. A window with no set of its own that was selected
then kept those off, and they are its own commands by number: `FILER`'s
Copy is `CALC64`'s New. With `CALC64` saving, `FILER`'s Copy did nothing,
and stayed so until `CALC64`'s window had the focus again. Found in
VICE, with the copy begun during a save.

**Measured in VICE,** two 1541s (drives 8 and 9), the emulator's clock,
as turns of the event loop:

| | in all | the longest turn |
|---|---|---|
| `CALC64`: a sheet of 1,867 bytes read | 12.7 s (12.4 s waited for, in one turn) | 1.35 s |
| the sheet saved under a new name | 11.9 s | 0.48 s |
| saved over a file | 14.8 s (13.6 s waited for) | 0.48 s |
| `FILER`: 2,541 bytes copied to drive 9 | 19.0 s | 0.46 s |
| 20,310 bytes (80 blocks) copied to drive 9 | 101 s | 0.55 s |
| 20,310 bytes to the RAM disk, and back to drive 9 | 65 s, 69 s | 0.24 s |

- *`CALC64`'s long turns* are its own: a part's lines made into cells
  (nine turns of 0.2 s and more in a read, 4.7 s together), the sheet
  worked out at the end.
- *Every copy* was read back with c1541 and is the file, byte for byte.
- *A protected disk:* the box after the first part. *A disk with 30
  blocks free:* the box after 7,620 bytes; the file read is closed, the
  memory given back. The drive leaves the unfinished file in its
  directory, as a 1541 does.
- *Three files.* A sheet saved while a file is copied, or read, or the
  copy begun during the save: the third file waits for a place (the
  copy's second file until the save is done, 15 to 19 s; the sheet's
  read until the copy's first file is closed), and all come out right.
- *RUN/STOP* a second into a sheet's read: an empty sheet at once, the
  kernel has closed the file 18 turns later. A file that is not there,
  and one that is no sheet: the box, and no file left open.
- *`NOTEPAD`,* which reads and writes whole files: a text opened from
  `FILER`, changed and saved (17.3 s), the file on the disk right.
- *Memory:* `FILER` alone leaves 21,276 bytes; with `CALC64` 8,630; with
  `CALC64` and `NOTEPAD` 4,713, which a sheet of 243 cells or a text of
  2.5 KB no longer fits: each says so, keeps what fitted, and the kernel
  has no file left open.

**What it costs.** The kernel 426 bytes: 287 for the parts and 139 for
the second open file. The system is 10,441 bytes, 8,090 packed, and 365
bytes of the kernel's high area are free. No jump table entry is new
(`API_VERSION` 30 for `FL_MORE`). `IEC` 71 bytes (4,050 on the disk).
`CALC64` 311 bytes on the disk (9,296): 192 of code, 37 of texts, 17 of
variables. `FILER` 256 (2,962): 144 of code, 123 of texts, 42 of
variables. The desktop 3 bytes.

**Tests.** `test_file`, 796 checks: parts read and written, the place
moved on, a part elsewhere, a file cancelled or left by its owner, two
files in turns on their drives and channels, a third that waits, an
open that fails beside an open file; 106 ways of breaking the kernel's
code each fail a check. `test_calc64_file`, new, with stand-ins for the
two calls; 148 ways of breaking `CALC64`'s file code each fail one of
its tests. `test_filer`, 194 checks: the copy's turns, each failure, a
file of one part, of one byte more, an empty one, and a block marked
done before the window is told; 115 ways each fail a check.
`test_commands`, new, 24 checks of the commands in force as windows are
selected. All 48 unit tests pass; the debug build links (11,387 bytes).

Not tested: real drives, a 1571, a disk changed in between, the debug
build in VICE.

**A copy on the file's own drive, and a 1581** (2026-12-27, after the
above: the user asked for both to be tested).

- *What the test found.* `FILER` had the drive copy a file on its own
  drive (`C0:new=old`) and waited for its status. `IEC` gives a busy
  drive 15 s (`ROUNDS` times `PATIENCE`), and a drive's own copy takes
  longer for all but the smallest files: 8 blocks about 9 s on a 1581,
  more than 15 s on a 1541. So the desktop stood still for 15 s and a
  box said "The drive does not answer." while the drive went on
  copying; with 80 blocks on a 1581 the directory read after the box
  waited 13 s more and came back empty. The copies themselves came out
  right. This was so before the files in parts, which did not touch it.
- *Now* a copy on the file's own drive goes as one to another drive
  does: read and written by the kernel a block at a time, both files
  open in the one drive (channels 14 and 13). The `C` command is no
  longer used. Under the file's own name there is nothing to copy, and
  the kernel's write would replace the file being read: a box says "The
  copy needs another name." `FILER` 38 bytes (3,000 on the disk).
- *Measured* in VICE. The desktop works throughout; the longest turn is
  the directory read again at the end, 3 to 4 s.

  | copied on its own drive | 1541 | 1581 | RAM disk |
  |---|---|---|---|
  | 1,867 bytes | 25.1 s | 21.7 s | |
  | 2,541 bytes | 29.4 s | 24.3 s | 0.3 s |
  | 20,310 bytes (80 blocks) | 170 s | 198 s | 1.4 s |
  | 35,550 bytes (140 blocks) | 290 s | | |

  That is 2.1 s a block on a 1541 and 2.5 s on a 1581, against 1.3 s to
  another drive: the drive goes from one file to the other for every
  block. Copying several blocks at a time would save part of that, for
  more memory (not built). Every copy read back with c1541 is the file.
- *With something else under way:* `CALCULATOR` started from the same
  1541 during a copy (up 7.9 s later, read the usual way; the copy
  right); `CALC64`'s save on that drive begun first, the copy's read
  taking the second place and its write waiting for the save's end (47 s
  for both, both right); a disk that fills up (the box after 70 blocks,
  the file read closed, no file left open).
- *A 1581,* as the drive the system starts from and as the second one.
  Copies between two 1581s, from a 1581 to a 1541 and back: 2,541 bytes
  in 17 to 19 s, 20,310 in 99 to 109 s, each read back the same, one of
  them under a name typed in the dialog. `CALC64`: a sheet read (10.7
  s), saved under a new name (6.9 s), read back the same, saved over
  the file (7.9 s). `NOTEPAD`: a text read, a line typed, saved (9.9
  s), the file on the disk right. Three files at a time: a copy to drive
  9 with `CALC64`'s save begun meanwhile (24.9 s, both right).
- *Found beside it, and left:*
  1. Delete waits for the drive's `S` command as the copy did. A 1541
     takes over 15 s to scratch a file of some 80 blocks and more that
     it wrote itself (one of 140 blocks: the box "The drive does not
     answer." after 15.3 s, the file deleted all the same). A 1581 takes
     3.7 s for 80 blocks.
  2. The copy dialog keeps the control used last. After a drive was
     picked there with the mouse, what is typed the next time does not
     reach the name's line until that is clicked.
  3. A copy that fails on a full 1541 leaves an unclosed file, as a 1541
     does; deleting it leaves its blocks taken until the disk is
     validated, for which `FILER` has no command. (Ended by *Room on the
     disk*, below.)
- *Tests.* `test_filer`, 231 checks: the dialog left with OK on the
  file's own drive, with the file's name, its start, a longer one, one
  that differs in its first or last character, none, and a whole copy
  there. 17 ways of breaking the new code each fail a check, and the
  115 earlier ones still do. All 48 unit tests pass.

**Room on the disk, and `FILER`'s copies in a window** (2026-12-27,
after the above. The user called the unclosed file a major fault, to be
ended without a validate, by looking at the disk's room before a copy,
and in the kernel extension; then asked for an indication of a copy
under way, one of the copies having left a stray blinking cursor.)

- *The fault.* A 1541 takes the next block as soon as one is full. Out
  of blocks it says 72 and lets the file go as it is: not closed, its
  blocks taken, and a delete leaves them taken until the disk is
  validated.
- *Room is looked at before a file is opened,* by the drive's
  extension, as it alone knows its device. The kernel's open of a file
  of `read_file` or `write_file` has the file block's address in
  `RQ_FILE` (the open's `RQ_POSITION`; 10 bytes of the kernel). `IEC`
  (`ask_room`) puts three requests of its own before the open of a file
  to be written on units 13 and 14: the listing `$0:` with a name no
  file has, read and closed, which gives the blocks free. The most a
  file may have is 254 times that, less one (a file of 254 bytes takes
  two blocks), less what a file written on the kernel's other channel
  to the same disk still has coming. A file that takes more is refused
  with `IO_FULL` (8), nothing sent, a file of that name as it was. What
  a file takes: `RQ_LENGTH` when it is written whole, `FL_ROOM` (new,
  two bytes of the file block, in pages of 256 bytes) when in parts; 0
  there: all there is, and the part that would go past it is not sent
  (`write_part`), so the drive never runs out halfway. A file that
  replaces another needs its room beside it on a serial drive.
  `RAMDISK` looks at its free pages the same way (`open_write`), and
  counts those of the file replaced. The file block is 25 bytes;
  `API_VERSION` 31.
- *The programs.* `NOTEPAD` writes whole files, so its length is the
  room. `FILER` gives a copy the file's blocks from its directory.
  `CALC64` counts its sheet's parts first (one pass over the sheet,
  which the desktop waits for). Each says "There is no room on the
  disk." and nothing is written. A program's own `IO_OPEN` is not
  looked at.
- *The stray cursor.* A dialog ended with RETURN in an input line left
  the line's cursor blinking where the dialog had been: `remove`
  (`src/tv/group.s`) took a view that still was its owner's current
  one off the screen without telling its views that the focus was
  gone. It tells them now, when the view was visible (an application
  ended by force is called for nothing). The desktop 16 bytes.
- *Copies in a window.* `FILER` keeps a list of the copies asked for
  (`jobs`, four at most; a fifth gets "No more copies can wait."). The
  list is the filer's, not the window's. One copy goes at a time, the
  first one; the others wait and follow in the order asked for, through
  the one block of memory taken with the first. A window titled
  Copying, under the place of the drives' windows, shows each copy's
  name and a bar of eight cells, or "waiting", or "stopping". The bar
  needs no multiplying: each block written adds eight to a sum, and
  each time the sum holds the file's blocks a cell is full. The window
  is no modal one: the other windows work, and the copies go on behind
  them.
- *Cancel is for all of them,* one button at the window's bottom right
  (the user: one a file, or one for all at the bottom; with one for all
  it is a dialog and needs no close box). Under four rows it does not
  fit: the window has the screen's last six rows, and a button with its
  shadow takes two. Cancel drops the copies that wait and stops the one
  that goes at its next block; that one is closed and taken off its
  disk again (`S0:` and its name). The window has no close box and
  File's Close leaves it; it closes by itself when the last copy is
  done or stopped. Until then no drive's window closes and `FILER`
  does not end.
- *Found on the way:*
  1. A 1541 that closes a file with nothing in its last block goes back
     to the block before, and keeps the one it had taken, in no file,
     until a validate. So a copy that is stopped is closed with a last
     part of one byte, not of none. The drive does the same to any file
     of exactly so many full blocks, whoever writes it: 762 bytes
     written from BASIC (`OPEN`, `PRINT#`, `CLOSE`) left 660 blocks
     free, 661 after a validate. Nothing the computer can do about
     that one.
  2. `close` does nothing for a window without `WF_CLOSE`, which also
     draws the close box. The copy window has the flag only from the
     moment it is to close; that also keeps it from closing twice when
     its views tell it of the focus they lose.
  3. `test_filer` reported a failure with its count of checks, and a
     break that cleared the test's own variables left that at 0: a
     pass. A failure is never 0 now.
- *Measured in VICE,* two 1541s unless said, every file read back with
  c1541 and the blocks free compared before and after a validate (equal
  each time, but for the drive's own block above):

  | | |
  |---|---|
  | four copies asked for in a row, two to the other drive and two on the files' own (20,310, 2,541, 1,867 and 2,541 bytes), a fifth refused | 156 s, one after the other; the window closed by itself; each file the same as its original |
  | Cancel before a block was written | the window gone after 3.1 s; the disk empty, 664 blocks |
  | Cancel with one copy at three cells and two waiting | all gone; the disk empty, 664 blocks |
  | one copy done, the next stopped | the first is the file; the second gone after 6.9 s |
  | the same between two 1581s | 3,160 blocks before and after |
  | a disk with 20 blocks free, three copies | the one of 80 blocks refused, the other two written, 1 block free, no unclosed file |
  | to the RAM disk: 2,541 bytes; 20,310 stopped; 2,541 back to a 1541 | 10.8 s; gone after 2.8 s and not in its directory; 12.5 s, the file the same |
  | `CALC64` and `NOTEPAD` saving to one 1541 at once, 100 blocks free | 29.3 s for both, both right |
  | the same with 10 blocks free (files of 8 and 3 blocks replaced) | the sheet saved; the text refused, its file as it was; saved alone afterwards |
  | RETURN in the copy window; File's Close there | Cancel; nothing |

  The room looked at costs a 1541 two to three seconds for each file
  written.
- *What it costs.* `IEC` 827 bytes on the disk (4,877; 3,836 in memory),
  `RAMDISK` 173 (5,776), `FILER` 606 (3,606; 4,294 in memory), `CALC64`
  61 (9,357), `NOTEPAD` 21 (4,119). The system is 10,451 bytes, 8,090
  packed as before, and 355 bytes of the kernel's high area are free.
  The 1541 disk has 311 blocks free.
- *Tests.* `test_filer`, 437 checks written out (204 before): the
  copies asked for, their turns, a fifth, Cancel at every stage, the
  window opened, kept and closed once, each failure. Of 195 ways of
  breaking the copy code 194 fail a check; the one left is the carry of
  an address sum that needs the list to lie across a page. `test_file`
  (the block with the open), `test_ramdisk` (the pages, a file
  replaced), `test_calc64_file`, `test_notepad` and `test_view` (the
  focus told) have their checks. All 48 unit tests pass.
- *Left:* a Cancel button for each copy (not built: four more buttons
  and their code). The box after a copy that failed does not name the
  file, and comes with the next key or click in one of the filer's
  windows. A copy that fails halfway leaves what was written, and one
  stopped that was to replace a file leaves neither (both ended below).
  A document opened from `FILER` waits for the copy under way, as two
  files are open.
  Taking a stopped copy off its disk waits for the drive.

**Commands that are not waited for, and copies under a name of their own**
(2026-12-27, after the above: what it left.)

- *The kernel's call.* `write_file` with a request on `UNIT_DOS` (15) is
  a command to the drive. It waits its turn among the files, takes
  neither of their two places, and is sent as it is; then the drive's
  status is read. A drive still at work answers that with `IO_TIMEOUT`
  after 15 s and is asked again, 20 times at most (some 5 minutes). The
  status goes where the command was. `API_VERSION` 32; 97 bytes of the
  kernel and 8 of its variables. The waiting `dos_command` is as it was.
- *`FILER`'s Delete and Rename* use it: the busy pointer shows, the
  desktop goes on, one command at a time, and no drive's window closes
  meanwhile. A file of 140 blocks deleted on a 1541: 27 s to the new
  list, with no "The drive does not answer."
- *A copy* is written as `UNFINISHED COPY` and gets its name when it is
  whole (`R0:`). When the drive says 63, there is a file of that name:
  that one is deleted (`S0:`) and the copy named again. So what a copy is
  to replace stays until the copy is whole, at Cancel, a failure or a
  disk taken out. A copy stopped or failed is deleted; what cannot be is
  there under that name, and the next copy to that disk takes its place.
  If the drive fails between the delete and the second naming, the copy
  is kept under that name. A locked file (63 again) stays, the copy goes.
- *Names.* A copy's name with `*`, `?`, `,`, `:` or `=` is refused, as
  `S0:` would delete by it; so is `UNFINISHED COPY`, and a file of that
  name has to be renamed before it is copied.
- *A fault found: copies on a 1581's own drive were wrong, with nothing
  said.* The listing `IEC` asks for the blocks free, before the copy's
  open, made the 1581 lose its place in the file being read: from the
  third block on it gave the disk's own blocks (5,000 bytes came out as
  2,032). A 1541 has no such trouble. `IEC` now follows one rule for all
  drives: a drive is asked only while no file is open there, so also
  before a file to be read in parts is opened. The count is kept for
  each drive, and what a file written gets comes off it. A file read in
  parts takes the listing's time longer to begin (two to three seconds
  on a 1541).
- *`FILER`'s windows in memory.* With all this `CALC64` no longer started
  after `FILER` and `NOTEPAD` ("Not enough memory for DECIMAL"). The
  records of five drives' windows, 117 bytes each, were there from the
  start; now each is made in a block of its own when its drive is opened
  first (`make_window`), and kept until `FILER` ends. The three
  applications start in both orders again. The margin is small: the
  largest free piece before `CALC64` is loaded is 11,588 bytes, and
  11,392 was too little (12,026 before all this).
- *Seen in VICE,* files read back with c1541:

  | | |
  |---|---|
  | 5,000 bytes copied over a file of 1,867, on a 1541's own drive | 54 s; right; 269 blocks free, and the same after a validate |
  | the same, Cancel halfway | the old file as it was; no block lost |
  | the same on a 1581's own drive | right (wrong before, above) |
  | copied over a file on a second 1541 | right; its open window lists the new size |
  | the second disk taken out halfway | the box; on it the old file as it was, and `UNFINISHED COPY` not closed |
  | another copy to that disk | right; 13 blocks stay taken until a validate |
  | a disk with 19 blocks free, a file of 20 copied on its own drive, 1541 and 1581 | "There is no room on the disk.", nothing written |

  Not tried there: the RAM disk (its rename, 63 and delete have their
  unit test), and a real drive.
- *Tests.* `test_file` and `test_filer` have the commands, each way a
  copy ends, the names refused, and a drive's window made. Of 347 ways of
  breaking the new code of the kernel and `FILER` 343 fail a check.
  `IEC` has no unit test: VICE only. All 48 unit tests pass.
- *Sizes.* `FILER` 4,002 bytes on the disk (3,606), `IEC` 5,031 (4,877),
  the system 10,548 (8,167 packed); 250 bytes of the kernel's high area
  are free.
- *Left:* a document opened during a copy; a validate in `FILER`.
- *A second fault found: a program started from a 1581 now and then did
  not load,* or stopped the system. In VICE 5 of 60 starts of `FILER`
  failed. Every byte logged showed it: the first byte after a `TALK` came
  with its first bit gone ($42 as $A1). The kernel reads a program in
  parts, with `UNTALK` and `TALK` between them. `under_atn`
  (`ext/buscode.inc`) let DATA go before it pulled ATN; at `UNTALK` that
  tells the talker to send its next byte. A 1581 looking just then began,
  and it turns the byte over in its own buffer bit by bit ($ADEB in its
  ROM), so the byte it sent after the next `TALK` was a bit short. ATN is
  pulled first now, at no cost in bytes; the boot loader has the same
  code. 96 of 96 starts are right with it. Not tried on a real drive.

**A copy that failed is told in an error dialog** (2026-12-27, after the
above.) It says why, and names the file: `No room on the disk:`, `Could not
read:` or `Could not copy:`. It comes by itself, as soon as a window of
`FILER`'s has the focus and no other dialog is open; the other copies go on
meanwhile. Several failures give a dialog each, the last one first. Shown
as rows in the copy window before that, with a button to take them away:
that did not say clearly enough what had failed.

- *How.* What is to be said waits in a block of memory for each failure
  (without the memory, the dialog has no name), and `FILER` puts an event
  that says nothing in the queue, so that no key or click is needed.
- *The copy window opens later:* when the first part of a copy is
  written. A file without room for it, asked for alone, only gives the
  dialog. While another copy goes it still waits in the window until its
  turn: a drive is not asked for its room while a file is open on it
  (a 1581 loses its place in that file). Nothing shows while the drive is
  asked; no busy pointer, as the desktop goes on. Both left as they are.
- *A copy refused for want of room* is over at once: there is nothing to
  delete, where the drive was told to do so before.
- *DOS commands* are put together in their request's own text; Rename and
  Delete do nothing while such a command is under way, where Rename asked
  for a name first and then dropped it.
- *Seen in VICE,* on a 1541 with 15 blocks free: a file of 20 blocks
  refused, the copy window never there; one of 8 copied while the other
  waits, right, then the dialog. An ordinary copy over a file, and Cancel
  of one: right, and no blocks lost. Not repeated on a 1581, and not tried
  on a RAM disk or a real drive.
- *Tests.* `test_filer`: each reason, two failures waiting, one more
  during a dialog, no memory, the window's opening. Every one of 149 ways
  of breaking the new code fails a check.
- *Sizes.* `FILER` 4,143 bytes on the disk. Its code starts a page, and
  what follows it does too: a few bytes over a page take 256 of the
  memory, which is what stopped `CALC64` from starting after `NOTEPAD`
  for a while. They start in both orders; the largest free piece before
  `CALC64` is 11,624 bytes, where 11,392 was too little. The code has 4
  bytes left before the next page.

**Document windows: the desktop has what files have in common**
(2026-12-28.) `NOTEPAD` and `CALC64` each had their own copy of the File
menu's work: the name, the file dialog, the title, the question before
changes are lost, a save that is begun and what follows it, the messages. It
is in the desktop now (`src/desk/document.s`, class `document_class`,
`sdk/docwindow.inc`), and an application gives four short routines: read,
write, a part is done, empty. `docs/applications.md` has how.

- *In the desktop, not a library:* a library would be a block of its own,
  with its name in every tag, for what most applications with files need.
- *All of it is in the window's record,* so several may be busy at once.
- *New* is there for every document window; `NOTEPAD`'s menu does not have
  it.
- *Sizes in memory.* `NOTEPAD` 825 bytes less, `CALC64` 866 less, the
  desktop 1,043 more: with neither open that much less is free, with one
  some 200 bytes less, with both some 650 more. All three start in both
  orders after `FILER`.
- *Tests.* The applications' tests are linked with the desktop's
  `document.s` itself. Of its lines, taken out or turned round one at a
  time, all but a few fail a check; those left are `rts` before a routine
  that does no harm there, and the like.
- *Seen in VICE,* on a 1541, both applications: typed, saved under a name,
  changed, closed with Yes, the file right on the disk; opened again from
  `FILER`. Not tried on a 1581, a RAM disk or a real drive.

**The desktop's size: memory used twice, and less code**
(2026-12-28.) `DESKTOP` takes 1,467 bytes less in memory: 14,064 in place
of 15,531. No zero page was taken, and no call changed.

- *Memory used twice.* The variables take 173 bytes, in place of 1,418. The image of its room (388 bytes) is
  of no use once the kernel has copied it, nor is the code that runs only at
  the start (425 bytes, segment `ONCE`). Buffers and scratch variables are
  there now (`src/include/overlay.inc`, `src/desk/overlay.s`); the 750 bytes
  of cells under a menu's box take nearly all of it. That can be, as nothing
  is drawn, loaded or given to a view while a box is open. The rule that
  comes with it: nothing there may last from one event to the next.
- *Less code and data.* A row's address on the screen is worked
  out, some 40 cycles more for each row drawn, in place of two tables; the drag
  outline does it once a row, no longer for each cell. The pointer's shapes
  are kept without their empty third. A frame's title, number and boxes are
  one routine. Going through the desktop's windows, making an event, waiting
  while a button is held and beginning a message are each in one place.
  Variables read in one place are in the instruction that reads them.
- *Tests.* `tests/overlay.s` stands in for that memory and is not 0 at
  first, as it is not in the desktop. The linker refuses buffers that do not
  fit.
- *Seen in VICE.* The same clicks and keys on the build before and this one,
  some 50 screens compared, codes and colours: menus over windows, dragging
  over the screen's edge, zoom, dialogs, no room for an application, a game
  with the screen its own, and RUN/STOP+RESTORE and a BRK while a menu is
  open (asked for by writing to memory, not by keys). No difference but the
  address on the BRK's page. With `FILER`, `CALC64` and `NOTEPAD` open the
  largest free piece is 2,359 bytes, in place of 1,079.
- *Looked at:* code that is in the desktop more than once. What is left
  gives some 8 bytes at a time.

**`FILER` and `SHELL`: the same sweep**
(2026-12-28.) In memory `FILER` takes 506 bytes less (4,609 in place of
5,115) and `SHELL` 141 less (345 in place of 486).

- *FILER's start is variables afterwards* (191 bytes): the copies asked for,
  a document's first bytes and the scratch variables lie over the code and
  the table that find the widgets and build the dialogs (`OVER`). None of
  them is 0 at first.
- *One dialog for Rename and Copy*, in one shape or the other (`ask_name`).
  What Rename does not ask is out of sight and disabled. A dialog now always
  opens at its place and in the name's line; before, it kept the control
  that was used last, so after a click on OK what was typed went nowhere.
- *Less code.* `target_call` in place of saving self by hand. The table of a
  directory's names is only in its list box, no longer in the filer too. A
  name typed ends in a 0, so one routine adds, compares or copies any name.
- *SHELL's icons are one view*, the column, in place of five of 30 bytes
  each. A click redraws the column.
- *Seen in VICE*, the build before and this one with the same clicks and keys
  on two 1541s: icons, windows, the four orders, Rename, Delete, copies on a
  drive and to the other (the files compared), a document opened in
  `NOTEPAD`. No difference but the above and the listing's own sizes. The
  RAM disk's icon, its window and a copy to it in this build only.
  Also in this build, started from a 1581: copies between two 1581s and
  from a 1541 to one, a file replaced, Rename, Delete, Cancel. The files
  were right and Validate found nothing to free.

**A ninth kernel size pass**
(2026-12-28.) 164 bytes of the high area: 103 of code, 57 of data, 4 of
variables. 414 are free in it now, 250 before. The file on the disk is 66
bytes smaller packed. The files read and written in parts (`dos.s`) had
not been swept before, and gave nearly all of it.

- *One request for a file's open, the bytes passed over and its close*
  (`own_rq`), in place of three. The kernel waits for the open before it
  asks for the part, where it put both in the drive's queue at once. A part
  so begins one idle time later. While that request is under way nothing
  goes on with any file, also not when its own was cancelled.
- *What a file ends with:* the status now comes before an open that failed,
  as it says more. An open refused (`IO_FULL`) or not answered is still told,
  as the status has no error then.
- *`dos_command` is in `file.s`* and uses the request that loads programs,
  the command copied into its buffer: at most 126 characters.
- *The open files* are kept an array for each field, no longer a record for
  each file. Place 0 is a command's, 1 and 2 are the files', so that a place
  gives its channel (15, 14, 13) by one `eor`.
- *Shared:* `start_request` (a request's first four bytes cleared),
  `queue_at` and `drop_at` (the kernel's two queues, in one page).
- *`IEC`* no longer refuses the part behind an open it refuses: 26 bytes.
- *Looked at and not done:* the status request in `own_rq` too (as large as
  what it saves); the unpacker's table (140 bytes) in pages 2 and 3, which
  are the heap's.
- *Tests.* `test_file` follows: a file's part is asked for after its open.
  It found that bytes passed over on a RAM disk all went by in one call.
- *Seen in VICE*, the build before and this one:
  windows, Rename, Delete, copies on a 1541 and to another, a document in
  `NOTEPAD`, with no difference but SYSTEM's own size. In this build only: a
  file with no room (refused by name, the disk as it was) and one that fits,
  copies between 1581s, one cancelled, a copy to the RAM disk, and
  `dos_command` called from the monitor. Not on a real C64.

**`IEC`: a size sweep**
(2026-12-28.) 295 bytes of memory less: 3,627 in place of 3,922 (3,954
before the kernel's ninth pass). The boot loader has the bus's routines too
and is 69 bytes smaller in memory.

- *The bus* (`buscode.inc`): pulling a line and letting one go are each one
  routine with three entries. `clk_low` takes the cycles it did, as the
  moment with CLK let go must stay below the 200 microseconds of EOI. The
  timer is looked at in place (`expired` is gone), and the two counted
  waits count two bytes down with no test of both.
- *Requests:* `field` and `unit_of` give a byte of the one worked on; the
  end of a write and of a close is one; `finish_ok`.
- *Over the start's code*, which is done once: the blocks kept for each
  drive, and what the files written may take (26 bytes).
- *A memory command's buffer* keeps its "M-", its address says where the
  drive program goes, and what an `M-R` reads comes behind it.
- *Reading fast:* a block's bytes are counted down; the file's unit is
  noted once.
- *Seen in VICE:* the scenarios of the ninth kernel pass again, on 1541s and
  1581s, with the same screens and the files right. Programs load in the
  same time from a 1541, and from a 1581 in some 1% more (4.17 seconds in
  place of 4.12). Not on a real C64.

**`CALC64` and `NOTEPAD`: the same sweep**
(2026-12-28.) In memory `CALC64` takes 1,216 bytes less (7,820 in place of
9,036) and `NOTEPAD` 466 less (2,653 in place of 3,119). On the disk
`calc64.app` is 721 bytes smaller and `notepad.app` 428.

- *CALC64's records* are read by one routine with the address in its
  instruction (`record`), with entries for the kind, the status and the row.
  A band's room is no longer kept: it is the length rounded up to 128. The
  bands entered are a stack, in place of a count for each band.
- *Working formulas out:* a range's result is worked out on top of the
  values' stack, in place of accumulators of its own. The queue of cells
  that changed lies over the file's buffer.
- *NOTEPAD's text fields* are used where they are, in the memo's record, in
  place of copied out and back for each event. `begin` holds the text until
  the routine that called it returns. A character typed is put in as a
  paste of one byte.
- *Pairs of bytes* are copied, added and compared by their place in a table,
  in both.
- *Over the start's code*, which is done once: in `CALC64` the text typed
  and the line of a file read so far, in `NOTEPAD` the window's command set
  and scratch variables.
- *Tests.* `tests/calc64_bands.inc` looks at the bands' own lock flags. The
  tests that start an application twice put its start's code back first.
- *Seen in VICE*, the build before and this one with the same keys: 75
  screens of formulas, errors, copies, cuts and files; sheets of 14 rows, 16
  (memory full) and, with an REU, 60; 49 screens of `NOTEPAD`, with a text
  too long for it. The same screens, and the files saved the same. Without an
  REU recalculation takes the same time, within 1%.
- *With an REU, a sheet larger than memory* is worked out again in 5 to 10%
  more time (40.2 seconds in place of 37.9 for 60 rows). As many bands go
  out and come back, but the kernel moves more in between: with 1.2 KB more
  free they lie otherwise, and fit less well in each other's place. With
  `CALC64` made as large as before, three sheets of four took the old time.
  Not on a real C64.

**`RAMDISK`, `REU`, `SOUND`, `1351` and `JOY`: the same sweep**
(2026-12-28.) In memory:

| Extension | Before | Now | Less |
|---|---|---|---|
| `RAMDISK` | 4,488 | 3,169 | 1,319 |
| `REU` | 2,250 | 1,392 | 858 |
| `SOUND` | 1,016 | 916 | 100 |
| `1351` | 253 | 180 | 73 |
| `JOY` | 180 | 118 | 62 |

- *`RAMDISK`:* the channel worked on is in fixed variables, exchanged with
  its record before and after. Pages, units and places in the REU are pairs
  and threes of bytes in one block, copied, added and followed by their
  place in it. `C:` copies through a buffer of 128 bytes in place of 256;
  the map is read 32 bytes at a time. That buffer and a listing's line lie
  over the start's code. A status is its text's place in one table.
- *An empty name* opened there no longer takes what was typed before it (the
  listing, after a "$").
- *`REU`:* the addresses are kept in the REU's own registers, which move on
  by themselves. The pool's units have a mark of their own in the table of
  owners, so its map (the item on the pool above) need not hold $FFFF for the
  others, and only their words are read. A
  block is freed where it starts, without a walk through the table. The
  table is read 128 bytes at a time, over the code of the probe and the
  start. The start no longer puts back the bytes it finds the size with: all
  of the REU is the system's from then on (the probe still does).
- *A 1764* (256 KiB) was taken for one of 512, and what went into the upper
  half was lost: it has no banks 4 to 7, and they do not wrap round. A bank
  has to give back its own number now. In VICE 128, 256 and 512 KiB, 2 and 16
  MiB are found right, and none is.
- *`SOUND`:* 27 of the voices' variables lie over the start's code; a voice's
  buffer is as long as an effect can be.
- *`1351`:* the first reading of the interrupt is where the mouse starts
  from, as when one is plugged in later.
- *Tests.* The stand-in for the REU is called in place of the store to the
  command register. Old and new were given the same random calls under
  sim65, with the same answers: 121 runs of 400 requests to the RAM disk, 120
  of 300 calls to the REU, 10 each of the three others. That found one
  mistake no unit test sees, in `1351` (the pointer moved with no mouse
  there).
- *Seen in VICE*, the build before and this one: files
  copied to the RAM disk and on it, renamed, scratched and copied back to a
  1541, right byte for byte, with the same screens; and the desktop with
  `CALC64` below.
- *With an REU, a sheet larger than memory* is worked out again in 3 to 4%
  more time (27.2 seconds in place of 26.4 for 40 rows). About 1% is the
  search for a place among many units of the pool; the rest is where the
  bands lie, as in the sweep of `CALC64`: with the extensions made as large
  as before it took 26.6 seconds. Not on a real C64.

**Left.** The directory, the status and an application's start still
wait, in `FILER` and the libraries; `EXTMANAGER` too, and its DOS
commands.

### No second `FILER` (planned, not built)

Noted 2026-12-28, for after the beta, which stays as it is. Found by
reading the code, not tried in VICE.

A drive's icon goes through `app_open`, which has the `FILER` that runs
open the window: one program, one list of copies. But a double click on
the file `FILER` in a drive's window goes through `app_start`
(`start_focused`), which does not look whether it runs, and starts a
second one with a list of its own. When both copy:

- *They can wait for ever.* Started within a second or two of each other,
  each has its source open and finds no place for its copy (`FILES_MAX`).
  Nothing is said: the copy window, with its Cancel, opens only after the
  first part written, and neither `FILER` quits while it has a copy.
  RUN/STOP+RESTORE on one should let the other go on.
- *A copy can be lost, on one target drive.* Both write to
  `UNFINISHED COPY`. The second's open can go before the first's rename,
  as it waits in the queue already.

**To do:** starting `FILER` while it runs starts no second one. Other
applications may still run twice. The smallest way is in `start_focused`:
the name `FILER` is not started, as the window clicked in is that
`FILER`'s already. A copy of the file under another name would still get
past that; looking at the name in the tag, once it is loaded, would not
let it.

**Test:** a double click on `FILER` in a drive's window: no second one in
the system menu, and another application still starts twice.

## From C64 OS: things for the desktop and the start (planned, not built)

Noted 2026-12-30, from the user's guide of C64 OS
(<https://www.c64os.com/c64os/usersguide/userinterface>), whose interface was
laid beside this one, and its appendices
(<https://www.c64os.com/c64os/usersguide/appendices>). Seven things the user
wants, the first three small; what they cost in bytes is not measured. They do
not depend on each other.
The places named below were found by reading the code; nothing is tried.

### C= and a click on a scroll bar's arrow

It goes to that end: the first arrow to 0, the last to the highest value.
Without C= an arrow moves by one and repeats while held, as now.

- All of it is in `SCROLLBAR` (`step`), so every program with a bar has it,
  and none changes: `NOTEPAD`, `FILER`, `EXTMANAGER` and the file dialog. In a
  list the bar's value is the focused item, so the first or the last item gets
  the focus, as with HOME and CLR.
- A mouse event does not say which modifiers are held, so the bar asks the
  kernel's `key_down` for C=. The events stay as they are.
- **With a joystick it does not work as things are:** `JOY` does not read port
  2 while a key in row 7 of the keyboard is held, and C= is in that row (CTRL
  too), so the fire button is not seen. `JOY` keeps off because a second key
  in the same column would read as a line of the port. It could look for that
  second key instead, in rows 0 to 4 of C='s column, and read the port when
  there is none.
- A click in the track, and dragging the thumb, do the same with C= as
  without.

**Test:** each arrow with C= and without, both ways round (a vertical bar and
a horizontal one), at the end already (no message to the owner), and a bar
with nothing to scroll. In VICE with the mouse and with the joystick.

### Select all

**Select all** (C=+A) at the end of the Edit menu, in `NOTEPAD` and `CALC64`.
Until now a long text is selected only by dragging or by holding C= with a
cursor key.

- **A system command,** `CM_SELECT_ALL`, beside `CM_PASTE` (27 is free), as
  the other three are, so that another program's view can take it.
  `AGENDA` has C=+A for Add; a letter belongs to the active window's menus,
  so the two do not meet.
- **`NOTEPAD`:** the anchor goes to the end of the text and the cursor to its
  start. An empty text has nothing selected, as now.
- **`CALC64`:** from A1 to the last row and the last column with a filled
  cell, not all 26 by 255 cells: Copy writes a TAB or a RETURN for each cell,
  the empty ones too. The records are sorted by row, so the last row is found
  at once; the last column takes a pass over them. In an empty sheet A1 alone
  is selected. While a cell is typed in the item is grey, as the input line
  has no selection.
- The cursor goes to the start in both, so the view shows the start, and C=
  with a cursor key goes on from there.
- Cut, Copy and Paste need nothing new: a selection too large for the
  clipboard is refused as it is now.

**Test:** in both programs, an empty document, one longer than the window, and
Cut, Copy, typing and Paste after it; in `CALC64` a sheet whose last column is
not in its last row, and one with its bands in the REU.

### A menu's title lights up at its shortcut

C= with an item's letter shows the title of that item's menu as open for a
moment, with no box, as on the Macintosh. It says that the key was understood
before what it does can be seen, which counts most when a drive is waited for.

- `shortcut` (`src/tv/menu.s`) has the menu at hand when it finds the item,
  and `draw_menu_bar` already draws the title in `bar_open` lit. So: set
  `bar_open`, draw the bar at once, and go on with the command.
- **It must not wait:** a held C=+V repeats, and a pause would slow each one.
  The title stays lit while the command is carried out, and goes out when the
  next event is asked for, but not before it was seen: some 6 frames, to be
  tried.
- **Going out belongs in `get_event`,** which the dialogs' loops use too: a
  command that opens a dialog does not come back to the main loop until the
  dialog closes.
- **When the bar gets other menus meanwhile** (C=+W closes the window, C=+O
  opens a dialog), `bar_open` counts in the old ones and would light another
  title. It goes out then.
- A letter whose item is grey, or that no menu has, lights nothing. Neither
  does C= with a number, which is no menu item.

**Test:** the right title for an item of the system menu and of the window's,
out again after the time, after C=+W and with a dialog open; F1 or a click on
a title while one is lit; a held C=+V as fast as before.

### A clock in the menu bar

The time at the right end of the menu bar, once it is known. `AGENDA` could
then mark today.

- **The C64 can keep it itself.** Each CIA has a clock of hours, minutes,
  seconds and tenths, and nothing in the system uses either. It goes on while
  interrupts are held off, as during a load, where counting frames would lose
  time. CIA 1's is the one to take: the kernel writes CIA 2's control register
  for `nmi_hold`, and the bit that tells the clock 50 from 60 Hz is in it.
- **It forgets when the C64 is off,** so the user types the time and the date,
  in a dialog opened from the system menu or by a click on the clock. Until
  then the bar shows none, and nothing is asked at start.
- **The date is the system's to keep:** the CIA has none. It goes on a day
  when the hours pass midnight, which has to be noticed also when nobody asked
  for the time around then.
- **The last date set is remembered,** in a record of its own in `SETTINGS`,
  so that the dialog opens on it and mostly the day and the time are left to
  type. C64 OS's clock without hardware reads the time from a file too. It is
  written when the user sets the clock, not at midnight: that would start the
  drive with nobody asking.
- **Hardware that knows the time** fills it in at start through a `KIND_CLOCK`
  extension (the kind is there, no extension yet). It only sets the clock;
  programs ask the system and do not see where the time came from. C64 OS
  shows that two cover most of it: one asks over the serial bus (CMD drives
  and SD2IECs, and there RAMLink and IDE64 too), the other an Ultimate through
  its command interface. The network is another source, for later. How each is
  asked is still to be looked up.
- **On the bar:** five cells, `14:05`, drawn again when the minute changes and
  not each second. Menus go first: where their titles need the cells there is
  no clock. A full-screen application's bar is left without one at first.
- **`AGENDA`** marks today in the month and opens on it. Without the time it
  does as it does now: the day it was last saved on.

**To settle:** whether the dialog and the date are the desktop's, which keeps
their bytes in memory always, or a program's that sets the clock and ends; 12
hours as well as 24; and the calls programs get for the time and the date.
The CIA counts in 12 hours with a bit for the afternoon.

**Test:** noon and midnight, a month's and a leap year's end, a load over a
minute's change, PAL and NTSC; the time against a real clock after an hour.

### The mouse wheel

The wheel scrolls what is **under the pointer**, without bringing its window
forward or moving the focus.

- **The hardware:** a mouse with a wheel on an adapter, the Micromys or one
  that does the same. In 1351 mode it gives the wheel on two lines of the
  control port the 1351 leaves alone: bit 2 for up and bit 3 for down, a pulse
  of 50 ms for each click and 50 ms between two
  (<http://wiki.icomp.de/wiki/Micromys_Protocol>). Looking once a frame is
  often enough.
- **`1351` can read it:** `input_port1` gives those lines already, beside the
  buttons. It counts a line going down; the clicks need a way into the events,
  as the buttons have one.
- **A joystick in port 1** uses the same lines for left and right. The
  extension should not take it for a wheel: with no mouse there, the paddle
  lines read `NO_MOUSE`.
- **The keyboard shares the lines.** The scan leaves out the columns of the
  lines that are active, so for 50 ms a key held in one of those two columns
  reads as let go, and as pressed again after it. Harmless or not is to be
  tried.
- **The event** goes to the view under the pointer, as a click does, but makes
  no window active. Who acts on it is open: the scroll bar is seldom under the
  pointer, the text or the list beside it is.
- **A list's bar is its focused item,** so scrolling a `LISTBOX` moves the
  item too. Within a list that does not have the focus that is to be looked
  at: does the wheel move the item, or only what is shown?

**When:** the VICE used here (3.8) emulates a Micromys mouse, so it can
probably be built and tried there; whether that emulation gives the wheel is
to be tried. A real mouse and adapter have to wait, as all real hardware does.

### A safe start

**SHIFT held while the system starts leaves `SETTINGS` unread,** and the
build's own settings are used. Now an extension in the list that hangs the
machine can be taken out only by starting from another disk.

- **The loader has all of it:** the build's settings are in its table until
  `read_settings` puts the file's there, as for a missing or damaged file. So
  a safe start is that call passed over.
- **Not `IEC` alone,** as *Risks* had it: without `1351` or `JOY` there is no
  pointer, and a drive's icon opens with the pointer only. The build's list has
  what is needed to get to `EXTMANAGER` and turn the bad one off.
- **What it does not help against:** one of the build's own extensions that
  hangs, or a damaged file of one. Those still take another disk.
- **The key** is read from the keyboard's matrix just before the settings
  would be. SHIFT LOCK does as well, and leaves the hands free. `LOADER` takes
  some seconds to load, so there is time to press it after `RUN`.
- **It should say so,** on the splash or in the desktop, as the pattern and
  the colours are the build's too, and somebody with SHIFT LOCK down would
  wonder. `SETTINGS` on the disk stays as it is.
- **To look at:** `EXTMANAGER` and `APPEARANCE` have to show and change what is
  in the file, not what this start used.

**Test:** in VICE, an extension that loops in its `start`, and one that loops
in its interrupt: a usual start hangs, one with SHIFT reaches the desktop, and
after `EXTMANAGER` turned it off a usual start does too. Both SHIFT keys and
SHIFT LOCK; the settings on the disk unchanged by a safe start.

### A joystick's second fire button

As the right button, as in C64 OS. `JOY` gives only the left one, so with a
joystick a flag in `MINESWEEPER`, the one program that uses the right button,
takes the F key.

- **Where it is:** a second button is not on a line of its own but on the
  port's paddle line, which the SID reads (`SID_POT_X`).
- **The SID reads one port's paddles at a time,** 512 cycles after the port is
  picked, and the kernel keeps port 1's picked for the 1351, which is read
  twice a frame. `JOY` is in port 2. So the two have to take turns: port 2
  once in a few frames is enough for a button, but the mouse misses a reading
  each time, and with half the readings a fast one seems to move backwards.
- **Simplest, to be tried first:** port 2's paddles are read only while the
  1351 sees no mouse. Somebody with both has the mouse's right button.
- **Which way the line goes** when the button is pressed, and what a joystick
  without one reads, is to be looked up: a joystick with one button must never
  give a right click.

**Test:** in VICE if it has such a joystick, else on the real C64, later: a
right click, none from a joystick with one button, and the 1351 as smooth as
before with `JOY` loaded.

## Risks

- **Size.** 26.5 KiB for the system is tight for this much. Each step
  measures its part against the budget; menus and controls are where it
  is most likely to run over; a control that does not fit becomes a
  widget. Every KiB the system takes is one the applications lose.
- **Applications that do not share.** A handler that loops for long, or
  waits for a key itself, stops every other application, and one that
  writes where it should not can break them all. The jump table
  documentation says how to work in pieces, and RUN/STOP+RESTORE is the
  way out.
- **Memory running out** with several applications loaded: loading checks
  for enough free room first and says so in a message box, and a heap
  that cannot grow fails the allocation, which the application must
  handle.
- **Handles used wrongly.** An application that keeps a block's address
  across a call that allocates, without locking it, works until the day
  the block moves. Debug builds of the system can move every unlocked
  block on every allocation, so such a mistake shows at once, as Apple's
  developer tools did on the Mac. Built: *Robustness*, "A build that shows
  mistakes".
- **Code addresses kept in variables.** An application that keeps the
  address of one of its routines in a variable breaks when its code
  moves. Debug builds can move every application's code between every
  two events, so the mistake shows at once, as with handles.
- **Extensions break everything.** An extension runs in the interrupt
  with no protection; a bad one hangs the machine, and RUN/STOP+RESTORE
  cannot help when the interrupt itself is stuck. Extensions are few and
  come with the system or are tested against it; SHIFT held at start is to
  leave the settings' list aside (*A safe start*, planned).
- **Drives that do not say what they are,** or say it differently by
  firmware: the matches of a fast protocol's extension name what it was
  tested with, and anything else falls to the standard serial bus
  extension, which works with every drive.
- **Snapshots go stale:** a swapped-out application's window shows what
  it showed when it went out. A window whose contents change by
  themselves (a clock) belongs to an application that must stay in
  memory, which its header says.
- **Speed.** Cutting rows against views in front costs time per row; with
  many overlapping windows a full redraw can take several frames. Dirty
  parts, outline dragging and saving under menus keep the common cases
  small.
- **Colours.** The paper colour limits every theme to one colour beside
  it per cell. Designs that need two colours of their own in a cell are
  not possible in text mode at all.
- **Our own disk routines** must get the serial bus's timing right on
  every drive (1541, 1571, 1581, SD2IEC), with the VIC-II stealing
  cycles on bad lines and for the pointer sprite. The standard protocol
  waits for the other side at every step, so it tolerates that; the few
  places with a deadline (the listener's answer after the last bit, EOI)
  run with interrupts off. A fast loader (two bits at a time, timed to
  the cycle) has to keep clear of bad lines, which is harder with a
  screen that stays on: a later step.
- **Disk access is slow.** Requests in pieces keep the other windows
  working while one application loads or saves, but the pieces still run
  the bus with interrupts off for short moments, so the pointer may jerk
  now and then; a fast protocol is the later answer.
