# SIXTYFOUR/64

An operating system for the real Commodore 64 whose user interface is
Turbo Vision: a desktop with windows you can move, size, zoom and close,
a menu bar at the top that shows the active window's menus (as on the
Apple Lisa and the Macintosh), and dialogs with buttons, input lines,
check boxes, radio buttons and lists. Written in 6510 machine code, in
the VIC-II's 40 by 25 text mode.

Several applications run at once through one event loop, loaded
anywhere in memory and moved when needed; hardware support comes as
loadable KERNAL extensions; with a RAM Expansion Unit, applications not
in use are swapped out.

It is the C64 member of the SIXTYFOUR family, next to
[SIXTYFOUR OS](https://github.com/quellabs/C64OS) for modern PCs, whose
Turbo Vision ports are the reference for how views, groups, events and
commands behave. It shares the design, not the code.

**Status:** steps 1 to 6, 7a to 7f and the boot loader of [the
plan](docs/plan.md). A boot loader shows a splash screen (the logo, an
icon for each part loaded, a progress bar) while it loads the system. The
system loads the extensions the boot disk's list (`EXTENSIONS`) names,
with the KERNAL (the 1351 mouse, `1351`, a joystick in port 2, `JOY`, and
the serial bus, `IEC`; files have no suffix, the kind is in the file),
asks each drive who it is, then runs with
BASIC and the KERNAL banked out, the screen in VIC bank 3 with its own
character set, and an interrupt that reads the keyboard and calls the
extensions to move the pointer, into an event queue. Views
write rows of cells straight into screen RAM, cut to their owners and
against the views in front, with drop shadows; up to four dirty parts
are drawn again. Views, groups and events work as in Turbo Vision, and
so do the desktop, its windows, the menu bar, dialogs and the controls
in the system (button, static text, label, input line, check boxes,
radio buttons, message box). Under it lie the allocator every program
will share and the loader of relocatable (o65) programs, with the jump
table at `$0400` programs call the system through. Drives are reached
through requests (`begin_io`, `do_io`) that `IEC` works off in
pieces while the desktop goes on, with its own serial bus code instead of
the KERNAL's. Applications are files of their own too, loaded from
drive 8 when started: their windows join the desktop, the system menu
lists them, and Quit or RUN/STOP+RESTORE ends them. The example is
`NOTEPAD`, with the system's memo view (text of several lines).
Controls most applications do without are widgets, files read when an
application needs them and shared: the scroll bar (`SCROLLBAR`), the
list box (`LISTBOX`) and the file dialog (`FILEDLG`).

The test screen has three windows. With the mouse: click one to bring
it forward, drag its title to move it or its bottom right corner to
size it by its `┘` corner (as an outline, as on the Mac), click its close box (top left)
or zoom box (top right).

The menu bar shows the system menu (≡) and the active window's menus:
windows one and three have Edit and Window, window two only Window.
Press a title and let go on an item, or click a title and then an item.
Edit's Clear empties the line (disabled in window three); Cut, Copy and
Paste are grey, as there is no clipboard yet. The system menu's About
opens a window; the running applications follow it (choose one to bring
it forward); Quit ends the active window's application, and is grey for
the test windows, which belong to the system.

The Test menu opens a dialog with one of each control, a message box,
and drive 8's directory, read in the background; Notepad starts the
notepad. Its File menu opens and saves SEQ files on drive 8 through the
file dialog (type a name, or pick a file from the list: a double click
or SPACE), and it asks before unsaved changes are lost.
RUN/STOP+RESTORE ends the active application at once, without asking
(for one that hangs). In a dialog, ← goes to the next control and SHIFT+← to the
previous one; a control's highlighted letter chooses it (alone, or with
C= while typing in a line); RETURN presses the default button (» «) and
RUN/STOP cancels. A pressed button sinks into its shadow; the cursor of
the line being typed in blinks.

| Keys | What |
|---|---|
| F1 | open the menu bar; then the cursor keys, RETURN to choose, RUN/STOP or F1 to close |
| C=+letter | an item's shortcut, shown in its menu: C=+W close, C=+M zoom, C=+K clear |
| C=+1 to C=+9 | bring that window forward |

Typing goes to the active window's line.

## Building and running

Needs PowerShell and:

- [cc65](https://cc65.github.io/) (ca65, ld65, cl65, sim65): in
  `tools\cc65` (unpack the Windows snapshot there; it is not in git), or
  in `$env:CC65_HOME`, or on the PATH;
- [VICE](https://vice-emu.sourceforge.io/) 3.8 (`x64sc`, `c1541`): in
  `C:\GTK3VICE-3.8-win64\bin`, or in `$env:VICE_HOME`, or on the PATH;
- [exomizer](https://bitbucket.org/magli143/exomizer/wiki/Home) 3.1 by
  Magnus Lind, which packs the system: its source in `tools\exomizer`
  (`git clone https://bitbucket.org/magli143/exomizer.git tools\exomizer`,
  then `mingw32-make` in `tools\exomizer\src`; not in git), or in
  `$env:EXOMIZER_HOME`. The build uses `src\exomizer.exe` and the 6502
  decruncher `exodecrs\exodecrunch.s`.

```
.\build.ps1          # build\sixtyfour64.d64
.\build.ps1 -Test    # and run the unit tests under sim65
.\run.ps1            # build and start it in VICE, a 1351 mouse in port 1
```

In VICE, ALT+M grabs the PC's mouse for the 1351 and lets it go.

## Layout

| Path | What |
|---|---|
| `cfg/system.cfg` | the linker file: where each part loads and runs |
| `cfg/program.cfg` | the linker file for loaded programs (o65) |
| `cfg/boot.cfg` | the linker file for the boot loader |
| `boot/stage1.s` | the boot loader's first stage: readies the fast loader, loads the second |
| `boot/loader.s` | the second stage (LOADER): the splash screen, loading the system |
| `boot/fast.s` | the fast loader: a program for a 1541, and the C64's side |
| `pack/unpack.s`, `cfg/pack.cfg` | the packed system: unpacks itself with exomizer's decruncher |
| `boot/logo.txt`, `boot/*.icn` | the logo and the system's and default icons; `ext/*.icn` each extension's |
| `src/boot.inc` | the table the loader leaves the system at `$B000` |
| `src/start.s` | the BASIC line and the copier that puts the parts in place |
| `src/system.s` | start-up |
| `src/demo.s` | the test screen of the step being built |
| `src/draw.s` | drawing: rows cut against the views in front, shadows |
| `src/dirty.s` | the parts of the screen waiting to be drawn again |
| `src/rect.s` | rectangles in signed bytes |
| `src/view.inc` | the view record, state, options, class tables |
| `src/view.s` | calling a class, the base view (TView) |
| `src/group.s` | groups: inserting, the current view, passing events on |
| `src/program.s` | getting events, messages, commands, modal views |
| `sdk/commands.inc` | command numbers |
| `src/window.s` | windows and their frames (TWindow, TFrame) |
| `src/desktop.s` | the desktop, its background, the system's keys |
| `src/menu.s` | the menu bar and its menus (TMenuBar, TMenuBox) |
| `src/controls.s` | static text, label, button (TStaticText, TLabel, TButton) |
| `src/cluster.s` | check boxes and radio buttons (TCluster) |
| `src/input.s` | the input line (TInputLine) |
| `src/dialog.s` | dialogs and message boxes (TDialog, messageBox) |
| `src/memory.s` | the one allocator: blocks and handles (the Memory Manager) |
| `src/o65.s` | the loader of relocatable programs |
| `src/jumptab.s` | the jump table at `$0400` |
| `sdk/` | what programs build against: the jump table, the zero page, the tag |
| `src/irq.s` | the raster IRQ, the NMI and the vectors at `$FFFA` |
| `src/keyboard.s` | the keyboard matrix scan (from quellabs/c64) |
| `src/pointer.s` | the pointer: its sprite, its place, its buttons and events |
| `src/kxt.s` | loading the extensions the list names at start, with the KERNAL |
| `src/error.s` | the error page, for real errors (a blue screen) |
| `src/ext.s` | the extensions: their list, matching drives, starting them, the chains |
| `src/io.s` | requests: handing them to extensions, waiting, replies |
| `sdk/request.inc` | the request record, its commands and errors |
| `src/directory.s` | the demo's directory window |
| `ext/1351.s` | `1351`, the 1351 mouse (from quellabs/c64) |
| `ext/joy.s` | `JOY`, a joystick in port 2 |
| `ext/iec.s` | `IEC`, the standard serial bus, for any drive |
| `src/queue.s` | the event queue |
| `src/charset.s` | the character set: ROM letters and our own shapes |
| `tests/` | unit tests, run under sim65; `tests/files` the programs they load |
