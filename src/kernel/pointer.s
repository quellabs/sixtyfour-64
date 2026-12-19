; The pointer (docs/plan.md, "KERNAL extensions"): its sprite, its place
; and its buttons, and the mouse events they make. The devices that move
; it are extensions (1351, JOY): from the interrupt chain each
; frame they call pointer_move with how far it moved and pointer_buttons
; with the buttons they hold. Then the IRQ calls pointer_update, which
; moves the sprite, sends EV_MOUSE_MOVE when the pointer comes into
; another cell, and EV_MOUSE_DOWN, EV_MOUSE_UP and EV_MOUSE_AUTO (as Turbo
; Vision's evMouseAuto) when the buttons of all devices together change
; or stay down.
;
; Everything here runs in the IRQ, or before it starts, and uses no zero
; page: extensions call it from their interrupt routines.

        .include "hw.inc"
        .include "event.inc"

        .export pointer_init, pointer_update
        .export pointer_move, pointer_buttons, pointer_port1
        .export add_x, subtract_y, mouse_x, mouse_y     ; for the tests

        .import queue_put, irq_event, port1_lines
        .importzp ticks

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
held:        .res 1             ; BUTTON_ bits the devices hold this frame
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

        .segment "CODE"

; ------------------------------------------------------------------------
; Puts the pointer in the middle of the screen and turns its sprite on.
; ------------------------------------------------------------------------
pointer_init:
        ldx     #63 - 1
@shape:
        lda     pointer_shape,x
        sta     POINTER_SPRITE,x
        dex
        bpl     @shape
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
        jmp     find_cell

        .segment "HICODE"

; ------------------------------------------------------------------------
; Moves the pointer (jump table): a device's movement since its last call.
;
; @param A  across, signed: right is positive
; @param Y  down, signed: down is positive
; Keeps nothing but the pointer's place; uses no zero page.
; ------------------------------------------------------------------------
pointer_move:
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
; Adds a device's buttons for this frame (jump table): those of all
; devices together count.
;
; @param A  the BUTTON_ bits it holds
; ------------------------------------------------------------------------
pointer_buttons:
        ora     held
        sta     held
        rts

; ------------------------------------------------------------------------
; Gives control port 1's lines as the keyboard scan last read them (jump
; table): the 1351's buttons share them with the keyboard.
;
; @return A  the lines, 1 = active: fire is bit 4, up bit 0
; ------------------------------------------------------------------------
pointer_port1:
        lda     port1_lines
        rts

; ------------------------------------------------------------------------
; After the devices had their say: moves the sprite and sends the events.
;
; @param A  0 for the frame's round (buttons too), else the half-way one
; ------------------------------------------------------------------------
pointer_update:
        pha
        jsr     place_sprite
        jsr     cell_event
        pla
        bne     @done
        ldx     held
        lda     #0
        sta     held
        jmp     button_events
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
; Moves mouse_y by a movement, inverted: the 1351 counts up as the mouse
; moves away, and the screen's rows count down. Kept from 0 to HEIGHT - 1.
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
        sta     irq_event + EVENT_TYPE
        lda     column
        sta     irq_event + EVENT_COLUMN
        lda     cell_row
        sta     irq_event + EVENT_ROW
        lda     buttons
        ora     double
        sta     irq_event + EVENT_BUTTONS
        lda     #0
        sta     double
        jmp     queue_put
