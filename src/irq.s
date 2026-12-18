; The interrupts (docs/plan.md, "Memory" and "Step 1"). With the KERNAL
; banked out, the 6510 takes its vectors from the RAM at $FFFA, which are
; the system's own.
;
; The IRQ comes from the VIC-II's raster, once a frame, below the text
; area. The NMI (the RESTORE key, CIA 2) does nothing yet: RUN/STOP+
; RESTORE comes with applications (step 7).

        .include "hw.inc"

        .export irq_init, ticks

        .import mouse_move, mouse_buttons, keyboard_scan

IRQ_LINE = 251                  ; the first line below the text area

        .segment "BSS"

ticks:  .res 2                  ; frames since start

        .segment "CODE"

; ------------------------------------------------------------------------
; Turns the CIAs' interrupts off and the raster interrupt on.
; ------------------------------------------------------------------------
irq_init:
        sei
        lda     #%01111111
        sta     CIA1_ICR
        sta     CIA2_ICR
        lda     CIA1_ICR                ; reading clears what was pending
        lda     CIA2_ICR

        lda     #IRQ_LINE
        sta     VIC_RASTER
        lda     VIC_CTRL1
        and     #%01111111              ; bit 8 of the line
        sta     VIC_CTRL1
        lda     #%00000001
        sta     VIC_IRQ_ENABLE
        sta     VIC_IRQ

        lda     #0
        sta     ticks
        sta     ticks+1
        cli
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; The IRQ: the mouse's paddle lines first, while port 1 is still picked,
; then the keyboard, then the mouse buttons the scan read.
; ------------------------------------------------------------------------
irq:
        pha
        txa
        pha
        tya
        pha

        lda     #%00000001
        sta     VIC_IRQ                 ; acknowledge the raster interrupt

        jsr     mouse_move
        jsr     keyboard_scan
        jsr     mouse_buttons

        inc     ticks
        bne     @done
        inc     ticks+1
@done:
        pla
        tay
        pla
        tax
        pla
        rti

; ------------------------------------------------------------------------
; The NMI: ignored for now.
; ------------------------------------------------------------------------
nmi:
        rti

; ------------------------------------------------------------------------
; Reset: the reset line banks the ROMs back in by itself, so this only
; runs on a jump through $FFFC. It banks them in and starts the C64 again.
; ------------------------------------------------------------------------
reset:
        sei
        lda     #$37
        sta     CPU_PORT
        jmp     ($FFFC)                 ; now the KERNAL ROM's vector

        .segment "VECTORS"
        .word   nmi
        .word   reset
        .word   irq
