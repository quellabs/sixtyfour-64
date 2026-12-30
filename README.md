# SIXTYFOUR/64

An operating system for the real Commodore 64 whose user interface is
Turbo Vision: a desktop with windows you move, size, zoom and close, a
menu bar showing the active window's menus (as on the Macintosh), and
dialogs with buttons, input lines, check boxes and lists. Written in
6510 machine code, in the VIC-II's text mode.

Several applications run at once, loaded anywhere in memory; hardware
support comes as loadable KERNAL extensions (the 1351 mouse, a
joystick, the serial bus, an REU, a RAM disk, sound effects). It is the
C64 member of the SIXTYFOUR family, next to
[SIXTYFOUR OS](https://github.com/quellabs/sixtyfour-pc) for PCs, whose Turbo Vision is the reference for how views and events
behave.

Under the desktop lies a kernel of its own (memory, loading, frames,
input and events, the screen, drives, libraries), with a jump table at
`$0400`. The desktop is the kernel's main program; a game can be the main
program instead. The C64's own KERNAL only starts the boot loader and
helps it load the system; from then on neither it nor BASIC is used, and
all of the RAM is the system's.

A program may be larger than the memory it takes: parts of its code, its
segments, are read from its file when they are called, and make way when
the room is needed.

**Status:** steps 1 to 7 and 10 of [the plan](docs/plan.md) are built
(10's demo skipped for now), and so are the REU (step 9) and the
extension for sound effects, which the desktop and the games use. It is
checked in VICE, on PAL and NTSC, with a 1541, 1571 and 1581; not on a
real C64 yet (step 8).

## Using it

The shell shows an icon for each drive; double-click one to open the
filer, which lists the drive's files and starts applications (double
click, or SPACE). Its File menu renames, deletes and copies files; the
extension manager (`EXTMANAGER`, started from the filer) chooses the
extensions loaded at the next start (`RAMDISK`, a drive in the REU's
memory, is off until turned on there, and needs `REU` on). `APPEARANCE`
chooses the desktop's pattern, its colour and the border's. `MEMMAP` shows
the memory as a map, in colours for whose each block is, and follows it as
programs come and go; click a block, or go through them with the cursor
keys, to see which program's it is, its size and whether it can move, a
library's users, and what its owner has in the REU.

`CALC64` is a spreadsheet of 26 columns and 255 rows, with decimal
numbers and formulas (`=SUM(A1:A9)*2`; also `MAX`, `MIN`, `COUNT` and
`AVG`); with an REU a sheet may be larger than the C64's memory.
`NOTEPAD` edits SEQ files. Both cut, copy and paste with the desktop's
clipboard, between them too: select text or cells by dragging, or with C=
and a cursor key. A formula pasted has its references moved with it; a
`$` keeps a part where it was (`=$A$1*B2`). `CALCULATOR` works with whole numbers.
`KLONDIKE` is the patience, on the whole screen: drag the cards, or
double-click one to send it where it fits. `MINESWEEPER` opens a field
with the left button and flags it with the right one or F. `CHESS` is for
one player against the computer, or for two: click a piece and the board
shows where it can go. `SOKOBAN` has 139 levels: push every crate onto a
goal with the cursor keys or W, A, S and D; U takes
a move back. What is solved is kept in `SOKOBAN.DAT` on the system disk.
Its levels are from the Microban set by David W. Skinner, who lets them be
freely distributed as long as they are credited to him. `PAIRS` is the
card game Memory, with 6, 12 or 16 pairs: alone, with two players, or
against the computer, which remembers better at each of its three levels.

Click a window to bring it forward, drag its title to move it or its
bottom right corner to size it. The menu bar shows the system menu (≡)
and the active window's menus. RUN/STOP+RESTORE ends the active
application without asking; while a disk is read it waits for that, unless
pressed again.

| Keys | What |
|---|---|
| F1 | the menu bar; cursor keys, RETURN to choose, RUN/STOP to close |
| C=+letter | an item's shortcut: C=+W close, C=+O open |
| C=+cursor key | select text (`NOTEPAD`) or cells (`CALC64`); C=+X, C=+C, C=+V cut, copy, paste |
| C=+1 to C=+9 | bring the window with that number in its frame forward |
| ← / SHIFT+← | the next or previous control in a dialog |
| RETURN / RUN/STOP | a dialog's default button, or cancel |

## How it starts

`LOAD"*",8` and `RUN` start it. The files on the disk load in this order:

1. `SIXTYFOUR/64`, the boot loader's small first stage.
2. `LOADER`, its second stage: it shows the splash screen, reads the
   settings and loads `SYSTEM`.
3. `SYSTEM`, the kernel: it unpacks itself, moves its parts into place,
   most of it to the RAM under the KERNAL ROM, and takes over the machine.
4. The extensions the settings name, such as `IEC`, loaded by the kernel.
5. `DESKTOP`, the main program, or another in its place. The kernel then
   asks the drives who they are, and runs it.

## Writing programs

- [Writing applications](docs/applications.md): applications on the
  desktop: windows, controls, menus, dialogs and the desktop's jump
  table.
- [Writing programs for the kernel](docs/programs.md): what every
  program has from the kernel, and a main program of its own, such as
  a game.
- [The zero page](docs/zero-page.md): who has which bytes of it.

## Building and running

Needs PowerShell and:

- [cc65](https://cc65.github.io/): in `tools\cc65` (not in git),
  `$env:CC65_HOME` or on the PATH;
- [VICE](https://vice-emu.sourceforge.io/) 3.8: in
  `C:\GTK3VICE-3.8-win64\bin`, `$env:VICE_HOME` or on the PATH;
- [exomizer](https://bitbucket.org/magli143/exomizer/wiki/Home) 3.1:
  its source in `tools\exomizer` (clone it, then `mingw32-make` in
  `src`; not in git) or `$env:EXOMIZER_HOME`.

```
.\build.ps1               # build\sixtyfour64.d64
.\build.ps1 -Test         # and run the unit tests under sim65
.\build.ps1 -Debug        # a kernel that shows mistakes with memory at once
.\run.ps1                 # build and start it in VICE, a 1351 mouse in port 1
.\run.ps1 -Main HELLO     # another main program; -NoBuild starts the disk as it is
.\build.ps1 -Splash plain # another boot splash
```

In VICE, ALT+M grabs the PC's mouse for the 1351 and lets it go.

`python tools\record\record.py sokoban` records the built system in VICE as
`build\sokoban.gif`; with `--png` an animated PNG, with every frame. It needs
Python with Pillow. A clip is a script in `tools\record\clips`: what the
pointer and the keys do, and which waits are left out.

## Layout

| Path | What |
|---|---|
| `boot/` | the boot loader, and its splashes (`desktop/`, `plain/`) |
| `pack/` | the packed system, which unpacks itself |
| `src/kernel/` | the kernel |
| `src/io/` | requests, drives, extensions, the loader of programs and libraries |
| `src/tv/` | Turbo Vision |
| `src/desk/` | the rest of `DESKTOP`: its jump table, the desk, applications, the pointer |
| `src/include/` | the system's own include files |
| `sdk/` | what programs build against |
| `ext/` | the extensions: `1351`, `JOY`, `IEC`, `REU`, `RAMDISK`, `SOUND`; the serial bus's routines, which the boot loader shares |
| `libraries/`, `widgets/` | shared libraries: `DECIMAL`, `DIRECTORY`, `FONT`, `RECORDS`; `SCROLLBAR`, `LISTBOX`, `FILEDLG` |
| `apps/` | the applications: `SHELL`, `FILER`, `NOTEPAD`, `CALC64`, `CALCULATOR`, `EXTMANAGER`, `APPEARANCE`, `MEMMAP`, `KLONDIKE`, `MINESWEEPER`, `CHESS`, `SOKOBAN`, `PAIRS`; an application's segments in a folder of its name |
| `programs/` | main programs other than the desktop: `HELLO` |
| `disk/` | the settings the build puts on the disk |
| `cfg/` | the linker files |
| `docs/` | the plan, and how to write programs |
| `tests/` | unit tests, run under sim65 |
