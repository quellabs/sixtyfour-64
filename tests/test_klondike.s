; Unit test of Klondike (apps/klondike.s, assembled in whole), run under
; sim65, with stand-ins for the desktop's routines. A deal has every card
; once, in the right piles; which card may go where; dragging a run, back
; when it may not go, the card under it turned over; the stock and the
; waste; Undo back to the deal, move by move; the characters clear of the
; menu bar's; when no move is left that helps, and the line that says so;
; the end by itself, the cards jumping, and nothing written past the board.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/klondike.s"
        .include "sounds.inc"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "BSS"

t_check:    .res 1
t_seen:     .res 64
t_cards:    .res CARDS
t_count:    .res PILES
t_down:     .res PILES
t_frames:   .res 1              ; the timer's
t_at:       .res 1              ; the next event of t_events
t_steps:    .res 2
t_low:      .res 1
t_factor:   .res 1
t_left:     .res 1

        .segment "DATA"

t_events:   .res 4 * 4

GUARD       = 16                ; up to the sprites' pointers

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

; Whether the card (suit, rank), one of so many, may go on a pile.
.macro MAY suit, rank, many, pile, yes
        inc     t_check
        lda     #many
        sta     number
        lda     #(suit) * 16 + (rank)
        ldx     #pile
        jsr     may_go
        php
        pla
        and     #%00000010              ; Z
        cmp     #2 * yes
        beq     :+
        jmp     t_fail
:
.endmacro

; Whether there is a move left that helps.
.macro MOVES yes
        inc     t_check
        jsr     any_move
        lda     #0
        rol     a
        cmp     #1 - yes
        beq     :+
        jmp     t_fail
:
.endmacro

; Puts a card on a pile.
.macro PUT pile, suit, rank
        ldx     #pile
        lda     #(suit) * 16 + (rank)
        jsr     put_card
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
        lda     #0
        sta     t_at
        jsr     handle_event
.endmacro

; Drags from a cell of the table to another.
.macro DRAG x1, y1, x2, y2
        lda     #EV_MOUSE_MOVE
        sta     t_events
        lda     #x2
        sta     t_events + 1
        sta     t_events + 5
        lda     #(y2) + 1
        sta     t_events + 2
        sta     t_events + 6
        lda     #EV_MOUSE_UP
        sta     t_events + 4
        SEND    EV_MOUSE_DOWN, x1, (y1) + 1, BUTTON_LEFT
.endmacro

; Each place's column (its cards' second), and the board's cell.
.repeat 7, n
        .ident(.sprintf("P%d", n)) = LEFT + n * CARD_W + 1
.endrepeat
.macro EXPECT_CELL xx, yy, value
        EXPECT  SCREEN + 40 + (yy) * 40 + (xx), value
.endmacro

_main:
        lda     #0
        sta     t_check
        sta     ticks
        ldx     #GUARD - 1              ; the menu bar's row, and what is
        lda     #$A5                    ; after the board
@guard:
        sta     SCREEN,x
        sta     COLOR_RAM,x
        sta     SCREEN + 1000,x
        sta     COLOR_RAM + 1000,x
        dex
        bpl     @guard
        STAND_IN clear_event, t_clear
        STAND_IN get_event, t_get
        STAND_IN timer_set, t_timer
        HEAR_SOUNDS
        STAND_IN mul8, t_mul
        lda     #1                      ; the pointer's sprite
        sta     VIC_SPR_ENABLE
        sta     VIC_SPR_XHI

        ; The characters: the menu bar's 20 are not touched.
        ldx     #0
        lda     #$42
@set:
        .repeat 8, n
        sta     CHARSET + n * $100,x
        .endrepeat
        inx
        bne     @set
        STAND_IN sprite_take, t_clear
        jsr     make_characters         ; and the outline
        ldx     #KEPT - 1
@kept:
        inc     t_check
        lda     t_kept,x
        jsr     t_char
        ldy     #7
@row:
        lda     (r0),y
        cmp     #$42
        bne     @changed
        dey
        bpl     @row
        dex
        bpl     @kept
        bmi     @shapes
@changed:
        jmp     t_fail
@shapes:
        EXPECT  CHARSET + 8 * (C_LEFTS + SH_LINED), $FF
        EXPECT  CHARSET + 8 * C_RANKS, 0        ; nothing over the first card
        EXPECT  CHARSET + 8 * C_BACK_TOP, 0
        EXPECT  CHARSET + 8 * C_BACK_LINED, $FF
        EXPECT  CHARSET + 8 * C_UNDO, %11111001 ; the U's left side
        EXPECT  CHARSET + 8 * (C_UNDO + 4) + 7, $FF
        EXPECT  CHARSET + 8 * C_RIGHTS, %00000111       ; mirrored
        EXPECT  CHARSET + 8 * (C_RIGHTS + SH_LINED) + 1, %00000111
        EXPECT  CHARSET + 8 * (C_ZERO + 1) - 1, %00111100
        EXPECT  CHARSET + 8 * C_SPRITE_TOP, %01111111   ; the outline
        EXPECT  CHARSET + 8 * C_SPRITE_TOP + 5, %11000000
        EXPECT  CHARSET + 8 * C_SPRITE_TOP + 62, %01000000
        EXPECT  CHARSET + 8 * C_SPRITE_SIDES, %10000000
        EXPECT  CHARSET + 8 * C_SPRITE_SIDES + 61, 0
        EXPECT  CHARSET + 8 * C_SPRITE_BOTTOM + 56, %01000000
        EXPECT  CHARSET + 8 * C_SPRITE_BOTTOM + 57, %11111111
        EXPECT  CHARSET + 8 * C_SPRITE_BOTTOM + 60, %01111111
        EXPECT  CHARSET + 8 * (91 + 8) + 7, %11111111   ; the queen's last
        EXPECT  CHARSET + 8 * 82 + 3, $03       ; the jack
        EXPECT  CHARSET + 8 * 33 + 6, $01       ; spades, and their right side
        EXPECT  CHARSET + 8 * 34 + 1, $08
        EXPECT  CHARSET + 8 * 35 + 6, $80
        EXPECT  CHARSET + 8 * (69 + 6) + 3, $13 ; the king
        EXPECT  CHARSET + 8 * (69 + 7) + 6, $18
        EXPECT  CHARSET + 8 * (69 + 8) + 3, $C8

        ; Twenty deals, each with all the cards.
        lda     #20
        sta     t_steps
@deal:
        jsr     deal
        jsr     t_all_there
        dec     t_steps
        bne     @deal
        EXPECT  count + STOCK, 24
        EXPECT  count + WASTE, 0
        EXPECT  count + TABLEAU, 1
        EXPECT  count + TABLEAU + 6, 7
        EXPECT  down + TABLEAU, 0
        EXPECT  down + TABLEAU + 6, 6

        ; Turning cards over and sending to the foundations at random, more
        ; than Undo keeps; then a new deal and 200 of them, all undone.
        jsr     t_play
        jsr     t_play
        jsr     t_all_there
        EXPECT  undos, 255
        jsr     deal
        ldx     #0
@copy:
        lda     cards,x
        sta     t_cards,x
        inx
        cpx     #CARDS
        bne     @copy
        ldx     #PILES - 1
@counts:
        lda     count,x
        sta     t_count,x
        lda     down,x
        sta     t_down,x
        dex
        bpl     @counts
        jsr     t_play
        jsr     t_all_there
@undo:
        jsr     undo
        lda     undos
        bne     @undo
        jsr     t_same

        ; What may go where.
        jsr     t_clear_table
        MAY     0, KING, 1, TABLEAU, 1
        MAY     0, KING - 1, 1, TABLEAU, 0
        MAY     2, ACE, 1, FOUNDATIONS, 1
        MAY     2, 1, 1, FOUNDATIONS, 0
        PUT     TABLEAU, 1, 7
        PUT     FOUNDATIONS, 1, 4
        MAY     0, 6, 3, TABLEAU, 1
        MAY     2, 6, 1, TABLEAU, 1
        MAY     3, 6, 1, TABLEAU, 0
        MAY     0, 7, 1, TABLEAU, 0
        MAY     0, 8, 1, TABLEAU, 0
        MAY     1, 5, 1, FOUNDATIONS, 1
        MAY     1, 5, 2, FOUNDATIONS, 0
        MAY     3, 5, 1, FOUNDATIONS, 0
        MAY     1, 3, 1, FOUNDATIONS, 0
        MAY     0, 6, 1, WASTE, 0

        ; A run of two (from a pile with one face down) dragged onto the
        ; red 8, by the first of them.
        PUT     TABLEAU + 6, 3, 9       ; one face down elsewhere, or the
        inc     down + TABLEAU + 6      ; game would end by itself
        PUT     TABLEAU + 2, 3, 0
        PUT     TABLEAU + 2, 0, 6
        PUT     TABLEAU + 2, 1, 5
        inc     down + TABLEAU + 2
        jsr     compose
        jsr     show_all
        EXPECT_CELL P2, 6, C_BACK_TOP
        EXPECT_CELL P2, 7, C_RANKS + 6
        EXPECT_CELL P2 + 1, 7, ' '
        EXPECT_CELL P2 + 2, 7, C_SUITS
        EXPECT_CELL P2 + 3, 7, C_RIGHTS + SH_LINED
        EXPECT_CELL P2, 9, 42
        EXPECT_CELL P5, 5, C_EMPTY_BOTTOM ; an empty pile's five rows, under
        EXPECT_CELL P5, 6, C_EMPTY_TOP  ; an empty foundation's
        EXPECT_CELL P5, 7, C_TABLE
        EXPECT_CELL P5 - 1, 10, C_LEFTS + SH_EMPTY + SH_BOTTOM
        EXPECT_CELL P5 - 1, 11, C_TABLE
        QUIET
        DRAG    P2, 7, P0, 7
        NO_SOUND
        EXPECT  count + TABLEAU, 3
        EXPECT  count + TABLEAU + 2, 1
        EXPECT  down + TABLEAU + 2, 0
        EXPECT_CELL P0, 7, C_RANKS + 6
        EXPECT_CELL P0, 8, C_RANKS + 5
        EXPECT_CELL P2, 6, C_RANKS
        EXPECT_CELL P2, 7, 60
        EXPECT  VIC_SPR_ENABLE, 1

        ; Not on an empty pile; from where it was dropped nothing is left.
        DRAG    P0, 8, P5, 16
        NO_SOUND
        EXPECT  count + TABLEAU, 3
        EXPECT  count + TABLEAU + 5, 0
        EXPECT_CELL P5, 16, C_TABLE

        ; The lowest card's face takes it too: the 6 of hearts, onto the
        ; foundation with the 5. A press on a foundation takes it back.
        DRAG    P0 + 1, 11, P3, 3
        SOUNDS  s_home
        EXPECT  count + FOUNDATIONS, 2
        EXPECT_CELL P3, 1, C_RANKS + 5
        DRAG    P3, 2, P0, 9
        EXPECT  count + FOUNDATIONS, 1
        EXPECT  count + TABLEAU, 3

        ; Double clicks: it goes again; the card under it may not.
        SEND    EV_MOUSE_DOWN, P0, 10, BUTTON_LEFT | BUTTON_DOUBLE
        EXPECT  count + FOUNDATIONS, 2
        QUIET

        ; Undo, by its button and by its key: all as before the first drag.
        SEND    EV_MOUSE_DOWN, BUTTON_X + 2, UNDO_ROW + 1, BUTTON_LEFT
        NO_SOUND
        EXPECT  count + FOUNDATIONS, 1
        SEND    EV_KEY_DOWN, 'u', 0, 0
        SEND    EV_KEY_DOWN, 'U', MOD_SHIFT, 0
        SEND    EV_KEY_DOWN, 'u', 0, 0
        EXPECT  count + TABLEAU + 2, 3
        EXPECT  down + TABLEAU + 2, 1
        EXPECT  undos, 0
        QUIET
        SEND    EV_KEY_DOWN, 'u', 0, 0
        NO_SOUND
        EXPECT  count + TABLEAU + 2, 3

        ; A press on a face down card, on nothing, takes nothing.
        SEND    EV_MOUSE_DOWN, P2, 7, BUTTON_LEFT
        SEND    EV_MOUSE_DOWN, 0, 6, BUTTON_LEFT
        SEND    EV_MOUSE_DOWN, 39, 24, BUTTON_LEFT
        SEND    EV_MOUSE_DOWN, P2, 23, BUTTON_LEFT
        EXPECT  t_at, 0

        ; The stock: two cards over, then back in their order.
        PUT     STOCK, 0, 1
        PUT     STOCK, 0, 2
        SEND    EV_MOUSE_DOWN, P0, 3, BUTTON_LEFT
        NO_SOUND
        SEND    EV_KEY_DOWN, ' ', 0, 0
        EXPECT  count + STOCK, 0
        EXPECT  cards + 24, 2
        EXPECT  cards + 25, 1
        EXPECT_CELL P0 + 1, 3, C_SIGN
        SEND    EV_MOUSE_DOWN, P0, 3, BUTTON_LEFT
        EXPECT  count + STOCK, 2
        EXPECT  count + WASTE, 0
        EXPECT  cards, 1

        ; Double clicks between the table's piles: a run of two onto the red
        ; 8; a king with a card under it to the empty pile, not on again; the
        ; waste's card to the table; an ace rather to the foundations.
        jsr     t_clear_table
        PUT     TABLEAU, 1, 7
        PUT     TABLEAU + 1, 2, 11
        PUT     TABLEAU + 1, 0, 6
        PUT     TABLEAU + 1, 1, 5
        PUT     TABLEAU + 2, 0, 3
        PUT     TABLEAU + 2, 3, KING
        PUT     TABLEAU + 3, 0, 1
        PUT     TABLEAU + 4, 0, 9
        PUT     TABLEAU + 5, 0, 9
        PUT     TABLEAU + 6, 0, 9
        PUT     WASTE, 0, 4
        inc     down + TABLEAU + 6      ; so it does not end by itself
        jsr     compose
        SEND    EV_MOUSE_DOWN, P1, 8, BUTTON_LEFT | BUTTON_DOUBLE
        EXPECT  count + TABLEAU, 3
        EXPECT  count + TABLEAU + 1, 1
        EXPECT  cards + 100 + 2, $15
        SEND    EV_MOUSE_DOWN, P1, 3, BUTTON_LEFT | BUTTON_DOUBLE
        EXPECT  count + WASTE, 0
        EXPECT  count + TABLEAU, 4
        lda     #0
        sta     count + TABLEAU + 1
        SEND    EV_MOUSE_DOWN, P2, 8, BUTTON_LEFT | BUTTON_DOUBLE
        EXPECT  count + TABLEAU + 2, 1
        EXPECT  count + TABLEAU + 1, 1
        lda     #0
        sta     count + TABLEAU + 2
        SEND    EV_MOUSE_DOWN, P1, 7, BUTTON_LEFT | BUTTON_DOUBLE
        EXPECT  count + TABLEAU + 1, 1
        EXPECT  count + TABLEAU + 2, 0
        PUT     TABLEAU + 2, 1, 1
        PUT     WASTE, 0, ACE
        SEND    EV_MOUSE_DOWN, P1, 3, BUTTON_LEFT | BUTTON_DOUBLE
        EXPECT  count + FOUNDATIONS, 1
        EXPECT  count + TABLEAU + 2, 1

        ; The longest pile, 19 cards: all but the first show, the last in
        ; its first row; a press there finds it, one on the first row the
        ; second, face down.
        jsr     t_clear_table
        ldy     #18
@long:
        tya
        sta     cards + 100,y           ; 0 to 5 face down,
        cpy     #6
        bcc     @low
        lda     #18                     ; then rank 12 to 0
        sty     t_low
        sec
        sbc     t_low
        sta     cards + 100,y
@low:
        dey
        bpl     @long
        lda     #19
        sta     count + TABLEAU
        lda     #6
        sta     down + TABLEAU
        jsr     compose
        jsr     show_all
        EXPECT_CELL P0, 6, C_BACK_TOP
        EXPECT_CELL P0, 10, C_BACK_LINED
        EXPECT_CELL P0, 11, C_RANKS + KING
        EXPECT_CELL P0, 14, C_RANKS + TEN
        EXPECT_CELL P0 + 1, 14, C_ZERO
        EXPECT_CELL P0, 23, C_RANKS
        ldx     #P0
        ldy     #23
        jsr     find_card
        EXPECT  hit_index, 18
        ldx     #P0
        ldy     #11
        jsr     find_card
        EXPECT  hit_index, 6

        ; Its outline, 13 cards from row 11: the top on line 147 of the
        ; sprites', the sides under it, the bottom under the screen; at the
        ; right, past 255.
        lda     #13
        sta     number
        lda     #35
        sta     held_x
        lda     #11
        sta     held_y
        jsr     show_outline
        EXPECT  VIC_SPR0_X + 2, <306
        EXPECT  VIC_SPR_XHI, OUR_SPRITES | 1
        EXPECT  VIC_SPR0_Y + 2, 146
        EXPECT  VIC_SPR0_Y + 6, 167
        EXPECT  VIC_SPR0_Y + 4, SPRITE_END
        EXPECT  VIC_SPR0_Y + 8, 209
        EXPECT  VIC_SPR0_Y + 10, SPRITE_END
        EXPECT  VIC_SPR_ENABLE, %00111111
        ; Two cards at the top left: one side, the bottom 24 lines down.
        lda     #2
        sta     number
        lda     #0
        sta     held_x
        sta     held_y
        jsr     show_outline
        EXPECT  VIC_SPR0_X + 2, 26
        EXPECT  VIC_SPR_XHI, 1
        EXPECT  VIC_SPR0_Y + 2, 58
        EXPECT  VIC_SPR0_Y + 4, 83
        EXPECT  VIC_SPR0_Y + 6, 62
        EXPECT  VIC_SPR_ENABLE, %00111111
        ; One at the bottom: no sides. Columns 28 and 29, before and past 255.
        dec     number
        lda     #28
        sta     held_x
        lda     #23
        sta     held_y
        jsr     show_outline
        EXPECT  VIC_SPR0_X + 2, 250
        EXPECT  VIC_SPR_XHI, 1
        EXPECT  VIC_SPR0_Y + 2, 242
        EXPECT  VIC_SPR0_Y + 4, SPRITE_END
        EXPECT  VIC_SPR_ENABLE, %00000111
        inc     held_x
        jsr     show_outline
        EXPECT  VIC_SPR0_X + 2, <258
        EXPECT  VIC_SPR_XHI, OUR_SPRITES | 1

        ; No move left: black cards on the tableau, one with others under
        ; it, face down.
        jsr     t_stuck
        MOVES   0
        PUT     STOCK, 2, 9             ; on no red one, no foundation
        PUT     WASTE, 0, 9
        MOVES   0
        PUT     STOCK, 1, 6             ; under two others it still counts
        PUT     STOCK, 2, 9
        PUT     STOCK, 2, 9
        MOVES   1
        jsr     t_stuck
        PUT     WASTE, 1, ACE           ; so does the waste's
        PUT     WASTE, 2, 9
        MOVES   1

        ; A top card to a foundation, and not the card under it.
        jsr     t_stuck
        PUT     FOUNDATIONS, 0, 6
        MOVES   1
        jsr     t_stuck
        PUT     FOUNDATIONS, 2, 3
        PUT     TABLEAU + 1, 2, 4
        PUT     TABLEAU + 1, 1, 3
        MOVES   0

        ; All the open cards of a pile to another; not some of them, but
        ; when the card under them can go to a foundation.
        jsr     t_stuck
        PUT     TABLEAU + 6, 1, 6
        MOVES   0
        PUT     TABLEAU + 6, 0, 5
        MOVES   0
        PUT     TABLEAU + 5, 3, 6
        MOVES   0
        PUT     FOUNDATIONS + 1, 1, 5
        MOVES   1
        jsr     t_stuck
        PUT     TABLEAU + 6, 1, 6       ; the 8 under it face down
        inc     down + TABLEAU + 6
        MOVES   1

        ; A king to an empty pile, but not from the table itself.
        jsr     t_stuck
        lda     #0
        sta     count + TABLEAU
        MOVES   0
        PUT     TABLEAU, 0, KING
        lda     #0
        sta     count + TABLEAU + 1
        MOVES   0
        PUT     TABLEAU + 6, 3, KING
        inc     down + TABLEAU + 6
        MOVES   1

        ; Back from a foundation: a 3, not a 2; not the card under the top.
        jsr     t_stuck
        PUT     TABLEAU + 1, 0, 3
        PUT     FOUNDATIONS, 1, 2
        MOVES   1
        PUT     FOUNDATIONS, 1, 3
        MOVES   0
        jsr     t_stuck
        PUT     TABLEAU + 1, 0, 2
        PUT     FOUNDATIONS, 1, 1
        MOVES   0

        ; The line comes, and goes with Undo; the stock still turns.
        jsr     t_stuck
        PUT     WASTE, 1, 6
        jsr     compose
        EXPECT_CELL STUCK_X + 1, STUCK_ROW, C_TABLE
        SEND    EV_MOUSE_DOWN, P1, 3, BUTTON_LEFT | BUTTON_DOUBLE
        EXPECT  count + WASTE, 0
        EXPECT_CELL STUCK_X + 1, STUCK_ROW, 'N' | REVERSED
        EXPECT_CELL STUCK_X + 13, STUCK_ROW, 's' | REVERSED
        EXPECT  state, PLAYING
        SEND    EV_KEY_DOWN, 'u', 0, 0
        EXPECT  count + WASTE, 1
        EXPECT_CELL STUCK_X + 1, STUCK_ROW, C_TABLE

        ; The end by itself: four runs, king to ace, one card a timer
        ; event; the last starts the cards jumping, until the timer stops.
        jsr     t_clear_table
        jsr     t_runs
        jsr     changed
        EXPECT  state, FINISHING
        EXPECT  t_frames, FINISH_FRAMES
        ldx     #51
@finish:
        txa
        pha
        SEND    EV_BROADCAST, CM_TIMER, 0, 0
        pla
        tax
        dex
        bne     @finish
        EXPECT  state, FINISHING
        SEND    EV_BROADCAST, CM_TIMER, 0, 0
        EXPECT  state, WON
        EXPECT_CELL STUCK_X + 1, STUCK_ROW, C_TABLE
        inc     t_check
        IS_EFFECT t_last, s_won
        EXPECT  count + FOUNDATIONS + 3, 13
        EXPECT  t_frames, FLY_FRAMES
        lda     #0
        sta     t_steps
        sta     t_steps + 1
@fly:
        SEND    EV_BROADCAST, CM_TIMER, 0, 0
        lda     card_y
        cmp     #ROWS - CARD_H + 1
        bcs     @late
        inc     t_steps
        bne     @flying
        inc     t_steps + 1
        lda     t_steps + 1
        cmp     #>4096
        bcs     @late
@flying:
        lda     t_frames
        bne     @fly
        beq     @flown
@late:
        jmp     t_fail
@flown:
        EXPECT  count + FOUNDATIONS, 0
        EXPECT_CELL WON_X + 1, ROWS / 2, 'Y' | REVERSED

        ; A click then deals again.
        SEND    EV_MOUSE_DOWN, 20, 12, BUTTON_LEFT
        EXPECT  state, PLAYING
        jsr     t_all_there

        ldx     #GUARD - 1
@after:
        lda     SCREEN,x
        cmp     #$A5
        bne     t_fail
        lda     COLOR_RAM,x
        cmp     #$A5
        bne     t_fail
        lda     SCREEN + 1000,x
        cmp     #$A5
        bne     t_fail
        lda     COLOR_RAM + 1000,x
        cmp     #$A5
        bne     t_fail
        dex
        bpl     @after
        lda     #0
        tax
        jmp     _exit

t_fail:
        lda     t_check
        bne     @number
        lda     #$FF                    ; check 256: not a pass
@number:
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Fails unless all 52 cards are in the piles, once each.
; ------------------------------------------------------------------------
t_all_there:
        inc     t_check
        ldx     #63
        lda     #0
@clear:
        sta     t_seen,x
        dex
        bpl     @clear
        ldx     #PILES - 1
        sta     t_low
@pile:
        lda     count,x
        sta     t_left
@card:
        dec     t_left
        bmi     @next
        stx     t_factor
        lda     t_left
        clc
        adc     pile_base,x
        tay
        lda     cards,y
        tax
        cpx     #64
        bcs     t_fail
        inc     t_seen,x
        lda     t_seen,x
        cmp     #1
        bne     t_fail
        and     #$0F
        inc     t_low
        ldx     t_factor
        bpl     @card                   ; always
@next:
        dex
        bpl     @pile
        lda     t_low
        cmp     #52
        bne     t_fail
        rts

; ------------------------------------------------------------------------
; Fails unless the piles are as kept.
; ------------------------------------------------------------------------
t_same:
        inc     t_check
        ldx     #PILES - 1
@pile:
        lda     count,x
        cmp     t_count,x
        bne     @no
        lda     down,x
        cmp     t_down,x
        bne     @no
        ldy     count,x
        sty     t_low
@card:
        dec     t_low
        bmi     @next
        lda     t_low
        clc
        adc     pile_base,x
        tay
        lda     cards,y
        cmp     t_cards,y
        beq     @card
@no:
        jmp     t_fail
@next:
        dex
        bpl     @pile
        rts

; ------------------------------------------------------------------------
; Plays 200 moves: turns a card over, or sends a pile's top card to the
; foundations or onto another pile, if it may.
; ------------------------------------------------------------------------
t_play:
        lda     #200
        sta     t_steps
@move:
        jsr     random
        and     #$0F
        cmp     #PILES
        bcs     @turn
        tax
        beq     @turn
        jsr     to_foundation
        ldx     from
        lda     count,x
        beq     @turn
        cpx     #TABLEAU
        bcc     @turn
        jsr     top_card
        sta     held
        lda     #1
        sta     number
        ldx     #TABLEAU
@try:
        cpx     from
        beq     @next
        lda     held
        jsr     may_go
        bne     @next
        jsr     move_to
        jmp     @done
@next:
        inx
        cpx     #PILES
        bne     @try
@turn:
        jsr     turn_stock
@done:
        dec     t_steps
        bne     @move
        rts

; ------------------------------------------------------------------------
; Takes every card off the table.
; ------------------------------------------------------------------------
t_clear_table:
        ldx     #PILES - 1
        lda     #0
        sta     undos
@pile:
        sta     count,x
        sta     down,x
        dex
        bpl     @pile
        rts

; ------------------------------------------------------------------------
; Lays a table with no move left: an 8 of spades on each pile, the last
; with one more under it, face down. (That a card is there more than once
; is the same to the game.)
; ------------------------------------------------------------------------
t_stuck:
        jsr     t_clear_table
        ldx     #PILES - 1
@pile:
        lda     #7
        jsr     put_card
        dex
        cpx     #TABLEAU
        bcs     @pile
        ldx     #PILES - 1
        lda     #7
        jsr     put_card
        inc     down + PILES - 1
        rts

; ------------------------------------------------------------------------
; Puts four runs from king to ace on the tableau, a pile's suits by turns.
; ------------------------------------------------------------------------
t_runs:
        lda     #KING
        sta     t_low                   ; the rank
@rank:
        lda     #3
        sta     t_factor                ; the suit
@suit:
        lda     t_low
        and     #1
        eor     t_factor
        clc
        adc     #TABLEAU
        tax
        lda     t_factor
        asl     a
        asl     a
        asl     a
        asl     a
        ora     t_low
        jsr     put_card
        dec     t_factor
        bpl     @suit
        dec     t_low
        bpl     @rank
        rts

; ------------------------------------------------------------------------
; Points r0 at the shape of character A.
; ------------------------------------------------------------------------
t_char:
        sta     r0
        lda     #>CHARSET / 8
        .repeat 3
        asl     r0
        rol     a
        .endrepeat
        sta     r0 + 1
        rts

; ------------------------------------------------------------------------
; The stand-ins.
; ------------------------------------------------------------------------
t_clear:
        lda     #EV_NOTHING
        sta     event
        rts
t_get:
        ldx     t_at
        ldy     #0
@byte:
        lda     t_events,x
        sta     event,y
        inx
        iny
        cpy     #4
        bne     @byte
        stx     t_at
        rts
t_timer:
        sty     t_frames
        rts
t_mul:                                  ; A times X, by adding
        sta     t_low
        lda     #0
        sta     t_factor
        cpx     #0
        beq     @done
@add:
        clc
        adc     t_low
        bcc     @same
        inc     t_factor
@same:
        dex
        bne     @add
@done:
        ldx     t_factor
        rts

        .segment "RODATA"

; What the menu bar and its menu are drawn with (sdk/window.inc).
t_kept:     .byte " Quit", CH_SYSTEM, CH_CBM
            .byte ' ' | REVERSED, 'Q' | REVERSED, 'u' | REVERSED, 'i' | REVERSED
            .byte 't' | REVERSED, CH_SYSTEM | REVERSED, CH_CBM | REVERSED
            .byte CH_HLINE, CH_VLINE, CH_TOPLEFT, CH_TOPRIGHT, CH_BOTTOMLEFT
            .byte CH_BOTTOMRIGHT
; The buttons' and the last words' letters.
            .byte 'N' | REVERSED, 'e' | REVERSED, 'w' | REVERSED, 'U' | REVERSED
            .byte 'n' | REVERSED, 'd' | REVERSED, 'o' | REVERSED, 'Y' | REVERSED
            .byte '!' | REVERSED, 'C' | REVERSED, 'l' | REVERSED, 'c' | REVERSED
            .byte 'k' | REVERSED, 'f' | REVERSED, 'r' | REVERSED, 'a' | REVERSED
            .byte 'g' | REVERSED, 'm' | REVERSED, '.' | REVERSED
            .byte 'v' | REVERSED, 's' | REVERSED
KEPT        = * - t_kept
