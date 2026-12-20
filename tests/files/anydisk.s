; A storage extension for test_ext that takes any drive (no list, no
; probe), at a higher priority than DISK1541. Its requests are done at
; once, with RQ_ACTUAL $42; its idle routine counts in $0341.

        .include "sixtyfour.inc"
        .include "request.inc"

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 2, start, 0, 0, 0, take, work, 0, 0, "ANYDISK"

        .segment "CODE"

start:
        clc
        rts

take:
        sta     r0
        stx     r0+1
        lda     #$42
        ldy     #RQ_ACTUAL
        sta     (r0),y
        lda     r0
        ldx     r0+1
        jmp     io_reply

work:
        inc     $0341
        rts
