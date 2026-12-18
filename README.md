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

**Status:** steps 1 and 2 of [the plan](docs/plan.md). The system
starts with BASIC and the KERNAL banked out, the screen in VIC bank 3
with its own character set, and an interrupt that reads the 1351 mouse
and the keyboard into an event queue. Views write rows of cells straight
into screen RAM, cut to their owners and against the views in front,
with drop shadows; up to four dirty parts are drawn again. The test
screen shows three overlapping windows. The front one moves with the
cursor keys, or by dragging its title: as on the Mac, an outline follows
the pointer and the window is drawn again where you let go.

## Building and running

Needs PowerShell and:

- [cc65](https://cc65.github.io/) (ca65, ld65, cl65, sim65): in
  `tools\cc65` (unpack the Windows snapshot there; it is not in git), or
  in `$env:CC65_HOME`, or on the PATH;
- [VICE](https://vice-emu.sourceforge.io/) 3.8 (`x64sc`, `c1541`): in
  `C:\GTK3VICE-3.8-win64\bin`, or in `$env:VICE_HOME`, or on the PATH.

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
| `src/start.s` | the BASIC line and the copier that puts the parts in place |
| `src/system.s` | start-up |
| `src/demo.s` | the test screen of the step being built |
| `src/draw.s` | drawing: rows cut against the views in front, shadows |
| `src/dirty.s` | the parts of the screen waiting to be drawn again |
| `src/rect.s` | rectangles in signed bytes |
| `src/view.inc` | the view record |
| `src/irq.s` | the raster IRQ, the NMI and the vectors at `$FFFA` |
| `src/keyboard.s` | the keyboard matrix scan (from quellabs/c64) |
| `src/mouse.s` | the 1351 mouse and the pointer sprite (from quellabs/c64) |
| `src/queue.s` | the event queue |
| `src/charset.s` | the character set: ROM letters and our own shapes |
| `tests/` | unit tests, run under sim65 |
