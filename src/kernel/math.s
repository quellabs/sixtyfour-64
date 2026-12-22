; Unsigned whole-number arithmetic: a byte times a byte, and 32 bits times
; and divided by 32 bits. The 32-bit ones take the first number in r0 and
; r1 (low byte first), the second in r2 and r3.

        .export mul8, mul32, div32
        .importzp r0, r2

        .segment "BSS"

factor: .res 1                  ; mul8's
low:    .res 1
high:                           ; mul32's top half of the product
rest:   .res 4                  ; div32's remainder, while it is worked out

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
; Changes X and Y.
; ------------------------------------------------------------------------
mul32:
        jsr     clear_high              ; C clear
        ldy     #32 + 1                 ; a first round that only shifts r0
        bcc     @shift                  ; always
@bit:
        bcc     @shift

        ; The carry out of this is the product's next bit, shifted in below.
        ldx     #<-4
        clc
@add:
        lda     high + 4 - $100,x
        adc     r2 + 4,x                ; r2 to r2 + 3: X wraps in page 0
        sta     high + 4 - $100,x
        inx
        bne     @add
@shift:
        ldx     #3
@high:
        ror     high,x
        dex
        bpl     @high
        ldx     #3
@low:
        ror     r0,x
        dex
        bpl     @low
        dey
        bne     @bit

        ; Any bit in the top half: too large.
        ldx     #3
        lda     #0
@top:
        ora     high,x
        dex
        bpl     @top
        cmp     #1
        rts

; ------------------------------------------------------------------------
; Clears mul32's top half (div32's remainder).
;
; @return X  $FF; C clear
; ------------------------------------------------------------------------
clear_high:
        clc
        ldx     #3
        lda     #0
@clear:
        sta     high,x
        dex
        bpl     @clear
        rts

; ------------------------------------------------------------------------
; Divides the 32 bits in r0 and r1 by those in r2 and r3, by long
; division; the quotient's bits replace the dividend's as they shift out.
;
; @return r0  the quotient (r0 and r1)
; @return r2  the remainder (r2 and r3)
; @return C   set when the divisor is 0 (nothing changed)
; Changes X and Y.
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
        jsr     clear_high              ; rest 0
        ldy     #32
@bit:
        asl     r0
        rol     r0 + 1
        rol     r0 + 2
        rol     r0 + 3
        ldx     #<-4
@shift:
        rol     rest + 4 - $100,x
        inx
        bne     @shift

        ; The remainder never outgrows 32 bits: it is at most the
        ; dividend's bits shifted in so far. When it is at least the
        ; divisor (compared from the top byte down), the divisor comes
        ; off it and the quotient's bit is 1.
        ldx     #3
@compare:
        lda     rest,x
        cmp     r2,x
        bne     @compared
        dex
        bpl     @compare                ; all equal: C set
@compared:
        bcc     @next
        ldx     #<-4
@subtract:                              ; C set
        lda     rest + 4 - $100,x
        sbc     r2 + 4,x                ; r2 to r2 + 3: X wraps in page 0
        sta     rest + 4 - $100,x
        inx
        bne     @subtract
        inc     r0
@next:
        dey
        bne     @bit

        ldx     #3
@rest:
        lda     rest,x
        sta     r2,x
        dex
        bpl     @rest
        clc
        rts
