# The adventure game engine

The design of a runtime for adventure games on the C64, a main program of
the kernel's in place of `DESKTOP` ([Writing programs for the
kernel](programs.md)). The first game is a puzzle game after *Gobliiins*:
fixed screens, a few characters with abilities of their own. Later games
may be quite different, an isometric adventure after *The Wind Waker*
among them. The first game drives what is built; what only a later one
would need is listed at the end and not built.

**Status (2026-12-28):** designed. Built so far: the two kernel changes it
starts from (*What the kernel gives*). Sizes and times are marked as
measured or as estimates.

## Decided

With the user, 2026-12-28:

- **The picture has two modes**: text in 40 columns above, multicolour
  graphics below, switched in a frame hook.
- **A room takes some 7 seconds to read** from a 1541, for now.
- **The compiler is written in PHP** (8.3, with GD for the pictures).
- **Characters can pass behind scenery**, so their sprites are masked.

## What the kernel gives

| | |
|---|---|
| Heap for the game | 41,728 bytes, `$1CFA` to `$BFF9`, before its own code and screen (measured with `HELLO`; mouse, joystick, serial bus and sound loaded, no REU) |
| Placed files | `KIND_PLACED`: a file whose data is unpacked straight to a fixed address, its text in the heap |
| `HOOK_FIRST` | a frame hook before the extensions' work: at raster line 97, or 98 with all 8 sprites on it, PAL and NTSC, also while the mouse and the joystick move (measured in VICE; an ordinary hook comes 9 to 19 lines later); not while a file is read |
| Reading | 15 blocks read and unpacked in 5.5 s, 7.0 s for the first file, on a 1541; 10.3 to 10.7 s on a 1581 (measured in VICE; NTSC the same or a little less) |

- **The screen is in bank 1.** Bank 2 does not do: the kernel's screen
  block has its header at `$BFFA`, so a bitmap at `$A000` is refused.
- **Characters are hidden while a room is read**: the fast reader keeps
  clear of sprite 0's lines alone. The cursor is sprite 0 and may stay.
- **The picture is hidden while a room is read,** and the mode not
  switched: the serial bus holds the interrupt up, so the switch comes
  late in some frames (measured: 2 to 5 in a read on a 1541, 75 to 208 on
  a 1581). The picture is being written over then anyway.
- **No room is read ahead**: in the background a file comes at some 240
  bytes a second.

## Memory

| Address | What |
|---|---|
| `$1CFA`-`$57F9` | heap |
| `$5800`-`$5BFF` | 16 sprite shapes: the characters' twice (one shown, one drawn), the cursor, effects |
| `$5C00`-`$5FFF` | the screen's colours, and the sprite pointers at `$5FF8` |
| `$6000`-`$7F3F` | the bitmap |
| `$8000`-`$BFF9` | heap |

The game takes `$5800` to `$7FFF` with `mem_reserve` (40 pages), which
leaves some 31 KiB in two pieces. Targets, not measured:

| Part | KiB |
|---|---|
| Engine and its variables | 13 |
| The game's shared data | 2 |
| Animations kept in memory | 6 |
| The room, with its masks | 4 |
| Free | 6 |

## The screen

- **Rows 0 to 4:** text, 40 columns, two colours a cell: what is said, and
  the inventory.
- **Row 5:** blank. The mode changes in it, at line 97; its cells are the
  background's colour in both modes.
- **Rows 6 to 24:** the picture, 160 by 152, 19 rows.

A room's picture is one placed file's data from `$5C00` to `$7F3F`, so the
text and the sprite pointers are written over as it is read: both are set
again after. Colour RAM is not in it: its 760 values come in the room's
text, two a byte, and are copied.

## The data

All of it is made by the compiler.

| Thing | Holds |
|---|---|
| **Game** | the first room, actors, items, verbs, shared scripts, reactions when no rule fits |
| **Room** | its picture, points and links, objects, covers, rules, scripts, texts |
| **Object** | where it is clicked, the point to stand at, its state's variable, a patch for each state |
| **Actor** | its room and point, its animations, its colours, what it is doing |
| **Rule** | verb, actor, item, object, and the script to run; the first that fits, "any" allowed |
| **Cover** | what can hide a character: a rectangle, a mask, a baseline |

- **A room is one placed file:** the picture in its data, the rest in its
  text, whose addresses the loader fixes. It is given back when the player
  leaves.
- **Whole pictures.** Some 22 blocks a room (an estimate) gives about 24
  rooms on a side of a disk. Scenery shared between rooms can come later,
  as another way to make a room's picture.
- **An object's state is a variable.** Its look is a patch: the cells that
  differ from the room's picture. The artist draws the room once for each
  state, and the compiler finds the cells. Nothing under it is saved, and
  nothing is masked.
- **All that lasts is in variables,** 256 of them. A room entered again
  draws its objects from them, and they are most of a saved game.

## Characters

- **Two sprites each,** one above the other: 24 by 42 pixels, multicolour.
  Three characters, the cursor and one effect are the eight there are.
- **Shapes are drawn into the bank** from the animations in the heap,
  mirrored there when needed, into the copy not shown. A frame hook then
  changes the pointers and places together.
- **They walk between points along links,** not over a grid. The compiler
  works out, for each two points, which comes next. This does for floors,
  ledges and ladders, seen from the side or isometric. Free movement would
  be a second way to move, beside it.

### Behind scenery

The VIC-II's own priority bit hides a sprite behind every pixel of two of
the four colours, the wall behind the character too. So the engine cuts
the shape itself.

- **A cover** has a mask to the pixel and a **baseline**: the line where
  it meets the floor. A character whose feet are above that line is behind
  it, any other in front. The characters are ordered among themselves the
  same way.
- **A link may name a cover** its walkers are behind whatever the
  baseline says: a bridge, a ladder.
- **A cover may belong to an object's state:** an open door hides nothing.
- **Kept as** a byte for each cell of the rectangle, and 8 bytes for each
  different cell of an edge. 0.5 to 1.5 KiB a room (an estimate).
- **When:** a character in a cover's rectangle and behind it is drawn
  again at each step. Some 6,000 to 7,000 cycles, a third of a PAL frame
  (an estimate; the first thing to measure). Any other is only copied.

Two rules follow: characters move across in steps of two pixels, so that
their pixels fall on the picture's; and a long wall that runs into the
depth is split into covers with a baseline each.

If it is too slow: fewer steps a second, or smaller characters.

## Scripts

Bytecode: a byte for the instruction, then bytes for its operands.

| Group | Instructions |
|---|---|
| Flow | `END` `JUMP` `CALL` `START` `STOP` `WAIT` (frames) |
| Variables | `SET` `COPY` `ADD` `RANDOM` `IF_EQ` `IF_LESS` |
| Actors | `WALK` `PLACE` `FACE` `PLAY` `WAIT_ACTOR` |
| World | `STATE` (an object's) `GIVE` (an item) `ROOM` |
| Output | `SAY` `SOUND` |
| Control | `INPUT` (on or off) |
| The game's own | `NATIVE` (a routine of its) |

- **Up to six run at once,** each a place in its code and what it waits
  for. One runs until it waits, or has done its share of a frame.
- **`NATIVE`** is for what one game needs and the engine should not have.
- A rule starts a script; so do entering and leaving a room.

## The compiler

A PHP program that reads the game's source and pictures and writes `ca65`
source, which the build links and packs as it does any program.

```
room cave
  picture cave.png
  covers  cave_covers.png
  cover pillar  colour 2  baseline 150
  cover bridge  colour 3  baseline 90

  point ledge 40,96
  point lever 88,120
  point cliff 140,96
  link ledge lever
  link ledge cliff  behind bridge

  object lever at lever  states up=cave.png down=cave_down.png

  on use lever by strong
    walk strong to lever
    play strong pull
    set lever down
    say strong "It moved!"
```

The covers are painted in a second picture, a colour each. It reports a
cell with too many colours, patches that overlap, points that cannot be
reached, and a room that is too large. The data has a version, which the
engine checks.

## Whose is what

- **The engine's:** all of the above, with how many actors, verbs and
  items there are told by the data.
- **The game's:** who can do what, how the player changes character, what
  the text rows show, its `NATIVE` routines.

## Later, and not in the way

Scrolling, free movement, combat, scenery shared between rooms, music, an
REU for rooms and animations, reading ahead. The last needs fast reading
in the background with sprites shown, which is a large piece of work in
the serial bus extension.

## Steps

1. **One room and one character,** made by hand: a pillar it walks behind
   and in front of, the cursor, the two modes. Measures the masking.
2. An object with two states, and the interpreter with some ten
   instructions.
3. The compiler, in place of the data made by hand.
4. A second room, three characters, saving: the first puzzle to play.
