; A file for test_o65 that does not start with a tag.

        .include "sixtyfour.inc"

        .segment "TAG"

        .byte   "NO", API_VERSION, KIND_APPLICATION, 1
        .word   start, start, 0
        .byte   "NOTAG", 0

        .segment "CODE"

start:  rts
