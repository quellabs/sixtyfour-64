; A file for test_o65 that does not start with a tag.

        .include "sixtyfour.inc"

        .segment "TAG"

        .byte   "NOPE", API_VERSION, KIND_APPLICATION, 0, 1, 0
        .word   start, start, start

        .segment "CODE"

start:  rts
