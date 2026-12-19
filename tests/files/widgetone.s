; A widget for test_library: one class table, one entry giving $5A17,
; and LIBONE needed.

        .include "sixtyfour.inc"

        .segment "TAG"

        WIDGET  1, classes, entries, "WIDGETONE", "LIBONE"

        .segment "CODE"

entries:
        jmp     first

; Gives $5A17.
first:
        lda     #$17
        ldx     #$5A
        rts

        .segment "RODATA"

classes:
        .word   first, first, first, first, first, first
