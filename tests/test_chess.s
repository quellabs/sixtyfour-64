; Unit test of Chess (apps/chess.s and chesseng.inc, assembled in whole),
; run under sim65, with stand-ins for the desktop's routines. The
; characters clear of the menu bar's; the moves of four positions counted
; to a depth against the known numbers (castling, taking in passing,
; promotions, pins and checks), and nothing left behind; the computer's
; moves, the same thought in one go and stopped at every position; games
; played with the mouse and the keys: marks, dragging, promotion, mate,
; a position three times, Undo; nothing written past the board.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/chess.s"
        .include "sounds.inc"

        .export _main
        .import _exit

; Not evaluated in a relocatable file, so here.
        .assert WORDS_SIZE < 256 && HALVES_SIZE < 256, lderror, "one index"

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "BSS"

t_guard:    .res 16             ; right after the program's
t_check:    .res 1
t_frames:   .res 1              ; the timer's
t_shape:    .res 1              ; the pointer's
t_nodes:    .res 3
t_depth:    .res 1
t_next:     .res PLIES + 2
t_from:     .res 1              ; what think found in one go
t_to:       .res 1
t_slices:   .res 1
t_script:   .res 1              ; get_event's: how far it is
t_up_x:     .res 1              ; where the button goes up
t_up_y:     .res 1
t_moving:   .res 1              ; not 0: the pointer moves before that
t_position: .res 1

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
.macro KEY code
        SEND    EV_KEY_DOWN, code, 0, 0
.endmacro

; Squares by file (0 to 7) and rank (1 to 8), white at the bottom.
.repeat 8, f
.repeat 8, r
        .ident(.sprintf("SQ_%d%d", f, r + 1)) = (7 - r) * 16 + f
.endrepeat
.endrepeat
.define AT_X(file) (BOARD_X + 2 * (file) + 1)
.define AT_Y(rank) (BOARD_Y + 2 * (8 - (rank)))

; A click: the button goes up where it went down.
.macro CLICK file, rank
        lda     #AT_X(file)
        sta     t_up_x
        lda     #AT_Y(rank)
        sta     t_up_y
        SEND    EV_MOUSE_DOWN, AT_X(file), AT_Y(rank), BUTTON_LEFT
.endmacro
.macro MOVE f1, r1, f2, r2
        CLICK   {f1}, {r1}
        CLICK   {f2}, {r2}
.endmacro

_main:
        lda     #0
        sta     t_check
        sta     ticks
        sta     t_script
        sta     t_moving
        ldx     #15
        lda     #$A5
@guard:
        sta     t_guard,x
        dex
        bpl     @guard
        STAND_IN clear_event, t_clear
        STAND_IN timer_set, t_timer
        HEAR_SOUNDS
        STAND_IN get_event, t_get
        STAND_IN pointer_set, t_pointer

        ; The characters: the menu bar's 20 and the texts' are not touched.
        ldx     #0
        lda     #$42
@set:
        .repeat 8, n
        sta     CHARSET + n * $100,x
        .endrepeat
        inx
        bne     @set
        jsr     make_coords
        jsr     make_shapes
        ldx     #KEPT - 1
@kept:
        inc     t_check
        lda     t_kept,x
        jsr     point_shape
        ldy     #7
@row:
        lda     (screen_ptr),y
        cmp     #$42
        bne     @bad
        dey
        bpl     @row
        dex
        bpl     @kept
        bmi     @letters
@bad:
        jmp     t_fail
@letters:
        ldx     #' '
@letter:
        txa
        jsr     point_shape
        ldy     #7
@same:
        lda     (screen_ptr),y
        cmp     #$42
        bne     @bad
        dey
        bpl     @same
        inx
        cpx     #'z' + 1
        bne     @letter

        ; The moves, counted.
        jsr     engine_init
        lda     #0
        sta     t_position
@position:
        jsr     t_count
        inc     t_position
        lda     t_position
        cmp     #COUNTED
        bne     @position

        ; The computer's moves: mate in one, a queen to be had, and a
        ; position with much to look at; level 1.
        lda     #1
        sta     level
@think:
        jsr     t_think
        inc     t_position
        lda     t_position
        cmp     #POSITIONS
        bne     @think

        ; A game, two players.
        lda     #0
        sta     computer + 1
        jsr     new_game
        jsr     turn
        jsr     draw_all
        EXPECT  status, W_MOVE
        EXPECT  p_count, 20
        EXPECT  t_frames, 0

        ; The knight's marks; another piece; an empty square.
        CLICK   6, 1
        EXPECT  picked, SQ_61
        EXPECT  {marks + SQ_53}, TO_EMPTY
        EXPECT  {marks + SQ_73}, TO_EMPTY
        EXPECT  {marks + SQ_42}, 0
        EXPECT  {t_cell + TO_COLOR + (2 * (8 - 3)) * COLUMNS + 2 * 5}, COLOR_GREEN
        CLICK   4, 2
        EXPECT  picked, SQ_42
        EXPECT  {marks + SQ_53}, 0
        EXPECT  {marks + SQ_44}, TO_EMPTY
        CLICK   4, 2                    ; again: hidden, and again: shown
        EXPECT  picked, NO_SQUARE
        EXPECT  {marks + SQ_44}, 0
        CLICK   4, 2
        EXPECT  picked, SQ_42
        EXPECT  {marks + SQ_44}, TO_EMPTY
        CLICK   4, 6
        EXPECT  picked, NO_SQUARE
        EXPECT  {marks + SQ_44}, 0
        CLICK   4, 7                    ; black's
        EXPECT  picked, NO_SQUARE

        ; Dragged; let go where it cannot, it stays.
        inc     t_moving
        lda     #AT_X(4)
        sta     t_up_x
        lda     #AT_Y(5)
        sta     t_up_y
        SEND    EV_MOUSE_DOWN, AT_X(4), AT_Y(2), BUTTON_LEFT
        EXPECT  picked, SQ_42
        EXPECT  t_shape, POINTER_ARROW
        EXPECT  carried, $80
        lda     #AT_Y(4)
        sta     t_up_y
        SEND    EV_MOUSE_DOWN, AT_X(4), AT_Y(2), BUTTON_LEFT
        EXPECT  {shown + SQ_44}, PAWN
        EXPECT  {shown + SQ_42}, 0
        EXPECT  status, W_MOVE
        EXPECT  {h_to + 1}, SQ_44
        EXPECT  game_side, BLACK
        dec     t_moving

        ; To castling, taking in passing and a mark that takes.
        QUIET
        MOVE    0, 7, 0, 6
        SOUNDS  s_move
        MOVE    4, 4, 4, 5
        MOVE    3, 7, 3, 5
        CLICK   4, 5
        EXPECT  {marks + SQ_36}, TO_TAKE
        EXPECT  {marks + SQ_46}, TO_EMPTY
        QUIET
        CLICK   3, 6
        SOUNDS  s_take
        EXPECT  {shown + SQ_35}, 0
        EXPECT  {shown + SQ_36}, PAWN
        MOVE    0, 6, 0, 5
        MOVE    6, 1, 5, 3
        MOVE    0, 5, 0, 4
        MOVE    5, 1, 4, 2
        MOVE    0, 4, 0, 3
        MOVE    4, 1, 6, 1
        EXPECT  {shown + SQ_61}, KING
        EXPECT  {shown + SQ_51}, ROOK
        EXPECT  {shown + SQ_71}, 0

        ; The moves on the sheet: the last line is castling, the first the
        ; second full move.
        EXPECT  moves_made, 11
        ldx     #TEXT_W - 1
        inc     t_check
@castled:
        lda     SCREEN + (MOVES_Y + 4) * COLUMNS + TEXT_X,x
        cmp     t_castled,x
        bne     @not
        lda     SCREEN + (MOVES_Y + 3) * COLUMNS + TEXT_X,x
        cmp     t_bishop,x
        bne     @not
        dex
        bpl     @castled
        bmi     @undo
@not:
        jmp     t_fail

        ; Back, castling, the pawn taken in passing and all.
@undo:
        KEY     'u'
        EXPECT  {shown + SQ_41}, KING
        EXPECT  {shown + SQ_71}, ROOK
        EXPECT  moves_made, 10
        ldx     #6
@more:
        txa
        pha
        KEY     'U'
        pla
        tax
        dex
        bne     @more
        EXPECT  moves_made, 4
        EXPECT  {shown + SQ_35}, PAWN | BLACK
        EXPECT  {shown + SQ_45}, PAWN
        CLICK   4, 5
        EXPECT  {marks + SQ_36}, TO_TAKE

        ; A pawn that becomes a knight; first not after all.
        KEY     'n'
        EXPECT  moves_made, 0
        MOVE    0, 2, 0, 4
        MOVE    1, 7, 1, 5
        MOVE    0, 4, 1, 5
        MOVE    7, 7, 7, 6
        MOVE    1, 5, 1, 6
        MOVE    7, 6, 7, 5
        MOVE    1, 6, 0, 7
        MOVE    7, 5, 7, 4
        MOVE    0, 7, 1, 8              ; takes the knight there
        EXPECT  status, W_PROMOTES
        KEY     'n'                     ; no new game
        EXPECT  {shown + SQ_18}, KNIGHT
        EXPECT  status, W_MOVE
        EXPECT  moves_made, 9
        KEY     'u'
        MOVE    0, 7, 1, 8
        EXPECT  status, W_PROMOTES
        CLICK   4, 4
        EXPECT  status, W_MOVE
        EXPECT  moves_made, 8
        MOVE    0, 7, 1, 8
        SEND    EV_MOUSE_DOWN, TEXT_X + 4, PICK_Y, BUTTON_LEFT
        EXPECT  {shown + SQ_18}, ROOK
        ldx     #TEXT_W - 1
        inc     t_check
@rook:
        lda     SCREEN + (MOVES_Y + 4) * COLUMNS + TEXT_X,x
        cmp     t_rook,x
        bne     @not_rook
        dex
        bpl     @rook
        bmi     @mate
@not_rook:
        jmp     t_fail

        ; The fool's mate.
@mate:
        SEND    EV_MOUSE_DOWN, TEXT_X, LINES_Y + 1, BUTTON_LEFT
        EXPECT  moves_made, 0
        MOVE    5, 2, 5, 3
        MOVE    4, 7, 4, 5
        MOVE    6, 2, 6, 4
        QUIET
        MOVE    3, 8, 7, 4
        SOUNDS  s_move, s_won
        EXPECT  status, W_MATED
        CLICK   4, 2
        EXPECT  picked, NO_SQUARE

        ; The same, black being the computer's: lost. Then a check.
        KEY     'n'
        MOVE    5, 2, 5, 3
        MOVE    4, 7, 4, 5
        MOVE    6, 2, 6, 4
        QUIET
        inc     computer + 1
        MOVE    3, 8, 7, 4
        SOUNDS  s_move, s_lost
        dec     computer + 1
        KEY     'n'
        MOVE    4, 2, 4, 4
        MOVE    5, 7, 5, 5
        QUIET
        MOVE    3, 1, 7, 5
        EXPECT  status, W_CHECK
        SOUNDS  s_move, s_check

        ; A position for the third time.
        KEY     'n'
        ldx     #2
@again:
        txa
        pha
        MOVE    6, 1, 5, 3
        MOVE    6, 8, 5, 6
        EXPECT  status, W_MOVE
        MOVE    5, 3, 6, 1
        QUIET
        MOVE    5, 6, 6, 8
        pla
        tax
        dex
        beq     @thrice
        jmp     @again
@thrice:
        EXPECT  status, W_REPEATED
        SOUNDS  s_move, s_draw
        KEY     'u'
        EXPECT  status, W_MOVE

        ; Against the computer, as white; Undo takes both back, and while it
        ; thinks its player's.
        KEY     'n'
        KEY     'b'
        EXPECT  computer + 1, 1
        QUIET
        MOVE    4, 2, 4, 4
        EXPECT  status, W_THINKS
        EXPECT  t_frames, 1
        SOUNDS  s_move
        CLICK   3, 7                    ; not now
        EXPECT  picked, NO_SQUARE
        KEY     'u'
        EXPECT  status, W_MOVE
        EXPECT  moves_made, 0
        MOVE    4, 2, 4, 4
        SEND    EV_BROADCAST, CM_TIMER, 1, 0
        EXPECT  status, W_MOVE
        EXPECT  moves_made, 2
        KEY     'u'
        EXPECT  moves_made, 0

        ; As black: the board turned, the computer first.
        KEY     'b'
        KEY     'w'
        EXPECT  flip, SQUARE_BITS
        EXPECT  status, W_THINKS
        SEND    EV_BROADCAST, CM_TIMER, 1, 0
        EXPECT  moves_made, 1
        SEND    EV_MOUSE_DOWN, BOARD_X + 15, BOARD_Y + 13, BUTTON_LEFT
        EXPECT  picked, SQ_07
        EXPECT  {marks + SQ_05}, TO_EMPTY
        KEY     'w'
        EXPECT  flip, 0

        ; The other lines.
        KEY     'l'
        EXPECT  level, 2
        KEY     'l'
        KEY     'l'
        EXPECT  level, 0
        KEY     'h'
        EXPECT  hints, 0

        ; So many moves that the game's beginning is moved up: 254.
        KEY     'n'
        ldx     #0
@far:
        stx     t_depth
        txa                             ; a rook to and fro, both sides'
        and     #7
        tax
        lda     t_to_fro,x
        sta     from
        lda     t_to_fro + 8,x
        sta     to
        jsr     commit
        ldx     t_depth
        inx
        cpx     #254
        bne     @far
        EXPECT  moves_made, 0
        EXPECT  base_moves, 127
        jsr     turn
        EXPECT  {shown + SQ_11}, 0
        EXPECT  {shown + SQ_23}, KNIGHT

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

t_cell      = SCREEN + BOARD_Y * COLUMNS + BOARD_X

; ------------------------------------------------------------------------
; Puts position t_position up, on ply 0.
; ------------------------------------------------------------------------
t_set_up:
        ldx     t_position
        lda     t_boards_low,x
        sta     r0
        lda     t_boards_high,x
        sta     r0 + 1
        ldx     #0
        ldy     #0
@square:
        lda     (r0),y
        sta     board,x
        cmp     #KING
        bne     @black
        stx     p_white
@black:
        cmp     #KING | BLACK
        bne     @next
        stx     p_black
@next:
        iny
        inx
        txa
        and     #8
        beq     @square
        txa
        clc
        adc     #8
        tax
        bpl     @square
        ldx     t_position
        lda     t_castles,x
        sta     p_castle
        lda     #NO_SQUARE
        sta     p_passing
        lda     #0
        sta     p_quiet
        sta     ply
        sta     side                    ; white's
        sta     game_side
        sta     moves_made
        lda     #<moves_from
        sta     p_moves
        lda     #>moves_from
        sta     p_moves_hi
        rts

; Fails unless the board is still position t_position's.
t_unchanged:
        inc     t_check
        ldx     #0
        ldy     #0
@square:
        lda     (r0),y
        cmp     board,x
        bne     @bad
        iny
        inx
        txa
        and     #8
        beq     @square
        txa
        clc
        adc     #8
        tax
        bpl     @square
        rts
@bad:
        jmp     t_fail

; ------------------------------------------------------------------------
; Counts the positions t_depths plies on from position t_position.
; ------------------------------------------------------------------------
t_count:
        jsr     t_set_up
        jsr     find_phase
        lda     #0
        sta     t_nodes
        sta     t_nodes + 1
        ldx     t_position
        lda     t_depths,x
        sta     t_depth
        jsr     @node
        inc     t_check
        ldx     t_position
        lda     t_nodes
        cmp     t_counts_low,x
        bne     @bad
        lda     t_nodes + 1
        cmp     t_counts_high,x
        bne     @bad
        jmp     t_unchanged
@bad:
        jmp     t_fail
@node:
        ldx     ply
        cpx     t_depth
        bne     @deeper
        inc     t_nodes
        bne     @back
        inc     t_nodes + 1
@back:
        rts
@deeper:
        jsr     note_check
        lda     #1
        jsr     generate
        ldx     ply
        lda     #0
        sta     t_next,x
@move:
        jsr     point_moves
        lda     t_next,x
        cmp     p_count,x
        beq     @back
        tay
        inc     t_next,x
        lda     (from_ptr),y
        sta     from
        lda     (to_ptr),y
        sta     to
        jsr     make
        jsr     is_illegal
        bcs     @undo
        jsr     @node
@undo:
        jsr     unmake
        jmp     @move

; ------------------------------------------------------------------------
; Has the computer find its move in position t_position, in one go, then
; stopped at every node, the zero page used by others in between; both the
; move it should.
; ------------------------------------------------------------------------
t_think:
        jsr     t_set_up
        jsr     ready
        jsr     think_on                ; ticks stands still
        inc     t_check
        bcs     @bad
        jsr     t_unchanged
        lda     best_from
        sta     t_from
        lda     best_to
        sta     t_to
        inc     t_check
        ldx     t_position
        lda     t_finds,x
        cmp     #NO_SQUARE              ; whatever it finds
        beq     @sliced
        cmp     best_from
        bne     @bad
        lda     t_finds_to,x
        cmp     best_to
        bne     @bad

@sliced:
        lda     pause + 6
        cmp     #$C9                    ; cmp #SLICE
        bne     @bad
        lda     #0
        sta     pause + 7
        sta     t_slices
        jsr     t_set_up
        jsr     ready
@slice:
        ldx     #$8F
        lda     #$5A
@used:
        sta     PROGRAM_ZP,x
        dex
        cpx     #$FF
        bne     @used
        lda     t_slices
        cmp     #$FF
        beq     @many
        inc     t_slices
@many:
        jsr     think_on
        bcs     @slice
        lda     #SLICE
        sta     pause + 7
        jsr     t_unchanged
        inc     t_check
        lda     t_slices
        cmp     #20
        bcc     @bad
        lda     best_from
        cmp     t_from
        bne     @bad
        lda     best_to
        cmp     t_to
        bne     @bad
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
t_pointer:
        sta     t_shape
        rts
; The button goes up at once, or after a move of the pointer.
t_get:
        lda     t_up_x
        sta     event + EVENT_COLUMN
        lda     t_up_y
        sta     event + EVENT_ROW
        lda     t_moving
        beq     @up
        lda     t_script
        eor     #1
        sta     t_script
        beq     @up
        lda     #EV_MOUSE_MOVE
        sta     event
        rts
@up:
        lda     #EV_MOUSE_UP
        sta     event
        rts

        .segment "RODATA"

; What the menu bar and its menu are drawn with (sdk/window.inc).
t_kept:     .byte " Quit", CH_SYSTEM, CH_CBM
            .byte ' ' | REVERSED, 'Q' | REVERSED, 'u' | REVERSED, 'i' | REVERSED
            .byte 't' | REVERSED, CH_SYSTEM | REVERSED, CH_CBM | REVERSED
            .byte CH_HLINE, CH_VLINE, CH_TOPLEFT, CH_TOPRIGHT, CH_BOTTOMLEFT
            .byte CH_BOTTOMRIGHT
KEPT        = * - t_kept

t_bishop:   .byte "  5 Bf1e2 a4a3 "
t_castled:  .byte "  6 O-O        "
t_rook:     .byte "  5 a7b8R      "

; The knights on the queen's side to and fro; ends at 254 with white's out.
t_to_fro:   .byte SQ_11, SQ_18, SQ_23, SQ_26, SQ_11, SQ_18, SQ_23, SQ_26
            .byte SQ_23, SQ_26, SQ_11, SQ_18, SQ_23, SQ_26, SQ_11, SQ_18

; The positions, white to move: first those whose moves are counted (known
; numbers), then those the computer finds a move in.
COUNTED         = 4
POSITIONS       = 7
t_boards_low:   .byte <t_start, <t_kiwi, <t_ends, <t_talk, <t_mate, <t_queen, <t_kiwi
t_boards_high:  .byte >t_start, >t_kiwi, >t_ends, >t_talk, >t_mate, >t_queen, >t_kiwi
t_castles:      .byte 15, 15, 0, 3, 0, 15, 15
t_depths:       .byte 2, 2, 3, 2
t_counts_low:   .byte <400, <2039, <2812, <1486
t_counts_high:  .byte >400, >2039, >2812, >1486
t_finds:        .byte 0, 0, 0, 0, SQ_31, SQ_21, NO_SQUARE
t_finds_to:     .byte 0, 0, 0, 0, SQ_38, SQ_65, 0

; A row of eight, white's pieces in capitals.
.macro RANK text
        .local  char
        .repeat 8, i
        char .set .strat(text, i)
        .if char = '.'
        .byte   0
        .elseif char = 'P'
        .byte   PAWN
        .elseif char = 'N'
        .byte   KNIGHT
        .elseif char = 'B'
        .byte   BISHOP
        .elseif char = 'R'
        .byte   ROOK
        .elseif char = 'Q'
        .byte   QUEEN
        .elseif char = 'K'
        .byte   KING
        .elseif char = 'p'
        .byte   PAWN | BLACK
        .elseif char = 'n'
        .byte   KNIGHT | BLACK
        .elseif char = 'b'
        .byte   BISHOP | BLACK
        .elseif char = 'r'
        .byte   ROOK | BLACK
        .elseif char = 'q'
        .byte   QUEEN | BLACK
        .else
        .byte   KING | BLACK
        .endif
        .endrepeat
.endmacro
.macro BOARD_OF r8, r7, r6, r5, r4, r3, r2, r1
        RANK    r8
        RANK    r7
        RANK    r6
        RANK    r5
        RANK    r4
        RANK    r3
        RANK    r2
        RANK    r1
.endmacro
t_start:    BOARD_OF "rnbqkbnr", "pppppppp", "........", "........", "........", "........", "PPPPPPPP", "RNBQKBNR"
t_kiwi:     BOARD_OF "r...k..r", "p.ppqpb.", "bn..pnp.", "...PN...", ".p..P...", "..N..Q.p", "PPPBBPPP", "R...K..R"
t_ends:     BOARD_OF "........", "..p.....", "...p....", "KP.....r", ".R...p.k", "........", "....P.P.", "........"
t_talk:     BOARD_OF "rnbq.k.r", "pp.Pbppp", "..p.....", "........", "..B.....", "........", "PPP.NnPP", "RNBQK..R"
t_mate:     BOARD_OF "......k.", ".....ppp", "........", "........", "........", "........", ".....PPP", "...R..K."
t_queen:    BOARD_OF "rnb.kbnr", "pppp.ppp", "........", "....p.q.", "....P...", "...P....", "PPP..PPP", "RNBQKBNR"
