; A placed file for test_placed, linked for $C800 (build.ps1): after its
; tag the address of its data and one in its bss; its data longer than a
; page, with an address in its text; its bss.

        .include "sixtyfour.inc"

        .segment "TAG"

        PLACED 1
        .word   picture, cleared + 1
name:   .byte   "ROOM"

        .segment "DATA"

picture:
        .word   name
        .repeat 300, n
        .byte   <(n * 7 + n / 16)
        .endrepeat

        .segment "BSS"

cleared: .res   5
