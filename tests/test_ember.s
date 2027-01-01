; Unit test of Ember (apps/ember.s, assembled in whole), run under
; sim65, with stand-ins for the desktop's routines. The characters clear of
; the menu bar's and of the texts'; every level's board, by what it has; the
; levels a PC solved, solved by its moves within their number; the joystick
; and the keys; the stones sliding and turning step after step, or all at
; once when something else is pressed; what touches at the start; bricks and
; edges in the way; the moves used up, undo, again, the next level and the
; one before; the file and the pointer; the menu bar's colour; nothing written past the variables.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/ember.s"
        .include "sounds.inc"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "BSS"

t_guard:    .res 16             ; right after the program's
t_check:    .res 1
t_shown:    .res 1              ; the pointer's shape
t_quits:    .res 1
t_shape:    .res 8              ; a character of the burning stone
t_other:    .res 1              ; 1 when it has another shape now
t_counts:   .res 5              ; places with each thing

; Clear of the program's own zero page.
t_ptr           = PROGRAM_ZP + 14

        .segment "CODE"

.macro EXPECT address, value
        inc     t_check
        lda     address
        cmp     #<(value)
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
.macro KEY code
        SEND    EV_KEY_DOWN, code, 0, 0
.endmacro
; The joystick held so for a frame: the lines active.
.macro JOY lines
        lda     #<~(lines)
        jsr     t_joy
.endmacro
.macro FRAME_AT xx, yy
        EXPECT  frame_x, xx
        EXPECT  frame_y, yy
.endmacro
; (A place of the board is at its row + 1 times LINE, and its column + 1.)

_main:
        lda     #0
        sta     t_check
        sta     t_quits
        ldx     #15
        lda     #$A5
@guard:
        sta     t_guard,x
        dex
        bpl     @guard
        STAND_IN clear_event, t_done
        STAND_IN timer_set, t_done
        STAND_IN sprite_take, t_done
        STAND_IN input_move, t_done
        STAND_IN read_file, t_done
        STAND_IN pointer_set, t_pointer
        STAND_IN app_quit, t_quit
        STAND_IN input_port1, t_port1
        lda     #$FF
        sta     CIA1_PRA
        sta     CIA1_PRB
        HEAR_SOUNDS

        ; The characters: the menu bar's and the texts' are not touched.
        ldx     #0
        lda     #$42
@set:
        .repeat 8, n
        sta     CHARSET + n * $100,x
        .endrepeat
        inx
        bne     @set
        jsr     make_characters
        jsr     make_sprites
        ldx     #KEPT - 1
@kept:
        lda     t_kept,x
        jsr     t_untouched
        dex
        bpl     @kept
        ldx     #' '                    ; the texts
@texts:
        txa
        jsr     t_untouched
        inx
        cpx     #128
        bne     @texts

        ; Every level's board: how many of each thing.
        jsr     t_levels
        lda     #0
        sta     level
@board:
        jsr     load_level
        jsr     t_count
        ldx     level
        lda     t_counts + COLD
        cmp     t_cold,x
        bne     @bad
        lda     t_counts + LIT
        cmp     t_lit,x
        bne     @bad
        lda     t_counts + BRICK
        sec
        sbc     #CELLS - WIDTH * HEIGHT
        cmp     t_bricks,x
        bne     @bad
        inc     level
        lda     level
        cmp     #BUILT_IN
        bne     @board
        beq     @boards
@bad:
        lda     level                   ; 100 and the level's number
        clc
        adc     #100
        jmp     _exit
@boards:
        .assert BUILT_IN = 24, error

        ; The levels solved by a PC.
        lda     #<t_solutions
        sta     t_ptr
        lda     #>t_solutions
        sta     t_ptr + 1
@level:
        jsr     t_next
        cmp     #$FF
        beq     @all
        jsr     start_level
        jsr     finish
@move:
        jsr     t_next
        cmp     #$FF
        beq     @end
        ldx     #0
@row:
        cmp     #WIDTH
        bcc     @there
        sbc     #WIDTH
        inx
        bne     @row                    ; always
@there:
        sta     frame_x
        stx     frame_y
        lda     state
        bne     @unsolved
        sta     picked
        jsr     fire
        lda     picked
        beq     @unsolved
        jsr     t_next
        tay
        jsr     go
        jsr     t_until_still
        jmp     @move
@end:
        lda     state
        cmp     #SOLVED
        beq     @level
@unsolved:
        lda     level
        clc
        adc     #100
        jmp     _exit
@all:

        ; The test's own boards in place of two.
        ldx     #BOARD_SIZE - 1
@own:
        lda     t_board_0,x
        sta     store + MARK + 1 + LEVEL_BOARD,x
        lda     t_board_14,x
        sta     store + MARK + 1 + 14 * LEVEL_SIZE + LEVEL_BOARD,x
        dex
        bpl     @own
        lda     #4
        sta     store + MARK + 1 + LEVEL_MOVES

        ; Level 0 by the joystick. The frame is on the first burning stone; it
        ; goes a place, and again when the stick is held; not off the board.
        lda     #0
        jsr     start_level
        jsr     t_settle
        FRAME_AT 6, 1
        JOY     %0001                   ; up
        FRAME_AT 6, 0
        JOY     0
        JOY     %0001
        FRAME_AT 6, 0
        JOY     0
        JOY     %0010                   ; down
        FRAME_AT 6, 1
        ldx     #JOY_WAIT - 1
@held:
        txa
        pha
        JOY     %0010
        pla
        tax
        dex
        bne     @held
        FRAME_AT 6, 1
        JOY     %0010
        FRAME_AT 6, 2
        JOY     0
        JOY     JOY_FIRE                ; nothing there
        EXPECT  picked, 0
        JOY     0
        JOY     %0001
        JOY     0
        QUIET
        JOY     JOY_FIRE
        SOUNDS  s_pick
        EXPECT  picked, 1
        JOY     JOY_FIRE                ; held: no second press
        EXPECT  picked, 1
        JOY     JOY_FIRE | %1000        ; and to the right: it slides
        SOUNDS  s_step
        EXPECT  state, SLIDING
        EXPECT  moves, 1
        EXPECT  picked, 1
        FRAME_AT 7, 1
        EXPECT  {board + 2 * LINE + 7}, EMPTY
        EXPECT  {board + 2 * LINE + 8}, EMPTY
        EXPECT  {VIC_SPR0_X + 2 * S_BLOCK}, BLOCK_X + 6 * 16 + 2
        ldx     #SLIDE_STEPS - 2
        jsr     t_ticks
        EXPECT  state, SLIDING
        JOY     JOY_FIRE | %1000        ; still held: the frame stays
        FRAME_AT 7, 1
        EXPECT  state, SPREADING
        EXPECT  {VIC_SPR0_X + 2 * S_BLOCK}, BLOCK_X + 7 * 16
        EXPECT  {board + 2 * LINE + 8}, LIT
        EXPECT  {board + 2 * LINE + 9}, TURNING
        EXPECT  {board + 3 * LINE + 8}, TURNING
        EXPECT  {board + 4 * LINE + 7}, COLD
        EXPECT  picked, 1
        JOY     0                       ; fire let go after a push: put down
        EXPECT  picked, 0
        ldx     #SPREAD_FRAMES
        jsr     t_ticks
        EXPECT  state, PLAYING
        EXPECT  {board + 2 * LINE + 9}, LIT
        EXPECT  {board + 3 * LINE + 8}, LIT

        ; With fire only tapped the stone stays picked up, for more pushes.
        KEY     'r'
        JOY     JOY_FIRE
        JOY     0
        EXPECT  picked, 1
        JOY     %0001
        JOY     0
        jsr     t_until_still
        EXPECT  moves, 1
        EXPECT  picked, 1
        JOY     %0100
        JOY     0
        jsr     t_until_still
        EXPECT  moves, 2
        FRAME_AT 5, 0
        JOY     JOY_FIRE
        JOY     0
        EXPECT  picked, 0
        JOY     %0100                   ; the frame alone
        JOY     0
        EXPECT  moves, 2
        FRAME_AT 4, 0
        KEY     'r'
        KEY     ' '
        KEY     KEY_RIGHT

        ; A move back; by a key, and a key while it slides has it arrive.
        KEY     'u'
        EXPECT  moves, 0
        FRAME_AT 6, 1
        EXPECT  {board + 2 * LINE + 9}, COLD
        EXPECT  {board + 2 * LINE + 7}, LIT
        EXPECT  picked, 1
        KEY     KEY_RIGHT
        EXPECT  state, SLIDING
        KEY     ' '
        EXPECT  state, PLAYING
        EXPECT  picked, 0
        KEY     KEY_RIGHT
        EXPECT  {board + 2 * LINE + 9}, LIT
        FRAME_AT 8, 1
        KEY     ' '                     ; picked up, and put down
        EXPECT  picked, 1
        KEY     KEY_RETURN
        EXPECT  picked, 0
        EXPECT  moves, 1

        ; Against another stone: no move.
        KEY     ' '
        QUIET
        KEY     KEY_LEFT
        SOUNDS  s_over
        EXPECT  moves, 1
        EXPECT  picked, 1

        ; The moves used up; no more then, but undo and again.
        KEY     KEY_RIGHT
        KEY     KEY_DOWN                ; on and on with the same one
        KEY     KEY_DOWN
        jsr     t_until_still
        EXPECT  picked, 0
        EXPECT  moves, 4
        EXPECT  state, PLAYING
        EXPECT  message, t_over
        KEY     ' '
        QUIET
        KEY     KEY_DOWN
        SOUNDS  s_over
        EXPECT  moves, 4
        KEY     'U'
        EXPECT  moves, 3
        EXPECT  message, t_goal
        FRAME_AT 9, 2
        KEY     'r'
        EXPECT  moves, 0
        EXPECT  {board + 2 * LINE + 9}, COLD
        KEY     'u'
        EXPECT  moves, 0

        ; Level 14 solves itself, as one touches at the start; what is pressed
        ; before that does not leave the level, and then it does.
        lda     #14
        jsr     start_level
        EXPECT  state, SPREADING
        EXPECT  {board + 3 * LINE + 5}, TURNING
        QUIET
        ldx     #START_FRAMES
        jsr     t_ticks
        SOUNDS  s_turn_0
        EXPECT  {board + 3 * LINE + 5}, LIT
        EXPECT  state, SPREADING
        KEY     ' '
        EXPECT  state, SOLVED
        EXPECT  level, 14
        KEY     ' '
        EXPECT  level, 15

        ; The next step of the fire has the next note.
        lda     #14
        jsr     start_level
        ldx     #START_FRAMES
        jsr     t_ticks
        QUIET
        ldx     #SPREAD_FRAMES
        jsr     t_ticks
        SOUNDS  s_turn_1, s_solved
        EXPECT  state, SOLVED

        ; The level before the first is the last, and after that the first.
        lda     #0
        jsr     start_level
        KEY     'p'
        EXPECT  level, BUILT_IN - 1
        KEY     'n'
        EXPECT  level, 0

        ; The board's edges and bricks are in the way.
        lda     #0
        sta     frame_x
        lda     #9
        sta     frame_y
        KEY     ' '
        EXPECT  picked, 1
        KEY     KEY_LEFT
        KEY     KEY_DOWN
        KEY     KEY_UP
        EXPECT  moves, 0
        KEY     KEY_RIGHT
        EXPECT  moves, 1

        ; The burning stones flicker: their characters have the other shape.
        lda     #0
        sta     flame
        jsr     t_tick
        EXPECT  flame, FLAME_FRAMES
        ldx     #7
@shape:
        lda     CHARSET + 8 * C_LIT,x
        sta     t_shape,x
        dex
        bpl     @shape
        ldx     #FLAME_FRAMES
        jsr     t_ticks
        jsr     t_differ
        EXPECT  t_other, 0
        jsr     t_tick
        jsr     t_differ
        EXPECT  t_other, 1

        ; What the system draws in light blue is made cyan.
        lda     #COLOR_LIGHTBLUE
        sta     COLOR_RAM
        sta     COLOR_RAM + 3 * COLUMNS + 13
        lda     #COLOR_WHITE
        sta     COLOR_RAM + 1
        jsr     fix_bar
        EXPECT  COLOR_RAM, COLOR_CYAN
        EXPECT  {COLOR_RAM + 3 * COLUMNS + 13}, COLOR_CYAN
        EXPECT  {COLOR_RAM + 1}, COLOR_WHITE

        ; The joystick hides the pointer, the mouse shows it again.
        JOY     JOY_FIRE
        EXPECT  t_shown, POINTER_OWN
        EXPECT  hidden, 1
        JOY     0
        inc     VIC_SPR0_X              ; still the joystick's
        jsr     t_tick
        EXPECT  hidden, 1
        ldx     #MOUSE_QUIET + 1
        jsr     t_ticks
        EXPECT  hidden, 1
        inc     VIC_SPR0_X
        jsr     t_tick
        EXPECT  hidden, 0
        EXPECT  t_shown, POINTER_ARROW

        ; The file: as it is; none, or another's: no levels, and only Q counts.
        lda     #LOADING
        sta     state
        KEY     'n'
        EXPECT  state, LOADING
        jsr     t_levels
        SEND    EV_BROADCAST, CM_IO_DONE, 0, 0
        EXPECT  state, PLAYING
        EXPECT  level, 0
        EXPECT  limit, 4

        ; A level without a number of moves: they are counted up.
        lda     #0
        sta     store + MARK + 1 + LEVEL_MOVES
        KEY     'r'
        EXPECT  free, 1
        EXPECT  limit, MOVES_MAX
        EXPECT  {TABLE + LEFT_ROW * COLUMNS + TEXT_X + 7}, '0'
        KEY     ' '
        KEY     KEY_UP
        EXPECT  {TABLE + LEFT_ROW * COLUMNS + TEXT_X + 7}, '1'

        ; One without a stone does no harm.
        jsr     empty_store
        lda     #0
        jsr     start_level
        EXPECT  state, PLAYING
        FRAME_AT 0, 0
        KEY     ' '
        EXPECT  picked, 0
        KEY     'n'
        EXPECT  level, 0
        jsr     t_levels
        inc     store
        SEND    EV_BROADCAST, CM_IO_DONE, 0, 0
        EXPECT  state, NO_LEVELS
        EXPECT  message, t_none
        KEY     'n'
        KEY     'r'
        KEY     ' '
        KEY     KEY_RIGHT
        EXPECT  state, NO_LEVELS
        jsr     t_levels
        lda     #IO_NO_FILE
        sta     file + RQ_ERROR
        SEND    EV_BROADCAST, CM_IO_DONE, 0, 0
        EXPECT  state, NO_LEVELS
        KEY     'q'
        EXPECT  t_quits, 1

        ldx     #15
@guarded:
        inc     t_check
        lda     t_guard,x
        cmp     #$A5
        bne     t_fail
        dex
        bpl     @guarded
        lda     #0
        jmp     _exit

t_fail:
        lda     t_check
        jmp     _exit
t_port1:
        lda     #0
t_done:
        rts
t_quit:
        inc     t_quits
        rts
t_pointer:
        sta     t_shown
        rts
; The character A (not a text's 0) must be as it was. Keeps X.
t_untouched:
        cmp     #0
        beq     t_done
        ldy     #0
        sty     r0 + 1
        asl     a
        rol     r0 + 1
        asl     a
        rol     r0 + 1
        asl     a
        rol     r0 + 1
        sta     r0
        lda     r0 + 1
        clc
        adc     #>CHARSET
        sta     r0 + 1
        ldy     #7
@row:
        lda     (r0),y
        cmp     #$42
        bne     @touched
        dey
        bpl     @row
        rts
@touched:
        lda     #250
        jmp     _exit

; The next byte of the solutions.
t_next:
        ldy     #0
        lda     (t_ptr),y
        inc     t_ptr
        bne     @same
        inc     t_ptr + 1
@same:
        rts

t_differ:
        lda     #0
        sta     t_other
        ldx     #7
@byte:
        lda     CHARSET + 8 * C_LIT,x
        cmp     t_shape,x
        beq     @same
        lda     #1
        sta     t_other
@same:
        dex
        bpl     @byte
        rts

; The test's levels in the store, as if the file had been read.
t_levels:
        lda     #<t_file
        sta     ptr2
        lda     #>t_file
        sta     ptr2 + 1
        lda     #<store
        sta     ptr
        lda     #>store
        sta     ptr + 1
        ldx     #4                      ; pages, more than it is
        ldy     #0
@byte:
        lda     (ptr2),y
        sta     (ptr),y
        iny
        bne     @byte
        inc     ptr + 1
        inc     ptr2 + 1
        dex
        bne     @byte
        lda     #0
        sta     file + RQ_ERROR
        rts

; Counts what the board has.
t_count:
        lda     #0
        ldx     #4
@clear:
        sta     t_counts,x
        dex
        bpl     @clear
        ldx     #CELLS
@place:
        ldy     board - 1,x
        lda     t_counts,y
        clc
        adc     #1
        sta     t_counts,y
        dex
        bne     @place
        rts

t_joy:
        sta     CIA1_PRA
t_tick:
        SEND    EV_BROADCAST, CM_TIMER, 1, 0
        rts
t_ticks:
        txa
        pha
        jsr     t_tick
        pla
        tax
        dex
        bne     t_ticks
        rts
t_settle:
        ldx     #60
        bne     t_ticks                 ; always
t_until_still:
        lda     state
        beq     @done
        cmp     #SOLVED
        beq     @done
        jsr     t_tick
        jmp     t_until_still
@done:
        rts

        .segment "RODATA"

; The levels of the test, as in the file.
t_file:
            .byte $45, $4D, $42, $31, $18, $04, $52, $4F, $4F, $46, $53, $20, $20, $20, $00, $00, $00
            .byte $50, $00, $50, $55, $00, $00, $00, $00, $00, $00, $50, $00, $50, $55, $00, $00, $00
            .byte $00, $00, $20, $20, $80, $03, $48, $45, $41, $52, $54, $48, $20, $20, $55, $55, $15
            .byte $00, $40, $01, $00, $14, $52, $40, $41, $10, $14, $04, $41, $41, $15, $14, $00, $40
            .byte $45, $15, $05, $00, $00, $05, $53, $54, $45, $50, $53, $20, $20, $20, $08, $00, $82
            .byte $50, $00, $00, $00, $00, $54, $01, $00, $00, $00, $55, $05, $00, $00, $40, $55, $15
            .byte $00, $00, $00, $00, $00, $02, $47, $45, $4F, $44, $45, $20, $20, $20, $54, $55, $51
            .byte $00, $50, $81, $00, $14, $50, $40, $41, $15, $14, $54, $41, $01, $05, $14, $00, $40
            .byte $05, $00, $45, $55, $15, $06, $41, $52, $43, $48, $20, $20, $20, $20, $08, $00, $00
            .byte $55, $05, $04, $00, $11, $02, $48, $01, $05, $14, $04, $41, $41, $10, $04, $00, $00
            .byte $00, $00, $00, $00, $00, $09, $46, $41, $43, $45, $20, $20, $20, $20, $52, $55, $48
            .byte $00, $10, $01, $00, $14, $05, $45, $01, $00, $14, $50, $40, $01, $00, $14, $04, $41
            .byte $04, $05, $21, $55, $85, $05, $53, $54, $41, $49, $52, $53, $20, $20, $00, $20, $08
            .byte $00, $14, $00, $00, $00, $40, $01, $00, $00, $00, $14, $00, $00, $00, $40, $81, $00
            .byte $00, $00, $00, $00, $00, $0B, $52, $49, $4E, $47, $53, $20, $20, $20, $50, $50, $40
            .byte $50, $10, $04, $05, $01, $05, $05, $00, $00, $00, $A0, $00, $50, $50, $40, $50, $10
            .byte $04, $05, $21, $05, $85, $06, $53, $4D, $4F, $4B, $45, $20, $20, $20, $80, $00, $40
            .byte $21, $05, $41, $04, $01, $44, $10, $42, $04, $41, $40, $10, $00, $00, $01, $00, $40
            .byte $00, $00, $00, $00, $00, $0A, $46, $4C, $41, $4D, $45, $20, $20, $20, $00, $00, $00
            .byte $50, $00, $40, $10, $00, $01, $04, $10, $45, $40, $04, $11, $04, $05, $01, $01, $04
            .byte $42, $15, $00, $00, $00, $04, $54, $4F, $57, $45, $52, $20, $20, $20, $00, $00, $40
            .byte $04, $11, $54, $55, $C1, $00, $30, $0C, $05, $C3, $02, $30, $0C, $05, $C3, $00, $30
            .byte $54, $55, $01, $00, $00, $06, $43, $41, $4E, $44, $4C, $45, $20, $20, $00, $00, $80
            .byte $50, $00, $40, $10, $00, $50, $00, $C0, $30, $00, $0C, $03, $C0, $35, $00, $0C, $03
            .byte $10, $45, $00, $08, $02, $0D, $44, $49, $41, $4D, $4F, $4E, $44, $20, $00, $05, $00
            .byte $04, $01, $10, $40, $40, $50, $10, $41, $10, $14, $04, $41, $04, $05, $21, $01, $84
            .byte $40, $10, $00, $52, $08, $07, $4B, $45, $59, $20, $20, $20, $20, $20, $00, $00, $02
            .byte $00, $00, $10, $00, $40, $04, $80, $21, $DD, $41, $04, $70, $10, $00, $00, $00, $00
            .byte $00, $00, $00, $00, $00, $07, $54, $45, $4E, $54, $20, $20, $20, $20, $08, $00, $02
            .byte $50, $00, $40, $10, $00, $04, $01, $10, $40, $00, $01, $04, $04, $02, $41, $00, $10
            .byte $FC, $FF, $03, $00, $00, $06, $4D, $55, $53, $48, $52, $4F, $4F, $4D, $00, $00, $00
            .byte $54, $01, $12, $40, $48, $0C, $13, $04, $00, $01, $FF, $0F, $00, $05, $80, $50, $00
            .byte $40, $10, $00, $00, $00, $09, $43, $52, $4F, $57, $4E, $20, $20, $20, $00, $00, $40
            .byte $50, $10, $00, $00, $40, $04, $11, $12, $45, $C0, $00, $30, $FC, $FF, $43, $04, $11
            .byte $20, $80, $00, $00, $00, $08, $4C, $41, $4E, $54, $45, $52, $4E, $20, $20, $8F, $00
            .byte $04, $01, $10, $40, $00, $03, $0C, $30, $C5, $00, $53, $0C, $30, $C0, $00, $21, $04
            .byte $40, $10, $00, $F0, $00, $0B, $57, $41, $56, $45, $53, $20, $20, $20, $00, $00, $40
            .byte $40, $40, $11, $11, $81, $04, $04, $00, $00, $02, $00, $00, $04, $04, $14, $11, $11
            .byte $40, $40, $00, $00, $00, $07, $47, $4F, $42, $4C, $45, $54, $20, $20, $04, $00, $41
            .byte $F0, $10, $84, $20, $01, $01, $04, $40, $10, $00, $50, $00, $80, $20, $00, $F0, $00
            .byte $50, $50, $00, $00, $00, $0A, $48, $4F, $55, $53, $45, $20, $20, $20, $00, $05, $00
            .byte $04, $01, $10, $4A, $40, $20, $10, $01, $00, $C4, $0C, $33, $0C, $00, $C3, $5C, $33
            .byte $0C, $00, $03, $00, $00, $09, $53, $4B, $55, $4C, $4C, $20, $20, $20, $40, $15, $00
            .byte $01, $04, $84, $00, $41, $0F, $1F, $34, $C0, $01, $51, $04, $40, $10, $00, $0E, $0B
            .byte $40, $10, $00, $00, $00, $08, $42, $45, $4C, $4C, $20, $20, $20, $20, $00, $05, $00
            .byte $04, $01, $10, $4A, $00, $01, $04, $10, $40, $40, $00, $10, $04, $00, $11, $FF, $4F
            .byte $08, $05, $02, $00, $00, $0D, $52, $4F, $43, $4B, $45, $54, $20, $20, $00, $05, $00
            .byte $04, $01, $40, $10, $00, $0C, $03, $40, $10, $80, $04, $21, $10, $40, $40, $0C, $13
            .byte $01, $05, $04, $00, $00
BUILT_IN    = 24
built_in    = t_file + MARK + 1
        .assert * - built_in = BUILT_IN * LEVEL_SIZE, error

; The levels that were solved by trying all on a PC: the level, its moves (a
; place, counted by rows from 0, and a way), $FF; and $FF at the end.
t_solutions:
            .byte 0, 94, 0, 84, 0, 54, 0, 44, 0, $FF
            .byte 1, 32, 3, 66, 1, 86, 3, $FF
            .byte 2, 11, 3, 12, 3, 15, 1, 34, 1, 57, 1, $FF
            .byte 3, 23, 3, 24, 0, $FF
            .byte 4, 37, 3, 32, 3, 33, 1, 1, 1, 45, 1, 21, 1, $FF
            .byte 5, 99, 2, 90, 0, 30, 3, 85, 0, 0, 3, 9, 1, 84, 2, 75, 0, 39, 2, $FF
            .byte 6, 75, 2, 6, 1, 74, 2, 73, 0, 16, 1, $FF
            .byte 7, 54, 0, 44, 0, 15, 3, 90, 3, 32, 0, 71, 3, 11, 0, 99, 2, 25, 1, 37, 0, 55, 1, $FF
            .byte 8, 14, 3, 3, 1, 17, 1, 11, 1, 68, 3, 40, 1, $FF
            .byte 9, 80, 3, 81, 3, 86, 0, 76, 0, 64, 0, 53, 2, 56, 3, 37, 2, 26, 2, 14, 2, $FF
            .byte 10, 52, 3, 53, 3, 44, 0, 65, 1, $FF
            .byte 11, 96, 0, 11, 3, 85, 0, 12, 3, 15, 1, 93, 2, $FF
            .byte 12, 70, 0, 61, 3, 62, 3, 43, 0, 35, 3, 36, 0, 40, 3, 33, 0, 79, 0, 49, 0, 92, 3, 13, 3, 97, 0, $FF
            .byte 13, 42, 2, 31, 3, 51, 3, 33, 3, 39, 1, 34, 3, 35, 3, $FF
            .byte 14, 64, 2, 63, 2, 42, 0, 23, 0, 15, 1, 36, 3, 57, 1, $FF
            .byte 15, 71, 3, 20, 3, 72, 3, 75, 1, 22, 0, 29, 2, $FF
            .byte 16, 40, 3, 42, 3, 45, 0, 35, 0, 82, 0, 36, 3, 38, 0, 87, 0, 31, 0, $FF
            .byte 17, 74, 2, 73, 3, 74, 3, 75, 3, 76, 0, 66, 2, 2, 1, 7, 1, $FF
            .byte 18, 48, 1, 58, 1, 31, 0, 78, 2, 22, 3, 76, 2, 24, 3, 74, 2, 72, 2, 26, 3, 28, 0, $FF
            .byte 19, 23, 1, 43, 1, 55, 0, 66, 1, 26, 3, 32, 2, 63, 1, $FF
            .byte 20, 24, 0, 34, 1, 25, 3, 13, 2, 27, 3, 22, 1, 31, 2, 44, 1, 54, 1, 38, 3, $FF
            .byte 21, 23, 2, 12, 0, 6, 1, 17, 3, 48, 1, 57, 2, 54, 2, 72, 1, 77, 1, $FF
            .byte 22, 24, 2, 81, 3, 82, 3, 25, 0, 42, 2, 16, 3, 61, 2, 88, 0, $FF
            .byte 23, 51, 3, 58, 2, 46, 2, 45, 0, 67, 1, 35, 0, 16, 0, 4, 1, 62, 1, 71, 1, 72, 1, 78, 3, 82, 3, $FF
            .byte $FF

; What each level has.
t_cold:
            .byte 16, 42, 20, 48, 22, 38, 8, 32, 19, 24, 24, 12
            .byte 28, 11, 14, 16, 16, 12, 20, 16, 12, 20, 18, 18
t_lit:
            .byte 3, 1, 3, 1, 3, 4, 3, 4, 3, 1, 1, 3
            .byte 4, 3, 3, 3, 3, 3, 2, 4, 3, 3, 4, 2
t_bricks:
            .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 8
            .byte 0, 3, 8, 8, 10, 12, 0, 4, 12, 8, 6, 4

; The test's own boards, two bits a place: level 0's, and one that burns by
; itself.
t_board_0:
            .byte $00, $00, $00, $00, $12, $00, $40, $00, $00, $01, $00, $00, $00, $01, $00, $00, $00, $00, $00, $00, $03, $00, $20, $00, $00
t_board_14:
            .byte $00, $00, $00, $20, $00, $00, $01, $00, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00

; What the menu bar and its menu are drawn with (sdk/window.inc).
t_kept:     .byte " Quit", CH_SYSTEM, CH_CBM
            .byte ' ' | REVERSED, 'Q' | REVERSED, 'u' | REVERSED, 'i' | REVERSED
            .byte 't' | REVERSED, CH_SYSTEM | REVERSED, CH_CBM | REVERSED
            .byte CH_HLINE, CH_VLINE, CH_TOPLEFT, CH_TOPRIGHT, CH_BOTTOMLEFT
            .byte CH_BOTTOMRIGHT
KEPT        = * - t_kept
