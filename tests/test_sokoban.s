; Unit test of Sokoban (apps/sokoban.s, assembled in whole), run under
; sim65, with stand-ins for the desktop's and the kernel's routines. The
; characters clear of the menu bar's and the texts'; every level read
; right: closed, one player, as many crates as goals, all of them together
; as the drawings have them, drawn within its rows; steps, pushes and what
; cannot be pushed; a level solved, and all of it taken back; more moves
; than can be taken back; the walls' shadows
; and torches; the flames, the eyes and the legs; a step's slide, each frame of it; a key held, its
; repeats, let go; the words; presses on the board do nothing; the list; the
; file read, written, refused; quitting while it is
; written; nothing written past the program.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/sokoban.s"
        .include "sounds.inc"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "BSS"

t_guard:    .res 16             ; right after the program's
t_check:    .res 1
t_frames:   .res 1              ; the timer's
t_reads:    .res 1
t_writes:   .res 1
t_quits:    .res 1
t_crates:   .res 1
t_goals:    .res 1
t_home:     .res 1
t_at:       .res 1
t_kept_cells: .res 256
t_is_down:  .res 1              ; key_down's answer
t_waits:    .res 1              ; slide's frames: how many,
t_on:       .res 1              ; and at each one the sprites on,
t_high:     .res 1
t_want_x:   .res 4
t_want_y:   .res 4
t_leg:      .res 2              ; the feet, at first and at last
t_crate_y:  .res 1              ; and the crate's, at the last
t_x:        .res 4              ; and the player's place, of the last slide
t_y:        .res 4
shape_copy: .res 32             ; the player's shape downwards, before the
                                ; moves are noted over it
t_sum:      .res 2              ; the levels'

        .segment "CODE"

.macro EXPECT address, value
        inc     t_check
        lda     address
        cmp     #value
        beq     :+
        jmp     t_fail
:
.endmacro

.macro STAND_IN entry, routine
        lda     #$4C
        sta     entry
        lda     #<(routine)
        sta     entry + 1
        lda     #>(routine)
        sta     entry + 2
.endmacro

.macro SEND type, b1, b2, b3
        lda     #type
        sta     event
        lda     #b1
        sta     event + 1
        lda     #b2
        sta     event + 2
        lda     #b3
        sta     event + 3
        jsr     handle_event
.endmacro
; A key down and up again: its number any but NO_KEY.
.macro KEY code
        SEND    EV_KEY_DOWN, code, 0, 7
        SEND    EV_KEY_UP, code, 0, 7
.endmacro
.macro HOLD code, key
        SEND    EV_KEY_DOWN, code, 0, key
.endmacro
.macro TICK frames
        SEND    EV_BROADCAST, CM_TIMER, frames, 0
.endmacro
; A press on a cell of the table.
.macro PRESS xx, yy
        SEND    EV_MOUSE_DOWN, xx, (yy) + 1, BUTTON_LEFT
.endmacro
S_PLAYER_BITS = %11110
.macro TELL
        SEND    EV_BROADCAST, CM_IO_DONE, 0, 0
.endmacro
.macro KEYS_OF text
        lda     #<(text)
        ldx     #>(text)
        jsr     t_type
.endmacro

_main:
        lda     #0
        sta     t_check
        ldx     #15
        lda     #$A5
@guard:
        sta     t_guard,x
        dex
        bpl     @guard
        STAND_IN clear_event, t_clear
        STAND_IN frame_wait, t_wait
        STAND_IN key_down, t_down
        STAND_IN sprite_take, t_take
        STAND_IN mul8, t_mul8
        STAND_IN timer_set, t_timer
        STAND_IN read_file, t_read
        STAND_IN write_file, t_write
        STAND_IN app_quit, t_quit
        HEAR_SOUNDS

        ; The characters: the menu bar's 20 and the texts' are not touched.
        ldx     #0
        lda     #$42
@set:
        .repeat 8, n
        sta     CHARSET + n * $100,x
        .endrepeat
        inx
        bne     @set
        lda     #1                      ; the pointer's sprite alone
        sta     VIC_SPR_ENABLE
        jsr     make_shapes
        ldx     #15
@copy:
        lda     shapes + 5 * 32 + 16 * DOWN,x
        sta     shape_copy,x
        lda     shapes + 7 * 32 + 16 * DOWN,x
        sta     shape_copy + 16,x
        dex
        bpl     @copy
        stx     t_is_down
        ldx     #KEPT - 1
@kept:
        inc     t_check
        lda     t_kept,x
        jsr     t_same_shape
        dex
        bpl     @kept
        inc     t_check
        lda     #126                    ; all of ASCII, for the texts
@ascii:
        jsr     t_same_shape
        sec
        sbc     #1
        cmp     #31
        bne     @ascii

        ; Every level.
        lda     #0
        sta     level
        sta     t_sum
        sta     t_sum + 1
@level:
        jsr     load_level
        jsr     t_level
        jsr     t_drawn
        inc     level
        lda     level
        cmp     #LEVELS
        bne     @level
        EXPECT  t_sum, <LEVELS_SUM
        EXPECT  t_sum + 1, >LEVELS_SUM

        ; The first: solved with the keys.
        lda     #0
        jsr     new_level
        EXPECT  left, 1
        EXPECT  state, PLAYING
        ldx     #0
@keep:
        lda     cells,x
        sta     t_kept_cells,x
        inx
        bne     @keep
        QUIET
        KEY     KEY_DOWN
        SOUNDS  s_step
        EXPECT  moves, 1
        EXPECT  pushes, 0
        KEY     KEY_LEFT
        KEY     KEY_LEFT                ; against the wall: a turn
        EXPECT  moves, 2
        EXPECT  face, LEFT
        KEYS_OF t_rest
        EXPECT  state, PLAYING
        EXPECT  moves, 32
        QUIET
        KEY     'w'
        SOUNDS  s_solved
        EXPECT  state, SOLVED
        EXPECT  left, 0
        EXPECT  moves, 33
        EXPECT  pushes, 8
        EXPECT  solved, 1
        EXPECT  saved_level, 1
        EXPECT  t_writes, 1
        EXPECT  disk, WRITING
        EXPECT  TABLE + COLUMNS, 'S'
        KEY     'u'                     ; too late
        EXPECT  moves, 33

        ; Not to be quit until it is written.
        lda     #CM_QUIT
        jsr     valid
        lda     #0
        rol     a
        sta     t_at
        EXPECT  t_at, 1
        EXPECT  t_quits, 0
        TELL
        EXPECT  t_quits, 1
        EXPECT  disk, 0
        lda     #0
        sta     quitting
        lda     #CM_QUIT
        jsr     valid
        lda     #0
        rol     a
        sta     t_at
        EXPECT  t_at, 0

        ; All of it taken back, as if it were not solved: as it began.
        lda     #PLAYING
        sta     state
        ldx     #33
@back:
        txa
        pha
        KEY     'U'
        pla
        tax
        dex
        bne     @back
        EXPECT  moves, 0
        EXPECT  pushes, 0
        EXPECT  left, 1
        jsr     t_compare
        KEY     KEY_DELETE              ; no more
        EXPECT  moves, 0
        EXPECT  moves + 1, 0

        ; More than can be taken back: 1040 steps, 1024 back.
        ldx     #0
        stx     t_at
        lda     #4
        sta     t_crates
@far:
        KEY     's'
        KEY     'w'
        dec     t_at
        bne     @far
        dec     t_crates
        bne     @far
        EXPECT  moves + 1, 8            ; 2048
        EXPECT  undos + 1, UNDO_PAGES
        lda     #0
        sta     t_at
        lda     #5
        sta     t_crates
@near:
        KEY     KEY_DELETE
        dec     t_at
        bne     @near
        dec     t_crates
        bne     @near
        EXPECT  moves + 1, 4            ; 1024 left
        EXPECT  moves, 0
        EXPECT  undos + 1, 0
        jsr     t_compare

        ; A crate against a wall stays.
        KEY     'r'
        EXPECT  moves + 1, 0
        KEYS_OF t_corner                ; the crate at (1, 3) up, off its
        EXPECT  pushes, 1               ; goal
        EXPECT  left, 2
        KEY     'w'
        EXPECT  moves, 4
        EXPECT  pushes, 2
        KEY     'w'                     ; against the wall no further
        EXPECT  pushes, 2
        EXPECT  moves, 4

        ; A step's slide: in level 1 from (2, 3) down to (2, 4).
        KEY     'r'
        lda     #0
        sta     t_waits
        lda     #$01                    ; the pointer's bits stay
        sta     VIC_SPR_ENABLE
        sta     VIC_SPR_XHI
        KEY     's'
        EXPECT  t_waits, SLIDE_FRAMES
        EXPECT  VIC_SPR_ENABLE, 1 | S_BITS
        EXPECT  VIC_SPR_XHI, 1
        EXPECT  t_on, 1 | S_BITS
        lda     t_crate_y               ; that one off the screen
        jsr     t_hidden
        lda     VIC_SPR0_Y + 2 * S_CRATE
        jsr     t_hidden
        EXPECT  t_x, 24 + 8 * (14 + 4)          ; at each frame's start
        EXPECT  t_y, 50 + 8 * (7 + 6)
        EXPECT  t_y + 1, 50 + 8 * (7 + 6) + 4
        EXPECT  t_y + 3, 50 + 8 * (7 + 6) + 12
        EXPECT  VIC_SPR0_Y + 2, 50 + 8 * (7 + 8)
        EXPECT  VIC_SPR0_Y + 8, 50 + 8 * (7 + 8)
        ldx     #15                     ; the shape: row X of 16, its left
@shape:                                 ; half and its right one
        txa
        and     #7
        sta     t_at
        txa
        and     #8
        asl     a
        ora     t_at
        tay
        lda     shape_copy,y
        sta     t_crates
        lda     shape_copy + 8,y
        sta     t_goals
        txa
        and     #%1100
        lsr     a
        tay
        lda     t_layers,y
        sta     r0
        lda     t_layers + 1,y
        sta     r0 + 1
        stx     t_at
        txa
        asl     a
        adc     t_at
        tay
        lda     (r0),y
        cmp     t_crates
        bne     @differs
        iny
        lda     (r0),y
        cmp     t_goals
        beq     @same
@differs:
        jmp     t_fail
@same:
        dex
        bpl     @shape

        ; His legs half-way: the third frame's and the last one's are not
        ; as the first's, and at the end he stands again.
        lda     t_leg
        cmp     t_leg + 1
        bne     @walked
        jmp     t_fail
@walked:
        lda     TROUSERS_SHAPE + 3 * 15
        eor     TROUSERS_SHAPE + 3 * 15 + 1
        cmp     t_leg
        beq     @stands
        jmp     t_fail
@stands:

        ; The flames: another shape after FLAME_FRAMES, the first again after
        ; four; nothing in the list. The eyes shut once in BLINK.
        lda     #FLAME_FRAMES
        sta     flame_wait
        lda     #BLINK - 1
        sta     flame
        TICK    FLAME_FRAMES - 1
        EXPECT  flame, BLINK - 1
        EXPECT  EYES, $0D
        TICK    1
        EXPECT  flame, BLINK
        EXPECT  EYES, $0F
        EXPECT  EYES + 1, $F0
        EXPECT  TORCH_SHAPE, %00000100
        TICK    200                             ; late: one all the same
        EXPECT  flame, BLINK + 1
        EXPECT  EYES, $0D
        EXPECT  EYES + 1, $B0
        EXPECT  TORCH_SHAPE, 0
        lda     #PICKING
        sta     state
        TICK    200
        EXPECT  flame, BLINK + 1
        lda     #PLAYING
        sta     state

        ; With a crate: right to left, at (3, 4) from (4, 4).
        KEY     'r'
        KEYS_OF t_round
        EXPECT  player, 4 * STRIDE + 4
        KEY     'a'
        EXPECT  pushes, 1
        EXPECT  t_crate_y, 50 + 8 * (7 + 8)
        lda     VIC_SPR0_Y + 2 * S_CRATE
        jsr     t_hidden
        EXPECT  t_x, 24 + 8 * (14 + 8)
        EXPECT  t_x + 1, 24 + 8 * (14 + 8) - 4
        EXPECT  VIC_SPR0_X + 2 * S_CRATE, 24 + 8 * (14 + 4)

        ; Past the 256th pixel: in level 119, whose player goes right there.
        lda     #118
        jsr     new_level
        lda     #STRIDE + 17
        sta     player
        lda     #0
        sta     cells + STRIDE + 17
        sta     cells + STRIDE + 18
        KEY     'd'
        EXPECT  VIC_SPR0_X + 2, <(24 + 8 * (9 + 36))
        EXPECT  t_high, 1 | S_PLAYER_BITS
        lda     #0
        jsr     new_level

        ; A key held: a step, then none for a while, then one at each turn
        ; until it is let go; its repeats are no steps of their own.
        HOLD    's', 13
        EXPECT  moves, 1
        EXPECT  t_frames, 1
        HOLD    's', 13
        EXPECT  moves, 1
        TICK    SLIDE_FRAMES
        TICK    HOLD_FRAMES - SLIDE_FRAMES - 1
        EXPECT  moves, 1
        TICK    1
        EXPECT  moves, 2
        EXPECT  player, 5 * STRIDE + 2
        TICK    4                       ; the wall
        EXPECT  moves, 2
        HOLD    'w', 9                  ; another: at once
        EXPECT  moves, 3
        SEND    EV_KEY_UP, 's', 0, 13   ; the first one up: no matter
        TICK    200
        EXPECT  moves, 4
        TICK    4
        EXPECT  moves, 5
        SEND    EV_KEY_UP, 'w', 0, 9
        TICK    4
        EXPECT  moves, 5
        EXPECT  t_frames, FLAME_FRAMES
        HOLD    's', 13                 ; let go where it is not seen
        lda     #0
        sta     t_is_down
        TICK    200
        EXPECT  moves, 6
        EXPECT  t_frames, FLAME_FRAMES
        inc     t_is_down
        HOLD    'u', 30                 ; what is no walk repeats as ever
        HOLD    'u', 30
        EXPECT  moves, 4

        ; The words; presses on the board do nothing, nor end a key's walk.
        KEY     'r'
        HOLD    's', 13
        PRESS   16, 14                  ; the floor beside the player,
        PRESS   16, 12                  ; the crate, the menu bar's row
        PRESS   34, 0
        PRESS   34, 2
        EXPECT  moves, 1
        EXPECT  pushes, 0
        EXPECT  t_frames, 1
        TICK    HOLD_FRAMES
        EXPECT  moves, 2
        PRESS   1, 1                    ; Undo, which does end it
        EXPECT  moves, 1
        EXPECT  t_frames, FLAME_FRAMES
        PRESS   7, 1                    ; Restart
        EXPECT  moves, 0
        PRESS   34, 1
        EXPECT  level, 1
        PRESS   37, 1
        EXPECT  level, 2
        PRESS   0, 1
        EXPECT  level, 2
        PRESS   33, 1
        EXPECT  level, 1
        inc     state                   ; as if it were solved
        PRESS   20, 5
        EXPECT  level, 1
        PRESS   20, 1
        EXPECT  level, 2
        PRESS   24, 1
        EXPECT  level, 1
        KEY     'P'
        KEY     'p'
        EXPECT  level, 0
        KEY     'N'
        EXPECT  level, 1

        ; The list.
        PRESS   16, 1
        EXPECT  state, PICKING
        EXPECT  chosen, 1
        EXPECT  TABLE + PICK_Y * COLUMNS + 6, '>'
        EXPECT  TABLE + PICK_Y * COLUMNS + 7, '2'
        EXPECT  TABLE + PICK_Y * COLUMNS + 5, ' '
        KEY     KEY_LEFT
        KEY     KEY_LEFT
        EXPECT  chosen, 0
        EXPECT  TABLE + PICK_Y * COLUMNS + 6, ' '
        EXPECT  TABLE + PICK_Y * COLUMNS + 2, '>'
        KEY     KEY_UP
        EXPECT  chosen, 0
        KEY     KEY_DOWN
        EXPECT  chosen, 10
        KEY     KEY_STOP
        EXPECT  state, PLAYING
        EXPECT  level, 1
        KEY     'l'
        KEY     KEY_DOWN
        KEY     KEY_RETURN
        EXPECT  state, PLAYING
        EXPECT  level, 11
        KEY     'l'
        .repeat 12
        KEY     KEY_DOWN
        .endrepeat
        .repeat 7
        KEY     KEY_RIGHT
        .endrepeat
        EXPECT  chosen, 138
        KEY     KEY_RIGHT               ; there is none after it
        KEY     KEY_DOWN
        EXPECT  chosen, 138
        PRESS   36, PICK_Y + 13         ; 140: none
        PRESS   0, PICK_Y + 14
        PRESS   0, PICK_Y - 1
        PRESS   39, PICK_Y - 1
        PRESS   0, 0
        PRESS   39, 23
        EXPECT  state, PICKING
        PRESS   4, PICK_Y + 1
        EXPECT  level, 11
        KEY     'l'
        PRESS   35, PICK_Y + 13         ; 139
        EXPECT  level, 138
        KEY     'l'
        KEY     KEY_RETURN
        EXPECT  level, 138
        KEY     'n'                     ; after the last one the list
        EXPECT  state, PICKING

        ; The file: none yet, then one with some solved.
        lda     #0
        jsr     new_level
        lda     #READING
        sta     disk
        lda     #IO_NO_FILE
        sta     file + RQ_ERROR
        TELL
        EXPECT  disk, 0
        EXPECT  unread, 0
        EXPECT  level, 0
        jsr     t_found
        TELL
        EXPECT  solved, %10000001
        EXPECT  solved + 1, 0
        EXPECT  solved + 17, %00000100
        EXPECT  level, 8
        EXPECT  saved_level, 8
        jsr     t_found                 ; one begun is left as it is
        lda     #0
        jsr     new_level
        KEY     's'
        TELL
        EXPECT  level, 0
        jsr     t_found                 ; another's file
        lda     #0
        jsr     new_level
        inc     found
        TELL
        EXPECT  level, 0

        ; Solved while it is read: written after, with what it said.
        jsr     t_found
        lda     #0
        sta     solved + 17
        sta     t_writes
        jsr     save
        EXPECT  t_writes, 0
        TELL
        EXPECT  t_writes, 1
        EXPECT  solved + 17, %00000100
        jsr     save                    ; twice more while it is written:
        jsr     save                    ; once after it
        EXPECT  t_writes, 1
        TELL
        EXPECT  t_writes, 2
        TELL
        EXPECT  t_writes, 2
        EXPECT  disk, 0

        ; It cannot be written: said in the list.
        jsr     save
        KEY     'l'
        lda     #IO_DRIVE
        sta     file + RQ_ERROR
        TELL
        EXPECT  failed, IO_DRIVE
        EXPECT  TABLE + 21 * COLUMNS + 1, 'I'
        KEY     'l'

        ; It cannot be read: never written over.
        lda     #0
        sta     t_writes
        lda     #READING
        sta     disk
        lda     #IO_DRIVE
        sta     file + RQ_ERROR
        TELL
        jsr     save
        EXPECT  t_writes, 0
        EXPECT  disk, 0

        ldx     #15
        inc     t_check
@guarded:
        lda     t_guard,x
        cmp     #$A5
        bne     t_fail
        dex
        bpl     @guarded
        lda     #0
        tax
        jmp     _exit

t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; Fails unless a sprite of 16 rows at Y register A is off the screen.
t_hidden:
        cmp     #250
        bcs     @yes
        cmp     #50 - 16 + 1
        bcs     t_fail
@yes:
        rts

; Fails unless character A is as it was. Keeps A and X.
t_same_shape:
        pha
        sta     r0
        lda     #>CHARSET / 8
        .repeat 3
        asl     r0
        rol     a
        .endrepeat
        sta     r0 + 1
        ldy     #7
@row:
        lda     (r0),y
        cmp     #$42
        bne     t_fail
        dey
        bpl     @row
        pla
        rts

; ------------------------------------------------------------------------
; Fails unless the level read has as many crates as goals, some not on one,
; left right, and is closed: nothing free at the board's edges. Adds its
; tiles, with 4 more for the player's, to t_sum, which goes round to the
; left before each.
; ------------------------------------------------------------------------
; Of the 139 levels, worked out from their author's file.
LEVELS_SUM  = $2A0A

t_level:
        lda     #1                      ; (not to pass 255)
        sta     t_check
        ldx     #0
        stx     t_crates
        stx     t_goals
        stx     t_home                  ; crates on goals
@cell:
        lda     cells,x
        and     #BLOCKED | CRATE | GOAL
        cpx     player
        bne     @sum
        ora     #4
@sum:
        sta     t_at
        lda     t_sum + 1
        asl     a
        rol     t_sum
        rol     t_sum + 1
        lda     t_sum
        eor     t_at
        sta     t_sum

        lda     cells,x
        bmi     @next
        cpx     #STRIDE                 ; the top row
        bcc     @bad
        cpx     #STRIDE * (TILE_ROWS - 1)
        bcs     @bad
        lsr     a
        bcc     @no_goal
        inc     t_goals
@no_goal:
        lsr     a
        bcc     @edge
        inc     t_crates
        lda     cells,x
        lsr     a
        bcc     @edge
        inc     t_home
@edge:
        txa                             ; its column
@column:
        cmp     #STRIDE
        bcc     @is
        sbc     #STRIDE
        bcs     @column
@is:
        cmp     #0
        beq     @bad
        cmp     #STRIDE - 1
        beq     @bad
@next:
        inx
        bne     @cell
        lda     t_goals
        beq     @bad
        cmp     t_crates
        bne     @bad
        sec
        sbc     t_home
        beq     @bad                    ; solved already
        cmp     left
        bne     @bad
        ldx     player
        lda     cells,x
        and     #BLOCKED | CRATE
        bne     @bad
        rts
@bad:
        jmp     t_fail

; ------------------------------------------------------------------------
; Draws the level and fails unless the player is on the screen where its
; tile is, and the cells after the table are left alone.
; ------------------------------------------------------------------------
t_drawn:
        lda     #$5A
        sta     TABLE + COLUMNS * ROWS
        sta     TABLE + COLUMNS * ROWS + 40
        sta     SPRITE_POINTERS
        .repeat COLUMNS, n
        sta     TABLE + COLUMNS * ROWS + n
        .endrepeat
        sta     TABLE - 1
        jsr     draw_all
        lda     TABLE + COLUMNS * ROWS
        cmp     #$5A
        bne     @bad
        cmp     TABLE + COLUMNS * ROWS + 40
        bne     @bad
        cmp     TABLE - 1
        bne     @bad
        ldx     #COLUMNS - 1
@past:
        cmp     TABLE + COLUMNS * ROWS,x
        bne     @bad
        dex
        bpl     @past

        ; The player's sprites: on, over his tile.
        lda     VIC_SPR_ENABLE
        and     #S_BITS
        cmp     #S_BITS
        bne     @bad
        lda     player
        ldx     top_y
@down:
        cmp     #STRIDE
        bcc     @across
        sbc     #STRIDE
        inx
        inx
        bne     @down
@across:
        asl     a
        adc     left_x
        sta     column
        txa
        asl     a
        asl     a
        asl     a
        adc     #50
        cmp     VIC_SPR0_Y + 2 * S_PLAYER
        bne     @bad
        lda     column                  ; * 8 + 24, 9 bits
        clc
        adc     #3
        asl     a
        asl     a
        asl     a
        php
        cmp     VIC_SPR0_X + 2 * S_PLAYER
        bne     @bad_php
        lda     VIC_SPR_XHI
        and     #S_PLAYER_BITS
        cmp     #1                      ; C: one is set
        lda     #0
        rol     a
        sta     t_at
        plp
        lda     #0
        rol     a
        cmp     t_at
        bne     @bad
        jmp     t_shaded
@bad_php:
        plp
@bad:
        jmp     t_fail

; ------------------------------------------------------------------------
; Fails unless each tile's upper left cell shows what it should, worked out
; anew from cells: a wall where one touches a free tile, a shadow under and
; to the right of those, blank else; and nothing past the level.
; ------------------------------------------------------------------------
t_shaded:
        ldx     #0
@tile:
        stx     t_at
        txa
        jsr     tile_cell
        cpx     #ROWS + 1               ; past the screen's last row
        bcs     @next
        cmp     #COLUMNS
        bcs     @next
        jsr     at
        ldx     t_at
        jsr     t_shown
        sta     t_goals                 ; what it should be
        ldy     #0
        lda     (screen_ptr),y
        cmp     t_goals
        bne     @bad
@next:
        ldx     t_at
        inx
        cpx     #CELLS
        bne     @tile
        jmp     t_torches
@bad:
        jmp     t_fail

; ------------------------------------------------------------------------
; Fails unless the torches' places are as they should be: on walls with
; walls beside them and a free tile below, the last of a level and the
; third one from there, half a cell in; else off the screen.
; ------------------------------------------------------------------------
t_torches:
        lda     #PARKED
        sta     t_want_y + 2
        sta     t_want_y + 3
        ldy     #1
        sty     t_home
        ldy     #3
        ldx     #CELLS - 1
@tile:
        lda     cells,x
        bmi     @next
        lda     cells - STRIDE,x
        and     cells - STRIDE - 1,x
        and     cells - STRIDE + 1,x
        bpl     @next
        dec     t_home
        bne     @next
        lda     #NEXT_TORCH
        sta     t_home
        stx     t_at
        txa
        sec
        sbc     #STRIDE
        ldx     #0
@row:
        cmp     #STRIDE
        bcc     @column
        sbc     #STRIDE
        inx
        bcs     @row
@column:
        asl     a
        adc     left_x
        asl     a
        adc     #1
        sta     t_want_x,y
        txa
        asl     a
        adc     top_y
        asl     a
        sta     t_want_y,y
        ldx     t_at
        dey
        cpy     #1
        beq     @all
@next:
        dex
        bne     @tile
@all:
        ldx     #3
        lda     t_want_y + 3            ; one at least
        cmp     #PARKED
        beq     @bad
@compare:
        lda     t_want_y,x
        cmp     places_y,x
        bne     @bad
        cmp     #PARKED
        beq     @off
        lda     t_want_x,x
        cmp     places_x,x
        bne     @bad
@off:
        dex
        cpx     #1
        bne     @compare
        rts
@bad:
        jmp     t_fail

; The character of tile X's upper left cell.
t_shown:
        lda     cells,x
        bmi     @blocked
        and     #GOAL | CRATE
        beq     @open
@look:
        asl     a
        asl     a
        adc     #LOOKS
        rts
@blocked:
        jsr     t_wall
        bcc     @open
        lda     #T_WALL
        clc
        bne     @look
@open:
        lda     #0
        sta     t_home
        ldx     t_at
        txa                             ; above
        sec
        sbc     #STRIDE
        bcc     @left
        pha
        tax
        jsr     t_wall
        rol     t_home
        pla
        jsr     t_left                  ; the corner
        rol     t_home
@left:
        lda     t_at
        jsr     t_left
        rol     t_home
        ldy     t_home                  ; above, corner, left
        lda     t_chars,y
        rts
; C set when the tile to the left of A, in its row, is a wall that shows.
t_left:
        tax
        ldy     #0
@column:
        cmp     #STRIDE
        bcc     @is
        sbc     #STRIDE
        bcs     @column
@is:
        cmp     #1
        bcc     t_none
        dex
; C set when tile X is a wall with a free tile around it.
t_wall:
        lda     cells,x
        bpl     t_no
        stx     t_crates
        ldy     #7
@around:
        lda     t_crates
        clc
        adc     deltas,y
        tax
        lda     cells,x
        bpl     t_yes
        dey
        bpl     @around
t_no:
        clc
t_none:
        rts
t_yes:
        sec
        rts
t_chars:    .byte ' ', SHADE_LEFT, SHADE_CORNER, SHADE_LEFT, SHADE_TOP, SHADE_BOTH, SHADE_TOP, SHADE_BOTH

; Fails unless the board is as t_kept_cells has it.
t_compare:
        inc     t_check
        ldx     #0
@cell:
        lda     cells,x
        eor     t_kept_cells,x
        and     #BLOCKED | CRATE | GOAL ; (the rest is find_way's)
        bne     @bad
        inx
        bne     @cell
        rts
@bad:
        jmp     t_fail

; Types the text at A/X, ended by a 0.
t_type:
        sta     r2
        stx     r2 + 1
        ldy     #0
@key:
        lda     (r2),y
        beq     @done
        sta     event + 1
        tya
        pha
        lda     #EV_KEY_DOWN
        sta     event
        lda     #0
        sta     event + 2
        lda     #7
        sta     event + 3
        jsr     handle_event
        lda     #EV_KEY_UP
        sta     event
        jsr     handle_event
        pla
        tay
        iny
        bne     @key
@done:
        rts

; The file as it is read: levels 1, 8 and 139 solved, on with 9.
t_found:
        ldx     #SAVED
        lda     #0
@byte:
        sta     found - 1,x
        dex
        bne     @byte
        ldx     #MARK - 1
@mark:
        lda     saved,x
        sta     found,x
        dex
        bpl     @mark
        lda     #8
        sta     found + MARK
        lda     #%10000001
        sta     found + MARK + 1
        lda     #%00000100
        sta     found + MARK + 1 + 17
        lda     #READING
        sta     disk
        lda     #IO_OK
        sta     file + RQ_ERROR
        rts

; ------------------------------------------------------------------------
; The stand-ins.
; ------------------------------------------------------------------------
t_wait:                                 ; as the kernel's, keeps X and Y
        txa
        pha
        lda     t_waits
        and     #3
        tax
        lda     VIC_SPR0_X + 2 * S_PLAYER
        sta     t_x,x
        lda     VIC_SPR0_Y + 2 * S_PLAYER
        sta     t_y,x
        lda     TROUSERS_SHAPE + 3 * 15
        eor     TROUSERS_SHAPE + 3 * 15 + 1
        cpx     #0
        bne     @late
        sta     t_leg
@late:
        sta     t_leg + 1
        lda     VIC_SPR_ENABLE
        sta     t_on
        lda     VIC_SPR0_Y + 2 * S_CRATE
        sta     t_crate_y
        lda     VIC_SPR_XHI
        sta     t_high
        inc     t_waits
        pla
        tax
        rts
t_down:
        lda     t_is_down
        rts
t_take:
        clc
        rts
t_mul8:                                 ; A times X, as the kernel's
        sta     r3
        lda     #0
        sta     r3 + 1
        cpx     #0
        beq     @done
@add:
        clc
        adc     r3
        bcc     @page
        inc     r3 + 1
@page:
        dex
        bne     @add
@done:
        ldx     r3 + 1
        rts
t_clear:
        lda     #EV_NOTHING
        sta     event
        rts
t_timer:
        sty     t_frames
        rts
t_read:
        inc     t_reads
        rts
t_write:
        inc     t_writes
        lda     #IO_OK
        sta     file + RQ_ERROR
        rts
t_quit:
        inc     t_quits
        rts

        .segment "RODATA"

; Level 1 after its first two moves, but for the last one.
t_rest:     .byte "Wdddsawaassdwawdwwasdssddwasaw", 0
t_layers:   .word CAP_SHAPE, FACE_SHAPE, SHIRT_SHAPE, TROUSERS_SHAPE
; Round to the right of the crate on the right.
t_round:    .byte "dds", 0
; To under the crate on the left, and up against it once.
t_corner:   .byte "saw", 0

; What the menu bar and its menu are drawn with (sdk/window.inc).
t_kept:     .byte " Quit", CH_SYSTEM, CH_CBM
            .byte ' ' | REVERSED, 'Q' | REVERSED, 'u' | REVERSED, 'i' | REVERSED
            .byte 't' | REVERSED, CH_SYSTEM | REVERSED, CH_CBM | REVERSED
            .byte CH_HLINE, CH_VLINE, CH_TOPLEFT, CH_TOPRIGHT, CH_BOTTOMLEFT
            .byte CH_BOTTOMRIGHT
KEPT        = * - t_kept
