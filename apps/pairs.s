; Pairs: a full-screen application (screen_take) with characters of its
; own. The cards lie face down, each picture on two of them. Turn two: the
; same, and they are yours and you go on; not, and they are turned back.
;
; Alone; two players; or against the computer, which plays by the same
; rules and knows only the cards that were turned (known). Its level is how
; soon it forgets them: easy soon, medium now and then, hard never.
;
; The mouse, or SPACE for the card under the pointer. What to play and with
; how many pairs are words on the screen, and keys: 1 to 3 the pairs, A
; alone, T two, E, M and H the computer, N a new game.
;
; A card is 5 by 5 cells, its picture the 3 by 3 inside. The paper is the
; cards' white, and the table is drawn in green, so a cell has white and
; one colour. A card found gets a rim in the colour of who found it. One
; that turns is drawn narrower in steps, until it is seen from its side,
; and wider again (turn); nothing else goes on in those 12 frames, and keys
; and clicks wait in the queue.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "charset.inc"
        .include "sound.inc"

COLUMNS         = 40            ; the table, under the menu bar
ROWS            = 24
TABLE           = SCREEN + COLUMNS
TO_COLOR        = COLOR_RAM - SCREEN

PICTURES        = 16
CARDS           = 2 * PICTURES  ; at most
CARD_CELLS      = 5             ; its width and height
NO_CARD         = $FF

; What a card is (open): face down, face up, or found: then the colour of
; who found it.
DOWN            = 0
UP              = 1
FOUND           = 2             ; and up

; What is waited for.
FIRST           = 0             ; a first card
SECOND          = 1             ; a second
SHOWN           = 2             ; two that differ are seen for a while
OVER            = 3

; How a card is drawn: its side, and how wide.
L_BACK          = 0
L_BACK_HALF     = 1
L_THIN          = 2
L_FRONT_HALF    = 3
L_FRONT         = 4
TURN_FRAMES     = 3             ; for each step

; What a column of a card is made of; K_INSIDE and up its picture's three.
; Up to K_INSIDE they are the order of the characters from SHAPE_FIRST on.
K_LEFT          = 0
K_RIGHT         = 1
K_THIN          = 2
K_INSIDE        = 3
K_GAP           = $FF           ; the table

; The screen's rows, and the columns of the third.
WORDS_Y         = 2             ; two rows to choose from
STATUS_Y        = 4
BOARD_Y         = 5
FIELD_W         = 13            ; a player's name and pairs
RESULT_X        = 2 * FIELD_W + 1
STATUS          = SCREEN + STATUS_Y * COLUMNS

; The characters: those of the cards' rims and back, and which are free
; (free_codes). The words need the capitals, small letters, digits and colon
; reversed.
RIM_SHAPES      = 12
SHAPE_FIRST     = 128
SHAPE_TOP       = SHAPE_FIRST
SHAPE_MIDDLE    = SHAPE_FIRST + 4
SHAPE_BOTTOM    = SHAPE_FIRST + 8
CH_BACK         = SHAPE_MIDDLE + K_INSIDE
CH_TABLE        = ' ' | REVERSED
CODES           = RIM_SHAPES + PICTURES * 9

COLOR_RED       = 2
COLOR_PURPLE    = 4
COLOR_GREEN     = 5
COLOR_ORANGE    = 8
COLOR_BROWN     = 9
COLOR_DARKGREY  = 11
COLOR_LIGHTGREY = 15

; The players' colours: INK makes A, 0 or 1, one's.
.macro INK
        asl     a
        asl     a
        eor     #COLOR_BLUE
        .assert COLOR_BLUE .bitxor 4 = COLOR_RED, error
.endmacro

; Zero page, within one call only.
screen_ptr      = PROGRAM_ZP
color_ptr       = PROGRAM_ZP + 2

        .segment "TAG"

        APPLICATION 1, init, quit, "PAIRS"

        .segment "DATA"

window:     FULL_WINDOW window_class
table:      VIEW table_class, 0, 0, COLUMNS, ROWS, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_MOUSE_MOVE | EV_KEY_DOWN | EV_BROADCAST

seed:       .word $1D57         ; never 0
size:       .byte W_SIZES + 1   ; the words chosen
mode:       .byte ALONE

        .include "pairs.inc"            ; the pictures

; The shapes are needed once, by make_shapes: then these lie there. It
; writes codes itself, each after the shape that starts 8 times as far.
codes       = shapes            ; the characters of the rims and pictures
picture     = codes + CODES     ; each card's
open        = picture + CARDS   ; DOWN, UP, or the colour of who found it
known       = open + CARDS      ; not 0: the computer remembers it
state       = known + CARDS
player      = state + 1         ; whose turn it is: 0 or 1; 2 after a draw
score       = player + 1        ; the pairs of each
DEALT       = score + 2 - open  ; from open on: 0 in a new game
cards       = score + 2         ; how many lie there
left        = cards + 1         ; pairs not found
first       = left + 1          ; the two cards turned; the same one twice
second      = first + 1         ; while there is one
look_step   = second + 1        ; turn's: 1, or -1 to turn them down
rim         = look_step + 1     ; draw_card's: the colour of the rim,
inside      = rim + 1           ; the picture's first in codes, for a row,
kind_at     = inside + 1        ; its columns in kinds,
shape       = kind_at + 1       ; and its row's SHAPE_
count       = shape + 1         ; draw_status's: the player,
name        = count + 1         ; the text for how it ended,
ink         = name + 1          ; and the colour
        .assert ink < picture_inks, error
        .assert DEALT <= 128, error

        .segment "RODATA"

table_class:
        .word   draw_all, handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

; The words to choose from, their keys, and where each is, from the
; screen's first cell: the modes, the sizes, a new game.
ALONE           = 0
TWO             = 1
EASY            = 2             ; and medium, hard: the computer is player 1
MODES           = 5
W_SIZES         = MODES
SIZES           = 3
W_NEW           = W_SIZES + SIZES
words:      .byte " 6  12  16  pairs    Alone  Two players "
            .byte " New game  Computer: easy  medium  hard "
WORDS_SIZE      = * - words
        .assert WORDS_SIZE = 2 * COLUMNS, error
WORDS_1         = WORDS_Y * COLUMNS
WORDS_2         = WORDS_1 + COLUMNS
word_keys:  .byte "atemh123n"
word_from:  .byte WORDS_1 + 20, WORDS_1 + 27, WORDS_2 + 20, WORDS_2 + 26, WORDS_2 + 34
            .byte WORDS_1, WORDS_1 + 3, WORDS_1 + 7
            .byte WORDS_2
word_to:    .byte WORDS_1 + 27, WORDS_1 + 40, WORDS_2 + 26, WORDS_2 + 34, WORDS_2 + 40
            .byte WORDS_1 + 3, WORDS_1 + 7, WORDS_1 + 11
            .byte WORDS_2 + 10

; The three sizes, by their words: the cards, those across, and where the
; first one is (tops: the row before, for card_at).
AT_SMALL        = SCREEN + (BOARD_Y + 2) * COLUMNS + 10
AT_MIDDLE       = SCREEN + BOARD_Y * COLUMNS + 5
AT_LARGE        = SCREEN + BOARD_Y * COLUMNS
of_size     = * - W_SIZES
            .byte 12, 24, 32
across      = * - W_SIZES
            .byte 4, 6, 8
lefts       = * - W_SIZES
            .byte 10, 5, 0
tops        = * - W_SIZES
            .byte BOARD_Y + 2 - 1, BOARD_Y - 1, BOARD_Y - 1
at_low      = * - W_SIZES
            .byte <AT_SMALL, <AT_MIDDLE, <AT_LARGE
at_high     = * - W_SIZES
            .byte >AT_SMALL, >AT_MIDDLE, >AT_LARGE

; How many of 256 times the computer forgets a card, each time two are
; turned back, by its level.
forget      = * - EASY
            .byte 90, 24, 0

; The third row's texts (put_text): the last character of each reversed.
; First the names, of two players and against the computer.
.macro TEXT string
        .repeat .strlen(string) - 1, n
        .byte   .strat(string, n)
        .endrepeat
        .byte   .strat(string, .strlen(string) - 1) | REVERSED
.endmacro
texts:      TEXT "Player 1"
            TEXT "Player 2"
T_YOU       = * - texts
            TEXT "You     "
            TEXT "Computer"
T_WINS      = * - texts
            TEXT " wins"
T_WHOLE     = * - texts         ; from here on: all there is to say
T_YOU_WIN   = * - texts
            TEXT "You win"
T_DRAW      = * - texts
            TEXT "Draw"
T_FOUND     = * - texts
            TEXT "All found"
TEXTS_SIZE  = * - texts

; A card's five columns, one way of drawing after the other, and where each
; starts, by L_.
kinds:      .byte K_LEFT, K_INSIDE, K_INSIDE + 1, K_INSIDE + 2, K_RIGHT
HALF        = * - kinds
            .byte K_GAP, K_LEFT, K_INSIDE + 1, K_RIGHT      ; and a K_GAP
THIN        = * - kinds
            .byte K_GAP, K_GAP, K_THIN, K_GAP, K_GAP
look_kinds: .byte 0, HALF, THIN, HALF, 0

; Its five rows.
row_shapes: .byte SHAPE_TOP, SHAPE_MIDDLE, SHAPE_MIDDLE, SHAPE_MIDDLE, SHAPE_BOTTOM

; The characters that are free, for the shapes in their order: a first one
; and how many.
free_codes: .byte SHAPE_FIRST, 23
            .byte 7, 16
            .byte 33, 48
            .byte 82, 23
            .byte 106, 10
            .byte 118, 10
            .byte 161, 15
            .byte 197, 9
            .byte 218, 2
FREE_CODES      = * - free_codes
        .assert 23 + 16 + 48 + 23 + 10 + 10 + 15 + 9 + 2 = CODES, error

; The sounds: a card turned, two turned back, a pair, the last one, the
; computer's last one when it wins.
s_turn:     EFFECT  10, $00, $F0, 0, 0
            STEP    1, WAVE_NOISE, NOTE_G6, 0
            STEP    1, WAVE_TRIANGLE, NOTE_C6 | NOTE_TIED, 0
            EFFECT_END
s_back:     EFFECT  10, $06, $00, 0, 0
            STEP    4, WAVE_TRIANGLE, NOTE_E4, 0
            STEP    7, WAVE_TRIANGLE, NOTE_C4 | NOTE_TIED, 0
            EFFECT_END
s_pair:     EFFECT  20, $08, $00, 0, 0
            STEP    5, WAVE_TRIANGLE, NOTE_G5, 0
            STEP    12, WAVE_TRIANGLE, NOTE_C6, 0
            EFFECT_END
s_won:      EFFECT  50, $09, $00, $40, 12
            STEP    6, WAVE_PULSE, NOTE_C5, 0
            STEP    6, WAVE_PULSE, NOTE_E5, 0
            STEP    6, WAVE_PULSE, NOTE_G5, 0
            STEP    30, WAVE_PULSE, NOTE_C6, 0
            EFFECT_END
s_lost:     EFFECT  50, $09, $00, $40, 12
            STEP    9, WAVE_PULSE, NOTE_G4, 0
            STEP    9, WAVE_PULSE, NOTE_E4, 0
            STEP    30, WAVE_PULSE, NOTE_C4, 0
            EFFECT_END

        .segment "BSS"

column:     .res 1              ; where the pointer is, on the screen
row:        .res 1
look:       .res 1              ; turn's and draw_card's: L_
card:       .res 1              ; draw_card's and partner's
line:       .res 1              ; scratch
place:      .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Ends it: the system does all there is to do.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Starts it: takes the screen, makes the characters and deals. The event
; loop draws it.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        pha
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
        pla
        tay
        lda     #<window
        ldx     #>window
        jsr     screen_take
        bcs     quit

        jsr     sound_find
        jsr     make_shapes
        lda     #COLOR_BLACK            ; the pointer: white is the cards'
        sta     VIC_SPR0_COLOR
        lda     #COLOR_GREEN
        sta     VIC_BORDER
        lda     #COLOR_WHITE
        sta     VIC_PAPER
        ; fall through

; ------------------------------------------------------------------------
; Deals the cards for a new game of size and mode, face down: pictures
; chosen at random, two of each, in random places.
; ------------------------------------------------------------------------
deal:
        lda     ticks                   ; the moment into the random numbers
        eor     seed
        ora     #1                      ; 0 would stay 0
        sta     seed
        lda     VIC_RASTER
        eor     seed + 1
        sta     seed + 1
        ldx     #DEALT - 1
        lda     #0
        .assert FIRST = 0 && DOWN = 0, error
@clear:
        sta     open,x
        dex
        bpl     @clear
        ldy     size
        lda     of_size,y
        sta     cards
        lsr     a
        sta     left

        ; The pictures: from any one, an odd number on each time, which
        ; meets all before one comes again.
        jsr     random
        ora     #1
        sta     place
        jsr     random
        ldx     cards
@two:
        clc
        adc     place
        and     #PICTURES - 1
        dex
        sta     picture,x
        dex
        sta     picture,x
        bne     @two

        ; Shuffled: the last changes places with any, then the one before.
        ldy     cards
        tya
@next:
        jsr     random_below
        dey
        lda     picture,y
        pha
        lda     picture,x
        sta     picture,y
        pla
        sta     picture,x
        tya
        bne     @next
        rts

; ------------------------------------------------------------------------
; Makes the game's characters from shapes, in those free_codes gives, which
; are noted in codes.
; ------------------------------------------------------------------------
make_shapes:
        lda     #<shapes
        sta     r0
        lda     #>shapes
        sta     r0 + 1
        ldx     #0
        stx     place                   ; the next in codes
        stx     line                    ; and in free_codes
@run:
        ldx     line
        lda     free_codes,x
        sta     card                    ; the character
        lda     free_codes + 1,x
        sta     look                    ; how many more
@character:
        lda     #>CHARSET / 8           ; its shape: CHARSET + 8 * code
        sta     r1 + 1
        lda     card
        .repeat 3
        asl     a
        rol     r1 + 1
        .endrepeat
        sta     r1
        ldy     #7
@line:
        lda     (r0),y
        sta     (r1),y
        dey
        bpl     @line
        ldx     place
        lda     card
        sta     codes,x
        lda     r0
        clc
        adc     #8
        sta     r0
        bcc     @same_page
        inc     r0 + 1
@same_page:
        inc     card
        inc     place
        dec     look
        bne     @character
        inc     line
        inc     line
        lda     line
        cmp     #FREE_CODES
        bne     @run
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
        bne     @not_timer
        lda     event + EVENT_COMMAND
        cmp     #CM_TIMER
        bne     @done
        jmp     tick
@not_timer:
        cmp     #EV_KEY_DOWN
        beq     key
        ldx     event + EVENT_COLUMN
        stx     column
        ldx     event + EVENT_ROW
        stx     row
        cmp     #EV_MOUSE_DOWN
        beq     press
@done:
        rts

; ------------------------------------------------------------------------
; A key: SPACE the card under the pointer, the others as at the top.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     no_word
        lda     event + EVENT_CODE
        ora     #$20                    ; in small letters
        cmp     #' '
        beq     choose
        ldx     #W_NEW
@word:
        cmp     word_keys,x
        beq     word_chosen
        dex
        bpl     @word
no_word:
        rts

; ------------------------------------------------------------------------
; A press: on a word, or on a card.
; ------------------------------------------------------------------------
press:
        ldy     row
        cpy     #STATUS_Y
        bcs     choose
        lda     column
@row:
        clc                             ; the cell, from the screen's first
        adc     #COLUMNS
        dey
        bne     @row
        ldx     #W_NEW
@word:
        cmp     word_from,x
        bcc     @next
        cmp     word_to,x
        bcc     word_chosen
@next:
        dex
        bpl     @word
no_key:
        rts

; ------------------------------------------------------------------------
; Takes word X: another mode or size, or neither, and a new game.
; ------------------------------------------------------------------------
word_chosen:
        cpx     #W_NEW
        beq     new_game
        cpx     #W_SIZES
        bcs     @size
        stx     mode
        bcc     new_game                ; always
@size:
        stx     size
new_game:
        jsr     clear_event
        jsr     deal
        jsr     draw_all
        jmp     pace

; ------------------------------------------------------------------------
; Turns the card under the pointer, when it is a player's turn. While two
; that differ are seen, it turns those back first, and nothing more if it
; is on one of them.
; ------------------------------------------------------------------------
choose:
        jsr     clear_event
        jsr     card_at
        lda     state
        cmp     #SHOWN
        bcc     @free
        bne     no_key                  ; OVER
        cpx     first
        beq     @back
        cpx     second
        bne     @other
@back:
        ldx     #NO_CARD
@other:
        txa
        pha
        jsr     turn_back
        pla
        tax
@free:
        jsr     is_computer
        bcs     no_key
        txa
        bmi     no_key                  ; NO_CARD
        lda     open,x
        bne     no_key
        ; fall through

; ------------------------------------------------------------------------
; Turns card X up, and sees what comes of it: the first one, a pair, or two
; that differ.
; ------------------------------------------------------------------------
turn_up:
        lda     #UP
        sta     open,x
        sta     known,x                 ; the computer sees it too
        stx     second
        lda     state
        bne     @turn
        stx     first
@turn:
        PLAY_EFFECT s_turn
        lda     #L_BACK_HALF
        tax                             ; 1: the second alone
        .assert L_BACK_HALF = 1, error
        jsr     turn
        inc     state                   ; SECOND or SHOWN
        lda     state
        lsr     a
        .assert SECOND = 1 && SHOWN = 2, error
        beq     settle
        ldx     first
        ldy     second
        lda     picture,x
        cmp     picture,y
        bne     settle

        ; A pair, and maybe the last: who has won? Alone it is player 0.
        lda     player
        INK
        sta     open,x
        sta     open,y
        jsr     draw_both
        ldx     player
        inc     score,x
        lda     #FIRST
        sta     state
        lda     #<s_pair
        ldx     #>s_pair
        dec     left
        bne     @play
        lda     #OVER
        sta     state
        ldx     #2
        lda     score
        cmp     score + 1
        beq     @winner
        ldx     #0
        bcs     @winner
        inx
@winner:
        stx     player
        jsr     is_computer
        lda     #<s_won
        ldx     #>s_won
        bcc     @play
        lda     #<s_lost
        ldx     #>s_lost
@play:
        jsr     play_effect
        ; fall through

; ------------------------------------------------------------------------
; After a move: shows how it stands, and has the timer come when something
; is to happen by itself: the computer's first card after half a second,
; its second after one, two cards turned back after one and a half. Else it
; stops.
; ------------------------------------------------------------------------
settle:
        jsr     draw_status
pace:
        ldy     #0
        ldx     state
        cpx     #SHOWN
        beq     @wait
        bcs     @set                    ; OVER
        jsr     is_computer
        bcc     @set
@wait:
        lda     FRAME_RATE
        lsr     a
        sta     place
        tya
@half:
        clc
        adc     place
        dex
        bpl     @half
        tay
@set:
        lda     #<table
        ldx     #>table
        jmp     timer_set

; ------------------------------------------------------------------------
; Turns the two cards back that differ. The computer may forget some, and
; it is the other's turn.
; ------------------------------------------------------------------------
turn_back:
        PLAY_EFFECT s_back
        lda     #L_FRONT_HALF
        ldx     #<-1
        jsr     turn
        ldx     first
        ldy     second
        lda     #DOWN
        sta     open,x
        sta     open,y
        sta     state
        .assert FIRST = DOWN, error

        ldx     cards
@card:
        dex
        bmi     @forgotten
        jsr     random
        ldy     mode                    ; (without a computer: no matter)
        cmp     forget,y
        bcs     @card
        lda     #0
        sta     known,x
        beq     @card                   ; always
@forgotten:
        lda     mode
        beq     settle                  ; alone
        lda     player
        eor     #1
        sta     player
        bpl     settle                  ; always

; ------------------------------------------------------------------------
; The timer, which only runs when there is something to do (pace): turns
; two cards back, or makes the computer's move.
; ------------------------------------------------------------------------
tick:
        lda     state
        cmp     #SHOWN
        beq     turn_back
        jsr     think
        jmp     turn_up

; ------------------------------------------------------------------------
; Says whether it is the computer's turn. Keeps X and Y.
;
; @return C  set when it is
; ------------------------------------------------------------------------
is_computer:
        lda     mode
        cmp     #EASY
        bcc     @done
        lda     player
        lsr     a
@done:
        rts

; ------------------------------------------------------------------------
; Chooses the computer's card: one of a pair it knows, or else one it does
; not know, at random. It looks only at the pictures of cards it knows.
;
; @return X  the card
; ------------------------------------------------------------------------
think:
        lda     state
        beq     @first
        ldx     first
        jsr     partner                 ; known already?
        bpl     @this
        bmi     @new                    ; always
@first:
        ldx     cards
@card:
        dex
        bmi     @new
        lda     open,x
        bne     @card
        lda     known,x
        beq     @card
        jsr     partner
        bmi     @card
@this:
        tax
        rts

        ; One it does not know; when it has met 256 it knows, one of those.
@new:
        ldy     #0
@again:
        jsr     random_card
        lda     open,x
        bne     @again
        lda     known,x
        beq     @done
        dey
        bne     @again
@done:
        rts

; ------------------------------------------------------------------------
; Looks for the card with the same picture as card X, which is not found
; yet, if it is known. Keeps X.
;
; @return A  the card, or NO_CARD, with N set
; ------------------------------------------------------------------------
partner:
        stx     card
        ldy     cards
@card:
        dey
        bmi     @done
        cpy     card
        beq     @card
        lda     known,y
        beq     @card
        lda     picture,x
        cmp     picture,y
        bne     @card
@done:
        tya
        rts

; ------------------------------------------------------------------------
; Gives the card under the pointer.
;
; @return X  the card, or NO_CARD
; ------------------------------------------------------------------------
card_at:
        ldy     size
        lda     column
        sec
        sbc     lefts,y                 ; left of them: far to the right
        jsr     fifth
        txa
        cmp     across,y
        bcs     @none
        sta     place
        lda     row
        sbc     tops,y                  ; C clear: one more off
        bcc     @none
        jsr     fifth
        lda     place
@row:
        dex
        bmi     @there
        adc     across,y                ; C clear, and stays so
        bcc     @row                    ; always
@there:
        tax
        cpx     cards
        bcc     @done
@none:
        ldx     #NO_CARD
@done:
        rts

; X is A / CARD_CELLS; C clear.
fifth:
        ldx     #<-1
        sec
@more:
        inx
        sbc     #CARD_CELLS
        bcs     @more
        rts

; ------------------------------------------------------------------------
; Gives a random number below A, or below cards. Keeps Y.
;
; @param A   1 to 32
; @return X  0 to A - 1
; ------------------------------------------------------------------------
random_card:
        lda     cards
random_below:
        sta     place
@again:
        jsr     random
        and     #CARDS - 1
        cmp     place
        bcs     @again
        tax
        rts

; ------------------------------------------------------------------------
; Gives the next random number (a 16 bit xorshift). Keeps X and Y.
;
; @return A  0 to 255
; ------------------------------------------------------------------------
random:
        lda     seed + 1
        lsr     a
        lda     seed
        ror     a
        eor     seed + 1
        sta     seed + 1
        ror     a
        eor     seed
        sta     seed
        eor     seed + 1
        sta     seed + 1
        rts

; ------------------------------------------------------------------------
; Turns second, or first and second back, a step at a time.
;
; @param A  the first step's L_; the last is L_FRONT or L_BACK
; @param X  1, or -1 to turn them back
; ------------------------------------------------------------------------
turn:
        stx     look_step
@step:
        sta     look
        ldx     look_step
        bpl     @one
        ldx     first
        jsr     draw_card
@one:
        jsr     draw_second
        .repeat TURN_FRAMES
        jsr     frame_wait
        .endrepeat
        lda     look
        and     #3
        beq     @done
        .assert L_BACK = 0 && L_FRONT = 4, error
        lda     look
        clc
        adc     look_step
        bpl     @step                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Draws the whole table (the view's draw).
; ------------------------------------------------------------------------
draw_all:
        ldx     #COLUMNS * ROWS / 4
@cell:
        lda     #CH_TABLE
        .repeat 4, n
        sta     TABLE + n * COLUMNS * ROWS / 4 - 1,x
        .endrepeat
        lda     #COLOR_GREEN
        .repeat 4, n
        sta     TABLE + TO_COLOR + n * COLUMNS * ROWS / 4 - 1,x
        .endrepeat
        dex
        bne     @cell

        ; The words, white, those of what is played on black.
        ldx     #WORDS_SIZE
@letter:
        lda     words - 1,x
        ora     #REVERSED
        sta     SCREEN + WORDS_1 - 1,x
        dex
        bne     @letter
        ldy     size
        jsr     mark_word
        ldy     mode
        jsr     mark_word
        jsr     draw_status

        ; The cards.
        ldx     cards
@card:
        dex
        bmi     draw_none
        lda     open,x
        beq     @down
        lda     #L_FRONT
@down:
        .assert DOWN = L_BACK, error
        sta     look
        jsr     draw_card               ; keeps card
        ldx     card
        bpl     @card                   ; always

; Puts word Y on black.
mark_word:
        ldx     word_from,y
@cell:
        lda     #COLOR_BLACK
        sta     COLOR_RAM,x
        inx
        txa
        cmp     word_to,y
        bne     @cell
draw_none:
        rts

; ------------------------------------------------------------------------
; Draws first and second, second alone, or card X, as look says; its rim as
; open says.
; ------------------------------------------------------------------------
draw_both:
        ldx     first
        jsr     draw_card
draw_second:
        ldx     second
draw_card:
        stx     card
        ldy     open,x
        cpy     #FOUND
        bcs     @rim
        ldy     #COLOR_GREEN
@rim:
        sty     rim

        ; Where it is: a row of cards is 200 cells on.
        ldy     size
        lda     at_low,y
        sta     screen_ptr
        lda     at_high,y
        sta     screen_ptr + 1
        txa
@row:
        cmp     across,y
        bcc     @column
        sbc     across,y                ; C set
        tax
        lda     screen_ptr
        clc
        adc     #CARD_CELLS * COLUMNS
        sta     screen_ptr
        txa
        bcc     @row
        inc     screen_ptr + 1
        bcs     @row                    ; always
@column:
        sta     inside
        asl     a
        asl     a
        adc     inside                  ; C clear
        adc     screen_ptr
        sta     screen_ptr
        bcc     @same_page
        inc     screen_ptr + 1
@same_page:

        ; Its picture's characters, less a row, as the rim comes first, and
        ; less K_INSIDE.
        ldx     card
        lda     picture,x
        asl     a
        asl     a
        asl     a
        adc     picture,x               ; C clear
        adc     #RIM_SHAPES - 3 - K_INSIDE
        sta     inside
        ldx     look
        lda     look_kinds,x
        sta     kind_at
        ldx     #0
@line:
        stx     line
        lda     row_shapes,x
        sta     shape
        lda     screen_ptr
        sta     color_ptr
        lda     screen_ptr + 1
        clc
        adc     #>TO_COLOR
        sta     color_ptr + 1
        ldy     #0
@cell:
        sty     place
        tya
        clc
        adc     kind_at
        tax
        lda     kinds,x
        bmi     @gap
        cmp     #K_INSIDE
        bcc     @side
        ldx     shape
        cpx     #SHAPE_MIDDLE
        bne     @edge
        ldx     look
        cpx     #L_THIN
        bcc     @back

        ; The picture's.
        clc
        adc     inside
        tay
        ldx     picture_inks - RIM_SHAPES,y
        cpy     #RIM_SHAPES + PICTURES * 9 / 2
        bcc     @ink
        lda     picture_inks - RIM_SHAPES - PICTURES * 9 / 2,y
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tax
@ink:
        lda     codes,y
        bne     @put                    ; always: none is 0

@back:
        ldx     #COLOR_BLUE
        lda     #K_INSIDE
        bne     @shape                  ; always
@edge:
        lda     #K_INSIDE
@side:
        ldx     rim
@shape:
        clc
        adc     shape
        bcc     @put                    ; always
@gap:
        ldx     #COLOR_GREEN
        lda     #CH_TABLE
@put:
        ldy     place
        sta     (screen_ptr),y
        txa
        sta     (color_ptr),y
        iny
        cpy     #CARD_CELLS
        bne     @cell

        lda     inside
        clc
        adc     #3
        sta     inside
        lda     screen_ptr
        clc
        adc     #COLUMNS
        sta     screen_ptr
        bcc     @same
        inc     screen_ptr + 1
@same:
        ldx     line
        inx
        cpx     #CARD_CELLS
        beq     @drawn
        jmp     @line
@drawn:
        rts

; ------------------------------------------------------------------------
; Draws the third row: the players and their pairs, whose turn it is on
; that one's colour, and how it ended. Alone it is only that.
; ------------------------------------------------------------------------
draw_status:
        ldy     #T_FOUND
        lda     mode
        beq     @ending
        ldy     #T_DRAW
@ending:
        sty     name
        tay
        beq     @ended
        dey
        beq     @names                  ; TWO: from the first on
        ldy     #T_YOU
@names:
        ldx     #0
        stx     count
@field:
        lda     #COLOR_GREEN
        sta     ink
        lda     count
        cmp     player
        bne     @other
        sty     name
        INK
        sta     ink
@other:
        jsr     blank
        jsr     put_text
        jsr     blank
        tya
        pha
        ldy     count
        lda     score,y
        cmp     #10
        bcc     @below
        sbc     #10
        pha
        lda     #'1'
        bne     @tens                   ; always
@below:
        pha
        lda     #' '
@tens:
        jsr     put
        pla
        ora     #'0'
        jsr     put
        jsr     blank
        pla
        tay
        inc     count
        lda     count
        lsr     a
        beq     @field                  ; 1

@ended:
        lda     #COLOR_GREEN
        sta     ink
        lda     state
        cmp     #OVER
        bne     no_text
        ldx     #RESULT_X
        ldy     name
        cpy     #T_YOU
        bne     @someone
        ldy     #T_YOU_WIN
@someone:
        cpy     #T_WHOLE
        bcs     put_text
        jsr     put_text
        ldy     #T_WINS
        ; fall through

; Puts the text at Y in the third row at X; both go on.
put_text:
        lda     texts,y
        jsr     put
        iny
        lda     texts - 1,y
        bpl     put_text
no_text:
        rts

; Puts a space, or the character A, there, in ink; X goes on. Keeps Y.
blank:
        lda     #' '
put:
        ora     #REVERSED
        sta     STATUS,x
        lda     ink
        sta     STATUS + TO_COLOR,x
        inx
        rts
