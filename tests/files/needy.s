; An extension for test_ext that needs a memory KEXT (TAG_NEEDS).

        .include "sixtyfour.inc"

        .segment "TAG"

        EXTENSION KIND_CLOCK, 1, 0, KIND_MEMORY, 0, 0, 0, 0, 0, 0, 0, "NEEDY"

        .segment "CODE"

        rts
