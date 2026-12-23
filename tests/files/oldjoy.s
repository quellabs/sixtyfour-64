; An older JOY extension for test_ext (version 0): JOY.KXT (version 1)
; must win over it, whichever is loaded first. It has no routines.

        .include "sixtyfour.inc"

        .segment "TAG"

        EXTENSION KIND_POINTER, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, "JOY"

        .segment "CODE"

        rts
