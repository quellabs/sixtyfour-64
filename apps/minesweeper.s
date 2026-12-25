; Minesweeper: a full-screen application (screen_take) with characters of
; its own. Open every field without a mine; a number tells how many mines
; lie in the 8 fields around it.
;
; The mouse: the left button opens a field, the right one puts a flag on it
; or takes it away; a double click on a number with as many flags around it
; opens the others there. With one button, as a joystick has: F flags the
; field under the pointer, SPACE opens it (or those around a number). The
; face starts a new game, and so does N; the three sizes are words on the
; screen, and the keys 1 to 3.
;
; The first field opened has no mine, nor have those around it: the mines
; are laid only then, so it always opens a piece of the board.
;
; A field is 2 by 2 cells. A cell has one colour of its own and the
; paper's, light grey. The board (cells) is a row of bytes, STRIDE to a
; row, with a rim of EDGE all round, so that the 8 around any field can be
; looked at without asking where it lies.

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

; The board.
STRIDE          = 21            ; the widest board's 19 and the rim
FIRST           = STRIDE + 1    ; the top left field
COUNT           = %00001111     ; a field: the mines around it,
MINE            = %00010000     ; whether it is one itself,
FLAG            = %00100000
OPEN            = %01000000
EDGE            = %10000000     ; no field

; What goes on.
READY           = 0             ; no mines yet
RUNNING         = 1
WON             = 2
LOST            = 3

; What a field looks like, after the open ones with 0 to 8 around.
T_COVERED       = 9
T_FLAG          = 10
T_MINE          = 11
T_BOOM          = 12
T_WRONG         = 13
T_NUMBER        = $80           ; kinds: the count

; Above the board.
TOP             = 1             ; its first row in the table, one left free
TOP_ROWS        = 3             ; its rows
HEAD            = TABLE + TOP * COLUMNS
BOARD_Y         = TOP + TOP_ROWS        ; the board's row, one more for Easy
LED_LEFT        = 2             ; the mines without a flag
LED_RIGHT       = 35            ; the seconds
SIZES_X         = 7             ; the three sizes
SIZES_W         = 8
FACE_X          = 18
FACE_W          = 4
SIZES           = 3

COLOR_RED       = 2
COLOR_PURPLE    = 4
COLOR_GREEN     = 5
COLOR_ORANGE    = 8
COLOR_BROWN     = 9
COLOR_DARKGREY  = 11
COLOR_LIGHTGREY = 15

; Zero page, within one call only.
screen_ptr      = PROGRAM_ZP
color_ptr       = PROGRAM_ZP + 2

        .segment "TAG"

        APPLICATION 1, init, quit, "MINESWEEPER"

        .segment "DATA"

window:     FULL_WINDOW window_class
table:      VIEW table_class, 0, 0, COLUMNS, ROWS, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_MOUSE_MOVE | EV_KEY_DOWN | EV_BROADCAST

seed:       .word $1D57         ; never 0
size:       .byte 0             ; the board's: 0 to 2

        .segment "RODATA"

table_class:
        .word   draw_all, handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

; The three sizes: their columns, rows, mines and fields without one; the
; board's left column and top row; and where the field a row and a column
; before the first would be on the screen (draw_field).
AT_EASY         = TABLE + (BOARD_Y + 1 - 2) * COLUMNS + 11 - 2
AT_MEDIUM       = TABLE + (BOARD_Y - 2) * COLUMNS + 6 - 2
AT_HARD         = TABLE + (BOARD_Y - 2) * COLUMNS + 1 - 2
widths:     .byte 9, 14, 19
heights:    .byte 9, 10, 10
mines:      .byte 10, 22, 38
safe:       .byte 9 * 9 - 10, 14 * 10 - 22, 19 * 10 - 38
lefts:      .byte 11, 6, 1
tops:       .byte BOARD_Y + 1, BOARD_Y, BOARD_Y
at_low:     .byte <AT_EASY, <AT_MEDIUM, <AT_HARD
at_high:    .byte >AT_EASY, >AT_MEDIUM, >AT_HARD

size_text:  .byte " Easy   "
            .byte " Medium "
            .byte " Hard   "

; Where each is, low byte: all in the table's first page.
size_low:   .byte <(HEAD + SIZES_X), <(HEAD + COLUMNS + SIZES_X), <(HEAD + 2 * COLUMNS + SIZES_X)
        .assert >(HEAD + 2 * COLUMNS + SIZES_X) = >TABLE, error

; The face for each state, from face_chars.
face_of:    .byte 0, 0, 3 * FACE_W, 6 * FACE_W

; The 8 fields around one.
around:     .byte <(-STRIDE - 1), <-STRIDE, <(-STRIDE + 1), <-1
            .byte 1, STRIDE - 1, STRIDE, STRIDE + 1

; What a field shows, by its OPEN, FLAG and MINE; then the same once the
; game is lost.
kinds:      .byte T_COVERED, T_COVERED, T_FLAG, T_FLAG, T_NUMBER, T_BOOM, 0, 0
            .byte T_COVERED, T_MINE, T_WRONG, T_FLAG, T_NUMBER, T_BOOM

; The colour of its first cell, and of the other three.
first_ink:  .byte 0, COLOR_BLUE, COLOR_GREEN, COLOR_RED, COLOR_PURPLE
            .byte COLOR_BROWN, COLOR_ORANGE, COLOR_BLACK, COLOR_DARKGREY
            .byte COLOR_WHITE, COLOR_RED, COLOR_BLACK, COLOR_RED, COLOR_RED
other_ink:  .byte 0, COLOR_BLUE, COLOR_GREEN, COLOR_RED, COLOR_PURPLE
            .byte COLOR_BROWN, COLOR_ORANGE, COLOR_BLACK, COLOR_DARKGREY
            .byte COLOR_DARKGREY, COLOR_DARKGREY, COLOR_BLACK, COLOR_RED, COLOR_RED

        .include "minesweeper.inc"      ; the shapes

; The sounds: a field opened, a piece of the board, a flag put and taken
; away, a mine (over two voices), the game won.
s_open:     EFFECT  10, $00, $F0, 0, 0
            STEP    1, WAVE_NOISE, NOTE_G6, 0
            STEP    1, WAVE_TRIANGLE, NOTE_C6 | NOTE_TIED, 0
            EFFECT_END
s_piece:    EFFECT  15, $28, $00, 0, 0
            STEP    14, WAVE_NOISE, NOTE_C4, 60
            EFFECT_END
s_flag:     EFFECT  10, $06, $00, 0, 0
            STEP    3, WAVE_TRIANGLE, NOTE_E5, 0
            STEP    7, WAVE_TRIANGLE, NOTE_B5 | NOTE_TIED, 0
            EFFECT_END
s_no_flag:  EFFECT  10, $06, $00, 0, 0
            STEP    3, WAVE_TRIANGLE, NOTE_B5, 0
            STEP    7, WAVE_TRIANGLE, NOTE_E5 | NOTE_TIED, 0
            EFFECT_END
s_boom:     EFFECT  50, $0B, $00, 0, 0
            STEP    3, WAVE_NOISE, NOTE_C6, 0
            STEP    70, WAVE_NOISE, NOTE_C4 | NOTE_TIED, -5
            EFFECT_END
s_thud:     EFFECT  50, $0A, $00, 0, 0
            STEP    40, WAVE_TRIANGLE, NOTE_C3, -6
            EFFECT_END
s_won:      EFFECT  50, $09, $00, $40, 12
            STEP    6, WAVE_PULSE, NOTE_C5, 0
            STEP    6, WAVE_PULSE, NOTE_E5, 0
            STEP    6, WAVE_PULSE, NOTE_G5, 0
            STEP    30, WAVE_PULSE, NOTE_C6, 0
            EFFECT_END

        .segment "BSS"

state:      .res 1
cells:      .res 256            ; the board
todo:       .res 256            ; open fields with no mine around, those
todos:      .res 1              ; around still to be opened; how many
left:       .res 1              ; fields without a mine still covered
was_left:   .res 1              ; left before a field was opened
flags:      .res 1
seconds:    .res 3              ; the digits
digits:     .res 3              ; draw_mines'
frames:     .res 1              ; since the last second
column:     .res 1              ; where the pointer is
row:        .res 1
field:      .res 1              ; draw_field's
centre:     .res 1              ; each_around's
place:      .res 1
count:      .res 1              ; scratch

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts it: takes the screen, makes the characters and a board. The event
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
        stx     VIC_SPR0_COLOR          ; the pointer: black
        lda     #COLOR_GREY
        sta     VIC_BORDER
        lda     #COLOR_LIGHTGREY
        sta     VIC_PAPER

        jmp     new_board

; ------------------------------------------------------------------------
; Makes the game's characters.
;
; @return X  0
; ------------------------------------------------------------------------
make_shapes:
        ldx     #8 * SHAPE_BLOCK
@shape:
        lda     shapes - 1,x
        sta     CHARSET + 8 * SHAPE_0 - 1,x
        lda     shapes + 8 * SHAPE_BLOCK - 1,x
        sta     CHARSET + 8 * SHAPE_1 - 1,x
        lda     shapes + 2 * 8 * SHAPE_BLOCK - 1,x
        sta     CHARSET + 8 * SHAPE_2 - 1,x
        lda     shapes + 3 * 8 * SHAPE_BLOCK - 1,x
        sta     CHARSET + 8 * SHAPE_3 - 1,x
        lda     shapes + 4 * 8 * SHAPE_BLOCK - 1,x
        sta     CHARSET + 8 * SHAPE_4 - 1,x
        lda     shapes + 5 * 8 * SHAPE_BLOCK - 1,x
        sta     CHARSET + 8 * SHAPE_5 - 1,x
        lda     shapes + 6 * 8 * SHAPE_BLOCK - 1,x
        sta     CHARSET + 8 * SHAPE_6 - 1,x
        dex
        bne     @shape
        rts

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
        dex                             ; under the menu bar
        stx     row
        cmp     #EV_MOUSE_DOWN
        beq     press
@done:
        rts

; ------------------------------------------------------------------------
; A key: N a new game, 1 to 3 one of that size, F flags the field under
; the pointer, SPACE opens it.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     no_key
        lda     event + EVENT_CODE
        ora     #$20                    ; in small letters
        cmp     #'n'
        beq     new_game
        cmp     #'f'
        beq     to_flag
        cmp     #' '
        beq     to_dig
        sec
        sbc     #'1'
        cmp     #SIZES
        bcc     new_size
no_key:
        rts
to_flag:
        jmp     flag_it
to_dig:
        jmp     dig

; ------------------------------------------------------------------------
; Starts a new game, of the size it was or another.
;
; @param A  the size (new_size)
; ------------------------------------------------------------------------
new_size:
        sta     size
new_game:
        jsr     clear_event
        jsr     new_board
        jmp     draw_all

; ------------------------------------------------------------------------
; A press: above the board on the face or a size, else on a field.
; ------------------------------------------------------------------------
press:
        lda     row
        beq     no_key
        cmp     #BOARD_Y
        bcs     @board
        lda     column
        sec
        sbc     #FACE_X
        cmp     #FACE_W
        bcc     new_game
        adc     #FACE_X - SIZES_X - 1   ; C set
        cmp     #SIZES_W
        bcs     no_key
        ldx     row
        dex
        .assert TOP = 1, error
        txa
        bcc     new_size                ; always
@board:
        lda     event + EVENT_BUTTONS
        and     #BUTTON_RIGHT
        bne     to_flag
        jsr     field_at
        lda     cells,x
        and     #OPEN
        beq     dig
        lda     event + EVENT_BUTTONS   ; a number: only by a double click
        .assert BUTTON_DOUBLE = $80, error
        bpl     no_key
        ; fall through

; ------------------------------------------------------------------------
; Opens the field under the pointer; of an open one, those around it, if it
; has as many flags as mines there.
; ------------------------------------------------------------------------
dig:
        jsr     clear_event
        lda     left
        sta     was_left
        lda     state
        cmp     #WON
        bcs     no_field
        jsr     field_at
        lda     cells,x
        and     #EDGE | FLAG
        bne     no_field
        lda     cells,x
        and     #OPEN
        bne     @around
        lda     state
        bne     @laid
        jsr     lay_mines
@laid:
        jsr     open_field
        jmp     opened

@around:
        lda     #0
        sta     count
        lda     #<count_flag
        ldy     #>count_flag
        jsr     each_around
        ldx     centre
        lda     cells,x
        and     #COUNT
        beq     no_field
        cmp     count
        bne     no_field
        lda     #<open_field
        ldy     #>open_field
        jsr     each_around
        ; fall through

; ------------------------------------------------------------------------
; After opening one field or more: how that sounds, then what comes of it.
; ------------------------------------------------------------------------
opened:
        lda     state
        cmp     #LOST
        beq     @mine
        lda     left
        cmp     was_left
        beq     no_field                ; none was covered
        lda     todos
        bne     @piece
        PLAY_EFFECT s_open
        jmp     spread
@piece:
        PLAY_EFFECT s_piece
        jmp     spread
@mine:
        PLAY_EFFECT s_boom
        PLAY_EFFECT s_thud
        jmp     spread
no_field:
        rts

; ------------------------------------------------------------------------
; Puts a flag on the field under the pointer, or takes it away.
; ------------------------------------------------------------------------
flag_it:
        jsr     clear_event
        lda     state
        cmp     #WON
        bcs     no_field
        jsr     field_at
        lda     cells,x
        and     #EDGE | OPEN
        bne     no_field
        inc     flags
        lda     cells,x
        eor     #FLAG
        sta     cells,x
        and     #FLAG
        bne     @put
        dec     flags
        dec     flags
        jsr     draw_field
        PLAY_EFFECT s_no_flag
        jmp     draw_mines
@put:
        jsr     draw_field
        PLAY_EFFECT s_flag
        jmp     draw_mines

; ------------------------------------------------------------------------
; Makes an empty board of size, without mines yet.
; ------------------------------------------------------------------------
new_board:
        ldy     #0
        jsr     set_timer
        lda     #0
        sta     state
        sta     flags
        sta     frames
        sta     seconds
        sta     seconds + 1
        sta     seconds + 2
        tax
        lda     #EDGE
@edge:
        sta     cells,x
        inx
        bne     @edge

        ldy     size
        lda     safe,y
        sta     left
        lda     heights,y
        sta     count
        ldx     #FIRST
@row:
        txa
        pha
        lda     widths,y
        tay
        lda     #0
@field:
        sta     cells,x
        inx
        dey
        bne     @field
        pla
        clc
        adc     #STRIDE
        tax
        ldy     size
        dec     count
        bne     @row
        rts

; ------------------------------------------------------------------------
; The timer: counts the seconds, up to 999.
; ------------------------------------------------------------------------
tick:
        lda     frames
        clc
        adc     event + EVENT_INFO
        bcs     @second
@more:
        cmp     FRAME_RATE
        bcc     @done
@second:
        sbc     FRAME_RATE                 ; C set
        pha
        ldx     #2
@digit:
        inc     seconds,x
        lda     seconds,x
        cmp     #10
        bcc     @counted
        lda     #0
        sta     seconds,x
        dex
        bpl     @digit
        lda     #9
        sta     seconds
        sta     seconds + 1
        sta     seconds + 2
@counted:
        pla
        jmp     @more
@done:
        sta     frames
        jmp     draw_seconds

; ------------------------------------------------------------------------
; Has the timer's events come every Y frames, or not at all with 0.
; ------------------------------------------------------------------------
set_timer:
        lda     #<table
        ldx     #>table
        jmp     timer_set

; ------------------------------------------------------------------------
; Gives the field under the pointer.
;
; @return X  its place in cells; 0, an EDGE, when there is none
; ------------------------------------------------------------------------
field_at:
        ldy     size
        lda     row
        sec
        sbc     tops,y
        bcc     @none
        lsr     a
        cmp     heights,y
        bcs     @none
        tax
        lda     column
        sec
        sbc     lefts,y
        bcc     @none
        lsr     a
        cmp     widths,y
        bcs     @none
        adc     #FIRST                  ; C clear, and stays so
@row:
        dex
        bmi     @done
        adc     #STRIDE
        bcc     @row                    ; always
@none:
        lda     #0
@done:
        tax
        rts

; ------------------------------------------------------------------------
; Calls a routine for each of the 8 fields around one, its place in X.
;
; @param A  the routine, low byte (Y high byte); it may change A, X and Y
; @param X  the field
; ------------------------------------------------------------------------
each_around:
        sta     @call + 1
        sty     @call + 2
        stx     centre
        ldy     #7
@next:
        sty     place
        lda     centre
        clc
        adc     around,y
        tax
@call:
        jsr     $0000                   ; written above
        ldy     place
        dey
        bpl     @next
        rts

; Counts a flag, a mine, and keeps a field free of mines (each_around's).
count_flag:
        lda     cells,x
        and     #FLAG
        beq     @done
        inc     count
@done:
        rts
count_mine:
        inc     cells,x
        rts
keep_free:
        lda     cells,x
        ora     #OPEN                   ; for as long as they are laid
        sta     cells,x
        rts

; ------------------------------------------------------------------------
; Lays the mines, none on field X or around it, and starts the clock. Keeps
; X.
; ------------------------------------------------------------------------
lay_mines:
        txa
        pha
        jsr     keep_free
        lda     #<keep_free
        ldy     #>keep_free
        jsr     each_around
        lda     ticks                   ; the moment into the random numbers
        eor     seed
        sta     seed
        lda     VIC_RASTER
        eor     seed + 1
        sta     seed + 1
        ora     seed
        bne     @stirred
        inc     seed                    ; 0 would stay 0
@stirred:
        ldy     size
        lda     mines,y
        sta     count
@mine:
        jsr     random
        tax
        lda     cells,x
        and     #EDGE | MINE | OPEN
        bne     @mine
        lda     cells,x
        ora     #MINE
        sta     cells,x
        lda     #<count_mine
        ldy     #>count_mine
        jsr     each_around
        dec     count
        bne     @mine

        ldx     #0
@field:
        lda     cells,x
        and     #<~OPEN
        sta     cells,x
        inx
        bne     @field
        inc     state                   ; RUNNING
        ldy     FRAME_RATE
        jsr     set_timer
        pla
        tax
        rts

; ------------------------------------------------------------------------
; Gives the next random number (a 16 bit xorshift).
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
; Opens field X, if it is one that is covered and has no flag. One with no
; mine around it is noted for spread; a mine loses the game.
; ------------------------------------------------------------------------
open_field:
        lda     cells,x
        and     #EDGE | OPEN | FLAG
        bne     @done
        lda     cells,x
        ora     #OPEN
        sta     cells,x
        and     #MINE
        bne     @mine
        dec     left
        lda     cells,x
        and     #COUNT
        bne     @draw
        ldy     todos
        inc     todos
        txa
        sta     todo,y
@draw:
        jmp     draw_field
@mine:
        lda     #LOST
        sta     state
        bne     @draw                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Opens the fields around those noted, and around the ones that adds, until
; there are none; then sees whether the game is over.
; ------------------------------------------------------------------------
spread:
        ldy     todos
        bne     @more
        lda     state
        cmp     #LOST
        beq     @over
        lda     left
        bne     @done

        ; Won: a flag on every mine.
        lda     #WON
        sta     state
        ldy     size
        lda     mines,y
        sta     flags
        ldx     #0
@field:
        lda     cells,x
        and     #MINE
        beq     @next
        lda     cells,x
        ora     #FLAG
        sta     cells,x
@next:
        inx
        bne     @field
        PLAY_EFFECT s_won
@over:
        ldy     #0
        jsr     set_timer
        jsr     draw_header
        jmp     draw_board
@more:
        dey
        sty     todos
        ldx     todo,y
        lda     #<open_field
        ldy     #>open_field
        jsr     each_around
        jmp     spread
@done:
        rts

; ------------------------------------------------------------------------
; Draws the whole table (the view's draw).
; ------------------------------------------------------------------------
draw_all:
        ldx     #COLUMNS * ROWS / 4
@cell:
        lda     #' ' | REVERSED
        .repeat 4, n
        sta     TABLE + n * COLUMNS * ROWS / 4 - 1,x
        .endrepeat
        lda     #COLOR_GREY
        .repeat 4, n
        sta     TABLE + TO_COLOR + n * COLUMNS * ROWS / 4 - 1,x
        .endrepeat
        dex
        bne     @cell

        ; The sizes, black, the one played the other way round.
        ldy     #SIZES_W - 1
@letter:
        .repeat SIZES, n
        lda     size_text + n * SIZES_W,y
        sta     HEAD + n * COLUMNS + SIZES_X,y
        lda     #COLOR_BLACK
        sta     HEAD + TO_COLOR + n * COLUMNS + SIZES_X,y
        .endrepeat
        dey
        bpl     @letter
        ldx     size
        lda     size_low,x
        sta     screen_ptr
        lda     #>TABLE
        sta     screen_ptr + 1
        ldy     #SIZES_W - 1
@played:
        lda     (screen_ptr),y
        ora     #REVERSED
        sta     (screen_ptr),y
        dey
        bpl     @played
        jsr     draw_header
        ; fall through

; ------------------------------------------------------------------------
; Draws all the fields.
; ------------------------------------------------------------------------
draw_board:
        ldx     #FIRST
@field:
        lda     cells,x
        bmi     @next                   ; an EDGE
        jsr     draw_field
        ldx     field
@next:
        inx
        bne     @field
        rts

; ------------------------------------------------------------------------
; Draws the face and both counters.
; ------------------------------------------------------------------------
draw_header:
        ldy     state
        lda     face_of,y
        tay
        ldx     #0
@cell:
        lda     face_chars,y
        sta     HEAD + FACE_X,x
        lda     face_chars + FACE_W,y
        sta     HEAD + COLUMNS + FACE_X,x
        lda     face_chars + 2 * FACE_W,y
        sta     HEAD + 2 * COLUMNS + FACE_X,x
        lda     #COLOR_BLACK
        .repeat TOP_ROWS, n
        sta     HEAD + TO_COLOR + n * COLUMNS + FACE_X,x
        .endrepeat
        iny
        inx
        cpx     #FACE_W
        bne     @cell
        jsr     draw_seconds
        ; fall through

; ------------------------------------------------------------------------
; Shows how many mines have no flag; 0 with more flags than mines.
; ------------------------------------------------------------------------
draw_mines:
        ldy     size
        lda     mines,y
        sec
        sbc     flags
        bcs     @some
        lda     #0
@some:
        ldx     #0
        stx     digits
        ldx     #<-1
        sec
@ten:
        inx
        sbc     #10
        bcs     @ten
        adc     #10                     ; C clear
        sta     digits + 2
        stx     digits + 1
        ldx     #<(digits - seconds)
        ldy     #LED_LEFT
        bne     draw_digits             ; always

; ------------------------------------------------------------------------
; Shows the seconds.
; ------------------------------------------------------------------------
draw_seconds:
        ldx     #0
        ldy     #LED_RIGHT
        ; fall through

; ------------------------------------------------------------------------
; Shows three digits, each a cell wide and three high.
;
; @param X  where they are, from seconds
; @param Y  the column
; ------------------------------------------------------------------------
draw_digits:
        lda     #3
        sta     count
@digit:
        lda     seconds,x
        stx     place
        asl     a
        adc     seconds,x               ; C clear
        tax
        .repeat TOP_ROWS, n
        lda     led_chars + n,x
        sta     HEAD + n * COLUMNS,y
        lda     #COLOR_BLACK
        sta     HEAD + TO_COLOR + n * COLUMNS,y
        .endrepeat
        ldx     place
        inx
        iny
        dec     count
        bne     @digit
        rts

; ------------------------------------------------------------------------
; Draws field X.
; ------------------------------------------------------------------------
draw_field:
        stx     field
        lda     cells,x
        and     #OPEN | FLAG | MINE
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        ldy     state
        cpy     #LOST
        bne     @kind
        ora     #8
@kind:
        tay
        lda     kinds,y
        bpl     @known
        lda     cells,x
        and     #COUNT
@known:
        pha

        ; Its row and column, from its place: each row is 80 cells on.
        ldy     size
        lda     at_low,y
        sta     screen_ptr
        lda     at_high,y
        sta     screen_ptr + 1
        txa
@row:
        cmp     #STRIDE
        bcc     @column
        sbc     #STRIDE                 ; C set
        tax
        lda     screen_ptr
        clc
        adc     #2 * COLUMNS
        sta     screen_ptr
        txa
        bcc     @row
        inc     screen_ptr + 1
        bcs     @row                    ; always
@column:
        asl     a
        adc     screen_ptr              ; C clear
        sta     screen_ptr
        sta     color_ptr
        lda     screen_ptr + 1
        adc     #0
        sta     screen_ptr + 1
        adc     #>TO_COLOR
        sta     color_ptr + 1

        pla
        tax
        ldy     #0
        lda     first_ink,x
        sta     (color_ptr),y
        lda     other_ink,x
        iny
        sta     (color_ptr),y
        ldy     #COLUMNS
        sta     (color_ptr),y
        iny
        sta     (color_ptr),y
        txa
        asl     a
        asl     a
        tax
        lda     field_chars + 3,x
        sta     (screen_ptr),y
        dey
        lda     field_chars + 2,x
        sta     (screen_ptr),y
        ldy     #1
        lda     field_chars + 1,x
        sta     (screen_ptr),y
        dey
        lda     field_chars,x
        sta     (screen_ptr),y
        rts
