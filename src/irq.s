; The interrupts (docs/plan.md, "Memory" and "Step 1"). With the KERNAL
; banked out, the 6510 takes its vectors from the RAM at $FFFA, which are
; the system's own.
;
; The IRQ comes from the VIC-II's raster, twice a frame: below the text
; area for the whole round (the extensions' interrupt chain, the
; keyboard, the pointer and its buttons), and half a frame later for the
; chain and the pointer alone. The 1351 gives its position modulo 64, so
; a mouse moved more than 31 steps between two readings seems to move the
; other way; calling the chain twice a frame halves the steps.
;
; The NMI (the RESTORE key, CIA 2) does nothing yet: RUN/STOP+RESTORE
; comes with applications (step 7).

        .include "hw.inc"

        .export irq_init, irq_off
        .importzp ticks

        .import ext_interrupt, pointer_update, keyboard_scan

FRAME_LINE = 251                ; the first line below the text area
MOUSE_LINE = 95                 ; half a PAL frame (312 lines) later

        .segment "BSS"

phase:  .res 1                  ; 0 at FRAME_LINE, 1 at MOUSE_LINE

        .segment "CODE"

; ------------------------------------------------------------------------
; Turns every source of interrupts off: the CIAs' (the KERNAL's 60 Hz
; timer among them) and the VIC-II's. The KERNAL's serial routines turn
; interrupts on (CLI) while the extensions load, so there must be none to
; take. Its serial timing reads the CIA's flags, which are set all the same.
; ------------------------------------------------------------------------
irq_off:
        sei
        lda     #%01111111
        sta     CIA1_ICR
        sta     CIA2_ICR
        lda     CIA1_ICR                ; reading clears what was pending
        lda     CIA2_ICR
        lda     #0
        sta     VIC_IRQ_ENABLE
        lda     #%00001111
        sta     VIC_IRQ                 ; and the VIC-II's
        rts

; ------------------------------------------------------------------------
; Turns the raster interrupt on, the others off.
; ------------------------------------------------------------------------
irq_init:
        jsr     irq_off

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
; The IRQ. At FRAME_LINE: the interrupt chain first, while port 1's
; paddle lines are still picked for the 1351, then the keyboard, then the
; pointer. At MOUSE_LINE: the chain and the pointer alone. Each sets the
; line of the other. The chain and the pointer get the round in A: 0 for
; the frame's, 1 for the half-way one.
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
        lda     #1
        jsr     ext_interrupt
        lda     #1
        jsr     pointer_update
        jmp     @done

@frame:
        lda     #1
        sta     phase
        lda     #MOUSE_LINE
        sta     VIC_RASTER
        lda     #0
        jsr     ext_interrupt
        jsr     keyboard_scan
        lda     #0
        jsr     pointer_update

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
