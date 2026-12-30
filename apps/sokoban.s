; Sokoban: a full-screen application (screen_take) with characters of its
; own. Push every crate onto a goal; a crate can only be pushed, one at a
; time.
;
; The cursor keys, or W, A, S and D, walk and push, on and on while one is
; held; the mouse does not. U or DEL takes a move back, R starts the level
; again, N and P go to the next and the previous level, L shows them all;
; the same are words on the screen to press, as is a level in the list.
;
; The levels are David W. Skinner's (soklevel.inc). The ones solved, and
; the one to go on with, are kept in a file on the system drive. It is
; read and written while the game goes on.
;
; A tile is 2 by 2 cells; a cell has one colour of its own and the paper's,
; black. The board (cells) is a row of bytes, STRIDE to a row. It has no
; rim: every level is closed, so nothing gets past its walls.
;
; The player is sprites, one for each of his colours, over the floor's
; characters. A step is a slide of SLIDE_FRAMES frames; a crate is a sprite
; too while it is pushed (slide). Nothing else goes on in those; keys wait
; in the queue. His legs move with it, and while nothing else happens the
; flames of the torches do, and he blinks (animate). The board is out of reach of the menu bar's menu, which the
; player would be in front of.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "charset.inc"
        .include "request.inc"
        .include "document.inc"
        .include "sound.inc"

COLUMNS         = 40            ; the table, under the menu bar
ROWS            = 24
TABLE           = SCREEN + COLUMNS
TO_COLOR        = COLOR_RAM - SCREEN
        .assert <SCREEN = 0, error, "at counts on it"

; The board, under two rows of text: the highest levels need all the rows
; there are, so none is left free under the menu bar.
STRIDE          = 20            ; the most tiles across
TILE_ROWS       = 11            ; and down
CELLS           = STRIDE * TILE_ROWS
BOARD_Y         = 2
        .assert BOARD_Y + 2 * TILE_ROWS = ROWS, error, "the board ends at the last row"

; A tile. One that is not BLOCKED is floor, with a GOAL, a CRATE or both.
; What is outside the walls is BLOCKED as they are: a wall shows only where
; it touches a free tile (WALL). It casts a shadow on what is open below it
; and to its right (draw_tile).
GOAL            = %00000001
CRATE           = %00000010
PLAYER          = %01000000     ; in a level's data: the player's place
WALL            = %00100000     ; BLOCKED and to be seen
BLOCKED         = %10000000

; What a tile looks like, as the shapes have them, if it is no bare floor:
; a free one as its GOAL and CRATE say.
T_GOAL          = GOAL
T_CRATE         = CRATE
T_HOME          = GOAL | CRATE
T_WALL          = 4

; The ways to go, in the order of the cursor keys' codes; one's opposite
; differs in bit 0.
RIGHT           = 0
LEFT            = 1
DOWN            = 2
UP              = 3
WAYS            = 4
PUSHED          = %00000100     ; a move to take back: with a crate

; What goes on.
PLAYING         = 0
SOLVED          = 1
PICKING         = 2             ; the list of levels is shown

UNDO_SIZE       = 512           ; the moves that can be taken back, two to a
UNDO_PAGES      = 4             ; byte: 1024
HOLD_FRAMES     = 16            ; a key held so long goes on walking: longer
                                ; than a tap lasts (PAL: 0.32 s)

; The characters the menu bar and the texts do not need, all this program's
; while it has the screen. Those shown:
SHADE_TOP       = 193           ; the shadows: of a wall above,
SHADE_LEFT      = 194           ; to the left,
SHADE_BOTH      = 195           ; both,
SHADE_CORNER    = 196           ; and only between those
LOOKS           = 7 - 4 * T_GOAL ; a tile's look, four each from T_GOAL on
; The others are plain memory (but not for what a device writes to: a read
; may go on while the desktop's characters are put back).
cells           = CHARSET + 8 * 161     ; the board: CELLS, and more, to
                                        ; 256, that is BLOCKED
UPPER_SHAPES    = CHARSET + 8 * 234     ; the player's, 16 bytes a way
LOWER_SHAPES    = CHARSET + 8 * 210     ; and here down serves for up

; The slide, and the sprites: four for the player, from the first on, his
; cap, face, shirt and trousers, and the crate; a block of 64 bytes each,
; eight characters. A sprite's place is kept in units of 4 pixels, UNIT.
; They are all on while a level is shown, but the crate's is PARKED off the
; screen, up or down a tile too, while none is pushed. The last two are
; the torches on the walls, a level's second one PARKED if it has no more.
; Those have three colours, and pixels twice as wide.
SLIDE_FRAMES    = 4
UNIT            = 4
S_PLAYER        = 1
S_CRATE         = 5
S_TORCHES       = 6
S_BITS          = %11111110
PARKED          = 55
CAP_SHAPE       = CHARSET + 8 * 128
FACE_SHAPE      = CHARSET + 8 * 136
SHIRT_SHAPE     = CHARSET + 8 * 200
TROUSERS_SHAPE  = CHARSET + 8 * 216
CRATE_SHAPE     = CHARSET + 8 * 224
TORCH_SHAPE     = CHARSET + 8 * 248

; What moves by itself: the flames, every so many frames, and at every
; BLINK-th of those the player's eyes are shut. A torch hangs on a wall with
; wall to its left and right and a free tile below: the last such one of a
; level, and the NEXT_TORCH-th from there. Every level has one at least.
FLAME_FRAMES    = 6
BLINK           = 32
NEXT_TORCH      = 3
EYES            = FACE_SHAPE + 3 * 5    ; the row they are in

VIC_SPR_SHARED  = $D025         ; the torches' two other colours
SPRITE_X0       = 24            ; the screen's top left for sprites
SPRITE_Y0       = 50
        .assert SLIDE_FRAMES * UNIT = 16, error, "a slide is one tile"
        .assert CHARSET .mod 64 = 0, error

; The list of levels.
PICK_Y          = 3             ; its first row
PICK_ACROSS     = 10            ; levels in a row,
PICK_W          = 4             ; each so many cells

; What the disk is doing.
READING         = 1
WRITING         = 2

COLOR_CYAN      = 3
COLOR_PURPLE    = 4
COLOR_GREEN     = 5
COLOR_YELLOW    = 7
COLOR_ORANGE    = 8
COLOR_BROWN     = 9
COLOR_LIGHTRED  = 10
COLOR_LIGHTGREEN = 13
COLOR_LIGHTGREY = 15

; Zero page, within one call only.
screen_ptr      = PROGRAM_ZP
color_ptr       = PROGRAM_ZP + 2
data_ptr        = PROGRAM_ZP + 4

        .segment "TAG"

        APPLICATION 1, init, quit, "SOKOBAN"

        .segment "RODATA"

        .include "soklevel.inc"         ; the levels

        .segment "DATA"

window:     FULL_WINDOW window_class
table:      VIEW table_class, 0, 0, COLUMNS, ROWS, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_KEY_UP | EV_BROADCAST

; What is kept: a document of this application's, so that a double click
; on it starts the game. One bit for each level, 1 when it is solved, the
; first in bit 0.
saved:      .byte DOC_MARK, "SOKOBAN 1", KEY_RETURN
MARK        = 13
        .assert * - saved = MARK, lderror, "its mark's length"
saved_level: .byte 0            ; the level to go on with
solved:     .res (LEVELS + 7) / 8
SOLVED_BYTES = (LEVELS + 7) / 8
SAVED       = MARK + 1 + SOLVED_BYTES

; The key held to walk: its number (EVENT_KEY), or NO_KEY.
NO_KEY          = $FF
held:       .byte NO_KEY

; Read at the start into found; from then on only written, from saved.
file:       FILE_BLOCK 8, 'S', file_name, found, SAVED, table

; The file as it is read, at the end of the moves' memory: what is there
; is done with by then, and the moves are not that far before the 961st.
found           = undo_moves + UNDO_SIZE - SAVED

; The moves to take back: the way, with PUSHED, in 4 bits, an even move in
; the low ones; its place is its number, over and over. Until the first
; move the start is in here: the shapes and init, needed once.
undo_moves:
        .include "sokoban.inc"          ; the shapes

; ------------------------------------------------------------------------
; Starts it: takes the screen, makes the characters and the first level,
; and asks for the file. The event loop draws it.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        lda     #<table
        sta     target
        lda     #>table
        sta     target + 1
        jsr     insert
        lda     #0
        jsr     select_next
        ldy     owner
        lda     #<window
        ldx     #>window
        jsr     screen_take
        bcs     @no_screen

        jsr     sound_find
        jsr     make_shapes
        stx     VIC_PAPER               ; black
        stx     VIC_BORDER
        jsr     load_level              ; 0
        ldx     #HANDLE
        ldy     #3 * 8
        jsr     put_torch
        jsr     stop_walk               ; the timer

        lda     SYSTEM_DRIVE
        sta     file + RQ_DEVICE
        inc     disk                    ; READING
        .assert READING = 1, error
        lda     #<file
        ldx     #>file
        jmp     read_file
@no_screen:
        rts

; ------------------------------------------------------------------------
; Makes the game's characters.
;
; @return X  0
; ------------------------------------------------------------------------
make_shapes:
        ldx     #63                     ; (the shadows are 32: what comes
@shape:                                 ; after them there is cleared below)
        lda     shapes,x
        sta     CHARSET + 8 * SHADE_TOP,x
        lda     shapes + 32,x
        sta     CHARSET + 8 * (LOOKS + 4 * T_GOAL),x
        lda     shapes + 32 + 64,x
        sta     CHARSET + 8 * (LOOKS + 4 * T_GOAL) + 64,x
        lda     shapes + 32 + 128,x
        sta     UPPER_SHAPES,x
        lda     shapes + 32 + 192,x
        sta     LOWER_SHAPES,x
        dex
        bpl     @shape

        ; The sprites: empty but for the crate, all the while the same.
        ldx     #63
        lda     #0
@empty:
        sta     CAP_SHAPE,x
        sta     FACE_SHAPE,x
        sta     SHIRT_SHAPE,x
        sta     TROUSERS_SHAPE,x
        sta     CRATE_SHAPE,x
        sta     TORCH_SHAPE,x
        dex
        bpl     @empty
        ldy     #3 * 7
        ldx     #7
@row:
        .repeat 4, n
        lda     shapes + 8 * (4 * T_CRATE + n),x
        sta     CRATE_SHAPE + 24 * (n / 2) + (n .mod 2),y
        .endrepeat
        dey
        dey
        dey
        dex
        bpl     @row
        lda     #PARKED
        sta     places_y + 1
        lda     #COLOR_ORANGE
        sta     VIC_SPR_SHARED
        lda     #COLOR_BROWN
        sta     VIC_SPR_SHARED + 1
        lda     #%11 << S_TORCHES
        sta     VIC_SPR_MULTI
        ldx     #S_TORCHES + 1
@sprite:
        txa
        pha
        jsr     sprite_take             ; only the pointer has one
        pla
        tax
        lda     sprite_blocks - 1,x
        sta     SPRITE_POINTERS,x
        lda     sprite_inks - 1,x
        sta     VIC_SPR0_COLOR,x
        dex
        bne     @sprite
        rts

sprite_blocks:
        .byte   <((CAP_SHAPE - SCREEN) / 64), <((FACE_SHAPE - SCREEN) / 64)
        .byte   <((SHIRT_SHAPE - SCREEN) / 64), <((TROUSERS_SHAPE - SCREEN) / 64)
        .byte   <((CRATE_SHAPE - SCREEN) / 64)
        .byte   <((TORCH_SHAPE - SCREEN) / 64), <((TORCH_SHAPE - SCREEN) / 64)
sprite_inks:
        .byte   COLOR_PURPLE, COLOR_WHITE, COLOR_CYAN, COLOR_BROWN, COLOR_YELLOW
        .byte   COLOR_YELLOW, COLOR_YELLOW

        .assert * - undo_moves <= UNDO_SIZE, lderror, "the start fits in the moves"
        .res    UNDO_SIZE - (* - undo_moves)

        .segment "RODATA"

file_name:  .byte "SOKOBAN.DAT", 0

table_class:
        .word   draw_all, handle_event, view_set_state
        .word   view_change_bounds, valid, view_shutdown

; How a sprite goes each way.
steps_x:    .byte 1, <-1, 0, 0
steps_y:    .byte 0, 0, 1, <-1

; The legs half-way a step, in the place of the last four rows: going right
; and left, then down or up, one leg and the other.
legs:
        .byte   $07, $E0, $03, $C0, $03, $C0, $03, $E0
        .byte   $07, $E0, $03, $C0, $03, $C0, $07, $C0
        .byte   $07, $E0, $06, $60, $07, $60, $00, $70
        .byte   $07, $E0, $06, $60, $06, $E0, $0E, $00
; A torch, 4 double pixels across: the flame, a shape after the other, and
; what it stands in.
flames:
        .byte   $04, $14, $19, $69, $69, $69, $69, $14
        .byte   $00, $10, $14, $19, $69, $69, $69, $14
        .byte   $10, $04, $14, $64, $69, $69, $69, $14
        .byte   $00, $04, $14, $64, $68, $69, $69, $14
        .byte   $FF, $3C, $3C, $3C, $3C, $3C, $00, $00
HANDLE          = 32            ; from flames on

; From a tile to the 8 around it: first the next one each way.
deltas:     .byte 1, <-1, STRIDE, <-STRIDE
            .byte STRIDE + 1, STRIDE - 1, <(1 - STRIDE), <(-1 - STRIDE)

; The same in the list of levels.
pick_deltas: .byte 1, <-1, PICK_ACROSS, <-PICK_ACROSS

; The tiles by their numbers in a level's data, from IN_CRATE on
; (soklevel.inc).
tiles_in:   .byte CRATE, GOAL, PLAYER, CRATE | GOAL, PLAYER | GOAL

; Each look's colour, from T_GOAL on.
inks:       .byte COLOR_WHITE, COLOR_YELLOW, COLOR_GREEN, COLOR_LIGHTBLUE

; The shadow on a tile, by the walls next to it: the one above (1), to the
; left (2) and between those (4).
shades:     .byte ' ', SHADE_TOP, SHADE_LEFT, SHADE_BOTH, SHADE_CORNER, SHADE_TOP, SHADE_LEFT, SHADE_BOTH

; A tile's cells, and the walls that can shade each.
corners:    .byte 0, 1, COLUMNS, COLUMNS + 1
shaders:    .byte 7, 1, 2, 0

; The keys: the words' too, with what each does, then the ways.
COMMANDS    = 5
keys:       .byte "urlpn", "dasw"
KEYS        = * - keys
key_low:    .byte <undo, <restart, <pick, <previous, <next
key_high:   .byte >undo, >restart, >pick, >previous, >next
word_from:  .byte 1, 7, 16, 24, 34      ; each word's first column

; The texts (print): where, in what colour, and the letters, ended by a 0.
; The place is that of the first byte: three cells before the letters, so
; on the row before.
.macro TEXT xx, yy, color, letters
        .byte   COLUMNS - 3 + (xx), yy, color, letters, 0
.endmacro
texts:
t_words:    TEXT 1, 1, COLOR_LIGHTBLUE, "Undo  Restart  Levels  Previous  Next"
t_counts:   TEXT 1, 0, COLOR_LIGHTGREY, "Level      Moves        Pushes"
LEVEL_END_X = 9                 ; the numbers' last columns
MOVES_END_X = 22
PUSHES_END_X = 36
t_pick:     TEXT 1, 0, COLOR_WHITE, "Choose a level"
t_pick_2:   TEXT 1, 1, COLOR_LIGHTGREY, "RETURN plays it, RUN/STOP goes back"
t_credit:   TEXT 1, 19, COLOR_LIGHTBLUE, "Levels: Microban by David W. Skinner"
t_failed:   TEXT 1, 21, COLOR_LIGHTRED, "It could not be saved."
t_solved:   TEXT 0, 1, COLOR_LIGHTGREEN, "Solved! Press RETURN for the next level"
t_unsaved:  TEXT 0, 1, COLOR_LIGHTRED, "Solved, but not saved. RETURN: the next"
        .assert t_unsaved - texts < 256, lderror, "print's X"

; The sounds: a step, a crate pushed, one pushed onto a goal, the level
; solved.
s_step:     EFFECT  10, $00, $40, 0, 0
            STEP    1, WAVE_NOISE, NOTE_C5, 0
            EFFECT_END
s_push:     EFFECT  15, $04, $00, 0, 0
            STEP    5, WAVE_NOISE, NOTE_C3, 0
            EFFECT_END
s_home:     EFFECT  20, $07, $00, 0, 0
            STEP    4, WAVE_TRIANGLE, NOTE_G5, 0
            STEP    10, WAVE_TRIANGLE, NOTE_C6 | NOTE_TIED, 0
            EFFECT_END
s_solved:   EFFECT  50, $09, $00, $40, 12
            STEP    6, WAVE_PULSE, NOTE_C5, 0
            STEP    6, WAVE_PULSE, NOTE_E5, 0
            STEP    6, WAVE_PULSE, NOTE_G5, 0
            STEP    30, WAVE_PULSE, NOTE_C6, 0
            EFFECT_END

        .segment "BSS"

owner:      .res 1
; What a level begins without (load_level): from here
state:      .res 1
left:       .res 1              ; crates not on a goal
moves:      .res 2
pushes:     .res 2
undos:      .res 2              ; moves that can be taken back
cleared_end:                    ; to here
level:      .res 1              ; from 0
chosen:     .res 1              ; PICKING: the level pointed out
left_x:     .res 1              ; the level's first column
top_y:      .res 1              ; and row, on the screen
player:     .res 1              ; its place in cells
face:       .res 1              ; the way it looks
disk:       .res 1              ; READING, WRITING or 0
unsaved:    .res 1              ; not 0: to be written, when the disk is free
unread:     .res 1              ; not 0: the file is there but not to be read,
                                ; and so is left alone
failed:     .res 1              ; not 0: it could not be written
quitting:   .res 1              ; not 0: to end when it is
way:        .res 1              ; go's and undo's: the way, with PUSHED,
rear:       .res 1              ; the player's tile, and the two that way
front:      .res 1
beyond:     .res 1
column:     .res 1
row:        .res 1
bits:       .res 1              ; load_level's
kind:       .res 1
flame_wait: .res 1              ; frames until the flames change,
flame:      .res 1              ; and how often they did
hold:       .res 1              ; frames until the key held walks on,
held_way:   .res 1              ; and its way
pressed:    .res 1              ; the key taken last
places_x:   .res 4              ; where the player, the crate and the two
places_y:   .res 4              ; torches are, in UNITs from the screen's
                                ; top left
frames:     .res 1
look:       .res 1              ; draw_tile's
ink:        .res 1
place:      .res 1              ; scratch
count:      .res 1
index:      .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Whether it may end (the view's valid): not while the file is written,
; which would be left half done. It ends as soon as that is.
;
; @param A  the command
; @return C  set to refuse
; ------------------------------------------------------------------------
valid:
        cmp     #CM_QUIT
        bne     @may
        lda     disk
        cmp     #WRITING
        bne     @may
        sta     quitting                ; C set
        rts
@may:
        clc
; Ends it: the system does all there is to do.
quit:
        rts

; ------------------------------------------------------------------------
; The sounds, when there is a KEXT for them: sound_find and play_effect
; (sound.inc).
; ------------------------------------------------------------------------
        SOUND_PLAYER

; ------------------------------------------------------------------------
; The table's events.
; ------------------------------------------------------------------------
handle_event:
        ldx     event + EVENT_CODE      ; or the command
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        bne     @input
        cpx     #CM_TIMER
        beq     @timer
        cpx     #CM_IO_DONE
        bne     no_key
        jmp     told
@timer:
        jsr     animate
        jmp     walk_on
@input:
        cmp     #EV_KEY_DOWN
        bne     @no_key
        jmp     key
@no_key:
        cmp     #EV_KEY_UP
        bne     press
        lda     event + EVENT_KEY
        cmp     held
        bne     no_key
        lda     #NO_KEY
        sta     held
no_key:
        rts

; ------------------------------------------------------------------------
; A press: on a level in the list, or on a word (once it is solved, on what
; is there in their place). One on the board is not taken.
;
; @param X  the column
; ------------------------------------------------------------------------
press:
        stx     column
        lda     event + EVENT_ROW
        sta     row
        lda     state
        cmp     #PICKING
        beq     @list
        ldx     row
        cpx     #BOARD_Y
        bne     no_key
        pha
        jsr     take_event
        pla
        beq     @words
        jmp     next                    ; SOLVED
@words:
        lda     column
        ldx     #COMMANDS - 1
@word:
        cmp     word_from,x
        bcs     do_command
        dex
        bpl     @word
        rts

@list:
        jsr     take_event
        lda     row                     ; what lies beside the list comes out
        sec                             ; past the last level
        sbc     #PICK_Y + 1
        ldx     #PICK_ACROSS
        jsr     mul8
        sta     count
        lda     column
        lsr     a
        lsr     a
        .assert PICK_W = 4, error
        clc
        adc     count
        cmp     #LEVELS
        bcs     no_key
        jmp     new_level

; ------------------------------------------------------------------------
; A key.
;
; @param X  its code
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     no_key
        lda     event + EVENT_KEY
        cmp     held
        bne     @new
        jmp     clear_event             ; it repeats: walk_on sees to it
@new:
        sta     pressed
        txa
        pha
        jsr     take_event
        pla
        cmp     #' '
        bne     @code
        lda     #KEY_RETURN             ; the same
@code:
        ldx     state
        cpx     #PICKING
        bne     @game
        jmp     pick_key
@game:
        cmp     #KEY_RETURN
        beq     on
        ldx     #0                      ; undo's
        cmp     #KEY_DELETE
        beq     do_command
        cmp     #KEY_RIGHT
        bcc     @letter
        sbc     #KEY_RIGHT
        cmp     #WAYS
        bcc     go_key
        rts
@letter:
        ora     #$20                    ; in small letters
        ldx     #KEYS - 1
@key:
        cmp     keys,x
        beq     key_found
        dex
        bpl     @key
        rts

; Does what key X, or word X, stands for.
do_command:
        lda     key_low,x
        sta     @jump + 1
        lda     key_high,x
        sta     @jump + 2
@jump:
        jmp     $0000                   ; written above

key_found:
        cpx     #COMMANDS
        bcc     do_command
        txa
        sbc     #COMMANDS               ; C set
        ; fall through

; ------------------------------------------------------------------------
; A key that walks: a step now, more from walk_on while it is held.
;
; @param A  the way
; ------------------------------------------------------------------------
go_key:
        sta     held_way
        lda     pressed
        sta     held
        lda     #HOLD_FRAMES
        sta     hold
        jsr     start_timer
        lda     held_way
        jmp     go

; ------------------------------------------------------------------------
; To the next level (on: when this one is solved), from the last one to
; the list; to the previous one; the same again; to level A.
; ------------------------------------------------------------------------
on:
        txa                             ; state
        beq     stay
next:
        lda     level
        cmp     #LEVELS - 1
        bcs     pick
        adc     #1                      ; C clear
        bcc     new_level               ; always
previous:
        lda     level
        beq     stay
        dec     level
restart:
        lda     level
new_level:
        sta     level
        jsr     load_level
        jmp     draw_all
stay:
        rts

; ------------------------------------------------------------------------
; Shows the list of levels, this one pointed out.
; ------------------------------------------------------------------------
pick:
        lda     level
        sta     chosen
        lda     #PICKING
set_state:
        sta     state
        jmp     draw_all

; ------------------------------------------------------------------------
; A key in the list of levels: the cursor keys point out another, RETURN
; plays it, RUN/STOP or L goes back.
;
; @param A  its code
; ------------------------------------------------------------------------
pick_key:
        cmp     #KEY_STOP
        beq     @back
        ldx     chosen
        cmp     #KEY_RETURN
        beq     @play
        cmp     #KEY_RIGHT
        bcs     @move
        ora     #$20
        cmp     #'l'
        bne     @none
@back:
        lda     #PLAYING
        ldx     left
        bne     set_state
        lda     #SOLVED
        bne     set_state               ; always
@play:
        txa
        jmp     new_level

@move:
        sbc     #KEY_RIGHT              ; C set
        cmp     #WAYS
        bcs     @none
        tay
        txa
        adc     pick_deltas,y           ; C clear
        cmp     #LEVELS                 ; (below 0 is far above it)
        bcs     @none
        sta     chosen
        jsr     draw_choice             ; the one before, X
        ldx     chosen
        jmp     draw_choice
@none:
        rts

; ------------------------------------------------------------------------
; Goes one tile, pushing the crate there if there is one and it can move.
; Else the player only turns.
;
; @param A  the way
; ------------------------------------------------------------------------
go:
        ldx     state
        bne     @over                   ; SOLVED
        sta     way
        sta     face
        jsr     ahead
        ldx     front
        lda     cells,x
        bmi     @turn
        and     #CRATE
        beq     @walk
        lda     cells,y
        bmi     @turn
        and     #CRATE
        beq     @push
@turn:
        jmp     show_player
@over:
        rts

@push:
        jsr     push_crate              ; from X, front, to Y, beyond
        ldx     #pushes - moves
        jsr     count_up
        lda     way
        ora     #PUSHED
        sta     way

        ; The move is noted, over the oldest when there is no room.
@walk:
        jsr     undo_place
        bcs     @odd
        and     #%11110000
        ora     way
        bcc     @note                   ; always
@odd:
        and     #%00001111
        sta     place
        lda     way
        asl     a
        asl     a
        asl     a
        asl     a
        ora     place
@note:
        sta     (data_ptr),y
        lda     undos + 1
        cmp     #UNDO_PAGES
        bcs     @all                    ; all in use
        ldx     #undos - moves
        jsr     count_up
@all:
        ldx     #0
        jsr     count_up
        jsr     step_sound
        jsr     slide
        lda     left
        bne     @over

        ; All are home: noted, and written to the file with the level to go
        ; on with.
        inc     state
        .assert SOLVED = PLAYING + 1, error
        ldx     level
        jsr     bit_of
        ora     solved,x
        sta     solved,x
        ldx     level
        inx
        cpx     #LEVELS
        bcc     @next
        dex
@next:
        stx     saved_level
        PLAY_EFFECT s_solved
        jsr     save
        jmp     draw_words

; ------------------------------------------------------------------------
; Plays a move's sound, but the last one's, which has its own (go).
; ------------------------------------------------------------------------
step_sound:
        lda     #<s_step
        ldx     #>s_step
        ldy     way
        cpy     #PUSHED
        bcc     @play
        ldy     left
        beq     @none
        lda     #<s_push
        ldx     #>s_push
        ldy     beyond
        pha
        lda     cells,y
        lsr     a
        pla
        bcc     @play
        .assert GOAL = 1, error
        lda     #<s_home
        ldx     #>s_home
@play:
        jmp     play_effect
@none:
        rts

; ------------------------------------------------------------------------
; Shows a move that was made in cells: the player goes from rear to front,
; and with PUSHED in way a crate from front to beyond. Its sprite begins
; and ends on characters of the same shape, so that it does not matter when
; in a frame one takes the other's place.
; ------------------------------------------------------------------------
slide:
        jsr     show_player             ; still at rear, but turned
        ldx     front
        stx     player
        lda     way
        cmp     #PUSHED
        bcc     @walk
        ldy     #1
        jsr     put_sprite
        jsr     show_sprites
        ldx     front                   ; the tile without it
        jsr     draw_tile
@walk:
        lda     #SLIDE_FRAMES
        sta     frames
@frame:
        jsr     frame_wait
        ldy     face
        ldx     #1
@move:
        lda     places_x,x
        clc
        adc     steps_x,y
        sta     places_x,x
        lda     places_y,x
        clc
        adc     steps_y,y
        sta     places_y,x
        dex
        bpl     @move
        jsr     show_sprites
        dec     frames
        beq     @there
        lda     frames
        cmp     #SLIDE_FRAMES / 2
        bne     @frame

        ; Half-way: other legs, until show_player. Going down or up it is
        ; the one and the other by turns.
        lda     face
        cmp     #DOWN
        .assert RIGHT < DOWN && LEFT < DOWN && DOWN = 2, error
        bcc     @legs
        lda     moves
        and     #1
        ora     #2
@legs:
        asl     a
        asl     a
        asl     a
        tax
        ldy     #3 * 12
@leg:
        lda     legs,x
        sta     TROUSERS_SHAPE,y
        lda     legs + 1,x
        sta     TROUSERS_SHAPE + 1,y
        inx
        inx
        iny
        iny
        iny
        cpy     #3 * 16
        bne     @leg
        beq     @frame                  ; always
@there:

        lda     #PARKED                 ; which show_player shows
        sta     places_y + 1
        jmp     draw_move

; ------------------------------------------------------------------------
; Shows the player at his tile, looking the way he does.
; ------------------------------------------------------------------------
show_player:
        lda     face                    ; his shape
        asl     a
        asl     a
        asl     a
        asl     a
        tax
        ldy     #0
@row:
        .repeat 2, n
        lda     UPPER_SHAPES + 8 * n,x
        sta     CAP_SHAPE + n,y
        lda     UPPER_SHAPES + 8 * n + 4,x
        sta     FACE_SHAPE + 3 * 4 + n,y
        .endrepeat
        inx
        iny
        iny
        iny
        cpy     #3 * 4
        bne     @row
        cpx     #16 * DOWN + 4 + 1      ; up, on from there: the same below
        bcc     @lower
        ldx     #16 * DOWN + 4
@lower:
        ldy     #0
@low_row:
        .repeat 2, n
        lda     LOWER_SHAPES - 4 + 8 * n,x
        sta     SHIRT_SHAPE + 3 * 8 + n,y
        lda     LOWER_SHAPES + 8 * n,x
        sta     TROUSERS_SHAPE + 3 * 12 + n,y
        .endrepeat
        inx
        iny
        iny
        iny
        cpy     #3 * 4
        bne     @low_row
        ldx     player
        ldy     #0
        jsr     put_sprite
        jsr     show_sprites
        lda     VIC_SPR_ENABLE
        ora     #S_BITS
        sta     VIC_SPR_ENABLE
        rts

; Puts Y, 0 the player, 1 the crate, 2 or 3 a torch, at tile X. Keeps Y.
put_sprite:
        txa
        jsr     tile_cell
        asl     a
        sta     places_x,y
        txa
        asl     a
        sta     places_y,y
        rts

; ------------------------------------------------------------------------
; Moves the sprites to their places.
; ------------------------------------------------------------------------
show_sprites:
        ldx     #2 * (S_TORCHES + 1)    ; from the last one's on down
        ldy     #3
@sprite:
        lda     places_y,y
        asl     a
        asl     a
        adc     #SPRITE_Y0              ; C clear
        sta     VIC_SPR0_Y,x
        lda     places_x,y
        clc
        adc     #SPRITE_X0 / UNIT
        asl     a
        asl     a                       ; C: the ninth bit
        sta     VIC_SPR0_X,x
        rol     place
        dey
        bpl     @next
        iny                             ; the player's, all four
@next:
        dex
        dex
        bne     @sprite
        .assert S_BITS = %11111110 && S_CRATE = 5 && S_TORCHES = 6, error
        asl     place
        lda     place
        and     #S_BITS
        sta     place
        php
        sei                             ; the interrupt moves the pointer
        lda     VIC_SPR_XHI
        and     #<~S_BITS
        ora     place
        sta     VIC_SPR_XHI
        plp
        rts

; ------------------------------------------------------------------------
; Takes the last move back.
; ------------------------------------------------------------------------
undo:
        lda     state
        bne     go_over                 ; SOLVED
        lda     undos
        ora     undos + 1
        beq     go_over
        ldx     #undos - moves
        jsr     count_down
        ldx     #0
        jsr     count_down
        jsr     undo_place
        bcc     @even
        lsr     a
        lsr     a
        lsr     a
        lsr     a
@even:
        and     #PUSHED | UP
        sta     way
        and     #UP                     ; without PUSHED
        sta     face
        tax
        lda     player
        sec
        sbc     deltas,x
        sta     player
        jsr     ahead
        lda     way
        cmp     #PUSHED
        bcc     draw_move
        ldx     beyond                  ; the crate steps back after the player
        ldy     front
        jsr     push_crate
        ldx     #pushes - moves
        jsr     count_down
        ; fall through

; ------------------------------------------------------------------------
; Draws what a move changed: the crate's two tiles, the player and the
; numbers.
; ------------------------------------------------------------------------
draw_move:
        ldx     front
        jsr     draw_tile
        ldx     beyond
        jsr     draw_tile
        jsr     show_player
        jmp     draw_counts

; Adds one to a counter, X from moves on.
count_up:
        inc     moves,x
        bne     go_over
        inc     moves + 1,x
go_over:
        rts

; Takes one from it.
count_down:
        lda     moves,x
        bne     @low
        dec     moves + 1,x
@low:
        dec     moves,x
        rts

; ------------------------------------------------------------------------
; Notes the player's tile and the next two the way it looks.
;
; @return rear, front, beyond  they (Y beyond too)
; ------------------------------------------------------------------------
ahead:
        ldx     face
        lda     player
        sta     rear
        clc
        adc     deltas,x
        sta     front
        clc
        adc     deltas,x
        sta     beyond
        tay
        rts

; ------------------------------------------------------------------------
; Moves the crate at X to Y, and keeps count of those not on a goal.
; ------------------------------------------------------------------------
push_crate:
        .assert GOAL = 1, error
        lda     cells,x
        eor     #CRATE
        sta     cells,x
        lsr     a
        bcc     @from
        inc     left
@from:
        lda     cells,y
        eor     #CRATE
        sta     cells,y
        lsr     a
        bcc     @to
        dec     left
@to:
        rts

; ------------------------------------------------------------------------
; Finds where move number moves is noted.
;
; @return data_ptr, Y  the byte, and A what is in it
; @return C  set when it is in the high 4 bits
; ------------------------------------------------------------------------
undo_place:
        lda     #<undo_moves
        sta     data_ptr
        lda     moves + 1
        and     #UNDO_PAGES / 2
        .assert UNDO_PAGES = 4 && UNDO_SIZE = 512, error
        lsr     a
        adc     #>undo_moves            ; C clear
        sta     data_ptr + 1
        lda     moves + 1
        lsr     a
        lda     moves
        ror     a
        tay
        lda     (data_ptr),y
        rts

; ------------------------------------------------------------------------
; Finds level X's bit in solved.
;
; @return X  its byte
; @return A  its bit
; ------------------------------------------------------------------------
bit_of:
        txa
        and     #7
        tay
        lda     #0
        sec
@bit:
        rol     a
        dey
        bpl     @bit
        pha
        txa
        lsr     a
        lsr     a
        lsr     a
        tax
        pla
        rts

; ------------------------------------------------------------------------
; Has the timer's events come every frame; set_timer: every Y frames.
; ------------------------------------------------------------------------
start_timer:
        ldy     #1
set_timer:
        lda     #<table
        ldx     #>table
        jmp     timer_set

; ------------------------------------------------------------------------
; Takes a key or a press, which also ends the walk by an earlier key: the
; timer is for the flames alone then.
; ------------------------------------------------------------------------
take_event:
        jsr     clear_event
stop_walk:
        ldy     #NO_KEY
        sty     held
        ldy     #FLAME_FRAMES
        bne     set_timer               ; always

; ------------------------------------------------------------------------
; What moves by itself, at the timer's event: the flames, which have one
; shape, and the player's eyes.
; ------------------------------------------------------------------------
animate:
        lda     state
        cmp     #PICKING
        beq     walk_done               ; none of it is there
        lda     flame_wait
        sec
        sbc     event + EVENT_INFO
        sta     flame_wait
        beq     @now
        bcs     walk_done
@now:
        lda     #FLAME_FRAMES
        sta     flame_wait
        jsr     show_player             ; his eyes open
        inc     flame
        lda     flame
        and     #BLINK - 1
        bne     @open
        lda     #%00001111
        sta     EYES
        lda     #%11110000
        sta     EYES + 1
@open:
        lda     flame
        and     #3
        asl     a
        asl     a
        asl     a
        tax
        ldy     #0
        ; fall through

; Puts 8 rows of the torches' shape, X from flames on: from byte Y on.
put_torch:
        lda     flames,x
        sta     TORCH_SHAPE,y
        iny
        iny
        iny
        inx
        txa
        and     #7
        bne     put_torch
        rts

; ------------------------------------------------------------------------
; The timer: the next step of a key held. One let go in a menu is seen by
; key_down only.
; ------------------------------------------------------------------------
walk_on:
        lda     held
        bmi     stop_walk
        jsr     key_down
        beq     stop_walk
        lda     hold
        sec
        sbc     event + EVENT_INFO
        beq     @on
        bcs     @wait
@on:
        lda     held_way
        jsr     go
        lda     #0
@wait:
        sta     hold
walk_done:
        rts

; ------------------------------------------------------------------------
; Makes the board of level, from its data, reading those before it in its
; group too.
; ------------------------------------------------------------------------
load_level:
        lda     level
        and     #IN_GROUP - 1
        sta     count
        lda     level
        lsr     a
        lsr     a
        .assert IN_GROUP = 8, error
        and     #%11111110
        tax
        lda     level_groups,x
        sta     data_ptr
        lda     level_groups + 1,x
        sta     data_ptr + 1
        ldy     #0                      ; the next byte
        lda     #%10000000              ; no bits yet, only the mark that ends
        sta     bits                    ; them
@level:
        ldx     #cleared_end - state - 1
        lda     #0
@clear:
        sta     state,x
        dex
        bpl     @clear
        lda     #DOWN
        sta     face
        inx
        lda     #BLOCKED
@blocked:
        sta     cells,x
        inx
        bne     @blocked

        ; In the middle: a tile is two cells, so half the tiles left over.
        jsr     get_size
        sta     left_x                  ; 20 less the width
        inx
        inx
        inx
        stx     column
        jsr     get_size
        sta     top_y                   ; 11 less the height, under the texts
        .assert STRIDE = 20 && TILE_ROWS = 11 && BOARD_Y = 2, error
        dex
        dex
        dex
        stx     row

        ; The tiles within the edges.
        ldx     #STRIDE + 1
@row:
        stx     index
        lda     column
        sta     place
@tile:
        lda     #0                      ; its number: ones, up to a 0
        sta     look
@one:
        jsr     get_bit
        bcc     @number
        inc     look
        lda     look
        cmp     #IN_LAST
        bne     @one
@number:
        lda     look
        cmp     #IN_CRATE
        bcs     @known
        lsr     a                       ; floor or wall: as guessed, or not
        ror     a
        sta     kind
        lda     cells - STRIDE - 1,x
        bmi     @both
        lda     cells - 1,x
        ora     cells - STRIDE,x
        bcc     @guessed                ; always
@both:
        lda     cells - 1,x
        and     cells - STRIDE,x
@guessed:
        eor     kind
        and     #BLOCKED
        bcc     @tile_in                ; always
@known:
        stx     rear
        tax
        lda     tiles_in - IN_CRATE,x
        ldx     rear
@tile_in:
        sta     cells,x
        cmp     #CRATE
        bne     @home
        inc     left
@home:
        asl     a
        bpl     @free
        .assert PLAYER = $40, error
        stx     player
@free:
        inx
        dec     place
        bne     @tile
        lda     index
        clc
        adc     #STRIDE
        tax
        dec     row
        bne     @row
        dec     count
        bmi     @done
        jmp     @level

        ; The walls to be seen: those around the free tiles; and which of
        ; those above one have a torch.
@done:
        ldy     #3                      ; the torches: none yet
        sty     kind
        lda     #PARKED
        sta     places_y + 2
        sta     places_y + 3
        lda     #1
        sta     count
        ldx     #CELLS - 1
@free_tile:
        lda     cells,x
        bmi     @walls
        stx     place
        ldy     #7
@around:
        lda     place
        clc
        adc     deltas,y
        tax
        lda     cells,x
        bpl     @no_wall
        ora     #WALL
        sta     cells,x
        cpy     #UP
        bne     @no_wall
        lda     cells - 1,x             ; wall on both sides
        and     cells + 1,x
        bpl     @no_wall
        dec     count
        bne     @no_wall
        lda     #NEXT_TORCH
        sta     count
        ldy     kind
        cpy     #2
        bcc     @enough
        dec     kind
        jsr     put_sprite
        tya
        tax
        inc     places_x,x              ; in the middle: it is half as wide
@enough:
        ldy     #UP
@no_wall:
        dey
        bpl     @around
        ldx     place
@walls:
        dex
        bne     @free_tile
        rts

; Gets a size from a level's bits: X the number that the next four are, A
; 15 less it. The one goes out at the top after those.
get_size:
        lda     #%00010000
        sta     look
@bit:
        jsr     get_bit
        rol     look
        bcc     @bit
        lda     look
        tax
        eor     #15
        rts

; Gets the next bit, in C. Keeps X.
get_bit:
        asl     bits
        bne     @got
        lda     (data_ptr),y            ; C set, the mark, goes in behind
        iny
        rol     a
        sta     bits
@got:
        rts

; ------------------------------------------------------------------------
; Writes the file, or notes that it is to be when the disk is free. One
; that was there but could not be read is left alone.
; ------------------------------------------------------------------------
save:
        lda     unread
        bne     @not
        inc     unsaved
        lda     disk
        bne     @later
        sta     unsaved
        lda     #WRITING
        sta     disk
        lda     #<saved
        sta     file + RQ_DATA
        lda     #>saved
        sta     file + RQ_DATA + 1
        lda     #<file
        ldx     #>file
        jmp     write_file
@not:
        sta     failed
@later:
        rts

; ------------------------------------------------------------------------
; The kernel is done with the file (CM_IO_DONE).
; ------------------------------------------------------------------------
told:
        ldy     #0
        lda     disk
        sty     disk
        ldx     file + RQ_ERROR
        cmp     #READING
        beq     file_read
        stx     failed
        txa
        beq     told_more
        jsr     show_failed
told_more:
        lda     unsaved
        beq     @saved
        jmp     save                    ; another solved meanwhile
@saved:
        lda     quitting
        beq     told_done
        ldy     owner
        jmp     app_quit
told_done:
        rts

file_read:
        txa
        beq     is_read
        cmp     #IO_NO_FILE
        beq     told_more ; the first time
        inc     unread
        lda     unsaved
        beq     told_done
        jsr     save                    ; which only says so
show_failed:
        lda     state
        beq     told_done ; the list says it later
        jmp     draw_all

is_read:
        ldx     #MARK - 1
@mark:
        lda     found,x
        cmp     saved,x
        bne     told_more ; not one of these: as if there were none
        dex
        bpl     @mark
        ldx     #SOLVED_BYTES - 1
@solved:
        lda     found + MARK + 1,x
        ora     solved,x
        sta     solved,x
        dex
        bpl     @solved

        ; On with the level it says, when none is begun or chosen yet.
        lda     state
        bne     @show
        lda     moves
        ora     moves + 1
        ora     level
        bne     told_more
        lda     found + MARK
        cmp     #LEVELS
        bcs     told_more
        sta     saved_level
        jsr     new_level
        jmp     told_more
@show:
        jsr     draw_all                ; the list
        jmp     told_more

; ------------------------------------------------------------------------
; Draws the whole table (the view's draw).
; ------------------------------------------------------------------------
draw_all:
        ldx     #COLUMNS * ROWS / 4
        lda     #' '
@cell:
        .repeat 4, n
        sta     TABLE + n * COLUMNS * ROWS / 4 - 1,x
        .endrepeat
        dex
        bne     @cell
        lda     VIC_SPR_ENABLE
        and     #<~S_BITS
        sta     VIC_SPR_ENABLE
        lda     state
        cmp     #PICKING
        beq     draw_list

        ldx     #t_counts - texts
        jsr     print
        jsr     draw_counts
        jsr     draw_words
        ldx     #0
@tile:
        jsr     draw_tile
        ldx     index
        inx
        cpx     #CELLS
        bne     @tile
        jmp     show_player

; ------------------------------------------------------------------------
; Shows the list of levels.
; ------------------------------------------------------------------------
draw_list:
        ldx     #t_pick - texts
        jsr     print
        ldx     #t_pick_2 - texts
        jsr     print
        ldx     #t_credit - texts
        jsr     print
        lda     failed
        beq     @levels
        ldx     #t_failed - texts
        jsr     print
@levels:
        ldx     #0
@level:
        jsr     draw_choice
        ldx     index
        inx
        cpx     #LEVELS
        bne     @level
        rts

; ------------------------------------------------------------------------
; Shows level X in the list: green when it is solved, white with a mark
; when it is the one pointed out.
;
; @return index  the level
; ------------------------------------------------------------------------
draw_choice:
        stx     index
        jsr     bit_of
        ldy     #COLOR_GREY
        and     solved,x
        beq     @color
        ldy     #COLOR_GREEN
@color:
        lda     index
        cmp     chosen
        bne     @plain
        ldy     #COLOR_WHITE
@plain:
        sty     ink
        ldx     #PICK_Y + 1
@row:
        cmp     #PICK_ACROSS
        bcc     @across
        sbc     #PICK_ACROSS            ; C set
        inx
        bne     @row                    ; always
@across:
        asl     a
        asl     a
        .assert PICK_W = 4, error
        jsr     at
        ldy     #PICK_W - 1
        ldx     index
        jsr     put_level
        lda     index
        cmp     chosen
        bne     @done
        lda     #'>'                    ; right before the number
        sta     (screen_ptr),y
@done:
        rts

; ------------------------------------------------------------------------
; Shows the level, the moves and the pushes.
; ------------------------------------------------------------------------
draw_counts:
        lda     #COLOR_WHITE
        sta     ink
        lda     #0
        ldx     #1
        jsr     at
        ldy     #LEVEL_END_X
        ldx     level
        jsr     put_level
        ldy     #MOVES_END_X
        lda     moves
        ldx     moves + 1
        jsr     put_number
        ldy     #PUSHES_END_X
        lda     pushes
        ldx     pushes + 1
        bcs     put_number              ; always (put_number's)

; Shows level X's number, as put_number.
put_level:
        inx
        txa
        ldx     #0
        ; fall through

; ------------------------------------------------------------------------
; Shows the number A/X in ink, and a space before it.
;
; @param Y  its last digit's column, from screen_ptr
; @return Y  the space's
; @return C  set
; ------------------------------------------------------------------------
put_number:
        sta     r0
        stx     r0 + 1
@digit:
        ldx     #16                     ; by 10: the rest in A
        lda     #0
@bit:
        asl     r0
        rol     r0 + 1
        rol     a
        cmp     #10
        bcc     @less
        sbc     #10
        inc     r0
@less:
        dex
        bne     @bit
        ora     #'0'
        sta     (screen_ptr),y
        lda     ink
        sta     (color_ptr),y
        dey
        lda     r0
        ora     r0 + 1
        bne     @digit
        lda     #' '
        sta     (screen_ptr),y
        sec
        rts

; ------------------------------------------------------------------------
; Shows the words to press; once it is solved, that, in their place.
; ------------------------------------------------------------------------
draw_words:
        ldx     #t_words - texts
        lda     state
        beq     print
        ldx     #t_solved - texts
        lda     failed
        beq     print
        ldx     #t_unsaved - texts
        ; fall through

; ------------------------------------------------------------------------
; Shows text X, from texts on.
; ------------------------------------------------------------------------
print:
        txa
        clc
        adc     #<texts
        sta     data_ptr
        lda     #0
        adc     #>texts
        sta     data_ptr + 1
        ldy     #1
        lda     (data_ptr),y
        tax
        iny
        lda     (data_ptr),y
        sta     ink
        ldy     #0
        lda     (data_ptr),y
        jsr     at
        ldy     #3
@letter:
        lda     (data_ptr),y
        beq     @done
        sta     (screen_ptr),y
        lda     ink
        sta     (color_ptr),y
        iny
        bne     @letter                 ; always
@done:
        rts

; ------------------------------------------------------------------------
; Points them at tile index's upper left cell: at, with place its column.
; ------------------------------------------------------------------------
tile_at:
        lda     index
        jsr     tile_cell
        ; fall through

; ------------------------------------------------------------------------
; Points screen_ptr at a cell of the screen, and color_ptr at its colour.
; Keeps Y.
;
; @param A  its column, which may be past the row's end
; @param X  its row, the menu bar's 0
; ------------------------------------------------------------------------
at:
        sta     place
        lda     #COLUMNS
        jsr     mul8
        clc
        adc     place
        sta     screen_ptr
        sta     color_ptr
        txa
        adc     #>SCREEN
        sta     screen_ptr + 1
        adc     #>TO_COLOR              ; C clear
        sta     color_ptr + 1
        rts

; ------------------------------------------------------------------------
; Finds tile A's upper left cell. Keeps Y.
;
; @return A  its column
; @return X  its row on the screen
; ------------------------------------------------------------------------
tile_cell:
        ldx     top_y
@row:
        cmp     #STRIDE
        bcc     @column
        sbc     #STRIDE                 ; C set
        inx
        inx
        bne     @row                    ; always
@column:
        asl     a
        adc     left_x                  ; C clear
        rts

; ------------------------------------------------------------------------
; Draws tile X, without the player. Outside the walls that is no more than
; their shadows.
;
; @return index  the tile
; ------------------------------------------------------------------------
draw_tile:
        stx     index
        lda     #COLOR_LIGHTBLUE        ; the shadows'
        sta     ink
        lda     cells,x
        sta     look                    ; bit 7: outside
        bpl     @free
        and     #WALL
        beq     @open
        lda     #T_WALL
        bne     @look                   ; always
@free:
        and     #GOAL | CRATE
        beq     @open
@look:
        sta     look
        jsr     tile_at
        ldx     look
        lda     inks - T_GOAL,x
        sta     ink
        txa                             ; its last character
        asl     a
        asl     a
        adc     #LOOKS + 3              ; C clear
        ldx     #3
@cell:
        ldy     corners,x
        jsr     put
        sec
        sbc     #1
        dex
        bpl     @cell
        rts

        ; Open: the walls it has a shadow from, as shades goes by. The first
        ; column has none to its left (that is the row before's last).
@open:
        jsr     tile_at
        lda     #0
        sta     kind
        lda     index
        sec
        sbc     #STRIDE
        tax
        lda     place                   ; its column
        cmp     left_x
        beq     @above
        lda     cells - 1,x
        jsr     wall_bit
        ldy     index
        lda     cells - 1,y
        jsr     wall_bit
@above:
        lda     cells,x
        jsr     wall_bit
        ldx     #3
@shade:
        lda     kind
        and     shaders,x
        tay
        lda     shades,y
        ldy     corners,x
        cmp     #' '
        bne     @put
        bit     look                    ; outside no blank, which may lie
        bmi     @next                   ; past the screen's edge
@put:
        jsr     put
@next:
        dex
        bpl     @shade
        rts

; Puts character A in cell Y, in ink. Keeps A and X.
put:
        sta     (screen_ptr),y
        pha
        lda     ink
        sta     (color_ptr),y
        pla
        rts

; Takes a tile's WALL bit into kind, from below. Keeps X.
wall_bit:
        and     #WALL
        cmp     #WALL
        rol     kind
        rts
