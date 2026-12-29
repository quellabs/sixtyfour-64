; Sokoban: a full-screen application (screen_take) with characters of its
; own. Push every crate onto a goal; a crate can only be pushed, one at a
; time.
;
; The cursor keys, or W, A, S and D, walk and push. The mouse: a press on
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

; Two rows of text, then the board: the highest levels need all the rows
; there are, so none is left free under the menu bar.
TEXT_Y          = 0
STRIDE          = 20            ; the most tiles across
TILE_ROWS       = 11            ; and down
        .assert STRIDE * TILE_ROWS < 256, error, "a tile's place is one byte"
BOARD_Y         = TEXT_Y + 2
        .assert BOARD_Y + 2 * TILE_ROWS = ROWS, error, "the board ends at the last row"

; A tile. One that is not BLOCKED is floor, with a GOAL, a CRATE or both.
GOAL            = %00000001
CRATE           = %00000010
OUTSIDE         = %01000000     ; not wall but nothing at all
BLOCKED         = %10000000

; What a tile looks like, as tile_chars has them.
T_OUTSIDE       = 0
T_FLOOR         = 1
T_WALL          = 2
T_CRATE         = 3
T_HOME          = 4             ; a crate on a goal
T_GOAL          = 5
T_PLAYER        = 6             ; to the right, left, down, up

; The ways to go, in the order of the cursor keys' codes.
RIGHT           = 0
LEFT            = 1
DOWN            = 2
UP              = 3
PUSHED          = %00000100     ; a move to take back: with a crate

; What goes on.
PLAYING         = 0
SOLVED          = 1
PICKING         = 2             ; the list of levels is shown

UNDO_PAGES      = 4             ; moves that can be taken back: 1024
WALK_FRAMES     = 4             ; between steps, walking to a press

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
COLOR_BROWN     = 9
COLOR_LIGHTRED  = 10
COLOR_DARKGREY  = 11
COLOR_LIGHTGREEN = 13
COLOR_LIGHTGREY = 15

; Zero page, within one call only.
screen_ptr      = PROGRAM_ZP
color_ptr       = PROGRAM_ZP + 2
data_ptr        = PROGRAM_ZP + 4

        .segment "TAG"

        APPLICATION 1, init, quit, "SOKOBAN"

        .segment "RODATA"

        .include "sokoban.inc"          ; the shapes
        .include "soklevel.inc"         ; the levels

        .segment "DATA"

window:     FULL_WINDOW window_class
table:      VIEW table_class, 0, 0, COLUMNS, ROWS, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_BROADCAST

; What is kept: a document of this application's, so that a double click
; on it starts the game. One byte for each level, 1 when it is solved.
saved:      .byte DOC_MARK, "SOKOBAN 1", KEY_RETURN
MARK        = 13
        .assert * - saved = MARK, error, "its mark's length"
saved_level: .byte 0            ; the level to go on with
solved:     .res LEVELS
SAVED       = MARK + 1 + LEVELS
        .assert SAVED < 256, error, "its bytes are counted in one"

in_file:    FILE_BLOCK 8, 'S', file_name, found, SAVED, table
out_file:   FILE_BLOCK 8, 'S', file_name, saved, SAVED, table

        .segment "RODATA"

file_name:  .byte "SOKOBAN.DAT", 0

table_class:
        .word   draw_all, handle_event, view_set_state
        .word   view_change_bounds, valid, view_shutdown

; From a tile to the next one each way.
deltas:     .byte 1, <-1, STRIDE, <-STRIDE

; The tiles as a level's data has them (soklevel.inc).
tiles_in:   .byte BLOCKED | OUTSIDE, 0, GOAL, BLOCKED, CRATE, CRATE | GOAL, 0, GOAL

; A free tile's look by its GOAL and CRATE.
looks:      .byte T_FLOOR, T_GOAL, T_CRATE, T_HOME

; Each look's colours: its upper two cells, its lower two.
upper_ink:  .byte COLOR_BLACK, COLOR_DARKGREY, COLOR_GREY, COLOR_ORANGE
            .byte COLOR_GREEN, COLOR_YELLOW
            .res 4, COLOR_LIGHTRED
lower_ink:  .byte COLOR_BLACK, COLOR_DARKGREY, COLOR_GREY, COLOR_ORANGE
            .byte COLOR_GREEN, COLOR_YELLOW
            .res 4, COLOR_LIGHTBLUE

powers_low:  .byte <10000, <1000, <100, <10, <1
powers_high: .byte >10000, >1000, >100, >10, >1
THREE_DIGITS = 2                ; put_number's Y
FOUR_DIGITS = 1
FIVE_DIGITS = 0

; The keys, and what each does; the first five are the words' too.
COMMANDS    = 5
keys:       .byte "urlpnws", "ad"
KEYS        = * - keys
key_low:    .byte <undo, <restart, <pick, <previous, <next
            .byte <go_up, <go_down, <go_left, <go_right
key_high:   .byte >undo, >restart, >pick, >previous, >next
            .byte >go_up, >go_down, >go_left, >go_right

t_words:    .byte "Undo  Restart  Levels  Previous  Next", 0
WORDS_X     = 1
word_from:  .byte 1, 7, 16, 24, 34      ; each word's first column,
word_to:    .byte 5, 14, 22, 32, 38     ; and the one after it
t_counts:   .byte "Level      Moves        Pushes", 0
COUNTS_X    = 1
LEVEL_X     = 7                 ; the numbers'
MOVES_X     = 18
PUSHES_X    = 32
t_solved:   .byte "Solved! Press RETURN for the next level", 0
t_unsaved:  .byte "Solved, but not saved. RETURN: the next", 0
t_pick:     .byte "Choose a level", 0
t_pick_2:   .byte "RETURN plays it, RUN/STOP goes back", 0
t_credit:   .byte "Levels: Microban by David W. Skinner", 0
t_failed:   .byte "What is solved could not be saved.", 0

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
state:      .res 1
state_before: .res 1            ; PICKING: what the list goes back to
level:      .res 1              ; from 0
chosen:     .res 1              ; PICKING: the level pointed out
cells:      .res 256            ; the board
width:      .res 1              ; the level's
height:     .res 1
left_x:     .res 1              ; its first tile's column and row
top_y:      .res 1              ; in the table,
origin:     .res 2              ; and where that is on the screen
player:     .res 1              ; its place in cells
face:       .res 1              ; the way it looks
left:       .res 1              ; crates not on a goal
moves:      .res 2
pushes:     .res 2
undos:      .res 2              ; moves that can be taken back
undo_at:    .res 2              ; where the next one goes in undo_moves
undo_moves: .res 256 * UNDO_PAGES
steps:      .res 1              ; still to go of the walk to a press,
path:       .res 256            ; which way each, the last one first
came:       .res 256            ; the way each tile was first come by
queue:      .res 256            ; the tiles come to
target_cell: .res 1
found:      .res SAVED          ; the file as it is read
disk:       .res 1              ; READING, WRITING or 0
unsaved:    .res 1              ; not 0: to be written, when the disk is free
unread:     .res 1              ; not 0: the file is there but not to be read,
                                ; and so is left alone
failed:     .res 1              ; not 0: it could not be written
quitting:   .res 1              ; not 0: to end when it is
way:        .res 1              ; go's
front:      .res 1
beyond:     .res 1
column:     .res 1
row:        .res 1
bits:       .res 1              ; load_level's
number:     .res 2              ; put_number's
power:      .res 1
place:      .res 1
begun:      .res 1
ink:        .res 1
count:      .res 1              ; scratch
index:      .res 1

        .segment "CODE"

; Shows a text at a place in the table.
.macro PRINT text, xx, yy, color
        lda     #color
        sta     ink
        lda     #<(TABLE + (yy) * COLUMNS + (xx))
        ldx     #>(TABLE + (yy) * COLUMNS + (xx))
        jsr     at
        lda     #<(text)
        ldx     #>(text)
        jsr     print
.endmacro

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
        bcs     quit

        jsr     sound_find
        jsr     make_shapes
        lda     #COLOR_BLACK
        sta     VIC_PAPER
        sta     VIC_BORDER
        jsr     load_level              ; 0

        lda     SYSTEM_DRIVE
        sta     in_file + RQ_DEVICE
        sta     out_file + RQ_DEVICE
        lda     #READING
        sta     disk
        lda     #<in_file
        ldx     #>in_file
        jmp     read_file

; ------------------------------------------------------------------------
; Makes the game's characters.
; ------------------------------------------------------------------------
make_shapes:
        ldx     #8 * SHAPES
        .assert 8 * SHAPES < 256, error
@shape:
        lda     shapes - 1,x
        sta     CHARSET + 8 * SHAPE_FIRST - 1,x
        dex
        bne     @shape
        ; fall through

; ------------------------------------------------------------------------
; Ends it: the system does all there is to do.
; ------------------------------------------------------------------------
quit:
        rts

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
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        bne     @input
        lda     event + EVENT_COMMAND
        cmp     #CM_TIMER
        beq     @timer
        cmp     #CM_IO_DONE
        bne     @done
        jmp     told
@timer:
        jmp     walk_on
@done:
        rts

@input:
        cmp     #EV_KEY_DOWN
        beq     key
        ; fall through

; ------------------------------------------------------------------------
; A press: on a level in the list, a word, or a tile.
; ------------------------------------------------------------------------
press:
        ldx     event + EVENT_COLUMN
        stx     column
        ldx     event + EVENT_ROW
        dex                             ; under the menu bar
        stx     row
        jsr     clear_event
        jsr     stop_walk
        lda     state
        beq     @playing
        cmp     #PICKING
        beq     @picking
        jmp     next                    ; SOLVED

@playing:
        lda     row
        cmp     #BOARD_Y
        bcs     @board
        cmp     #TEXT_Y + 1
        bne     no_key
        lda     column
        ldx     #COMMANDS - 1
@word:
        cmp     word_to,x
        bcs     no_key                  ; past it, and not on the one after
        cmp     word_from,x
        bcs     do_command
        dex
        bpl     @word
        rts
@board:
        jmp     walk_to

@picking:
        lda     row
        sec
        sbc     #PICK_Y
        cmp     #(LEVELS + PICK_ACROSS - 1) / PICK_ACROSS
        bcs     no_key
        sta     count                   ; the level: 10 a row
        asl     a
        asl     a
        adc     count                   ; C clear
        asl     a
        sta     count
        lda     column
        lsr     a
        lsr     a
        .assert PICK_ACROSS = 10 && PICK_W = 4, error
        clc
        adc     count
        cmp     #LEVELS
        bcs     no_key
        jmp     new_level

; ------------------------------------------------------------------------
; A key.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     no_key
        lda     event + EVENT_CODE
        pha
        jsr     clear_event
        jsr     stop_walk
        pla
        ldx     state
        cpx     #PICKING
        beq     pick_key
        cpx     #SOLVED
        bne     @playing
        cmp     #KEY_RETURN
        beq     next
        cmp     #' '
        beq     next
@playing:
        ldx     #0                      ; undo's
        cmp     #KEY_DELETE
        beq     do_command
        cmp     #KEY_RIGHT
        bcc     @letter
        cmp     #KEY_UP + 1
        bcs     no_key
        sbc     #KEY_RIGHT - 1          ; C clear
        jmp     go
@letter:
        ora     #$20                    ; in small letters
        ldx     #KEYS - 1
@key:
        cmp     keys,x
        beq     do_command
        dex
        bpl     @key
no_key:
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
        jmp     go

; ------------------------------------------------------------------------
; To the next level, from the last one to the list; to the previous one; the
; same again.
; ------------------------------------------------------------------------
next:
        ldx     level
        inx
        cpx     #LEVELS
        bcs     pick
        txa
        bcc     new_level               ; always
previous:
        ldx     level
        beq     no_key
        dex
        txa
        jmp     new_level
restart:
        lda     level
new_level:
        sta     level
        jsr     load_level
        jmp     draw_all

; ------------------------------------------------------------------------
; Shows the list of levels, this one pointed out.
; ------------------------------------------------------------------------
pick:
        lda     state
        sta     state_before
        lda     #PICKING
        sta     state
        lda     level
        sta     chosen
        jmp     draw_all

; ------------------------------------------------------------------------
; A key in the list of levels: the cursor keys point out another, RETURN
; plays it, RUN/STOP or L goes back.
;
; @param A  its code
; ------------------------------------------------------------------------
pick_key:
        ldx     chosen
        cmp     #KEY_RETURN
        beq     @play
        cmp     #' '
        beq     @play
        cmp     #KEY_STOP
        beq     @back
        ldy     #3
@way:
        cmp     @codes,y
        beq     @move
        dey
        bpl     @way
        ora     #$20
        cmp     #'l'
        bne     no_key
@back:
        lda     state_before
        sta     state
        jmp     draw_all
@play:
        txa
        jmp     new_level

@move:
        txa
        clc
        adc     @moves,y
        cmp     #LEVELS                 ; (below 0 is far above it)
        bcs     @none
        ldx     chosen
        sta     chosen
        jsr     draw_choice             ; the one before
        ldx     chosen
        jmp     draw_choice
@none:
        rts

@codes: .byte   KEY_RIGHT, KEY_LEFT, KEY_DOWN, KEY_UP
@moves: .byte   1, <-1, PICK_ACROSS, <-PICK_ACROSS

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
        tax
        lda     player
        clc
        adc     deltas,x
        sta     front
        tay
        clc
        adc     deltas,x
        sta     beyond
        lda     cells,y
        bmi     @turn
        and     #CRATE
        beq     @walk

        ldx     beyond
        lda     cells,x
        bmi     @turn
        and     #CRATE
        beq     @push
@turn:
        ldx     player
        jmp     draw_tile
@over:
        rts

@push:
        jsr     push_crate              ; from front to beyond
        inc     pushes
        bne     @pushed
        inc     pushes + 1
@pushed:
        lda     way
        ora     #PUSHED
        sta     way
@walk:
        lda     way
        jsr     note_move
        inc     moves
        bne     @moved
        inc     moves + 1
@moved:
        ldx     player
        lda     front
        sta     player
        jsr     draw_tile
        ldx     player
        jsr     draw_tile
        jsr     draw_counts

        lda     way
        and     #PUSHED
        bne     @crate
        PLAY_EFFECT s_step
        rts
@crate:
        lda     left
        beq     @solved
        ldx     beyond
        lda     cells,x
        and     #GOAL
        beq     @floor
        PLAY_EFFECT s_home
        rts
@floor:
        PLAY_EFFECT s_push
        rts

        ; All are home: noted, and written to the file with the level to go
        ; on with.
@solved:
        lda     #SOLVED
        sta     state
        ldx     level
        sta     solved,x                ; 1
        .assert SOLVED = 1, error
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
; Moves the crate at front to beyond, keeps count of those not on a goal,
; and draws beyond.
; ------------------------------------------------------------------------
push_crate:
        ldx     front
        lda     cells,x
        and     #<~CRATE
        sta     cells,x
        and     #GOAL
        beq     @from
        inc     left
@from:
        ldx     beyond
        lda     cells,x
        ora     #CRATE
        sta     cells,x
        and     #GOAL
        beq     @to
        dec     left
@to:
        jmp     draw_tile

; ------------------------------------------------------------------------
; Notes a move, to be taken back; the oldest is forgotten when there is no
; room.
;
; @param A  the way, with PUSHED if a crate went along
; ------------------------------------------------------------------------
note_move:
        jsr     undo_place
        sta     (data_ptr),y
        inc     undo_at
        bne     @counted
        ldx     undo_at + 1
        inx
        txa
        and     #UNDO_PAGES - 1
        sta     undo_at + 1
@counted:
        lda     undos + 1
        cmp     #UNDO_PAGES
        bcs     @done                   ; all in use
        inc     undos
        bne     @done
        inc     undos + 1
@done:
        rts

; Points data_ptr, with Y 0, at undo_at's place in undo_moves. Keeps A.
undo_place:
        pha
        clc
        lda     undo_at
        adc     #<undo_moves
        sta     data_ptr
        lda     undo_at + 1
        adc     #>undo_moves
        sta     data_ptr + 1
        ldy     #0
        pla
        rts

; ------------------------------------------------------------------------
; Takes the last move back.
; ------------------------------------------------------------------------
undo:
        lda     state
        bne     @done                   ; SOLVED
        lda     undos
        ora     undos + 1
        beq     @done
        ldx     #undos - moves
        jsr     count_down
        lda     undo_at
        bne     @at
        ldx     undo_at + 1
        dex
        txa
        and     #UNDO_PAGES - 1
        sta     undo_at + 1
@at:
        dec     undo_at
        jsr     undo_place
        lda     (data_ptr),y
        sta     way
        and     #<~PUSHED
        sta     face
        tax

        ; The crate, from in front of the player to where it stands, which
        ; then steps back.
        lda     player
        sta     beyond
        clc
        adc     deltas,x
        sta     front
        lda     player
        sec
        sbc     deltas,x
        sta     player
        lda     way
        and     #PUSHED
        beq     @walked
        jsr     push_crate
        ldx     front
        jsr     draw_tile
        ldx     #pushes - moves
        jsr     count_down
@walked:
        ldx     beyond
        jsr     draw_tile
        ldx     player
        jsr     draw_tile
        ldx     #0
        jsr     count_down
        jmp     draw_counts
@done:
        rts

; Takes one from a counter, X from moves on.
count_down:
        lda     moves,x
        bne     @low
        dec     moves + 1,x
@low:
        dec     moves,x
        rts

; ------------------------------------------------------------------------
; A press on the board: pushes the crate there when it is beside the
; player, or walks there.
; ------------------------------------------------------------------------
walk_to:
        lda     row
        sec
        sbc     top_y
        bcc     @nothing
        lsr     a
        cmp     height
        bcs     @nothing
        tax
        lda     column
        sec
        sbc     left_x
        bcc     @nothing
        lsr     a
        cmp     width
        bcs     @nothing
@row:
        dex
        bmi     @tile
        adc     #STRIDE                 ; C clear, and stays so
        bcc     @row                    ; always
@tile:
        sta     target_cell
        tay
        lda     cells,y
        bmi     @nothing                ; a wall, or outside
        and     #CRATE
        beq     @floor
        ldx     #3
@beside:
        lda     player
        clc
        adc     deltas,x
        cmp     target_cell
        beq     @push
        dex
        bpl     @beside
@no_way:
        PLAY_EFFECT s_no_way
@nothing:
        rts
@push:
        txa
        jmp     go
@floor:
        jsr     find_way
        bcs     @no_way
        lda     steps
        beq     @nothing                ; it stands there
        ldy     #WALK_FRAMES
        ; fall through

; ------------------------------------------------------------------------
; Has the timer's events come every Y frames, or not at all with 0.
; ------------------------------------------------------------------------
set_timer:
        lda     #<table
        ldx     #>table
        jmp     timer_set

; ------------------------------------------------------------------------
; Ends the walk to a press.
; ------------------------------------------------------------------------
stop_walk:
        lda     steps
        beq     @done
        ldy     #0
        sty     steps
        beq     set_timer               ; always
@done:
        rts

; ------------------------------------------------------------------------
; The timer: the next step of the walk.
; ------------------------------------------------------------------------
walk_on:
        ldx     steps
        beq     @done                   ; stopped with this one on its way
        dex
        lda     path,x
        pha
        txa
        beq     @last
        stx     steps
        pla
        jmp     go
@last:
        jsr     stop_walk
        pla
        jmp     go
@done:
        rts

; ------------------------------------------------------------------------
; Finds the shortest way to target_cell without pushing: goes out from the
; player to every tile it can come to, nearest first, noting which way
; each was come by, then back along those from the target.
;
; @return path, steps  the way
; @return C  set when there is none
; ------------------------------------------------------------------------
find_way:
        ldx     #0
        lda     #$FF
@tile:
        sta     came,x
        inx
        bne     @tile
        stx     index                   ; the next one to go out from
        ldx     player
        stx     queue
        lda     #1
        sta     count                   ; how many were come to
        sta     came,x                  ; (any way: it is not gone back past)
@from:
        ldx     index
        cpx     count
        bcs     @done                   ; none left: no way
        inc     index
        lda     queue,x
        cmp     target_cell
        beq     @found
        sta     place
        ldy     #3
@way:
        lda     place
        clc
        adc     deltas,y
        tax
        lda     came,x
        bpl     @next
        lda     cells,x
        and     #BLOCKED | CRATE
        bne     @next
        tya
        sta     came,x
        txa
        ldx     count
        sta     queue,x
        inc     count
@next:
        dey
        bpl     @way
        bmi     @from                   ; always

@found:
        ldy     #0
@back:
        cmp     player
        beq     @there
        tax
        lda     came,x
        sta     path,y
        iny
        stx     place
        tax
        lda     place
        sec
        sbc     deltas,x
        jmp     @back
@there:
        sty     steps
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Makes the board of level, from its data.
; ------------------------------------------------------------------------
load_level:
        lda     #<levels
        sta     data_ptr
        lda     #>levels
        sta     data_ptr + 1
        ldx     level
        beq     @found
@skip:
        ldy     #2
        lda     (data_ptr),y            ; its bytes, and the three before them
        sec
        adc     #2
        adc     data_ptr                ; C clear
        sta     data_ptr
        bcc     @page
        inc     data_ptr + 1
@page:
        dex
        bne     @skip
@found:
        lda     #0
        sta     state
        sta     steps
        sta     left
        ldx     #undo_moves - moves - 1 ; the counters and undo_at
@clear:
        sta     moves,x
        dex
        bpl     @clear
        lda     #DOWN
        sta     face
        ldx     #0
        lda     #BLOCKED | OUTSIDE
@outside:
        sta     cells,x
        inx
        bne     @outside

        ; In the middle: a tile is two cells, so half the tiles left over.
        ldy     #0
        lda     (data_ptr),y
        sta     width
        lda     #STRIDE
        sec
        sbc     width
        sta     left_x
        iny
        lda     (data_ptr),y
        sta     height
        sta     count
        lda     #TILE_ROWS + BOARD_Y
        sec
        sbc     height
        sta     top_y
        tax
        lda     #<TABLE
        clc
        adc     left_x                  ; C stays clear
        sta     origin
        lda     #>TABLE
        sta     origin + 1
@down:
        lda     origin
        clc
        adc     #COLUMNS
        sta     origin
        bcc     @line
        inc     origin + 1
@line:
        dex
        bne     @down

        ; The tiles: X where each goes, Y the byte that is next.
        ldy     #3
        lda     #%10000000              ; no bits yet, only the mark that ends
        sta     bits                    ; them
        lda     #0
@row:
        sta     index
        tax
        lda     width
        sta     column
@tile:
        lda     #%00100000              ; full after three bits
        sta     place
@bit:
        asl     bits
        bne     @got
        lda     (data_ptr),y            ; C set, the mark, goes in behind
        iny
        rol     a
        sta     bits
@got:
        rol     place
        bcc     @bit
        sty     row
        ldy     place
        lda     tiles_in,y
        sta     cells,x
        cmp     #CRATE
        bne     @home
        inc     left
@home:
        cpy     #IN_PLAYER
        bcc     @free
        stx     player
@free:
        ldy     row
        inx
        dec     column
        bne     @tile
        lda     index
        clc
        adc     #STRIDE
        dec     count
        bne     @row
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
        lda     #<out_file
        ldx     #>out_file
        jmp     write_file
@not:
        sta     failed
@later:
        rts

; ------------------------------------------------------------------------
; The kernel is done with the file (CM_IO_DONE).
; ------------------------------------------------------------------------
told:
        lda     disk
        ldx     #0
        stx     disk
        cmp     #READING
        beq     @read
        lda     out_file + RQ_ERROR
        sta     failed
        beq     @more
        jsr     show_failed
@more:
        lda     unsaved
        beq     @saved
        jmp     save                    ; another solved meanwhile
@saved:
        lda     quitting
        beq     @done
        ldy     owner
        jmp     app_quit
@done:
        rts

@read:
        lda     in_file + RQ_ERROR
        beq     @is_read
        cmp     #IO_NO_FILE
        beq     @more                   ; the first time
        inc     unread
        lda     unsaved
        beq     @done
        jsr     save                    ; which only says so
        jmp     show_failed
@is_read:
        lda     in_file + RQ_ACTUAL
        cmp     #SAVED
        bne     @more                   ; not a whole one: as if it were not
        ldx     #MARK - 1               ; there
@mark:
        lda     found,x
        cmp     saved,x
        bne     @more
        dex
        bpl     @mark
        ldx     #LEVELS
@level:
        lda     found + MARK,x          ; (the level to go on with is first)
        beq     @not
        lda     #1
        sta     solved - 1,x
@not:
        dex
        bne     @level

        ; On with the level it says, when none is begun or chosen yet.
        lda     state
        cmp     #PICKING
        beq     @list
        lda     moves
        ora     moves + 1
        ora     level
        ora     state
        bne     @more
        lda     found + MARK
        cmp     #LEVELS
        bcs     @more
        sta     saved_level
        jsr     new_level
        jmp     @more
@list:
        jsr     draw_all
        jmp     @more

; ------------------------------------------------------------------------
; Shows that the file could not be written, where that is said.
; ------------------------------------------------------------------------
show_failed:
        lda     state
        beq     @done                   ; the list says it later
        jmp     draw_all
@done:
        rts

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

        PRINT   t_counts, COUNTS_X, TEXT_Y, COLOR_LIGHTGREY
        lda     #COLOR_WHITE
        sta     ink
        lda     #<(TABLE + TEXT_Y * COLUMNS + LEVEL_X)
        ldx     #>(TABLE + TEXT_Y * COLUMNS + LEVEL_X)
        jsr     at
        ldy     level
        iny
        tya
        ldx     #0
        ldy     #THREE_DIGITS
        jsr     put_number
        jsr     draw_counts
        jsr     draw_words

        lda     height                  ; the tiles
        sta     count
        lda     #0
@row:
        sta     row
        tax
        lda     width
        sta     column
@tile:
        stx     index
        jsr     draw_tile
        ldx     index
        inx
        dec     column
        bne     @tile
        lda     row
        clc
        adc     #STRIDE
        dec     count
        bne     @row
        rts

; ------------------------------------------------------------------------
; Shows the list of levels.
; ------------------------------------------------------------------------
draw_list:
        PRINT   t_pick, 1, TEXT_Y, COLOR_WHITE
        PRINT   t_pick_2, 1, TEXT_Y + 1, COLOR_LIGHTGREY
        PRINT   t_credit, 1, 19, COLOR_LIGHTBLUE
        lda     failed
        beq     @levels
        PRINT   t_failed, 1, 21, COLOR_LIGHTRED
@levels:
        ldx     #LEVELS - 1
@level:
        jsr     draw_choice             ; (which keeps X in index)
        ldx     index
        dex
        cpx     #$FF
        bne     @level
        rts

; ------------------------------------------------------------------------
; Shows level X in the list: green when it is solved, white with a mark
; when it is the one pointed out.
; ------------------------------------------------------------------------
draw_choice:
        stx     number
        stx     index
        ldy     #COLOR_GREY
        lda     solved,x
        beq     @color
        ldy     #COLOR_GREEN
@color:
        cpx     chosen
        bne     @plain
        ldy     #COLOR_WHITE
@plain:
        sty     ink
        lda     #<(TABLE + PICK_Y * COLUMNS)
        sta     screen_ptr
        lda     #>(TABLE + PICK_Y * COLUMNS)
        sta     screen_ptr + 1
        txa
@row:
        cmp     #PICK_ACROSS
        bcc     @across
        sbc     #PICK_ACROSS            ; C set
        tax
        lda     screen_ptr
        clc
        adc     #COLUMNS
        sta     screen_ptr
        txa
        bcc     @row
        inc     screen_ptr + 1
        bcs     @row                    ; always
@across:
        asl     a
        asl     a
        .assert PICK_W = 4, error
        adc     screen_ptr              ; C clear
        ldx     screen_ptr + 1
        bcc     @page
        inx
@page:
        jsr     at
        ldx     number
        inx
        txa
        ldx     #0
        ldy     #FOUR_DIGITS            ; the first is always a space
        jsr     put_number
        ldx     index
        cpx     chosen
        bne     @done
        ldy     #PICK_W - 1             ; the mark right before the number
@mark:
        dey
        lda     (screen_ptr),y
        cmp     #' '
        bne     @mark
        lda     #'>'
        sta     (screen_ptr),y
@done:
        rts

; ------------------------------------------------------------------------
; Shows the moves and the pushes.
; ------------------------------------------------------------------------
draw_counts:
        lda     #COLOR_WHITE
        sta     ink
        lda     #<(TABLE + TEXT_Y * COLUMNS + MOVES_X)
        ldx     #>(TABLE + TEXT_Y * COLUMNS + MOVES_X)
        jsr     at
        lda     moves
        ldx     moves + 1
        ldy     #FIVE_DIGITS
        jsr     put_number
        lda     #<(TABLE + TEXT_Y * COLUMNS + PUSHES_X)
        ldx     #>(TABLE + TEXT_Y * COLUMNS + PUSHES_X)
        jsr     at
        lda     pushes
        ldx     pushes + 1
        ldy     #FIVE_DIGITS
        jmp     put_number

; ------------------------------------------------------------------------
; Shows the words to press; once it is solved, that, in their place.
; ------------------------------------------------------------------------
draw_words:
        lda     state
        bne     @solved
        PRINT   t_words, WORDS_X, TEXT_Y + 1, COLOR_LIGHTBLUE
        rts
@solved:
        lda     failed
        bne     @unsaved
        PRINT   t_solved, 0, TEXT_Y + 1, COLOR_LIGHTGREEN
        rts
@unsaved:
        PRINT   t_unsaved, 0, TEXT_Y + 1, COLOR_LIGHTRED
        rts

; ------------------------------------------------------------------------
; Points screen_ptr at A/X on the screen, and color_ptr at its colour.
; ------------------------------------------------------------------------
at:
        sta     screen_ptr
        sta     color_ptr
        stx     screen_ptr + 1
        txa
        clc
        adc     #>TO_COLOR
        sta     color_ptr + 1
        rts

; ------------------------------------------------------------------------
; Shows the text at A/X, ended by a 0, in ink, from screen_ptr on.
; ------------------------------------------------------------------------
print:
        sta     data_ptr
        stx     data_ptr + 1
        ldy     #0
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
; Shows the number A/X in ink from screen_ptr on, spaces before it.
;
; @param Y  THREE_DIGITS, FOUR_DIGITS or FIVE_DIGITS
; ------------------------------------------------------------------------
put_number:
        sta     number
        stx     number + 1
        sty     power
        lda     #0
        sta     place
        sta     begun
@digit:
        ldy     power
        ldx     #0
@more:
        lda     number
        sec
        sbc     powers_low,y
        pha
        lda     number + 1
        sbc     powers_high,y
        bcc     @less
        sta     number + 1
        pla
        sta     number
        inx
        bne     @more                   ; always
@less:
        pla
        cpy     #4                      ; the last one shows as 0 too
        beq     @show
        txa
        ora     begun
        bne     @show
        lda     #' '
        bne     @put                    ; always
@show:
        inc     begun
        txa
        ora     #'0'
@put:
        ldy     place
        sta     (screen_ptr),y
        lda     ink
        sta     (color_ptr),y
        inc     place
        inc     power
        lda     power
        cmp     #5
        bne     @digit
        rts

; ------------------------------------------------------------------------
; Draws tile X.
; ------------------------------------------------------------------------
draw_tile:
        cpx     player
        bne     @tile
        lda     face
        clc
        adc     #T_PLAYER
        bne     @look                   ; always
@tile:
        lda     cells,x
        bmi     @blocked
        tay
        lda     looks,y
        bne     @look                   ; always
@blocked:
        ldy     #T_WALL
        and     #OUTSIDE
        beq     @is_wall
        ldy     #T_OUTSIDE
@is_wall:
        tya
@look:
        pha

        ; Its row and column, from its place: each row is 80 cells on.
        lda     origin
        sta     screen_ptr
        lda     origin + 1
        sta     screen_ptr + 1
        txa
@row:
        cmp     #STRIDE
        bcc     @column
        sbc     #STRIDE                 ; C set
        tax
        lda     screen_ptr
        clc
        adc     #2 * COLUMNS
        sta     screen_ptr
        txa
        bcc     @row
        inc     screen_ptr + 1
        bcs     @row                    ; always
@column:
        asl     a
        adc     screen_ptr              ; C clear
        ldx     screen_ptr + 1
        bcc     @page
        inx
@page:
        jsr     at
        pla
        tax
        ldy     #0
        lda     upper_ink,x
        sta     (color_ptr),y
        iny
        sta     (color_ptr),y
        ldy     #COLUMNS
        lda     lower_ink,x
        sta     (color_ptr),y
        iny
        sta     (color_ptr),y
        txa
        asl     a
        asl     a
        tax
        lda     tile_chars + 3,x
        sta     (screen_ptr),y
        dey
        lda     tile_chars + 2,x
        sta     (screen_ptr),y
        ldy     #1
        lda     tile_chars + 1,x
        sta     (screen_ptr),y
        dey
        lda     tile_chars,x
        sta     (screen_ptr),y
        rts
