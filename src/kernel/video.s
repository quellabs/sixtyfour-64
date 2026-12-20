; The screen and the sprites (docs/plan.md, "The screen is the
; program's", step 10c). A program chooses the VIC-II's bank, the mode
; and where the screen and the characters or the bitmap go
; (video_mode); the memory it needs at a fixed place it takes with
; mem_reserve (memory.s). The kernel's raster lines are below 256, so
; video_mode always keeps the raster's bit 8 clear. The kernel's own
; text screen is bank 3's (video_kernel): at start, when a main program
; is started again, and while the error page shows (video_save,
; video_restore), its characters and screen at $C000 to $CFFF, which no
; program's memory can be.
;
; Sprites are handed out (sprite_take, sprite_give), so the desktop's
; pointer and a program's sprites do not fight; when the main program
; ends, they are all free again (sprites_forget).
;
; The bank is two bits of CIA 2's port A, which the serial bus shares:
; IEC keeps them as it finds them, but one read fast may keep them for
; the file, so a program changes the bank between reads.

        .include "hw.inc"
        .include "video.inc"

        .export video_mode, video_kernel, video_save, video_restore, video_text
        .export sprite_take, sprite_give, sprites_forget
        .export sprites_taken           ; for the tests

        .importzp r0, r1

D011_MODE       = %01100000     ; ECM, BMM
D011_KEEP       = %00011111     ; DEN, RSEL, Y scroll (bit 8 of the raster 0)
D016_MODE       = %00010000     ; MCM

        .segment "BSS"

sprites_taken: .res 1           ; a bit for each sprite taken
new_bank:   .res 1              ; video_mode's
saved:      .res 5              ; video_save's: port A, $D011, $D016, $D018, $D015

        .segment "RODATA"

; Each mode's bits of $D011 and $D016.
mode_d011:  .byte   $00, $00, $20, $20, $40
mode_d016:  .byte   $00, $10, $00, $10, $00

; The sprites' bits.
sprite_bit: .byte   $01, $02, $04, $08, $10, $20, $40, $80

        .segment "HICODE"

; ------------------------------------------------------------------------
; Sets the screen's mode (jump table).
;
; @param A  the mode: VM_TEXT, VM_MULTI_TEXT, VM_BITMAP, VM_MULTI_BITMAP
;           or VM_EXTENDED (video.inc)
; @param X  the VIC-II's bank, 0 to 3 ($0000, $4000, $8000, $C000)
; @param Y  where in it the screen and the graphics are: VIDEO_MEMORY
; @return C  set when the mode or the bank is not one (nothing changed)
; ------------------------------------------------------------------------
video_mode:
        cmp     #VM_COUNT
        bcs     @done
        cpx     #4
        bcs     @done
        pha
        txa
        eor     #%00000011              ; port A has bank 0 as %11
        sta     new_bank
        pla
        tax                             ; the mode
        php
        sei

        ; The bank, then where in it, then the mode.
        lda     CIA2_DDRA
        ora     #%00000011
        sta     CIA2_DDRA
        lda     CIA2_PRA
        and     #%11111100
        ora     new_bank
        sta     CIA2_PRA
        sty     VIC_MEMPTR
        lda     VIC_CTRL1
        and     #D011_KEEP
        ora     mode_d011,x
        sta     VIC_CTRL1
        lda     VIC_CTRL2
        and     #<~D016_MODE
        ora     mode_d016,x
        sta     VIC_CTRL2
        plp
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Sets the kernel's own text screen: bank 3, the screen at $C000, its
; characters at $C800.
; ------------------------------------------------------------------------
video_kernel:
        lda     #VM_TEXT
        ldx     #VIDEO_KERNEL_BANK
        ldy     #VIDEO_KERNEL_MEMORY
        jmp     video_mode

; In the low part: the high part is full (docs/plan.md, 10h).
        .segment "CODE"

; ------------------------------------------------------------------------
; Makes the kernel's text screen ready while the picture is off: the
; screen at $C000 empty (spaces; the sprite pointers after it kept), so
; nothing left there (the splash screen's cells) shows in the new font,
; and the kernel's font at $C800, for its own text screens (the error
; page) and a main program that brings none: the character ROM's second
; set as it is, whose screen codes are ASCII's for capitals, digits and
; punctuation, with its lowercase letters (screen codes 1 to 26) copied
; to their ASCII codes (97 to 122), plain and reversed. So text in ASCII
; reads the same in this font as in the desktop's. Banks the I/O chips
; out for a moment, with interrupts off. Changes r0 and r1.
; ------------------------------------------------------------------------
video_text:
        ; The picture is turned off first (system.s's screen_off), but the
        ; VIC-II reads that bit at line $30 of a frame only: a frame begun
        ; is drawn to its end. Wait for line $31 (bit 8 clear), past it.
@frame:
        lda     VIC_RASTER
        cmp     #$31
        bne     @frame
        lda     VIC_CTRL1
        bmi     @frame

        ; The screen's 1000 cells, spaces.
        ldx     #0
        lda     #' '
@clear:
        sta     SCREEN,x
        sta     SCREEN + $0100,x
        sta     SCREEN + $0200,x
        sta     SCREEN + 1000 - $0100,x
        inx
        bne     @clear

        ; The whole set, 8 pages, from the ROM.
        php
        sei
        lda     #BANK_CHARROM
        sta     CPU_PORT
        ldy     #0
        sty     r0
        sty     r1
        lda     #>CHARROM_SET2
        sta     r0 + 1
        lda     #>CHARSET
        sta     r1 + 1
        ldx     #8
@copy:
        lda     (r0),y
        sta     (r1),y
        iny
        bne     @copy
        inc     r0 + 1
        inc     r1 + 1
        dex
        bne     @copy
        lda     #BANK_IO
        sta     CPU_PORT
        plp

        ; The lowercase letters at their ASCII codes, and reversed.
        ldx     #26 * 8
@lower:
        lda     CHARSET + 1 * 8 - 1,x
        sta     CHARSET + 97 * 8 - 1,x
        lda     CHARSET + 129 * 8 - 1,x
        sta     CHARSET + 225 * 8 - 1,x
        dex
        bne     @lower
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Keeps the program's screen (bank, mode, memory, sprites shown), for the
; error page, which shows the kernel's.
; ------------------------------------------------------------------------
video_save:
        lda     CIA2_PRA
        sta     saved
        lda     VIC_CTRL1
        sta     saved + 1
        lda     VIC_CTRL2
        sta     saved + 2
        lda     VIC_MEMPTR
        sta     saved + 3
        lda     VIC_SPR_ENABLE
        sta     saved + 4
        lda     #0
        sta     VIC_SPR_ENABLE
        rts

; ------------------------------------------------------------------------
; Puts the screen video_save kept back. Its bank comes back as it was,
; the serial bus's lines as they are now.
; ------------------------------------------------------------------------
video_restore:
        php
        sei
        lda     saved
        and     #%00000011
        sta     new_bank
        lda     CIA2_PRA
        and     #%11111100
        ora     new_bank
        sta     CIA2_PRA
        plp
        lda     saved + 3
        sta     VIC_MEMPTR
        lda     VIC_CTRL1
        and     #%00010000              ; DEN as it is now
        sta     new_bank
        lda     saved + 1
        and     #%01101111
        ora     new_bank
        sta     VIC_CTRL1
        lda     saved + 2
        sta     VIC_CTRL2
        lda     saved + 4
        sta     VIC_SPR_ENABLE
        rts

; ------------------------------------------------------------------------
; Takes a sprite (jump table): a given one, or any that is free.
;
; @param A  its number, 0 to 7 (0 is shown in front of the others), or
;           SPRITE_ANY: the lowest free
; @return A  the sprite taken; C set when it (or every one) is taken
; ------------------------------------------------------------------------
sprite_take:
        cmp     #SPRITE_ANY
        bne     @one
        ldx     #0
@any:
        lda     sprite_bit,x
        and     sprites_taken
        beq     @take
        inx
        cpx     #8
        bcc     @any
        rts                             ; C set: none free
@one:
        cmp     #8
        bcs     @done
        tax
        lda     sprite_bit,x
        and     sprites_taken
        bne     @taken
@take:
        lda     sprite_bit,x
        ora     sprites_taken
        sta     sprites_taken
        txa
        clc
@done:
        rts
@taken:
        sec
        rts

; ------------------------------------------------------------------------
; Gives a sprite back (jump table), and turns it off.
;
; @param A  its number, 0 to 7
; ------------------------------------------------------------------------
sprite_give:
        and     #7
        tax
        lda     sprite_bit,x
        eor     #$FF
        pha
        and     sprites_taken
        sta     sprites_taken
        pla
        and     VIC_SPR_ENABLE
        sta     VIC_SPR_ENABLE
        rts

; ------------------------------------------------------------------------
; Every sprite free and off: when the main program ends (mainprog.s).
; ------------------------------------------------------------------------
sprites_forget:
        lda     #0
        sta     sprites_taken
        sta     VIC_SPR_ENABLE
        rts
