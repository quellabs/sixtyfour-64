; A file for test_o65 built for a jump table older than the system runs
; (before API_OLDEST, when the kernel's table was numbered afresh).

        .include "sixtyfour.inc"

        .segment "TAG"

        .byte   $36, $34, API_OLDEST - 1, KIND_APPLICATION, 1
        .word   start, start, 0
        .byte   "OLDER", 0

        .segment "CODE"

start:  rts
