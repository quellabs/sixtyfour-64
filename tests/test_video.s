; Unit test of the screen's mode and the sprites (src/kernel/video.s),
; run under sim65, where the VIC-II's and the CIA's registers are plain
; memory: video_mode's bank, memory and mode bits, a mode or bank that is
; not one refused, the program's screen kept and put back around the
; kernel's (the error page), and sprites taken and given back.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: video keyboard devices events memory kext zp

        .include "hw.inc"
        .include "video.inc"

        .export _main
        .import _exit
        .import video_mode, video_kernel, video_save, video_restore
        .import sprite_take, sprite_give
        .import sprites_taken

        .segment "BSS"

check:  .res 1                  ; the number of the check running

        .segment "CODE"

; Fails unless A is the value.
.macro EXPECT_A value
        inc     check
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless C is set, or clear.
.macro EXPECT_CS
        inc     check
        bcs     :+
        jmp     fail
:
.endmacro
.macro EXPECT_CC
        inc     check
        bcc     :+
        jmp     fail
:
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check

        ; The registers as the kernel's screen leaves them: the serial
        ; bus's bits set in port A, the screen on, raster bit 8 set (to
        ; see it cleared), multicolour off, 40 columns.
        lda     #%11111100
        sta     CIA2_PRA
        lda     #%10011011
        sta     VIC_CTRL1
        lda     #%00001000
        sta     VIC_CTRL2

        ; 1-5: multicolour bitmap in bank 1, screen at $0400, bitmap at
        ; $2000: port A's bank bits %10, the bus's kept; BMM, bit 8 clear;
        ; MCM; the memory value.
        lda     #VM_MULTI_BITMAP
        ldx     #1
        ldy     #VIDEO_MEMORY($0400, $2000)
        jsr     video_mode
        EXPECT_CC
        lda     CIA2_PRA
        EXPECT_A %11111110
        lda     VIC_CTRL1
        EXPECT_A %00111011
        lda     VIC_CTRL2
        EXPECT_A %00011000
        lda     VIC_MEMPTR
        EXPECT_A %00011000

        ; 6-8: back to text: the mode's bits off again.
        lda     #VM_TEXT
        ldx     #3
        ldy     #VIDEO_KERNEL_MEMORY
        jsr     video_mode
        lda     VIC_CTRL1
        EXPECT_A %00011011
        lda     VIC_CTRL2
        EXPECT_A %00001000
        lda     CIA2_PRA
        EXPECT_A %11111100

        ; 9-10: no such mode, no such bank.
        lda     #VM_END
        ldx     #0
        jsr     video_mode
        EXPECT_CS
        lda     #VM_TEXT
        ldx     #4
        jsr     video_mode
        EXPECT_CS

        ; 11-14: sprite 0 asked for; then any: 1; 0 again refused; given
        ; back, it is taken again.
        lda     #0                      ; none taken, as when a main program ends
        sta     sprites_taken
        jsr     sprite_take
        EXPECT_CC
        lda     #SPRITE_ANY
        jsr     sprite_take
        EXPECT_A 1
        lda     #0
        jsr     sprite_take
        EXPECT_CS
        lda     #0
        jsr     sprite_give
        lda     #SPRITE_ANY
        jsr     sprite_take
        EXPECT_A 0

        ; 15-16: all eight taken, a ninth refused.
        ldx     #6
@take:
        txa
        pha
        lda     #SPRITE_ANY
        jsr     sprite_take
        pla
        tax
        dex
        bne     @take
        lda     sprites_taken
        EXPECT_A $FF
        lda     #SPRITE_ANY
        jsr     sprite_take
        EXPECT_CS

        ; 17-22: a bitmap in bank 0 with sprites shown, kept; the kernel's
        ; screen has no sprites; put back, all of it is as it was.
        lda     #VM_BITMAP
        ldx     #0
        ldy     #VIDEO_MEMORY($0400, $2000)
        jsr     video_mode
        lda     #%00000101
        sta     VIC_SPR_ENABLE
        jsr     video_save
        jsr     video_kernel
        lda     VIC_SPR_ENABLE
        EXPECT_A 0
        jsr     video_restore
        lda     CIA2_PRA
        EXPECT_A %11111111
        lda     VIC_CTRL1
        EXPECT_A %00111011
        lda     VIC_MEMPTR
        EXPECT_A VIDEO_MEMORY($0400, $2000)
        lda     VIC_CTRL2
        EXPECT_A %00001000
        lda     VIC_SPR_ENABLE
        EXPECT_A %00000101

        lda     #0
        tax
        rts

; Ends the program with the failed check's number.
fail:
        lda     check
        ldx     #0
        jmp     _exit
