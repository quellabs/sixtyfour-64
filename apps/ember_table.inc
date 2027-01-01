; What EMBER and its editor, EMBEREDIT, share: the table they show, with the
; board and the texts beside it, the file with the levels, the joystick, the
; keys they both have and the pointer. Each includes this, and has
;
;   NAME_TAG    its name; KEYS_ROW, and the texts t_name and t_keys
;   started     called when the screen is its own, before the file is read
;   file_done   the file was read (levels_read tells how) or written
;   start_level starts level A and draws it
;   fire, go    fire was pressed; a way, Y, was; let_go: fire was let go
;   key_first   a key, before all others: C set when it was for this
;   key_last    a key that is not for both: A, its letter small
;   mouse       EV_MOUSE_DOWN
;   step        a frame of the screen
;   valid       whether it may end (CLASS_VALID)
;   draw_moves  draws the number at LEFT_ROW; draw_more: what else changes
;
; The board is in multicolour. The menu bar is light blue, which would be
; multicolour too: fix_bar makes it, and the menu, cyan.

        .include "sixtyfour.inc"
        .include "sound.inc"
        .include "hw.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "charset.inc"
        .include "request.inc"

COLUMNS         = 40            ; the table, under the menu bar
ROWS            = 24
TABLE           = SCREEN + COLUMNS
TO_COLOR        = COLOR_RAM - SCREEN

; The board, with a wall all round it in memory; on the screen a line.
WIDTH           = 10
HEIGHT          = 10
LINE            = WIDTH + 2
CELLS           = LINE * (HEIGHT + 2)
TILE_W          = 2             ; a place on the screen, in characters
TILE_H          = 2
TILE            = TILE_W * TILE_H
BOARD_X         = 3
BOARD_Y         = 2

; Beside it, the texts.
TEXT_X          = 26
LEVEL_ROW       = 3
NAME_ROW        = 4
LEFT_ROW        = 6
MESSAGE_ROW     = 9
NEXT_LINE       = 13            ; in a text

; What a place has.
EMPTY           = 0
BRICK           = 1             ; and what is round the board in memory
COLD            = 2
TURNING         = 3             ; cold, and burning in a moment
LIT             = 4

; The sprites, clear of the pointer's, and their shapes: 8 characters each.
S_FRAME         = 1
S_BLOCK         = 2
C_SPRITE_FRAME  = 8
C_SPRITE_BLOCK  = 128
.define SPRITE_BLOCK(char) ((CHARSET - $C000) / 64 + (char) / 8)
BLOCK_X         = 24 + 8 * BOARD_X              ; where place 0, 0 is for them
BLOCK_Y         = 50 + 8 + 8 * BOARD_Y
VIC_MULTI_1     = $D022         ; the characters' shared colours,
VIC_MULTI_2     = $D023
VIC_SPR_MULTI_1 = $D025         ; and the sprites'
VIC_SPR_MULTI_2 = $D026
VIC_SPR_COLORS  = VIC_SPR0_COLOR
MULTICOLOUR     = %00010000     ; in VIC_CTRL2

; A cell's colour: multicolour with the 8 added.
IN_MULTI        = 8
COLOR_RED       = 2
COLOR_CYAN      = 3
COLOR_YELLOW    = 7
COLOR_ORANGE    = 8
COLOR_DARKGREY  = 11

LOADING         = 6             ; a state: the levels' file is being read
FLAME_FRAMES    = 9             ; burning stones have another shape then
MOVES_MAX       = 32            ; of any level
GLIDE           = 4             ; the frame's pixels a frame of the screen
STEPS_MAX       = 3             ; at most so many an event

; The joystick's lines, and how long a direction is held until it counts
; again, in frames.
POINTER_DOWN    = 60            ; pixels a frame, more than any joystick's up
JOY_FIRE        = %00010000
JOY_WAIT        = 14
JOY_AGAIN       = 6

; Zero page, within one call only.
screen_ptr      = PROGRAM_ZP
color_ptr       = PROGRAM_ZP + 2
ptr             = PROGRAM_ZP + 4
ptr2            = PROGRAM_ZP + 6

; A level, in memory and in the file, and the file: what it begins with,
; how many there are, and they.
LEVEL_MOVES     = 0             ; 1: how many; 0: as many as one likes
LEVEL_NAME      = 1
NAME            = 8
LEVEL_BOARD     = LEVEL_NAME + NAME
BOARD_SIZE      = WIDTH * HEIGHT / 4
LEVEL_SIZE      = LEVEL_BOARD + BOARD_SIZE
LEVELS_MAX      = 48
MARK            = 4             ; the first bytes
STORE_SIZE      = MARK + 1 + LEVELS_MAX * LEVEL_SIZE
MENU_ROWS       = 3             ; the menu with Quit: its size on the screen
MENU_COLUMNS    = 14
MOUSE_QUIET     = 8             ; frames without the joystick until a
                                ; movement is the mouse's

        .segment "TAG"

        APPLICATION 1, init, quit, NAME_TAG

        .segment "DATA"

window:     FULL_WINDOW window_class
file:       FILE_BLOCK 8, 'S', file_name, store, STORE_SIZE, table
file_name:  .byte "EMBER.LEVELS", 0
table:      VIEW table_class, 0, 0, COLUMNS, ROWS, SF_VISIBLE, CONTROL_OPTIONS, EV_KEY_DOWN | EV_MOUSE_DOWN | EV_BROADCAST

        .segment "RODATA"

table_class:
        .word   draw_all, handle_event, view_set_state
        .word   view_change_bounds, valid, view_shutdown

; The texts' colours by their rows.
row_color:      .res 3, COLOR_YELLOW
                .res 3, COLOR_CYAN              ; the level
                .res 2, COLOR_YELLOW            ; the moves
                .res 5, COLOR_WHITE             ; the message
                .res 12, COLOR_CYAN             ; the keys

; What the boards have in two bits.
kinds:          .byte EMPTY, COLD, LIT, BRICK

; A place's colour by what it has.
tile_color:     .byte 0, COLOR_RED | IN_MULTI, COLOR_CYAN | IN_MULTI, COLOR_WHITE | IN_MULTI
                .byte COLOR_YELLOW | IN_MULTI

; The ways: up, down, left, right, and the keys for them.
ways:       .byte <-LINE, LINE, <-1, 1
way_keys:   .byte KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT
way_x:      .byte 0, 0, <-1, 1
way_y:      .byte <-1, 1, 0, 0

t_level:    .byte "Level", 0
t_left:     .byte "Moves", 0
t_loading:  .byte "Reading the  ", NEXT_LINE, "levels...    ", NEXT_LINE, "             ", 0
mark:       .byte "EMB1"

        .segment "BSS"

board:      .res CELLS
state:      .res 1              ; 0 is the usual one
level:      .res 1              ; from 0 on
frame_x:    .res 1              ; where the frame is,
frame_y:    .res 1
spot_x:     .res 1              ; and its sprite, on the way there
spot_y:     .res 1
picked:     .res 1              ; not 0: the frame is yellow
flame:      .res 1              ; frames until the burning stones flicker
flame_now:  .res 1              ; 0 or 32: which of their shapes is next
joy:        .res 1              ; the joystick's lines, 1 is active, of the
joy_wait:   .res 1              ; last frame; frames until it counts again
joy_new:    .res 1              ; those that changed
steps_left: .res 1
owner:      .res 1
hidden:     .res 1              ; not 0: the pointer is not shown
pointer_x:  .res 1              ; where it was
quiet:      .res 1              ; frames until a movement is the mouse's
store:      .res STORE_SIZE     ; the file
blank:      .res 63             ; the pointer's shape
message:    .res 2

cell:       .res 1
column:     .res 1
row:        .res 1
count:      .res 1
pressed:    .res 1              ; the way
saved:      .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Ends it: characters in one colour again; the system does the rest.
; ------------------------------------------------------------------------
quit:
        lda     VIC_CTRL2
        and     #<~MULTICOLOUR
        sta     VIC_CTRL2
        lda     hidden                  ; the pointer from the bottom to the
        beq     @shown                  ; middle
        ldy     #<-100
        jsr     move_pointer
@shown:
        rts

; Shows the message A/X.
say:
        sta     message
        stx     message + 1
draw_message:
        ldy     #MESSAGE_ROW
        lda     message
        ldx     message + 1
        jmp     put_text

; Moves the pointer by Y, down.
move_pointer:
        php
        sei
        lda     #0
        jsr     input_move
        plp
        rts

; ------------------------------------------------------------------------
; Starts it: takes the screen and makes the characters.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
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
        jsr     make_characters
        jsr     make_sprites
        lda     #0
        sta     VIC_BORDER
        sta     joy
        .assert COLOR_BLACK = 0, error
        sta     VIC_PAPER
        lda     #COLOR_DARKGREY
        sta     VIC_MULTI_1
        lda     #COLOR_ORANGE
        sta     VIC_MULTI_2
        lda     VIC_CTRL2
        ora     #MULTICOLOUR
        sta     VIC_CTRL2
        ldx     #62
        lda     #0
@blank:
        sta     blank,x
        dex
        bpl     @blank
        lda     #<table
        ldx     #>table
        ldy     #1
        jsr     timer_set
        lda     #<fix_bar
        ldx     #>fix_bar
        ldy     #HOOK_FRAME
        jsr     frame_hook
        jsr     empty_store
        jsr     started
        jsr     draw_all
        lda     #LOADING
        sta     state
        lda     #<t_loading
        ldx     #>t_loading
        jsr     say
        lda     #<STORE_SIZE
        sta     file + RQ_LENGTH
        lda     #>STORE_SIZE
        sta     file + RQ_LENGTH + 1
        lda     #<file
        ldx     #>file
        jmp     read_file
@none:
        rts

; ------------------------------------------------------------------------
; Puts the shapes in the character set.
; ------------------------------------------------------------------------
make_characters:
        lda     #<shapes
        sta     ptr
        lda     #>shapes
        sta     ptr + 1
        ldx     #0
@shape:
        lda     #0
        sta     screen_ptr + 1
        lda     shape_codes,x
        .repeat 3
        asl     a
        rol     screen_ptr + 1
        .endrepeat
        sta     screen_ptr
        lda     screen_ptr + 1
        adc     #>CHARSET               ; C clear
        sta     screen_ptr + 1
        .assert <CHARSET = 0, error
        ldy     #7
@byte:
        lda     (ptr),y
        sta     (screen_ptr),y
        dey
        bpl     @byte
        clc
        lda     ptr
        adc     #8
        sta     ptr
        bcc     @same
        inc     ptr + 1
@same:
        inx
        cpx     #SHAPES
        bne     @shape
        rts

; ------------------------------------------------------------------------
; Makes the sprites, hidden yet.
; ------------------------------------------------------------------------
make_sprites:
        ldx     #62
@byte:
        lda     frame_shape,x
        sta     CHARSET + 8 * C_SPRITE_FRAME,x
        lda     stone_shape,x
        sta     CHARSET + 8 * C_SPRITE_BLOCK,x
        dex
        bpl     @byte
        lda     #S_FRAME
        jsr     sprite_take
        lda     #S_BLOCK
        jsr     sprite_take
        lda     #SPRITE_BLOCK(C_SPRITE_FRAME)
        sta     SPRITE_POINTERS + S_FRAME
        lda     #SPRITE_BLOCK(C_SPRITE_BLOCK)
        sta     SPRITE_POINTERS + S_BLOCK
        lda     #COLOR_ORANGE
        sta     VIC_SPR_COLORS + S_BLOCK
        lda     #COLOR_DARKGREY
        sta     VIC_SPR_MULTI_1
        lda     #COLOR_YELLOW
        sta     VIC_SPR_MULTI_2
        lda     #1 << S_BLOCK
        sta     VIC_SPR_MULTI
        rts

; ------------------------------------------------------------------------
; Draws the whole table (the view's draw).
; ------------------------------------------------------------------------
draw_all:
        ldx     #ROWS - 1
@row:
        txa
        jsr     point_at_row
        ldy     #COLUMNS - 1
@cell:
        cpy     #BOARD_X + WIDTH * TILE_W
        bcs     @clear
        cpy     #BOARD_X
        bcc     @clear
        cpx     #BOARD_Y
        bcc     @clear
        cpx     #BOARD_Y + HEIGHT * TILE_H
        bcc     @next                   ; the board is drawn over what is there
@clear:
        lda     #' '
        sta     (screen_ptr),y
        lda     row_color,x
        sta     (color_ptr),y
@next:
        dey
        bpl     @cell
        dex
        bpl     @row

        ; The bricks round the board.
        lda     #COLOR_RED | IN_MULTI
        sta     saved
        lda     #BOARD_Y - 1
        ldx     #C_TOP
        jsr     rim_across
        lda     #BOARD_X - 1
        ldx     #C_LEFT
        jsr     @down
        lda     #BOARD_X + WIDTH * TILE_W
        ldx     #C_RIGHT
        jsr     @down
        lda     #BOARD_Y + HEIGHT * TILE_H
        ldx     #C_BOTTOM
        jsr     rim_across
        beq     @texts                  ; always: it ends on Z
@down:
        sta     column
        stx     row
        ldx     #BOARD_Y + HEIGHT * TILE_H - 1
@side:
        txa
        jsr     point_at_row
        lda     row
        ldy     column
        jsr     rim
        dex
        cpx     #BOARD_Y - 1
        bne     @side
        rts
@texts:
        ldy     #1
        lda     #<t_name
        ldx     #>t_name
        jsr     put_text
        ldy     #LEVEL_ROW
        lda     #<t_level
        ldx     #>t_level
        jsr     put_text
        ldy     #LEFT_ROW
        lda     #<t_left
        ldx     #>t_left
        jsr     put_text
        ldy     #KEYS_ROW
        lda     #<t_keys
        ldx     #>t_keys
        jsr     put_text
        ; fall through

; ------------------------------------------------------------------------
; Draws what changes in a level, over what is there.
; ------------------------------------------------------------------------
draw_state:
        jsr     draw_message
        lda     #LEVEL_ROW
        jsr     point_at_row
        ldy     #TEXT_X + 6
        ldx     level
        inx
        txa
        jsr     put_number
        jsr     draw_name
        jsr     draw_moves
        jsr     draw_more
        jmp     draw_board

draw_name:
        lda     #NAME_ROW
        jsr     point_at_row
        jsr     level_at
        ldx     #TEXT_X
        ldy     #LEVEL_NAME
@letter:
        lda     (ptr),y
        sty     saved
        pha
        txa
        tay
        pla
        sta     (screen_ptr),y
        inx
        ldy     saved
        iny
        cpy     #LEVEL_NAME + NAME
        bne     @letter
        rts

; X all along row A, in the color saved.
rim_across:
        jsr     point_at_row
        txa
        ldy     #BOARD_X + WIDTH * TILE_W
@on:
        jsr     rim
        dey
        cpy     #BOARD_X - 2
        bne     @on
        rts
rim:
        sta     (screen_ptr),y
        pha
        lda     saved
        sta     (color_ptr),y
        pla
        rts

; ------------------------------------------------------------------------
; Draws the board: the floor, and the stones on it.
; ------------------------------------------------------------------------
draw_board:
        ldx     #LINE + 1
        ldy     #0
        sty     row
@row:
        ldy     #0
        sty     column
@place:
        stx     cell
        lda     board,x
        jsr     draw_tile
        ldx     cell
        inx
        inc     column
        lda     column
        cmp     #WIDTH
        bne     @place
        inx                             ; over the walls at the sides
        inx
        inc     row
        lda     row
        cmp     #HEIGHT
        bne     @row
        rts

; ------------------------------------------------------------------------
; Draws what A says at column and row of the board.
; ------------------------------------------------------------------------
draw_tile:
        tax
        beq     @floor
        .assert EMPTY = 0, error
        lda     tile_color,x
        sta     saved
        txa
        asl     a
        asl     a
        tax                             ; in tiles
        .assert TILE = 4, error
        lda     row
        asl     a
        adc     #BOARD_Y                ; C clear
        jsr     @line
        lda     row
        asl     a
        adc     #BOARD_Y + 1
@line:
        jsr     point_at_row
        lda     column
        asl     a
        adc     #BOARD_X                ; C clear
        tay
        jsr     @char
        iny
@char:
        lda     tiles,x
        sta     (screen_ptr),y
        lda     saved
        sta     (color_ptr),y
        inx
        rts
        .assert TILE_W = 2 && TILE_H = 2, error

        ; The floor: floor + 40 * row + 2 * column, and 20 on for the row under
        ; it.
@floor:
        lda     #0
        sta     ptr + 1
        lda     row
        asl     a
        asl     a
        adc     row                     ; * 5, * 8; C clear
        asl     a
        asl     a
        asl     a
        rol     ptr + 1
        adc     column                  ; C clear
        bcc     @low
        inc     ptr + 1
        clc
@low:
        adc     column
        bcc     @sum
        inc     ptr + 1
        clc
@sum:
        adc     #<floor
        sta     ptr
        lda     ptr + 1
        adc     #>floor
        sta     ptr + 1
        lda     row
        asl     a
        adc     #BOARD_Y
        jsr     @floor_line
        clc
        lda     ptr
        adc     #WIDTH * TILE_W
        sta     ptr
        bcc     @under
        inc     ptr + 1
@under:
        lda     row
        asl     a
        adc     #BOARD_Y + 1
@floor_line:
        jsr     point_at_row
        lda     column
        asl     a
        adc     #BOARD_X
        sta     saved
        ldy     #1
@floor_char:
        lda     (ptr),y
        pha
        tya
        pha
        clc
        adc     saved
        tay
        pla
        tax
        pla
        sta     (screen_ptr),y
        lda     #COLOR_WHITE | IN_MULTI
        sta     (color_ptr),y
        txa
        tay
        dey
        bpl     @floor_char
        rts

; ------------------------------------------------------------------------
; Points screen_ptr and color_ptr at the start of the table's row A. Keeps
; X and Y.
; ------------------------------------------------------------------------
point_at_row:
        sta     screen_ptr
        lda     #0
        sta     screen_ptr + 1
        lda     screen_ptr              ; * 5, * 8
        asl     a
        asl     a
        adc     screen_ptr              ; C clear: 23 at most
        asl     a
        rol     screen_ptr + 1
        asl     a
        rol     screen_ptr + 1
        asl     a
        rol     screen_ptr + 1
        adc     #<TABLE                 ; C clear
        sta     screen_ptr
        sta     color_ptr
        lda     screen_ptr + 1
        adc     #>TABLE
        sta     screen_ptr + 1
        adc     #>TO_COLOR              ; C clear
        sta     color_ptr + 1
        .assert <TO_COLOR = 0, error
        rts

; ------------------------------------------------------------------------
; Puts the text at A/X at TEXT_X, from row Y on.
; ------------------------------------------------------------------------
put_text:
        sta     ptr
        stx     ptr + 1
@line:
        sty     row
        tya
        jsr     point_at_row
        ldx     #0
        ldy     #TEXT_X
@char:
        lda     (ptr,x)
        beq     @done
        inc     ptr
        bne     @same
        inc     ptr + 1
@same:
        cmp     #NEXT_LINE
        beq     @next
        sta     (screen_ptr),y
        iny
        bne     @char                   ; always
@next:
        ldy     row
        iny
        bne     @line                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Puts the number A, to 99, in two characters of the row of screen_ptr, from
; column Y on.
; ------------------------------------------------------------------------
put_number:
        ldx     #'0'
@tens:
        cmp     #10
        bcc     @units
        sbc     #10                     ; C set
        inx
        bne     @tens                   ; always
@units:
        pha
        txa
        sta     (screen_ptr),y
        iny
        pla
        ora     #'0'
        sta     (screen_ptr),y
        rts

; ------------------------------------------------------------------------
; Points ptr at the level.
; ------------------------------------------------------------------------
level_at:
        lda     #<(store + MARK + 1)
        sta     ptr
        lda     #>(store + MARK + 1)
        sta     ptr + 1
        ldx     level
        beq     @there
@next:
        jsr     next_at
        dex
        bne     @next
@there:
        rts

; ptr a level on.
next_at:
        clc
        lda     ptr
        adc     #LEVEL_SIZE
        sta     ptr
        bcc     @same
        inc     ptr + 1
@same:
        rts

; ptr from the level to its board.
at_board:
        clc
        lda     ptr
        adc     #LEVEL_BOARD
        sta     ptr
        bcc     @same
        inc     ptr + 1
@same:
        rts

; ------------------------------------------------------------------------
; Puts one level in the store, with nothing on it.
; ------------------------------------------------------------------------
empty_store:
        ldx     #MARK - 1
@mark:
        lda     mark,x
        sta     store,x
        dex
        bpl     @mark
        lda     #1
        sta     store + MARK
        lda     #0
        sta     level
        jsr     level_at
        ldy     #LEVEL_SIZE - 1
@byte:
        lda     #0
        cpy     #LEVEL_BOARD
        bcs     @is
        cpy     #LEVEL_NAME
        bcc     @is
        lda     #' '
@is:
        sta     (ptr),y
        dey
        bpl     @byte
        rts

; Tells whether the file that was read has levels; what is in the store is
; not to be used when not.
;
; @return C  clear when it has
levels_read:
        lda     file + RQ_ERROR
        cmp     #IO_OK
        bne     @no
        ldx     #MARK - 1
@mark:
        lda     store,x
        cmp     mark,x
        bne     @no
        dex
        bpl     @mark
        lda     store + MARK
        beq     @no
        cmp     #LEVELS_MAX + 1
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Puts the level on the board.
; ------------------------------------------------------------------------
load_level:
        jsr     level_at
        jsr     at_board
        ldx     #CELLS
        lda     #BRICK
@round:
        sta     board - 1,x
        dex
        bne     @round
        ldx     #LINE + 1
        lda     #WIDTH
        sta     count                   ; left in the row
        ldy     #0
@byte:
        lda     (ptr),y
        sta     saved
        sty     cell
        ldy     #4
@place:
        tya
        pha
        lda     saved
        lsr     saved
        lsr     saved
        and     #%11
        tay
        lda     kinds,y
        sta     board,x
        inx
        dec     count
        bne     @on
        inx                             ; over the sides
        inx
        lda     #WIDTH
        sta     count
@on:
        pla
        tay
        dey
        bne     @place
        ldy     cell
        iny
        cpy     #BOARD_SIZE
        bne     @byte
        rts

; ------------------------------------------------------------------------
; The table's events.
; ------------------------------------------------------------------------
handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @other
        jmp     key
@other:
        cmp     #EV_MOUSE_DOWN
        bne     @message
        jmp     mouse
@message:
        cmp     #EV_BROADCAST
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_IO_DONE
        bne     @no_file
        jmp     file_done
@no_file:
        cmp     #CM_TIMER
        bne     @done

        jsr     read_joystick
        jsr     watch_pointer
        lda     event + EVENT_INFO
        beq     @done
        cmp     #STEPS_MAX
        bcc     @count
        lda     #STEPS_MAX
@count:
        sta     steps_left
@step:
        jsr     step_frame
        dec     steps_left
        bne     @step
@done:
        rts

; ------------------------------------------------------------------------
; Shows the pointer once the mouse moves it, hides it while the joystick
; plays: that may move the pointer as well, and its fire press the button,
; so it is then kept at the bottom, where nothing is.
; ------------------------------------------------------------------------
watch_pointer:
        lda     joy
        beq     @no_joystick
        lda     #MOUSE_QUIET
        sta     quiet
        jsr     hide_pointer
@no_joystick:
        ldx     pointer_x
        lda     VIC_SPR0_X
        sta     pointer_x
        ldy     hidden
        beq     @done
        ldy     quiet
        beq     @can
        dec     quiet
        bpl     @down                   ; always
@can:
        cpx     pointer_x
        beq     @down
        lda     #0
        sta     hidden
        lda     #POINTER_ARROW
        jsr     pointer_set
        ldy     #<-100                  ; to the middle
        jmp     move_pointer
@down:
        ldy     #POINTER_DOWN
        jmp     move_pointer
@done:
        rts

hide_pointer:
        lda     hidden
        bne     @done
        inc     hidden
        lda     #MOUSE_QUIET
        sta     quiet
        lda     #<blank
        sta     r1
        lda     #>blank
        sta     r1 + 1
        lda     #POINTER_OWN
        jmp     pointer_set
@done:
        rts

; ------------------------------------------------------------------------
; Makes what is light blue in the menu bar and the open menu cyan. From the
; frame's interrupt, as the timer stands still while the menu is open; so it
; uses no zero page.
; ------------------------------------------------------------------------
fix_bar:
        ldx     #COLUMNS - 1
@bar:
        lda     COLOR_RAM,x
        and     #$0F
        cmp     #COLOR_LIGHTBLUE
        bne     @next
        lda     #COLOR_CYAN
        sta     COLOR_RAM,x
@next:
        dex
        bpl     @bar
        ldx     #MENU_COLUMNS - 1
@menu:
        .repeat MENU_ROWS, n
        lda     COLOR_RAM + COLUMNS * (n + 1),x
        and     #$0F
        cmp     #COLOR_LIGHTBLUE
        bne     :+
        lda     #COLOR_CYAN
        sta     COLOR_RAM + COLUMNS * (n + 1),x
:
        .endrepeat
        dex
        bpl     @menu
        rts

; ------------------------------------------------------------------------
; Reads the joystick in port 2 and does what it says: fire when it goes
; down, a direction then too, and again while it is held. As the keyboard
; shares the lines, it is not read while a key of their row is down (see
; ext/joy.s).
; ------------------------------------------------------------------------
read_joystick:
        php
        sei
        jsr     input_port1
        ora     CIA1_PRB
        ldx     #$FF
        cmp     #$FF
        bne     @lines
        ldx     CIA1_PRA
@lines:
        plp
        txa
        eor     #$FF
        and     #JOY_FIRE | %1111
        tax
        eor     joy
        sta     joy_new
        stx     joy
        and     #JOY_FIRE
        beq     @ways
        and     joy
        beq     @let_go
        jsr     fire
        jmp     @ways
@let_go:
        jsr     let_go
@ways:
        lda     joy
        and     #%1111
        beq     @none
        ldx     #JOY_WAIT
        lda     joy_new
        and     #%1111
        bne     @now
        lda     joy_wait                ; held: 0 is until it is let go
        beq     @none
        dec     joy_wait
        bne     @none
        ldx     #JOY_AGAIN
@now:
        stx     joy_wait
        ldy     #<-1
        lda     joy
@way:
        iny
        lsr     a
        bcc     @way
        jmp     go
@none:
        rts

; ------------------------------------------------------------------------
; A key: the cursor keys are the ways, SPACE and RETURN fire; N, P, Q.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @none
        lda     event + EVENT_CODE
        pha
        jsr     clear_event
        pla
        jsr     key_first
        bcs     @none
        ldy     #3
@way:
        cmp     way_keys,y
        beq     @go
        dey
        bpl     @way
        cmp     #' '
        beq     @fire
        cmp     #KEY_RETURN
        beq     @fire
        ora     #$20
        cmp     #'q'
        beq     @quit
        cmp     #'n'
        beq     next_level
        cmp     #'p'
        beq     previous_level
        jmp     key_last
@none:
        rts
@quit:
        ldy     owner
        jmp     app_quit
@go:
        tya
        pha
        jsr     hide_pointer
        pla
        tay
        jmp     go
@fire:
        jsr     hide_pointer
        jmp     fire

previous_level:
        ldx     level
        bne     @before
        ldx     store + MARK
@before:
        dex
        txa
        jmp     start_level

next_level:
        ldx     level
        inx
        cpx     store + MARK
        bcc     @there
        ldx     #0
@there:
        txa
        jmp     start_level

; Gives the place in the frame, X, and what it has.
in_frame:
        lda     frame_y
        asl     a
        adc     frame_y                 ; C clear: * 12
        asl     a
        asl     a
        adc     frame_x
        adc     #LINE + 1
        .assert LINE = 12, error
        tax
        lda     board,x
        rts

; ------------------------------------------------------------------------
; The frame one place the way pressed.
;
; @return C  set when that is off the board
; ------------------------------------------------------------------------
move_frame:
        ldy     pressed
        clc
        lda     frame_x
        adc     way_x,y
        cmp     #WIDTH
        bcs     @none
        tax
        lda     frame_y
        adc     way_y,y                 ; C clear
        cmp     #HEIGHT
        bcs     @none
        sta     frame_y
        stx     frame_x
@none:
        rts

times_16:
        asl     a
        asl     a
        asl     a
        asl     a
        rts

; Gives where the frame's sprite is to be: A across, X down.
frame_spot:
        lda     frame_y
        jsr     times_16
        adc     #BLOCK_Y - 2            ; C clear
        tax
        lda     frame_x
        jsr     times_16
        adc     #BLOCK_X - 2
        rts

jump_frame:
        jsr     frame_spot
        sta     spot_x
        stx     spot_y
        rts

; ------------------------------------------------------------------------
; A frame of the screen: the burning stones flicker, the frame is on its way.
; ------------------------------------------------------------------------
step_frame:
        dec     flame
        bpl     @burning
        lda     #FLAME_FRAMES
        sta     flame
        jsr     flicker
@burning:
        jsr     frame_spot
        ldy     #0
        jsr     @nearer
        txa
        iny
        jsr     @nearer
        lda     spot_x
        sta     VIC_SPR0_X + 2 * S_FRAME
        lda     spot_y
        sta     VIC_SPR0_Y + 2 * S_FRAME
        ldx     #COLOR_WHITE
        lda     picked
        beq     @color
        ldx     #COLOR_YELLOW
@color:
        stx     VIC_SPR_COLORS + S_FRAME
        lda     #1 << S_FRAME
        ora     VIC_SPR_ENABLE
        sta     VIC_SPR_ENABLE
        jmp     step

        ; spot_x or spot_y, by Y, nearer to A. Keeps X.
@nearer:
        sta     saved
        lda     spot_x,y
        cmp     saved
        beq     @there
        bcs     @less
        adc     #GLIDE                  ; C clear
        cmp     saved
        bcc     @is
        lda     saved
@is:
        sta     spot_x,y
        rts
@less:
        sbc     #GLIDE                  ; C set
        cmp     saved
        bcs     @is
        lda     saved
        bcc     @is                     ; always
@there:
        rts

; ------------------------------------------------------------------------
; Gives the burning stones their other shape.
; ------------------------------------------------------------------------
flicker:
        lda     flame_now
        eor     #32
        sta     flame_now
        tax
        ldy     #0
@byte:
        lda     lit_shapes,x
        sta     CHARSET + 8 * C_LIT,y
        inx
        iny
        cpy     #32
        bne     @byte
        rts

        .segment "RODATA"

        .include "ember.inc"
