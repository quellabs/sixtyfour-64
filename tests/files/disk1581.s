; A storage extension for test_ext that only takes a 1581, which no
; drive in the test is: it must be given back. Its idle routine would
; count in $0342.

        .include "sixtyfour.inc"

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 3, start, 0, names, 0, 0, work, 0, 0, "DISK1581"

        .segment "CODE"

start:
        clc
        rts

work:
        inc     $0342
        rts

names:  .byte   "1581", 0, 0
