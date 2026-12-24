; An application with two segments for test_segments (segs.o65, joined by
; build.ps1): its data is what they work on.

        .include "sixtyfour.inc"

        .segment "TAG"

        APPLICATION 1, init, init, "SEGS"

        .segment "CODE"

init:   rts
        ; More than a block, so its segments are not in the first ones.
        .repeat 600, n
        .byte   <(n * n / 7 + n)
        .endrepeat

        .segment "DATA"

count:  .byte   5                       ; what the segments count in

        .segment "BSS"

        .res    40
