; An extension for test_ext built before TAG_DRIVER (EXT_OLDEST), its
; name where TAG_DRIVER is now: refused.

        .include "sixtyfour.inc"

        .segment "TAG"

        .byte   $36, $34, EXT_OLDEST - 1, KIND_POINTER, 1, 0
        .word   0, 0, 0, 0, 0, 0, 0
        .byte   "OLD", 0

        .segment "CODE"

        rts
