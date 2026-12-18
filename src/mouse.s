; The 1351 mouse in control port 1 (docs/plan.md, "An earlier attempt"),
; ported from quellabs/c64's mouse_driver. Linked into the system until
; extensions are files (step 7), then 1351.KXT.
;
; The 1351 in proportional mode puts its position, modulo 64, on the SID's
; paddle lines; the difference between two readings is the movement. The
; buttons are port 1's fire (left) and up (right) lines, read by the
; keyboard scan (keyboard.s, port1_lines).
;
; Each frame: mouse_move before the keyboard scan, while port 1's paddle
; lines are still picked; mouse_buttons after it.
;
; A joystick in control port 2 moves the same pointer, and its fire button
; is the left button (docs/plan.md, "Step 3"). A button held down sends
; EV_MOUSE_AUTO again and again, as Turbo Vision's evMouseAuto.

        .include "hw.inc"
        .include "event.inc"

        .export mouse_init, mouse_move, mouse_buttons
        .export decode, add_x, subtract_y, mouse_x, mouse_y   ; for the tests

        .import queue_put, irq_event, port1_lines

WIDTH           = 320           ; the pointer's range, in pixels
HEIGHT          = 200
SPRITE_X0       = 24            ; the screen's top left in sprite coordinates
SPRITE_Y0       = 50
ACCELERATE      = 10            ; steps from this size on count double
AUTO_DELAY      = 20            ; frames before a held button repeats
AUTO_RATE       = 3             ; frames between repeats
JOY_FAST        = 24            ; calls a joystick is held before it speeds up

        .segment "BSS"

mouse_x:     .res 2             ; 0 to WIDTH - 1
mouse_y:     .res 1             ; 0 to HEIGHT - 1
old_pot_x:   .res 1             ; the last reading that moved the pointer
old_pot_y:   .res 1
new_pot:     .res 1             ; scratch for decode
column:      .res 1             ; the cell the pointer is in
cell_row:    .res 1
buttons:     .res 1             ; BUTTON_ bits held
auto_wait:   .res 1             ; frames until the next EV_MOUSE_AUTO
joy_held:    .res 1             ; calls the joystick has been pushed
joy_step:    .res 1             ; pixels it moves the pointer a call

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
mouse_init:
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
        lda     SID_POT_X
        sta     old_pot_x
        lda     SID_POT_Y
        sta     old_pot_y

        lda     #COLOR_WHITE
        sta     VIC_SPR0_COLOR
        lda     #%00000001
        sta     VIC_SPR_ENABLE
        jsr     place_sprite
        jmp     find_cell

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads the paddle lines, moves the pointer, and sends EV_MOUSE_MOVE when
; it comes into another cell.
; ------------------------------------------------------------------------
mouse_move:
        lda     SID_POT_X
        ldy     old_pot_x
        jsr     decode
        beq     @no_x
        sty     old_pot_x
        jsr     add_x
@no_x:
        lda     SID_POT_Y
        ldy     old_pot_y
        jsr     decode
        beq     @no_y
        sty     old_pot_y
        jsr     subtract_y
@no_y:
        jsr     joystick
        jsr     place_sprite

        ; A move to another cell is an event; one within a cell is not.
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
; Sends EV_MOUSE_DOWN or EV_MOUSE_UP when the buttons change.
; ------------------------------------------------------------------------
mouse_buttons:
        ; Fire is the left button, up the right one (port 1's bits 4 and 0);
        ; port 2's fire is the left button too (0 when pressed).
        lda     #0
        tax
        lda     port1_lines
        and     #%00010000
        bne     @left
        lda     CIA1_PRA
        and     #%00010000
        bne     @right
@left:
        ldx     #BUTTON_LEFT
@right:
        lda     port1_lines
        and     #%00000001
        beq     @compare
        txa
        ora     #BUTTON_RIGHT
        tax
@compare:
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
        lda     #EV_MOUSE_DOWN
        jmp     send
@release:
        lda     #EV_MOUSE_UP
        jmp     send
@done:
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
; Moves the pointer with a joystick in port 2: a pixel a call at first,
; three once it has been held JOY_FAST calls.
; ------------------------------------------------------------------------
joystick:
        lda     CIA1_PRA
        and     #%00001111
        cmp     #%00001111
        bne     @pushed
        lda     #0
        sta     joy_held
        rts

@pushed:
        pha
        ldx     #1
        lda     joy_held
        cmp     #JOY_FAST
        bcc     @slow
        ldx     #3
        bne     @step
@slow:
        inc     joy_held
@step:
        stx     joy_step

        ; Bits 0 to 3, 0 when pushed: up, down, left, right.
        pla
        pha
        and     #%00000001
        bne     @not_up
        lda     joy_step
        ldx     #0
        jsr     subtract_y
@not_up:
        pla
        pha
        and     #%00000010
        bne     @not_down
        lda     #0
        sec
        sbc     joy_step
        ldx     #$FF
        jsr     subtract_y
@not_down:
        pla
        pha
        and     #%00000100
        bne     @not_left
        lda     #0
        sec
        sbc     joy_step
        ldx     #$FF
        jsr     add_x
@not_left:
        pla
        and     #%00001000
        bne     @done
        lda     joy_step
        ldx     #0
        jsr     add_x
@done:
        rts

; ------------------------------------------------------------------------
; Turns one paddle reading into a movement, as quellabs/c64 did: the
; difference modulo 128, the lowest bit dropped as noise, a step of -1
; ignored as jitter, and steps of ACCELERATE or more doubled.
;
; @param A  the new reading
; @param Y  the old reading
; @return A  the movement, signed; X its high byte ($00 or $FF);
;            Y the new reading; Z set when there is none
; ------------------------------------------------------------------------
decode:
        sta     new_pot
        sty     @old + 1
        sec
@old:
        sbc     #$FF                    ; the old reading, written above
        and     #%01111111
        cmp     #%01000000
        bcs     @negative

        lsr     a
        beq     @none
        cmp     #ACCELERATE
        bcc     @positive
        asl     a
@positive:
        ldx     #$00
        ldy     new_pot
        cmp     #0
        rts

@negative:
        ora     #%10000000
        cmp     #$FF
        beq     @none
        sec
        ror     a
        cmp     #256 - ACCELERATE + 1    ; -9 and up stay as they are
        bcs     @negative_done
        asl     a
@negative_done:
        ldx     #$FF
        ldy     new_pot
        cmp     #0
        rts

@none:
        lda     #0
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
        sta     new_pot
        cpx     #0                      ; the direction first: CPX sets the carry
        bne     @moving_down

        ; Up: below 0 is a borrow.
        lda     mouse_y
        sec
        sbc     new_pot
        bcs     @check_bottom
        lda     #0
        beq     @store

@moving_down:
        ; Down (a negative movement subtracted): past 255 is no borrow.
        lda     mouse_y
        sec
        sbc     new_pot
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
        sta     new_pot
        lda     VIC_SPR_XHI
        and     #%11111110
        ora     new_pot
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
        sta     irq_event + EVENT_BUTTONS
        jmp     queue_put
