; A small application for test_o65: its tag, code calling nothing,
; constant data, data and bss, with addresses of each kind to fix.

        .include "sixtyfour.inc"

        .segment "TAG"

        TAG     KIND_APPLICATION, 1, 2, name, init, quit
        .word   0                       ; TAG_WIDGETS: none

; Right after the tag: the high bytes of msg + 0 to 255, so that some
; need the carry from their low bytes, wherever the data goes.
highs:
        .repeat 256, n
        .byte   >(msg + n)
        .endrepeat

        .segment "CODE"

; Gives the address of msg (a low and a high byte to fix, in the data).
init:
        lda     #<msg
        ldx     #>msg
        rts

; Counts in the bss and gives msg plus the count, and the high byte of an
; address in the data (fixed with its low byte's carry).
quit:
        inc     counter
        lda     msg
        clc
        adc     counter
        ldx     #>(msg + $F0)
        rts

        .segment "RODATA"

name:   .byte   "SAMPLE", 0

        .segment "DATA"

msg:    .byte   40
link:   .word   counter                 ; an address in the bss, in the data

        .segment "BSS"

counter: .res   1
