; The 1351 mouse in control port 1 (docs/plan.md, "KERNAL extensions"),
; ported from quellabs/c64's mouse_driver; once part of the system
; (src/mouse.s), now an extension: the file 1351.
;
; The 1351 in proportional mode puts its position, modulo 64, on the SID's
; paddle lines; the difference between two readings is the movement. The
; buttons are port 1's fire (left) and up (right) lines, which the
; system's keyboard scan reads (input_port1).
;
; The system's IRQ picks port 1's paddle lines and calls the interrupt
; routine twice a frame, so a fast mouse does not seem to move backwards.
;
; It has no probe: a mouse can be plugged in later, so it is always kept.
; While the lines read NO_MOUSE (nothing there, or a joystick, whose fire
; button then still gives the left button) the pointer is left alone;
; the first reading after one is where the mouse starts from, so the
; pointer does not jump when one is plugged in.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"

        .export decode                  ; for tests/test_mouse.s

ACCELERATE      = 10            ; steps from this size on count double
NO_MOUSE        = $FF           ; the paddle lines with nothing on them

        .segment "TAG"

        EXTENSION KIND_INPUT, 1, 10, 0, start, 0, 0, 0, 0, interrupt, 0, "1351"

        .segment "BSS"

old_x:       .res 1             ; the last reading that moved the pointer
old_y:       .res 1
absent:      .res 1             ; non-zero while the lines read NO_MOUSE

        .segment "CODE"

; ------------------------------------------------------------------------
; Takes the mouse: picks port 1's paddle lines, and waits for the SID to
; read them (512 cycles). It is absent yet: the interrupt's first reading
; is where it starts from.
;
; @return C  clear
; ------------------------------------------------------------------------
start:
        ldx     #%01111111
        stx     CIA1_PRA
        stx     absent
@wait:
        dex                             ; 127 * 5 cycles
        bne     @wait
        clc
        rts

; ------------------------------------------------------------------------
; From the interrupt: moves the pointer by the readings' change, and in the
; frame's round gives the buttons.
;
; @param A  the round: 0 for the frame's, 1 for the half-way one
; ------------------------------------------------------------------------
interrupt:
        pha
        ldx     SID_POT_X
        ldy     SID_POT_Y
        txa
        and     SID_POT_Y
        cmp     #NO_MOUSE
        beq     @absent                 ; the pointer left alone
        lda     absent
        beq     @move
        stx     old_x                   ; one plugged in: it starts here
        sty     old_y
        lda     #0
@absent:
        sta     absent
        tax
        bne     @buttons
@move:
        lda     SID_POT_X
        ldy     old_x
        jsr     decode
        beq     @no_x
        stx     old_x
        ldy     #0
        jsr     input_move
@no_x:
        lda     SID_POT_Y
        ldy     old_y
        jsr     decode
        beq     @buttons
        stx     old_y

        ; The 1351 counts up as it moves away: up the screen.
        eor     #$FF
        adc     #0                      ; (C set: 1)
        tay
        lda     #0
        jsr     input_move
@buttons:
        pla
        bne     @done

        ; Fire is the left button, up the right one.
        jsr     input_port1
        lsr                             ; C: up
        and     #%00010000 >> 1
        beq     @right
        lda     #BUTTON_LEFT
@right:
        bcc     @give
        ora     #BUTTON_RIGHT
@give:
        jmp     input_buttons
@done:
        rts

; ------------------------------------------------------------------------
; Turns one paddle reading into a movement, as quellabs/c64 did: the
; difference modulo 128, the lowest bit dropped as noise, a step of -1
; ignored as jitter, and steps of ACCELERATE or more doubled.
;
; @param A  the new reading
; @param Y  the old reading
; @return A  the movement, signed; X the new reading; C set; Z set when
;            there is none
; ------------------------------------------------------------------------
decode:
        tax
        sty     @old + 1
        sec
@old:
        sbc     #$FF                    ; the old reading, written above
        and     #%01111111
        cmp     #%01000000
        bcs     @negative
        lsr     a
        cmp     #ACCELERATE
        bcc     @done
        asl     a
        bcc     @done                   ; always

@negative:
        ora     #%10000000
        cmp     #$FF
        beq     @none
        sec
        ror     a
        cmp     #256 - ACCELERATE + 1   ; -9 and up stay as they are
        bcs     @done
        asl     a
        .byte   $2C                     ; BIT: skips the next
@none:
        lda     #0
@done:
        cmp     #0
        rts
