; Chess: a full-screen application (screen_take) with characters of its
; own, for one player against the computer, for two, or for the computer
; alone. The rules and the computer's search are in chesseng.inc.
;
; The mouse: press a piece to see where it can go: a green dot on an empty
; square, red for a piece it can take; a click on it again hides that.
; Then click one of those, or drag the piece there with the button held. A
; pawn that reaches the last row asks what it becomes. The lines on the
; sheet beside the board change what they say; their keys are their first
; letters.
;
; A square is 2 by 2 cells. A cell has one colour of its own and the
; paper's, white; so white's pieces are outlines, the dark squares are
; hatched, and a mark is a change of colour.
;
; The computer thinks in slices of SLICE frames, one with each timer event,
; so the menu bar and the sheet go on working. Its search moves the pieces
; on board; what is drawn is shown, the game's position.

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
TO_COLOR        = COLOR_RAM - SCREEN

; Where things are on the screen.
BOARD_X         = 3             ; the squares; a rim of a cell round them
BOARD_Y         = 5
BOARD_CELLS     = 16
SHEET_X         = 21            ; the two sheets
SHEET_W         = 17
STATUS_Y        = 4             ; the first one
STATUS_H        = 9
LINES_Y         = 14            ; and the one with the settings
LINES_H         = 8
TEXT_X          = SHEET_X + 1   ; what they say
TEXT_W          = SHEET_W - 2
MOVES_Y         = STATUS_Y + 3
MOVE_LINES      = 5
PICK_Y          = MOVES_Y + 1   ; the pieces a pawn may become
PICKS           = 4             ; 4 columns each

COLOR_RED       = 2
COLOR_PURPLE    = 4
COLOR_GREEN     = 5
COLOR_BROWN     = 9

; marks: where the piece picked can go, in what colour.
TO_EMPTY        = COLOR_GREEN
TO_TAKE         = COLOR_RED

; What draw_board draws besides pieces, as if they were.
AN_EMPTY        = 7
A_DOT           = AN_EMPTY + 1

; The words. First the lines of the sheet, by their number,
W_WHITE         = 2             ; also a side's name
; then what follows them,
W_GAME          = 6
W_DO            = 7
W_PLAYER        = 8
W_EASY          = 10
W_OFF           = 14
; and how the game stands (status), after the name of the side to move:
W_MOVE          = 16            ; a player moves,
W_CHECK         = 17
W_PROMOTES      = 18            ; and picks what a pawn becomes
W_THINKS        = 19            ; the computer moves
W_MATED         = 20            ; from here on it is over
W_DRAW          = 21            ; before the next instead of the name
W_STALEMATE     = 22
W_FIFTY         = 23
W_REPEATED      = 24
W_TOO_FEW       = 25

LINES           = 6

; Zero page after the engine's, within one call only.
screen_ptr      = ZP_LATER
color_ptr       = ZP_LATER + 2
temp            = ZP_LATER + 4  ; 2

        .segment "TAG"

        APPLICATION 1, init, quit, "CHESS"

        .include "chesseng.inc"
ZP_LATER        = ZP_FREE

        .segment "DATA"

window:     FULL_WINDOW window_class
table:      VIEW table_class, 0, 0, COLUMNS, ROWS, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_BROADCAST

; What each line is set to.
settings:   .byte 0, 0          ; New game and Undo: nothing
computer:   .byte 0, 1          ; whether it plays white, and black
level:      .byte 1
hints:      .byte 1

        .segment "RODATA"

table_class:
        .word   draw_all, handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

keys:       .byte "nuwblh"        ; the lines',
            .byte "qrbn"        ; and the pieces' a pawn may become (promo_kind)
line_seconds: .byte W_GAME, W_DO, W_PLAYER, W_PLAYER, W_EASY, W_OFF
line_masks: .byte 1, 1, LEVELS - 1, 1   ; of computer, level and hints
        .assert LEVELS = 4, error

letters         = * - 2         ; by a piece's kind, from KNIGHT on
            .byte "NBRQK"

; The words, by the numbers above: the last character + $80.
.macro WORD text
        .repeat .strlen(text) - 1, i
        .byte   .strat(text, i)
        .endrepeat
        .byte   .strat(text, .strlen(text) - 1) | $80
.endmacro
words:      WORD "New"
            WORD "Un"
            WORD "White"
            WORD "Black"
            WORD "Level: "
            WORD "Hints: "
            WORD " game"
            WORD "do"
            WORD ": player"
            WORD ": computer"
            WORD "easy"
            WORD "medium"
            WORD "hard"
            WORD "expert"
            WORD "off"
            WORD "on"
            WORD " to move"
            WORD " in check"
            WORD " promotes"
            WORD " thinks..."
            WORD " is mated"
            WORD "Draw: "
            WORD "stalemate"
            WORD "50 moves"
            WORD "3rd time"
            WORD "too few"
WORDS_SIZE      = * - words     ; one index reaches them

; The areas of one character, painted in turn: column, row, width, height,
; character, colour.
areas:      .byte 0, 1, COLUMNS, ROWS, ' ' | REVERSED, COLOR_GREEN
            .byte BOARD_X - 1, BOARD_Y - 1, BOARD_CELLS + 2, BOARD_CELLS + 2, ' ' | REVERSED, COLOR_BROWN
            .byte SHEET_X, STATUS_Y, SHEET_W, STATUS_H, ' ', COLOR_BLACK
            .byte SHEET_X, LINES_Y, SHEET_W, LINES_H, ' ', COLOR_BLACK
            .byte TEXT_X, STATUS_Y + 2, TEXT_W, 1, CH_HLINE, COLOR_BLACK
            .byte TEXT_X, LINES_Y + 1, 1, LINES, ' ', COLOR_BLUE    ; the keys
AREA_SIZE       = 6
AREAS_SIZE      = * - areas

; The sounds: a piece put down, one taken; then, after the move's own, a
; check, a game won, one lost to the computer, a draw.
s_move:     EFFECT  10, $05, $00, 0, 0
            STEP    1, WAVE_NOISE, NOTE_C5, 0
            STEP    5, WAVE_TRIANGLE, NOTE_G3 | NOTE_TIED, -20
            EFFECT_END
s_take:     EFFECT  15, $07, $00, 0, 0
            STEP    3, WAVE_NOISE, NOTE_C6, -60
            STEP    9, WAVE_TRIANGLE, NOTE_E3 | NOTE_TIED, -20
            EFFECT_END
s_check:    EFFECT  30, $08, $00, $40, 10
            STEP    6, WAVE_PULSE, NOTE_REST, 0
            STEP    6, WAVE_PULSE, NOTE_E5, 0
            STEP    14, WAVE_PULSE, NOTE_A5, 0
            EFFECT_END
s_won:      EFFECT  50, $0A, $00, $40, 12
            STEP    8, WAVE_PULSE, NOTE_REST, 0
            STEP    6, WAVE_PULSE, NOTE_C5, 0
            STEP    6, WAVE_PULSE, NOTE_E5, 0
            STEP    6, WAVE_PULSE, NOTE_G5, 0
            STEP    40, WAVE_PULSE, NOTE_C6, 0
            EFFECT_END
s_lost:     EFFECT  50, $0A, $00, $60, 6
            STEP    8, WAVE_PULSE, NOTE_REST, 0
            STEP    10, WAVE_PULSE, NOTE_G4, 0
            STEP    10, WAVE_PULSE, NOTE_DS4, 0
            STEP    45, WAVE_PULSE, NOTE_C4, -1
            EFFECT_END
s_draw:     EFFECT  50, $09, $00, $60, 6
            STEP    8, WAVE_PULSE, NOTE_REST, 0
            STEP    12, WAVE_PULSE, NOTE_G4, 0
            STEP    25, WAVE_PULSE, NOTE_G4, 0
            EFFECT_END

hatch:      .byte $88, $11, $22, $44, $88, $11, $22, $44

; The pointer while it carries a piece: a small arrow, the piece at its
; right (carry).
small_arrow: .byte $80, $C0, $E0, $F0, $F8, $E0, $20, $10
SMALL_ARROW     = * - small_arrow
CARRIED_ROW     = 5             ; the piece's first of the 21 rows

        .include "chess.inc"    ; the shapes

        .segment "BSS"

shown:      .res 128            ; the game's position, whatever the search does
marks:      .res 128            ; TO_, for the piece picked
picked:     .res 1              ; its square, or NO_SQUARE
another:    .res 1              ; pick's: 0 when it was picked already
target_at:  .res 1              ; where the pawn that asks goes
status:     .res 1              ; W_
flip:       .res 1              ; SQUARE_BITS when black is at the bottom
column:     .res 1              ; of the event
row:        .res 1
carried:    .res 63             ; the pointer's shape
drawn:      .res 1              ; draw_board's square
ink:        .res 1
index:      .res 1              ; scratch
width:      .res 1
left:       .res 1
half:       .res 1

; The characters of the pictures: 16 for each kind of piece, the dot being
; kind 0: white's on a light and a dark square, black's on both. Of each the
; left two, then the right two. Last those of AN_EMPTY.
codes:      .res 8 * 16 - 8

; make_shapes' rows of 16 pixels, one before and one after them; before the
; first search, so in the room of its moves.
ROW_ROOM        = 2 * 18
solid           = moves_from            ; all of it
near_it         = solid + ROW_ROOM      ; with the pixels round it
inner           = near_it + ROW_ROOM    ; without its left and right edges
holes           = inner + ROW_ROOM

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts it: takes the screen, makes the characters and a new game.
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
        jsr     make_coords
        jsr     make_shapes
        lda     #COLOR_GREEN
        sta     VIC_BORDER
        lda     #COLOR_WHITE
        sta     VIC_PAPER
        lda     #COLOR_BLACK            ; the pointer
        sta     VIC_SPR0_COLOR
        jsr     engine_init
        jmp     start_game

; Points screen_ptr at character A's shape. Keeps X and Y.
point_shape:
        sta     screen_ptr
        lda     #>CHARSET / 8
        .assert CHARSET .mod 2048 = 0, error
times_8:
        asl     screen_ptr
        rol     a
        asl     screen_ptr
        rol     a
        asl     screen_ptr
        rol     a
        sta     screen_ptr + 1
; ------------------------------------------------------------------------
; Ends it: the system does all there is to do.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Makes the coordinates' characters, reversed: the left halves of a to h,
; each in the middle of two side by side, the right halves; the upper
; halves of 1 to 8, in the middle of two above each other, the lower.
; ------------------------------------------------------------------------
COORDS          = CHARSET + 8 * C_COORDS

make_coords:
        ldx     #63
@byte:
        lda     CHARSET + 8 * 'a',x
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        eor     #$FF
        sta     COORDS,x
        lda     CHARSET + 8 * 'a',x
        asl     a
        asl     a
        asl     a
        asl     a
        eor     #$FF
        sta     COORDS + 64,x
        lda     #$FF
        sta     COORDS + 128,x
        sta     COORDS + 192,x
        txa
        eor     #4
        tay
        and     #4
        cmp     #4                      ; C: in the lower half
        lda     CHARSET + 8 * '1',y
        eor     #$FF
        bcs     @lower
        sta     COORDS + 128,x
        bcc     @next                   ; always
@lower:
        sta     COORDS + 192,x
@next:
        dex
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Makes the pieces' characters from halves. Black's are what is solid but
; its holes, white's the edge of it and the holes; on a dark square with
; the hatch, but for the pixels round it. There is no use for a white dot.
; ------------------------------------------------------------------------
make_shapes:
        ; Which characters: codes.
        ldx     #0
        ldy     #0
@run:
        lda     run_first,y
@code:
        sta     codes,x
        inx
        clc
        adc     #1
        cmp     run_end,y
        bne     @code
        iny
        cpy     #RUNS
        bne     @run
        lda     #' '                    ; those after it are C_HATCH, 0
        ldy     #4
@blank:
        sta     codes,x
        inx
        dey
        bne     @blank
        ldy     #7
@hatch:
        lda     hatch,y
        sta     CHARSET + 8 * C_HATCH,y
        dey
        bpl     @hatch

        ldx     #0
        stx     index                   ; the character, of codes
@shape:
        stx     left                    ; where its halves are
        jsr     read_half
        lda     index
        and     #$60
        cmp     #$20                    ; a knight or a bishop has two
        beq     @two
        ldx     left
@two:
        jsr     read_half
        stx     left

        ; What is next to it: the other byte of the row lends its nearest
        ; pixel, its outer one being free.
        ldy     #ROW_ROOM - 3
@near:
        tya
        eor     #1
        tax
        lda     solid,x
        asl     a
        lda     solid,y
        rol     a
        sta     temp
        lda     solid,x
        lsr     a
        lda     solid,y
        ror     a
        sta     temp + 1
        ora     temp
        ora     solid,y
        sta     near_it,y
        lda     temp + 1
        and     temp
        and     solid,y
        sta     inner,y
        dey
        cpy     #1
        bne     @near

        ; Its 16 characters.
        ldx     #2
@character:
        ldy     index
        lda     codes,y
        jsr     point_shape
        ldy     #0
@row:
        lda     index
        and     #4
        beq     @light
        lda     near_it - 2,x
        ora     near_it,x
        ora     near_it + 2,x
        eor     #$FF
        and     hatch,y
@light:
        sta     temp
        lda     index
        and     #8
        bne     @black
        lda     inner,x
        and     solid - 2,x
        and     solid + 2,x
        eor     solid,x
        ora     holes,x
        bcc     @put                    ; always: from point_shape on
@black:
        lda     solid,x
        eor     holes,x
@put:
        ora     temp
        sta     (screen_ptr),y
        inx
        inx
        iny
        cpy     #8
        clc
        bne     @row
        cpx     #ROW_ROOM - 2           ; from the left half to the right one,
        bcc     @below                  ; and back
        txa
        eor     #(ROW_ROOM - 2) ^ 3
        tax
@below:
        inc     index
        lda     index
        and     #15
        bne     @character
        ldx     left
        lda     index
        cmp     #7 * 16
        beq     @done
        jmp     @shape
@done:
        rts

; Reads a half shape: what was the left one goes mirrored to the right.
;
; @param X  where it is in halves; after it, afterwards
read_half:
        ldy     #2
@row:
        lda     solid,y
        jsr     mirror
        sta     solid + 1,y
        lda     holes,y
        jsr     mirror
        sta     holes + 1,y
        lda     halves,x
        inx
        cmp     #$80
        and     #$7F
        sta     solid,y
        lda     #0
        bcc     @no_holes
        lda     halves,x
        inx
@no_holes:
        sta     holes,y
        iny
        iny
        cpy     #ROW_ROOM - 2
        bne     @row
        rts

; Mirrors the bits of A.
mirror:
        sta     temp
        lda     #1                      ; out after 8
@bit:
        lsr     temp
        rol     a
        bcc     @bit
        rts

; ------------------------------------------------------------------------
; The table's events. A press is its own, whatever it does.
; ------------------------------------------------------------------------
handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        bne     @not_timer
        lda     event + EVENT_COMMAND
        cmp     #CM_TIMER
        bne     @done
        lda     status
        cmp     #W_THINKS
        bne     @done

        ; A slice of the computer's thinking.
        jsr     think_on
        bcs     @done
        lda     best_from
        ldx     best_to
        jmp     play
@not_timer:
        cmp     #EV_MOUSE_DOWN
        bne     @not_mouse
        jsr     press
        jmp     clear_event
@not_mouse:
        cmp     #EV_KEY_DOWN
        bne     @done

        ; A key: a line's; while a pawn asks, a piece's first.
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        lda     event + EVENT_CODE
        ora     #$20                    ; in small letters
        ldx     #LINES + PICKS - 1
        ldy     status
        cpy     #W_PROMOTES
        beq     @key
        ldx     #LINES - 1
@key:
        cmp     keys,x
        beq     @chosen
        dex
        bpl     @key
@done:
        rts
@chosen:
        jsr     choose
        jmp     clear_event

; ------------------------------------------------------------------------
; Does what a line of the sheet says, or has the pawn become a piece. The
; search may have been at work on board, so the lines go back to the
; game's.
;
; @param X  the line, or LINES + the piece's place in promo_kind
; ------------------------------------------------------------------------
choose:
        cpx     #LINES
        bcs     promote
        dex
        bmi     start_game
        dex
        bmi     @undo
        ldy     moves_made
        inc     computer,x              ; or level, or hints
        lda     computer,x
        and     line_masks,x
        sta     computer,x
        bpl     @back                   ; always

        ; Takes the last move back; and the one before it, when that leaves
        ; the computer to move.
@undo:
        lda     game_side
        eor     #BLACK
        jsr     side_number
        ldy     moves_made
        beq     @back
        dey
        beq     @back
        lda     computer,x
        beq     @back
        dey
@back:
        tya
        jsr     replay
        jmp     turn

start_game:
        jsr     new_game
        jmp     turn

; ------------------------------------------------------------------------
; The sounds, when there is a KEXT for them: sound_find and play_effect
; (sound.inc).
; ------------------------------------------------------------------------
        SOUND_PLAYER

; Gives A and X 0 when white is to move in the game, 1 when black is, and
; C clear.
whose_turn:
        lda     game_side
side_number:
        lsr     a
        lsr     a
        lsr     a
        tax
        rts

; ------------------------------------------------------------------------
; Makes a move of the game, with its sound, and that of what it leads to.
;
; @param A  from, with what a pawn becomes (play)
; @param X  to
; ------------------------------------------------------------------------
promote:
        lda     picked
        ora     promotions - LINES,x
        ldx     target_at
play:
        sta     from
        stx     to
        lda     seed
        asl     a
        adc     ticks                   ; the moment, by chance
        sta     seed

        ; Something taken? A piece there, or a pawn that changes its column,
        ; which it also does in passing.
        lda     shown,x
        bne     @take
        lda     from
        and     #SQUARE_BITS
        tay
        lda     shown,y
        and     #7
        cmp     #PAWN
        bne     @move
        tya
        eor     to
        and     #7
        bne     @take
@move:
        PLAY_EFFECT s_move
        jmp     @commit
@take:
        PLAY_EFFECT s_take
@commit:
        jsr     commit
        jsr     turn

        ; What it led to.
        lda     status
        cmp     #W_MATED
        beq     @mated
        bcs     @draw                   ; the others after it
        lda     p_check                 ; the computer in check too
        beq     @done
        PLAY_EFFECT s_check
@done:
        rts
@draw:
        PLAY_EFFECT s_draw
        rts
@mated:
        jsr     whose_turn
        lda     computer,x
        bne     @won                    ; it is mated itself
        txa
        eor     #1
        tax
        lda     computer,x
        beq     @won                    ; two players
        PLAY_EFFECT s_lost
        rts
@won:
        PLAY_EFFECT s_won
        rts

; ------------------------------------------------------------------------
; Begins a turn, on ply 0: finds the legal moves, whether the game is over,
; and who is to move; draws all that may have changed.
; ------------------------------------------------------------------------
turn:
        jsr     ready                   ; no search is under way
        jsr     unpick
        lda     computer + 1            ; the player at the bottom
        cmp     computer
        lda     #0
        bcs     @flipped
        lda     #SQUARE_BITS
@flipped:
        sta     flip

        jsr     legal_moves
        bne     @moves
        lda     #W_STALEMATE
        ldx     p_check
        beq     @set
        lda     #W_MATED
        bne     @set                    ; always
@moves:
        lda     p_quiet
        cmp     #FIFTY
        lda     #W_FIFTY
        bcs     @set
        jsr     make_hash
        jsr     count_same
        cpx     #3
        lda     #W_REPEATED
        bcs     @set
        jsr     too_few
        lda     #W_TOO_FEW
        bcc     @set
        jsr     whose_turn
        lda     computer,x
        bne     @thinks
        lda     p_check
        adc     #W_MOVE                 ; C clear
        .assert W_CHECK = W_MOVE + 1, error
        bne     @set                    ; always
@thinks:
        lda     #W_THINKS
@set:
        sta     status
        ldy     #0
        cmp     #W_THINKS
        bne     @timer
        iny
@timer:
        lda     #<table
        ldx     #>table
        jsr     timer_set
        jmp     draw_game

; Picks no piece: no marks. Has the position on board shown.
unpick:
        ldx     #127
@square:
        lda     board,x
        sta     shown,x
        lda     #0
        sta     marks,x
        dex
        bpl     @square
        stx     picked                  ; $FF
        .assert NO_SQUARE = $FF, error
        rts

; ------------------------------------------------------------------------
; A press: on the board, a piece a pawn may become or a line.
; ------------------------------------------------------------------------
press:
        jsr     square_at
        lda     status
        bcc     @board
        tay
        lda     column
        sec
        sbc     #TEXT_X
        cmp     #TEXT_W
        bcs     @done
        lsr     a
        lsr     a
        clc
        adc     #LINES
        tax                             ; the piece in that column
        lda     row
        sbc     #LINES_Y                ; C clear: 1 less
        bcs     @line
        cpy     #W_PROMOTES
        bne     @done
        cmp     #<(PICK_Y - LINES_Y - 1)
        bcc     @done
        cmp     #<(PICK_Y - LINES_Y + 1)
        bcs     @done
@choose:
        jmp     choose
@line:
        cmp     #LINES
        bcs     @done
        tax
        bcc     @choose                 ; always

@board:
        cmp     #W_PROMOTES
        beq     @not_there
        bcs     @done
        lda     marks,x
        beq     @no_mark
        jmp     move_to
@no_mark:
        lda     shown,x
        eor     game_side
        beq     @nothing                ; white's turn, an empty square
        cmp     #BLACK
        bcc     pick
@nothing:
        jmp     pick_none
@not_there:
        jmp     turn                    ; the pawn stays
@done:
        rts

; ------------------------------------------------------------------------
; Picks a piece and shows where it can go; then waits for the button to go
; up, the piece going along with the pointer. Let go on a square it can go
; to, it does; else it stays picked, for a click on one. A piece picked
; already and let go where it was is picked no more.
;
; @param X  its square
; ------------------------------------------------------------------------
pick:
        stx     index
        txa
        eor     picked
        sta     another
        jsr     unpick
        ldx     index
        stx     picked

        ; The legal moves of ply 0 that are its.
        ldy     p_count
@move:
        dey
        lda     moves_from,y
        and     #SQUARE_BITS
        cmp     picked
        bne     @next
        tax
        lda     shown,x
        ldx     moves_to,y
        and     #7
        cmp     #PAWN
        bne     @no_pawn
        cpx     p_passing               ; taken in passing
        beq     @take
@no_pawn:
        lda     shown,x
        beq     @empty
@take:
        lda     #TO_TAKE
        .byte   $2C                     ; bit $xxxx: skips the next lda
@empty:
        lda     #TO_EMPTY
        sta     marks,x
@next:
        tya
        bne     @move
        jsr     draw_board

@event:
        jsr     get_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_UP
        beq     @up
        cmp     #EV_MOUSE_MOVE
        bne     @event
        jsr     carry
        jmp     @event
@up:
        lda     #POINTER_ARROW
        jsr     pointer_set
        jsr     square_at
        bcs     off_board
        lda     marks,x                 ; none where it was
        bne     move_to
        txa
        eor     picked
        ora     another
        bne     off_board
pick_none:
        jsr     unpick
        jmp     draw_board

; ------------------------------------------------------------------------
; Moves the piece picked; a pawn that reaches the last row asks first.
;
; @param X  to, a square with a mark
; ------------------------------------------------------------------------
move_to:
        stx     target_at
        ldy     picked
        lda     shown,y
        and     #7
        cmp     #PAWN
        bne     @go
        txa
        jsr     is_last_row
        bne     @go
        lda     #W_PROMOTES
        sta     status
        jmp     draw_sheet
@go:
        tya
        jmp     play

; ------------------------------------------------------------------------
; Gives the square the event is on.
;
; @return X            it; C set when there is none
; @return column, row  where on the screen
; ------------------------------------------------------------------------
square_at:
        lda     event + EVENT_COLUMN
        sta     column
        lda     event + EVENT_ROW
        sta     row
        sec
        sbc     #BOARD_Y
        cmp     #BOARD_CELLS
        bcs     off_board
        lsr     a
        asl     a
        asl     a
        asl     a
        asl     a
        sta     index
        lda     column
        sec
        sbc     #BOARD_X
        cmp     #BOARD_CELLS
        bcs     off_board
        lsr     a
        ora     index
        eor     flip
        tax
        clc
off_board:
        rts

; ------------------------------------------------------------------------
; Gives the pointer the shape of the piece picked, with a small arrow.
; ------------------------------------------------------------------------
carry:
        ldy     #SMALL_ARROW - 1
        ldx     #3 * (SMALL_ARROW - 1)
@arrow:
        lda     small_arrow,y
        sta     carried,x
        dex
        dex
        dex
        dey
        bpl     @arrow

        ldx     picked
        lda     shown,x
        jsr     picture_of
        asl     a                       ; on a light square
        asl     a
        asl     a
        sta     index
        ldx     #3 * CARRIED_ROW + 1    ; the left half, then the right
        jsr     @half
        ldx     #3 * CARRIED_ROW + 2
        jsr     @half
        lda     #<carried
        sta     r1
        lda     #>carried
        sta     r1 + 1
        lda     #POINTER_OWN
        jmp     pointer_set

@half:
        jsr     @character
@character:
        ldy     index
        inc     index
        lda     codes,y
        jsr     point_shape
        ldy     #0
@byte:
        lda     (screen_ptr),y
        sta     carried,x
        inx
        inx
        inx
        iny
        cpy     #8
        bne     @byte
        rts

; Gives a piece's two pictures' place in codes, an eighth of it.
picture_of:
        cmp     #BLACK
        and     #7
        rol     a
        rts

; ------------------------------------------------------------------------
; Points screen_ptr and color_ptr at a row of the screen. Keeps X and Y.
;
; @param A  the row
; ------------------------------------------------------------------------
point_row:
        sta     screen_ptr
        asl     a
        asl     a
        adc     screen_ptr
        sta     screen_ptr
        lda     #>SCREEN / 8
        .assert SCREEN .mod 2048 = 0 && COLUMNS = 40, error
        jsr     times_8
point_color:
        lda     screen_ptr
        sta     color_ptr
        lda     screen_ptr + 1
        clc
        adc     #>TO_COLOR
        sta     color_ptr + 1
        .assert <TO_COLOR = 0, error
        rts

; Points them at the next row. Keeps X and Y.
next_row:
        lda     screen_ptr
        clc
        adc     #COLUMNS
        sta     screen_ptr
        bcc     point_color
        inc     screen_ptr + 1
        bne     point_color             ; always

; ------------------------------------------------------------------------
; Draws all the squares, each with its piece or mark in the colour of what
; it is to say, and the coordinates.
; ------------------------------------------------------------------------
draw_board:
        ldx     #SQUARE_BITS
@square:
        stx     drawn
        ldy     hints
        beq     @no_mark
        ldy     marks,x                 ; or 0, black
@no_mark:
        lda     shown,x
        bne     @piece
        cpy     #1                      ; C: a dot
        lda     #AN_EMPTY
        adc     #0
        bne     @ink                    ; always
@piece:
        pha
        eor     game_side
        cmp     #KING
        bne     @not_king
        lda     p_check
        beq     @not_king
        ldy     #COLOR_RED
@not_king:
        tya
        bne     @not_last
        txa
        ldx     moves_made
        cmp     h_to,x                  ; NO_SQUARE's at 0
        bne     @not_last
        ldy     #COLOR_PURPLE
@not_last:
        lda     drawn
        cmp     picked
        bne     @not_picked
        ldy     #COLOR_BLUE
@not_picked:
        pla
@ink:
        sty     ink
        jsr     picture_of
        pha

        ; Where it is on the screen.
        lda     drawn
        eor     flip
        sta     index
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     row
        asl     a
        adc     #BOARD_Y                ; C clear
        jsr     point_row
        lda     index
        and     #7
        asl     a
        adc     #BOARD_X                ; C clear
        tay
        lda     index                   ; a dark square's column and row make
        eor     row                     ; an odd number
        lsr     a
        pla
        rol     a
        jsr     draw_picture
        ldx     drawn
        dex
        bmi     draw_coords
        txa
        and     #SQUARE_BITS
        tax
        bpl     @square                 ; always

; ------------------------------------------------------------------------
; Writes the coordinates on the board's rim, brown already.
; ------------------------------------------------------------------------
draw_coords:
        lda     #BOARD_Y
        jsr     point_row
        ldx     #7                      ; 8 is at the top
        ldy     #BOARD_X - 1
@digit:
        jsr     @turned
        adc     #C_COORDS + 16          ; C clear
        sta     (screen_ptr),y
        pha
        jsr     next_row
        pla
        clc
        adc     #8
        sta     (screen_ptr),y
        jsr     next_row
        dex
        bpl     @digit

        ldy     #BOARD_X + BOARD_CELLS - 1
        ldx     #7
@letter:
        jsr     @turned
        adc     #C_COORDS + 8           ; C clear
        sta     (screen_ptr),y
        dey
        sec
        sbc     #8
        sta     (screen_ptr),y
        dey
        dex
        bpl     @letter
        rts
@turned:
        txa
        eor     flip
        and     #7
        clc
        rts

; ------------------------------------------------------------------------
; Draws a picture in ink on the row pointed at and the next.
;
; @param A  the picture: its place in codes / 4
; @param Y  the column
; ------------------------------------------------------------------------
draw_picture:
        asl     a
        asl     a
        tax
        jsr     @half
        tya
        sec
        sbc     #COLUMNS - 1
        tay
@half:
        jsr     @cell
        tya
        clc
        adc     #COLUMNS
        tay
@cell:
        lda     codes,x
        sta     (screen_ptr),y
        lda     ink
        sta     (color_ptr),y
        inx
        rts

; ------------------------------------------------------------------------
; Draws the whole table (the view's draw).
; ------------------------------------------------------------------------
draw_all:
        ldx     #0
@area:
        lda     areas + 1,x             ; its row
        jsr     point_row
        lda     areas + 3,x
        sta     index
@row:
        lda     areas,x
        tay
        clc
        adc     areas + 2,x
        sta     width                   ; where it ends
@cell:
        lda     areas + 4,x
        sta     (screen_ptr),y
        lda     areas + 5,x
        sta     (color_ptr),y
        iny
        cpy     width
        bne     @cell
        jsr     next_row
        dec     index
        bne     @row
        txa
        clc
        adc     #AREA_SIZE
        tax
        cpx     #AREAS_SIZE
        bne     @area
        ; fall through

; Draws what changes.
draw_game:
        jsr     draw_board
        ; fall through

; ------------------------------------------------------------------------
; Writes the sheets: how the game stands, its last moves or the pieces a
; pawn may become, and the lines. The colours are there already.
; ------------------------------------------------------------------------
draw_sheet:
        lda     #STATUS_Y + 1
        jsr     start_line
        lda     status
        cmp     #W_STALEMATE
        lda     #W_DRAW
        bcs     @first_word
        jsr     whose_turn
        adc     #W_WHITE                ; C clear
@first_word:
        jsr     say
        lda     status
        jsr     say

        ; The last MOVE_LINES full moves.
        lda     moves_made
        clc
        adc     #1
        lsr     a                       ; full moves, one begun too
        sec
        sbc     #MOVE_LINES
        bcs     @first
        lda     #0
@first:
        sta     left                    ; the first shown, from 0
        lda     #MOVES_Y
@line:
        sta     index
        jsr     start_line
        lda     status
        cmp     #W_PROMOTES
        beq     @next
        lda     left
        asl     a
        sta     half
        cmp     moves_made
        bcs     @next
        jsr     format_number
        ldy     #TEXT_X + 4
        jsr     format_move
        ldy     #TEXT_X + 10
        jsr     format_move
@next:
        inc     left
        ldx     index
        inx
        txa
        cmp     #MOVES_Y + MOVE_LINES
        bne     @line

        lda     status
        cmp     #W_PROMOTES
        bne     @lines
        lda     #PICK_Y
        jsr     point_row
        lda     #COLOR_BLACK
        sta     ink
        ldx     #PICKS - 1
@pick:
        stx     index
        txa
        asl     a
        asl     a
        adc     #TEXT_X                 ; C clear
        tay
        lda     promo_kind,x
        ora     game_side
        jsr     picture_of
        asl     a                       ; on a light square
        jsr     draw_picture
        ldx     index
        dex
        bpl     @pick

@lines:
        ldx     #LINES - 1
@setting:
        stx     index
        txa
        clc
        adc     #LINES_Y + 1
        jsr     start_line
        lda     index
        jsr     say
        ldx     index
        lda     line_seconds,x
        clc
        adc     settings,x
        jsr     say
        ldx     index
        dex
        bpl     @setting
        rts

; Points at row A of the sheets and clears it. Gives Y TEXT_X.
start_line:
        jsr     point_row
        ldy     #TEXT_X + TEXT_W - 1
        lda     #' '
@cell:
        sta     (screen_ptr),y
        dey
        cpy     #TEXT_X
        bcs     @cell
        iny
        rts

; ------------------------------------------------------------------------
; Writes a word on the row pointed at.
;
; @param A  its number
; @param Y  the column; the one after it, afterwards
; ------------------------------------------------------------------------
say:
        sta     temp
        ldx     #$FF
@word:
        dec     temp
        bmi     @found
@skip:
        inx
        lda     words,x
        bpl     @skip
        bmi     @word                   ; always
@found:
        inx
        lda     words,x
        and     #$7F
        jsr     put
        lda     words,x
        bpl     @found
        rts

; ------------------------------------------------------------------------
; Writes the number of full move left in the first three columns.
; ------------------------------------------------------------------------
format_number:
        lda     left
        sec                             ; from 1 on
        adc     base_moves
        sta     temp
        lda     base_moves + 1
        adc     #0
        sta     temp + 1
        ldy     #TEXT_X + 2
@digit:
        ; temp / 10, the rest in A.
        lda     #0
        ldx     #16
@bit:
        asl     temp
        rol     temp + 1
        rol     a
        cmp     #10
        bcc     @small
        sbc     #10
        inc     temp
@small:
        dex
        bne     @bit
        ora     #'0'
        sta     (screen_ptr),y
        dey
        lda     temp
        ora     temp + 1
        bne     @digit
written:
        rts

; ------------------------------------------------------------------------
; Writes the move after half, if there is one: Ng1f3, e2e4, e7e8Q, O-O.
;
; @param Y  the column
; @return half  1 more
; ------------------------------------------------------------------------
format_move:
        ldx     half
        inc     half
        cpx     moves_made
        beq     written
        lda     h_from + 1,x
        sta     from
        lda     h_to + 1,x
        sta     to
        lda     h_piece + 1,x
        and     #7
        sta     kind
        tax
        dex
        beq     @squares                ; a pawn
        cpx     #KING - 1
        bne     @piece

        ; Castling: two squares, to column g or c.
        lda     from
        sbc     to                      ; C set
        cmp     #<-2
        beq     @short
        cmp     #2
        beq     @long
@piece:
        lda     letters + 1,x
        jsr     put
@squares:
        lda     from
        jsr     @square
        lda     to
        jsr     @square
        ldx     kind
        dex
        bne     written
        lda     to
        jsr     is_last_row
        bne     written
        jsr     becomes
        tax
        lda     letters,x
        bne     put                     ; always

@long:
        jsr     @o_dash
@short:
        jsr     @o_dash
        lda     #'O'
        bne     put                     ; always
@o_dash:
        lda     #'O'
        jsr     put
        lda     #'-'
        bne     put                     ; always

@square:
        pha
        and     #7
        clc
        adc     #'a'
        jsr     put
        pla
        and     #$70                    ; 0 is row 8
        eor     #$70
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        clc
        adc     #'1'
put:
        sta     (screen_ptr),y
        iny
        rts
