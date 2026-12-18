; A file for test_o65 built for a jump table newer than the system's.

        .include "sixtyfour.inc"

        .segment "TAG"

        .byte   $36, $34, API_VERSION + 1, KIND_APPLICATION, 1
        .word   start, start, 0
        .byte   "NEWER", 0

        .segment "CODE"

start:  rts
