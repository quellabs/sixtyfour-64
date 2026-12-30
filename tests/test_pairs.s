; Unit test of Pairs (apps/pairs.s, assembled in whole), run under sim65,
; with stand-ins for the desktop's routines. The characters clear of the
; menu bar's and the words'; every card drawn where it is pressed; deals of
; all sizes with two of each picture; pairs, and cards turned back by the
; timer or a press; two players, a win and a draw; what the
; computer knows and how it chooses; whole games against it at each level;
; nothing written past the program's memory.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/pairs.s"
        .include "sounds.inc"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "BSS"

t_guard:    .res 16             ; right after the program's
t_check:    .res 1
t_frames:   .res 1              ; the timer's
t_waits:    .res 1              ; frames waited for
t_games:    .res 1
t_count:    .res 1
t_turns:    .res 1
t_used:     .res 256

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
.macro TICK
        SEND    EV_BROADCAST, CM_TIMER, 1, 0
.endmacro
.macro SAYS string
        .local  text, next, on
        inc     t_check
        ldx     #.strlen(string) - 1
next:   lda     STATUS + RESULT_X,x
        eor     #REVERSED
        cmp     text,x
        beq     :+
        jmp     t_fail
:       dex
        bpl     next
        lda     STATUS + RESULT_X + .strlen(string) ; the next, or beyond the row
        .if .strlen(string) < 13
        cmp     #CH_TABLE
        beq     on
        jmp     t_fail
        .endif
on:
        .pushseg
        .rodata
text:   .byte   string
        .popseg
.endmacro
; A press on a cell of the screen.
.macro PRESS xx, yy
        SEND    EV_MOUSE_DOWN, xx, yy, BUTTON_LEFT
.endmacro
; One on a card of the small board, 4 across.
.macro CARD n
        PRESS   10 + 5 * ((n) .mod 4) + 4, BOARD_Y + 2 + 5 * ((n) / 4)
.endmacro
; Cells of its cards: the first of card 0's and of card 4's nine inside, and
; the colour of card 1's corner.
INSIDE_0    = AT_SMALL + COLUMNS + 1
INSIDE_4    = AT_SMALL + (CARD_CELLS + 1) * COLUMNS + 1
CORNER_1    = AT_SMALL + CARD_CELLS + TO_COLOR

_main:
        lda     #0
        sta     t_check
        sta     ticks
        sta     t_waits
        ldx     #15
        lda     #$A5
@guard:
        sta     t_guard,x
        dex
        bpl     @guard
        STAND_IN clear_event, t_clear
        STAND_IN frame_wait, t_wait
        STAND_IN timer_set, t_timer
        HEAR_SOUNDS
        lda     #50
        sta     FRAME_RATE

        ; The characters: none that is kept or in a word is touched, and all
        ; the game's are different.
        ldx     #0
        txa
@none:
        sta     t_used,x
        inx
        bne     @none
        jsr     make_shapes
        ldx     #CODES
@pictures:
        ldy     codes - 1,x
        lda     t_used,y
        clc
        adc     #1
        sta     t_used,y
        dex
        bne     @pictures
        inc     t_check
@once:
        lda     t_used,x
        cmp     #2
        bcs     @bad
        inx
        bne     @once
        ldx     #KEPT
@kept:
        ldy     t_kept - 1,x
        lda     t_used,y
        bne     @bad
        dex
        bne     @kept
        ldx     #WORDS_SIZE
@word:
        lda     words - 1,x
        ora     #REVERSED
        tay
        lda     t_used,y
        bne     @bad
        dex
        bne     @word
        ldx     #TEXTS_SIZE
@result:
        lda     texts - 1,x
        ora     #REVERSED
        tay
        lda     t_used,y
        bne     @bad
        dex
        bne     @result
        ldx     #9
@digit:
        lda     t_used + ('0' | REVERSED),x
        bne     @bad
        dex
        bpl     @digit
        bmi     @shapes
@bad:
        jmp     t_fail
        ; The first rim, a line of the apple's stem, the boat's keel.
@shapes:
        EXPECT  CHARSET + 8 * SHAPE_FIRST + 2, $E0
        ldx     codes + RIM_SHAPES + 1
        jsr     t_shape
        ldy     #5
        jsr     t_line
        EXPECT  t_count, STEM
        ldx     codes + CODES - 1
        jsr     t_shape
        ldy     #7
        jsr     t_line
        EXPECT  t_count, KEEL

        ; Each size: where the cards are, then deals.
        lda     #0
        sta     mode
        ldx     #W_NEW - 1
@size:
        jsr     word_chosen
        EXPECT  t_frames, 0
        jsr     t_places
        lda     #20
        sta     t_games
@deal:
        jsr     new_game
        jsr     t_deal
        dec     t_games
        bne     @deal
        ldx     size
        dex
        cpx     #W_SIZES
        bcs     @size
        EXPECT  size, W_SIZES

        ; The words and the keys.
        PRESS   3, WORDS_Y
        EXPECT  size, W_SIZES + 1
        PRESS   10, WORDS_Y
        EXPECT  size, W_SIZES + 2
        PRESS   11, WORDS_Y             ; "pairs"
        EXPECT  size, W_SIZES + 2
        PRESS   2, WORDS_Y
        EXPECT  size, W_SIZES + 0
        PRESS   39, WORDS_Y
        EXPECT  mode, TWO
        PRESS   19, WORDS_Y + 1         ; "Computer:"
        EXPECT  mode, TWO
        PRESS   20, WORDS_Y + 1
        EXPECT  mode, EASY
        PRESS   39, WORDS_Y + 1
        EXPECT  mode, EASY + 2
        PRESS   3, 1                    ; the free row
        EXPECT  size, W_SIZES + 0
        PRESS   20, WORDS_Y
        EXPECT  mode, ALONE
        EXPECT  size, W_SIZES + 0
        KEY     'H'
        EXPECT  mode, EASY + 2
        KEY     'm'
        EXPECT  mode, EASY + 1
        KEY     '3'
        EXPECT  size, W_SIZES + 2
        KEY     '4'
        EXPECT  size, W_SIZES + 2
        KEY     '1'
        KEY     'a'
        EXPECT  size, W_SIZES + 0
        EXPECT  mode, ALONE
        lda     #OVER
        sta     state
        PRESS   10, WORDS_Y + 1
        EXPECT  state, OVER
        PRESS   9, WORDS_Y + 1
        EXPECT  state, FIRST

        ; Alone: cards 0 and 1 are the same, 2 and 3, and so on.
        jsr     t_known
        QUIET
        lda     #0
        sta     t_waits
        CARD    0
        EXPECT  state, SECOND
        EXPECT  open, UP
        EXPECT  t_waits, 4 * TURN_FRAMES
        EXPECT  t_frames, 0
        SOUNDS  s_turn
        lda     codes + RIM_SHAPES      ; picture 0's first character
        eor     INSIDE_0
        sta     t_count
        EXPECT  t_count, 0
        CARD    0                       ; again: nothing
        EXPECT  state, SECOND
        CARD    1
        EXPECT  state, FIRST
        EXPECT  open, COLOR_BLUE
        EXPECT  open + 1, COLOR_BLUE
        EXPECT  left, 5
        EXPECT  player, 0
        SOUNDS  s_turn, s_pair
        lda     CORNER_1
        and     #$0F
        sta     t_count
        EXPECT  t_count, COLOR_BLUE
        CARD    1                       ; found: nothing
        EXPECT  state, FIRST
        CARD    2
        CARD    4
        EXPECT  state, SHOWN
        EXPECT  t_frames, 75
        QUIET
        TICK
        EXPECT  state, FIRST
        EXPECT  open + 2, DOWN
        EXPECT  open + 4, DOWN
        EXPECT  t_frames, 0
        EXPECT  INSIDE_4, CH_BACK
        SOUNDS  s_back
        CARD    2
        CARD    4
        CARD    4                       ; on one of them: back, no more
        EXPECT  state, FIRST
        EXPECT  open + 4, DOWN
        CARD    2
        CARD    4
        CARD    3                       ; on another: that one is next
        EXPECT  state, SECOND
        EXPECT  open + 2, DOWN
        EXPECT  open + 3, UP
        SEND    EV_MOUSE_MOVE, 10 + 5 * 2, BOARD_Y + 2, 0
        KEY     ' '
        EXPECT  open + 2, COLOR_BLUE
        CARD    4
        CARD    5
        CARD    6
        CARD    7
        CARD    8
        CARD    9
        CARD    10
        QUIET
        CARD    11
        EXPECT  state, OVER
        EXPECT  t_frames, 0
        SOUNDS  s_turn, s_won
        CARD    0
        EXPECT  state, OVER
        ; Its row has only how it ended.
        inc     t_check
        ldx     #2 * FIELD_W
@empty:
        lda     STATUS,x
        cmp     #CH_TABLE
        bne     @told
        dex
        bpl     @empty
        lda     STATUS + RESULT_X
        cmp     #'A' | REVERSED
        beq     @alone
@told:
        jmp     t_fail
@alone:

        ; Two players.
        KEY     't'
        jsr     t_known
        EXPECT  score + 1, 0
        CARD    0
        CARD    2
        TICK
        EXPECT  player, 1
        EXPECT  state, FIRST
        EXPECT  t_frames, 0
        CARD    0
        CARD    1
        EXPECT  player, 1
        EXPECT  score, 0
        EXPECT  score + 1, 1
        EXPECT  open, COLOR_RED
        jsr     t_all
        SAYS    "Player 2 wins"
        EXPECT  player, 1
        jsr     t_known
        jsr     t_all
        SAYS    "Player 1 wins"
        EXPECT  score, 6
        jsr     t_known
        CARD    0
        CARD    1
        CARD    2
        CARD    3
        CARD    4
        CARD    5
        CARD    6
        CARD    8
        TICK
        jsr     t_all
        EXPECT  score, 3
        EXPECT  score + 1, 3
        SAYS    "Draw"

        ; The computer: it knows what was turned, and takes a pair of that.
        KEY     'h'
        jsr     t_known
        CARD    0
        CARD    2
        EXPECT  known, 1
        EXPECT  known + 1, 0
        EXPECT  known + 2, 1
        TICK
        EXPECT  player, 1
        EXPECT  t_frames, 25
        EXPECT  known, 1                ; hard forgets nothing
        CARD    0                       ; not the player's turn
        EXPECT  open, DOWN
        lda     #1
        sta     known + 6
        sta     known + 7
        TICK
        EXPECT  state, SECOND
        EXPECT  t_frames, 50
        EXPECT  first, 6
        TICK
        EXPECT  open + 6, COLOR_RED
        EXPECT  score + 1, 1
        EXPECT  t_frames, 25            ; it goes on
        ; Its first is one it does not know; one it does know matches.
        lda     #1
        ldx     #11
@know:
        sta     known,x
        dex
        bpl     @know
        lda     #0
        sta     known + 1
        sta     known + 3
        sta     known + 5
        sta     known + 9
        sta     known + 11
        TICK
        lda     first
        and     #1
        sta     t_count
        EXPECT  t_count, 1
        TICK
        EXPECT  score + 1, 2
        QUIET
        TICK                            ; and so to the end
        TICK
        TICK
        TICK
        TICK
        TICK
        QUIET
        TICK
        TICK
        EXPECT  state, OVER
        SAYS    "Computer wins"
        EXPECT  score + 1, 6

        ; Whole games at each level, all sizes, against a player who only
        ; guesses.
        ldx     #EASY
@level:
        jsr     word_chosen
        ldx     #W_NEW - 1
@larger:
        jsr     word_chosen
        lda     #3
        sta     t_games
@game:
        jsr     new_game
        jsr     t_play
        dec     t_games
        bne     @game
        ldx     size
        dex
        cpx     #W_SIZES
        bcs     @larger
        ldx     mode
        inx
        cpx     #MODES
        bne     @level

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

; Points r1 at character X's shape; gives its line Y in t_count.
t_shape:
        stx     r1
        lda     #>CHARSET / 8
        .repeat 3
        asl     r1
        rol     a
        .endrepeat
        sta     r1 + 1
        rts
t_line:
        lda     (r1),y
        sta     t_count
        rts

t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Fails unless each card is drawn over the 25 cells it is pressed on.
; ------------------------------------------------------------------------
t_places:
        inc     t_check
        ldx     #CARDS
        lda     #0
@clear:
        sta     t_used - 1,x
        dex
        bne     @clear
        stx     row
        lda     #<SCREEN
        sta     r0
        lda     #>SCREEN
        sta     r0 + 1
@row:
        lda     #0
        sta     column
@cell:
        jsr     card_at
        cpx     #NO_CARD
        beq     @next
        cpx     cards
        bcs     t_fail
        inc     t_used,x
        ldy     column
        lda     #0
        sta     (r0),y
        lda     #L_FRONT
        sta     look
        jsr     draw_card
        ldy     column
        lda     (r0),y
        beq     t_fail
@next:
        inc     column
        lda     column
        cmp     #COLUMNS
        bne     @cell
        lda     r0
        clc
        adc     #COLUMNS
        sta     r0
        bcc     @same
        inc     r0 + 1
@same:
        inc     row
        lda     row
        cmp     #ROWS + 1
        bne     @row
        ldx     cards
@all:
        lda     t_used - 1,x
        cmp     #CARD_CELLS * CARD_CELLS
        bne     @bad
        dex
        bne     @all
        rts
@bad:
        jmp     t_fail

; ------------------------------------------------------------------------
; Fails unless there are two of each picture dealt.
; ------------------------------------------------------------------------
t_deal:
        inc     t_check
        ldx     #PICTURES
        lda     #0
@clear:
        sta     t_used - 1,x
        dex
        bne     @clear
        ldx     cards
@card:
        ldy     picture - 1,x
        cpy     #PICTURES
        bcs     @bad
        lda     t_used,y
        clc
        adc     #1
        sta     t_used,y
        dex
        bne     @card
        ldy     #0
        ldx     #PICTURES
@picture:
        lda     t_used - 1,x
        beq     @none
        iny
        cmp     #2
        bne     @bad
@none:
        dex
        bne     @picture
        cpy     left
        bne     @bad
        rts
@bad:
        jmp     t_fail

; ------------------------------------------------------------------------
; A new small game, card n with picture n / 2.
; ------------------------------------------------------------------------
t_known:
        jsr     new_game
        ldx     #11
@card:
        txa
        lsr     a
        sta     picture,x
        dex
        bpl     @card
        rts

; ------------------------------------------------------------------------
; Turns all the pairs left of such a game, in order.
; ------------------------------------------------------------------------
t_all:
        ldx     #0
@card:
        stx     t_count
        lda     open,x
        bne     @next
        jsr     turn_up
@next:
        ldx     t_count
        inx
        cpx     #12
        bne     @card
        rts

; ------------------------------------------------------------------------
; Plays a game against the computer to its end, guessing. Fails when it
; does not end, or not all is found.
; ------------------------------------------------------------------------
t_play:
        inc     t_check
        lda     #250
        sta     t_turns
@move:
        lda     state
        cmp     #OVER
        beq     @over
        cmp     #SHOWN
        beq     @differ
        jsr     is_computer
        bcs     @tick
@guess:
        jsr     random_card
        lda     open,x
        bne     @guess
        jsr     turn_up
        jmp     @move
@differ:
        dec     t_turns                 ; turns without a pair
        beq     @bad
@tick:
        lda     t_frames
        beq     @bad
        jsr     tick
        jmp     @move
@over:
        lda     score
        clc
        adc     score + 1
        ldy     size
        asl     a
        cmp     of_size,y
        bne     @bad
        ldx     cards
@card:
        lda     open - 1,x
        cmp     #FOUND
        bcc     @bad
        dex
        bne     @card
        rts
@bad:
        jmp     t_fail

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
t_wait:                                 ; as the kernel's, keeps nothing
        inc     t_waits
        lda     #$EE
        tax
        tay
        rts

        .segment "RODATA"

STEM        = %00010000
KEEL        = %11110000

; What the menu bar and its menu are drawn with (sdk/window.inc).
t_kept:     .byte " Quit", CH_SYSTEM, CH_CBM
            .byte ' ' | REVERSED, 'Q' | REVERSED, 'u' | REVERSED, 'i' | REVERSED
            .byte 't' | REVERSED, CH_SYSTEM | REVERSED, CH_CBM | REVERSED
            .byte CH_HLINE, CH_VLINE, CH_TOPLEFT, CH_TOPRIGHT, CH_BOTTOMLEFT
            .byte CH_BOTTOMRIGHT
KEPT        = * - t_kept
