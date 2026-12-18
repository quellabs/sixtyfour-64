; The system's start (docs/plan.md, "Step 1" and "Built in and loaded"):
; it clears its variables, sets up the heap, loads the extensions with the
; KERNAL (the screen dark meanwhile, as the old one at $0400 holds the
; system now), sets up the screen, the character set, the event queue,
; the keyboard and the pointer, starts the extensions and the interrupts,
; names the files it could not load, and hands over to the test screen
; of the step being built (demo.s).

        .include "hw.inc"
        .include "memory.inc"

        .export system_start

        .import charset_build, keyboard_init, pointer_init, irq_init
        .import queue_init, demo_start, mem_init
        .import kxt_load_all, kxt_report, ext_start_all, irq_off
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
        jsr     screen_off
        jsr     irq_off
        jsr     kxt_load_all

        jsr     screen_init
        jsr     charset_build
        jsr     queue_init
        jsr     keyboard_init
        jsr     pointer_init
        jsr     ext_start_all
        jsr     irq_init
        jsr     screen_on
        jsr     kxt_report
        jmp     demo_start

; ------------------------------------------------------------------------
; Turns the picture off (the border colour only), or on again.
; ------------------------------------------------------------------------
screen_off:
        lda     VIC_CTRL1
        and     #%11101111
        sta     VIC_CTRL1
        rts
screen_on:
        lda     VIC_CTRL1
        ora     #%00010000
        sta     VIC_CTRL1
        rts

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
