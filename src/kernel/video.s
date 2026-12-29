; The screen and the sprites (docs/plan.md, "The screen is the
; program's"). A program chooses the VIC-II's bank, mode and where the
; screen and graphics go (video_mode), taking fixed memory with
; mem_reserve. The kernel's raster lines are below 256, so video_mode
; keeps the raster's bit 8 clear. The kernel's own text screen is bank
; 3's, at $C000 to $CFFF, which no program's memory can be.
;
; Sprites are handed out, so the desktop's pointer and a program's
; sprites do not fight; all are freed and turned off when the main
; program ends (mainprog.s).
;
; The bank is two bits of CIA 2's port A, shared with the serial bus:
; IEC keeps them as it finds them, but a fast read may hold them for the
; file, so a program changes the bank between reads.

        .include "hw.inc"
        .include "video.inc"

        .export video_mode, video_kernel, video_save, video_restore, screen_ready
        .export screen_clear, screen_paint
        .export sprite_take, sprite_give
        .export sprites_taken           ; for the tests

        .importzp r1, r2
        .importzp block_size            ; memory.s's: copy_down's
        .import copy_down
        .import column_bit              ; keyboard.s's: a bit for each of 8

D011_MODE       = %01100000     ; ECM, BMM
D011_WRITE      = %01111111     ; all but bit 8 of the raster, always 0
D016_MODE       = %00010000     ; MCM
VIC_KEPT        = 6             ; vic_kept's registers

        .segment "BSS"

kept:       .res VIC_KEPT       ; the registers of vic_kept

        .segment "MAINBSS"              ; cleared when the main program ends

sprites_taken: .res 1           ; a bit for each sprite taken

        .segment "RODATA"

; The VIC-II's registers video_save keeps, from $D000 ($D011 first: the
; last one read).
vic_kept:   .byte   <VIC_CTRL1, <VIC_MEMPTR, <VIC_CTRL2, <VIC_SPR_ENABLE, <VIC_BORDER, <VIC_PAPER
        .assert * - vic_kept = VIC_KEPT, error, "vic_kept's length"

; video_text's copy of the font, as copy_down takes it: to (r1), from
; (r2), how many bytes (block_size).
font_copy:  .word   CHARSET, CHARROM_SET2, 256 * 8
font_copy_end:
        .assert r2 = r1 + 2 && block_size = r1 + 4, error, "font_copy fills r1, r2 and block_size"

        .segment "HICODE"

; ------------------------------------------------------------------------
; Sets the kernel's own text screen: bank 3, the screen at $C000, its
; characters at $C800.
; ------------------------------------------------------------------------
video_kernel:
        lda     #VM_TEXT
        ldx     #VIDEO_KERNEL_BANK
        ldy     #VIDEO_KERNEL_MEMORY
                                        ; on into video_mode

; ------------------------------------------------------------------------
; Sets the screen's mode (jump table).
;
; @param A  the mode: VM_TEXT, VM_MULTI_TEXT, VM_BITMAP, VM_MULTI_BITMAP
;           or VM_EXTENDED (video.inc)
; @param X  the VIC-II's bank, 0 to 3 ($0000, $4000, $8000, $C000)
; @param Y  where in it the screen and the graphics are: VIDEO_MEMORY
; @return C  set when the mode (VM_END or above) or the bank is not one
;            (nothing changed)
; ------------------------------------------------------------------------
video_mode:
        cmp     #VM_END
        bcs     @done
        cpx     #4
        bcs     @done
        stx     @bank + 1
        tax                             ; the mode
        php
        sei

        lda     CIA2_PRA                ; its two lines are out since start
        ora     #%00000011
@bank:
        eor     #0                      ; the bank, written above: port A has
                                        ; bank 0 as %11
        sta     CIA2_PRA
        sty     VIC_MEMPTR
        .assert D011_MODE = VM_BITMAP | VM_EXTENDED && D016_MODE = VM_MULTI_TEXT, error, "VM_ modes are the VIC-II's bits"
        .assert VM_END <= $80, error, "a mode's bit 7 is the raster's bit 8, clear"
        txa                             ; the mode's bits from X, and its bit
        eor     VIC_CTRL1               ; 7 (0: the raster's bit 8), the rest
        and     #D011_MODE | <~D011_WRITE ; as they are
        eor     VIC_CTRL1
        sta     VIC_CTRL1
        txa
        eor     VIC_CTRL2
        and     #D016_MODE
        eor     VIC_CTRL2
        sta     VIC_CTRL2
        plp
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Turns the picture off (border colour only; system.s's screen_on turns
; it on again), points the VIC-II at bank 3 (screen $C000, characters
; $C800) and makes the text screen ready, in the theme's colours: blue
; paper, a light blue border.
;
; Bit 7 of $D011 is cleared: written, it is bit 8 of the IRQ's raster
; line (irq.s's are all below 256); read, it is bit 8 of the beam's line.
; Written back as read below line 256, the IRQ would never come.
; ------------------------------------------------------------------------
screen_ready:
        lda     VIC_CTRL1
        and     #%01101111
        sta     VIC_CTRL1
        jsr     video_kernel            ; bank 3, text, $C000 and $C800
                                        ; on into video_text

; ------------------------------------------------------------------------
; Makes the kernel's text screen ready while the picture is off: $C000
; cleared (sprite pointers kept) so the splash's cells do not show, and
; the font at $C800: the character ROM's second set (ASCII for capitals,
; digits, punctuation) with its lowercase (screen codes 1 to 26) copied
; to 97 to 122, plain and reversed. Then the theme's colours: a light
; blue border, blue paper. Banks I/O out for a moment, interrupts off.
; Changes r1 to r3.
; ------------------------------------------------------------------------
video_text:
        ; The VIC-II reads the picture-off bit at line $30 only: a frame
        ; begun is drawn to its end. Wait for line $31 (bit 8 clear).
@frame:
        lda     VIC_RASTER
        cmp     #$31
        bne     @frame
        lda     VIC_CTRL1
        bmi     @frame

        php
        sei
        lda     #BANK_CHARROM
        sta     CPU_PORT
        ldx     #font_copy_end - font_copy - 1
@copy:
        lda     font_copy,x             ; copy_down's r1, r2 and size
        sta     r1,x
        dex
        bpl     @copy
        jsr     copy_down
        lda     #BANK_IO
        sta     CPU_PORT
        plp

        ldx     #26 * 8
@lower:
        lda     CHARSET + 1 * 8 - 1,x
        sta     CHARSET + 97 * 8 - 1,x
        lda     CHARSET + 129 * 8 - 1,x
        sta     CHARSET + 225 * 8 - 1,x
        dex
        bne     @lower
        lda     #COLOR_LIGHTBLUE
                                        ; on into screen_paint

; ------------------------------------------------------------------------
; Sets the border's colour and blue paper, and clears the kernel's text
; screen (screen_clear).
;
; @param A  the border's colour
; @return X  0
; ------------------------------------------------------------------------
screen_paint:
        sta     VIC_BORDER
        lda     #COLOR_BLUE
        sta     VIC_PAPER
                                        ; on into screen_clear

; ------------------------------------------------------------------------
; Clears the kernel's text screen to spaces in white, the sprite
; pointers kept.
;
; @return X  0
; ------------------------------------------------------------------------
screen_clear:
        ldx     #0
@clear:
        lda     #' '
        sta     SCREEN,x
        sta     SCREEN + $0100,x
        sta     SCREEN + $0200,x
        sta     SCREEN + 1000 - $0100,x
        lda     #COLOR_WHITE
        sta     COLOR_RAM,x
        sta     COLOR_RAM + $0100,x
        sta     COLOR_RAM + $0200,x
        sta     COLOR_RAM + 1000 - $0100,x
        inx
        bne     @clear
        rts

; ------------------------------------------------------------------------
; Keeps the program's screen (bank, mode, memory, sprites shown, border, paper)
; while the error page shows the kernel's. Changes Y.
; ------------------------------------------------------------------------
video_save:
        lda     CIA2_PRA
        sta     saved
        ldx     #VIC_KEPT - 1
@register:
        ldy     vic_kept,x
        lda     VIC_SPR0_X,y
        sta     kept,x
        dex
        bpl     @register
        and     #D011_WRITE             ; $D011's
        sta     kept
        lda     #0
        sta     VIC_SPR_ENABLE
        rts

; ------------------------------------------------------------------------
; Puts back the screen video_save kept: its bank as it was, the serial
; bus's lines as they are now. Changes Y.
; ------------------------------------------------------------------------
video_restore:
        php
        sei
        lda     CIA2_PRA                ; bits 0 and 1 from saved
        eor     saved
        and     #%11111100
@saved:
        eor     #0                      ; saved: port A (video_save)
        sta     CIA2_PRA
        plp
        ldx     #VIC_KEPT - 1
@register:
        ldy     vic_kept,x
        lda     kept,x
        sta     VIC_SPR0_X,y
        dex
        bpl     @register
saved           := @saved + 1
        rts

; ------------------------------------------------------------------------
; Takes a sprite (jump table): a given one, or any that is free.
;
; @param A  its number, 0 to 7 (0 is shown in front of the others), or
;           SPRITE_ANY: the lowest free
; @return A  the sprite taken; C set when it (or every one) is taken
; Changes X and Y.
; ------------------------------------------------------------------------
sprite_take:
        .assert SPRITE_ANY = $FF, error, "sprite_take tells SPRITE_ANY by an iny"
        tax
        tay
        iny                             ; 0: any
        bne     @one
        inx                             ; 0
@one:
        cpx     #8
        bcs     @done
        lda     column_bit,x
        bit     sprites_taken
        beq     @take
        inx
        tya                             ; any: the next
        beq     @one
        sec
        rts
@take:
        ora     sprites_taken
        sta     sprites_taken
        txa
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Gives a sprite back (jump table), and turns it off.
;
; @param A  its number, 0 to 7
; ------------------------------------------------------------------------
sprite_give:
        and     #7
        tax
        lda     column_bit,x
        eor     #$FF
        pha
        and     sprites_taken
        sta     sprites_taken
        pla
        and     VIC_SPR_ENABLE
        sta     VIC_SPR_ENABLE
        rts
