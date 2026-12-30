# Writing programs for the kernel

What every program on SIXTYFOUR/64 has, the desktop or a game: the
kernel's part. The kernel runs one **main program** and gives it
memory, frames and frame hooks, the keyboard's and the pointing
devices' state, the screen and sprites, drives, libraries, arithmetic
and the error page, all through its jump table at `$0400`. `DESKTOP` is
the main program the system is built with: what it adds for
applications (views, windows, menus, dialogs, the event loop, its own
jump table at `$0500`) is in [Writing applications](applications.md).
The examples are `programs/hello.s` (`HELLO`), the smallest main
program, which uses the kernel alone, and the desktop's own source in
`src/desk/`.

## A main program

The kernel runs one main program, of `KIND_PROGRAM`: the one the build
names (`.\build.ps1 -Main <name>`, `DESKTOP` when not given), read from
the system drive at start. Its tag (the `PROGRAM` macro) names a `boot`
entry, called once it is read, a `run` entry, called once everything is
started, and its room, which the kernel copies to `MAIN_ROOM`: first
the entries the kernel calls (`MAIN_NMI`, `MAIN_BRK`, and with segments
`MAIN_SEGMENT`: `tag.inc`). When `run`
returns, the kernel starts it again from the disk: all the memory from
`OWNER_LIBRARY` on is given back first (the libraries' are
`OWNER_LIBRARY`, the main program's own `OWNER_MAIN`; the desktop gives
applications owners from 16). `programs/hello.s` (`HELLO`) is the
smallest: it takes `$8000` to `$87FF`, shows its own screen there with
a sprite that the mouse or the joystick moves, counts its runs in its
zero page and ends at a key.

Its source goes in `programs/`; `build.ps1` links each with
`cfg/desktop.cfg` and writes all of them to the disk. The boot loader
shows the program's own splash while it starts, `boot/<name>/` when
there is one, else the plain one (its name and a wait icon); `-Splash`
chooses another.

### A program elsewhere

A game or another large program is better kept in a repository of its
own. The build takes its folder:

```
..\sixtyfour-64\build.ps1 -Main GAME -Programs game -BuildIn build\disk
```

- `-Programs` is the folder with the main program's source, `GAME.s`
  here; every `.s` in it is a main program. Its includes are found from
  there.
- Its subfolder `placed` has the program's [placed files](#placed-files),
  each a `.s` with a line `; place: $5C00`, the address.
- `-BuildIn` is the folder everything is written in, `sixtyfour64.d64`
  and `.d81` too: this repository's `build` when not given.
- The disk has the system, the extensions and these files alone: no
  `DESKTOP`, application, library or widget.

## The zero page and registers

The zero page is shared, at fixed addresses (`sdk/sixtyfour.inc`): the
kernel has it to `$5F`, the main program from `$60` (`MAIN_ZP`) to
`$FF`. Of the kernel's part, programs use `r0` to `r3` (`$02` to `$09`,
scratch, two bytes each, arguments of some calls), `event` (`$0A`) and
`ticks` (`$0E`, counting frames). The desktop keeps `self`, `target` and
`vector` in its part and leaves `$70` and up to its applications
([Writing applications](applications.md)). Until `run` is called, the
KERNAL still uses `$90` and up. [The zero page](zero-page.md) has the
whole layout. The kernel's calls keep
neither `r0` to `r3` nor A, X and Y, unless the call says so.

## Memory

`mem_new_block` (A/X the size, Y the owner) gives a block that stays
where it is; `mem_new_handle` one the system may move while it is not
locked (`mem_lock`, `mem_unlock`), and may throw away while it is
purgeable. Take memory with an owner (`OWNER_MAIN` for the main program's own,
an application's for the desktop's applications): what an owner has is
given back together. Give back what is no longer needed
with `mem_dispose_block` or `mem_dispose_handle`.

**When blocks move.** The system moves a handle's block, or throws it away
or sends it to the REU when it may, only inside a call that needs memory:
never in the interrupt, nor while a program's own code runs. The jump
tables' lists mark those calls **M**. An address read from a handle that is
not locked holds until the next of them, and no longer:

- The calls that ask for memory are not the only ones. A call to a drive
  is one too, as opening a file to read it fast takes a buffer: so
  `do_io`, `dos_status`, `dos_command`, and whatever reads or writes a
  file.
- `mem_lock` moves others only when the block it locks was out in the REU
  and has to come back. The address it gives holds until `mem_unlock`.
- Giving memory back, `mem_unlock` and `begin_io` move nothing.
- A library's entry may do any of this, unless its include file says not.

A main program that needs memory at a fixed place (a bank for the
VIC-II, a screen, a character set) takes it with `mem_reserve` (A/X the
address, Y pages), best first, before much is loaded: what is moveable
there is moved, and it fails (C) only when something fixed is.

**The debug build** shows a mistake with memory at once, where the usual
system would work until the day a block moves. `.\build.ps1 -Debug`, or
`.\run.ps1 -Debug`, builds a kernel that does two things more; programs
are built as always.

- **Every block that may move, does.** Before each allocation, whoever
  asks for it, every handle's block that is not locked goes to another
  place, purgeable ones are thrown away and swappable ones are sent to the
  REU. The room a block leaves is filled with `$FF`. So an address kept
  across a call marked **M** that allocates is wrong the first time, and
  what is read there is plainly not the data. A block with no room to go
  to stays where it is.
- **The heap is checked** before and after each of these calls through the
  jump table: `mem_new_block`, `mem_dispose_block`, `mem_new_handle`,
  `mem_dispose_handle`, `mem_reallocate`, `mem_set_size`, `mem_lock`,
  `mem_unlock`, `mem_dispose_owner` and `owner_end`. When it is not whole
  the machine stops with the error page:

      Heap check 5 failed at $2A10,
      at the call at $7EFC.
      Whole before the call: yes.

  The first address is the block or the group of master pointers found
  wrong, the second the `JSR` of the call. "Yes" means the call itself
  broke the heap, or was given something wrong; "no" that it was broken
  already, by something written since the call before.

| Check | What must hold |
|---|---|
| 1 | the groups of master pointers are blocks of the system's, one naming the next |
| 2 | each block is at least a header long, and they follow one another to the heap's end |
| 3 | a block's kind and flags are known ones; a free block has no owner, any other has one |
| 4 | a handle's block and its master pointer name each other, and have one owner |
| 5 | every master pointer with an address has its block (a handle's block given back with `mem_dispose_block` gives this) |
| 6 | an owner of blocks, beyond the system, the libraries and the main program, has code of its own: a block taken for an owner that is not there |

The debug build is slower, purgeable code is read again each time it is
needed, and its kernel is some 950 bytes larger, in room the usual one
leaves free.

## Frames

`ticks` counts frames, and `frame_wait` returns at the next one, for a
main loop that runs once a frame. A **frame hook** is a routine the
kernel's raster interrupt calls itself, after its own work: in the
frame's round (below the text area, `HOOK_FRAME`) or in both, the
frame's and the one half a frame later (`HOOK_BOTH`), with the round in
A (0 or 1). It runs in the interrupt: keep it short, never wait, and
use no zero page the main loop uses. A main program's hooks are taken
out when it ends; an application's when that ends
([Applications](applications.md), "Starting and ending"). A program gets
no raster line of its own (docs/plan.md, "No raster splits").

One hook may come first (`HOOK_FIRST`): in both rounds, before the
extensions' work, so that what they do does not delay it. In the
half-way round it runs at raster line 97 or so, in the sixth row of text:
there a program may change the screen's mode, with that row blank, and
change it back in the frame's round. A second is refused (C) until the
first is taken out. Keep it as short as can be: the mouse is read after it.

## Input and events

The kernel keeps the input's state, read by the interrupt each frame:
which keys are down (`key_down`, or all of them with `key_matrix`), what
a key gives with the modifiers held (`key_char`), and how far the
pointing devices moved and which buttons they hold (`input_read`). A
game reads that state in its loop.

It also makes events of the keyboard's (`sdk/event.inc`): each frame it
puts keys going down and up, and a held key's repeat, into a queue of 63
events. `queue_get` gives the oldest, `queue_peek` the type of the next,
`queue_flush` forgets them all, and `queue_put` adds one of the
program's own, from its main loop or a frame hook, where `queue_peek`
may be called too. A program that reads
the state alone can leave the queue be: once it is full, new events are
lost. When a main program ends its events are forgotten; one that does
not want keys pressed while it was read calls `queue_flush` as it
starts. The desktop takes its
events from there and adds the mouse's itself, from its pointer (a move
only into an empty queue, so that moves never fill it, and with the
pointer's cell of the moment it is taken);
applications get their events from the desktop (`get_event`).

## The screen and sprites

The kernel shows its own text screen (bank 3, `$C000`, its characters
at `$C800`), which the desktop draws on. Its font is the character
ROM's second set with the lowercase letters at their ASCII codes, so
ASCII text shows as it is (capitals, digits, punctuation, lowercase;
bit 7 reversed); a main program with shapes of its own (the desktop's
frame lines and marks) writes its font over it. A main program that wants
another sets it with `video_mode` (`sdk/video.inc`): the mode, the
VIC-II's bank, and where in the bank the screen and the characters or
the bitmap are (`VIDEO_MEMORY(screen, graphics)`). Take that memory
first with `mem_reserve`. The error page shows the kernel's screen for
a moment and puts the program's back. Sprites are handed out:
`sprite_take` a given one or any free, `sprite_give` it back; the
desktop's pointer holds sprite 0. When the main program ends the
kernel's screen comes back and every sprite is free.

## Time

`ticks` counts frames. The byte at `FRAME_RATE` (`$04FE`, `tag.inc`)
tells how many there are in a second, as measured at the start: 50 on a
PAL machine, 60 on an NTSC one.

## Sound

A kernel extension of kind `KIND_SOUND` (`SOUND`) plays short effects. A
program finds its entries by the kind; when there is none, it goes on
without sound:

```
        .include "sound.inc"

        .segment "CODE"
        jsr     sound_find              ; once, at the start
        ; ...
        PLAY_EFFECT explosion           ; returns at once
        ; ...
        SOUND_PLAYER                    ; sound_find and play_effect

        .segment "RODATA"
explosion:
        EFFECT  40, $09, $00, 0, 0      ; priority, attack and decay,
                                        ; sustain and release, pulse, sweep
        STEP    40, WAVE_NOISE, NOTE_C4, -12
        EFFECT_END
```

`SOUND_PLAYER` puts two small routines in the program: `sound_find` looks
for the extension, and `play_effect` plays the effect at A/X, or does
nothing when there is none. A program that needs the other entries finds
the extension itself, with `kext_find`.

An effect has 1 to 14 steps: how many frames (fiftieths of a second, on
NTSC too), a waveform, a note, and what is added to the pitch each frame.
A step strikes its note; `NOTE_TIED` added to it only changes the pitch,
which is better for steps of a few frames: a note struck while another
sounds is heard some 30 ms late, which is the SID's doing.

- **The effect is copied,** so its memory may be used again after the call.
- **There are three voices.** When all play, a new effect takes the place of
  the one with the lowest priority, or is not played (C set) when they all
  have a higher one.
- **Every effect ends by itself.** `SND_STOP` ends the program's own at once;
  when the program ends, the kernel does it.
- **Only the main program and the active window's application are heard,**
  so on the desktop an application's sound stops when another window is
  chosen, and what it starts while it is not active is not heard
  ([Writing applications](applications.md), "Sound").
- The entries change `r0` and `r1`, and are for the main loop, not for a
  frame hook.

`sdk/sound.inc` has them all.

## Drives

The **system drive** is the drive the system was booted from: the main
program, the shell, the extensions and the shared libraries are there.
Its device number is the byte at `SYSTEM_DRIVE` (`$04FF`, `tag.inc`);
a program passes it where a call takes a drive (`ldy SYSTEM_DRIVE`,
`jsr app_start`).

Drives are reached through **requests** (`sdk/request.inc`): a record
naming the device (8 to 11), the unit (the channel: 2 to 14 for files,
15 the command channel), the command (`IO_OPEN`, `IO_READ`, `IO_WRITE`,
`IO_CLOSE`), the data and its length:

```asm
open_rq:    REQUEST 8, 2, IO_OPEN, name, NAME_LEN, 0   ; "NOTES,S,R"
read_rq:    REQUEST 8, 2, IO_READ, text, TEXT_SIZE, 0
```

`do_io` (A/X the request) does it and returns A its result: `IO_OK`,
`IO_END` (the end of the file: not a failure), or an error; `RQ_ACTUAL`
says how much was read or written. `begin_io` starts it and returns at
once; the request's reply view gets `CM_IO_DONE` when it is done, while
the desktop goes on.

A DOS command (scratch `S0:name`, rename `R0:new=old`, copy) is an
`IO_WRITE` to unit 15; the drive's status line (`00, OK,00,00`) is an
`IO_READ` from it. The system does both: `dos_command` (A the drive, r1
the command, Y its length) sends one and reads the status; `dos_status`
(A the drive) reads it alone. Both leave r1 at the status as text,
ending in 0, and C set when it is an error (20 and up) or the drive did
not answer; `jsr dos_status` then `lda r1`/`ldx r1 + 1`/`jmp error_box`
shows it as the drive gives it. Both wait for the drive.

To go on meanwhile, give `write_file` a request on `UNIT_DOS` with the
command: it returns at once, and the reply view gets `CM_IO_DONE` when
the drive has done it, however long that takes.

```asm
delete:     REQUEST 8, UNIT_DOS, IO_WRITE, text, TEXT_LEN, view ; "S0:NOTES"
```

`RQ_ERROR` is then `IO_OK`, `IO_DRIVE` (or `IO_NO_FILE`) for an error the
drive's status tells, or `IO_NO_DEVICE` or `IO_TIMEOUT` when none came.
The status, as text ending in 0, takes the command's place, so the
buffer has `COMMAND_STATUS` + 1 bytes and is left alone until then.

`drive_known` (A the device) says
whether a drive answered when the system started.

`do_io` and `load_file` return when the drive's work is done; until then
the program waits (the pointer still moves). What to show meanwhile is
the program's: the desktop's applications show the hourglass
(`pointer_set`, [Writing applications](applications.md)).

## Libraries and widgets

A **library** is code programs share, in a file of its own: read when
the first program whose tag names it starts, shared by every one that
does, and given back when the last one ends, as a Windows DLL. A
**widget** is a library that also gives view classes: the controls most
applications do without (`SCROLLBAR`, `LISTBOX`, `FILEDLG`). A plain
library gives only entries: `DIRECTORY` reads a drive's directory for
the file dialog, the filer and the extension manager, and sorts it. A library is
looked for on the drive of the program that needs it, then on the
system drive, where the shared ones are; so an application may bring
libraries of its own on its disk.

A program names what it needs in its tag, libraries and widgets alike.
`lib_find` (A/X the name) gives A/X its entry table and r1 its class
tables (0 for a plain library). The tag already holds the names: `NEEDS`
labels them `need_1` to `need_4` in order, so `dir_name = need_1` names
the first without a copy. `LIB_ENTRY` points a JMP of the program's at
an entry; `WIDGET_CLASS` puts one of a widget's classes in a view's
class field. How each is used is in its include file:
`sdk/directory.inc`, `sdk/scrollbar.inc`, `sdk/listbox.inc`,
`sdk/filedlg.inc`. A main program may also take one while it runs with
`lib_use` and give it back with `lib_release`; so may an application,
with some care ([Applications](applications.md), "Starting and
ending"). `widget_find`,
`widget_use`, `widget_release` and `WIDGET_ENTRY` are the same under
their older names.

Libraries are counted: each program (and each library) that needs one is
a user, an application once, however often it takes it. While it has users its code is locked in memory; after the last
it stays, purgeable, until the room is wanted, and is read again when
asked for after it was thrown away. Its data is one block for every
caller, not one each. Three rules follow for whoever writes a library:

- A library taken into use again may still be in memory, with its
  variables as its last user left them, not as its file has them: it
  sets up what it needs on each call, and keeps nothing of a caller's
  between calls (a list's state lives in its view's record).
- A library it uses may have been thrown away and read again at another
  address meanwhile: it finds it with `lib_find` each time, and keeps no
  address of another library's between calls.
- It puts in no frame hook. It may be thrown away once no one uses it, and
  the interrupt would go on calling it. A program that needs one puts in a
  hook of its own, which may call the library.

A library's tag is written with `LIBRARY version, entries, name, needs`,
a widget's with `WIDGET version, classes, entries, name, needs`; their
kinds are `KIND_LIBRARY` (18) and `KIND_WIDGET` (17), and where a library
is asked for, both are taken.

**Packed files.** The build packs applications, libraries and widgets
(not extensions) with exomizer, their code and their data, so each is
smaller on the disk and is read that much faster. Bit 7 of the kind in
the file's header (`KIND_PACKED`) says a file is packed. The system
unpacks each part straight into its place as it is read, with exomizer's
decruncher (the routine the system itself is unpacked with at start).
Libraries and widgets have their relocation tables packed too, the
header option `O65_PACKED` giving their size unpacked: the system
unpacks those into a block it gives back once the file is loaded. An
application's tables are plain, so loading it takes no room beyond its
own, which counts when other applications are running. A program does
nothing for any of this; the tag in memory never has the bit.

## Segments

A **segment** is a part of a program's code that is read when it is
wanted and thrown away when the room is needed. It is a library of one
program's own: a record of the program's file, known by its number, from
1 (at most 8). Its tag is written with `SEGMENT number, version, entries,
needs`. Applications and main programs can have them.

- It is used with the libraries' calls: `lib_use` reads it if need be
  and gives its entries, `lib_find` finds it in memory, `lib_release`
  gives it back. Its name for them is made with `SEGMENT_NAME number,
  tag`, the tag the program's own; r1 is then the program's data block,
  not class tables. From `lib_use` to the last `lib_release` it stays in
  memory and keeps its variables; after that it may go at any time, and
  its variables with it.
- An application on the desktop has easier calls, which it uses instead
  ([Writing applications](applications.md), "Segments").
- `jsr app_data` in a segment (the `SEGMENT` macro adds the routine)
  points r0 at the program's data block: its `DATA`, then its `BSS`. What must
  outlast the segment is kept there.
- Nothing outside a segment may keep an address in it once it is given
  back.
- Whoever ends a program calls `owner_end` with its owner, which forgets
  its segments with all else it has. For the main program the kernel does
  so.

A drive that runs a 1541's DOS goes straight to a segment; on any other
the file is read up to it, which takes as long as loading that much.

## Placed files

A **placed file** has data that belongs at a fixed address: a picture, a
character set. The loader unpacks that part straight to its place, so it
takes no room in the heap on the way. The rest goes in the heap as any
file's, its addresses fixed.

- Its source starts with `PLACED version` in the segment `TAG`; what
  follows is the program's to say. `TAG`, `CODE` and `RODATA` go in the
  heap, `DATA` and then `BSS` to the place. It is linked with
  `cfg/placed.cfg`, `__PLACE__` being the address.
- The program takes the memory there first (`mem_reserve`). **The kernel
  does not check that it has.**
- `load_file` reads it, asked for `KIND_PLACED`, and gives A/X its tag. No
  other call takes one.
- To give back what is in the heap, take the handle from the block's
  header (the word at the tag less `HEADER`, plus `H_MASTER`) and call
  `mem_dispose_handle`. The data stays where it is.
- When the file cannot be read, nothing is kept in the heap, but part of
  the data may have been written.

## Arithmetic

`mul8` multiplies two bytes (A, X) into A/X. `mul32` and `div32` work on
32-bit numbers in the zero page, low byte first: the first in `r0` and
`r1` (`$02` to `$05`), the second in `r2` and `r3` (`$06` to `$09`).
`mul32` leaves the product's low 32 bits in `r0`/`r1`, with C set when it
did not fit; `div32` the quotient in `r0`/`r1` and the remainder in
`r2`/`r3`, with C set (and nothing changed) when dividing by 0. All are
unsigned; the calculator shows how to add signs.

## The error page

For what a program cannot go on from, or can only go on from once the
user has seen it: `error_page` (A/X a text: lines of at most 36
characters, each ended by RETURN, the whole by 0) shows the kernel's
error page over whatever the screen shows and waits for a key or a
mouse button, then puts the program's screen back. `error_halt` shows it
and stops the machine; `system_crash` (A/X an address) says where the
system stopped. The desktop shows a program's errors in a box of its
own (`error_box`) instead.

## The jump tables

Programs call the system through two jump tables, each a JMP for every
routine at a fixed address, so the system can change without breaking
them (docs/plan.md, "The kernel on its own"):

- **the kernel's**, at `$0400`, in the order `sdk/kernel.inc` gives:
  what every program on the kernel has, the desktop or a game;
- **the desktop's**, at `$0500` (the main program's room, tag.inc's
  `MAIN_ROOM`), in the order `sdk/desktop.inc` gives: views, windows,
  dialogs, commands and the shell's. The kernel copies it there when it
  loads `DESKTOP`, with the class tables at `$0600` and the draw buffer
  at `$06C0` after it ([Writing applications](applications.md) lists
  it).

`sixtyfour.inc` names each entry's address after its routine, so a call
is `jsr open_window` either way. Entries are only added at the end of a
table, raising `API_VERSION`; a file built for an older table keeps
working, back to `API_OLDEST`: an older file is refused.

**The kernel's** (`$0400`). **M** marks a call that may move or throw away
the blocks of handles that are not locked ("Memory"):

| Entry | Takes | Gives |
|---|---|---|
| **Memory** (each changes r0 to r3) | | |
| `mem_new_block` **M** | A/X size, Y owner | A/X the block; C no room |
| `mem_dispose_block` | A/X the block | |
| `mem_new_handle` **M** | A/X size, Y owner | A/X the handle; C no room |
| `mem_dispose_handle` | A/X the handle | |
| `mem_reallocate` **M** | A/X new size, r1 the handle | a new block, what it held lost; C no room |
| `mem_lock` **M**, `mem_unlock` | A/X the handle | |
| `mem_purgeable`, `mem_unpurgeable` | A/X the handle | |
| `mem_compact` **M** | | |
| `mem_largest` | | A/X the largest free block |
| `mem_dispose_owner` | Y an owner | all its blocks and handles given back |
| `mem_owner_of` | A/X an address | A its block's owner; C in none |
| **Pointing devices** (for input extensions: they report, the kernel keeps it) | | |
| `input_move` | A across, Y down, signed | added to the movement `input_read` gives |
| `input_buttons` | A the `BUTTON_` bits a device holds | |
| `input_port1` | | A control port 1's lines |
| **Requests and drives** | | |
| `begin_io` | A/X the request | |
| `do_io` **M** | A/X the request | A its result |
| `io_reply` | A/X the request (for extensions) | |
| `io_queue` | A/X a request, r1 a queue (4 bytes: first, last) | put at its end, linked by `RQ_NEXT`; changes r0, r2 |
| `io_take_reply` | | C set when a reply waits: A/X its request |
| `io_drop` | r1 a queue (for extensions, when `begin_io` is called with X 0) | the requests `owner_end` is about taken out; changes r0 to r3 |
| `ext_idle` **M** | | a piece of the extensions' work done |
| `drive_known` | A a device | C clear when a drive answered at start |
| `dos_status` **M** | A a drive | r1 its status as text; C an error |
| `dos_command` **M** | A a drive, r1 the command, Y its length | as `dos_status` |
| **Programs and libraries** (also `widget_find`, ...) | | |
| `load_file` **M** | r1 a name (from `API_VERSION` 36 also a 0 and a place on the disk, `sdk/request.inc`), A a kind, X the drive, Y an owner | A/X its tag; C failed: A why (an `O65_` error, 0 not opened), X the kind for `O65_WRONG_KIND` |
| `lib_find` | A/X the name | A/X its entries, r1 its classes (0: none) |
| `lib_use` **M** | A/X the name: read if need be | the same; C failed, Y why, as `use_list` |
| `lib_release` | A/X the name | one user less; nothing for an application that does not have it |
| `lib_users` | A/X the name | A how many users it has; C not in memory |
| `seg_call` **M** (from `API_VERSION` 35) | `SEG_CALL segment, n`: a segment's entry ([Writing applications](applications.md), "Segments") | as the entry gives |
| `seg_hold` **M** (from `API_VERSION` 35) | A a segment's number, or 0 | kept in memory, with its variables; 0: the one held no longer |
| `use_list` **M** | r1 a list of names, X the drive to look on first | each taken into use (from there, else the system drive); C failed, A/X which, Y why: `O65_NO_ROOM` no memory for it, another `O65_` error, or 0 (not found, or no free slot) |
| `release_list` | r1 a list of names | each given back |
| `skip_name` | r1 a tag, Y where a name is in it | r1 past it |
| **The end of a program** | | |
| `owner_end` | Y an owner | all it has taken back: its frame hooks, requests, segments, the libraries it uses, its memory; changes r0 to r3 |
| **RUN/STOP+RESTORE** | | |
| `nmi_later` | jumped to by `MAIN_NMI` in place of its `rti` | `MAIN_NMI`, which gets the keys with C set, called again with C clear when the next interrupt ends or `do_io` returns |
| `nmi_hold` | (for extensions) | RESTORE does nothing until `nmi_free`, for timing to the cycle: some ms at most; changes A |
| `nmi_free` | | ends `nmi_hold`; changes A |
| **The error page** | | |
| `error_page` | A/X a text | shown until a key |
| `error_halt` | A/X a text | shown, and the machine stopped |
| `system_crash` | A/X an address | "The system has stopped at", the machine stopped |
| **Arithmetic** | | |
| `mul8` | A times X | A/X the product |
| `mul32` | r0/r1 times r2/r3 | r0/r1; C too large |
| `div32` | r0/r1 by r2/r3 | r0/r1, r2/r3 the remainder; C by 0 |
| **Frames** (from `API_VERSION` 5) | | |
| `frame_wait` | | returns at the next frame |
| `frame_hook` | A/X a routine, Y `HOOK_FRAME`, `HOOK_BOTH` or `HOOK_FIRST` | C no room (at least 8 fit), or there is a first |
| `frame_unhook` | A/X a routine | |
| `hooks_end` | Y an owner | the hooks in its memory taken out, when that has to come before `owner_end`; changes r0 and r1 |
| **Input** (from `API_VERSION` 6) | | |
| `key_down` | A a key (row * 8 + column) | Z clear when it is down |
| `key_char` | A a key, X the `MOD_` bits | A its code; Z `KEY_NONE` |
| `key_matrix` | | A/X the 8 rows (1 = down), then the `MOD_` bits |
| `input_read` | | A across, Y down (signed, since the last call), X the `BUTTON_` bits |
| **The screen and sprites** (from `API_VERSION` 7) | | |
| `video_mode` | A a `VM_` mode, X the bank (0 to 3), Y `VIDEO_MEMORY` | C not a mode or bank |
| `mem_reserve` **M** | A/X an address, Y pages | A/X it, a fixed block of `OWNER_MAIN`; C something fixed there, or not in the heap |
| `sprite_take` | A a sprite (0 to 7) or `SPRITE_ANY` | A the sprite; C taken |
| `sprite_give` | A a sprite | free, and off |
| **Memory** (from `API_VERSION` 9) | | |
| `mem_set_size` **M** | A/X new size, r1 the handle | what it holds kept (as much as fits); grown where it is if the blocks after it are free, else moved, unless locked; C no room, the handle as it was |
| `mem_swappable` | A/X the handle (not code) | its block may wait in expansion memory while room is short |
| `mem_unswappable` **M** | A/X the handle | no longer, and its block back first if it was out |
| **Kernel extensions** | | |
| `kext_find` | A a kind (`KIND_MEMORY`, `KIND_SOUND`) | A/X its entry table, Y the version of its entries; C none |
| `device_take` | A a device (in an extension's start only) | its requests go to the extension; C taken, or not one |
| `device_message` | A a drive (in an extension's start only) | A/X what it said at the start; C it did not answer |
| **Events** | | |
| `queue_get` | | the oldest event, in `event`; C none |
| `queue_peek` | | A the next event's type; C none |
| `queue_put` | A/X an event's 4 bytes | put after the others, from a frame hook too; C full (uses no zero page) |
| `queue_flush` | | the events waiting forgotten |
