; The rules and the player of chess.s: the board, every legal move, and a
; search for a good one that works in slices.
;
; The board is 16 bytes a row, the left 8 of them its squares, black's side
; first: a8 is $00, h1 $77. A step off it sets a bit of OFF_BOARD. A square
; holds a piece's kind, 1 to 6, with BLACK for black's, or 0; so a piece
; eor side is under 8 for one's own and over 8 for the other's.
;
; A move is two bytes: from and to, the from with PROMOTIONS' bits, which
; a square leaves free. What else is special shows on the board: a pawn
; that goes aslant to an empty square takes in passing, a king that goes
; two squares castles.
;
; What a move changes besides the board is kept for each ply (the p_
; arrays): make writes the next one's, so unmake has only the board to put
; back. ply 0 is the game's position.
;
; level, the program's, is how many plies a search looks, less 1: 0 to
; LEVELS - 1.

PAWN            = 1
KNIGHT          = 2
BISHOP          = 3
ROOK            = 4
QUEEN           = 5
KING            = 6
WHITE           = 0
BLACK           = 8
OFF_BOARD       = $88
NO_SQUARE       = $FF

; The from square's bits: what a pawn becomes. None: a queen.
AS_ROOK         = $08
AS_BISHOP       = $80
AS_KNIGHT       = $88
SQUARE_BITS     = $77

; The rights to castle.
WHITE_SHORT     = 1
WHITE_LONG      = 2
BLACK_SHORT     = 4
BLACK_LONG      = 8

PLIES           = 14            ; the deepest a search looks
P_SIZE          = PLIES + 2     ; entries of each p_ array
BASE            = PLIES + 1     ; the last: where the game began, for p_state
STATES          = 5             ; what of a ply is kept of the game (p_state)
MOVES           = 1024          ; the moves of all its plies
MOVES_LAST      = 768           ; no more are made from here: 256 may come

INFINITE        = 32000
MATE            = 30000         ; less the plies to it
MARGIN          = 200           ; what a capture may gain over its piece's worth
LEVELS          = 4
SLICE           = 4             ; frames the search works at a time
FIFTY           = 100           ; plies without a pawn's move or a capture
ENDGAME         = 26            ; pieces left (weights), from when kings come out

; The order moves are tried in.
O_FIRST         = $FF           ; the last search's best
O_QUEEN         = $F0           ; a pawn that becomes one
O_CAPTURE       = $90           ; + 16 a victim's kind, less the taker's
O_KILLER        = $82           ; refuted the move before elsewhere
O_CASTLE        = $80

; Zero page: the search's from ZP_FIRST on, kept from slice to slice.
ZP_FIRST        = PROGRAM_ZP
side            = ZP_FIRST      ; whose move it is
ply             = ZP_FIRST + 1
from_ptr        = ZP_FIRST + 2  ; the ply's moves: from,
to_ptr          = ZP_FIRST + 4  ; to,
order_ptr       = ZP_FIRST + 6  ; and their order, 0 once tried
count           = ZP_FIRST + 8
quiet_too       = ZP_FIRST + 9  ; generate's: 0 for captures only
square          = ZP_FIRST + 10 ; the piece's,
kind            = ZP_FIRST + 11
dir             = ZP_FIRST + 12
dir_end         = ZP_FIRST + 13
onto            = ZP_FIRST + 14
was_worth       = ZP_FIRST + 15
forward         = ZP_FIRST + 16
start_row       = ZP_FIRST + 17
attack_at       = ZP_FIRST + 18
from            = ZP_FIRST + 19 ; make's: the move, from with its bits,
to              = ZP_FIRST + 20
from_square     = ZP_FIRST + 21 ; and without
piece           = ZP_FIRST + 22 ; generate's too
worth           = ZP_FIRST + 23 ; 2
sign            = ZP_FIRST + 25
score           = ZP_FIRST + 26 ; 2: make's
value           = ZP_FIRST + 28 ; 2: search's, for the side to move
top             = ZP_FIRST + 30
top_at          = ZP_FIRST + 31
hash            = ZP_FIRST + 32 ; 3
ZP_SIZE         = 35
ZP_FREE         = ZP_FIRST + ZP_SIZE

        .segment "BSS"

board:      .res 128
line:       .res 256            ; by the distance of two squares: not 0 when a
                                ; queen could go from one to the other
; The game: where it began (base_, and BASE of p_state), its moves and the
; positions after them.
base_board: .res 128
base_moves: .res 2              ; full moves before it
moves_made: .res 1              ; from there on
h_from:     .res 256            ; from 1 on
h_to:       .res 256            ; 0's: NO_SQUARE
h_piece:    .res 256
h_hash_0:   .res 256            ; from 0, base_'s, on
h_hash_1:   .res 256
h_hash_2:   .res 256
game_side:  .res 1              ; whose move it is in the game

; Each ply: first what the game keeps.
p_state:
p_castle:   .res P_SIZE
p_passing:  .res P_SIZE         ; where a pawn may be taken in passing
p_quiet:    .res P_SIZE         ; plies since a pawn's move or a capture
p_white:    .res P_SIZE         ; where the kings are (king_of)
p_black:    .res P_SIZE
        .assert P_SIZE = 2 * BLACK, error
p_score:    .res P_SIZE         ; the pieces' worth, white's less black's
p_score_hi: .res P_SIZE
p_from:     .res P_SIZE         ; the move made
p_to:       .res P_SIZE
p_moved:    .res P_SIZE         ; its piece, and the one taken
p_taken:    .res P_SIZE
p_check:    .res P_SIZE
p_count:    .res P_SIZE         ; its moves,
p_moves:    .res P_SIZE         ; and where they are
p_moves_hi: .res P_SIZE
p_legal:    .res P_SIZE         ; how many were legal
p_depth:    .res P_SIZE
            .res 1              ; the best value yet. The other side's of the
p_alpha:    .res P_SIZE + 1     ; ply before is what it need not reach (beta,
p_alpha_hi: .res P_SIZE         ; its negative); so there is one at -1 too
p_kill:     .res P_SIZE         ; the last quiet move that refuted one
p_kill_to:  .res P_SIZE

moves_from: .res MOVES          ; each ply's after the one before
moves_to:   .res MOVES
moves_order: .res MOVES
        .assert MOVES .mod 256 = 0, error, "the pointers' low bytes are one"

depth_now:  .res 1              ; think's
best_from:  .res 1              ; the move it found
best_to:    .res 1
slice_from: .res 1
think_stack: .res 1
kept_size:  .res 1              ; the search between slices: 0 not begun
kept_stack: .res 64
kept_zp:    .res ZP_SIZE

        .segment "DATA"

seed:       .byte $57           ; stirred by the moments moves are made

; By kind: where its places are (place_of). A pawn's and a king's are
; written by find_phase, and a pawn's weight by weigh.
place_bits: .byte 0, $80, $00, $04, $08, $0C, $88
weights:    .byte 0, 0, 3, 3, 5, 9, 0

        .segment "RODATA"

; The steps: a rook's, a bishop's, then a knight's.
steps:      .byte <-1, 1, <-16, 16, <-17, <-15, 15, 17
            .byte <-33, <-31, <-18, <-14, 14, 18, 31, 33
; By kind, from KNIGHT on: its first and last.
step_first      = * - KNIGHT
            .byte 8, 4, 0, 0, 0
step_last       = * - KNIGHT
            .byte 15, 7, 3, 7, 7

; What attacks along a step: A_ROOK also is a queen's bit, and A_BISHOP;
; the other two only from the next square.
A_ROOK          = 1
A_BISHOP        = 2
A_KING          = 4
A_PAWN          = 8
; By a piece eor side: none of one's own.
attackers:  .byte 0, 0, 0, 0, 0, 0, 0, 0
            .byte 0, A_PAWN, 0, A_BISHOP, A_ROOK, A_ROOK | A_BISHOP, A_KING
; By the step from the square attacked: white's, then black's.
near:       .byte A_ROOK | A_KING, A_ROOK | A_KING, A_ROOK | A_KING, A_ROOK | A_KING
            .byte A_BISHOP | A_KING | A_PAWN, A_BISHOP | A_KING | A_PAWN
            .byte A_BISHOP | A_KING, A_BISHOP | A_KING
            .byte A_ROOK | A_KING, A_ROOK | A_KING, A_ROOK | A_KING, A_ROOK | A_KING
            .byte A_BISHOP | A_KING, A_BISHOP | A_KING
            .byte A_BISHOP | A_KING | A_PAWN, A_BISHOP | A_KING | A_PAWN

; What a pawn may become.
promotions: .byte 0, AS_ROOK, AS_BISHOP, AS_KNIGHT
promo_kind: .byte QUEEN, ROOK, BISHOP, KNIGHT
promo_order: .byte O_QUEEN, 1, 1, 2

; The squares whose piece moving, or being taken, ends a right to castle.
castle_at:  .byte $00, $04, $07, $70, $74, $77
castle_left:
            .byte <~BLACK_LONG, <~(BLACK_LONG | BLACK_SHORT), <~BLACK_SHORT
            .byte <~WHITE_LONG, <~(WHITE_LONG | WHITE_SHORT), <~WHITE_SHORT

first_row:  .byte ROOK, KNIGHT, BISHOP, QUEEN, KING, BISHOP, KNIGHT, ROOK

; A piece's worth, less the 128 its place has added; the kings' are the same
; and cancel.
worth_low       = * - PAWN
            .byte <(100 - 128), <(320 - 128), <(330 - 128), <(500 - 128), <(900 - 128), 0
worth_high      = * - PAWN
            .byte >(100 - 128), >(320 - 128), >(330 - 128), >(500 - 128), >(900 - 128), 0
; What a capture gains at most (search): the same, with MARGIN.
gain_low        = * - PAWN
            .byte <(100 + MARGIN), <(320 + MARGIN), <(330 + MARGIN), <(500 + MARGIN), <(900 + MARGIN)
gain_high       = * - PAWN
            .byte >(100 + MARGIN), >(320 + MARGIN), >(330 + MARGIN), >(500 + MARGIN), >(900 + MARGIN)

; The chance in each level's choice: a mask of hundredths of a pawn.
chances:    .byte 31, 15, 7, 7

; What a piece's place is worth, hundredths of a pawn + 128, as white sees
; it: columns a to d, the others are the same from the other side; black's
; row is counted from its own. Four kinds beside each other. After Tomasz
; Michniewski's "Simplified evaluation function".
.macro PLACES a1, a2, a3, a4, b1, b2, b3, b4, c1, c2, c3, c4, d1, d2, d3, d4
        .byte   128 + (a1), 128 + (a2), 128 + (a3), 128 + (a4), 128 + (b1), 128 + (b2), 128 + (b3), 128 + (b4)
        .byte   128 + (c1), 128 + (c2), 128 + (c3), 128 + (c4), 128 + (d1), 128 + (d2), 128 + (d3), 128 + (d4)
.endmacro
places:
        ; a knight; a bishop; a rook; a queen
        PLACES  -50,-40,-30,-30,  -20,-10,-10,-10,    0,  0,  0,  0,  -20,-10,-10, -5
        PLACES  -40,-20,  0,  0,  -10,  0,  0,  0,    5, 10, 10, 10,  -10,  0,  0,  0
        PLACES  -30,  0, 10, 15,  -10,  0,  5, 10,   -5,  0,  0,  0,  -10,  0,  5,  5
        PLACES  -30,  5, 15, 20,  -10,  5,  5, 10,   -5,  0,  0,  0,   -5,  0,  5,  5
        PLACES  -30,  0, 15, 20,  -10,  0, 10, 10,   -5,  0,  0,  0,   -5,  0,  5,  5
        PLACES  -30,  5, 10, 15,  -10, 10, 10, 10,   -5,  0,  0,  0,  -10,  0,  5,  5
        PLACES  -40,-20,  0,  5,  -10,  5,  0,  0,   -5,  0,  0,  0,  -10,  0,  0,  0
        PLACES  -50,-40,-30,-30,  -20,-10,-10,-10,    0,  0,  0,  5,  -20,-10,-10, -5
        ; a pawn; late in the game; a king; late in the game
        PLACES    0,  0,  0,  0,    0,  0,  0,  0,  -30,-40,-40,-50,  -50,-40,-30,-20
        PLACES   50, 50, 50, 50,   90, 90, 90, 90,  -30,-40,-40,-50,  -30,-20,-10,  0
        PLACES   10, 10, 20, 30,   60, 60, 60, 60,  -30,-40,-40,-50,  -30,-10, 20, 30
        PLACES    5,  5, 10, 25,   35, 35, 35, 35,  -30,-40,-40,-50,  -30,-10, 30, 40
        PLACES    0,  0,  0, 20,   20, 20, 20, 20,  -20,-30,-30,-40,  -30,-10, 30, 40
        PLACES    5, -5,-10,  0,   10, 10, 10, 10,  -10,-20,-20,-20,  -30,-10, 20, 30
        PLACES    5, 10, 10,-20,    0,  0,  0,  0,   20, 20,  0,  0,  -30,-30,  0,  0
        PLACES    0,  0,  0,  0,    0,  0,  0,  0,   20, 30, 10,  0,  -50,-30,-30,-30

        .segment "CODE"

; ------------------------------------------------------------------------
; Makes the table line, and what else stays; once, first of all.
; ------------------------------------------------------------------------
engine_init:
        ldx     #NO_SQUARE
        stx     h_to
        lda     #<moves_from
        sta     p_moves
        lda     #>moves_from
        sta     p_moves_hi
        ldx     #7
@step:
        lda     #7
        sta     count
        lda     #0
@far:
        clc
        adc     steps,x
        tay
        sta     line,y                  ; never 0
        dec     count
        bne     @far
        dex
        bpl     @step
        rts

; ------------------------------------------------------------------------
; Puts the pieces up for a new game.
; ------------------------------------------------------------------------
new_game:
        ldx     #127
        lda     #0
@clear:
        sta     board,x
        dex
        bpl     @clear
        stx     p_passing               ; NO_SQUARE
        sta     p_quiet
        sta     base_moves
        sta     base_moves + 1
        sta     side
        sta     ply
        sta     game_side
        ldx     #7
@column:
        lda     first_row,x
        sta     board + $70,x
        ora     #BLACK
        sta     board,x
        lda     #PAWN
        sta     board + $60,x
        lda     #PAWN | BLACK
        sta     board + $10,x
        dex
        bpl     @column
        lda     #WHITE_SHORT | WHITE_LONG | BLACK_SHORT | BLACK_LONG
        sta     p_castle
        lda     #$74
        sta     p_white
        lda     #$04
        sta     p_black
        ; fall through

; The game begins with the board as it is, for Undo.
set_base:
        ldx     #127
@square:
        lda     board,x
        sta     base_board,x
        dex
        bpl     @square
        ldx     #(STATES - 1) * P_SIZE
        ldy     #(STATES - 1) * P_SIZE + BASE
        jsr     copy_state
        lda     #0
        sta     moves_made
        ; fall through

; ------------------------------------------------------------------------
; Notes the hash of the position after moves_made moves.
; ------------------------------------------------------------------------
note_hash:
        jsr     make_hash
        ldy     moves_made
        lda     hash
        sta     h_hash_0,y
        lda     hash + 1
        sta     h_hash_1,y
        lda     hash + 2
        sta     h_hash_2,y
        rts

; ------------------------------------------------------------------------
; Makes from, to in the game, and notes it.
; ------------------------------------------------------------------------
commit:
        jsr     ready
        inc     moves_made
        ldy     moves_made
        lda     from
        sta     h_from,y
        and     #SQUARE_BITS
        tax
        lda     to
        sta     h_to,y
        lda     board,x
        sta     h_piece,y
        jsr     make_real
        lda     moves_made
        cmp     #254                    ; even: white begins
        bne     note_hash

        ; No room for more.
        lda     base_moves
        clc
        adc     #254 / 2
        sta     base_moves
        bcc     set_base
        inc     base_moves + 1
        bne     set_base                ; always

; ------------------------------------------------------------------------
; Makes from, to on ply 0, which it stays. Gives N clear.
; ------------------------------------------------------------------------
make_real:
        jsr     make
        sta     game_side
        ldx     #(STATES - 1) * P_SIZE + 1
        ldy     #(STATES - 1) * P_SIZE
        jsr     copy_state
        ; fall through

; ------------------------------------------------------------------------
; Has the engine begin at the game's position, and the next think_on a new
; search. Gives A 0.
; ------------------------------------------------------------------------
ready:
        lda     game_side
        sta     side
        lda     #0
        sta     ply
        sta     kept_size
replayed:
        rts

; Copies p_state from an entry to another, X and Y in the last array.
copy_state:
        lda     p_state,x
        sta     p_state,y
        txa
        sec
        sbc     #P_SIZE
        tax
        tya
        sbc     #P_SIZE
        tay
        bcs     copy_state
        rts

; ------------------------------------------------------------------------
; Goes back to the game as it was after some of its moves.
;
; @param A  how many
; ------------------------------------------------------------------------
replay:
        sta     top                     ; make leaves it alone
        ldx     #127
@square:
        lda     base_board,x
        sta     board,x
        dex
        bpl     @square
        ldx     #(STATES - 1) * P_SIZE + BASE
        ldy     #(STATES - 1) * P_SIZE
        jsr     copy_state
        lda     #0
        sta     moves_made
        sta     game_side
        jsr     ready
@move:
        ldy     moves_made
        cpy     top
        beq     replayed
        iny
        sty     moves_made
        lda     h_from,y
        sta     from
        lda     h_to,y
        sta     to
        jsr     make_real
        bpl     @move                   ; always

; ------------------------------------------------------------------------
; Works out the position's hash: a cyclic redundancy check of 24 bits over
; each square's piece and what else tells positions apart.
; ------------------------------------------------------------------------
make_hash:
        ldx     ply
        lda     side
        sta     hash
        lda     p_passing,x
        sta     hash + 1
        lda     p_castle,x
        sta     hash + 2
        ldx     #$77
@square:
        lda     board,x
        eor     hash
        sta     hash
        ldy     #4
@bit:
        lsr     hash + 2
        ror     hash + 1
        ror     hash
        bcc     @next
        lda     hash + 2
        eor     #$E1                    ; x^24 + x^23 + x^22 + x^17 + 1
        sta     hash + 2
@next:
        dey
        bne     @bit
        dex
        bmi     hashed
        txa
        and     #SQUARE_BITS
        tax
        bpl     @square                 ; always

; ------------------------------------------------------------------------
; Counts how often the game had the position hash tells.
;
; @return X  how often
; ------------------------------------------------------------------------
count_same:
        ldx     #0
        ldy     moves_made
@position:
        lda     h_hash_0,y
        cmp     hash
        bne     @next
        lda     h_hash_1,y
        cmp     hash + 1
        bne     @next
        lda     h_hash_2,y
        cmp     hash + 2
        bne     @next
        inx
@next:
        dey
        cpy     #$FF
        bne     @position
hashed:
        rts

; ------------------------------------------------------------------------
; What a piece's place is worth.
;
; @param A  the piece
; @param Y  the square; changed
; @return A  it, from 0 on; X the piece's kind
; ------------------------------------------------------------------------
place_of:
        cmp     #BLACK
        and     #7
        tax
        tya
        bcc     @white
        eor     #$70
@white:
        tay
        and     #4
        beq     @left
        tya
        eor     #7
        tay
@left:
        tya
        ora     place_bits,x
        tay
        lda     places,y
        rts

; ------------------------------------------------------------------------
; Adds a piece to score, or takes it away (drop_worth).
;
; @param A  the piece
; @param Y  its square
; ------------------------------------------------------------------------
drop_worth:
        ldx     #BLACK
        .byte   $2C                     ; bit $xxxx: skips the next ldx
add_worth:
        ldx     #WHITE
        stx     sign
        tax
        eor     sign
        sta     sign
        txa
        jsr     place_of
        clc
        adc     worth_low,x
        sta     worth
        lda     worth_high,x
        adc     #0
        sta     worth + 1
        lda     sign
        and     #BLACK
        bne     @less
        clc
        lda     score
        adc     worth
        sta     score
        lda     score + 1
        adc     worth + 1
        sta     score + 1
        rts
@less:
        sec
        lda     score
        sbc     worth
        sta     score
        lda     score + 1
        sbc     worth + 1
        sta     score + 1
        rts

; Gives A the square of side's king, and X ply.
king_of:
        lda     side                    ; p_white's entry, or p_black's
        asl     a
        adc     ply
        tax
        lda     p_white,x
        ldx     ply
        rts

; ------------------------------------------------------------------------
; Tells whether side's king is attacked.
;
; @return C  set when it is
; ------------------------------------------------------------------------
in_check:
        jsr     king_of
        ; fall through

; ------------------------------------------------------------------------
; Tells whether the other side attacks a square of side's.
;
; @param A  the square
; @return C  set when it does
; ------------------------------------------------------------------------
attacked:
        sta     attack_at
        ldy     #15
@knight:
        lda     attack_at
        clc
        adc     steps,y
        tax
        and     #OFF_BOARD
        bne     @next_knight
        lda     board,x
        eor     side
        cmp     #KNIGHT | BLACK
        beq     @yes
@next_knight:
        dey
        cpy     #8
        bcs     @knight

@line:
        lda     attack_at
@further:
        clc
        adc     steps,y
        tax
        and     #OFF_BOARD
        bne     @next_line
        lda     board,x
        bne     @piece
        txa
        bpl     @further                ; always
@piece:
        stx     worth
        eor     side
        tax
        lda     attackers,x
        beq     @next_line
        sta     worth + 1
        tya
        ora     side
        tax
        lda     near,x
        and     worth + 1
        beq     @next_line
        cmp     #A_KING
        bcc     @yes                    ; from any distance
        lda     attack_at
        clc
        adc     steps,y
        cmp     worth
        beq     @yes
@next_line:
        dey
        bpl     @line
        clc
        rts
@yes:
        sec
        rts

; ------------------------------------------------------------------------
; Points the three pointers at the ply's moves.
;
; @return X  ply
; ------------------------------------------------------------------------
point_moves:
        ldx     ply
        lda     p_moves,x
        sta     from_ptr
        sta     to_ptr
        sta     order_ptr
        lda     p_moves_hi,x
        sta     from_ptr + 1
        clc
        adc     #>MOVES
        sta     to_ptr + 1
        adc     #>MOVES
        sta     order_ptr + 1
        rts

; ------------------------------------------------------------------------
; Finds side's moves, those that leave its king attacked too, after the
; ply before's. p_check must be known.
;
; @param A  0 for only captures and pawns that become a queen, else all
; ------------------------------------------------------------------------
generate:
        sta     quiet_too
        jsr     point_moves
        lda     #0
        sta     count
        ldx     #<-16
        ldy     #$60
        lda     side
        beq     @sides
        ldx     #16
        ldy     #$10
@sides:
        stx     forward
        sty     start_row

        ldx     #$77
@square:
        lda     board,x
        beq     @next
        sta     piece
        eor     side
        cmp     #BLACK
        bcs     @next
        stx     square
        sta     kind
        jsr     moves_of
        ldx     square
@next:
        dex
        bmi     @done
        txa
        and     #SQUARE_BITS
        tax
        bpl     @square                 ; always
@done:
        ; The next ply's come after them.
        ldx     ply
        lda     count
        sta     p_count,x
        clc
        adc     p_moves,x
        sta     p_moves + 1,x
        lda     p_moves_hi,x
        adc     #0
        sta     p_moves_hi + 1,x
        rts

; The moves of the piece on square. First what its place is worth, for
; add_quiet.
moves_of:
        lda     quiet_too
        beq     @noted
        lda     piece
        ldy     square
        jsr     place_of
        sta     was_worth
@noted:
        lda     kind
        cmp     #PAWN
        bne     @no_pawn
        jmp     pawn_moves
@no_pawn:
        ldx     kind
        lda     step_first,x
        sta     dir_end
        ldy     step_last,x
@step:
        ldx     square
@on:
        txa
        clc
        adc     steps,y
        tax
        and     #OFF_BOARD
        bne     @next
        lda     board,x
        beq     @empty
        eor     side
        cmp     #BLACK
        bcc     @next                   ; one's own
        and     #7
        jsr     add_capture
        bpl     @next                   ; always
@done:
        rts
@empty:
        lda     quiet_too
        beq     @free
        jsr     add_quiet
@free:
        lda     kind                    ; a bishop, a rook and a queen go on
        cmp     #BISHOP
        bcc     @next
        cmp     #KING
        bcc     @on
@next:
        dey
        bmi     @last
        cpy     dir_end
        bcs     @step
@last:
        lda     kind
        cmp     #KING
        bne     @done
        lda     quiet_too
        beq     @done
        ; fall through to castling

        ; Castling: a right, no check, the squares between empty, and the
        ; one the king passes not attacked (where it ends, is_illegal
        ; sees).
        ldx     ply
        lda     p_check,x
        bne     @done
        lda     p_castle,x
        ldx     side
        beq     @rights
        lsr     a
        lsr     a
@rights:
        lsr     a
        pha
        bcc     @long
        ldx     square
        lda     board + 1,x
        ora     board + 2,x
        bne     @long
        inx
        txa
        jsr     attacked
        bcs     @long
        ldx     square
        inx
        inx
        jsr     add_castling
@long:
        pla
        lsr     a
        bcc     @done
        ldx     square
        lda     board - 1,x
        ora     board - 2,x
        ora     board - 3,x
        bne     @done
        dex
        txa
        jsr     attacked
        bcs     @done
        ldx     square
        dex
        dex
        ; fall through

; Adds the king's castling to X.
add_castling:
        stx     onto
        lda     #O_CASTLE
        jmp     add_move

; The moves of the pawn on square.
pawn_moves:
        lda     square
        clc
        adc     forward
        tax
        lda     board,x
        bne     @aslant
        txa
        jsr     is_last_row
        bne     @one
        jsr     add_promotions
        beq     @aslant                 ; always
@one:
        lda     quiet_too
        beq     @aslant
        jsr     add_quiet
        lda     square
        and     #$70
        cmp     start_row
        bne     @aslant
        txa
        clc
        adc     forward
        tax
        lda     board,x
        bne     @aslant
        jsr     add_quiet

@aslant:
        lda     square
        clc
        adc     forward
        tax
        dex
        jsr     @take                   ; keeps X
        inx
        inx
@take:
        txa
        and     #OFF_BOARD
        bne     @done
        lda     board,x
        beq     @passing
        eor     side
        cmp     #BLACK
        bcc     @done
        and     #7
        tay
        txa
        jsr     is_last_row
        beq     add_promotions
        tya
        bne     add_capture             ; always
@passing:
        ldy     ply
        txa
        cmp     p_passing,y
        bne     @done
        lda     #PAWN
        bne     add_capture             ; always
@done:
        rts

; Tells whether square A is on the first or the last row: Z set. Keeps X, Y.
is_last_row:
        and     #$70
        beq     @done
        cmp     #$70
@done:
        rts

; Adds a pawn's move to X as each piece it may become, or a queen only.
; Gives Z set.
add_promotions:
        stx     onto
        ldy     #0
@each:
        lda     square
        pha
        ora     promotions,y
        sta     square
        lda     promo_order,y
        sty     dir
        jsr     add_move
        pla
        sta     square
        lda     quiet_too
        beq     @done
        iny
        cpy     #4
        bne     @each
@done:
        rts

; ------------------------------------------------------------------------
; Adds a move from square, taking a piece or not. Keeps X and Y.
;
; @param X  to
; @param A  the kind taken (add_capture)
; ------------------------------------------------------------------------
add_capture:
        stx     onto
        sty     dir
        asl     a
        asl     a
        asl     a
        asl     a
        adc     #O_CAPTURE              ; C clear
        sec
        sbc     kind
        bmi     add_move                ; always

add_quiet:
        stx     onto
        sty     dir
        ldx     ply
        lda     onto
        cmp     p_kill_to,x
        bne     @place
        lda     square
        cmp     p_kill,x
        bne     @place
        lda     #O_KILLER
        bne     add_move                ; always
@place:
        ; By what its place gains: 64 more or less a quarter of it, + 1.
        lda     piece
        ldy     onto
        jsr     place_of
        sec
        sbc     was_worth
        ror     a                       ; C: it does not lose
        lsr     a
        clc
        adc     #1
        ; fall through

; Adds square, onto with the order A. Gives X onto and Y dir, N clear.
add_move:
        ldy     count
        sta     (order_ptr),y
        lda     square
        sta     (from_ptr),y
        lda     onto
        sta     (to_ptr),y
        inc     count
        tax
        ldy     dir
        rts

; ------------------------------------------------------------------------
; Makes from, to: the board, the next ply's state, the other side's turn.
; ------------------------------------------------------------------------
make:
        ldx     ply
        lda     from
        sta     p_from,x
        and     #SQUARE_BITS
        sta     from_square
        lda     to
        sta     p_to,x
        lda     p_castle,x
        sta     p_castle + 1,x
        lda     p_white,x
        sta     p_white + 1,x
        lda     p_black,x
        sta     p_black + 1,x
        lda     p_score,x
        sta     score
        lda     p_score_hi,x
        sta     score + 1
        ldy     p_quiet,x
        iny
        tya
        sta     p_quiet + 1,x
        lda     #NO_SQUARE
        sta     p_passing + 1,x

        ldy     from_square
        lda     board,y
        sta     p_moved,x
        sta     piece
        lda     #0
        sta     board,y
        ldy     to
        lda     board,y
        sta     p_taken,x
        beq     @not_taken
        jsr     drop_worth
        jsr     not_quiet
@not_taken:
        lda     piece
        ldy     from_square
        jsr     drop_worth
        lda     piece
        and     #7
        cmp     #PAWN
        beq     @pawn
        cmp     #KING
        bne     @place
        jmp     @king

        ; Where it goes.
@place:
        lda     piece
        ldy     to
        sta     board,y
        jsr     add_worth

        ; The rights to castle that are left.
        ldx     ply
        lda     p_castle + 1,x
        beq     @made
        ldy     #5
@right:
        lda     castle_at,y
        cmp     from_square
        beq     @ends
        cmp     to
        bne     @next
@ends:
        lda     p_castle + 1,x
        and     castle_left,y
        sta     p_castle + 1,x
@next:
        dey
        bpl     @right
@made:
        lda     score
        sta     p_score + 1,x
        lda     score + 1
        sta     p_score_hi + 1,x
        inc     ply
        jmp     other_side

@pawn:
        jsr     not_quiet
        lda     to
        jsr     is_last_row
        bne     @stays
        jsr     becomes
        ora     side
        sta     piece
        bne     @place                  ; always
@stays:
        ; Two squares on: it may be taken in passing, if a pawn is there to
        ; do it (else positions would be told apart that are not).
        lda     to
        eor     from_square
        cmp     #$20
        beq     @two

        ; Aslant to an empty square: that pawn goes.
        and     #7
        beq     @place_it
        ldy     p_taken,x
        bne     @place_it
        eor     from_square
        tay
        lda     #0
        sta     board,y
        lda     side
        eor     #PAWN | BLACK
        jsr     drop_worth
@place_it:
        jmp     @place

@two:
        lda     side
        eor     #PAWN | BLACK
        sta     worth
        ldy     to
        iny
        jsr     @is_there
        dey
        dey
        jsr     @is_there
        jmp     @place
@is_there:
        tya
        and     #OFF_BOARD
        bne     @not_there
        lda     board,y
        cmp     worth
        bne     @not_there
        lda     from_square
        clc
        adc     to
        ror     a
        sta     p_passing + 1,x
@not_there:
        rts

@king:
        lda     side
        asl     a
        adc     ply
        tax
        lda     to
        sta     p_white + 1,x
        jsr     castling_rook
        bcs     @place_it
        lda     #0
        sta     board,y
        lda     side
        ora     #ROOK
        sta     board,x
        stx     top_at
        jsr     drop_worth
        lda     side
        ora     #ROOK
        ldy     top_at
        jsr     add_worth
        jmp     @place

; The ply's quiet moves begin again. Gives X ply.
not_quiet:
        ldx     ply
        lda     #0
        sta     p_quiet + 1,x
        rts

; Gives A the kind the pawn of from becomes. Keeps Y.
becomes:
        lda     from
        and     #OFF_BOARD
        ldx     #4
@which:
        dex
        cmp     promotions,x
        bne     @which
        lda     promo_kind,x
        rts

; Gives the rook's squares when the king castles: Y from, X to, C clear.
castling_rook:
        lda     to
        tax
        tay
        sec
        sbc     from_square
        cmp     #2
        beq     @short
        cmp     #<-2
        sec
        bne     @none
        inx
        dey
        dey
        clc
@none:
        rts
@short:
        dex
        iny
        clc
        rts

; ------------------------------------------------------------------------
; Takes the last move back.
; ------------------------------------------------------------------------
unmake:
        jsr     other_side
        dec     ply
        ldx     ply
        lda     p_from,x
        and     #SQUARE_BITS
        sta     from_square
        tay
        lda     p_moved,x
        sta     board,y
        sta     piece
        ldy     p_to,x
        sty     to
        lda     p_taken,x
        sta     board,y
        bne     @done
        lda     piece
        and     #7
        cmp     #KING
        beq     @king
        cmp     #PAWN
        bne     @done
        lda     to
        eor     from_square
        and     #7
        beq     @done
        eor     from_square
        tay
        lda     side
        eor     #PAWN | BLACK
        sta     board,y
@done:
        rts
@king:
        jsr     castling_rook
        bcs     @done
        lda     #0
        sta     board,x
        lda     side
        ora     #ROOK
        sta     board,y
        rts

; ------------------------------------------------------------------------
; Tells whether the move just made leaves its king attacked. Without a
; check before, only a king's own move, one from a line with it, or taking
; in passing can.
;
; @return C  set when it does
; ------------------------------------------------------------------------
is_illegal:
        jsr     other_side
        jsr     king_of
        ldy     p_check - 1,x
        bne     @look
        sta     attack_at
        lda     p_moved - 1,x
        and     #7
        cmp     #KING
        beq     @look
        lda     p_to - 1,x
        cmp     p_passing - 1,x
        beq     @look
        lda     from_square
        sec
        sbc     attack_at
        tay
        lda     line,y
        clc
        beq     @done
@look:
        jsr     in_check
@done:
        ; fall through

; It is the other side's turn. Gives A side; keeps C.
other_side:
        lda     side
        eor     #BLACK
        sta     side
        rts

; Makes move Y of the ply's.
;
; @return C  set when it is not legal, and taken back
try_move:
        lda     (from_ptr),y
        sta     from
        lda     (to_ptr),y
        sta     to
        jsr     make
        jsr     is_illegal
        bcc     @legal
        jsr     unmake
        sec
@legal:
        rts

; ------------------------------------------------------------------------
; Finds the game's legal moves, on ply 0.
;
; @return A  how many (p_count too); p_check
; ------------------------------------------------------------------------
legal_moves:
        jsr     note_check
        lda     #1
        jsr     generate
        lda     #0
        sta     top                     ; the next to look at
        sta     p_legal
@move:
        ldy     top
        cpy     p_count
        beq     @done
        inc     top
        jsr     try_move
        bcs     @move
        jsr     unmake
        ldy     p_legal
        inc     p_legal
        lda     p_from
        sta     (from_ptr),y
        lda     p_to
        sta     (to_ptr),y
        bpl     @move                   ; always
@done:
        lda     p_legal
        sta     p_count
        rts

; Notes whether side is in check. Gives X ply.
note_check:
        jsr     in_check
        lda     #0
        rol     a
        ldx     ply
        sta     p_check,x
        rts

; ------------------------------------------------------------------------
; Tells whether the pieces left can give no mate: no pawn, rook or queen,
; and one knight or bishop at most.
;
; @return C  clear when they cannot
; ------------------------------------------------------------------------
too_few:
        lda     #9                      ; a pawn as good as a queen
        jsr     weigh
        cmp     #4
        rts

; Gives A the weights of the pieces left added up, a pawn's being A.
weigh:
        sta     weights + PAWN
        lda     #0
        sta     count
        ldx     #127
@weigh:
        lda     board,x
        and     #7
        tay
        lda     weights,y
        clc
        adc     count
        sta     count
        dex
        bpl     @weigh
        rts

; ------------------------------------------------------------------------
; Looks whether it is late in the game, picks the kings' and the pawns'
; places by that, and works the score of ply 0 out afresh.
; ------------------------------------------------------------------------
find_phase:
        lda     #0
        jsr     weigh
        cmp     #ENDGAME + 1
        lda     #$80
        bcs     @set
        lda     #$84
@set:
        sta     place_bits + PAWN
        ora     #$08
        sta     place_bits + KING

        lda     #0
        sta     score
        sta     score + 1
        ldx     #127
@square:
        stx     square
        lda     board,x
        beq     @next
        ldy     square
        jsr     add_worth
@next:
        ldx     square
        dex
        bpl     @square
        lda     score
        sta     p_score
        lda     score + 1
        sta     p_score_hi
        rts

; ------------------------------------------------------------------------
; Goes on with the search for a move, for SLICE frames. In between the
; board, the p_ arrays and the moves are the search's; the zero page and
; its stack are kept here, so it can stop at any depth (pause).
;
; @return C  set when it is not done; clear with the move in best_from and
;            best_to, and the board as it was
; ------------------------------------------------------------------------
think_on:
        lda     ticks
        sta     slice_from
        tsx
        stx     think_stack
        ldy     kept_size
        beq     think
        ldx     #ZP_SIZE - 1
@byte:
        lda     kept_zp,x
        sta     ZP_FIRST,x
        dex
        bpl     @byte
@stack:
        lda     kept_stack - 1,y
        pha
        dey
        bne     @stack
        rts                             ; to where pause was called

; ------------------------------------------------------------------------
; Ends the slice, when its time is over: goes back from think_on, and on
; from here when that is called again.
; ------------------------------------------------------------------------
pause:
        lda     ticks
        sec
        sbc     slice_from
        cmp     #SLICE
        bcc     @done
        ldy     #0
@stack:
        pla
        sta     kept_stack,y
        iny
        tsx
        cpx     think_stack
        bne     @stack
        sty     kept_size
        ldx     #ZP_SIZE - 1
@byte:
        lda     ZP_FIRST,x
        sta     kept_zp,x
        dex
        bpl     @byte
        sec
@done:
        rts                             ; C clear when not: no one looks

; ------------------------------------------------------------------------
; Finds a move: searches a ply deep, then deeper, to the level's depth, each
; time the best of the last first.
; ------------------------------------------------------------------------
think:
        jsr     ready
        sta     depth_now
        jsr     find_phase
@deeper:
        inc     depth_now
        lda     depth_now
        sta     p_depth
        lda     #<-INFINITE
        .assert <-INFINITE = 0, error
        sta     p_alpha
        sta     p_alpha - 1
        lda     #>-INFINITE
        sta     p_alpha_hi
        sta     p_alpha_hi - 1
        jsr     search
        ldx     p_legal
        dex
        beq     @done                   ; no choice
        lda     value + 1               ; a mate, for either side
        bpl     @size
        eor     #$FF
@size:
        cmp     #>(MATE - 100)
        bcs     @done
        lda     level
        cmp     depth_now
        bcs     @deeper
@done:
        clc
        rts

; ------------------------------------------------------------------------
; Gives the value of the ply's position to side: looks p_depth plies on,
; then at captures only, until none pays. Exact between p_alpha and beta,
; what the other side has already: when it is more, any value from beta on.
; Calls itself for each move.
;
; @return value  it
; ------------------------------------------------------------------------
search:
        jsr     pause
        ldx     ply
        lda     #0
        sta     p_legal,x
        lda     p_quiet,x
        cmp     #FIFTY
        bcs     no_value
        lda     p_depth,x
        bne     @moves

        ; No plies left: the pieces as they stand, or what a capture makes
        ; of them.
        jsr     stand_value
        jsr     to_beta
        bpl     @done
        jsr     raise_alpha
        cpx     #PLIES
        bcs     give_alpha
        lda     p_moves_hi,x            ; room for 256 more?
        cmp     #>(moves_from + MOVES_LAST)
        bcs     give_alpha
@moves:
        jsr     note_check
        lda     p_depth,x
        jsr     generate
        ldx     ply
        bne     next_move

        ; Ply 0's: the best of the last search first.
        ldy     p_count
@move:
        dey
        lda     (from_ptr),y
        cmp     best_from
        bne     @next
        lda     (to_ptr),y
        cmp     best_to
        bne     @next
        lda     #O_FIRST
        sta     (order_ptr),y
@next:
        tya
        bne     @move
        beq     next_move               ; always
@done:
        rts

no_value:
        lda     #0
        sta     value
        beq     value_high              ; always

        ; All tried. No legal one: mate or stalemate.
all_tried:
        lda     p_depth,x
        beq     give_alpha
        lda     p_legal,x
        bne     give_alpha
        lda     p_check,x
        beq     no_value
        txa                             ; the later the better
        ora     #<-MATE
        .assert (<-MATE & 15) = 0, error
        sta     value
        lda     #>-MATE
        bne     value_high              ; always
give_alpha:
        lda     p_alpha,x
        sta     value
        lda     p_alpha_hi,x
value_high:
        sta     value + 1
        rts

        ; The next move, the most promising first.
next_move:
        jsr     point_moves
        ldy     p_count,x
        beq     all_tried
        lda     #0
        sta     top
@look:
        dey
        lda     (order_ptr),y
        cmp     top
        bcc     @less
        sta     top
        sty     top_at
@less:
        tya
        bne     @look
        ldy     top
        beq     all_tried

        ; Only captures: one that cannot bring the value up to alpha ends
        ; it, as those left take no more. (Not a pawn that becomes a queen.)
        lda     p_depth,x
        bne     @try
        tya
        cmp     #O_QUEEN
        bcs     @try
        adc     #6 - O_CAPTURE + 256    ; C clear: 16 a kind, and 0 to 5
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tay
        jsr     stand_value
        clc
        lda     value
        adc     gain_low,y
        sta     value
        lda     value + 1
        adc     gain_high,y
        sta     value + 1
        jsr     to_alpha
        bmi     give_alpha

@try:
        ldy     top_at
        lda     #0
        sta     (order_ptr),y
        jsr     try_move
        bcs     next_move

        ldx     ply
        inc     p_legal - 1,x
        cpx     #1
        bne     @plain
        jsr     root_move
        bcs     @valued
        ldx     ply
@plain:
        ldy     p_depth - 1,x
        beq     @leaf
        dey
@leaf:
        tya
        sta     p_depth,x
        lda     p_alpha - 2,x           ; what its side has already
        sta     p_alpha,x
        lda     p_alpha_hi - 2,x
        sta     p_alpha_hi,x
        jsr     search
        jsr     negate
@valued:
        jsr     unmake

        ldx     ply
        jsr     raise_alpha
        bmi     @again
        bne     @not_root
        lda     p_from
        sta     best_from
        lda     p_to
        sta     best_to
@not_root:
        jsr     to_beta
        bmi     @again
        lda     p_taken,x               ; refuted: tried early elsewhere
        bne     @refuted
        lda     p_from,x
        sta     p_kill,x
        lda     p_to,x
        sta     p_kill_to,x
@refuted:
        rts
@again:
        jmp     next_move

; Makes value the ply's alpha when it is more.
;
; @param X  ply
; @return N  set when it is not; else Z by X
raise_alpha:
        jsr     to_alpha
        bmi     raised
        lda     value
        sta     p_alpha,x
        lda     value + 1
        sta     p_alpha_hi,x
        txa
raised:
        rts

; Compares value to alpha: N set when it is not more.
to_alpha:
        clc
        lda     value
        sbc     p_alpha,x
        lda     value + 1
        sbc     p_alpha_hi,x
        bvc     raised
overflow:
        eor     #$80
        rts
; And to beta: N set when it is less.
to_beta:
        clc
        lda     value
        adc     p_alpha - 1,x
        lda     value + 1
        adc     p_alpha_hi - 1,x
        bvs     overflow
        rts

; Gives value: the ply's pieces as they stand, for side. Keeps X and Y.
stand_value:
        lda     p_score,x
        sta     value
        lda     p_score_hi,x
        sta     value + 1
        lda     side
        beq     raised
        ; fall through

; Makes value the other side's.
negate:
        sec
        lda     #0
        sbc     value
        sta     value
        lda     #0
        sbc     value + 1
        sta     value + 1
        rts

; ------------------------------------------------------------------------
; A move of ply 0 made: worth a little more or less by chance, the same at
; each depth, so games differ; and one back to a position the game had is a
; draw.
;
; @return C  set when it is, with value 0
; ------------------------------------------------------------------------
root_move:
        lda     to
        asl     a
        adc     from
        eor     seed
        ldy     level
        and     chances,y
        clc
        adc     p_score + 1
        sta     p_score + 1
        bcc     @no_carry
        inc     p_score_hi + 1
@no_carry:
        lda     p_quiet + 1
        cmp     #4
        bcc     @done
        jsr     make_hash
        jsr     count_same
        cpx     #1
        bcc     @done
        jmp     no_value                ; keeps C
@done:
        rts
