# The zero page

Who has which bytes of the zero page. The lowest addresses are the
kernel's, the desktop's come next, and everything above is for programs.

| Address | Bytes | Whose | What |
|---|---|---|---|
| `$00`–`$01` | 2 | the 6510 | its port: which ROMs and chips are banked in |
| `$02`–`$09` | 8 | shared | `r0` to `r3`: scratch, and arguments of calls |
| `$0A`–`$0D` | 4 | the kernel | `event`: the event being handled |
| `$0E`–`$0F` | 2 | the kernel | `ticks`: counts frames |
| `$10`–`$17` | 8 | the kernel | the unpacker, while a packed file loads (2 bytes free) |
| `$18`–`$5F` | 72 | the kernel | its own variables (19 bytes free) |
| `$60`–`$6F` | 16 | the main program | the desktop: `self`, `target`, `vector` and a pointer of its own (8 bytes free) |
| **`$70`–`$FF`** | **144** | **programs** | nothing of the system's |

The names and addresses programs need are in `sdk/sixtyfour.inc` and
`sdk/tag.inc` (`MAIN_ZP`, `$60`, and `PROGRAM_ZP`, `$70`).

## What a program may use

**An application on the desktop**, and the widgets and libraries it
calls:

- `r0` to `r3`, inside a handler. Any call into the system may change
  them.
- `$70` to `$FF`, inside a handler. The system does not touch them, but
  they are not given out: every application, widget and library may use
  the same ones. So a value there is lost when the handler returns, and
  at any call that may run another's code: a widget's or a library's
  entry, a dialog, drawing a view. What must last is kept in the
  program's own memory.
- `self` and `target`, as the view routines describe them
  ([Writing applications](applications.md)). `vector` is the desktop's.

**A main program that runs instead of the desktop**, such as a game, has
all of `$60` to `$FF` (160 bytes) and need share it only with the
libraries it uses. While the system starts, the boot loader uses `$90`
and `$FB` to `$FE`: what the program's `boot` entry puts there is lost
before `run`.

**A frame hook** interrupts whatever is running. It may use bytes its
main program keeps for it, but not `r0` to `r3`, nor bytes the
interrupted code may be using.

**A kernel extension** has `r0` to `r3`, and keeps the rest in its own
memory. Its `interrupt` entry uses no zero page.

## The kernel's variables

Programs do not use these; the linker places them (`KERNELZP` in
`cfg/system.cfg`), so their addresses may change with any build.

| Address | Bytes | Source | What |
|---|---|---|---|
| `$18`–`$1A` | 3 | `src/io/file.s` | the place in the piece of a file last read, and the registers kept for each byte |
| `$1B`–`$29` | 15 | `src/io/o65.s` | the loader's working values |
| `$2A`–`$2F` | 6 | `src/kernel/math.s` | multiplying and dividing |
| `$30`–`$49` | 26 | `src/kernel/memory.s` | the allocator's |
| `$4A`–`$5F` | 22 | | free |

**What belongs there:** a pointer that is used in place, and a variable
used in an inner loop, for each byte of a file or throughout a module.
That code is shorter with a variable in the zero page is no reason on
its own: the kernel's other variables are in its high memory (`BSS`, `HIBSS`
and `MAINBSS`).

## The start

Until the system has started, the zero page has other users too, none
of them below `$90`:

- the C64's KERNAL, in the boot loader's first stage: from `$90` up;
- the boot loader: `$90` and `$FB` to `$FE`;
- the unpacker in front of the packed system (`pack/unpack.s`), before
  the kernel runs: `$9E`, `$9F`, `$A7`, `$A8`, `$AE`, `$AF` and `$FB` to
  `$FF`.
