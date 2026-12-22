; A small application for test_o65: a bss long enough to be the loader's
; room after its data while that is unpacked, so none is cut off after.

        .include "sixtyfour.inc"

        .segment "TAG"

        APPLICATION 1, init, init, "BIGBSS"

        .segment "CODE"

init:
        lda     data
        ldx     room
        rts

        .segment "DATA"

data:   .byte   1, 2, 3

        .segment "BSS"

room:   .res    200
