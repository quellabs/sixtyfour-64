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
[SIXTYFOUR OS](https://github.com/quellabs/sixtyfour-pc) for modern PCs, whose
Turbo Vision ports are the reference for how views, groups, events and
commands behave. It shares the design, not the code.

**Status:** steps 1 to 6 and 7a to 7g of [the plan](docs/plan.md), and
the boot loader. A boot loader shows a splash screen (the logo, an icon
for each part loaded, a progress bar) while it loads the system, the
extensions the boot disk's list (`EXTENSIONS`) names (the 1351 mouse,
`1351`, a joystick in port 2, `JOY`, and the serial bus, `IEC`; files
have no suffix, the kind is in the file) and the shell. The system asks
each drive who it is, then runs with BASIC and the KERNAL banked out,
the screen in VIC bank 3 with its own character set, and an interrupt
that reads the keyboard and calls the extensions, which report the
mouse or joystick; the `EVENTS` library and the desktop's pointer make
events of that in an event queue. Views write rows of cells straight into screen
RAM, cut to their owners and against the views in front, with drop
shadows; up to four dirty parts are drawn again. Views, groups and
events work as in Turbo Vision, and so do the desktop, its windows, the
menu bar, dialogs and the controls in the system (button, static text,
label, input line, check boxes, radio buttons, message box, memo).
Under it lies the kernel: the allocator every program shares and the
loader of relocatable (o65) programs, with its jump table at `$0400`.
The desktop itself (Turbo Vision and the desk) is the kernel's main
program, `DESKTOP`, read at start, with a jump table of its own at
`$0500`; a game could be the main program instead. Drives are reached through requests (`begin_io`,
`do_io`) that `IEC` works off in pieces while the desktop goes on.
Applications are files of their own, loaded from their drive when started:
their windows join the desktop, the system menu lists them, and Quit or
RUN/STOP+RESTORE ends them. Controls most applications do without are
widgets, files read when an application needs them and shared: the
scroll bar (`SCROLLBAR`), the list box (`LISTBOX`) and the file dialog
(`FILEDLG`). [Writing applications](docs/applications.md) explains how
to write one.

The shell (`SHELL`) is the application the system starts. It shows an
icon for each drive on the desktop; double-click one to open it in the
filer (`FILER`), which shows each drive's directory in a window (its
Drives menu opens the others). A double click on an application (or
SPACE, or File's Open) starts it. File's Rename, Delete and Copy work on
the file chosen in the list; Copy can copy to another drive. The
shell's Special menu starts the extension manager (`EXTMANAGER`): it
lists the extensions on the system drive (the one booted from), a check box on each line; check those
the system should load (click the box, or SPACE) and Save; the change
takes effect at the next start. The other applications:

- `NOTEPAD`: a text editor; its File menu opens and saves SEQ files on
  drive 8 through the file dialog, and it asks before unsaved changes
  are lost.
- `CALCULATOR`: whole numbers from -2147483648 to 2147483647; click its
  keys or type digits, `+ - * /`, `=` or RETURN, DEL, and C to clear.

With the mouse: click a window to bring it forward, drag its title to
move it or its bottom right corner to size it (as an outline, as on the
Mac), click its close box (top left) or zoom box (top right). The menu
bar shows the system menu (≡) and the active window's menus, or the
shell's when it has none. Press a title and let go on an item, or click
a title and then an item. The system menu's About opens a window; the
running applications follow it (choose one to bring it forward); Quit
ends the active window's application. RUN/STOP+RESTORE ends the active
application at once, without asking (for one that hangs).

In a dialog, ← goes to the next control and SHIFT+← to the previous
one; a control's highlighted letter chooses it (alone, or with C= while
typing in a line); RETURN presses the default button (> <) and RUN/STOP
cancels. A pressed button sinks into its shadow; the cursor of the line
being typed in blinks.

| Keys | What |
|---|---|
| F1 | open the menu bar; then the cursor keys, RETURN to choose, RUN/STOP or F1 to close |
| C=+letter | an item's shortcut, shown in its menu: C=+W close, C=+O open |
| C=+1 to C=+9 | bring that window forward |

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
.\build.ps1 -Main HELLO   # a disk whose kernel starts programs\hello.s, not DESKTOP
.\run.ps1            # build and start it in VICE, a 1351 mouse in port 1
.\run.ps1 -Main HELLO     # the same with HELLO; -NoBuild starts the disk as it is
.\build.ps1 -Splash plain # the boot loader's splash: the main program's own, else plain
```

In VICE, ALT+M grabs the PC's mouse for the 1351 and lets it go.

## Layout

| Path | What |
|---|---|
| `boot/` | the boot loader: `stage1.s` readies the fast loader (`fast.s`) and loads `loader.s`, which loads the system; what it shows is a splash the build chooses (`-Splash`): `desktop/` (the logo, the icons, the bar) or `plain/` (the main program's name, large, and a wait icon that turns) |
| `pack/unpack.s` | the packed system: unpacks itself with exomizer's decruncher |
| `cfg/` | the linker files: `system.cfg` the kernel, `desktop.cfg` the main programs (`DESKTOP`, `programs/`), `program.cfg` loaded programs (o65), `boot.cfg` and `pack.cfg` |
| `src/kernel/` | the kernel: start-up (`start.s`, `system.s`), the main program (`mainprog.s`: reads it, runs it, starts it again when it ends), the kernel's jump table at `$0400` (`jumptab.s`), the memory manager (`memory.s`), the raster IRQ (`irq.s`), frames and frame hooks (`frame.s`), the screen's mode and the sprites (`video.s`), the keyboard's state (`keyboard.s`), the pointing devices' state (`devices.s`), the character set, arithmetic (`math.s`), the error page, the zero page |
| `src/io/` | input and output: requests (`io.s`), a drive's DOS (`dos.s`), the extensions and their chains (`ext.s`), loading them at start (`kxt.s`), reading programs (`file.s`), libraries and widgets (`library.s`), the o65 loader (`o65.s`), which unpacks packed files with exomizer's decruncher (`decrunch.s`) |
| `src/tv/` | Turbo Vision, part of `DESKTOP`: rectangles, drawing and the dirty parts, views, groups, the program, windows, the desktop, menus, dialogs, the controls, the memo |
| `src/desk/` | the rest of `DESKTOP`: its tag and room with the desktop's jump table and class tables (`main.s`), the desk the shell runs on (`desk.s`), applications (`app.s`), the pointer (`pointer.s`), its link to `EVENTS` (`evlink.s`, `evstubs.s`), its zero page and draw buffer, the kernel's table as it sees it (`kernel.s`) |
| `src/include/` | the system's own include files: the boot table, the o65 header, rectangles |
| `sdk/` | what programs build against: the jump tables (`kernel.inc`, `desktop.inc`), the zero page, the tag, the records of views, windows, menus and controls, the commands, requests, libraries and widgets |
| `ext/` | the extensions: `1351` the 1351 mouse, `JOY` a joystick in port 2, `IEC` the serial bus, for any drive |
| `libraries/` | the libraries: `DIRECTORY`, the directory reader; `EVENTS`, the event queue (packed on the disk) |
| `widgets/` | the widgets, libraries with view classes: `SCROLLBAR`, `LISTBOX`, `FILEDLG` (packed on the disk) |
| `programs/` | main programs other than the desktop, which `-Main` picks: `HELLO`, a test |
| `apps/` | the applications: `SHELL`, `FILER`, `NOTEPAD`, `EXTMANAGER`, `CALCULATOR` (packed on the disk) |
| `docs/` | the plan, and how to write applications |
| `tests/` | unit tests, run under sim65; `demo.s` and `directory.s` the old test screen; `tests/files` the programs they load |
