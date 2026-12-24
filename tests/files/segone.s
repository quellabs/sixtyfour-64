; Segment 1 of segcore.s: counts one up in the program's data, and keeps a
; count of its own calls.

        .include "sixtyfour.inc"

        .segment "TAG"

        SEGMENT 1, 1, entries

        .segment "CODE"

entries:
        jmp     count_up

; Gives the program's count in A, its own calls in X.
count_up:
        jsr     app_data
        ldy     #0
        lda     (r0),y
        clc
        adc     #1
        sta     (r0),y
        inc     calls
        ldx     calls
        rts
        ; More than a block.
        .repeat 400, n
        .byte   <(n * n / 5 + n)
        .endrepeat

        .segment "BSS"

calls:  .res    1
