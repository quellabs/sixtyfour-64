; The desktop's pointer (docs/plan.md, "Input, not a pointer", step 10c):
; its sprite, its place and its buttons, and the mouse events they make.
; The kernel keeps only what the devices report (src/kernel/devices.s):
; a frame hook here, in both rounds of the kernel's interrupt, takes
; their movement and buttons (input_read), moves the sprite, sends
; EV_MOUSE_MOVE when the pointer comes into another cell, and once a
; frame EV_MOUSE_DOWN, EV_MOUSE_UP and EV_MOUSE_AUTO (as Turbo Vision's
; evMouseAuto) when the buttons change or stay down. The events go into
; the EVENTS library's queue (queue_put).
;
; Its shape is the program's to choose (pointer_set): the arrow, the
; hourglass while it reads from a drive, or a shape of its own.
;
; Everything here but pointer_init and pointer_set runs in the
; interrupt, and uses no zero page.

        .include "hw.inc"
        .include "event.inc"

        .include "tag.inc"

        .export pointer_init, pointer_frame, pointer_set
        .export add_x, subtract_y, mouse_x, mouse_y     ; for the tests
        .import queue_put, input_read, frame_hook, sprite_take
        .importzp ticks, r1

WIDTH           = 320           ; the pointer's range, in pixels
HEIGHT          = 200
SPRITE_X0       = 24            ; the screen's top left in sprite coordinates
SPRITE_Y0       = 50
AUTO_DELAY      = 20            ; frames before a held button repeats
AUTO_RATE       = 3             ; frames between repeats
DOUBLE_TIME     = 25            ; frames within which a second press is a double click

        .segment "BSS"

mouse_x:     .res 2             ; 0 to WIDTH - 1
mouse_y:     .res 1             ; 0 to HEIGHT - 1
scratch:     .res 1
column:      .res 1             ; the cell the pointer is in
cell_row:    .res 1
buttons:     .res 1             ; BUTTON_ bits held
held:        .res 1             ; BUTTON_ bits the devices held last frame
mouse_event: .res EVENT_SIZE    ; the mouse event being sent
auto_wait:   .res 1             ; frames until the next EV_MOUSE_AUTO
double:      .res 1             ; BUTTON_DOUBLE for the press being sent, or 0
last_down:   .res 1             ; ticks at the last press
last_column: .res 1             ; and its cell
last_row:    .res 1

        .segment "RODATA"

; The pointer: an arrow, 24 by 21 pixels, 3 bytes a row.
pointer_shape:
        .byte   $80,0,0, $C0,0,0, $E0,0,0, $F0,0,0, $F8,0,0, $FC,0,0
        .byte   $FE,0,0, $FF,0,0, $F8,0,0, $D8,0,0, $8C,0,0, $0C,0,0
        .byte   $06,0,0, $06,0,0
        .res    7 * 3, 0

; The hourglass: 11 by 15 pixels from the top left, where the arrow's
; tip is.
busy_shape:
        .byte   $FF,$E0,0, $80,$20,0, $40,$40,0, $5F,$40,0, $2E,$80,0
        .byte   $15,$00,0, $0A,$00,0, $04,$00,0, $0A,$00,0, $11,$00,0
        .byte   $24,$80,0, $4A,$40,0, $5F,$40,0, $BF,$A0,0, $FF,$E0,0
        .res    6 * 3, 0

; The built-in shapes, by their POINTER_ numbers.
shape_lo:   .byte   <pointer_shape, <busy_shape
shape_hi:   .byte   >pointer_shape, >busy_shape

        .segment "CODE"

; ------------------------------------------------------------------------
; Takes sprite 0 (in front of the others) for the pointer, puts it in
; the middle of the screen, turns it on, and hooks it into both rounds of
; the kernel's frame.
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
        lda     #>(WIDTH / 2)
        sta     mouse_x+1
        lda     #HEIGHT / 2
        sta     mouse_y
        lda     #0
        sta     buttons
        sta     held

        lda     #COLOR_WHITE
        sta     VIC_SPR0_COLOR
        lda     #%00000001
        sta     VIC_SPR_ENABLE
        jsr     place_sprite
        jsr     find_cell
        lda     #<pointer_frame
        ldx     #>pointer_frame
        ldy     #HOOK_BOTH
        jmp     frame_hook

; ------------------------------------------------------------------------
; Gives the pointer a shape (jump table): one of the built-in ones, or the
; program's own. It shows at once, and stays until it is changed: set
; POINTER_BUSY before reading from a drive, and POINTER_ARROW after. When
; an application ends, the arrow comes back (app.s). Changes A and X;
; keeps Y and r1.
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
        lda     shape_lo,x
        sta     @from + 1
        lda     shape_hi,x
        sta     @from + 2
        jmp     @copy
@own:
        lda     r1
        sta     @from + 1
        lda     r1 + 1
        sta     @from + 2

@copy:
        ldx     #63 - 1
@from:
        lda     $FFFF,x
        sta     POINTER_SPRITE,x
        dex
        bpl     @from
@done:
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; The frame hook: the devices' movement and buttons since the last round
; move the sprite and send the events.
;
; @param A  0 for the frame's round (buttons too), else the half-way one
; ------------------------------------------------------------------------
pointer_frame:
        pha
        jsr     input_read
        stx     held
        jsr     move_by
        jsr     place_sprite
        jsr     cell_event
        pla
        bne     @done
        ldx     held
        jmp     button_events
@done:
        rts

; ------------------------------------------------------------------------
; Moves the pointer by a movement.
;
; @param A  across, signed: right is positive
; @param Y  down, signed: down is positive
; ------------------------------------------------------------------------
move_by:
        tax
        beq     @down
        jsr     sign_of_a
        jsr     add_x
@down:
        tya
        beq     @done

        ; subtract_y counts up as the pointer goes up: the opposite.
        eor     #$FF
        clc
        adc     #1
        jsr     sign_of_a
        jmp     subtract_y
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
        ldx     #$FF
@done:
        rts

; ------------------------------------------------------------------------
; Sends EV_MOUSE_MOVE when the pointer came into another cell.
; ------------------------------------------------------------------------
cell_event:
        lda     column
        pha
        lda     cell_row
        pha
        jsr     find_cell
        pla
        cmp     cell_row
        bne     @moved_pop
        pla
        cmp     column
        bne     @moved
        rts
@moved_pop:
        pla
@moved:
        lda     #EV_MOUSE_MOVE
        jmp     send

; ------------------------------------------------------------------------
; Sends EV_MOUSE_DOWN or EV_MOUSE_UP when the buttons changed, else
; EV_MOUSE_AUTO while one stays down.
;
; @param X  the BUTTON_ bits held this frame
; ------------------------------------------------------------------------
button_events:
        cpx     buttons
        beq     auto_repeat
        lda     #AUTO_DELAY
        sta     auto_wait

        ; A button down now that was not before is a press; otherwise
        ; one was let go.
        lda     buttons
        eor     #$FF
        stx     buttons
        and     buttons
        beq     @release
        jsr     double_click
        lda     #EV_MOUSE_DOWN
        jmp     send
@release:
        lda     #EV_MOUSE_UP
        jmp     send

; ------------------------------------------------------------------------
; Tells a press that is a double click (Turbo Vision's meDoubleClick): in
; the cell of the last press, within DOUBLE_TIME frames of it. A third
; press soon after is a first again.
; ------------------------------------------------------------------------
double_click:
        lda     ticks
        sec
        sbc     last_down
        cmp     #DOUBLE_TIME
        bcs     @first
        lda     column
        cmp     last_column
        bne     @first
        lda     cell_row
        cmp     last_row
        bne     @first
        lda     #BUTTON_DOUBLE
        sta     double
        lda     ticks
        sec
        sbc     #DOUBLE_TIME            ; the next is no double click
        sta     last_down
        rts
@first:
        lda     ticks
        sta     last_down
        lda     column
        sta     last_column
        lda     cell_row
        sta     last_row
        rts

; ------------------------------------------------------------------------
; Sends EV_MOUSE_AUTO while a button stays down: after AUTO_DELAY frames,
; then every AUTO_RATE frames.
; ------------------------------------------------------------------------
auto_repeat:
        lda     buttons
        beq     @done
        dec     auto_wait
        bne     @done
        lda     #AUTO_RATE
        sta     auto_wait
        lda     #EV_MOUSE_AUTO
        jmp     send
@done:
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

        ; Past the right edge?
        cmp     #>WIDTH
        bcc     @done
        lda     mouse_x
        cmp     #<WIDTH
        bcc     @done
        lda     #<(WIDTH - 1)
        sta     mouse_x
        lda     #>(WIDTH - 1)
        sta     mouse_x+1
        rts

@left_edge:
        lda     #0
        sta     mouse_x
        sta     mouse_x+1
@done:
        rts

; ------------------------------------------------------------------------
; Moves mouse_y by a movement, inverted: a movement up (positive, as
; move_by hands it on) is towards row 0. Kept from 0 to HEIGHT - 1.
;
; @param A  the movement, signed
; @param X  its high byte
; ------------------------------------------------------------------------
subtract_y:
        sta     scratch
        cpx     #0                      ; the direction first: CPX sets the carry
        bne     @moving_down

        ; Up: below 0 is a borrow.
        lda     mouse_y
        sec
        sbc     scratch
        bcs     @check_bottom
        lda     #0
        beq     @store

@moving_down:
        ; Down (a negative movement subtracted): past 255 is no borrow.
        lda     mouse_y
        sec
        sbc     scratch
        bcc     @check_bottom
        lda     #HEIGHT - 1
        bne     @store

@check_bottom:
        cmp     #HEIGHT
        bcc     @store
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

        lda     mouse_x
        clc
        adc     #SPRITE_X0
        sta     VIC_SPR0_X
        lda     mouse_x+1
        adc     #0
        and     #1
        sta     scratch
        lda     VIC_SPR_XHI
        and     #%11111110
        ora     scratch
        sta     VIC_SPR_XHI
        rts

; ------------------------------------------------------------------------
; Sets column and cell_row to the cell under the pointer's tip.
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

; ------------------------------------------------------------------------
; Sends a mouse event with the pointer's cell and buttons.
;
; @param A  the event's type
; ------------------------------------------------------------------------
send:
        sta     mouse_event + EVENT_TYPE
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
