; The kernel's start (docs/plan.md, "Step 1", "Built in and loaded" and
; "The kernel on its own"): it clears its variables, sets up the heap,
; loads the extensions and the build's main program (mainprog.s: the
; desktop, or a game) through the boot loader, sets up the screen, the
; character set, the keyboard and the pointing devices' state, starts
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

        .import video_text, keyboard_init, devices_init, irq_init
        .import mem_init, error_halt, reset, video_kernel
        .import kxt_load_all, kxt_finish, ext_start_all, irq_off, irq_boot
        .import kxt_identify, main_load, main_run
        .import mem_grow
        .importzp r0, r1, r2
        .import __BSS_RUN__, __BSS_SIZE__, __HIBSS_RUN__, __HIBSS_SIZE__
        .import __JUMPTAB_RUN__, __JUMPTAB_SIZE__, __BOOT_RUN__

; The heap starts after the jump table and the main program's room; the
; kernel's code and data are at $E000, its variables at $C440.
HEAP_START      = (__JUMPTAB_RUN__ + __JUMPTAB_SIZE__ + $FF) & $FF00
        .assert __BSS_RUN__ = __HIBSS_RUN__ + __HIBSS_SIZE__, error, "BSS must follow HIBSS"

        .segment "BSS"


        .segment "BOOT"                 ; up to boot_done

no_loader:  .byte "SYSTEM is started by the boot", 13
            .byte "loader: load SIXTYFOUR/64 and RUN it.", 0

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
        jsr     irq_boot                ; the splash goes on moving
        jsr     kxt_load_all
        jsr     main_load
        jsr     kxt_identify
        jsr     boot_end

        jsr     screen_off
        jsr     screen_init
        jsr     video_text
        jsr     keyboard_init
        jsr     devices_init
        jsr     ext_start_all
        jsr     irq_init
        jsr     screen_on
        jmp     boot_done

        ; Loaded without the boot loader: no extensions, no drive.
@no_loader:
        jsr     screen_init
        jsr     video_text
        jsr     screen_on
        lda     #<no_loader
        ldx     #>no_loader
        jmp     error_halt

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
        lda     BOOT_FRAME
        cmp     #$4C
        bne     @not
        clc
        rts
@not:
        sec
        rts

; ------------------------------------------------------------------------
; Makes the memory from the kernel's first part to $BFFF the heap of the
; one allocator: until boot_done only up to BOOT, or BOOT_LOW if lower.
; ------------------------------------------------------------------------
heap_init:
        lda     #<HEAP_START
        sta     r0
        lda     #>HEAP_START
        sta     r0+1
        lda     #<__BOOT_RUN__
        sta     r1
        lda     #>__BOOT_RUN__
        sta     r1+1
        lda     BOOT_LOW
        cmp     r1
        lda     BOOT_LOW + 1
        sbc     r1+1
        bcs     @init
        lda     BOOT_LOW
        sta     r1
        lda     BOOT_LOW + 1
        sta     r1+1
@init:
        jmp     mem_init

; ------------------------------------------------------------------------
; Ends the boot loader's part: the bar full, its interrupt off, its table
; gone (so a system started later on its own does not take it for
; there). Its memory becomes the heap's in boot_done.
; ------------------------------------------------------------------------
boot_end:
        jsr     kxt_finish
        jsr     irq_off
        lda     #0
        sta     BOOT_MAGIC
        rts

; ------------------------------------------------------------------------
; Clears the kernel's variables, all at $C440: HIBSS, then BSS.
; ------------------------------------------------------------------------
clear_bss:
        lda     #<__HIBSS_RUN__
        sta     r0
        lda     #>__HIBSS_RUN__
        sta     r0+1
        lda     #<(__HIBSS_SIZE__ + __BSS_SIZE__)
        ldx     #>(__HIBSS_SIZE__ + __BSS_SIZE__)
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

        .segment "HICODE"

; ------------------------------------------------------------------------
; Ends the start: BOOT and the boot loader's memory become the heap's,
; and the main program runs.
; ------------------------------------------------------------------------
boot_done:
        lda     #<BOOT_END
        sta     r1
        lda     #>BOOT_END
        sta     r1+1
        jsr     mem_grow
        jmp     main_run

; ------------------------------------------------------------------------
; Sets the screen up again for the next main program (mainprog.s), as at
; start: bank 3, text, the theme's colours, the character set.
; ------------------------------------------------------------------------
screen_reset:
        jsr     screen_off
        jsr     screen_init
        jsr     video_text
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
; Points the VIC-II at bank 3 (screen $C000, characters $C800) and sets
; the theme's colours: blue paper, light blue border (docs/plan.md,
; "Colours").
; ------------------------------------------------------------------------
screen_init:
        jsr     video_kernel            ; bank 3, text, $C000 and $C800
        lda     #COLOR_LIGHTBLUE
        sta     VIC_BORDER
        lda     #COLOR_BLUE
        sta     VIC_PAPER
        rts
