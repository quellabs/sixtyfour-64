; The desktop's pointer: its sprite, place and buttons, and the mouse
; events they make. A frame hook, in both rounds of the kernel's
; interrupt, reads the devices (input_read), moves the sprite, sends
; EV_MOUSE_MOVE when the pointer is in another cell, and once a frame
; EV_MOUSE_DOWN, EV_MOUSE_UP and EV_MOUSE_AUTO into the kernel's event queue.
;
; A move is sent only into an empty queue: moves cannot fill it and
; crowd out a press or a key, and there is one to take at most. While it
; waits the pointer goes on, so the move is given the pointer's cell of
; the moment it is taken (take_event, which the desktop takes its events
; with): a main program that is behind (a file loads, a redraw is slow)
; never acts on a cell the pointer has left. A button pressed or let go
; is always sent, after a move when its cell was not told: no press or
; release comes at a cell that no move told of. A held button's repeat
; is sent whatever waits, and tells its cell itself.
;
; Everything here but pointer_init, pointer_set and take_event runs in
; the interrupt, and uses no zero page.

        .include "hw.inc"
        .include "event.inc"

        .include "tag.inc"

        .export pointer_init, pointer_frame, pointer_set, take_event
        .export add_x, subtract_y, mouse_x, mouse_y     ; for the tests,
        .export double_click, double                    ; as these
        .import queue_put, queue_peek, queue_get
        .import input_read, frame_hook, sprite_take
        .importzp ticks, r1, event

WIDTH           = 320           ; the pointer's range, in pixels
HEIGHT          = 200
SPRITE_X0       = 24            ; the screen's top left in sprite coordinates
SPRITE_Y0       = 50
AUTO_DELAY      = 20            ; frames before a held button repeats
AUTO_RATE       = 3             ; frames between repeats

        .segment "BSS"

mouse_x:     .res 2             ; 0 to WIDTH - 1
mouse_y:     .res 1             ; 0 to HEIGHT - 1
column:      .res 1             ; the cell the pointer is in
cell_row:    .res 1
buttons:     .res 1             ; BUTTON_ bits held
held:        .res 1             ; BUTTON_ bits the devices held last frame
mouse_event: .res EVENT_SIZE    ; the mouse event last sent: its cell is
                                ; the one the main program was told
auto_wait:   .res 1             ; frames until the next EV_MOUSE_AUTO
double:      .res 1             ; BUTTON_DOUBLE for the press being sent, or 0

        .segment "RODATA"

; The built-in shapes, by their POINTER_ numbers: the left 16 pixels of
; each one's first SHAPE_ROWS rows; there is nothing in the others.
SHAPE_ROWS  = 15
shapes:
        ; An arrow.
        .assert POINTER_ARROW = 0 && POINTER_BUSY = 1 && POINTER_SHAPES = 2, error, "shapes' order"
        .byte   $80,0, $C0,0, $E0,0, $F0,0, $F8,0, $FC,0, $FE,0, $FF,0
        .byte   $F8,0, $D8,0, $8C,0, $0C,0, $06,0, $06,0, 0,0
        ; An hourglass, 11 pixels wide, its corner at the arrow's tip.
        .byte   $FF,$E0, $80,$20, $40,$40, $5F,$40, $2E,$80, $15,$00, $0A,$00, $04,$00
        .byte   $0A,$00, $11,$00, $24,$80, $4A,$40, $5F,$40, $BF,$A0, $FF,$E0

        .segment "ONCE"

; ------------------------------------------------------------------------
; Takes sprite 0 (in front of the others) for the pointer, centres it,
; turns it on and hooks it into both rounds of the kernel's frame.
; ------------------------------------------------------------------------
pointer_init:
        lda     #0
        jsr     sprite_take
        lda     #POINTER_ARROW
        jsr     pointer_set
        lda     #(POINTER_SPRITE - SCREEN) / 64
        sta     SPRITE_POINTERS

        lda     #<(WIDTH / 2)
        sta     mouse_x
        lda     #HEIGHT / 2
        sta     mouse_y
        lda     #0
        sta     mouse_x+1               ; the half width's high byte
        .assert >(WIDTH / 2) = 0, error, "the half width needs its high byte"
        sta     buttons                 ; held is set by each frame

        lda     #COLOR_WHITE
        sta     VIC_SPR0_COLOR
        lda     #%00000001
        sta     VIC_SPR_ENABLE
        jsr     place_sprite
        jsr     find_cell               ; where it starts needs no move
        sta     mouse_event + EVENT_ROW
        lda     column
        sta     mouse_event + EVENT_COLUMN
        lda     #<pointer_frame
        ldx     #>pointer_frame
        ldy     #HOOK_BOTH
        jmp     frame_hook

        .segment "CODE"

; ------------------------------------------------------------------------
; Gives the pointer a shape (jump table), built in or the program's own.
; It shows at once and stays until changed; the arrow comes back when an
; application ends (app.s). Changes A and X; keeps Y and r1.
;
; @param A  a POINTER_ shape (event.inc); POINTER_OWN: r1 its 63 bytes
;           of sprite data (24 by 21 pixels, 3 bytes a row, its point at
;           the top left)
; ------------------------------------------------------------------------
pointer_set:
        cmp     #POINTER_OWN
        beq     @own
        cmp     #POINTER_SHAPES
        bcs     @done
        tax
        beq     @built_in
        ldx     #2 * SHAPE_ROWS         ; the second one's place
@built_in:
        tya
        pha
        ldy     #0
@row:
        lda     shapes,x                ; two bytes of a row, and a 0
        sta     POINTER_SPRITE,y
        inx
        iny
        lda     shapes,x
        sta     POINTER_SPRITE,y
        inx
        iny
        lda     #0
@blank:
        sta     POINTER_SPRITE,y
        iny
        cpy     #3 * SHAPE_ROWS
        bcc     @row
        cpy     #63                     ; the rows after them
        bcc     @blank
        pla
        tay
@done:
        rts

@own:
        lda     r1
        sta     @from + 1
        lda     r1 + 1
        sta     @from + 2
        ldx     #63 - 1
@from:
        lda     $FFFF,x
        sta     POINTER_SPRITE,x
        dex
        bpl     @from
        rts

; ------------------------------------------------------------------------
; Takes the next event from the kernel's queue into event: the main
; loop's, in place of queue_get. A move with nothing behind it gets the
; cell the pointer is in now, which is then the cell told: the pointer
; went on while the move waited, and sent no other. With an event behind
; it the move stays as it was, as that one came after it, where the
; pointer was by then.
;
; @return C  set when the queue was empty
; ------------------------------------------------------------------------
take_event:
        jsr     queue_get
        bcs     @done
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_MOVE
        bne     @got
        php
        sei                             ; the pointer's hook stays out
        jsr     queue_peek
        bcc     @behind
        lda     column
        sta     event + EVENT_COLUMN
        sta     mouse_event + EVENT_COLUMN
        lda     cell_row
        sta     event + EVENT_ROW
        sta     mouse_event + EVENT_ROW
@behind:
        plp
@got:
        clc
@done:
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; The frame hook: moves the sprite and sends the events. With events
; waiting in the queue it sends no move.
;
; @param A  0 for the frame's round (buttons too), else the half-way one
; ------------------------------------------------------------------------
pointer_frame:
        pha
        jsr     input_read
        stx     held
        jsr     move_by
        jsr     place_sprite
        jsr     find_cell
        jsr     queue_peek              ; C set: the queue is empty
        pla                             ; keeps C
        beq     @frame
        bcs     tell_cell               ; half-way: a move at most
        rts
@frame:
        lda     held
        eor     buttons                 ; keeps C too
        bne     button_change
        bcc     @auto                   ; behind: no move
        jsr     tell_cell

        ; EV_MOUSE_AUTO while a button stays down: after AUTO_DELAY
        ; frames, then every AUTO_RATE frames.
@auto:
        lda     buttons
        beq     no_event
        dec     auto_wait
        bne     no_event
        lda     #AUTO_RATE
        sta     auto_wait
        ldy     #EV_MOUSE_AUTO
        bne     send

; ------------------------------------------------------------------------
; Sends EV_MOUSE_DOWN or EV_MOUSE_UP: the buttons changed. Its cell
; first, in a move, when one waited for the queue to be empty.
; ------------------------------------------------------------------------
button_change:
        jsr     tell_cell
        lda     #AUTO_DELAY
        sta     auto_wait

        ; A newly held button is a press; otherwise one was let go.
        ldx     held
        ldy     #EV_MOUSE_UP
        lda     buttons
        eor     #$FF
        stx     buttons
        and     buttons
        beq     send
        jsr     double_click            ; keeps Y
        ldy     #EV_MOUSE_DOWN
        bne     send
no_event:
        rts

; ------------------------------------------------------------------------
; Sends EV_MOUSE_MOVE when the pointer is not in the cell the last mouse
; event told, of whichever type.
; ------------------------------------------------------------------------
tell_cell:
        lda     column
        cmp     mouse_event + EVENT_COLUMN
        bne     @moved
        lda     cell_row
        cmp     mouse_event + EVENT_ROW
        beq     no_event
@moved:
        ldy     #EV_MOUSE_MOVE
        ; fall through

; ------------------------------------------------------------------------
; Sends a mouse event with the pointer's cell and buttons.
;
; @param Y  the event's type
; ------------------------------------------------------------------------
send:
        sty     mouse_event + EVENT_TYPE
        lda     column
        sta     mouse_event + EVENT_COLUMN
        lda     cell_row
        sta     mouse_event + EVENT_ROW
        lda     buttons
        ora     double
        sta     mouse_event + EVENT_BUTTONS
        lda     #0
        sta     double
        lda     #<mouse_event
        ldx     #>mouse_event
        jmp     queue_put

; ------------------------------------------------------------------------
; Marks a press in the last press's cell within half a second as a double
; click. A third press soon after is a first again. Changes only
; A.
; ------------------------------------------------------------------------
double_click:
        lda     ticks
        sec
last_down = * + 1                       ; ticks at the last press
        sbc     #0
        asl     a
        bcs     first_press
        cmp     FRAME_RATE
        bcs     first_press
        lda     column
last_column = * + 1                     ; and its cell
        cmp     #0
        bne     first_press
        lda     cell_row
last_row = * + 1                        ; and row
        cmp     #0
        bne     first_press
        lda     #BUTTON_DOUBLE
        sta     double
        lda     FRAME_RATE              ; half a second back: the next is no
        lsr     a                       ; double click
        eor     #$FF
        sec
        adc     ticks
        .byte   $2C                     ; BIT abs (RAM): skips the LDA below
first_press:
        lda     ticks
        sta     last_down               ; and its cell (on a double, the same)
        lda     column
        sta     last_column
        lda     cell_row
        sta     last_row
        rts

; ------------------------------------------------------------------------
; Adds a movement to mouse_x, kept from 0 to WIDTH - 1.
;
; @param A  the movement, signed
; @param X  its high byte
; ------------------------------------------------------------------------
add_x:
        clc
        adc     mouse_x
        sta     mouse_x
        txa
        adc     mouse_x+1
        sta     mouse_x+1
        bmi     @left_edge

        ; A byte's movement goes at most to 446: past the edge the high
        ; byte is already that of WIDTH - 1.
        cmp     #>WIDTH
        bcc     @done
        lda     mouse_x
        cmp     #<WIDTH
        bcc     @done
        lda     #<(WIDTH - 1)
        sta     mouse_x
        rts

@left_edge:
        lda     #0
        sta     mouse_x
        sta     mouse_x+1
@done:
        rts

; ------------------------------------------------------------------------
; Sets X to the high byte of the signed byte in A.
;
; @param A  the byte
; @return X  $00 or $FF; A kept
; ------------------------------------------------------------------------
sign_of_a:
        ldx     #$00
        cmp     #$80
        bcc     @done
        dex
@done:
        rts

; ------------------------------------------------------------------------
; Moves the pointer by a movement. No movement adds nothing.
;
; @param A  across, signed: right is positive
; @param Y  down, signed: down is positive
; ------------------------------------------------------------------------
move_by:
        jsr     sign_of_a
        jsr     add_x

        ; subtract_y takes up as positive.
        tya
        eor     #$FF
        clc
        adc     #1
        jsr     sign_of_a
        ; fall through

; ------------------------------------------------------------------------
; Subtracts a movement from mouse_y (up is positive), kept from 0 to
; HEIGHT - 1. Changes X.
;
; @param A  the movement, signed
; @param X  its high byte
; ------------------------------------------------------------------------
subtract_y:
        eor     #$FF                    ; mouse_y - A, the carry as SBC's
        sec
        adc     mouse_y
        inx                             ; 0 when moving down; keeps the carry
        beq     @moving_down

        ; Up: below 0 is a borrow.
        bcs     @check_bottom
        lda     #0
        beq     @store

@moving_down:
        ; Down (a negative movement subtracted): past 255 is no borrow.
        bcs     @bottom
@check_bottom:
        cmp     #HEIGHT
        bcc     @store
@bottom:
        lda     #HEIGHT - 1
@store:
        sta     mouse_y
        rts

; ------------------------------------------------------------------------
; Puts the pointer's sprite at mouse_x, mouse_y.
; ------------------------------------------------------------------------
place_sprite:
        lda     mouse_y
        clc
        adc     #SPRITE_Y0
        sta     VIC_SPR0_Y

        lda     mouse_x                 ; no carry: mouse_y + SPRITE_Y0 < 256
        adc     #SPRITE_X0
        sta     VIC_SPR0_X
        lda     mouse_x+1
        adc     #0
        lsr     a                       ; the ninth bit into the carry,
        lda     VIC_SPR_XHI
        and     #%11111110
        adc     #0                      ; and into bit 0
        sta     VIC_SPR_XHI
        rts

; ------------------------------------------------------------------------
; Sets column and cell_row to the cell under the pointer's tip. Changes
; only A.
; ------------------------------------------------------------------------
find_cell:
        lda     mouse_x+1
        lsr     a
        lda     mouse_x
        ror     a
        lsr     a
        lsr     a
        sta     column
        lda     mouse_y
        lsr     a
        lsr     a
        lsr     a
        sta     cell_row
        rts
