# Writing applications

How to write an application for SIXTYFOUR/64: what a file needs, how it
starts and ends, how its windows, controls, menus and commands work, how
it reaches drives, and every jump table entry it may call. The examples
are the applications in `apps/`: `calculator.s` is the shortest whole
one; `notepad.s` reads and writes files; `extmanager.s` reads the
directory and tags, shows a list box and writes a list; `filer.s` uses
libraries and widgets and the drive's DOS commands; `shell.s` draws views of its own
on the desktop.

## The file

An application is an o65 file of type USR on any drive, with no suffix:
`CALCULATOR`, `NOTEPAD`. The system loads it wherever there is room and
fixes its addresses (relocation), so it is written as ordinary ca65
source with no fixed address.

Put the source in `apps/`: `build.ps1` assembles every `apps/*.s` with
the SDK (`sdk/`) on the include path, links it with `cfg/program.cfg`
and writes it to the disk under its file name in lower case (the C64
shows it in capitals). An `.icn` beside it, of the same name, becomes
its icon.

The segments are `TAG` (first, always), `CODE`, `RODATA`, `DATA` and
`BSS`. A program has no zero page of its own: it shares the system's
(below). `BSS` is cleared when the file is loaded; `DATA` holds its
initial values, and as an application is loaded again each time it
starts, these are fresh every time.

```asm
        .include "sixtyfour.inc"        ; the jump table, the zero page, the tag
        .include "event.inc"            ; events, keys
        .include "commands.inc"         ; command numbers
        .include "view.inc"             ; views, groups, classes
        .include "window.inc"           ; windows
        .include "controls.inc"         ; buttons, labels, input lines, ...

        .segment "TAG"
        APPLICATION 1, init, quit, "CALCULATOR"
```

## The tag

The tag is the first thing in the file's code. It says what kind of file
it is, which version of the jump table it needs, and for an application:

| Field | What |
|---|---|
| version | the application's own version, a byte |
| `init` | called once it is loaded, with its owner in A |
| `quit` | called when it ends, before its windows go and its memory is given back |
| name | its name, as the system menu lists it |
| libraries | up to four libraries or widgets it needs: read before `init` (see Libraries and widgets) |

`APPLICATION 1, init, quit, "FILER", "DIRECTORY", "LISTBOX", "SCROLLBAR"`
names a library and two widgets; `APPLICATION 1, init, quit, "CALCULATOR"` none.

## Starting and ending

The filer starts an application when its file is double-clicked (or
chosen with SPACE or File, Open) in a drive's window, from that drive; a
program may start one by name with `app_start` (Y the drive it is on),
or with `app_open`, which reads it from the system drive and passes it
an argument (the shell passes FILER a drive). The system loads the file
and the libraries its tag names (from the application's own drive first,
then from the system drive), then calls `init` with the application's
**owner** in A: a number that marks everything it has. X holds
`app_open`'s argument, or 0.

`app_open` on an application that runs already starts no second copy:
it broadcasts `CM_APP_OPEN` to the desktop's windows, with the
application's owner in the info's first byte and the argument in its
second. Its window handler checks the owner and opens what was asked
(FILER opens or brings forward the drive's window). Keep it: windows are
opened with it, and memory taken with it.

`init` makes the application's windows and opens them with
`open_window` (A/X the window, Y the owner). It must return: the event
loop is the system's, and the application lives in its windows' event
handlers from then on.

An application ends:

- when its last window closes (its close box, C=+W, or a button with
  `CM_CLOSE`);
- when it calls `app_quit` (Y its owner): its windows are asked first
  (`valid` with `CM_QUIT`), so one with unsaved changes can ask the user;
- from the system menu's Quit (the same);
- with RUN/STOP+RESTORE, at once, without asking: for one that hangs.

Each way, the ending waits until none of its code is running; then
`quit` is called, its windows are taken off the desktop and all its
memory is given back, by owner. `quit` needs to give back nothing the
owner holds; it has only to let go of what the system cannot know
about.

## The zero page and registers

The zero page is shared, at fixed addresses (`sdk/sixtyfour.inc`): the
kernel's (`r0` to `r3`, `event`, `ticks`) and, in the main program's,
the desktop's (`self`, `target`, `vector`):

| Name | Address | What |
|---|---|---|
| `r0` to `r3` | `$02` to `$09` | scratch, two bytes each; arguments of some calls |
| `self` | `$0A` | the view being worked on |
| `target` | `$0C` | another view: the one inserted, removed, ... |
| `vector` | `$0E` | the desktop's, for calls through a pointer |
| `event` | `$10` | the event being handled, four bytes |
| `ticks` | `$14` | counts frames |

`r0` to `r3` may be used inside a handler, but are not kept between
events, nor across calls into the system: a value needed after a call
is kept in the program's own memory. A, X and Y are not kept by calls
either, unless the call says so. `self` is kept by the view routines,
unless they say otherwise; `PUSH_SELF` and `POP_SELF` save it around
work on another view.

## Views, windows and classes

The user interface is Turbo Vision's: views in groups, a window being a
group with a frame. A view is a record (`sdk/view.inc`): its class, its
owner, its links, its place and size in its owner, its state, options
and the events it takes; a control's or window's own fields follow. The
macros declare them in `DATA`:

```asm
window:     WINDOW_OF calc_class, 9, 4, 20, 13, title, 0, WF_MOVE | WF_CLOSE, 0, 0
display:    STATIC_TEXT 2, 2, 15, 1, shown
key7:       BUTTON 2, 4, 3, t7, CM_KEY + 7, 0
```

`WINDOW_OF` takes the class, the place and size (on the desktop), the
title, the number C=+number brings forward (1 to 9, or 0), the `WF_`
flags (move, size, zoom, close), the menu list (0 for the desk's) and
the command set (0 to leave the one in force). Places of the views in
a window are counted from its top left corner, frame included.

A window is put together before it is opened: `self` the window,
`window_init` puts its frame in; then each view, in tab order, goes in
with `insert` (`target` the view); `select_next` (A 0) makes the first
one that can be selected current. Then `open_window`.

A class is a table of six routines (`CLASS_DRAW`, `CLASS_HANDLE_EVENT`,
`CLASS_SET_STATE`, `CLASS_CHANGE_BOUNDS`, `CLASS_VALID`,
`CLASS_SHUTDOWN`). The system's classes (`sdk/classes.inc`) are used as
they are: `button_class`, `static_text_class`, `input_line_class` and so
on; the macros fill them in. An application's own class builds on the
system's routines, which the jump table has for this, replacing those it
needs to:

```asm
calc_class:
        .word   view_draw, calc_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown
```

Its handler calls the window's first, then looks at what is left:

```asm
calc_handle_event:
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        ...                             ; a command of its own
        jsr     clear_event             ; taken
@done:
        rts
```

`CLASS_VALID` is asked with a command (A) before a window closes
(`CM_CLOSE`) or the application quits (`CM_QUIT`); C set refuses.
`CLASS_SHUTDOWN` comes before the view goes away: the notepad and the
shell give their blocks back there.

## Events and commands

`event` holds the event being handled: `EVENT_TYPE` one `EV_` bit, then
for keys the code (`EVENT_CODE`, a character or `KEY_`), the modifiers
(`EVENT_MODS`: `MOD_SHIFT`, `MOD_CBM`, ...); for the mouse the cell; for
commands and broadcasts the command (`EVENT_COMMAND`) and its info
(`EVENT_INFO`, two bytes). A handler that takes an event clears it with
`clear_event`, so nothing else acts on it.

Buttons and menu items send **commands**. The system's are below 100
(`sdk/commands.inc`: `CM_OK`, `CM_CANCEL`, `CM_CLOSE`, ...); an
application's own start at `CM_USER` (100). A command goes to the
active window and down to its current view; what nobody took goes up to
the window's own handler. A window's command set (`W_COMMANDS`, 32
bytes, a bit for each command) says which are enabled while it is
active: `enable_command`, `disable_command`, `command_enabled`. A
disabled command's buttons and menu items are grey.

## Menus

The menu bar shows the active window's menus (`W_MENU`), or the desk's
(the shell's File, Drives and Special) when the window has none. A menu
list is a count and the menus; a menu its title, a count, and its items
(`sdk/menu.inc`):

```asm
menu_list:  .byte 1
            .word file_menu
file_menu:  .word file_title
            .byte 3
            ITEM  CM_OPEN, 'o', open_text        ; C=+O
            SEPARATOR
            ITEM  CM_NOTEPAD_QUIT, 'q', quit_text
```

An item sends its command as a button does; its letter is its shortcut
with C=.

## Dialogs and message boxes

A dialog (`DIALOG`) is a window run modally: `dialog_run` (A/X the
dialog, put together as a window) returns the command it ended with
(`CM_OK`, `CM_CANCEL`, ...). In it, RETURN presses the default button
(`BF_DEFAULT`), RUN/STOP cancels, ← moves to the next control.
`message_box` shows a text (r1; RETURN starts a new line) with the
buttons and kind A says (`MB_OK`, `MB_YES_NO`, ... with `MB_ERROR`,
`MB_CONFIRMATION`, ...) and returns the command chosen. `error_box`
(A/X the text) is the common case: OK, as an error, and C set, so a
routine can end on a failure with `jmp error_box`.

## Drawing views of its own

A view of the application's own class draws itself in `CLASS_DRAW` a row
at a time: it fills the draw buffer (`buf_code`, `buf_color`, from
`buf_at` on) with `buf_fill` and `buf_text`, then `write_row` (A the
column, X the row, Y the cells) puts it in `self`, cut against the views
in front. `draw_view` asks for `self` to be drawn again; the drawing
happens when the system next draws what changed. `mouse_rel` gives the
mouse's cell in `self` (`rel_x`, `rel_y`).

## Memory

`mem_new_block` (A/X the size, Y the owner) gives a block that stays
where it is; `mem_new_handle` one the system may move while it is not
locked (`mem_lock`, `mem_unlock`), and may throw away while it is
purgeable. Take memory with the application's owner: it is all given
back when the application ends. Give back what is no longer needed
with `mem_dispose_block` or `mem_dispose_handle`.

A main program that needs memory at a fixed place (a bank for the
VIC-II, a screen, a character set) takes it with `mem_reserve` (A/X the
address, Y pages), best first, before much is loaded: what is moveable
there is moved, and it fails (C) only when something fixed is.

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
shows it as the drive gives it. `drive_known` (A the device) says
whether a drive answered when the system started.

## Libraries and widgets

A **library** is code programs share, in a file of its own: read when
the first program whose tag names it starts, shared by every one that
does, and given back when the last one ends, as a Windows DLL. A
**widget** is a library that also gives view classes: the controls most
applications do without (`SCROLLBAR`, `LISTBOX`, `FILEDLG`). A plain
library gives only entries: `DIRECTORY` reads a drive's directory for
the file dialog, the filer and the extension manager. A library is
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
`sdk/filedlg.inc`. A program may also take one while it runs with
`lib_use` and give it back with `lib_release`. `widget_find`,
`widget_use`, `widget_release` and `WIDGET_ENTRY` are the same under
their older names.

Libraries are counted: each program (and each library) that needs one is
a user. While it has users its code is locked in memory; after the last
it stays, purgeable, until the room is wanted, and is read again when
asked for after it was thrown away. Its data is one block for every
caller, not one each. Two rules follow for whoever writes a library:

- A library taken into use again may still be in memory, with its
  variables as its last user left them, not as its file has them: it
  sets up what it needs on each call, and keeps nothing of a caller's
  between calls (a list's state lives in its view's record).
- A library it uses may have been thrown away and read again at another
  address meanwhile: it finds it with `lib_find` each time, and keeps no
  address of another library's between calls.

A library's tag is written with `LIBRARY version, entries, name, needs`,
a widget's with `WIDGET version, classes, entries, name, needs`; their
kinds are `KIND_LIBRARY` (18) and `KIND_WIDGET` (17), and where a library
is asked for, both are taken.

**Packed files.** The build packs applications, libraries and widgets
(not extensions) with exomizer, all after the header, so each is a third
smaller on the disk and is read that much faster. Bit 7 of the kind in the file's header (`KIND_PACKED`)
says a file is packed, and the header option `O65_PACKED` its size
unpacked. The system unpacks it as it is read, with exomizer's
decruncher (the routine the system itself is unpacked with at start),
into a block it gives back once the file is loaded. A program does
nothing for it; the tag in memory never has the bit.

## Arithmetic

`mul8` multiplies two bytes (A, X) into A/X. `mul32` and `div32` work on
32-bit numbers in the zero page, low byte first: the first in `r0` and
`r1` (`$02` to `$05`), the second in `r2` and `r3` (`$06` to `$09`).
`mul32` leaves the product's low 32 bits in `r0`/`r1`, with C set when it
did not fit; `div32` the quotient in `r0`/`r1` and the remainder in
`r2`/`r3`, with C set (and nothing changed) when dividing by 0. All are
unsigned; the calculator shows how to add signs.

## A main program

The kernel runs one main program, of `KIND_PROGRAM`: the one the build
names (`.\build.ps1 -Main <name>`, `DESKTOP` when not given), read from
the system drive at start. Its tag (the `PROGRAM` macro) names a `boot`
entry, called once it is read, a `run` entry, called once everything is
started, and its room, which the kernel copies to `MAIN_ROOM`: first
the two entries the kernel calls (`MAIN_NMI`, `MAIN_BRK`). When `run`
returns, the kernel starts it again from the disk: all the memory from
`OWNER_LIBRARY` on is given back first (the libraries' are
`OWNER_LIBRARY`, the main program's own `OWNER_MAIN`; the desktop gives
applications owners from 16). `programs/hello.s` (`HELLO`) is the smallest: it
takes `$8000` to `$87FF`, shows its own screen there with a sprite that
the mouse or the joystick moves, counts its runs in its zero page and
ends at a key.
Its source goes in `programs/`; `build.ps1` links each with
`cfg/desktop.cfg` and writes all of them to the disk.

## Frames

`ticks` counts frames, and `frame_wait` returns at the next one, for a
main loop that runs once a frame. A **frame hook** is a routine the
kernel's raster interrupt calls itself, after its own work: in the
frame's round (below the text area, `HOOK_FRAME`) or in both, the
frame's and the one half a frame later (`HOOK_BOTH`), with the round in
A (0 or 1). It runs in the interrupt: keep it short, never wait, and
use no zero page the main loop uses. A main program's hooks, and its
libraries', are taken out when it ends. A program gets no raster line
of its own: no splits (docs/plan.md, "No raster splits").

## Input and events

The kernel keeps the input's state, read by the interrupt each frame:
which keys are down (`key_down`, or all of them with `key_matrix`), what
a key gives with the modifiers held (`key_char`), and how far the
pointing devices moved and which buttons they hold (`input_read`). A
game reads that state in its loop.

Events are the `EVENTS` library's (`sdk/events.inc`): its queue, filled
from a frame hook with keys going down and up and a held key's repeat.
A main program that wants events names `EVENTS` in its tag, points JMPs
of its own at the entries it calls (`LIB_ENTRY`), and calls `EV_START`
once; `EV_GET` then gives the oldest event, and `EV_PUT` adds one, from
the main loop or a frame hook. The desktop does this (`src/desk/evlink.s`)
and adds the mouse events itself, from its pointer: applications get
their events from the desktop as before.

## The screen and sprites

The kernel shows its own text screen (bank 3, `$C000`, its characters
at `$C800`), which the desktop draws on. A main program that wants
another sets it with `video_mode` (`sdk/video.inc`): the mode, the
VIC-II's bank, and where in the bank the screen and the characters or
the bitmap are (`VIDEO_MEMORY(screen, graphics)`). Take that memory
first with `mem_reserve`. The error page shows the kernel's screen for
a moment and puts the program's back. Sprites are handed out:
`sprite_take` a given one or any free, `sprite_give` it back; the
desktop's pointer holds sprite 0. When the main program ends the
kernel's screen comes back and every sprite is free.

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
  at `$06C0` after it.

`sixtyfour.inc` names each entry's address after its routine, so a call
is `jsr open_window` either way. Entries are only added at the end of a
table, raising `API_VERSION`; a file built for an older table keeps
working, back to `API_OLDEST` (6, when `queue_get` left the kernel's
table for the `EVENTS` library): an older file is refused.

"Keeps self" is the rule for the view routines; where a routine takes
`self`, set it first.

**The kernel's** (`$0400`):

| Entry | Takes | Gives |
|---|---|---|
| **Memory** (each changes r0 to r3) | | |
| `mem_new_block` | A/X size, Y owner | A/X the block; C no room |
| `mem_dispose_block` | A/X the block | |
| `mem_new_handle` | A/X size, Y owner | A/X the handle; C no room |
| `mem_dispose_handle` | A/X the handle | |
| `mem_reallocate` | A/X new size, r1 the handle | C no room |
| `mem_lock`, `mem_unlock` | A/X the handle | |
| `mem_purgeable`, `mem_unpurgeable` | A/X the handle | |
| `mem_compact` | | |
| `mem_largest` | | A/X the largest free block |
| `mem_dispose_owner` | Y an owner | all its blocks and handles given back |
| `mem_owner_of` | A/X an address | A its block's owner; C in none |
| **Pointing devices** (for pointer extensions: they report, the kernel keeps it) | | |
| `pointer_move` | A across, Y down, signed | added to the movement `input_read` gives |
| `pointer_buttons` | A the `BUTTON_` bits a device holds | |
| `pointer_port1` | | A control port 1's lines |
| **Requests and drives** | | |
| `begin_io` | A/X the request | |
| `do_io` | A/X the request | A its result |
| `io_reply` | A/X the request (for extensions) | |
| `io_queue` | A/X a request, r1 a queue (4 bytes: first, last) | put at its end, linked by `RQ_NEXT`; changes r0, r2 |
| `io_take_reply` | | C set when a reply waits: A/X its request |
| `ext_idle` | | a piece of the extensions' work done |
| `drive_known` | A a device | C clear when a drive answered at start |
| `dos_status` | A a drive | r1 its status as text; C an error |
| `dos_command` | A a drive, r1 the command, Y its length | as `dos_status` |
| **Programs and libraries** (also `widget_find`, ...) | | |
| `load_file` | r1 a name, A a kind, X the drive, Y an owner | A/X its tag; C failed: A why (an `O65_` error, 0 not opened), X the kind for `O65_WRONG_KIND` |
| `lib_find` | A/X the name | A/X its entries, r1 its classes (0: none) |
| `lib_use` | A/X the name: read if need be | the same; C failed |
| `lib_release` | A/X the name | |
| `use_list` | r1 a list of names, X the drive to look on first | each taken into use (from there, else the system drive); C failed, A/X which |
| `release_list` | r1 a list of names | each given back |
| `skip_name` | r1 a tag, Y where a name is in it | r1 past it |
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
| `frame_hook` | A/X a routine, Y `HOOK_FRAME` or `HOOK_BOTH` | C no room (8 hooks) |
| `frame_unhook` | A/X a routine | |
| **Input** (from `API_VERSION` 6; events are the `EVENTS` library's) | | |
| `key_down` | A a key (row * 8 + column) | Z clear when it is down |
| `key_char` | A a key, X the `MOD_` bits | A its code; Z `KEY_NONE` |
| `key_matrix` | | A/X the 8 rows (1 = down), then the `MOD_` bits |
| `input_read` | | A across, Y down (signed, since the last call), X the `BUTTON_` bits |
| **The screen and sprites** (from `API_VERSION` 7) | | |
| `video_mode` | A a `VM_` mode, X the bank (0 to 3), Y `VIDEO_MEMORY` | C not a mode or bank |
| `mem_reserve` | A/X an address, Y pages | A/X it, a fixed block of `OWNER_MAIN`; C something fixed there, or not in the heap |
| `sprite_take` | A a sprite (0 to 7) or `SPRITE_ANY` | A the sprite; C taken |
| `sprite_give` | A a sprite | free, and off |

**The desktop's** (`$0500`); its first two entries, `app_nmi` and
`app_brk`, are the kernel's to call (RUN/STOP+RESTORE, a BRK):

| Entry | Takes | Gives |
|---|---|---|
| **Views and groups** | | |
| `call_method` | Y a `CLASS_` entry, A and X its arguments | as the method gives |
| `insert` | `target` the view, `self` the group | |
| `remove` | `target` the view, `self` the group | |
| `select` | `self`: made current in its owner | |
| `select_next` | A 0 forwards, else backwards | |
| `draw_view` | `self` drawn again (changes r0) | |
| `draw_view_of` | A/X a view | drawn again; `self` kept, `target` changed |
| `target_call` | A/X a routine | called with `self` = `target`; `self` kept |
| `clear_event` | | the event taken |
| `put_event` | | `event` the next one again |
| `view_draw` ... `group_valid` | the desktop's class routines, for classes of programs' own | |
| **Windows and dialogs** | | |
| `window_init` | `self` the window: its frame put in | |
| `window_handle_event`, `window_set_state` | window class routines | |
| `dialog_run` | A/X the dialog | A the command it ended with |
| `message_box` | r1 the text, A `MB_` bits | A the command |
| `error_box` | A/X a text | shown with OK as an error; C set |
| `end_modal` | A the command `self`'s modal view ends with | |
| `exec_view` | `target` run modally in `self` | A its command |
| **Commands and events** | | |
| `enable_command`, `disable_command` | A the command | |
| `command_enabled` | A the command | C set when it is |
| `enable_all_commands` | | |
| `save_commands` | r1 where to (32 bytes) | |
| `load_commands` | r1 the set (32 bytes) | |
| `cursor_start`, `cursor_stop` | `self`'s blinking cursor | |
| `get_event` | | the next event, in `event` |
| `send_message` | A type, X command, r1 info | sent to `self` at once |
| `message_owner` | A a command | broadcast to `self`'s owner, `self` the info |
| **Views of programs' own, and text** | | |
| `buf_fill` | A code, X colour, Y count: from `buf_at` on | |
| `buf_text` | r0 text, A bits to add, X colour | |
| `write_row` | A column, X row, Y cells | the buffer into `self` |
| `mouse_rel` | | `rel_x`, `rel_y`: the mouse in `self` |
| `memo_reset` | `self` a memo: new text put in | |
| `upper` | A a character | A in capitals, if a letter |
| `text_length` | r1 a text ending in 0 | A its length; keeps X |
| **Applications and the shell** | | |
| `open_window` | A/X the window, Y the owner | |
| `app_quit` | Y the owner | ends it, when its windows agree |
| `app_start` | A/X a name, Y the drive it is on | starts that application; C failed |
| `app_open` | A/X a name, Y an argument | started from the system drive (init's X), or told with `CM_APP_OPEN` |
| `desk_menus` | A/X menu list, r1 handler, Y owner | the desk's menus |
| `desk_add` | `target` a view | put on the desktop, in front of what is there |
