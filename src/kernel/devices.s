; The pointing devices' input (docs/plan.md, "Input, not a pointer"):
; what the KEXTs (1351, JOY) report from the interrupt chain, kept as
; state for the main program. The kernel draws no pointer and sends no
; mouse events; the desktop does, from this state.
;
; All devices' movements add up until input_read takes them; their
; buttons are ORed together and taken each frame. Everything here runs in
; the interrupt, or before it starts, and uses no zero page.

        .export devices_init, input_frame, input_read
        .export pointer_move, pointer_buttons, pointer_port1
        .importzp port1_lines

        .segment "KERNELZP2": zeropage

move_x:     .res 1              ; movement since input_read, signed,
move_y:     .res 1              ; kept from -128 to 127; down positive
                                ; (pointer_move takes move_y as move_x + 1)
held:       .res 1              ; BUTTON_ bits the devices hold this frame
buttons:    .res 1              ; and those of the last whole frame

        .segment "BOOT"

; ------------------------------------------------------------------------
; Forgets movement and buttons.
; ------------------------------------------------------------------------
devices_init:
        lda     #0
        sta     move_x
        sta     move_y
        sta     held
        sta     buttons
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Adds a device's movement since its last call (jump table), each sum
; kept from -128 to 127. Changes X.
;
; @param A  across, signed: right is positive
; @param Y  down, signed: down is positive
; ------------------------------------------------------------------------
pointer_move:
        ldx     #0
        jsr     @add                    ; across into move_x
        tya
        inx                             ; down into move_y
@add:
        clc
        adc     move_x,x
        bvc     @store

        ; Too far: two positives give C clear (127), two negatives C set
        ; (-128).
        lda     #$7F
        adc     #0
@store:
        sta     move_x,x
        rts

; ------------------------------------------------------------------------
; Adds a device's buttons for this frame (jump table).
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
; Takes this frame's buttons, from the interrupt after the chain.
; ------------------------------------------------------------------------
input_frame:
        lda     held
        sta     buttons
        lda     #0
        sta     held
        rts

; ------------------------------------------------------------------------
; Takes the movement since the last call and the buttons held (jump
; table).
;
; @return A  across, signed: right is positive
; @return Y  down, signed: down is positive
; @return X  the BUTTON_ bits held in the last frame
; ------------------------------------------------------------------------
input_read:
        php
        sei
        ldy     move_y
        ldx     move_x
        lda     #0
        sta     move_y
        sta     move_x
        txa
        ldx     buttons
        plp
        rts
