; The kernel's start (docs/plan.md, "Step 1", "Built in and loaded" and
; "The kernel on its own"): it clears its variables, sets up the heap,
; loads the extensions and the build's main program (mainprog.s: the
; desktop, or a game) through the boot loader, sets up the screen, the
; character set, the event queue, the keyboard and the pointer, starts
; the extensions and the interrupts, and runs the main program.
;
; It is always started by the boot loader (docs/plan.md, "The boot
; loader"), which loads the extensions with it: its splash screen stays
; while they load, and the heap stays below the loader until then. The
; system drive is the loader's (SYSTEM_DRIVE). Loaded on its own (LOAD
; "SYSTEM" and RUN), it says so and stops.

        .include "hw.inc"
        .include "memory.inc"
        .include "boot.inc"
        .include "tag.inc"

        .export system_start, screen_reset

        .import charset_build, keyboard_init, pointer_init, irq_init
        .import queue_init, mem_init, error_halt, reset
        .import kxt_load_all, kxt_finish, ext_start_all, irq_off
        .import kxt_identify, main_load, main_run
        .import mem_grow
        .importzp r0, r1, r2
        .import __BSS_RUN__, __BSS_SIZE__, __HIBSS_RUN__, __HIBSS_SIZE__

; The heap starts at the page after the kernel's first part.
HEAP_START      = (__BSS_RUN__ + __BSS_SIZE__ + $FF) & $FF00

        .segment "BSS"


        .segment "RODATA"

no_loader:  .byte "SYSTEM is started by the boot", 13
            .byte "loader: load SIXTYFOUR/64 and RUN it.", 0

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the system: called by the copier with BASIC and the KERNAL
; banked out and interrupts off. Never returns.
; ------------------------------------------------------------------------
system_start:
        ldx     #$FF
        txs
        cld
        jsr     clear_bss
        jsr     boot_check
        bcs     @no_loader
        jsr     find_drive
        jsr     heap_init
        jsr     irq_off
        jsr     kxt_load_all
        jsr     main_load
        jsr     kxt_identify
        jsr     boot_end

        jsr     screen_off
        jsr     screen_init
        jsr     charset_build
        jsr     queue_init
        jsr     keyboard_init
        jsr     pointer_init
        jsr     ext_start_all
        jsr     irq_init
        jsr     screen_on
        jmp     main_run

        ; Loaded without the boot loader: no extensions, no drive.
@no_loader:
        jsr     screen_init
        jsr     charset_build
        jsr     screen_on
        lda     #<no_loader
        ldx     #>no_loader
        jmp     error_halt

        .segment "HICODE"

; ------------------------------------------------------------------------
; Keeps the system drive in SYSTEM_DRIVE: the boot loader's, as its table
; says where it keeps it. The loader made it a drive (8 when the KERNAL
; had none), so it is taken as it is.
; ------------------------------------------------------------------------
find_drive:
        lda     BOOT_DEVICE
        sta     r0
        lda     BOOT_DEVICE + 1
        sta     r0 + 1
        ldy     #0
        lda     (r0),y
        sta     SYSTEM_DRIVE
        rts

; ------------------------------------------------------------------------
; Tells whether the boot loader started the system: its table is there.
;
; @return C  set when it is not
; ------------------------------------------------------------------------
boot_check:
        lda     BOOT_MAGIC
        cmp     #'6'
        bne     @not
        lda     BOOT_MAGIC + 1
        cmp     #'4'
        bne     @not
        lda     BOOT_NAME
        cmp     #$4C                    ; JMP
        bne     @not
        clc
        rts
@not:
        sec
        rts

; ------------------------------------------------------------------------
; Makes the memory from the kernel's first part to $BFFF the heap of the
; one allocator: only up to the boot loader's table until boot_end.
; ------------------------------------------------------------------------
heap_init:
        lda     #<HEAP_START
        sta     r0
        lda     #>HEAP_START
        sta     r0+1
        lda     #<BOOT_TABLE
        sta     r1
        lda     #>BOOT_TABLE
        sta     r1+1
        jmp     mem_init

; ------------------------------------------------------------------------
; Ends the boot loader's part: the bar full, its table gone (so a system
; started later on its own does not take it for there), and its memory
; the heap's.
; ------------------------------------------------------------------------
boot_end:
        jsr     kxt_finish
        lda     #0
        sta     BOOT_MAGIC
        lda     #<BOOT_END
        sta     r1
        lda     #>BOOT_END
        sta     r1+1
        jmp     mem_grow

        .segment "CODE"

; ------------------------------------------------------------------------
; Sets the screen up again for the next main program (mainprog.s), as at
; start: bank 3, the theme's colours, the character set; and an empty
; event queue.
; ------------------------------------------------------------------------
screen_reset:
        jsr     screen_off
        jsr     screen_init
        jsr     charset_build
        php
        sei
        jsr     queue_init
        plp
        jmp     screen_on

; ------------------------------------------------------------------------
; Turns the picture off (the border colour only), or on again.
;
; Bit 7 is cleared in both: written, it is bit 8 of the raster line the
; IRQ comes at (irq.s's lines are all below 256); read, it is bit 8 of
; the line the beam is on. Written back as read below line 256, the IRQ
; would wait for a line past the screen's last, and never come.
; ------------------------------------------------------------------------
screen_off:
        lda     VIC_CTRL1
        and     #%01101111
        sta     VIC_CTRL1
        rts
screen_on:
        lda     VIC_CTRL1
        and     #%01111111
        ora     #%00010000
        sta     VIC_CTRL1
        rts

; ------------------------------------------------------------------------
; Clears the kernel's variables: those in the first part, and those at
; $C440 (HIBSS).
; ------------------------------------------------------------------------
clear_bss:
        lda     #<__BSS_RUN__
        sta     r0
        lda     #>__BSS_RUN__
        sta     r0+1
        lda     #<__BSS_SIZE__
        ldx     #>__BSS_SIZE__
        jsr     clear_area
        lda     #<__HIBSS_RUN__
        sta     r0
        lda     #>__HIBSS_RUN__
        sta     r0+1
        lda     #<__HIBSS_SIZE__
        ldx     #>__HIBSS_SIZE__
        ; fall through

; ------------------------------------------------------------------------
; Clears memory.
;
; @param r0  where it starts
; @param A   how many bytes, low byte (X high byte)
; ------------------------------------------------------------------------
clear_area:
        sta     r1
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
        cpy     r1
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
