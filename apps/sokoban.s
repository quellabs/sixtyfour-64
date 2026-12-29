; Sokoban: a full-screen application (screen_take) with characters of its
; own. Push every crate onto a goal; a crate can only be pushed, one at a
; time.
;
; The cursor keys, or W, A, S and D, walk and push, on and on while one is
; held. The mouse: a press on
; a tile walks there by the shortest way, if there is one without pushing;
; a press on a crate beside the player pushes it. U or DEL takes a move
; back, R starts the level again, N and P go to the next and the previous
; level, L shows them all; the same are words on the screen.
;
; The levels are David W. Skinner's (soklevel.inc). The ones solved, and
; the one to go on with, are kept in a file on the system drive. It is
; read and written while the game goes on.
;
; A tile is 2 by 2 cells; a cell has one colour of its own and the paper's,
; black. The board (cells) is a row of bytes, STRIDE to a row. It has no
; rim: every level is closed, so nothing gets past its walls.
;
; A step is a slide: sprites the shape of the player and the crate take
; their characters' place, move in SLIDE_FRAMES frames, and give it back
; (slide). Nothing else goes on in those; keys wait in the queue.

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
; it touches a free tile (draw_tile). find_way notes in it that the target
; can be reached from there (COME) and which way that is.
GOAL            = %00000001
CRATE           = %00000010
WAY             = %00001100
COME            = %00010000
PLAYER          = %01000000     ; in a level's data: the player's place
BLOCKED         = %10000000

; What a tile looks like, as the shapes have them: a free one as its GOAL
; and CRATE say.
T_FLOOR         = 0
T_GOAL          = GOAL
T_CRATE         = CRATE
T_HOME          = GOAL | CRATE
T_WALL          = 4
T_PLAYER        = 5             ; to the right, left, down, up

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
HOLD_FRAMES     = 8             ; a key held so long goes on walking

; The slide, and its sprites: the player's head and body, and the crate, a
; block of 64 bytes each, where eight characters are that nothing here
; shows. A sprite's place is kept in units of 4 pixels, UNIT.
SLIDE_FRAMES    = 4
UNIT            = 4
S_HEAD          = 1
S_BODY          = 2
S_CRATE         = 3
S_PLAYER_BITS   = 1 << S_HEAD | 1 << S_BODY
S_CRATE_BIT     = 1 << S_CRATE
HEAD_SHAPE      = CHARSET + 8 * 200
BODY_SHAPE      = CHARSET + 8 * 216
CRATE_SHAPE     = CHARSET + 8 * 224
SPRITE_X0       = 24            ; the screen's top left for sprites
SPRITE_Y0       = 50
        .assert SLIDE_FRAMES * UNIT = 16, error, "a slide is one tile"
        .assert HEAD_SHAPE .mod 64 = 0 && BODY_SHAPE .mod 64 = 0 && CRATE_SHAPE .mod 64 = 0, error

; The list of levels.
PICK_Y          = 3             ; its first row
PICK_ACROSS     = 10            ; levels in a row,
PICK_W          = 4             ; each so many cells

; What the disk is doing.
READING         = 1
WRITING         = 2

COLOR_GREEN     = 5
COLOR_YELLOW    = 7
COLOR_ORANGE    = 8
COLOR_LIGHTRED  = 10
COLOR_DARKGREY  = 11
COLOR_LIGHTGREEN = 13
COLOR_LIGHTGREY = 15

; Zero page, within one call only.
screen_ptr      = PROGRAM_ZP
color_ptr       = PROGRAM_ZP + 2
data_ptr        = PROGRAM_ZP + 4

; find_way's tiles, in the desktop's draw buffer, which this program has no
; other use for.
queue           = buf_code
        .assert buf_color = buf_code + 40, error, "80 bytes in a row"

        .segment "TAG"

        APPLICATION 1, init, quit, "SOKOBAN"

        .segment "RODATA"

        .include "soklevel.inc"         ; the levels
        .assert QUEUE_MAX = 80, error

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
        bcs     no_screen

        jsr     sound_find
        jsr     make_shapes
        stx     VIC_PAPER               ; black
        stx     VIC_BORDER
        jsr     load_level              ; 0

        lda     SYSTEM_DRIVE
        sta     file + RQ_DEVICE
        inc     disk                    ; READING
        .assert READING = 1, error
        lda     #<file
        ldx     #>file
        jmp     read_file

; ------------------------------------------------------------------------
; Makes the game's characters.
;
; @return X  0
; ------------------------------------------------------------------------
make_shapes:
        ldx     #4 * SHAPES
        .assert 4 * SHAPES < 256, error
@shape:
        lda     shapes - 1,x
        sta     CHARSET + 8 * SHAPE_FIRST - 1,x
        lda     shapes + 4 * SHAPES - 1,x
        sta     CHARSET + 8 * SHAPE_FIRST + 4 * SHAPES - 1,x
        dex
        bne     @shape

        ; The sprites: empty but for the crate, all the while the same.
        ldx     #63
        lda     #0
@empty:
        sta     HEAD_SHAPE,x
        sta     BODY_SHAPE,x
        sta     CRATE_SHAPE,x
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
        ldx     #S_CRATE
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
no_screen:
        rts

sprite_blocks:
        .byte   <((HEAD_SHAPE - SCREEN) / 64), <((BODY_SHAPE - SCREEN) / 64), <((CRATE_SHAPE - SCREEN) / 64)
sprite_inks: .byte COLOR_LIGHTRED, COLOR_LIGHTBLUE, COLOR_ORANGE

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

; From a tile to the 8 around it: first the next one each way.
deltas:     .byte 1, <-1, STRIDE, <-STRIDE
            .byte STRIDE + 1, STRIDE - 1, <(1 - STRIDE), <(-1 - STRIDE)

; The same in the list of levels.
pick_deltas: .byte 1, <-1, PICK_ACROSS, <-PICK_ACROSS

; The tiles by their numbers in a level's data (soklevel.inc).
tiles_in:   .byte 0, BLOCKED, CRATE, GOAL, PLAYER, CRATE | GOAL, PLAYER | GOAL

; Each look's colour; the player's head has another (draw_tile).
inks:       .byte COLOR_DARKGREY, COLOR_YELLOW, COLOR_ORANGE, COLOR_GREEN, COLOR_GREY
            .res WAYS, COLOR_LIGHTBLUE

; A tile's cells.
corners:    .byte 0, 1, COLUMNS, COLUMNS + 1

; The keys, and what each does; the first five are the words' too.
COMMANDS    = 5
keys:       .byte "urlpnws", "ad"
KEYS        = * - keys
key_low:    .byte <undo, <restart, <pick, <previous, <next
            .byte <go_up, <go_down, <go_left, <go_right
key_high:   .byte >undo, >restart, >pick, >previous, >next
            .byte >go_up, >go_down, >go_left, >go_right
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

; The sounds: a step, a crate pushed, one pushed onto a goal, no way
; there, the level solved.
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
s_no_way:   EFFECT  10, $05, $00, 0, 0
            STEP    6, WAVE_TRIANGLE, NOTE_C3, 0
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
walking:    .res 1              ; not 0: on the way to target_cell
left:       .res 1              ; crates not on a goal
moves:      .res 2
pushes:     .res 2
undos:      .res 2              ; moves that can be taken back
cleared_end:                    ; to here
level:      .res 1              ; from 0
chosen:     .res 1              ; PICKING: the level pointed out
cells:      .res 256            ; the board: CELLS, and more that is BLOCKED
left_x:     .res 1              ; the level's first column
top_y:      .res 1              ; and row, on the screen
player:     .res 1              ; its place in cells
face:       .res 1              ; the way it looks
target_cell: .res 1
found:      .res SAVED          ; the file as it is read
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
hold:       .res 1              ; frames until the key held walks on,
held_way:   .res 1              ; and its way
pressed:    .res 1              ; the key taken last
places_x:   .res 2              ; slide's: where the player and the crate
places_y:   .res 2              ; are, in UNITs from the screen's top left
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
        jmp     walk_on
@input:
        ldy     event + EVENT_MODS      ; or the row
        sty     row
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
        rts

; ------------------------------------------------------------------------
; A press: on a level in the list, a word, or a tile.
;
; @param X  the column
; ------------------------------------------------------------------------
press:
        stx     column
        jsr     take_event
        lda     state
        beq     on_board
        cmp     #SOLVED
        beq     @next

        lda     row                     ; the list: what lies beside it comes
        sec                             ; out past the last level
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
@next:
        jmp     next
no_key:
        rts

on_board:
        lda     row
        cmp     #BOARD_Y + 1
        bcs     @board
        cmp     #BOARD_Y
        bne     no_key
        lda     column
        ldx     #COMMANDS - 1
@word:
        cmp     word_from,x
        bcs     do_command
        dex
        bpl     @word
        rts
@board:
        jmp     walk_to

; ------------------------------------------------------------------------
; A key.
;
; @param X  its code
; @param Y  the modifiers
; ------------------------------------------------------------------------
key:
        tya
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
        bcs     no_key
        jmp     go_key
@letter:
        ora     #$20                    ; in small letters
        ldx     #KEYS - 1
@key:
        cmp     keys,x
        beq     do_command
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

go_right:
        lda     #RIGHT
        .byte   $2C                     ; bit: passes over the lda below
go_left:
        lda     #LEFT
        .byte   $2C
go_down:
        lda     #DOWN
        .byte   $2C
go_up:
        lda     #UP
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
        jmp     draw_move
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
; and with PUSHED in way a crate from front to beyond. The sprites begin
; and end on characters of the same shape, so that it does not matter when
; in a frame one takes the other's place.
; ------------------------------------------------------------------------
slide:
        lda     face                    ; the player's shape: his characters',
        asl     a                       ; 32 bytes
        asl     a
        asl     a
        asl     a
        asl     a
        tax
        ldy     #0
@row:
        .repeat 2, n
        lda     CHARSET + 8 * (SHAPE_FIRST + 4 * T_PLAYER + n),x
        sta     HEAD_SHAPE + n,y
        lda     CHARSET + 8 * (SHAPE_FIRST + 4 * T_PLAYER + 2 + n),x
        sta     BODY_SHAPE + 24 + n,y
        .endrepeat
        inx
        iny
        iny
        iny
        cpy     #24
        bne     @row

        ldx     front
        ldy     #1
        jsr     put_sprite
        ldx     rear
        ldy     #0
        jsr     put_sprite
        jsr     show_sprites
        lda     way
        cmp     #PUSHED
        lda     #S_PLAYER_BITS
        bcc     @on
        lda     #S_PLAYER_BITS | S_CRATE_BIT
@on:
        ora     VIC_SPR_ENABLE
        sta     VIC_SPR_ENABLE

        ldx     #$FF                    ; the tiles without them
        stx     player
        ldx     rear
        jsr     draw_tile
        ldx     front
        jsr     draw_tile
        lda     front
        sta     player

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
        bne     @frame

        jsr     draw_move
        lda     VIC_SPR_ENABLE
        and     #<~(S_PLAYER_BITS | S_CRATE_BIT)
        sta     VIC_SPR_ENABLE
        rts

; Puts sprite Y, 0 the player or 1 the crate, at tile X. Keeps Y.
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
        lda     places_y
        jsr     @line
        sta     VIC_SPR0_Y + 2 * S_HEAD
        sta     VIC_SPR0_Y + 2 * S_BODY
        lda     places_y + 1
        jsr     @line
        sta     VIC_SPR0_Y + 2 * S_CRATE
        ldy     #0                      ; the ninth bits
        lda     places_x
        jsr     @pixel
        sta     VIC_SPR0_X + 2 * S_HEAD
        sta     VIC_SPR0_X + 2 * S_BODY
        bcc     @crate
        ldy     #S_PLAYER_BITS
@crate:
        lda     places_x + 1
        jsr     @pixel
        sta     VIC_SPR0_X + 2 * S_CRATE
        tya
        bcc     @high
        ora     #S_CRATE_BIT
@high:
        sta     place
        php
        sei                             ; the interrupt moves the pointer
        lda     VIC_SPR_XHI
        and     #<~(S_PLAYER_BITS | S_CRATE_BIT)
        ora     place
        sta     VIC_SPR_XHI
        plp
        rts
@line:
        asl     a
        asl     a
        adc     #SPRITE_Y0              ; C clear
        rts
@pixel:
        clc
        adc     #SPRITE_X0 / UNIT
        asl     a
        asl     a                       ; C: the ninth bit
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
; Draws the three tiles of a move, and the numbers.
; ------------------------------------------------------------------------
draw_move:
        ldx     rear
        jsr     draw_tile
        ldx     front
        jsr     draw_tile
        ldx     beyond
        jsr     draw_tile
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
; A press on the board: pushes the crate there when it is beside the
; player, or walks there.
; ------------------------------------------------------------------------
walk_to:
        lda     row
        sec
        sbc     top_y
        bcc     nothing
        lsr     a
        tax
        lda     column
        sec
        sbc     left_x
        bcc     nothing
        lsr     a
@row:
        dex
        bmi     @tile
        clc
        adc     #STRIDE
        bcc     @row                    ; always
@tile:
        sta     target_cell
        tay
        lda     cells,y
        bmi     nothing ; a wall, or outside
        and     #CRATE
        beq     find_way
        ldx     #WAYS - 1
@beside:
        lda     player
        clc
        adc     deltas,x
        cmp     target_cell
        beq     push_there
        dex
        bpl     @beside
no_way:
        PLAY_EFFECT s_no_way
nothing:
        rts
push_there:
        txa
        jmp     go

; ------------------------------------------------------------------------
; Sets off by the shortest way to target_cell without pushing: goes out
; from there to every tile it can be reached from, nearest first, noting in
; each which way is back. From the player's tile the walk then follows
; those (walk_on).
; ------------------------------------------------------------------------
find_way:
        ldx     #0
        stx     index                   ; the next one to go out from
@tile:
        lda     cells,x
        and     #BLOCKED | CRATE | GOAL
        sta     cells,x
        inx
        bne     @tile
        inx
        stx     count                   ; how many were come to
        ldy     target_cell
        sty     queue
        lda     cells,y
        ora     #COME
        sta     cells,y
@from:
        ldx     index
        cpx     count
        bcs     @done
        inc     index
        lda     queue,x
        sta     place
        ldy     #WAYS - 1
@way:
        lda     place
        clc
        adc     deltas,y
        tax
        lda     cells,x
        and     #BLOCKED | CRATE | COME
        bne     @next
        tya
        eor     #1                      ; back
        asl     a
        asl     a
        .assert WAY = 3 << 2, error
        ora     #COME
        ora     cells,x
        sta     cells,x
        txa
        ldx     count
        sta     queue,x
        inc     count
@next:
        dey
        bpl     @way
        bmi     @from                   ; always

@done:
        ldx     player
        lda     cells,x
        and     #COME
        beq     no_way
        cpx     target_cell
        beq     walk_done               ; it stands there
        sta     walking
start_timer:
        ldy     #1
        ; fall through

; ------------------------------------------------------------------------
; Has the timer's events come every Y frames, or not at all with 0.
; ------------------------------------------------------------------------
set_timer:
        lda     #<table
        ldx     #>table
        jmp     timer_set

; ------------------------------------------------------------------------
; Takes a key or a press, which also ends the walk to an earlier one.
; ------------------------------------------------------------------------
take_event:
        jsr     clear_event
stop_walk:
        ldy     #NO_KEY
        sty     held
        iny
        .assert NO_KEY = $FF, error
        sty     walking
        beq     set_timer               ; always

; ------------------------------------------------------------------------
; The timer: the next step of the walk to a press, or of a key held. A key
; let go in a menu is seen by key_down only.
; ------------------------------------------------------------------------
walk_on:
        lda     walking
        beq     @key
        ldx     player
        lda     cells,x
        and     #WAY
        lsr     a
        lsr     a
        jsr     go
        lda     player
        cmp     target_cell
        beq     stop_walk
        rts
@key:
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
        sty     kind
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
        lda     #%00001000              ; full after five bits
        jsr     get_bits
        sta     column
        eor     #$FF
        sec
        adc     #STRIDE - 2
        sta     left_x
        lda     #%00010000              ; four
        jsr     get_bits
        sta     row
        eor     #$FF
        sec
        adc     #TILE_ROWS - 2 + BOARD_Y + 1
        sta     top_y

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
        eor     kind                    ; as the one before, or not
        sta     kind
@known:
        stx     rear
        tax
        lda     tiles_in,x
        ldx     rear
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
@done:
        rts

; Gets a number from a level's bits: A has a one as many bits from its top
; as are to come (5: bit 3), and 0s. Keeps X.
get_bits:
        sta     look
@bit:
        jsr     get_bit
        rol     look
        bcc     @bit
        lda     look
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
        rts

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
; Draws tile X, if it is not outside the walls.
;
; @return index  the tile
; ------------------------------------------------------------------------
draw_tile:
        stx     index
        cpx     player
        bne     @tile
        lda     face
        clc
        adc     #T_PLAYER
        bne     @look                   ; always
@tile:
        lda     cells,x
        bpl     @free
        ldy     #7                      ; a wall touches a free tile
@around:
        lda     index
        clc
        adc     deltas,y
        tax
        lda     cells,x
        bpl     @wall
        dey
        bpl     @around
        rts
@wall:
        lda     #T_WALL
        bne     @look                   ; always
@free:
        and     #GOAL | CRATE
@look:
        sta     look

        lda     index
        jsr     tile_cell
        jsr     at

        ldx     look
        lda     inks,x
        sta     ink
        txa                             ; its last character
        asl     a
        asl     a
        adc     #SHAPE_FIRST + 3        ; C clear
        ldx     #3
@cell:
        ldy     corners,x
        sta     (screen_ptr),y
        pha
        lda     ink
        sta     (color_ptr),y
        cpx     #2
        bne     @next
        lda     look                    ; on to the upper half: the player's
        cmp     #T_PLAYER               ; head
        bcc     @next
        lda     #COLOR_LIGHTRED
        sta     ink
@next:
        pla
        sec
        sbc     #1
        dex
        bpl     @cell
        rts
