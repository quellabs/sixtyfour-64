; Klondike, the patience: a full-screen application (screen_take) with
; characters of its own for the cards.
;
; A cell has one colour of its own and the paper's. The paper is white, the
; cards', and the table is drawn: solid green cells, and green at the
; cards' edges. So a card is 5 cells wide, its sides green on white, and
; the 3 between them black, red or, for its back, blue. In a pile a
; line at its sides parts a card from the one it lies on, and on a back all
; the way; the first card has none, as there it would stand out above it.
;
; The mouse: drag a card, or a run of them, to another pile, as an outline
; made of sprites, the cards staying where they are until the button goes
; up; a double click
; sends one to the foundations, or else with those on it to a pile that
; takes it; a click on the stock turns a card over, or
; the waste back when it is empty. New and Undo are buttons on the table,
; and the keys N and U; SPACE turns a card over. When every card lies open
; the rest goes to the foundations by itself, and a game won ends with the
; cards jumping off the table. When no move is left that helps, a line above
; the cards says so (any_move); Undo goes on working.
;
; The board is worked out a cell at a time as it is drawn (show_all), each
; cell written once, so nothing flickers; there is no copy of it. What only
; the start needs, its code and the shapes, is where the moves to undo and
; the cards are kept after it (once, at the end).

        .include "sixtyfour.inc"
        .include "sound.inc"
        .include "hw.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "charset.inc"

COLUMNS         = 40            ; the table, under the menu bar
ROWS            = 24
CARD_W          = 5             ; a card, in cells
CARD_H          = 5
LEFT            = 2             ; the first pile's column

; A card: its suit in bits 4 and 5 (0 spades, 1 hearts, 2 clubs, 3
; diamonds: bit 4 is red), its rank in bits 0 to 3, the ace 0. What else a
; pile can show:
RED             = $10
ACE             = 0
TEN             = 9
KING            = 12
CARD_BACK       = $FD
CARD_NONE       = $FE           ; an empty pile's outline

; The piles.
STOCK           = 0
WASTE           = 1
FOUNDATIONS     = 2             ; 4
TABLEAU         = 6             ; 7
PILES           = 13
CARDS           = 233           ; the most they hold, all together
TOP_ROW         = 1             ; where the stock and the foundations are,
TABLEAU_ROW     = TOP_ROW + CARD_H      ; and the tableau

; The characters taken over, clear of those the menu bar needs.
C_RANKS         = 8             ; 13, the 10's only its 1
C_ZERO          = C_RANKS + 13  ; the 10's 0
C_SUITS         = 118           ; 4
C_UNDO          = C_SUITS + 4   ; 5: " Undo ", half a character to the right
C_EDGES         = 128           ; 14, in the order of the C_ below
C_BACK_TOP      = C_EDGES       ; the backs' come first (card_line)
C_BACK_LINED    = C_EDGES + 1   ; on another card
C_BACK          = C_EDGES + 2
C_BOTTOM        = C_EDGES + 3
C_EMPTY_TOP     = C_EDGES + 4
C_EMPTY_BOTTOM  = C_EDGES + 5
C_SIGN          = C_EDGES + 6   ; in the empty stock: turns the waste
C_LEFTS         = C_EDGES + 7   ; 7, in the order of the SH_
C_RIGHTS        = C_LEFTS + 7   ; and their mirror images
C_TABLE         = ' ' | REVERSED

; What a row of a card looks like at its sides.
SH_TOP          = 0
SH_SIDE         = 1
SH_BOTTOM       = 2
SH_EMPTY        = 3             ; an empty pile's three rows
SH_LINED        = 6             ; the top of a card on another
SHAPES          = 7

; The outline's sprites, 1 to 5, and their shapes: 8 characters each.
S_TOP           = 1
S_BOTTOM        = 2
S_SIDES         = 3             ; 3, of double height
SIDES           = 3
C_SPRITE_TOP    = 248
C_SPRITE_BOTTOM = 176
C_SPRITE_SIDES  = 184
OUR_SPRITES     = %00111110
.define SPRITE_BLOCK(char) ((CHARSET - $C000) / 64 + (char) / 8)
SPRITE_X0       = 24            ; the screen's top left for sprites
SPRITE_Y0       = 50
SPRITE_H        = 21
SPRITE_END      = 250           ; the first line under the screen

COLOR_RED       = 2
COLOR_GREEN     = 5

; What goes on.
PLAYING         = 0             ; these values: handle_event, press
FINISHING       = 1             ; the rest goes to the foundations
WON             = 2             ; the cards jump

FINISH_FRAMES   = 5
FLY_FRAMES      = 1
GRAVITY         = $48           ; in 1/256 cell a step, each step

; Zero page, within one call only.
screen_ptr      = PROGRAM_ZP
color_ptr       = PROGRAM_ZP + 2

        .segment "TAG"

        APPLICATION 1, init, quit, "KLONDIKE"

        .segment "DATA"

window:     FULL_WINDOW window_class
table:      VIEW table_class, 0, 0, COLUMNS, ROWS, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_BROADCAST

seed:       .word $1D57         ; never 0

        .segment "RODATA"

table_class:
        .word   show_all, handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

; Where each pile's cards start: 24 may be in the stock and the waste, 13
; in a foundation, 19 in the others.
pile_base:
        .byte   0, 24
        .repeat 4, n
        .byte   48 + n * 13
        .endrepeat
        .repeat 7, n
        .byte   100 + n * 19
        .endrepeat
; And its column.
pile_x:
        .byte   LEFT, LEFT + CARD_W
        .repeat 4, n
        .byte   LEFT + (3 + n) * CARD_W
        .endrepeat
        .repeat 7, n
        .byte   LEFT + n * CARD_W
        .endrepeat

; What a card's rows look like; the first is SH_LINED for one on another.
row_shape:  .byte SH_TOP, SH_SIDE, SH_SIDE, SH_SIDE, SH_BOTTOM

; The middle of a card's row, for each SH_: a back's, an empty pile's, and
; the bottom of any.
middles:    .byte C_BACK_TOP, C_BACK, C_BOTTOM, C_EMPTY_TOP, C_TABLE, C_EMPTY_BOTTOM, C_BACK_LINED

; The parts of a dropped card tried, the last first: its middle, its sides.
tries:      .byte CARD_W - 1, 0, CARD_W / 2

; What the table shows beside the cards, five cells at a time (place_line).
BUTTON_X        = LEFT + 2 * CARD_W
NEW_ROW         = TOP_ROW + 1
UNDO_ROW        = TOP_ROW + 3
WON_X           = (COLUMNS - 32) / 2
STUCK_X         = BUTTON_X      ; three places wide
STUCK_ROW       = TOP_ROW - 1
.macro REVERSE text
        .repeat .strlen(text), i
        .byte   .strat(text, i) | REVERSED
        .endrepeat
.endmacro
texts:
            REVERSE " No more moves "
T_NEW       = * - texts
            REVERSE " New "
T_UNDO      = * - texts
            .byte C_UNDO, C_UNDO + 1, C_UNDO + 2, C_UNDO + 3, C_UNDO + 4
T_TABLE     = * - texts
            .res CARD_W, C_TABLE
            .assert T_NEW = 3 * CARD_W && T_UNDO = T_NEW + CARD_W && T_TABLE = T_UNDO + CARD_W, error
won_text:   REVERSE " You won! Click for a new game. "
WON_W       = * - won_text

; The sounds: a card home on a foundation, the deck shuffled, the game won.
s_home:     EFFECT  20, $09, $00, 0, 0
            STEP    16, WAVE_TRIANGLE, NOTE_C5, 0
            EFFECT_END
s_shuffle:  EFFECT  30, $00, $F0, 0, 0
            .repeat 7
            STEP    1, WAVE_NOISE, NOTE_E6, 0
            STEP    2, WAVE_NOISE, NOTE_REST, 0
            .endrepeat
            EFFECT_END
s_won:      EFFECT  50, $0A, $00, $40, 12
            STEP    6, WAVE_PULSE, NOTE_G4, 0
            STEP    6, WAVE_PULSE, NOTE_C5, 0
            STEP    6, WAVE_PULSE, NOTE_E5, 0
            STEP    12, WAVE_PULSE, NOTE_G5, 0
            STEP    6, WAVE_PULSE, NOTE_E5, 0
            STEP    40, WAVE_PULSE, NOTE_G5, 0
            EFFECT_END

; Each picture's first character; it has nine, row by row.
picture_char:
        .byte   33, 42, 51, 60, 82, 91, 69

        .segment "BSS"

state:      .res 1              ; PLAYING, FINISHING or WON; from here
undos:      .res 1              ; how many there are, at most 255
undo_at:    .res 1              ; where the next goes
index:      .res 1              ; scratch
fly_count:  .res 1              ; the cards that have jumped
flying:     .res 1              ; not 0 while one does
count:      .res PILES          ; how many cards each pile has
down:       .res PILES          ; how many of them lie face down (tableau)
CLEARED         = * - state     ; to here a new game clears

; In the place of once. The moves to undo, a ring: which piles, how many
; cards. At a deal there are none, and the deck is there.
undo_from       = once          ; 256
undo_to         = once + 256    ; 256
undo_cards      = once + 512    ; 256; bit 7: a card was turned over
deck            = undo_from     ; 52
cards           = once + 768    ; CARDS: each pile's, the lowest first
KEPT_THERE      = 768 + CARDS   ; (pile_base)

from:       .res 1              ; move's
to:         .res 1
number:     .res 1
last:       .res 1              ; find_pile's: the pile after the last tried
left:       .res 1              ; scratch

stuck:      .res 1              ; bit 7: no move is left that helps

held:       .res 1              ; the card that moves; of a run the lowest
held_x:     .res 1              ; where the outline is
held_y:     .res 1
grab_x:     .res 1              ; the cell of it the pointer holds: its row
                                ; is card_row
lowest:     .res 1              ; show_outline's: the last place for a side

hit_index:  .res 1              ; card_at's
card:       .res 1              ; card_line's
card_row:   .res 1
card_x:     .res 1              ; put_line's
card_y:     .res 1              ; fly's
line_code:  .res CARD_W         ; five cells of a row
line_ink:   .res CARD_W
row:        .res 1              ; show_all's: the table's row
place:      .res 1              ; and the place in it, $FF to 7

fly_step:   .res 1              ; 1 or $FF
fly_y:      .res 1              ; card_y's fraction, in 1/256 cells
fly_speed:  .res 2

        .segment "CODE"

; ------------------------------------------------------------------------
; Ends it: the system does all there is to do.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; The sounds, when there is a KEXT for them: sound_find and play_effect
; (sound.inc).
; ------------------------------------------------------------------------
        SOUND_PLAYER

; ------------------------------------------------------------------------
; Mixes the moment into the random numbers.
; ------------------------------------------------------------------------
stir:
        lda     ticks
        eor     seed
        sta     seed
        lda     VIC_RASTER
        eor     seed + 1
        sta     seed + 1
        ora     seed
        bne     random
        inc     seed                    ; 0 would stay 0
        ; fall through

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
; Shuffles and deals a new game: 1 to 7 cards on the tableau, the last of
; each open, the rest the stock.
; ------------------------------------------------------------------------
deal:
        ; The deck in order.
        ldx     #0
        ldy     #$3F
@card:
        tya
        and     #$0F
        cmp     #KING + 1
        tya
        bcs     @none
        sta     deck,x
        inx
@none:
        dey
        bpl     @card

        ; Each place from the last gets one of those up to it.
        ldx     #51
@place:
        stx     index
        jsr     random
        inx                             ; 0 to X
        jsr     mul8
        ldy     index                   ; X the high byte: that one
        lda     deck,x
        pha
        lda     deck,y
        sta     deck,x
        pla
        sta     deck,y
        ldx     index
        dex
        bne     @place

        lda     #0
        ldx     #CLEARED - 1
@empty:
        sta     state,x
        dex
        bpl     @empty

        ; Pile X gets cards until it has as many as it should; index is the
        ; next in the deck.
        ldx     #TABLEAU
@pile:
        jsr     deal_one
        txa
        sbc     #TABLEAU - 2            ; C clear: 1 more goes
        cmp     count,x
        bne     @pile
        sbc     #1                      ; C set
        sta     down,x
        inx
        cpx     #PILES
        bne     @pile
        ldx     #STOCK
@stock:
        jsr     deal_one
        lda     index
        cmp     #52
        bne     @stock
        rts

; ------------------------------------------------------------------------
; Puts the deck's next card on pile X. Keeps X; C clear.
; ------------------------------------------------------------------------
deal_one:
        ldy     index
        inc     index
        lda     deck,y
        ; fall through

; ------------------------------------------------------------------------
; Puts card A on pile X. Keeps X; C clear.
; ------------------------------------------------------------------------
put_card:
        pha
        lda     count,x
        inc     count,x
        clc
        adc     pile_base,x
        tay
        pla
        sta     cards,y
        rts

; ------------------------------------------------------------------------
; Gives the top card of pile X. Keeps X.
;
; @return A  the card, or CARD_NONE
; ------------------------------------------------------------------------
top_card:
        lda     count,x
        beq     @none
        clc
        adc     pile_base,x
        tay
        lda     cards - 1,y
        rts
@none:
        lda     #CARD_NONE
        rts

; ------------------------------------------------------------------------
; Tells whether cards may go on a pile. Keeps X.
;
; @param A       the lowest of them
; @param X       the pile
; @param number  how many they are
; @return Z      set when they may
; ------------------------------------------------------------------------
may_go:
        sta     card
        jsr     top_card
        cpx     #TABLEAU
        bcs     @tableau
        cpx     #FOUNDATIONS
        bcc     @done                   ; Z clear
        ldy     number
        dey
        bne     @done
        cmp     #CARD_NONE
        beq     @ace
        sbc     card                    ; C clear: 1 more goes
        cmp     #<-2                    ; the suit's next
        rts
@ace:
        lda     card
        and     #$0F
        rts

        ; On the table a card lies on one a rank higher, of the other colour
        ; (RED, bit 4): whatever the suits, those bits are $11 more.
@tableau:
        cmp     #CARD_NONE
        beq     @king
        sbc     card                    ; C clear: 1 more goes
        and     #RED | $0F
        cmp     #$11 - 1
        rts
@king:
        lda     card
        and     #$0F
        cmp     #KING
@done:
        rts

; ------------------------------------------------------------------------
; Turns the stock's next card over onto the waste, or the waste back when
; there is none.
; ------------------------------------------------------------------------
turn_stock:
        lda     #1
        ldx     #STOCK
        ldy     #WASTE
        cpx     count + STOCK
        bne     @move
        lda     count + WASTE
        beq     nothing
        inx
        dey
@move:
        sta     number
        stx     from
        tya
        tax
        bpl     move_to                 ; always
nothing:
        rts

; ------------------------------------------------------------------------
; Sends the top card of pile X to a foundation.
;
; @param X      the pile
; @return Z     clear when it went
; @return from  the pile
; ------------------------------------------------------------------------
to_foundation:
        stx     from
        ldy     count,x
        beq     nothing
        dey
        sty     hit_index
        jsr     take_cards
        ldy     #TABLEAU
        ; fall through

; ------------------------------------------------------------------------
; Sends the cards taken (take_cards) to the first pile that takes them,
; from the foundations on. A king that lies on the table itself stays
; there.
;
; @param X   the pile they are on (from)
; @param Y   the pile after the last to try
; @return Z  clear when they went
; ------------------------------------------------------------------------
send_cards:
        lda     hit_index
        bne     @search
        cpx     #TABLEAU
        bcc     @search
        lda     held
        and     #$0F
        cmp     #KING
        bne     @search
        ldy     #TABLEAU
@search:
        jsr     find_pile
        bcc     move_to
        rts

; ------------------------------------------------------------------------
; Moves cards and notes it for Undo; the card they leave open is turned
; over.
;
; @param from    the pile (its down is 0 but on the tableau)
; @param X       the pile they go to
; @param number  how many cards
; @return Z      clear
; ------------------------------------------------------------------------
move_to:
        stx     to
        jsr     transfer
        ldx     from
        lda     down,x
        beq     @note
        cmp     count,x
        bne     @note
        dec     down,x
        lda     number
        ora     #$80
        sta     number
@note:
        ldy     undo_at
        txa
        sta     undo_from,y
        lda     to
        sta     undo_to,y
        lda     number
        sta     undo_cards,y
        inc     undo_at
        inc     undos
        bne     @done
        dec     undos                   ; 255: the oldest is forgotten
@done:
        ; Only a card home on a foundation is heard.
        lda     to
        cmp     #FOUNDATIONS
        bcc     @silent
        cmp     #TABLEAU
        bcs     @silent
        PLAY_EFFECT s_home
@silent:
        lda     #1                      ; Z clear
        rts

; ------------------------------------------------------------------------
; Finds the first pile that takes the cards taken, from the foundations on.
;
; @param held, number  the cards
; @param Y             the pile after the last to try
; @return X            the pile; C set when there is none. Z set.
; ------------------------------------------------------------------------
find_pile:
        sty     last
        ldx     #FOUNDATIONS
@try:
        lda     held
        jsr     may_go
        clc
        beq     @done
        inx
        cpx     last                    ; C set at the last
        bne     @try
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether there is a move left that helps. These do:
; - any card of the stock or the waste, as each can be turned up, to the
;   foundations or the tableau;
; - a pile's top card to a foundation;
; - all the open cards of a pile to another, but for a king that lies on
;   the table itself;
; - some of them, when the card they leave open can go to a foundation:
;   else one card has only taken the place of its like;
; - a card back from a foundation, but for an ace or a 2, as what could
;   lie on those goes to a foundation itself.
; So without one the game is lost. With one it may be too.
;
; @return C  clear when there is one
; ------------------------------------------------------------------------
any_move:
        ldx     #PILES - 1
@pile:
        stx     from
        lda     count,x
        sta     hit_index
@card:
        ldx     from
        lda     hit_index
        cmp     down,x                  ; 0 but on the tableau
        beq     @next
        dec     hit_index
        jsr     take_cards
        cpx     #TABLEAU
        bcs     @find
        ldy     number
        cpx     #FOUNDATIONS
        bcs     @foundation
        ldy     #1
        sty     number
        bne     @find                   ; always
@foundation:
        dey
        bne     @next                   ; its top card only
        and     #$0F
        cmp     #ACE + 2
        bcc     @next
@find:
        ldy     #PILES
        jsr     find_pile
        bcs     @card
        cpx     #TABLEAU
        bcc     @done                   ; to a foundation
        ldx     from
        cpx     #TABLEAU
        bcc     @done
        lda     hit_index
        cmp     down,x
        bne     @part
        tay
        bne     @yes
        lda     held
        and     #$0F
        cmp     #KING
        beq     @next
@yes:
        clc
@done:
        rts

@part:
        ; The card they lie on.
        dec     hit_index
        jsr     take_cards
        inc     hit_index
        lda     #1
        sta     number
        ldy     #TABLEAU
        jsr     find_pile
        bcs     @card
        rts

@next:
        ldx     from
        dex
        bpl     @pile
        sec
        rts

; ------------------------------------------------------------------------
; Takes the last move back.
; ------------------------------------------------------------------------
undo:
        lda     undos
        beq     undone
        dec     undos
        dec     undo_at
        ldy     undo_at
        lda     undo_to,y
        sta     from
        ldx     undo_from,y
        stx     to
        lda     undo_cards,y
        bpl     @number
        inc     down,x
        and     #$7F
@number:
        sta     number
        ; fall through

; ------------------------------------------------------------------------
; Moves the top cards of one pile onto another, in their order; from the
; stock and the waste the top one first, so in the opposite order.
;
; @param from, to  the piles
; @param number    how many cards
; ------------------------------------------------------------------------
transfer:
        ldx     from
        lda     count,x
        sec
        sbc     number
        sta     count,x                 ; the lowest that moves
        adc     pile_base,x             ; C set: 1 more, for cards - 1
        ldy     number
        sty     left
        ldy     #$C8                    ; INY
        cpx     #FOUNDATIONS
        bcs     @start
        adc     number                  ; C clear: the top one
        sbc     #0                      ; C clear
        ldy     #$88                    ; DEY
@start:
        sty     @step
        tay
@card:
        tya
        pha
        lda     cards - 1,y
        ldx     to
        jsr     put_card
        pla
        tay
@step:
        iny                             ; or DEY, written above
        dec     left
        bne     @card
undone:                                 ; also undo's way out
        rts

; ------------------------------------------------------------------------
; The table's events: the mouse, the keys and the timer.
; ------------------------------------------------------------------------
handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     press
        cmp     #EV_KEY_DOWN
        beq     key
        cmp     #EV_BROADCAST
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_TIMER
        bne     @done
        lda     state
        beq     @done
        .assert FINISHING = 1 && WON = 2, error
        lsr     a
        beq     finish
        jmp     fly
@done:
        rts

; ------------------------------------------------------------------------
; A key: N a new game, U undo, SPACE turns a card over.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     no_key
        lda     event + EVENT_CODE
        ora     #$20                    ; in small letters
        ldx     state
        beq     @playing
        cpx     #WON
        bne     no_key
        cmp     #'n'
        bne     no_key
@playing:
        cmp     #'n'
        beq     take_new
        cmp     #'u'
        beq     take_undo
        cmp     #' '
        bne     no_key
take_turn:
        jsr     turn_stock
        jmp     changed
take_undo:
        jsr     undo
to_changed:
        jmp     changed
take_new:
        ldy     #0
        jsr     set_timer
        PLAY_EFFECT s_shuffle
        jsr     clear_event
start:                                  ; init goes on here
        jsr     stir
        jsr     deal
        jmp     compose

; ------------------------------------------------------------------------
; Sends one more card to the foundations. Every card lies open, so the
; lowest rank left is on top of a pile, and can go.
; ------------------------------------------------------------------------
finish:
        ldx     #TABLEAU
@pile:
        jsr     to_foundation
        bne     changed
        ldx     from
        inx
        cpx     #PILES
        bne     @pile
no_key:
        rts

; ------------------------------------------------------------------------
; A press: on the stock, a button or a card; after a game won anywhere,
; for a new one.
; ------------------------------------------------------------------------
press:
        lda     state
        beq     @playing
        lsr     a
        bne     take_new                ; WON
        rts
@playing:
        ldx     event + EVENT_COLUMN
        ldy     event + EVENT_ROW
        dey                             ; under the menu bar
        cpx     #BUTTON_X
        bcc     @cards
        cpx     #BUTTON_X + CARD_W
        bcs     @cards
        cpy     #NEW_ROW
        beq     take_new
        cpy     #UNDO_ROW
        beq     take_undo

@cards:
        jsr     find_card
        bcs     no_key
        stx     from
        txa
        .assert STOCK = 0, error
        beq     take_turn
        jsr     take_cards
        lda     event + EVENT_BUTTONS
        .assert BUTTON_DOUBLE = $80, error
        bpl     drag

        ; A double click, but on a foundation: the card and those on it go
        ; where they may.
        cpx     #FOUNDATIONS
        bcc     @send
        cpx     #TABLEAU
        bcc     drag
@send:
        ldy     #PILES
        jsr     send_cards
        beq     drag
        ; fall through

; ------------------------------------------------------------------------
; After a move: shows the board, and sees whether the game is won, or
; every card lies open.
; ------------------------------------------------------------------------
changed:
        jsr     clear_event
        jsr     compose
        lda     count + STOCK
        ora     count + WASTE
        ldx     #6
@down:
        ora     down + TABLEAU,x
        dex
        bpl     @down
        tax
        bne     timer_done
        ldx     #6                      ; A 0
@table:
        ora     count + TABLEAU,x
        dex
        bpl     @table
        tax
        beq     @won
        lda     state
        bne     timer_done              ; at it already
        inc     state                   ; FINISHING
        ldy     #FINISH_FRAMES
        bne     set_timer               ; always
@won:
        PLAY_EFFECT s_won
        lda     #WON
        sta     state
        ldy     #FLY_FRAMES
        ; fall through

; ------------------------------------------------------------------------
; Has the timer's events come every Y frames, or not at all with 0.
; ------------------------------------------------------------------------
set_timer:
        lda     #<table
        ldx     #>table
        jmp     timer_set
timer_done:
        rts

; ------------------------------------------------------------------------
; Drags the cards taken by their outline until the button goes up, and puts
; them where they may go, if they may.
; ------------------------------------------------------------------------
drag:
        ; Where they are, and where the pointer has them: in card_row of a
        ; card (find_card).
        ldx     from
        lda     pile_x,x
        sta     held_x
        lda     event + EVENT_COLUMN
        sec
        sbc     held_x
        sta     grab_x
        lda     event + EVENT_ROW
        clc                             ; 1 less, for the menu bar
        sbc     card_row
        sta     held_y
        jsr     clear_event
        jsr     show_outline

@event:
        jsr     get_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_UP
        beq     @drop
        cmp     #EV_MOUSE_MOVE
        bne     @event
        jsr     follow
        bne     @event                  ; always: sprites are on
@drop:
        jsr     follow
        jsr     clear_event
        lda     VIC_SPR_ENABLE
        and     #<~OUR_SPRITES
        sta     VIC_SPR_ENABLE

        ; The pile under their middle, then those under their sides.
        ldx     #2
@try:
        stx     index
        lda     tries,x
        clc
        adc     held_x
        ldy     held_y                  ; more on the top row than under it,
        iny                             ; or not
        iny
        .assert TOP_ROW + 3 + 2 = TABLEAU_ROW, error
        jsr     pile_at
        bcs     @next
        lda     held
        jsr     may_go
        bne     @next
        jsr     move_to
        jmp     changed
@next:
        ldx     index
        dex
        bpl     @try
        rts

; ------------------------------------------------------------------------
; Takes the cards from hit_index on for a move.
;
; @param X        the pile; kept
; @return held    the lowest of them
; @return number  how many they are
; ------------------------------------------------------------------------
take_cards:
        lda     count,x
        sec
        sbc     hit_index
        sta     number
        lda     hit_index
        adc     pile_base,x             ; C set: 1 more
        tay
        lda     cards - 1,y
        sta     held
        rts

; ------------------------------------------------------------------------
; Moves the outline to where the event's pointer has it.
; ------------------------------------------------------------------------
follow:
        lda     event + EVENT_COLUMN
        sec
        sbc     grab_x
        bcs     @right
        lda     #0
@right:
        cmp     #COLUMNS - CARD_W
        bcc     @x
        lda     #COLUMNS - CARD_W
@x:
        sta     held_x
        lda     event + EVENT_ROW
        clc
        sbc     card_row
        bcs     @y
        lda     #0                      ; above the table
@y:
        sta     held_y
        ; fall through

; ------------------------------------------------------------------------
; Shows the outline of number cards at held_x, held_y: a sprite for its
; top, one for its bottom, and with more than one card three for the sides
; between, which may lie over each other. What would be under the screen is
; at SPRITE_END, as a sprite's line has no ninth bit.
; ------------------------------------------------------------------------
show_outline:
        lda     held_x
        asl     a
        asl     a
        asl     a                       ; C set from column 32 on
        clc
        adc     #SPRITE_X0 + 2
        php
        sei                             ; the interrupt moves the pointer
        ldy     #2 * (SIDES + 2)
@sprite:
        sta     VIC_SPR0_X,y
        dey
        dey
        bne     @sprite
        lda     VIC_SPR_XHI
        and     #<~OUR_SPRITES
        ldx     held_x
        cpx     #(256 - SPRITE_X0 - 2 + 7) / 8
        bcc     @bits
        ora     #OUR_SPRITES
@bits:
        sta     VIC_SPR_XHI
        plp

        lda     held_y
        asl     a
        asl     a
        asl     a                       ; C clear: a row on the screen
        adc     #SPRITE_Y0 + 8          ; under the menu bar
        sta     VIC_SPR0_Y + 2 * S_TOP
        sta     index
        lda     number                  ; the bottom: 8 lines a card more
        asl     a
        asl     a
        asl     a
        adc     #CARD_H * 8 - 2 - SPRITE_H - 8
        adc     index
        bcs     @no_bottom
        cmp     #SPRITE_END
        bcc     @bottom
@no_bottom:
        lda     #SPRITE_END
        sta     VIC_SPR0_Y + 2 * S_BOTTOM
        bne     @lowest                 ; always
@bottom:
        sta     VIC_SPR0_Y + 2 * S_BOTTOM
        sbc     #SPRITE_H - 1           ; C clear: as low as a side goes
@lowest:
        sta     lowest

        lda     index                   ; the sides
        sec
        sbc     #SPRITE_H
        ldy     #2 * S_SIDES
@side:
        clc
        adc     #2 * SPRITE_H
        bcs     @far
        cmp     lowest
        bcc     @here
@far:
        lda     lowest
@here:
        sta     VIC_SPR0_Y,y
        iny
        iny
        cpy     #2 * (S_SIDES + SIDES)
        bne     @side

        lda     VIC_SPR_ENABLE
        ora     #OUR_SPRITES
        ldx     number
        dex
        bne     @show
        and     #<~(%111 << S_SIDES)    ; the top and bottom meet
@show:
        sta     VIC_SPR_ENABLE
        rts

; ------------------------------------------------------------------------
; Finds what is at a place on the table.
;
; @param X  the column
; @param Y  the row
; @return C          clear when there is a card open to be taken, or the
;                    stock, empty or not
; @return X          its pile
; @return hit_index  which of its cards
; @return card_row   and the row of that
; ------------------------------------------------------------------------
find_card:
        txa
        jsr     pile_at
        bcs     @done
        jsr     card_at
        bcs     @done
        txa
        beq     @done                   ; the stock
        ldy     hit_index
        bmi     @no
        lda     down,x                  ; C clear: 1 less, so C is clear
        sbc     hit_index               ; for the open ones
@done:
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Gives which card of a pile is at a row of the table. They lie a row
; apart, from the lowest; but in the longest pile there can be, of 19, from
; the one after it. Keeps X.
;
; @param X           the pile
; @param Y           the row: from TABLEAU_ROW on for the tableau, before it
;                    for the others
; @return C          clear when one is there, or the outline of an empty pile
; @return hit_index  which; $FF for the outline
; @return card_row   the row of it
; ------------------------------------------------------------------------
card_at:
        tya
        ldy     count,x
        dey
        sty     hit_index
        cpx     #TABLEAU
        bcs     @tableau
        .assert TOP_ROW = 1, error
        sbc     #0                      ; C clear: 1 less
        bcs     @row                    ; row 0 goes on: far under any card
@tableau:
        sbc     #TABLEAU_ROW            ; C set
        iny
        cpy     #ROWS - TABLEAU_ROW + 1 ; C set for 19
        adc     #0
        cmp     count,x
        bcc     @covered
        sbc     count,x
        cpy     #0                      ; C set
        beq     @row                    ; an empty one
        adc     #0                      ; 1 more: the top card's first row is
@row:                                   ; with the covered ones'
        sta     card_row
        cmp     #CARD_H
        rts
@covered:
        sta     hit_index
        lda     #0
        beq     @row                    ; always

; ------------------------------------------------------------------------
; Gives the pile whose place, down to the table's edge, is at a cell.
;
; @param A   the column
; @param Y   the row: from TABLEAU_ROW on the tableau, else the top row
; @return X  the pile; C set when there is none. Keeps Y.
; ------------------------------------------------------------------------
pile_at:
        sec
        sbc     #LEFT                   ; less than 0: past the last place
        ldx     #<-1
        sec
@place:
        inx
        sbc     #CARD_W                 ; C set
        bcs     @place
        ; fall through

; ------------------------------------------------------------------------
; Gives the pile at a place, 0 to 6 from the left: as pile_at, which goes
; on here.
;
; @param X  the place; from 7 on there is none
; ------------------------------------------------------------------------
place_pile:
        cpx     #7
        bcs     @done
        cpy     #TABLEAU_ROW
        bcs     @tableau
        cpx     #2                      ; the stock, the waste
        bcc     @done
        beq     @done                   ; C set: the buttons
        dex                             ; the foundations, from place 3
        clc
@done:
        rts
@tableau:
        txa
        adc     #TABLEAU - 1            ; C set
        tax
        rts
; ------------------------------------------------------------------------
; After a change: sees whether a move is left, and shows the table.
; ------------------------------------------------------------------------
compose:
        jsr     any_move
        ror     stuck
        ; fall through

; ------------------------------------------------------------------------
; Shows the whole table (the view's draw too): each row in places of five
; cells, the first and the last partly off it.
; ------------------------------------------------------------------------
show_all:
        ldx     #0
@row:
        stx     row
        jsr     point_at_row
        ldx     #<-1
        lda     #<(LEFT - CARD_W)
@place:
        stx     place
        sta     card_x
        jsr     place_line
        jsr     put_line
        ldx     place
        inx
        lda     card_x
        clc
        adc     #CARD_W
        cpx     #8
        bne     @place
        ldx     row
        inx
        cpx     #ROWS
        bne     @row
        rts

; ------------------------------------------------------------------------
; Makes what is at a place in a row, in line_code and line_ink.
;
; @param place, row  the place
; @param card_x      its column
; ------------------------------------------------------------------------
place_line:
        ldx     place
        ldy     row
        jsr     place_pile
        bcs     @no_card
        jsr     card_at
        bcs     @no_card
        lda     hit_index
        bmi     @empty
        cmp     down,x
        bcc     @back
        txa
        beq     @back                   ; the stock
        jsr     take_cards
        .byte   $2C                     ; BIT abs: skips the LDA below
@empty:
        lda     #CARD_NONE
        .byte   $2C
@back:
        lda     #CARD_BACK
        sta     card
        jsr     card_line
        lda     row                     ; the sign in the empty stock
        cmp     #TOP_ROW + 2
        bne     @done
        lda     place
        ora     count + STOCK
        bne     @done
        lda     count + WASTE
        beq     @done
        lda     #C_SIGN
        sta     line_code + 2
@done:
        rts

        ; The table, a button, or a part of the line above the cards.
@no_card:
        lda     card_x
        sec
        sbc     #BUTTON_X
        tay
        ldx     #COLOR_BLUE
        lda     row
        bne     @button
        .assert STUCK_ROW = 0 && STUCK_X = BUTTON_X, error
        cpy     #T_NEW
        bcs     @table
        bit     stuck
        bmi     @text
@table:
        ldy     #T_TABLE
        ldx     #COLOR_GREEN
        bne     @text                   ; always
@button:
        cpy     #0
        bne     @table
        ldy     #T_NEW
        cmp     #NEW_ROW
        beq     @text
        ldy     #T_UNDO
        cmp     #UNDO_ROW
        bne     @table
        lda     undos
        bne     @text
        ldx     #COLOR_GREY
@text:
        stx     left
        ldx     #0
@char:
        lda     texts,y
        sta     line_code,x
        lda     left
        sta     line_ink,x
        iny
        inx
        cpx     #CARD_W
        bne     @char
        rts

; ------------------------------------------------------------------------
; Writes line_code and line_ink on the screen, in the row of
; point_at_row; what is off it is left out.
;
; @param card_x  the first one's column, less than 0 too
; ------------------------------------------------------------------------
put_line:
        ldx     #0
        ldy     card_x
@cell:
        cpy     #COLUMNS                ; left of the table is above it too
        bcs     @next
        lda     line_code,x
        sta     (screen_ptr),y
        lda     line_ink,x
        sta     (color_ptr),y
@next:
        iny
        inx
        cpx     #CARD_W
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Points screen_ptr and color_ptr at the start of the table's row X.
; ------------------------------------------------------------------------
point_at_row:
        lda     #COLUMNS
        jsr     mul8
        clc
        adc     #<(SCREEN + COLUMNS)
        sta     screen_ptr
        sta     color_ptr
        txa
        adc     #>(SCREEN + COLUMNS)
        sta     screen_ptr + 1
        adc     #>(COLOR_RAM - SCREEN)  ; C clear
        sta     color_ptr + 1
        .assert <SCREEN = <COLOR_RAM, error
        rts

; ------------------------------------------------------------------------
; Makes one row of a card in line_code and line_ink.
;
; @param card      the card, or a CARD_
; @param card_row  the row, 0 to CARD_H - 1
; @param row       the table's: a card that starts under the first row of
;                  the tableau lies on another
; ------------------------------------------------------------------------
card_line:
        ldy     card_row
        ldx     row_shape,y
        bne     @shape
        .assert SH_TOP = 0, error
        lda     row
        cmp     #TABLEAU_ROW + 1
        bcc     @shape
        ldx     #SH_LINED
@shape:
        lda     card
        cmp     #CARD_NONE
        bne     @sides
        .assert SH_EMPTY = 3, error
        inx
        inx
        inx
@sides:
        txa
        clc
        adc     #C_LEFTS
        sta     line_code
        adc     #C_RIGHTS - C_LEFTS
        sta     line_code + 4
        lda     card
        bmi     @plain
        cpx     #SH_BOTTOM
        beq     @plain

        ; A card's face: its colour, its suit.
        lsr     a
        lsr     a
        lsr     a
        pha
        .assert RED >> 3 = COLOR_RED && COLOR_BLACK = 0, error
        and     #RED >> 3
        tay
        pla
        lsr     a
        sta     left
        lda     card
        and     #$0F
        ldx     card_row
        bne     @picture

        ldx     #' '
        cmp     #TEN
        bne     @rank
        ldx     #C_ZERO
@rank:
        stx     line_code + 2
        clc
        adc     #C_RANKS
        sta     line_code + 1
        lda     left
        adc     #C_SUITS                ; C clear
        sta     line_code + 3
        bne     @color                  ; always

        ; The picture: the suit's, or the jack's, the queen's, the king's.
@picture:
        cmp     #10
        bcc     @suit
        sbc     #10 - 4                 ; the jack is picture 4
        bcs     @first                  ; always
@suit:
        lda     left
@first:
        tax
        lda     picture_char,x
        ldx     card_row
        clc
@down:
        dex
        beq     @three
        adc     #3
        bne     @down                   ; always
@three:
        tax
        stx     line_code + 1
        inx
        stx     line_code + 2
        inx
        stx     line_code + 3
        bne     @color                  ; always

        ; A row of three the same: only a back's are blue.
@plain:
        ldy     #COLOR_GREEN
        lda     middles,x
        cmp     #C_BACK + 1
        bcs     @middle
        .assert COLOR_BLUE = COLOR_GREEN + 1, error
        iny
@middle:
        sta     line_code + 1
        sta     line_code + 2
        sta     line_code + 3
@color:
        sty     line_ink + 1
        sty     line_ink + 2
        sty     line_ink + 3
        lda     #COLOR_GREEN
        sta     line_ink
        sta     line_ink + 4
        rts

; ------------------------------------------------------------------------
; The end of a game won, a step each timer event: the foundations' cards
; jump off the table one after the other, the kings first, leaving a trail.
; ------------------------------------------------------------------------
fly:
        lda     flying
        bne     @step
        lda     fly_count
        cmp     #52
        bne     @next
        ldy     #0
        jsr     set_timer
        ldx     #WON_W
@won:
        lda     won_text - 1,x
        sta     SCREEN + (ROWS / 2 + 1) * COLUMNS + WON_X - 1,x
        lda     #COLOR_BLUE
        sta     COLOR_RAM + (ROWS / 2 + 1) * COLUMNS + WON_X - 1,x
        dex
        bne     @won
        rts

@next:
        ; The next one, from each foundation in turn.
        inc     fly_count
        inc     flying
        and     #3
        adc     #FOUNDATIONS            ; C clear
        tax
        jsr     top_card
        sta     card
        dec     count,x
        lda     pile_x,x
        sta     card_x
        lda     #TOP_ROW
        sta     card_y
        ldx     #1                      ; one in four goes right
        jsr     random
        and     #3
        beq     @way
        ldx     #$FF
@way:
        stx     fly_step
        jsr     random
        and     #$7F
        sta     fly_speed
        lda     #0
        sta     fly_speed + 1
        sta     fly_y
        beq     @show                   ; always

@step:
        lda     card_x
        clc
        adc     fly_step
        sta     card_x
        clc
        adc     #CARD_W                 ; 0 or less: off to the left
        beq     @off
        cmp     #COLUMNS + CARD_W
        bcc     @on
@off:
        dec     flying
        rts
@on:
        lda     fly_y
        adc     fly_speed               ; C clear
        sta     fly_y
        lda     card_y
        adc     fly_speed + 1
        sta     card_y
        bmi     @above
        cmp     #ROWS - CARD_H
        bcc     @fall

        ; On the table's edge: up again, with three quarters of the speed.
        lda     #ROWS - CARD_H
        sta     card_y
        lda     #0
        sta     fly_y
        lda     fly_speed + 1
        bmi     @fall                   ; on its way up already
        lsr     a
        sta     left
        lda     fly_speed
        ror     a
        lsr     left
        ror     a                       ; a quarter
        sec
        sbc     fly_speed
        sta     fly_speed
        lda     left
        sbc     fly_speed + 1
        sta     fly_speed + 1
        jmp     @show
@above:
        lda     #0
        sta     fly_y
        sta     card_y
@fall:
        lda     fly_speed
        clc
        adc     #GRAVITY
        sta     fly_speed
        bcc     @show
        inc     fly_speed + 1

@show:
        ; With a line at its top, as it goes over others: row is show_all's
        ; last still.
        ldx     #0
@line:
        stx     card_row
        txa
        clc
        adc     card_y
        tax
        jsr     point_at_row
        jsr     card_line
        jsr     put_line
        ldx     card_row
        inx
        cpx     #CARD_H
        bne     @line
        rts

; ------------------------------------------------------------------------
; What only the start needs: its code and the shapes. The moves to undo and
; the cards take its place, from the first deal on (start).
; ------------------------------------------------------------------------
        .segment "DATA"
once:

; ------------------------------------------------------------------------
; Starts it: takes the screen, makes the characters and deals.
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
        bcs     @none
        jsr     sound_find
        jsr     make_characters
        lda     #COLOR_GREEN
        sta     VIC_BORDER
        lda     #COLOR_WHITE
        sta     VIC_PAPER
        lda     #COLOR_BLACK            ; the pointer: white is the cards'
        sta     VIC_SPR0_COLOR
        jmp     start
@none:
        rts

; ------------------------------------------------------------------------
; Puts the cards' shapes in the character set, and makes the outline.
; ------------------------------------------------------------------------
make_characters:
        ; More than there is in some, over what is put there after it. The
        ; pictures leave the Q the menu bar needs out.
        ldx     #14 * 8
@shape:
        lda     ranks - 1,x
        sta     CHARSET + 8 * C_RANKS - 1,x
        lda     suits - 1,x             ; and " Undo "
        sta     CHARSET + 8 * C_SUITS - 1,x
        lda     edges - 1,x
        sta     CHARSET + 8 * C_EDGES - 1,x
        dex
        bne     @shape
        ldx     #2 * 72
@picture:
        lda     pictures - 1,x
        sta     CHARSET + 8 * 82 - 1,x
        dex
        bne     @picture

        ; The right edges, from the left.
        ldx     #8 * SHAPES
@edge:
        lda     CHARSET + 8 * C_LEFTS - 1,x
        jsr     mirror
        sta     CHARSET + 8 * C_RIGHTS - 1,x
        dex
        bne     @edge

        ; The pictures with a right side like the left: X the byte in halves,
        ; screen_ptr where it goes.
        lda     #<(CHARSET + 8 * 33)
        sta     screen_ptr
        lda     #>(CHARSET + 8 * 33)
        sta     screen_ptr + 1
@half:
        ldy     #0
        lda     halves,x
        sta     (screen_ptr),y
        jsr     mirror
        ldy     #16
        sta     (screen_ptr),y
        lda     halves + 8,x
        ldy     #8
        sta     (screen_ptr),y
        inc     screen_ptr
        bne     @next
        inc     screen_ptr + 1
@next:
        inx
        txa
        and     #8
        beq     @half
        txa                             ; over the middle, done too
        clc
        adc     #8
        tax
        lda     screen_ptr              ; C clear
        adc     #16
        sta     screen_ptr
        bcc     @page
        inc     screen_ptr + 1
@page:
        cpx     #5 * 48
        bne     @half
        ; fall through

; ------------------------------------------------------------------------
; Makes the outline's sprites and takes them, hidden yet: black, of double
; width, the sides' of double height too.
; ------------------------------------------------------------------------
make_outline:
        ldx     #3 * SPRITE_H - 1
@row:
        ldy     #2
@byte:
        lda     side_row,y
        sta     CHARSET + 8 * C_SPRITE_TOP,x
        sta     CHARSET + 8 * C_SPRITE_BOTTOM,x
        sta     CHARSET + 8 * C_SPRITE_SIDES,x
        dex
        dey
        bpl     @byte
        txa
        bpl     @row
        ldx     #5
@end:
        lda     end_rows,x
        sta     CHARSET + 8 * C_SPRITE_TOP,x
        lda     last_rows,x
        sta     CHARSET + 8 * C_SPRITE_BOTTOM + 3 * (SPRITE_H - 2),x
        dex
        bpl     @end

        ldx     #SIDES + 2
@sprite:
        txa
        pha
        jsr     sprite_take             ; only the pointer has one
        pla
        tax
        lda     sprite_blocks - 1,x
        sta     SPRITE_POINTERS,x
        lda     #COLOR_BLACK
        sta     VIC_SPR0_COLOR,x
        dex
        bne     @sprite
        lda     #OUR_SPRITES
        sta     VIC_SPR_WIDE
        lda     #%111 << S_SIDES
        sta     VIC_SPR_TALL
        rts

; ------------------------------------------------------------------------
; Mirrors a row of 8 pixels. Keeps X; Y 0.
; ------------------------------------------------------------------------
mirror:
        ldy     #8
@bit:
        lsr     a
        rol     left
        dey
        bne     @bit
        lda     left
        rts

sprite_blocks:
        .byte   SPRITE_BLOCK(C_SPRITE_TOP), SPRITE_BLOCK(C_SPRITE_BOTTOM)
        .byte   SPRITE_BLOCK(C_SPRITE_SIDES), SPRITE_BLOCK(C_SPRITE_SIDES), SPRITE_BLOCK(C_SPRITE_SIDES)

; The outline's rows, 24 pixels, each shown two wide: one of the sides; and
; the first two, with the last two from the second on.
side_row:   .byte %10000000, %00000000, %01000000
end_rows:   .byte %01111111, %11111111, %10000000
last_rows:  .byte %11111111, %11111111, %11000000
            .byte %01111111, %11111111, %10000000

        .include "klondike.inc" ; the shapes

        .if     * - once < KEPT_THERE
        .res    KEPT_THERE - (* - once)
        .endif
