; A memory KEXT for test_ext, which NEEDY needs.

        .include "sixtyfour.inc"

        .segment "TAG"

        EXTENSION KIND_MEMORY, 1, 20, 0, 0, 0, 0, 0, 0, 0, 0, "LENDER"

        .segment "CODE"

        rts
