; Segment 2 of segcore.s: gives the program's count, and needs LIBONE.

        .include "sixtyfour.inc"

        .segment "TAG"

        SEGMENT 2, 1, entries, "LIBONE"

        .segment "CODE"

entries:
        jmp     count

; Gives the program's count in A, $22 in X.
count:
        jsr     app_data
        ldy     #0
        lda     (r0),y
        ldx     #$22
        rts
