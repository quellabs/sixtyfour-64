# Writing applications

How to write an application for SIXTYFOUR/64: what a file needs, how it
starts and ends, how its windows, controls, menus and commands work,
and every entry of the desktop's jump table. What every program has
from the kernel (memory, drives, libraries, frames, input, the screen,
arithmetic, the kernel's jump table) is in [Writing programs for the
kernel](programs.md). The examples
are the applications in `apps/`: `calculator.s` is the shortest whole
one; `notepad.s` reads and writes files; `extmanager.s` reads the
directory and tags, shows a list box and writes a list;
`appearance.s` has a view class of its own and writes a setting; `klondike.s` is a full-screen
game with characters and sprites of its own, and `minesweeper.s` a shorter one, with a timer;
`chess.s` is another, which thinks a slice at a time so that events go on; `filer.s` uses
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
its icon. A file the system reads while it starts (an extension, the
main program, the libraries it needs, the shell) gets its icon in the
row on the splash screen, or a default one without an `.icn`; with
`NO_ICON = 1` before its tag it gets none (`KIND_NO_ICON`, `tag.inc`:
the build puts the bit in the file's header only, as `KIND_PACKED`).

The segments are `TAG` (first, always), `CODE`, `RODATA`, `DATA` and
`BSS`. A program has no zero page to itself: it shares the system's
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
| libraries | up to four libraries or widgets it needs: read before `init` ([Writing programs for the kernel](programs.md), "Libraries and widgets") |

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
- with RUN/STOP+RESTORE, without asking: for one that hangs. At once when
  its own code runs, else when the system's work in hand is done.

Each way, the ending waits until none of its code is running; then
`quit` is called, its windows are taken off the desktop and all its
memory is given back, by owner. `quit` needs to give back nothing the
owner holds; it has only to let go of what the system cannot know
about.

Two of the kernel's calls ask for care in an application:

- **Frame hooks** (`frame_hook`, [Writing programs for the
  kernel](programs.md), "Frames") end with it, however it ends, so `quit`
  need not take them out. Use one only for what must happen on the frame,
  as in a game; for what must happen now and then `CM_TIMER` is better.
  The hook is called whichever window is active, and holds up the pointer
  and every other application, so keep it short. It must be in the
  application's own code, not in a segment, which may be gone. It uses no
  zero page at all, as it may interrupt any application, and calls no
  routine that may be at work: it sets a variable, or puts an event in
  the queue (`queue_put`), and the application does the rest in its
  handlers. One that crashes ends the application; one that hangs stops
  the whole system, until the user presses RUN/STOP+RESTORE twice.
- **`lib_use`** takes a library while it runs, and `lib_release` gives it
  back; what is left at the application's end the system gives back. Name
  in the tag what it cannot work without: it then starts whole or not at
  all, and its own drive is looked on too. `lib_use` is for something
  large and seldom needed, such as printing: it reads from the system
  drive only, and may fail. The system tells whose the library is by
  where its **name** is, which must be in the application's own memory (a
  constant is). An application has a library once, however often it takes
  it, so one `lib_release` gives it back, one its tag names too: leave
  those alone. Never call either from a frame hook. Code of its own that
  it needs only sometimes goes in segments.

## The zero page and registers

The zero page is shared, at fixed addresses (`sdk/sixtyfour.inc`): the
kernel's (`r0` to `r3`, `event`, `ticks`) and, in the main program's,
the desktop's (`self`, `target`, `vector`):

| Name | Address | What |
|---|---|---|
| `r0` to `r3` | `$02` to `$09` | scratch, two bytes each; arguments of some calls |
| `event` | `$0A` | the event being handled, four bytes |
| `ticks` | `$0E` | counts frames |
| `self` | `$60` | the view being worked on |
| `target` | `$62` | another view: the one inserted, removed, ... |
| `vector` | `$64` | the desktop's, for calls through a pointer |
| | `$70` to `$FF` | for programs, inside a handler (`PROGRAM_ZP`) |

`$70` to `$FF` the system leaves alone, but every application, widget and
library may use the same bytes: a value there is lost when the handler
returns, and at any call that may run another's code: a widget's or a
library's entry, and the calls marked **R** in the jump table's list
([the whole layout](zero-page.md)). `draw_view`, `draw_view_of` and
`draw_part` are none: they only note what to draw, and the event loop
draws it later.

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
window:     WINDOW_OF calc_class, 9, 4, 20, 13, title, WF_MOVE | WF_CLOSE, 0, 0
display:    STATIC_TEXT 2, 2, 15, 1, shown
key7:       BUTTON 2, 4, 3, t7, CM_KEY + 7, 0
```

`WINDOW_OF` takes the class, the place and size (on the desktop), the
title, the `WF_` flags (move, size, zoom, close), the menu list (0 for
the desk's) and the command set (0 to leave the one in force). Places of
the views in a window are counted from its top left corner, frame
included.

The system numbers the windows. As a window opens it gets the lowest
number from 1 to 9 that no window on the desktop has; its frame shows
it, and C= with that number brings the window forward. A window that
closes gives its number up, and one that opens while all nine are taken
has none. The number is in the window's record while it is open
(`W_NUMBER`, 0 for none); dialogs have none.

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

**Timer events** let something happen without the user: a clock, a game.
`timer_set` (A/X a view, Y the frames between two, 0 to stop) has the
view get the broadcast `CM_TIMER` that often, whether it has the focus
or not. The view must be in the application's own memory (C set when it
is not); an application has one timer, which ends with it. Stop it before
giving the view's memory back.

```asm
        lda     #<clock                 ; a view of its own
        ldx     #>clock
        ldy     FRAME_RATE              ; a second: 50 frames, or 60 on NTSC
        jsr     timer_set
```

The events come when no other event waits, never in the interrupt. When
the system was busy there is one event, not several; its info is the
frames since the last, so add those up to keep time. None comes while a
menu is open or a window is dragged, while the application has a dialog
open, or while it still handles the one before. Asked for every frame,
they come as fast as the application handles them: with one short line
drawn again each time, some 22 a second.

**How long an event lasts:**

- The queue holds only keys and the mouse, 63 events. Once it is full, new
  ones are lost.
- `event` is yours until your handler returns, or gets events itself: after
  a dialog or a message box (`dialog_run`, `message_box`, `error_box`,
  `exec_view`), and after `get_event`, another event is there. Keep what
  you need of it first. `send_message` and `message_owner` put it back.
- The info of a command or a broadcast may be an address: the button that
  sent it, a request, a view. It is good while you handle the event. Do not
  keep it, as what it points at may go afterwards.
- `put_event` has room for one event. A second takes its place, and the
  system uses the same room: for the command of a button, a menu item or a
  window's close box, and for `app_quit`. So put back at most one, and
  call neither `app_quit` nor anything that presses a button after it. If
  its info is an address, that must still be good when your handler has
  returned.
- When an application is ended by force (RUN/STOP+RESTORE, a crash), the
  events waiting and the one put back are forgotten, whoever they were
  for.

## Menus

The menu bar shows the active window's menus (`W_MENU`), or the desk's
(`desk_menus`; the shell gives none, leaving the system menu) when the
window has none. A menu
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

## A full-screen application

A game wants characters of its own, but all windows share one character
set. An application may therefore take the whole screen but the menu
bar. It declares its window with `FULL_WINDOW` (`sdk/window.inc`), with
a window class of its own, puts its views in it, and calls
`screen_take` where another calls `open_window`:

```asm
window:     FULL_WINDOW window_class
...
        lda     #<window
        ldx     #>window
        ldy     owner                   ; as init got it
        jsr     screen_take
        bcs     @done                   ; not to be had: init only returns
        ; its characters, its colours, its timer
```

- **The window** is 40 by 24, without a frame, over all others; the
  screen under the bar is blank until the event loop draws its views, so
  change the characters right after the call.
- **The characters:** it may write new shapes at `CHARSET + 8 * code` for
  all but the 20 the menu bar and its menu need: the space, `Q`, `u`,
  `i`, `t`, `CH_SYSTEM` and `CH_CBM`, these seven reversed (+ `$80`), and
  `CH_HLINE` to `CH_BOTTOMRIGHT`. Those it leaves alone it can use as
  they are, for its text.
- **Colours and sprites:** it may change `VIC_BORDER`, `VIC_PAPER` (the
  bar's paper too: not light blue) and the pointer's colour
  (`VIC_SPR0_COLOR`), and take sprites but 0, the pointer's
  (`sprite_take`). Their shapes must be in the VIC-II's bank 3, so in
  characters given up: 8 of them are one shape.
- **While it runs** the menu bar has Quit alone (C=+Q), no window comes
  forward, no application starts, and only its own timer runs.
  `message_box`, `error_box` and `dialog_run` return at once, with
  `CM_CANCEL`: it asks and tells on its own screen.
- **At its end**, Quit, `app_quit`, a crash or RUN/STOP+RESTORE, the
  system puts the characters, the colours and the sprites back.

Only one application at a time has the screen.

## The pointer

The pointer's shape is the application's to choose: `pointer_set` with
A a shape from `event.inc`: `POINTER_ARROW`, `POINTER_BUSY` (an
hourglass), or `POINTER_OWN` with r1 at 63 bytes of sprite data of its
own (24 by 21 pixels, its point at the top left). It shows at once and
stays until it is changed. Before reading from or writing to a drive,
set `POINTER_BUSY`, and `POINTER_ARROW` when it is done: `do_io` and
`load_file` return only then, so the arrow goes right after them. The
desktop does it itself while it starts an application, shows the arrow
in a dialog or message box (the user has to click), and puts the arrow
back when an application ends. The filer, Notepad, the extension
manager and the file dialog show the hourglass while they read and
write.

## Memory

Memory is the kernel's ([Writing programs for the kernel](programs.md),
"Memory"). Take it with the application's owner (`init`'s A): it is all
given back when the application ends. Give back what is no longer
needed with `mem_dispose_block` or `mem_dispose_handle`. The address of a
handle's block that is not locked holds until the next call marked **M** or
**R** in the jump tables' lists.

## Documents

A double click on a SEQ file in FILER opens it in the application that made
it. The file says which: a document's first line is `64:`, its
application's name, a space and the version of the format, then RETURN,
as in `64:CALC64 1` (`sdk/document.inc`, `DOC_MARK`). An application that
writes such a line into its files has them opened, with nothing to
register; any other SEQ file is a text and goes to NOTEPAD. Its file and
its tag need the same name, of at most 16 characters without a space.

The application gets the document's drive as `app_open`'s argument, and
its name in `doc_name` (17 bytes, ending in 0):

- in `init`, X is the drive, or 0 when there is no document. Open the
  window first, so that a message about the file has its window behind it;
- running already, it gets `CM_APP_OPEN`, its owner and the drive in the
  info. It takes the event (`clear_event`), brings its window forward
  (`select`), asks about unsaved work, and opens the document unless the
  user cancels.

`doc_name` stays as it is until `app_open` returns, so it may be read after
the question. Little of the stack is left at `CM_APP_OPEN`, as FILER's
handler waits below: some 50 bytes with a file dialog open over it. Keep
what runs there as shallow as File, Open. A document window (below) does
all of this.

To have a document opened, copy its name to `doc_name` and call `app_open`
with the application's name and the drive.

## Document windows

An application with files makes its window a document window
(`sdk/docwindow.inc`, class `document_class`). The desktop then does what is
the same in all of them: New, Open, Save, Save as and Quit, the file
dialog, the name in the title, "Save the changes?" before the document goes
or the window closes, a document opened from FILER, the messages when a
file cannot be read or written, and RUN/STOP while one is read. A file is
read and written by the kernel while the other applications go on; until it
is done (`D_BUSY`) the title says so, the File menu's commands are disabled
and the window does not close, and the application leaves the document as
it is.

`DOCUMENT_WINDOW` declares the window, with its label: the place and size, the
menu list, the command set, a table of four routines, and the address of a
byte the application makes not 0 when something is changed:

```
            DOCUMENT_WINDOW window, 2, 3, 36, 18, menus, commands, for_file, changed
file        = window + D_FILE           ; its file block (request.inc)
for_file:   .word   read_text, write_text, text_done, no_text
```

The routines are called with `self` the window, and keep it:

| Entry | When | It |
|---|---|---|
| `DE_READ` | a file is to be read | sets `RQ_DATA` and `RQ_LENGTH`, and `FL_MORE` to read in parts. C set refuses, A/X a text that says why |
| `DE_WRITE` | the document is to be saved | sets the same, and `FL_ROOM` for a file in parts |
| `DE_DONE` | all of it, or a part, is read or written (`D_BUSY` says which) | C set asks for the next part. C clear ends it; after a read A/X is a text that says what is wrong with the file, or X 0 |
| `DE_EMPTY` | New, or RUN/STOP while a file was read | empties the document |

After an error of the drive `DE_DONE` is called too (`RQ_ERROR`); it need
only end, with X 0, and the desktop says what went wrong. A document read
with an error or a text has no name, so that Save does not write over the
file.

In `init`, put X in `window + D_DRIVE`, call `window_init`, insert the views,
and end with `doc_open`, Y the owner, in the place of `open_window`: it opens
the window, and the document the application was started with. The tag names
FILEDLG, and the File menu's items have the commands `CM_NEW`, `CM_OPEN`,
`CM_SAVE`, `CM_SAVE_AS` and `CM_DOC_QUIT`, those the application wants. NOTEPAD
reads a file at once, CALC64 in parts.

## The clipboard

The desktop keeps one clipboard for all applications; what is in it stays
when the application it came from ends. It holds a header and then the
data (`sdk/clipboard.inc`): the text (`CL_LENGTH` bytes from `CL_DATA` on),
for everyone, ASCII with lines ended by RETURN and cells of a row parted by
a TAB (9); then the source's own part (`CL_OWN` bytes, 0 for none), for the
program named in `CL_FROM` alone.

To copy, ask for a new one, write the data in it, and hand it over:

        lda     #0                      ; r0 the own part's bytes
        sta     r0
        sta     r0 + 1
        lda     length                  ; A/X the text's
        ldx     length + 1
        ldy     #CLIP_TEXT
        jsr     clip_new                ; A/X its header, filled in
        bcs     no_room                 ; the old one is still there
        ...                             ; the text from CL_DATA on
        jsr     clip_done

To paste, `clip_open` gives the header (C set: empty, or no room for it
now), and `clip_close` ends the reading. Read only; copy what is to be
kept. Both calls of a pair belong in one event, with no dialog between.

`clip_type` is a byte to read at any time: what is in the clipboard
(`CLIP_TEXT`), or 0 when it is empty. Paste only a type you know.

An Edit menu uses the system's commands `CM_CUT`, `CM_COPY` and `CM_PASTE`
(C=+X, C=+C, C=+V), which go to the view with the focus. That view enables
those that would do something (`enable_command`, `disable_command`) when it
gets the focus and when its selection or the clipboard changes, and
disables them when it loses the focus: `update_commands` and
`memo_set_state` in `apps/memo.inc`. `apps/calc64.s` writes an own part
beside the text (`copy`), its cells as they were typed, and reads it back
when the clipboard came from itself (`paste`).

## Segments

An application can keep parts of its code out of memory until they are
called: loading and saving, an import, a dialog seldom opened. Such a
part is a **segment**: a source of its own, in a folder of the
application's name (`apps/paint/1_load.s`, `apps/paint/2_print.s` for
`apps/paint.s`), numbered from 1 in the order of the names. The build
joins them all to the application's one file.

The calls below are in the library `SEGMENTS`, so an application with
segments names it among those it needs (`APPLICATION 1, init, quit,
"PAINT", "SEGMENTS"`); the build refuses one that does not.

A segment starts with `SEGMENT number, version, entries, needs` in its
`TAG`; `entries` is a table of JMPs, as a library's. The application
calls entry `n` with

    SEG_CALL segment, n

A, X, Y, the flags and r0 to r3 go to the entry as they are and come back
as it leaves them. The segment is read when it is not in memory (the
pointer an hourglass meanwhile), and may be thrown away once it has
returned.

- **The application's variables:** `jsr app_data` in the segment points
  r0 at them, the `DATA` first and then the `BSS`; read them with
  `(r0),y`, by offsets both sources include.
- **The segment's own variables** last one call. `seg_hold` (A the
  number) keeps it in memory with them until `seg_let_go`.
- **One segment in use at a time,** in a call or held: calling another
  meanwhile stops the application, with the error page. The same one may
  be called again, as from a dialog it has open.
- **Nothing outside keeps an address in it** once it has returned: class
  tables, handlers and menus' routines stay in the application.
- **It always returns.** When there is no room, the application is ended
  and a message box says so. When its file is not there, a message box
  asks for the disk; Cancel ends the application. So a call may open a
  dialog: what is in `$70` to `$FF` may be lost, and a view's `draw`
  calls no segment.

Keep saving a document out of segments: when the document fills the
memory there is no room to read one, and the application would be ended
with the work unsaved.

## Sound

An application plays short effects with the kernel's extension for sound,
as any program does ([Writing programs for the kernel](programs.md),
"Sound"). Only the application whose window is active is heard:

- When another application's window is chosen, what plays stops at once,
  and does not go on when the first one's window is chosen again.
- What an application starts while it is not active is not played
  (`SND_PLAY` gives C set). It need not check whether it is active.
- Another window of its own, its dialogs and the menus change nothing.
- From `init` it is heard once it has opened a window.
- When it ends, its effects stop; `quit` has nothing to do for them.

## The desktop's jump table

Programs call the system through two jump tables (docs/plan.md, "The
kernel on its own"): the kernel's at `$0400`, which [Writing programs
for the kernel](programs.md) lists, and the desktop's, at `$0500` (the
main program's room, tag.inc's `MAIN_ROOM`), in the order
`sdk/desktop.inc` gives: views, windows, dialogs, commands and the
shell's. The kernel copies it there when it loads `DESKTOP`, with the
class tables at `$0600` and the draw buffer at `$06C0` after it.
`sixtyfour.inc` names each entry's address after its routine, so a call
is `jsr open_window` either way; entries are only added at the end.

"Keeps self" is the rule for the view routines; where a routine takes
`self`, set it first.

**M** marks a call that may move or throw away the blocks of handles that
are not locked. **R** marks one that may run the code of views, or of other
programs: what is in `$70` to `$FF` is lost, and as that code may do
anything, blocks may have moved too.

**The desktop's** (`$0500`); its first two entries, `app_nmi` and
`app_brk`, are the kernel's to call (RUN/STOP+RESTORE, a BRK):

| Entry | Takes | Gives |
|---|---|---|
| **Views and groups** | | |
| `call_method` **R** | Y a `CLASS_` entry, A and X its arguments | as the method gives |
| `insert` **R** | `target` the view, `self` the group | |
| `remove` **R** | `target` the view, `self` the group | |
| `select` **R** | `self`: made current in its owner | |
| `select_next` **R** | A 0 forwards, else backwards | |
| `draw_view` | `self` drawn again (changes r0) | |
| `draw_view_of` | A/X a view | drawn again; `self` kept, `target` changed |
| `target_call` | A/X a routine | called with `self` = `target`; `self` kept |
| `clear_event` | | the event taken |
| `put_event` | | `event` the next one again |
| `view_draw`, `view_change_bounds`, `view_valid`, `view_shutdown` | the desktop's class routines, for classes of programs' own | |
| `view_handle_event` **R**, `view_set_state` **R** | the same | |
| `group_handle_event` **R**, `group_set_state` **R**, `group_change_bounds` **R**, `group_valid` **R** | the same | |
| **Windows and dialogs** | | |
| `window_init` **R** | `self` the window: its frame put in | |
| `window_handle_event` **R**, `window_set_state` **R** | window class routines | |
| `dialog_run` **R** | A/X the dialog | A the command it ended with |
| `message_box` **R** | r1 the text, A `MB_` bits | A the command |
| `error_box` **R** | A/X a text | shown with OK as an error; C set |
| `end_modal` | A the command `self`'s modal view ends with | |
| `exec_view` **R** | `target` run modally in `self` | A its command |
| **Commands and events** | | |
| `enable_command`, `disable_command` | A the command | |
| `command_enabled` | A the command | C set when it is |
| `enable_all_commands` | | |
| `save_commands` | r1 where to (32 bytes) | |
| `load_commands` | r1 the set (32 bytes) | |
| `cursor_start`, `cursor_stop` | `self`'s blinking cursor | |
| `get_event` **R** | | the next event, in `event` |
| `send_message` **R** | A type, X command, r1 info | sent to `self` at once |
| `message_owner` **R** | A a command | broadcast to `self`'s owner, `self` the info |
| `timer_set` (from `API_VERSION` 16) | A/X a view, Y frames (0: stop) | `CM_TIMER` that often; C no application's view |
| `settings_use` (from `API_VERSION` 18) | A/X a settings file as `REC_READ` gives it | the desktop's pattern, its colour and the border used from now on |
| `screen_take` **R** (from `API_VERSION` 19) | A/X a `FULL_WINDOW`, Y the owner init got | the screen but the menu bar is the application's; C not (another has it, and the application ends) |
| **Views of programs' own, and text** | | |
| `buf_fill` | A code, X colour, Y count: from `buf_at` on | |
| `buf_text` | r0 text, A bits to add, X colour | |
| `write_row` | A column, X row, Y cells | the buffer into `self` |
| `mouse_rel` | | `rel_x`, `rel_y`: the mouse in `self` |
| `draw_part` | r0 a part of `self`, in its coordinates | drawn again |
| `clip_of` | r0 where to; in a view's draw only | the part of `self` being drawn |
| `upper` | A a character | A in capitals, if a letter |
| `strlen` | r1 a text ending in 0 | A its length; keeps X |
| **Applications and the shell** | | |
| `open_window` **R** | A/X the window, Y the owner | on the desktop in front, with its number |
| `app_quit` | Y the owner | ends it, when its windows agree |
| `app_start` **R** | A/X a name, Y the drive it is on | starts that application; C failed |
| `app_open` **R** | A/X a name, Y an argument | started from the system drive (init's X), or told with `CM_APP_OPEN` |
| `doc_open` **R** (from `API_VERSION` 33) | `self` a document window, Y the owner | on the desktop, with the document its application was started with |
| `desk_menus` | A/X menu list, r1 handler, Y owner | the desk's menus |
| `desk_add` **R** | `target` a view | put on the desktop, in front of what is there |
| **The clipboard** (from `API_VERSION` 22) | | |
| `clip_new` **M** | A/X the text's bytes, r0 the own part's, Y the type | A/X a new one's header, to write the data after; C no room |
| `clip_done` | | the new one takes the old one's place |
| `clip_open` **M** | | A/X the header, to read from; C empty, or no room |
| `clip_close` | | read: it may move again |
| **Segments** (with the library `SEGMENTS`) | | |
| `seg_call` **R** | `SEG_CALL segment, n` | as the entry gives |
| `seg_hold` **R** | A the segment's number | kept in memory, with its variables |
| `seg_let_go` | | the one held no longer |
| **Ending an application** (for libraries; `app.inc`; from `API_VERSION` 35) | | |
| `app_stop` | A why (`STOP_`), Y its owner, r1 where it was | ended, and the user told; does not return |
| `app_break` | Y its owner | ended, nothing said; does not return |
| **The pointer** (from `API_VERSION` 8) | | |
| `pointer_set` | A a `POINTER_` shape (`POINTER_OWN`: r1 its 63 bytes) | shown at once, until changed; changes A and X |
