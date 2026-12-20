; The pointing devices' input (docs/plan.md, "Input, not a pointer", step
; 10c): what the drivers (1351, JOY) report from the interrupt chain, kept
; as state for the main program to read. The kernel draws no pointer and
; sends no mouse events: the desktop does (src/desk/pointer.s), from
; this state, and a game reads it as plain input.
;
; A driver reports how far its device moved (pointer_move) and which
; buttons it holds (pointer_buttons), in each round of the interrupt;
; the movements of all devices add up until input_read takes them, and
; the buttons of all devices together count, taken each frame
; (input_frame). Everything here runs in the interrupt, or before it
; starts, and uses no zero page.

        .export devices_init, input_frame, input_read
        .export pointer_move, pointer_buttons, pointer_port1
        .import port1_lines

        .segment "BSS"

move_x:     .res 1              ; movement since input_read, signed,
move_y:     .res 1              ; kept from -128 to 127; down positive
held:       .res 1              ; BUTTON_ bits the devices hold this frame
buttons:    .res 1              ; and those of the last whole frame

        .segment "BOOT"

; ------------------------------------------------------------------------
; No movement, no buttons.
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
; Adds a device's movement since its last call (jump table).
;
; @param A  across, signed: right is positive
; @param Y  down, signed: down is positive
; ------------------------------------------------------------------------
pointer_move:
        clc
        adc     move_x
        jsr     limit
        sta     move_x
        tya
        clc
        adc     move_y
        jsr     limit
        sta     move_y
        rts

; ------------------------------------------------------------------------
; Keeps a signed sum within -128 to 127: on an overflow (V), the end it
; went past.
;
; @param A  the sum (V from the addition)
; @return A  the sum, or 127 or -128
; ------------------------------------------------------------------------
limit:
        bvc     @done
        bmi     @high                   ; a positive sum that wrapped
        lda     #$80
        rts
@high:
        lda     #$7F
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
; Takes the buttons the devices held this frame, from the interrupt's
; frame round, after the chain.
; ------------------------------------------------------------------------
input_frame:
        lda     held
        sta     buttons
        lda     #0
        sta     held
        rts

; ------------------------------------------------------------------------
; Takes the devices' movement since the last call, and the buttons held
; (jump table). From the main loop or a frame hook.
;
; @return A  across, signed: right is positive
; @return Y  down, signed: down is positive
; @return X  the BUTTON_ bits held in the last frame
; ------------------------------------------------------------------------
input_read:
        php
        sei
        lda     move_y
        tay
        lda     #0
        sta     move_y
        lda     move_x
        pha
        lda     #0
        sta     move_x
        ldx     buttons
        pla
        plp
        rts
