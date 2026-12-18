; The boot loader's first stage (docs/plan.md, "The boot loader"): the
; first file on the disk, which LOAD"*",8 and RUN start. It is small, as
; the KERNAL loads it slowly: the fast loader (boot/fast.s) and this. It
; puts the fast loader at the end of the loader's memory, writes its
; program into a drive that runs a 1541's DOS, and loads the second
; stage, LOADER (boot/loader.s: the splash screen, loading the system),
; at $B000 with it, or with the KERNAL from any other drive; then starts
; it.
;
; Right after RUN it shows that the start is under way: the splash's
; colours, the name, and a dot for each step (a piece of the drive
; program written in, a block of LOADER loaded), until LOADER shows the
; splash screen itself.

        .include "boot.inc"

        .import fast_setup, fast_open, fast_byte, fast_block, fast_close
        .import F_BUF, device
        .import main
        .export show_progress
        .import __FASTCODE_LOAD__, __FASTCODE_RUN__
        .import __FASTCODE_SIZE__, __FASTDATA_SIZE__

; The machine.
CPU_PORT        = $01
BANK_LOADER     = $36           ; RAM at $A000, I/O, the KERNAL
VIC_BORDER      = $D020
VIC_PAPER       = $D021
COLOR_BLUE      = 6
COLOR_LIGHTBLUE = 14

; CHROUT's control codes.
CLEAR_SCREEN    = 147
RETURN          = 13
WHITE           = 5
LIGHT_BLUE      = 154

; The KERNAL's routines and variables.
SETLFS          = $FFBA
SETNAM          = $FFBD
LOAD            = $FFD5
CHROUT          = $FFD2
LAST_DEVICE     = $BA

; The fast loader's resident part, copied as one piece.
RESIDENT_SIZE   = __FASTCODE_SIZE__ + __FASTDATA_SIZE__

        .importzp ptr, cptr

        .segment "LOADADDR"
        .word   $0801

; 10 SYS 2061
        .segment "STARTUP"
        .word   @next_line
        .word   10
        .byte   $9E, "2061", 0
@next_line:
        .word   0

; ------------------------------------------------------------------------
; Puts the fast loader in place, readies the drive, loads LOADER and
; starts it; when it cannot, says so and goes back to BASIC.
; ------------------------------------------------------------------------
start:
        lda     #COLOR_LIGHTBLUE        ; the splash's colours, at once
        sta     VIC_BORDER
        lda     #COLOR_BLUE
        sta     VIC_PAPER
        ldx     #<title
        ldy     #>title
        jsr     print
        sei
        jsr     place
        lda     #BANK_LOADER
        sta     CPU_PORT
        cli
        lda     LAST_DEVICE
        cmp     #8
        bcs     @device
        lda     #8
@device:
        sta     device

        jsr     fast_setup
        jsr     load_loader
        bcs     @failed
        jmp     main

@failed:
        ldx     #<cannot
        ldy     #>cannot
        jmp     print

; ------------------------------------------------------------------------
; Prints a text through the KERNAL.
;
; @param X  the text, ending in 0, low byte (Y high byte)
; ------------------------------------------------------------------------
print:
        stx     ptr
        sty     ptr+1
        ldy     #0
@char:
        lda     (ptr),y
        beq     @done
        jsr     CHROUT
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Shows a step of the start done: a dot after the others.
; ------------------------------------------------------------------------
show_progress:
        lda     #'.'
        jmp     CHROUT

; ------------------------------------------------------------------------
; Copies the fast loader's resident part to its place.
; ------------------------------------------------------------------------
place:
        lda     #<__FASTCODE_LOAD__
        sta     ptr
        lda     #>__FASTCODE_LOAD__
        sta     ptr+1
        lda     #<__FASTCODE_RUN__
        sta     cptr
        lda     #>__FASTCODE_RUN__
        sta     cptr+1
        ldx     #>(RESIDENT_SIZE + 255)
        ldy     #0
@copy:
        lda     (ptr),y
        sta     (cptr),y
        iny
        bne     @copy
        inc     ptr+1
        inc     cptr+1
        dex
        bne     @copy
        rts

; ------------------------------------------------------------------------
; Loads LOADER at the address its first two bytes give: fast when the
; drive allows, a block at a time (quickly enough for the drive to find
; the next before it has passed), otherwise with the KERNAL.
;
; @return C  set when it could not be loaded
; ------------------------------------------------------------------------
load_loader:
        lda     #<loader_name
        ldx     #>loader_name
        jsr     fast_open
        bcs     @kernal
        jsr     fast_byte
        sta     ptr
        jsr     fast_byte
        sta     ptr+1
        bcs     @close
@block:
        jsr     show_progress
        jsr     fast_block
        bcs     @close
        cmp     #0
        beq     @end
        sta     cptr                    ; the block's bytes
        ldy     #0
@copy:
        lda     F_BUF,x
        sta     (ptr),y
        inx
        iny
        cpy     cptr
        bne     @copy
        tya
        clc
        adc     ptr
        sta     ptr
        bcc     @block
        inc     ptr+1
        bcs     @block
@end:
        jsr     fast_close
        clc
        rts
@close:
        jsr     fast_close
        sec
        rts

@kernal:
        lda     #LOADER_LENGTH
        ldx     #<loader_name
        ldy     #>loader_name
        jsr     SETNAM
        lda     #1
        ldx     device
        ldy     #1                      ; to the file's own address
        jsr     SETLFS
        lda     #0
        jmp     LOAD

        .segment "STARTDATA"

loader_name:    .byte   "LOADER", 0
LOADER_LENGTH = * - loader_name - 1
cannot:         .byte   RETURN, RETURN, "?CANNOT LOAD LOADER", RETURN, 0

; The screen cleared, the name in the middle of row 9, and the dots
; starting below it.
TITLE_INDENT = 14
title:
        .byte   CLEAR_SCREEN, WHITE
        .repeat 9
        .byte   RETURN
        .endrepeat
        .repeat TITLE_INDENT
        .byte   ' '
        .endrepeat
        .byte   "SIXTYFOUR/64", RETURN, RETURN, LIGHT_BLUE
        .repeat TITLE_INDENT
        .byte   ' '
        .endrepeat
        .byte   0
