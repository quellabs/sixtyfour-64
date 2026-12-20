; A joystick in control port 2 as the pointer (docs/plan.md, "KERNAL
; extensions"): once part of the system (src/mouse.s), now the file JOY. Its
; fire button is the left button.
;
; A joystick cannot be detected: it has no probe and is always taken. Its
; priority is below the 1351's.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"

JOY_FAST        = 24            ; calls it is held before it speeds up

        .segment "TAG"

        EXTENSION KIND_POINTER, 1, 0, 0, 0, 0, 0, 0, 0, interrupt, 0, "JOY"

        .segment "BSS"

held:   .res 1                  ; calls it has been pushed
step:   .res 1                  ; pixels it moves the pointer a call
lines:  .res 1                  ; port 2's lines, 0 = active
round:  .res 1
across: .res 1
down:   .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; From the interrupt chain, twice a frame: moves the pointer a pixel a
; call at first, three once it has been held JOY_FAST calls; in the
; frame's round gives the fire button.
;
; @param A  the round: 0 for the frame's, 1 for the half-way one
; ------------------------------------------------------------------------
interrupt:
        sta     round

        ; Port 2 shares port A with the keyboard's rows, and row 7 is
        ; picked (with port 1's paddle lines): a key held in row 7 and
        ; one in rows 0-4 of its column read as a line of port 2, as 2
        ; and 0 make fire. Port B tells row 7's keys apart from port 1's
        ; lines; while one is held, port 2 is not read.
        jsr     pointer_port1
        ora     CIA1_PRB
        cmp     #$FF
        beq     @read
        lda     #$FF                    ; none taken as active
        bne     @lines
@read:
        lda     CIA1_PRA
@lines:
        sta     lines
        jsr     move
        lda     round
        bne     @done

        ; Fire (bit 4, 0 when pressed) is the left button.
        lda     lines
        and     #%00010000
        beq     @fire
        lda     #0
        jmp     pointer_buttons
@fire:
        lda     #BUTTON_LEFT
        jmp     pointer_buttons
@done:
        rts

; ------------------------------------------------------------------------
; Moves the pointer the way the stick is pushed.
; ------------------------------------------------------------------------
move:
        lda     lines
        and     #%00001111
        cmp     #%00001111
        bne     @pushed
        lda     #0
        sta     held
        rts

@pushed:
        ldx     #1
        lda     held
        cmp     #JOY_FAST
        bcc     @slow
        ldx     #3
        bne     @step
@slow:
        inc     held
@step:
        stx     step

        ; Bits 0 to 3, 0 when pushed: up, down, left, right.
        lda     #0
        sta     across
        sta     down
        lda     lines
        lsr
        bcs     @not_up
        jsr     minus_step
        stx     down
@not_up:
        lsr
        bcs     @not_down
        ldx     step
        stx     down
@not_down:
        lsr
        bcs     @not_left
        jsr     minus_step
        stx     across
@not_left:
        lsr
        bcs     @move
        ldx     step
        stx     across
@move:
        lda     across
        ldy     down
        jmp     pointer_move

; ------------------------------------------------------------------------
; The step, negative.
;
; @return X  -step; A kept (the lines being shifted)
; ------------------------------------------------------------------------
minus_step:
        pha
        lda     #0
        sec
        sbc     step
        tax
        pla
        rts
