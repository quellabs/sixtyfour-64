; Unit test of Emberedit (apps/emberedit.s, assembled in whole), run under
; sim65, with stand-ins for the desktop's routines: the file read, or not
; there; things put in places by key, fire and click, and by the mirror;
; the name, the number of moves; levels added and deleted; the file written;
; ending with levels not saved; nothing written past the variables.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/emberedit.s"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

BUILT_IN    = 24

        .segment "BSS"

t_guard:    .res 16             ; right after the program's
t_check:    .res 1
t_shown:    .res 1              ; the pointer's shape
t_writes:   .res 1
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
        sta     t_writes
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
        STAND_IN upper, t_upper
        STAND_IN read_file, t_done
        STAND_IN write_file, t_written
        STAND_IN pointer_set, t_pointer
        STAND_IN app_quit, t_quit
        STAND_IN input_port1, t_port1
        lda     #$FF
        sta     CIA1_PRA
        sta     CIA1_PRB

        ; Without a file there is one new level; with one that cannot be read
        ; too, which is said.
        lda     #LOADING
        sta     state
        KEY     '1'                     ; not yet
        EXPECT  changed, 0
        lda     #IO_NO_FILE
        sta     file + RQ_ERROR
        SEND    EV_BROADCAST, CM_IO_DONE, 0, 0
        EXPECT  state, EDITING
        EXPECT  {store + MARK}, 1
        EXPECT  {store + MARK + 1 + LEVEL_NAME}, 'N'
        EXPECT  message, t_draw
        EXPECT  changed, 0
        KEY     'x'                     ; the only one stays
        EXPECT  {store + MARK}, 1
        lda     #0
        sta     changed
        lda     #LOADING
        sta     state
        lda     #IO_DRIVE
        sta     file + RQ_ERROR
        SEND    EV_BROADCAST, CM_IO_DONE, 0, 0
        EXPECT  {store + MARK}, 1
        EXPECT  message, t_unread
        lda     #LOADING
        sta     state
        jsr     t_levels
        SEND    EV_BROADCAST, CM_IO_DONE, 0, 0
        EXPECT  {store + MARK}, BUILT_IN
        EXPECT  level, 0

        ; Every level put back in the store is what it was.
@same_level:
        jsr     load_level
        jsr     put_level
        inc     level
        lda     level
        cmp     #BUILT_IN
        bne     @same_level
        ldx     #0
@compare:
        .repeat 3, n
        lda     t_file + n * $100,x
        cmp     store + n * $100,x
        bne     @not_same
        .endrepeat
        inx
        bne     @compare
        beq     @all_same
@not_same:
        inc     t_check
        jmp     t_fail
@all_same:
        lda     #0
        sta     changed

        ; Things by their keys, in the store too; the moves stay.
        lda     #2
        jsr     start_level
        KEY     'c'
        jsr     t_count
        EXPECT  t_counts + EMPTY, WIDTH * HEIGHT
        EXPECT  t_counts + BRICK, CELLS - WIDTH * HEIGHT
        EXPECT  changed, 1
        EXPECT  {store + MARK + 1 + 2 * LEVEL_SIZE + LEVEL_MOVES}, 5
        lda     #2
        sta     frame_x
        lda     #3
        sta     frame_y
        KEY     '1'
        EXPECT  {board + 4 * LINE + 3}, COLD
        EXPECT  {store + MARK + 1 + 2 * LEVEL_SIZE + LEVEL_BOARD + 8}, %01
        KEY     'm'
        KEY     '2'
        EXPECT  {board + 4 * LINE + 3}, LIT
        EXPECT  {board + 4 * LINE + 8}, LIT
        KEY     'M'
        KEY     '0'
        EXPECT  {board + 4 * LINE + 3}, EMPTY
        EXPECT  {board + 4 * LINE + 8}, LIT

        ; Fire goes round the pieces, and draws on while it is held.
        KEY     ' '
        EXPECT  {board + 4 * LINE + 3}, COLD
        KEY     ' '
        EXPECT  {board + 4 * LINE + 3}, LIT
        KEY     ' '
        EXPECT  {board + 4 * LINE + 3}, BRICK
        KEY     ' '
        EXPECT  {board + 4 * LINE + 3}, EMPTY
        JOY     JOY_FIRE
        JOY     JOY_FIRE | %1000
        EXPECT  {board + 4 * LINE + 3}, COLD
        EXPECT  {board + 4 * LINE + 4}, COLD
        JOY     0
        JOY     %1000                   ; not any more
        JOY     0
        FRAME_AT 4, 3
        EXPECT  {board + 4 * LINE + 5}, EMPTY

        ; A click in a place, and one beside the board.
        SEND    EV_MOUSE_DOWN, BOARD_X + 9, BOARD_Y + 1 + 11, 1
        FRAME_AT 4, 5
        EXPECT  {board + 6 * LINE + 5}, COLD
        SEND    EV_MOUSE_DOWN, BOARD_X + 20, BOARD_Y + 1 + 11, 1
        SEND    EV_MOUSE_DOWN, BOARD_X - 1, BOARD_Y + 1 + 11, 1
        SEND    EV_MOUSE_DOWN, BOARD_X, BOARD_Y, 1
        FRAME_AT 4, 5

        ; A name.
        KEY     'a'
        KEY     'e'
        KEY     'm'
        KEY     KEY_DELETE
        KEY     '7'
        KEY     KEY_RETURN
        EXPECT  state, EDITING
        EXPECT  {store + MARK + 1 + 2 * LEVEL_SIZE + LEVEL_NAME}, 'E'
        EXPECT  {store + MARK + 1 + 2 * LEVEL_SIZE + LEVEL_NAME + 1}, '7'
        EXPECT  {store + MARK + 1 + 2 * LEVEL_SIZE + LEVEL_NAME + 2}, ' '
        EXPECT  {store + MARK + 1 + 2 * LEVEL_SIZE + LEVEL_NAME + 7}, ' '

        ; A new level after it: the others go on. Away again with X twice,
        ; not with another key between.
        KEY     'i'
        EXPECT  {store + MARK}, BUILT_IN + 1
        EXPECT  level, 3
        jsr     t_count
        EXPECT  t_counts + EMPTY, WIDTH * HEIGHT
        EXPECT  {store + MARK + 1 + 2 * LEVEL_SIZE + LEVEL_NAME}, 'E'
        EXPECT  {store + MARK + 1 + 3 * LEVEL_SIZE + LEVEL_NAME}, 'N'
        ldx     #LEVEL_SIZE - 1         ; the fourth is the fifth, and the last
@moved:
        lda     built_in + 3 * LEVEL_SIZE,x
        cmp     store + MARK + 1 + 4 * LEVEL_SIZE,x
        bne     @not_moved
        lda     built_in + (BUILT_IN - 1) * LEVEL_SIZE,x
        cmp     store + MARK + 1 + BUILT_IN * LEVEL_SIZE,x
        bne     @not_moved
        dex
        bpl     @moved
        bmi     @new_done
@not_moved:
        inc     t_check
        jmp     t_fail
@new_done:
        EXPECT  {store + MARK + 1 + 3 * LEVEL_SIZE + LEVEL_MOVES}, 0
        KEY     'x'
        KEY     'm'
        KEY     'm'
        KEY     'x'
        EXPECT  {store + MARK}, BUILT_IN + 1
        KEY     'x'
        EXPECT  {store + MARK}, BUILT_IN
        EXPECT  level, 3
        ldx     #LEVEL_SIZE - 1
@back:
        lda     built_in + 3 * LEVEL_SIZE,x
        cmp     store + MARK + 1 + 3 * LEVEL_SIZE,x
        bne     @not_back
        lda     built_in + (BUILT_IN - 1) * LEVEL_SIZE,x
        cmp     store + MARK + 1 + (BUILT_IN - 1) * LEVEL_SIZE,x
        bne     @not_back
        dex
        bpl     @back
        bmi     @all_back
@not_back:
        jmp     @not_moved
@all_back:

        ; The last one away: the one before it is the last.
        lda     #BUILT_IN - 1
        jsr     start_level
        EXPECT  state, EDITING
        KEY     'x'
        KEY     'x'
        EXPECT  level, BUILT_IN - 2

        ; As many as fit, and no more.
        ldx     #LEVELS_MAX - BUILT_IN + 1
@fill:
        txa
        pha
        KEY     'i'
        pla
        tax
        dex
        bne     @fill
        EXPECT  {store + MARK}, LEVELS_MAX
        EXPECT  level, LEVELS_MAX - 1
        KEY     'i'
        EXPECT  {store + MARK}, LEVELS_MAX
        EXPECT  message, t_full

        ; Its number of moves, from none on.
        KEY     '-'
        KEY     '+'
        KEY     '+'
        KEY     '+'
        EXPECT  {store + MARK + 1 + (LEVELS_MAX - 1) * LEVEL_SIZE + LEVEL_MOVES}, 3
        KEY     '-'
        KEY     '-'
        EXPECT  {store + MARK + 1 + (LEVELS_MAX - 1) * LEVEL_SIZE + LEVEL_MOVES}, 1

        ; Ending: asked twice while not saved.
        lda     #CM_VALID
        jsr     valid
        bcs     @wrong
        lda     #CM_QUIT
        jsr     valid
        bcc     @wrong
        lda     #CM_QUIT
        jsr     valid
        bcs     @wrong
        KEY     '1'                     ; changed since: asked again
        lda     #CM_QUIT
        jsr     valid
        bcs     @right
@wrong:
        inc     t_check
        jmp     t_fail
@right:

        ; Saved: all that there is; no key counts and it does not end
        ; meanwhile. A failure leaves it not saved.
        KEY     's'
        EXPECT  state, SAVING
        EXPECT  t_writes, 1
        EXPECT  {file + RQ_LENGTH}, <STORE_SIZE
        EXPECT  {file + RQ_LENGTH + 1}, >STORE_SIZE
        KEY     's'
        EXPECT  t_writes, 1
        lda     #CM_QUIT
        jsr     valid
        bcs     @not_yet
        jmp     @wrong
@not_yet:
        lda     #IO_FULL
        sta     file + RQ_ERROR
        SEND    EV_BROADCAST, CM_IO_DONE, 0, 0
        EXPECT  state, EDITING
        EXPECT  changed, 1
        EXPECT  message, t_failed
        KEY     's'
        lda     #IO_OK
        sta     file + RQ_ERROR
        SEND    EV_BROADCAST, CM_IO_DONE, 0, 0
        EXPECT  changed, 0
        EXPECT  message, t_saved
        lda     #CM_QUIT
        jsr     valid
        bcc     @may_end
        jmp     @wrong
@may_end:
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
t_written:
        inc     t_writes
        rts
t_quit:
        inc     t_quits
        rts
t_pointer:
        sta     t_shown
        rts
t_upper:
        cmp     #'a'
        bcc     @is
        cmp     #'z' + 1
        bcs     @is
        and     #<~$20
@is:
        rts

; A sum over the level's board in the store.
t_board_sum:
        jsr     level_at
        jsr     at_board
        ldy     #BOARD_SIZE - 1
        lda     #0
@byte:
        asl     a
        adc     #0
        eor     (ptr),y
        dey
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
built_in    = t_file + MARK + 1
        .assert * - built_in = BUILT_IN * LEVEL_SIZE, error

