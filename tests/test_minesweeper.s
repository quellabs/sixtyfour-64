; Unit test of Minesweeper (apps/minesweeper.s, assembled in whole), run
; under sim65, with stand-ins for the desktop's routines. The characters
; clear of the menu bar's; every field drawn where it is pressed; boards of
; all sizes with the right mines and numbers, the first field free of them;
; a piece opened up to its numbers and no further; flags; the fields around
; a number; a game won and one lost; the seconds; nothing written past the
; board.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/minesweeper.s"
        .include "sounds.inc"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "BSS"

t_guard:    .res 16             ; right after the program's
t_check:    .res 1
t_frames:   .res 1              ; the timer's
t_games:    .res 1
t_first:    .res 1              ; the field opened first
t_field:    .res 1
t_mines:    .res 1
t_covered:  .res 1
t_near:     .res 1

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

; A press on a field of the small board.
.macro PRESS xx, yy, buttons
        SEND    EV_MOUSE_DOWN, 11 + 2 * (xx), BOARD_Y + 2 + 2 * (yy), buttons
.endmacro
.macro KEY code
        SEND    EV_KEY_DOWN, code, 0, 0
.endmacro

; The first field; the others 1 and STRIDE on.
ORIGIN      = cells + FIRST

_main:
        lda     #0
        sta     t_check
        sta     ticks
        ldx     #15
        lda     #$A5
@guard:
        sta     t_guard,x
        dex
        bpl     @guard
        STAND_IN clear_event, t_clear
        STAND_IN timer_set, t_timer
        HEAR_SOUNDS

        ; The characters: the menu bar's 20 and the sizes' are not touched.
        ldx     #0
        lda     #$42
@set:
        .repeat 8, n
        sta     CHARSET + n * $100,x
        .endrepeat
        inx
        bne     @set
        jsr     make_shapes
        ldx     #KEPT - 1
@kept:
        inc     t_check
        lda     t_kept,x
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
        bne     @bad
        dey
        bpl     @row
        dex
        bpl     @kept
        bmi     @sizes
@bad:
        jmp     t_fail

        ; Each size: where fields are, then games.
@sizes:
        lda     #50
        sta     FRAME_RATE
        lda     #SIZES - 1
@size:
        jsr     new_size
        EXPECT  t_frames, 0
        jsr     t_places
        lda     #20
        sta     t_games
@game:
        jsr     new_game
        jsr     t_start
        jsr     t_board
        dec     t_games
        bne     @game
        jsr     t_win
        ldx     size
        dex
        txa
        bpl     @size
        EXPECT  size, 0

        ; The keys and presses for a size and a new game.
        KEY     '3'
        EXPECT  size, 2
        SEND    EV_MOUSE_DOWN, SIZES_X, 2, BUTTON_LEFT
        EXPECT  size, 0
        SEND    EV_MOUSE_DOWN, SIZES_X + SIZES_W - 1, 3, BUTTON_LEFT
        EXPECT  size, 1
        SEND    EV_MOUSE_DOWN, SIZES_X + SIZES_W, 2, BUTTON_LEFT
        EXPECT  size, 1
        SEND    EV_MOUSE_DOWN, SIZES_X - 1, 2, BUTTON_LEFT
        EXPECT  size, 1
        SEND    EV_MOUSE_DOWN, SIZES_X, 1, BUTTON_LEFT  ; the free row
        EXPECT  size, 1
        KEY     '4'
        EXPECT  size, 1
        KEY     '1'
        EXPECT  size, 0
        lda     #LOST
        sta     state
        SEND    EV_MOUSE_DOWN, FACE_X, 4, BUTTON_LEFT
        EXPECT  state, READY
        lda     #LOST
        sta     state
        SEND    EV_MOUSE_DOWN, FACE_X + FACE_W, 4, BUTTON_LEFT
        EXPECT  state, LOST
        KEY     'N'
        EXPECT  state, READY

        ; A board known: mines at (0, 0) and (2, 0), running.
        jsr     t_known
        QUIET
        PRESS   1, 1, BUTTON_LEFT
        EXPECT  ORIGIN + STRIDE + 1, OPEN | 2
        EXPECT  left, 9 * 9 - 2 - 1
        SOUNDS  s_open
        PRESS   0, 0, BUTTON_RIGHT
        EXPECT  ORIGIN, MINE | FLAG
        EXPECT  flags, 1
        EXPECT  digits + 2, 9
        EXPECT  digits + 1, 0
        SOUNDS  s_flag
        PRESS   0, 0, BUTTON_LEFT               ; a flag: not opened
        EXPECT  ORIGIN, MINE | FLAG
        PRESS   1, 1, BUTTON_LEFT | BUTTON_DOUBLE       ; one flag short
        EXPECT  ORIGIN + 1, 2
        NO_SOUND
        PRESS   2, 0, BUTTON_RIGHT
        EXPECT  flags, 2
        QUIET
        PRESS   1, 1, BUTTON_LEFT               ; no double click
        EXPECT  ORIGIN + 1, 2
        PRESS   1, 1, BUTTON_LEFT | BUTTON_DOUBLE
        EXPECT  ORIGIN + 1, OPEN | 2
        EXPECT  state, WON                      ; the rest has no mine
        EXPECT  left, 0
        SOUNDS  s_piece, s_won
        EXPECT  t_frames, 0
        PRESS   2, 0, BUTTON_RIGHT              ; it is over
        EXPECT  ORIGIN + 2, MINE | FLAG

        ; The same with the keys, a wrong flag, and lost.
        jsr     t_known
        SEND    EV_MOUSE_MOVE, 11 + 2, BOARD_Y + 2 + 2, 0
        KEY     ' '
        EXPECT  ORIGIN + STRIDE + 1, OPEN | 2
        SEND    EV_MOUSE_MOVE, 11 + 3, BOARD_Y + 2 + 1, 0      ; (1, 0)
        KEY     'f'
        EXPECT  ORIGIN + 1, FLAG | 2
        QUIET
        KEY     'F'
        EXPECT  ORIGIN + 1, 2
        EXPECT  flags, 0
        SOUNDS  s_no_flag
        KEY     'f'
        SEND    EV_MOUSE_MOVE, 11, BOARD_Y + 2, 0
        KEY     'f'
        SEND    EV_MOUSE_MOVE, 11 + 2, BOARD_Y + 2 + 2, 0
        QUIET
        KEY     ' '
        EXPECT  state, LOST
        SOUNDS  s_boom, s_thud
        EXPECT  ORIGIN + 2, OPEN | MINE
        lda     TABLE + (BOARD_Y + 1) * COLUMNS + 11 + 4
        eor     field_chars + 4 * T_BOOM
        sta     t_near
        EXPECT  t_near, 0
        lda     TABLE + (BOARD_Y + 1) * COLUMNS + 11 + 2
        eor     field_chars + 4 * T_WRONG
        sta     t_near
        EXPECT  t_near, 0

        ; The seconds.
        jsr     new_game
        lda     #50
        sta     FRAME_RATE
        SEND    EV_BROADCAST, CM_TIMER, 49, 0
        EXPECT  seconds + 2, 0
        SEND    EV_BROADCAST, CM_TIMER, 1, 0
        EXPECT  seconds + 2, 1
        SEND    EV_BROADCAST, CM_TIMER, 255, 0
        EXPECT  seconds + 2, 6
        EXPECT  frames, 5
        SEND    EV_BROADCAST, CM_TIMER, 255, 0
        EXPECT  seconds + 2, 1
        EXPECT  seconds + 1, 1
        EXPECT  frames, 10
        lda     #9
        sta     seconds
        sta     seconds + 1
        lda     #8
        sta     seconds + 2
        SEND    EV_BROADCAST, CM_TIMER, 200, 0
        EXPECT  seconds, 9
        EXPECT  seconds + 1, 9
        EXPECT  seconds + 2, 9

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

; ------------------------------------------------------------------------
; Fails unless a field is drawn over the cells it is pressed on, and there
; are as many cells with one as there should be.
; ------------------------------------------------------------------------
t_places:
        inc     t_check
        lda     #0
        sta     t_mines                 ; the cells, by 4
        sta     t_covered
        sta     row
@row:
        lda     #0
        sta     column
@cell:
        jsr     field_at
        txa
        beq     @next
        lda     cells,x
        bmi     t_fail
        inc     t_covered
        lda     t_covered
        and     #3
        bne     @counted
        inc     t_mines
@counted:
        jsr     t_point
        lda     #0
        ldy     column
        sta     (r0),y
        jsr     draw_field
        jsr     t_point
        ldy     column
        lda     (r0),y
        beq     t_fail
@next:
        inc     column
        lda     column
        cmp     #COLUMNS
        bne     @cell
        inc     row
        lda     row
        cmp     #ROWS
        bne     @row
        ldy     size
        lda     safe,y
        clc
        adc     mines,y
        cmp     t_mines
        bne     t_fail
        rts

; Points r0 at the table's row.
t_point:
        lda     #<TABLE
        sta     r0
        lda     #>TABLE
        sta     r0 + 1
        ldy     row
@row:
        dey
        bmi     @done
        lda     r0
        clc
        adc     #COLUMNS
        sta     r0
        bcc     @row
        inc     r0 + 1
        bne     @row
@done:
        rts

; ------------------------------------------------------------------------
; Opens a field at random.
; ------------------------------------------------------------------------
t_start:
@again:
        jsr     random
        tax
        lda     cells,x
        bmi     @again
        stx     t_first
        inc     ticks
        lda     #0
        sta     todos
        jsr     lay_mines
        jsr     open_field
        jmp     spread

; ------------------------------------------------------------------------
; Fails unless the board has its mines, none at the first field, the right
; numbers, and open what it should have.
; ------------------------------------------------------------------------
t_board:
        inc     t_check
        ldx     t_first
        lda     cells,x
        cmp     #OPEN                   ; no mine around it
        bne     @bad
        lda     #0
        sta     t_mines
        sta     t_covered
        ldx     #0
@field:
        stx     t_field
        lda     cells,x
        bmi     @next
        lda     #0
        sta     count
        sta     t_near
        lda     #<t_look
        ldy     #>t_look
        jsr     each_around
        ldx     t_field
        lda     cells,x
        and     #COUNT
        cmp     count
        bne     @bad
        lda     cells,x
        and     #MINE
        beq     @free
        inc     t_mines
        lda     cells,x
        and     #OPEN
        bne     @bad
        beq     @next
@free:
        lda     cells,x
        and     #OPEN
        beq     @covered
        lda     t_near                  ; open: by the first, or by one
        bne     @next                   ; around it with no mine near
        cpx     t_first
        beq     @next
@bad:
        jmp     t_fail
@covered:
        inc     t_covered
        lda     t_near
        bne     @bad
@next:
        ldx     t_field
        inx
        bne     @field
        lda     t_covered
        cmp     left
        bne     @bad
        ldy     size
        lda     t_mines
        cmp     mines,y
        bne     @bad
        rts

; Counts field X if it is a mine, and notes one open with none around it.
t_look:
        lda     cells,x
        bmi     @done
        and     #MINE
        beq     @free
        inc     count
@free:
        lda     cells,x
        cmp     #OPEN
        bne     @done
        inc     t_near
@done:
        rts

; ------------------------------------------------------------------------
; Opens all but the mines: won, each with a flag.
; ------------------------------------------------------------------------
t_win:
        inc     t_check
        ldx     #0
@field:
        lda     cells,x
        and     #EDGE | MINE | OPEN
        bne     @next
        stx     t_field
        jsr     open_field
        jsr     spread
        ldx     t_field
@next:
        inx
        bne     @field
        EXPECT  state, WON
        EXPECT  left, 0
        EXPECT  t_frames, 0
        EXPECT  digits + 2, 0
@flag:
        lda     cells,x
        and     #MINE | FLAG
        beq     @flagged
        cmp     #MINE | FLAG
        beq     @flagged
        jmp     t_fail
@flagged:
        inx
        bne     @flag
        rts

; ------------------------------------------------------------------------
; Makes the small board with mines at (0, 0) and (2, 0) only, running.
; ------------------------------------------------------------------------
t_known:
        jsr     new_game
        ldx     #FIRST
        jsr     @mine
        ldx     #FIRST + 2
        jsr     @mine
        lda     #RUNNING
        sta     state
        lda     #9 * 9 - 2
        sta     left
        rts
@mine:
        lda     #MINE
        ora     cells,x
        sta     cells,x
        lda     #<count_mine
        ldy     #>count_mine
        jmp     each_around

; ------------------------------------------------------------------------
; The stand-ins.
; ------------------------------------------------------------------------
t_clear:
        lda     #EV_NOTHING
        sta     event
        rts
t_timer:
        sty     t_frames
        rts

        .segment "RODATA"

; What the menu bar and its menu are drawn with (sdk/window.inc).
t_kept:     .byte " Quit", CH_SYSTEM, CH_CBM
            .byte ' ' | REVERSED, 'Q' | REVERSED, 'u' | REVERSED, 'i' | REVERSED
            .byte 't' | REVERSED, CH_SYSTEM | REVERSED, CH_CBM | REVERSED
            .byte CH_HLINE, CH_VLINE, CH_TOPLEFT, CH_TOPRIGHT, CH_BOTTOMLEFT
            .byte CH_BOTTOMRIGHT
; The sizes' letters.
            .byte "EasyMediumHard"
            .byte 'E' | REVERSED, 'a' | REVERSED, 's' | REVERSED, 'y' | REVERSED
            .byte 'M' | REVERSED, 'e' | REVERSED, 'd' | REVERSED, 'm' | REVERSED
            .byte 'H' | REVERSED, 'r' | REVERSED
KEPT        = * - t_kept
