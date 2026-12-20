; Rectangles in signed 8-bit coordinates, as Turbo Vision's TRect cut
; down to bytes. Each works on (r0); r1 points to the other one.

        .include "rect.inc"

        .export rect_intersect, rect_union, rect_empty, rect_area
        .import mul8
        .importzp r0, r1

        .segment "CODE"

; ------------------------------------------------------------------------
; Cuts (r0) down to where it overlaps (r1) (TRect::intersect). The result
; may be empty.
; ------------------------------------------------------------------------
rect_intersect:
        ldy     #RECT_AX
        jsr     larger_pair             ; the top left
        ; fall through: the bottom right

; ------------------------------------------------------------------------
; Sets bytes Y and Y + 1 of (r0) to the smaller of them and the same of
; (r1). Moves Y on by 2.
;
; @param Y  the first byte
; ------------------------------------------------------------------------
smaller_pair:
        jsr     smaller_into
        ; fall through

; ------------------------------------------------------------------------
; Sets byte Y of (r0) to the smaller of it and byte Y of (r1). Moves Y on
; by 1.
;
; @param Y  the byte
; ------------------------------------------------------------------------
smaller_into:
        lda     (r0),y
        LESS_SIGNED {(r1),y}
        bmi     next_byte
        bpl     take_r1                 ; always

; ------------------------------------------------------------------------
; Grows (r0) to hold (r1) as well (TRect::Union).
; ------------------------------------------------------------------------
rect_union:
        ldy     #RECT_AX
        jsr     smaller_pair            ; the top left
        ; fall through: the bottom right

; ------------------------------------------------------------------------
; Sets bytes Y and Y + 1 of (r0) to the larger of them and the same of
; (r1). Moves Y on by 2.
;
; @param Y  the first byte
; ------------------------------------------------------------------------
larger_pair:
        jsr     larger_into
        ; fall through

; ------------------------------------------------------------------------
; Sets byte Y of (r0) to the larger of it and byte Y of (r1). Moves Y on
; by 1.
;
; @param Y  the byte
; ------------------------------------------------------------------------
larger_into:
        lda     (r1),y
        LESS_SIGNED {(r0),y}
        bmi     next_byte
take_r1:
        lda     (r1),y
        sta     (r0),y
next_byte:
        iny
        rts

; ------------------------------------------------------------------------
; Tells whether (r0) holds no cell (TRect::isEmpty).
;
; @return C  set when it is empty
; ------------------------------------------------------------------------
rect_empty:
        ldy     #RECT_AX
@axis:
        lda     (r0),y                  ; a's x, then its y
        iny
        iny
        LESS_SIGNED {(r0),y}            ; b's, two bytes on
        bpl     @empty
        dey                             ; a's y after the x; 2 after the y
        cpy     #RECT_AY
        beq     @axis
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
        jmp     mul8
