; A storage extension for test_ext: takes drives that say they are a
; 1541 (the second text of its list), but its probe declines drive 9. Its
; priority is lower than ANYDISK's: it wins drive 8 by its match alone.
; Its requests are done at once, with RQ_ACTUAL $41; its idle routine
; counts in $0340.

        .include "sixtyfour.inc"
        .include "request.inc"

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 1, start, 0, names, probe, take, work, 0, 0, "DISK1541"

        .segment "CODE"

start:
        clc
        rts

probe:
        cmp     #9
        beq     @no
        clc
        rts
@no:
        sec
        rts

take:
        sta     r0
        stx     r0+1
        lda     #$41
        ldy     #RQ_ACTUAL
        sta     (r0),y
        lda     r0
        ldx     r0+1
        jmp     io_reply

work:
        inc     $0340
        rts

names:  .byte   "1570", 0, "1541", 0, 0
