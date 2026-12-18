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

**Status:** design only. Nothing is built yet. See [docs/plan.md](docs/plan.md).

## Tools

- [cc65](https://cc65.github.io/): ca65, ld65 (o65 output) and sim65
- [VICE](https://vice-emu.sourceforge.io/): `x64sc` and `c1541`
