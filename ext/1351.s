; The 1351 mouse in control port 1 (docs/plan.md, "KERNAL extensions"),
; ported from quellabs/c64's mouse_driver; once part of the system
; (src/mouse.s), now an extension: the file 1351.
;
; The 1351 in proportional mode puts its position, modulo 64, on the SID's
; paddle lines; the difference between two readings is the movement. The
; buttons are port 1's fire (left) and up (right) lines, which the
; system's keyboard scan reads (pointer_port1).
;
; The system's IRQ picks port 1's paddle lines and calls the interrupt
; routine twice a frame, so a fast mouse does not seem to move backwards.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"

        .export decode                  ; for tests/test_mouse.s

ACCELERATE      = 10            ; steps from this size on count double
NO_MOUSE        = $FF           ; the paddle lines with nothing on them

        .segment "TAG"

        EXTENSION KIND_POINTER, 1, 10, start, 0, 0, probe, 0, 0, interrupt, 0, "1351"

        .segment "BSS"

old_x:       .res 1             ; the last reading that moved the pointer
old_y:       .res 1
new_reading: .res 1             ; decode's
round:       .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Is a 1351 there? Its paddle lines read something; with nothing on them,
; or a joystick, they read NO_MOUSE.
;
; @return C  clear when it is there
; ------------------------------------------------------------------------
probe:
        jsr     read_pots
        lda     old_x
        and     old_y
        cmp     #NO_MOUSE
        beq     @none
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Takes the mouse: its readings now are where it starts from.
;
; @return C  clear
; ------------------------------------------------------------------------
start:
        jsr     read_pots
        clc
        rts

; ------------------------------------------------------------------------
; Picks port 1's paddle lines, waits for the SID to read them (512
; cycles), and keeps the readings in old_x and old_y.
; ------------------------------------------------------------------------
read_pots:
        lda     #%01111111
        sta     CIA1_PRA
        ldx     #0
@wait:
        dex
        bne     @wait                   ; 256 * 5 cycles
        lda     SID_POT_X
        sta     old_x
        lda     SID_POT_Y
        sta     old_y
        rts

; ------------------------------------------------------------------------
; From the interrupt chain: moves the pointer by the readings' change,
; and in the frame's round gives the buttons.
;
; @param A  the round: 0 for the frame's, 1 for the half-way one
; ------------------------------------------------------------------------
interrupt:
        sta     round
        lda     SID_POT_X
        ldy     old_x
        jsr     decode
        beq     @no_x
        sty     old_x
        ldy     #0
        jsr     pointer_move
@no_x:
        lda     SID_POT_Y
        ldy     old_y
        jsr     decode
        beq     @no_y
        sty     old_y

        ; The 1351 counts up as it moves away: up the screen.
        eor     #$FF
        clc
        adc     #1
        tay
        lda     #0
        jsr     pointer_move
@no_y:
        lda     round
        bne     @done
        jmp     buttons
@done:
        rts

; ------------------------------------------------------------------------
; Gives the buttons: fire is the left one, up the right one.
; ------------------------------------------------------------------------
buttons:
        jsr     pointer_port1
        tay
        ldx     #0
        and     #%00010000
        beq     @right
        ldx     #BUTTON_LEFT
@right:
        tya
        and     #%00000001
        beq     @give
        txa
        ora     #BUTTON_RIGHT
        tax
@give:
        txa
        jmp     pointer_buttons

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
        sta     new_reading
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
        ldy     new_reading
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
        ldy     new_reading
        cmp     #0
        rts

@none:
        lda     #0
        rts

