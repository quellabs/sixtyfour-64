; An extension for test_ext whose hardware is never there: its probe
; declines, so it is given back as it is loaded.

        .include "sixtyfour.inc"

        .segment "TAG"

        EXTENSION KIND_CLOCK, 1, 0, 0, 0, 0, probe, 0, 0, 0, 0, "ABSENT"

        .segment "CODE"

probe:  sec
        rts
