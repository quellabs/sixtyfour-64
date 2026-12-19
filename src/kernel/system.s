; The system's start (docs/plan.md, "Step 1" and "Built in and loaded"):
; it clears its variables, sets up the heap, loads the extensions with the
; KERNAL, sets up the screen, the character set, the event queue,
; the keyboard and the pointer, starts the extensions and the interrupts,
; names the files it could not load, and hands over to the desk, which
; starts the shell (desk.s).
;
; Started by the boot loader (docs/plan.md, "The boot loader"), its splash
; screen stays while the extensions load, and the heap stays below the
; loader until then. Started on its own, the screen is dark meanwhile, as
; the old one at $0400 holds the system now.

        .include "hw.inc"
        .include "memory.inc"
        .include "boot.inc"

        .export system_start, booted

        .import charset_build, keyboard_init, pointer_init, irq_init
        .import queue_init, desk_start, mem_init
        .import kxt_load_all, kxt_finish, ext_start_all, irq_off
        .import kxt_identify, kxt_load, app_load, start_load
        .import shell_name, shell_read
        .import mem_grow
        .importzp r0, r1
        .import __BSS_RUN__, __BSS_SIZE__, __HIBSS_RUN__, __HIBSS_SIZE__
        .import __SHARED_RUN__
        .import __CLASSES_LOAD__, __CLASSES_RUN__, __CLASSES_SIZE__

        .segment "BSS"

booted:     .res 1              ; 1: started by the boot loader

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the system: called by the copier with BASIC and the KERNAL
; banked out and interrupts off. Never returns.
; ------------------------------------------------------------------------
system_start:
        ldx     #$FF
        txs
        cld

        ; The class tables to $0340, where the copier ran (their load
        ; place is under the BSS, cleared next).
        ldx     #0
@class:
        lda     __CLASSES_LOAD__,x
        sta     __CLASSES_RUN__,x
        inx
        cpx     #<__CLASSES_SIZE__
        bne     @class

        jsr     clear_bss
        jsr     boot_check
        jsr     heap_init
        jsr     irq_off
        lda     booted
        bne     @load
        jsr     screen_off
@load:
        jsr     kxt_load_all
        jsr     load_shell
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
        jmp     desk_start

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads the shell and its widgets with the extensions (kxt.s), so that the
; boot loader reads them fast with its splash screen still on; desk.s
; starts it.
; ------------------------------------------------------------------------
load_shell:
        lda     #$4C                    ; JMP kxt_load
        sta     start_load
        lda     #<kxt_load
        sta     start_load + 1
        lda     #>kxt_load
        sta     start_load + 2
        lda     #<shell_name
        ldx     #>shell_name
        jsr     app_load
        lda     #0
        sta     start_load + 2          ; requests from now on
        rol     a
        eor     #1
        sta     shell_read
        rts

; ------------------------------------------------------------------------
; Tells whether the boot loader started the system: its table is there.
; ------------------------------------------------------------------------
boot_check:
        lda     BOOT_MAGIC
        cmp     #'6'
        bne     @done
        lda     BOOT_MAGIC + 1
        cmp     #'4'
        bne     @done
        lda     BOOT_NAME
        cmp     #$4C                    ; JMP
        bne     @done
        inc     booted
@done:
        rts

; ------------------------------------------------------------------------
; Makes $4E00 to $BFFF the heap of the one allocator; started by the boot
; loader, only up to its table, until boot_end.
; ------------------------------------------------------------------------
heap_init:
        lda     #<HEAP_START
        sta     r0
        lda     #>HEAP_START
        sta     r0+1
        lda     #<HEAP_END
        sta     r1
        lda     #>HEAP_END
        ldx     booted
        beq     @end
        lda     #>BOOT_TABLE
@end:
        sta     r1+1
        jmp     mem_init

; ------------------------------------------------------------------------
; Ends the boot loader's part: the bar full, its table gone (so a system
; started later on its own does not take it for there), and its memory
; the heap's.
; ------------------------------------------------------------------------
boot_end:
        lda     booted
        beq     @done
        jsr     kxt_finish
        lda     #0
        sta     BOOT_MAGIC
        lda     #<BOOT_END
        sta     r1
        lda     #>BOOT_END
        sta     r1+1
        jmp     mem_grow
@done:
        rts

        .segment "CODE"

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
; Clears the system's variables: those in the first part, and those at
; $C440 (SHARED, then HIBSS right after it).
; ------------------------------------------------------------------------
clear_bss:
        lda     #<__BSS_RUN__
        sta     r0
        lda     #>__BSS_RUN__
        sta     r0+1
        lda     #<__BSS_SIZE__
        ldx     #>__BSS_SIZE__
        jsr     clear_area
        lda     #<__SHARED_RUN__
        sta     r0
        lda     #>__SHARED_RUN__
        sta     r0+1
        lda     #<(__HIBSS_RUN__ + __HIBSS_SIZE__ - __SHARED_RUN__)
        ldx     #>(__HIBSS_RUN__ + __HIBSS_SIZE__ - __SHARED_RUN__)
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
