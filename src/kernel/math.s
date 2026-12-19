; Whole-number arithmetic for the system and for programs, through the jump
; table: a byte times a byte, and 32 bits times and divided by 32 bits, by
; shifting and adding. The 32-bit ones work on the zero page's r0 to r3:
; the first number in r0 and r1 (four bytes, low first, from $02), the
; second in r2 and r3 (from $06). All are unsigned; a program that wants
; signs (the calculator) takes them off first and puts them back after.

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
; Multiplies the 32 bits in r0 and r1 by those in r2 and r3. The bits of
; the first go out to the right one by one; for each one that is set the
; second is added to the top half, and the top half shifts right into
; where the first was, so that the low 32 bits of the product end there.
;
; @return r0  the product's low 32 bits (r0 and r1)
; @return C   set when the product does not fit in 32 bits
; ------------------------------------------------------------------------
mul32:
        lda     #0
        sta     high
        sta     high + 1
        sta     high + 2
        sta     high + 3
        ldx     #32
        lsr     r0 + 3
        ror     r0 + 2
        ror     r0 + 1
        ror     r0
@bit:
        bcc     @shift
        jsr     add_second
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

        ; Any bit in the top half is a product too large.
        lda     high
        ora     high + 1
        ora     high + 2
        ora     high + 3
        cmp     #1
        rts

; ------------------------------------------------------------------------
; Adds the second number (r2, r3) to mul32's top half.
;
; @return C  the carry out of the top: the product's next bit
; ------------------------------------------------------------------------
add_second:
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
        rts

; ------------------------------------------------------------------------
; Divides the 32 bits in r0 and r1 by those in r2 and r3, long division
; one bit at a time: the dividend's bits shift into the remainder from
; the left, and where the divisor fits it is taken off and a 1 goes into
; the quotient, in the dividend's place.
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
        lda     #0
        sta     rest
        sta     rest + 1
        sta     rest + 2
        sta     rest + 3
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
        jsr     try_divisor
        dex
        bne     @bit

        ; The remainder goes where the divisor was.
        ldx     #3
@rest:
        lda     rest,x
        sta     r2,x
        dex
        bpl     @rest
        clc
        rts

; ------------------------------------------------------------------------
; Takes the divisor off the remainder if it fits, and then sets the
; quotient's new bit. The remainder never outgrows 32 bits: before a
; shift it is at most the dividend's bits shifted in so far.
; ------------------------------------------------------------------------
try_divisor:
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
        bcc     @done
        sta     rest + 3
        lda     trial + 2
        sta     rest + 2
        lda     trial + 1
        sta     rest + 1
        lda     trial
        sta     rest
        inc     r0
@done:
        rts
