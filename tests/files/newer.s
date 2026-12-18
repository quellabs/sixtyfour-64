; A file for test_o65 built for a jump table newer than the system's.

        .include "sixtyfour.inc"

        .segment "TAG"

        .byte   $43, $36, $34, $58, API_VERSION + 1, KIND_APPLICATION, 0, 1, 0
        .word   start, start, start

        .segment "CODE"

start:  rts
