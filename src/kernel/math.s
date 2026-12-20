; Unsigned whole-number arithmetic: a byte times a byte, and 32 bits times
; and divided by 32 bits. The 32-bit ones take the first number in r0 and
; r1 (low byte first), the second in r2 and r3.

        .export mul8, mul32, div32
        .importzp r0, r2

        .segment "BSS"

factor: .res 1                  ; mul8's
low:    .res 1
high:   .res 4                  ; mul32's top half of the product
rest:   .res 4                  ; div32's remainder, while it is worked out
trial:  .res 3                  ; the remainder less the divisor, if it fits

        .segment "HICODE"

; ------------------------------------------------------------------------
; Multiplies two bytes.
;
; @param A  one factor
; @param X  the other
; @return A  the product's low byte
; @return X  its high byte
; ------------------------------------------------------------------------
mul8:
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

; ------------------------------------------------------------------------
; Multiplies the 32 bits in r0 and r1 by those in r2 and r3. The top half
; shifts right into r0 and r1 as their bits go out, so the product's low
; 32 bits end there.
;
; @return r0  the product's low 32 bits (r0 and r1)
; @return C   set when the product does not fit in 32 bits
; ------------------------------------------------------------------------
mul32:
        ldx     #3
        lda     #0
@clear:
        sta     high,x
        dex
        bpl     @clear
        ldx     #32
        lsr     r0 + 3
        ror     r0 + 2
        ror     r0 + 1
        ror     r0
@bit:
        bcc     @shift

        ; The carry out of this is the product's next bit, shifted in below.
        clc
        lda     high
        adc     r2
        sta     high
        lda     high + 1
        adc     r2 + 1
        sta     high + 1
        lda     high + 2
        adc     r2 + 2
        sta     high + 2
        lda     high + 3
        adc     r2 + 3
        sta     high + 3
@shift:
        ror     high + 3
        ror     high + 2
        ror     high + 1
        ror     high
        ror     r0 + 3
        ror     r0 + 2
        ror     r0 + 1
        ror     r0
        dex
        bne     @bit

        ; Any bit in the top half: too large.
        lda     high
        ora     high + 1
        ora     high + 2
        ora     high + 3
        cmp     #1
        rts

; ------------------------------------------------------------------------
; Divides the 32 bits in r0 and r1 by those in r2 and r3, by long
; division; the quotient's bits replace the dividend's as they shift out.
;
; @return r0  the quotient (r0 and r1)
; @return r2  the remainder (r2 and r3)
; @return C   set when the divisor is 0 (nothing changed)
; ------------------------------------------------------------------------
div32:
        lda     r2
        ora     r2 + 1
        ora     r2 + 2
        ora     r2 + 3
        bne     @divide
        sec
        rts

@divide:
        ldx     #3
        lda     #0
@clear:
        sta     rest,x
        dex
        bpl     @clear
        ldx     #32
@bit:
        asl     r0
        rol     r0 + 1
        rol     r0 + 2
        rol     r0 + 3
        rol     rest
        rol     rest + 1
        rol     rest + 2
        rol     rest + 3

        ; The remainder never outgrows 32 bits: it is at most the
        ; dividend's bits shifted in so far.
        sec
        lda     rest
        sbc     r2
        sta     trial
        lda     rest + 1
        sbc     r2 + 1
        sta     trial + 1
        lda     rest + 2
        sbc     r2 + 2
        sta     trial + 2
        lda     rest + 3
        sbc     r2 + 3
        bcc     @next
        sta     rest + 3
        lda     trial + 2
        sta     rest + 2
        lda     trial + 1
        sta     rest + 1
        lda     trial
        sta     rest
        inc     r0
@next:
        dex
        bne     @bit

        ldx     #3
@rest:
        lda     rest,x
        sta     r2,x
        dex
        bpl     @rest
        clc
        rts
