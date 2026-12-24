; The boot loader's first stage (docs/plan.md, "The boot loader" and 10i):
; the first file on the disk, which LOAD"*",8 and RUN start. Its one job is
; to show at once that the start is under way (splash_early), so it is two
; blocks at most: the KERNAL loads it slowly. Then it loads the second
; stage, LOADER, and starts it, with a sign of each step (splash_step).
;
; LOADER is one file in two parts. The first, some whole blocks, has the
; fast reader (boot/fast.s) and its drive program; the KERNAL reads it,
; to PART1, below. A drive that takes the program then sends the second
; part (boot/loader.s and the rest, at BOOT_TABLE) fast, its first blocks
; passed over; from any other the KERNAL reads on.

        .include "boot.inc"

        .import fast_ask, fast_setup, fast_open, fast_block, fast_close
        .import F_BUF, device
        .import main
        .import splash_early, splash_step
        .import __FASTCODE_LOAD__, __FASTCODE_RUN__
        .import __FASTCODE_SIZE__, __FASTDATA_SIZE__
        .import __PART1_START__, __PART1_SIZE__

; The machine.
CPU_PORT        = $01
BANK_LOADER     = $36           ; RAM at $A000, I/O, the KERNAL
BANK_BASIC      = $37           ; as BASIC has it

RETURN          = 13

; The KERNAL's routines and variables.
SETLFS          = $FFBA
SETNAM          = $FFBD
OPEN            = $FFC0
CLOSE           = $FFC3
CHKIN           = $FFC6
CLRCHN          = $FFCC
CHRIN           = $FFCF
CHROUT          = $FFD2
STATUS          = $90
END_OF_FILE     = %01000000     ; in STATUS, with the last byte
LAST_DEVICE     = $BA

LOADER_FILE     = 1             ; LOADER's file number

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
; Loads LOADER and starts it; when it cannot, says so and goes back to
; BASIC.
; ------------------------------------------------------------------------
start:
        jsr     splash_early
        lda     #BANK_LOADER
        sta     CPU_PORT
        ldx     LAST_DEVICE
        cpx     #8
        bcs     @open
        ldx     #8
        stx     LAST_DEVICE

        ; The first part, with the KERNAL.
@open:
        lda     #LOADER_FILE
        ldy     #0
        jsr     SETLFS
        lda     #LOADER_LENGTH
        ldx     #<loader_name
        ldy     #>loader_name
        jsr     SETNAM
        jsr     OPEN
        bcs     @failed
        ldx     #LOADER_FILE
        jsr     CHKIN
        bcs     @failed
        jsr     CHRIN                   ; its address: PART1
        sta     ptr
        jsr     CHRIN
        sta     ptr+1
@part:
        jsr     read_byte
        bne     @failed                 ; it ends too soon, or an error
        lda     ptr
        cmp     #<(__PART1_START__ + __PART1_SIZE__)
        bne     @part
        lda     ptr+1
        cmp     #>(__PART1_START__ + __PART1_SIZE__)
        bne     @part

        ; The second, fast when the drive can. The file is closed first:
        ; the drive program takes the place of the DOS's buffers.
        lda     lost
        bne     @rest                   ; it could not after all
        jsr     CLRCHN
        jsr     place
        lda     LAST_DEVICE
        sta     device
        jsr     fast_ask
        ldx     #LOADER_FILE
        bcs     @read_on
        jsr     close
        jsr     fast_setup
        jsr     to_second
        jsr     load_fast
        bcc     @loaded
        inc     lost
        ldx     LAST_DEVICE
        bne     @open                   ; always

@read_on:
        jsr     CHKIN
        lda     #0
        sta     STATUS                  ; the end of what fast_ask read
@rest:
        jsr     to_second
@kernal:
        jsr     read_byte
        beq     @kernal
        cmp     #END_OF_FILE
        bne     @failed
        jsr     close
@loaded:
        jmp     main

@failed:
        jsr     close
        lda     #BANK_BASIC
        sta     CPU_PORT
        ldx     #<cannot
        ldy     #>cannot
        ; fall through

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
; Reads a byte of LOADER with the KERNAL into (ptr), and moves ptr on.
;
; @return A  STATUS: 0 when there is more (Z set)
; ------------------------------------------------------------------------
read_byte:
        jsr     CHRIN
        ldy     #0
        sta     (ptr),y
        inc     ptr
        bne     @done
        inc     ptr+1
        jsr     splash_step
@done:
        lda     STATUS
        rts

; ------------------------------------------------------------------------
; Points ptr at where LOADER's second part goes.
; ------------------------------------------------------------------------
to_second:
        lda     #<BOOT_TABLE
        sta     ptr
        lda     #>BOOT_TABLE
        sta     ptr+1
        rts

; ------------------------------------------------------------------------
; Closes LOADER.
; ------------------------------------------------------------------------
close:
        jsr     CLRCHN
        lda     #LOADER_FILE
        jmp     CLOSE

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
; Reads the second part fast to (ptr), a block at a time (quickly enough
; for the drive to find the next before it has passed).
;
; @return C  set when it could not be read
; ------------------------------------------------------------------------
load_fast:
        lda     #<loader_name
        ldx     #>loader_name
        jsr     fast_open
        bcs     @done
@block:
        jsr     splash_step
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
        clc
@close:
        php
        jsr     fast_close
        plp
@done:
        rts

        .segment "STARTTEXT"

loader_name:    .byte   "LOADER", 0
LOADER_LENGTH = * - loader_name - 1
lost:           .byte   0               ; 1: the drive program did not answer
cannot:         .byte   RETURN, RETURN, "?CANNOT LOAD LOADER", RETURN, 0
