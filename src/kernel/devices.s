; The pointing devices' input (docs/plan.md, "Input, not a pointer"):
; what the KEXTs (1351, JOY) report from the interrupt, kept as
; state for the main program. The kernel draws no pointer and sends no
; mouse events; the desktop does, from this state.
;
; All devices' movements add up until input_read takes them; their
; buttons are ORed together and taken each frame (input_frame, at the
; keyboard scan's end: keyboard.s). Everything here runs in
; the interrupt, or before it starts, and uses no zero page.

        .export devices_init, input_read
        .export input_move, input_buttons, input_port1
        .import port1_lines
        .export buttons
        .import held                    ; keyboard.s's: input_frame takes it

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
input_move:
        ldx     #0
        jsr     @add                    ; across into move_x
        tya
        .assert move_y = move_x + 2, error, "input_move's inxs"
        inx                             ; down into move_y
        inx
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
input_buttons:
        ora     held
        sta     held
        rts

; ------------------------------------------------------------------------
; Gives control port 1's lines as the keyboard scan last read them (jump
; table): the 1351's buttons share them with the keyboard.
;
; @return A  the lines, 1 = active: fire is bit 4, up bit 0
; ------------------------------------------------------------------------
input_port1:
        lda     port1_lines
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
move_x          := * + 1                 ; the movement since the last call,
        ldx     #0                      ; signed, kept from -128 to 127;
move_y          := * + 1
        ldy     #0                      ; down positive
        lda     #0
        sta     move_y
        sta     move_x
        txa
buttons         := * + 1
        ldx     #0                      ; those of the last whole frame
        plp
        rts
