; The interrupts (docs/plan.md, "Memory" and "Step 1"). With the KERNAL
; banked out, the 6510 takes its vectors from the RAM at $FFFA, which are
; the system's own.
;
; The IRQ comes from the VIC-II's raster, twice a frame: below the text
; area for the whole round (mouse, keyboard, buttons), and half a frame
; later for the mouse alone. The 1351 gives its position modulo 64, so a
; mouse moved more than 31 steps between two readings seems to move the
; other way; reading twice a frame halves the steps (src/mouse.s).
;
; The NMI (the RESTORE key, CIA 2) does nothing yet: RUN/STOP+RESTORE
; comes with applications (step 7).

        .include "hw.inc"

        .export irq_init, ticks

        .import mouse_move, mouse_buttons, keyboard_scan

FRAME_LINE = 251                ; the first line below the text area
MOUSE_LINE = 95                 ; half a PAL frame (312 lines) later

        .segment "BSS"

ticks:  .res 2                  ; frames since start
phase:  .res 1                  ; 0 at FRAME_LINE, 1 at MOUSE_LINE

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

        lda     #FRAME_LINE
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
        sta     phase
        cli
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; The IRQ. At FRAME_LINE: the mouse's paddle lines first, while port 1 is
; still picked, then the keyboard, then the mouse buttons the scan read.
; At MOUSE_LINE: the mouse alone. Each sets the line of the other.
; ------------------------------------------------------------------------
irq:
        pha
        txa
        pha
        tya
        pha

        lda     #%00000001
        sta     VIC_IRQ                 ; acknowledge the raster interrupt

        lda     phase
        beq     @frame

        ; Half way: the mouse only.
        lda     #0
        sta     phase
        lda     #FRAME_LINE
        sta     VIC_RASTER
        jsr     mouse_move
        jmp     @done

@frame:
        lda     #1
        sta     phase
        lda     #MOUSE_LINE
        sta     VIC_RASTER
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
