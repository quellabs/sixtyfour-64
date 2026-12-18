; Rectangles in signed 8-bit coordinates (docs/plan.md, "Step 2"): the
; logic of quellabs/c64's IntersectRect, UnionRect and IsRectEmpty, which
; is Turbo Vision's TRect, cut down to bytes. Each works on the rectangle
; r0 points to; r1 points to the other one.

        .include "rect.inc"

        .export rect_intersect, rect_union, rect_empty, rect_area, multiply
        .importzp r0, r1

        .segment "BSS"

factor: .res 1                  ; multiply's scratch
low:    .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Cuts (r0) down to where it overlaps (r1) (TRect::intersect). The result
; may be empty.
; ------------------------------------------------------------------------
rect_intersect:
        ldy     #RECT_AX
        jsr     larger_into
        ldy     #RECT_AY
        jsr     larger_into
        ldy     #RECT_BX
        jsr     smaller_into
        ldy     #RECT_BY
        jmp     smaller_into

; ------------------------------------------------------------------------
; Grows (r0) to hold (r1) as well (TRect::Union).
; ------------------------------------------------------------------------
rect_union:
        ldy     #RECT_AX
        jsr     smaller_into
        ldy     #RECT_AY
        jsr     smaller_into
        ldy     #RECT_BX
        jsr     larger_into
        ldy     #RECT_BY
        jmp     larger_into

; ------------------------------------------------------------------------
; Sets byte Y of (r0) to the larger of it and byte Y of (r1).
;
; @param Y  the byte
; ------------------------------------------------------------------------
larger_into:
        lda     (r1),y
        LESS_SIGNED {(r0),y}
        bmi     @keep
        lda     (r1),y
        sta     (r0),y
@keep:
        rts

; ------------------------------------------------------------------------
; Sets byte Y of (r0) to the smaller of it and byte Y of (r1).
;
; @param Y  the byte
; ------------------------------------------------------------------------
smaller_into:
        lda     (r0),y
        LESS_SIGNED {(r1),y}
        bmi     @keep
        lda     (r1),y
        sta     (r0),y
@keep:
        rts

; ------------------------------------------------------------------------
; Tells whether (r0) holds no cell (TRect::isEmpty).
;
; @return C  set when it is empty
; ------------------------------------------------------------------------
rect_empty:
        ldy     #RECT_AX
        lda     (r0),y
        ldy     #RECT_BX
        LESS_SIGNED {(r0),y}
        bpl     @empty
        ldy     #RECT_AY
        lda     (r0),y
        ldy     #RECT_BY
        LESS_SIGNED {(r0),y}
        bpl     @empty
        clc
        rts
@empty:
        sec
        rts

; ------------------------------------------------------------------------
; The number of cells in (r0), which must not be empty.
;
; @return A  the low byte
; @return X  the high byte
; ------------------------------------------------------------------------
rect_area:
        ldy     #RECT_BY
        lda     (r0),y
        ldy     #RECT_AY
        sec
        sbc     (r0),y
        tax
        ldy     #RECT_BX
        lda     (r0),y
        ldy     #RECT_AX
        sec
        sbc     (r0),y
        ; fall through

; ------------------------------------------------------------------------
; Multiplies two bytes, by shifting and adding.
;
; @param A  one factor
; @param X  the other
; @return A  the product's low byte
; @return X  its high byte
; ------------------------------------------------------------------------
multiply:
        sta     low
        stx     factor
        lda     #0
        ldx     #8
        lsr     low
@bit:
        bcc     @shift
        clc
        adc     factor
@shift:
        ror     a
        ror     low
        dex
        bne     @bit
        tax
        lda     low
        rts
