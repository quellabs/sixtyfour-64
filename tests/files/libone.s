; A plain library for test_library: no class tables, one entry that gives
; $4C1B, a bss, and nothing it needs. The tests load it packed (libone_p.o65).

        .include "sixtyfour.inc"

        .segment "TAG"

        LIBRARY 1, entries, "LIBONE"

        .segment "BSS"

        .res    300                     ; to be purged with it

        .segment "CODE"

entries:
        jmp     first

; Gives $4C1B.
first:
        lda     #$1B
        ldx     #$4C
        rts
