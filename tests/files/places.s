; An application for test_o65's kept places (o65_table): more addresses
; in its text than the table's first 32 bytes hold, so it grows, and one
; more than 254 bytes past the one before, in the text and in the data.

        .include "sixtyfour.inc"

        .segment "TAG"

        APPLICATION 1, init, quit, "PLACES"

        .segment "CODE"

; 40 addresses in the text, then one 300 bytes on.
        .repeat 40
        .word   init
        .endrepeat
        .res    300
        .word   quit

init:
quit:
        rts

        .segment "DATA"

; Two addresses in the text, 600 bytes apart.
        .word   init
        .res    600
        .word   quit
