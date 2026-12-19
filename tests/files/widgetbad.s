; A widget for test_library that needs a library there is not.

        .include "sixtyfour.inc"

        .segment "TAG"

        WIDGET  1, 0, entries, "WIDGETBAD", "LIBONE", "MISSING"

        .segment "CODE"

entries:
        rts
