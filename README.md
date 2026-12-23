# SIXTYFOUR/64

An operating system for the real Commodore 64 whose user interface is
Turbo Vision: a desktop with windows you move, size, zoom and close, a
menu bar showing the active window's menus (as on the Macintosh), and
dialogs with buttons, input lines, check boxes and lists. Written in
6510 machine code, in the VIC-II's text mode.

Several applications run at once, loaded anywhere in memory; hardware
support comes as loadable KERNAL extensions (the 1351 mouse, a
joystick, the serial bus). It is the C64 member of the SIXTYFOUR family,
next to [SIXTYFOUR OS](https://github.com/quellabs/sixtyfour-pc) for
PCs, whose Turbo Vision is the reference for how views and events
behave.

Under the desktop lies a kernel of its own (memory, loading, frames,
input, the screen, drives, libraries), with a jump table at `$0400`.
The desktop is the kernel's main program; a game can be the main
program instead.

**Status:** steps 1 to 7 and 10 of [the plan](docs/plan.md) are built
(10's sound and demo skipped for now); step 8 is checked in VICE (1541,
1571, 1581); the REU (step 9) is built.

## Using it

The shell shows an icon for each drive; double-click one to open the
filer, which lists the drive's files and starts applications (double
click, or SPACE). Its File menu renames, deletes and copies files; the
extension manager (`EXTMANAGER`, started from the filer) chooses the
extensions loaded at the next start (`RAMDISK`, a drive in the REU's
memory, is off until turned on there, and needs `REU` on). `APPEARANCE`
chooses the desktop's pattern, its colour and the border's. `NOTEPAD` edits SEQ files, `CALCULATOR`
works with whole numbers. `KLONDIKE` is the patience, on the whole
screen: drag the cards, or double-click one to send it where it fits. `MINESWEEPER`
opens a field with the left button and flags it with the right one or F.

Click a window to bring it forward, drag its title to move it or its
bottom right corner to size it. The menu bar shows the system menu (≡)
and the active window's menus. RUN/STOP+RESTORE ends the active
application at once.

| Keys | What |
|---|---|
| F1 | the menu bar; cursor keys, RETURN to choose, RUN/STOP to close |
| C=+letter | an item's shortcut: C=+W close, C=+O open |
| C=+1 to C=+9 | bring that window forward |
| ← / SHIFT+← | the next or previous control in a dialog |
| RETURN / RUN/STOP | a dialog's default button, or cancel |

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
.\run.ps1                 # build and start it in VICE, a 1351 mouse in port 1
.\run.ps1 -Main HELLO     # another main program; -NoBuild starts the disk as it is
.\build.ps1 -Splash plain # another boot splash
```

In VICE, ALT+M grabs the PC's mouse for the 1351 and lets it go.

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
| `ext/` | the extensions: `1351`, `JOY`, `IEC` |
| `libraries/`, `widgets/` | shared libraries: `DIRECTORY`, `EVENTS`, `RECORDS`; `SCROLLBAR`, `LISTBOX`, `FILEDLG` |
| `apps/` | the applications: `SHELL`, `FILER`, `NOTEPAD`, `CALC64`, `CALCULATOR`, `EXTMANAGER`, `APPEARANCE`, `KLONDIKE`, `MINESWEEPER` |
| `programs/` | main programs other than the desktop: `HELLO` |
| `disk/` | the settings the build puts on the disk |
| `cfg/` | the linker files |
| `docs/` | the plan, and how to write programs |
| `tests/` | unit tests, run under sim65 |
