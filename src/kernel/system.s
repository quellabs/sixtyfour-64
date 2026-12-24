; The kernel's start (docs/plan.md, "Step 1"): clears its variables, sets
; up the heap, loads the extensions and the main program (mainprog.s)
; through the boot loader, sets up the screen, keyboard and pointing
; devices, starts the extensions and interrupts, and runs the main program.
;
; Always started by the boot loader, whose splash stays while the
; extensions load; the heap stays below the loader until then. Loaded on
; its own (LOAD "SYSTEM" and RUN), it says so and stops.

        .include "hw.inc"
        .include "memory.inc"
        .include "boot.inc"
        .include "tag.inc"

        .export system_start, screen_reset

        .import video_text, keyboard_init, devices_init, irq_init
        .import mem_init, error_halt, reset, video_kernel
        .import kxt_load_all, kxt_finish, ext_start_all, irq_off, irq_boot
        .import ext_start_over
        .import kxt_identify, main_load, main_run
        .import mem_grow, mem_grow_fixed, mem_grow_down, mem_fixed_high
        .importzp r0, r1, r2
        .import __BSS_RUN__, __BSS_SIZE__, __HIBSS_RUN__, __HIBSS_SIZE__
        .import __MAINBSS_RUN__, __MAINBSS_SIZE__
        .import __KERNELZP_RUN__, __KERNELZP_SIZE__
        .import __JUMPTAB_RUN__, __JUMPTAB_SIZE__, __BOOTHEAD_RUN__

; The heap starts after the jump table and the main program's room.
HEAP_START      = (__JUMPTAB_RUN__ + __JUMPTAB_SIZE__ + $FF) & $FF00
LOW_START       = $0200         ; the KERNAL's work area: the heap's after boot
        .assert HEAP_START = __JUMPTAB_RUN__ + __JUMPTAB_SIZE__, error, "the system's low block must reach the heap"
        .assert __BSS_RUN__ = __HIBSS_RUN__ + __HIBSS_SIZE__, error, "BSS must follow HIBSS"
        .assert __MAINBSS_RUN__ = __BSS_RUN__ + __BSS_SIZE__, error, "MAINBSS must follow BSS"

        .segment "BSS"


        .segment "BOOTHEAD"

; Room for the header boot_done's growth writes at the heap's end, so it
; misses BOOT, where boot_done runs.
        .res    HEADER

        .segment "BOOT"                 ; up to screen_reset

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

        ; Started by the boot loader only when its table is there.
        lda     BOOT_MAGIC
        cmp     #'6'
        bne     @no_loader
        lda     BOOT_MAGIC + 1
        cmp     #'4'
        bne     @no_loader
        lda     BOOT_NAME
        cmp     #$4C                    ; JMP
        bne     @no_loader
        lda     BOOT_FRAME
        cmp     #$4C
        bne     @no_loader

        jsr     find_drive
        jsr     find_rate
        jsr     heap_init
        jsr     irq_boot                ; the splash goes on moving
        jsr     kxt_load_all
        jsr     main_load
        jsr     kxt_identify
        jsr     boot_end

        jsr     screen_ready
        jsr     keyboard_init
        jsr     devices_init
        jsr     ext_start_all
        jsr     ext_start_over
        jsr     irq_init
        jsr     screen_on

        ; The heap goes on down to $0200: below it the jump table and the
        ; main program's room (the system's), then the KERNAL's work
        ; area, free now that the KERNAL is never banked in again.
        lda     #<(__JUMPTAB_RUN__ - HEADER)
        ldx     #>(__JUMPTAB_RUN__ - HEADER)
        jsr     set_r1
        lda     #BK_FIXED
        ldx     #OWNER_SYSTEM
        jsr     mem_grow_down
        lda     #<LOW_START
        ldx     #>LOW_START
        jsr     set_r1
        lda     #BK_FREE
        tax
        jsr     mem_grow_down
        jsr     mem_fixed_high          ; fixed blocks from its top from now on
        jmp     boot_done

        ; Loaded without the boot loader: no extensions, no drive.
@no_loader:
        jsr     screen_reset
        lda     #<no_loader
        ldx     #>no_loader
        jmp     error_halt

; ------------------------------------------------------------------------
; Keeps the boot loader's drive in SYSTEM_DRIVE (8 when the KERNAL had
; none: the loader saw to that).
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
; Puts the frames in a second in FRAME_RATE, by the raster's last line: 311
; on a PAL machine, 261 or 262 on an NTSC one. Takes up to a frame, with
; interrupts off: one that came over the last line each time would hide it.
; ------------------------------------------------------------------------
find_rate:
        ldx     #50
@next:
        lda     VIC_RASTER              ; the line's low byte
@same:
        cmp     VIC_RASTER
        beq     @same
        bmi     @next                   ; a line on, or 255 to 256: go on
        cmp     #<290                   ; back at 0, from the last line
        bcs     @pal
        ldx     #60
@pal:
        stx     FRAME_RATE
        rts

; ------------------------------------------------------------------------
; Makes HEAP_START to $BFFF the heap: until boot_done only up to BOOTHEAD
; (the 6 bytes before BOOT, where boot_done's growth writes a header), or
; BOOT_LOW if lower.
; ------------------------------------------------------------------------
heap_init:
        lda     #<HEAP_START
        sta     r0
        lda     #>HEAP_START
        sta     r0+1
        ldx     BOOT_LOW
        ldy     BOOT_LOW + 1
        cpx     #<__BOOTHEAD_RUN__
        tya
        sbc     #>__BOOTHEAD_RUN__
        bcc     @init                   ; BOOT_LOW is lower
        ldx     #<__BOOTHEAD_RUN__
        ldy     #>__BOOTHEAD_RUN__
@init:
        stx     r1
        sty     r1+1
        jmp     mem_init

; ------------------------------------------------------------------------
; Ends the boot loader's part: the bar full, its interrupt off, its table
; cleared so a system started later on its own does not find it.
; ------------------------------------------------------------------------
boot_end:
        jsr     kxt_finish
        jsr     irq_off
        lda     #0
        sta     BOOT_MAGIC
        rts

; ------------------------------------------------------------------------
; Clears the kernel's variables: its zero page, then HIBSS, BSS and
; MAINBSS.
; ------------------------------------------------------------------------
clear_bss:
        lda     #0
        ldx     #<__KERNELZP_SIZE__
@zp:
        sta     __KERNELZP_RUN__ - 1,x
        dex
        bne     @zp
        lda     #<__HIBSS_RUN__
        sta     r0
        lda     #>__HIBSS_RUN__
        sta     r0+1
        lda     #<(__HIBSS_SIZE__ + __BSS_SIZE__ + __MAINBSS_SIZE__)
        ldx     #>(__HIBSS_SIZE__ + __BSS_SIZE__ + __MAINBSS_SIZE__)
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
        cpx     #0
        beq     @tail
@byte:
        sta     (r0),y
        iny
        bne     @byte
        inc     r0+1
        dex
        bne     @byte
@tail:
        cpy     r1
        beq     @done
        sta     (r0),y
        iny
        bne     @tail
@done:
        rts

; ------------------------------------------------------------------------
; Ends the start: BOOT and the loader's memory join the heap, which goes
; on round the screen and the pointer's sprite (a fixed block of the
; system's) up to the character set; then the main program runs. In
; BOOT, though it gives BOOT to the heap: growing writes only the header
; at the heap's old end, in BOOTHEAD, and nothing is allocated before the
; main program runs.
; ------------------------------------------------------------------------
boot_done:
        lda     #<(SCREEN - HEADER)
        ldx     #>(SCREEN - HEADER)
        jsr     grow_to
        lda     #<(POINTER_SPRITE + 64)
        ldx     #>(POINTER_SPRITE + 64)
        jsr     set_r1
        jsr     mem_grow_fixed
        lda     #<CHARSET
        ldx     #>CHARSET
        jsr     grow_to
        jmp     main_run

grow_to:
        jsr     set_r1
        jmp     mem_grow

set_r1:
        sta     r1
        stx     r1+1
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Sets the screen up again for the next main program, as at start.
; ------------------------------------------------------------------------
screen_reset:
        jsr     screen_ready
        ; fall through

; ------------------------------------------------------------------------
; Turns the picture on again. screen_ready turns it off (border colour
; only).
;
; Bit 7 is cleared in both: written, it is bit 8 of the IRQ's raster line
; (irq.s's are all below 256); read, it is bit 8 of the beam's line.
; Written back as read below line 256, the IRQ would never come.
; ------------------------------------------------------------------------
screen_on:
        lda     VIC_CTRL1
        and     #%01111111
        ora     #%00010000
        sta     VIC_CTRL1
        rts

; ------------------------------------------------------------------------
; Turns the picture off, points the VIC-II at bank 3 (screen $C000,
; characters $C800) and makes the text screen ready, in the theme's
; colours: blue paper, a light blue border (video_text).
; ------------------------------------------------------------------------
screen_ready:
        lda     VIC_CTRL1
        and     #%01101111
        sta     VIC_CTRL1
        jsr     video_kernel            ; bank 3, text, $C000 and $C800
        jmp     video_text
