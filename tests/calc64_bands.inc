; For the tests of CALC64 (after its source): tells whether a band's block
; is still locked, which none is between events.

        .segment "CODE"

; ------------------------------------------------------------------------
; @return A  not 0 (Z clear) when a band is locked. Changes r2 and r3.
; ------------------------------------------------------------------------
t_locked:
        ldx     #BANDS - 1
@band:
        lda     band_hi,x
        beq     @next                   ; no handle
        sta     r3 + 1
        lda     band_lo,x
        sta     r3
        ldy     #MP_ADDRESS + 1         ; its block's header
        lda     (r3),y
        cmp     #MP_OUT
        beq     @next                   ; out: not locked
        sta     r2 + 1
        dey
        lda     (r3),y
        sec
        sbc     #HEADER
        sta     r2
        bcs     :+
        dec     r2 + 1
:       ldy     #H_FLAGS
        lda     (r2),y
        and     #BF_LOCKED
        bne     @done
@next:
        dex
        bpl     @band
        lda     #0
@done:
        rts
