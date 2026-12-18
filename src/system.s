; The system's start (docs/plan.md, "Step 1"): it clears its variables,
; sets up the heap, the screen, the character set, the event queue, the keyboard,
; the mouse and the interrupts, and hands over to the test screen of the
; step being built (demo.s).

        .include "hw.inc"
        .include "memory.inc"

        .export system_start

        .import charset_build, keyboard_init, mouse_init, irq_init
        .import queue_init, demo_start, mem_init
        .importzp r0, r1
        .import __BSS_RUN__, __BSS_SIZE__

        .segment "CODE"

; ------------------------------------------------------------------------
; Makes $4E00 to $BFFF the heap of the one allocator.
; ------------------------------------------------------------------------
heap_init:
        lda     #<HEAP_START
        sta     r0
        lda     #>HEAP_START
        sta     r0+1
        lda     #<HEAP_END
        sta     r1
        lda     #>HEAP_END
        sta     r1+1
        jmp     mem_init

; ------------------------------------------------------------------------
; Starts the system: called by the copier with BASIC and the KERNAL
; banked out and interrupts off. Never returns.
; ------------------------------------------------------------------------
system_start:
        ldx     #$FF
        txs
        cld
        jsr     clear_bss
        jsr     heap_init
        jsr     screen_init
        jsr     charset_build

        jsr     queue_init
        jsr     keyboard_init
        jsr     mouse_init
        jsr     irq_init
        jmp     demo_start

; ------------------------------------------------------------------------
; Clears the system's variables.
; ------------------------------------------------------------------------
clear_bss:
        lda     #<__BSS_RUN__
        sta     r0
        lda     #>__BSS_RUN__
        sta     r0+1
        ldx     #>__BSS_SIZE__
        ldy     #0
        tya
@page:
        cpx     #0
        beq     @tail
@byte:
        sta     (r0),y
        iny
        bne     @byte
        inc     r0+1
        dex
        jmp     @page
@tail:
        cpy     #<__BSS_SIZE__
        beq     @done
        sta     (r0),y
        iny
        bne     @tail
@done:
        rts

; ------------------------------------------------------------------------
; Points the VIC-II at bank 3 (screen $C000, characters $C800) and sets
; the theme's colours: blue paper, light blue border (docs/plan.md,
; "Colours").
; ------------------------------------------------------------------------
screen_init:
        lda     CIA2_DDRA
        ora     #%00000011
        sta     CIA2_DDRA
        lda     CIA2_PRA
        and     #%11111100              ; bank 3 is %00
        sta     CIA2_PRA

        ; Screen at offset 0 of the bank, characters at offset $0800.
        lda     #%00000010
        sta     VIC_MEMPTR

        lda     #COLOR_LIGHTBLUE
        sta     VIC_BORDER
        lda     #COLOR_BLUE
        sta     VIC_PAPER
        rts
