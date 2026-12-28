; A joystick in control port 2 (docs/plan.md, "KERNAL extensions"): it
; reports movement, which the desktop makes the pointer's and a game its
; own. Its fire button is the left button.
;
; A joystick cannot be detected: it has no probe and is always taken. Its
; priority is below the 1351's.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"

JOY_FAST        = 24            ; calls it is held before it speeds up

        .segment "TAG"

        EXTENSION KIND_INPUT, 1, 0, 0, 0, 0, 0, 0, 0, interrupt, 0, "JOY"

        .segment "BSS"

held:   .res 1                  ; calls it has been pushed, up to JOY_FAST
step:   .res 1                  ; pixels it moves the pointer a call, less 1
lines:  .res 1                  ; port 2's lines, 0 = active, shifted out

        .segment "CODE"

; ------------------------------------------------------------------------
; From the interrupt, twice a frame: moves the pointer a pixel a
; call at first, three once it has been held JOY_FAST calls; in the
; frame's round gives the fire button.
;
; @param A  the round: 0 for the frame's, 1 for the half-way one
; ------------------------------------------------------------------------
interrupt:
        pha

        ; Port 2 shares port A with the keyboard's rows, and row 7 is
        ; picked (with port 1's paddle lines): a key held in row 7 and
        ; one in rows 0-4 of its column read as a line of port 2, as 2
        ; and 0 make fire. Port B tells row 7's keys apart from port 1's
        ; lines; while one is held, port 2 is not read.
        jsr     input_port1
        ora     CIA1_PRB
        ldx     #$FF                    ; none taken as active
        cmp     #$FF
        bne     @lines
        ldx     CIA1_PRA
@lines:
        stx     lines

        ; Pushed (bits 0 to 3, 0 when so): 1 pixel, and 3 later.
        ldy     #2
        txa
        and     #%00001111
        eor     #%00001111
        beq     @slow                   ; not pushed: held is 0 again
        lda     held
        cmp     #JOY_FAST
        bcs     @step
        adc     #1
@slow:
        ldy     #0
        sta     held
@step:
        sty     step
        jsr     axis                    ; up and down,
        tay
        jsr     axis                    ; left and right
        jsr     input_move
        pla
        bne     @done

        ; Fire (bit 4, 0 when pressed) is the left button.
        lsr     lines
        bcs     @done
        lda     #BUTTON_LEFT
        jmp     input_buttons
@done:
        rts

; ------------------------------------------------------------------------
; Takes two lines out of lines: up and down, or left and right.
;
; @return A  the movement, signed; keeps Y
; ------------------------------------------------------------------------
axis:
        lda     #0
        lsr     lines
        bcs     @second
        sbc     step                    ; C clear: 1 more
@second:
        lsr     lines
        bcs     @done
        lda     step
        adc     #1                      ; C clear
@done:
        rts
