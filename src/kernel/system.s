; The kernel's start (docs/plan.md, "Step 1", "Built in and loaded" and
; "The kernel on its own"): it clears its variables, sets up the heap,
; loads the extensions and the main program (DESKTOP) through the boot
; loader, copies the main program's room into place and calls its boot
; entry (the desktop reads the shell then), sets up the screen, the
; character set, the event queue, the keyboard and the pointer, starts
; the extensions and the interrupts, and calls the main program's run.
;
; Started by the boot loader (docs/plan.md, "The boot loader"), its splash
; screen stays while the extensions load, and the heap stays below the
; loader until then. Started on its own, the screen is dark meanwhile, as
; the old one at $0400 holds the system now.

        .include "hw.inc"
        .include "memory.inc"
        .include "boot.inc"
        .include "tag.inc"

        .export system_start, booted

        .import charset_build, keyboard_init, pointer_init, irq_init
        .import queue_init, mem_init, error_halt, reset
        .import kxt_load_all, kxt_finish, ext_start_all, irq_off
        .import kxt_identify, kxt_load, load_file, start_load
        .import skip_name, use_list
        .import mem_grow
        .importzp r0, r1, r2
        .import __BSS_RUN__, __BSS_SIZE__, __HIBSS_RUN__, __HIBSS_SIZE__

; The heap starts at the page after the kernel's first part.
HEAP_START      = (__BSS_RUN__ + __BSS_SIZE__ + $FF) & $FF00

        .segment "BSS"

booted:     .res 1              ; 1: started by the boot loader
main_tag:   .res 2              ; the main program's tag, or 0

LAST_DEVICE     = $BA           ; the KERNAL's: the device it used last

        .segment "DATA"

main_call:  jmp     $0000       ; to an entry of the main program's tag

        .segment "RODATA"

main_name:  .byte "DESKTOP", 0  ; the build's main program (decision 1)
no_main:    .byte "The main program DESKTOP", 13
            .byte "could not be read.", 0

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
        jsr     find_drive
        jsr     heap_init
        jsr     irq_off
        lda     booted
        bne     @load
        jsr     screen_off
@load:
        jsr     kxt_load_all
        jsr     load_main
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

        ; The main program runs; one that ends starts the C64 again (step
        ; 10b goes back to the build's main program instead).
        lda     main_tag + 1
        beq     @no_main
        ldy     #TAG_RUN
        jsr     main_entry
        jmp     reset
@no_main:
        lda     #<no_main
        ldx     #>no_main
        jmp     error_halt

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads the main program with the extensions (kxt.s), so that the boot
; loader reads it fast with its splash screen still on; puts its room in
; place, takes the libraries it needs, and calls its boot entry while the
; boot loader still reads fast (the desktop reads the shell then). When
; it cannot be read, main_tag stays 0.
; ------------------------------------------------------------------------
load_main:
        lda     #$4C                    ; JMP kxt_load
        sta     start_load
        lda     #<kxt_load
        sta     start_load + 1
        lda     #>kxt_load
        sta     start_load + 2

        ; The program, then its room and the libraries it needs.
        lda     #<main_name
        sta     r1
        lda     #>main_name
        sta     r1 + 1
        lda     #KIND_PROGRAM
        ldx     SYSTEM_DRIVE
        ldy     #OWNER_SYSTEM
        jsr     load_file
        bcs     @done
        sta     main_tag
        stx     main_tag + 1
        jsr     copy_room
        jsr     tag_to_r1
        ldy     #TAG_PROGRAM
        jsr     skip_name
        ldx     SYSTEM_DRIVE
        jsr     use_list
        bcs     @failed
        ldy     #TAG_BOOT
        jsr     main_entry
@done:
        lda     #0
        sta     start_load + 2          ; requests from now on
        rts
@failed:
        lda     #0
        sta     main_tag + 1
        beq     @done

; ------------------------------------------------------------------------
; Copies the main program's room (TAG_ROOM, TAG_ROOM_SIZE bytes) to
; MAIN_ROOM. Changes r0 to r2.
; ------------------------------------------------------------------------
copy_room:
        jsr     tag_to_r1
        ldy     #TAG_ROOM
        lda     (r1),y
        sta     r0
        iny
        lda     (r1),y
        sta     r0 + 1
        iny
        lda     (r1),y                  ; TAG_ROOM_SIZE
        sta     r2
        iny
        lda     (r1),y
        sta     r2 + 1
        lda     #<MAIN_ROOM
        sta     r1
        lda     #>MAIN_ROOM
        sta     r1 + 1

        ; A byte at a time: it is short, and done once.
        ldy     #0
@byte:
        lda     r2
        ora     r2 + 1
        beq     @done
        lda     (r0),y
        sta     (r1),y
        inc     r0
        bne     @to
        inc     r0 + 1
@to:
        inc     r1
        bne     @count
        inc     r1 + 1
@count:
        lda     r2
        bne     @low
        dec     r2 + 1
@low:
        dec     r2
        jmp     @byte
@done:
        rts

; ------------------------------------------------------------------------
; Calls an entry of the main program's tag.
;
; @param Y  TAG_BOOT or TAG_RUN
; ------------------------------------------------------------------------
main_entry:
        jsr     tag_to_r1
        lda     (r1),y
        sta     main_call + 1
        iny
        lda     (r1),y
        sta     main_call + 2
        jmp     main_call

; ------------------------------------------------------------------------
; Points r1 at the main program's tag.
; ------------------------------------------------------------------------
tag_to_r1:
        lda     main_tag
        sta     r1
        lda     main_tag + 1
        sta     r1 + 1
        rts

; ------------------------------------------------------------------------
; Keeps the system drive in SYSTEM_DRIVE: the boot loader's (its table
; says where it keeps it), or the KERNAL's last device when the system
; was loaded without it; 8 when that is no drive (tape, or nothing yet).
; ------------------------------------------------------------------------
find_drive:
        lda     LAST_DEVICE
        ldx     booted
        beq     @check
        lda     BOOT_DEVICE
        sta     r0
        lda     BOOT_DEVICE + 1
        sta     r0 + 1
        ldy     #0
        lda     (r0),y
@check:
        cmp     #8
        bcs     @drive
        lda     #8
@drive:
        sta     SYSTEM_DRIVE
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
; Makes the memory from the kernel's first part to $BFFF the heap of the
; one allocator; started by the boot loader, only up to its table, until
; boot_end.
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
