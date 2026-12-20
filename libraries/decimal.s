; The decimal library, DECIMAL (docs/spreadsheet.md, "Numbers: BCD
; decimal"): numbers of 12 decimal digits, added, subtracted, multiplied,
; divided and compared, read from text and written as text, as a pocket
; calculator does. How it is used is in sdk/decimal.inc.
;
; The work is done on unpacked numbers: a sign, an exponent of 16 bits
; and the digits. W holds a result while it is worked out: 26 digits, so
; that nothing is lost before it is rounded to 12; T and Q are two more
; of the same size. The 6510 adds and subtracts the digits itself in
; decimal mode (sed); multiplying is adding per digit, dividing is
; subtracting per digit, as by hand. Decimal mode is only ever on inside
; the routines that add and subtract (the system's interrupts clear it
; for themselves).
;
; As every library, it keeps nothing of a caller's between calls: each
; call sets up all it uses.

        .include "sixtyfour.inc"
        .include "decimal.inc"

        .export entries                 ; for the tests

REG             = 13            ; the bytes of W, T and Q: 26 digits
DIGITS          = 12            ; a number's digits
EXCESS          = 64            ; added to the exponent in byte 0

        .segment "TAG"

        LIBRARY 1, entries, "DECIMAL"

        .segment "CODE"

entries:
        jmp     add
        jmp     subtract
        jmp     multiply
        jmp     divide
        jmp     compare
        jmp     from_text
        jmp     to_text
        jmp     from_byte

        .segment "RODATA"

man_at:     .byte 0, DEC_SIZE   ; each operand's digits, in mans

        .segment "BSS"

; The two operands, unpacked: 0 the first, 1 the second.
signs:      .res 2              ; $80 when negative
exps_lo:    .res 2              ; the exponent, less EXCESS
exps_hi:    .res 2
mans:       .res 2 * DEC_SIZE   ; each one's 12 digits and a byte of 0

; The work registers, one after the other (clear_regs clears all three).
w:          .res REG
t:          .res REG
q:          .res REG
w_sign:     .res 1              ; W's sign ($80: negative)
w_lo:       .res 1              ; its exponent: W is 0.d1d2... times
w_hi:       .res 1              ; 10 to it

count:      .res 1              ; a loop's counter
digit:      .res 1              ; a digit being worked with
ndig:       .res 1              ; digits seen or kept
point:      .res 1              ; from_text: 1 once the point was read
seen:       .res 1              ; from_text: 1 once a digit was read
length:     .res 1              ; from_text: the characters read
exp_neg:    .res 1              ; from_text: the E exponent's sign
exp_val:    .res 1              ; from_text: its value
width:      .res 1              ; to_text: the most characters
neg_len:    .res 1              ; to_text: 1 when a - goes first
x_len:      .res 1              ; to_text: the length of E and exponent
keep_x:     .res 1              ; digit_w's

        .segment "CODE"

; ------------------------------------------------------------------------
; DEC_ADD: r0 + r1, into r2.
;
; @return C  set when it is too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
add:
        jsr     load_both
        jsr     add_core
        jmp     finish

; ------------------------------------------------------------------------
; DEC_SUBTRACT: r0 - r1, into r2: the first plus the second negated.
;
; @return C  set when it is too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
subtract:
        jsr     load_both
        jsr     negate_second
        jsr     add_core
        jmp     finish

; ------------------------------------------------------------------------
; DEC_COMPARE: r0 against r1, by the sign of their difference.
;
; @return A  0 when equal, 1 when r0 is greater, $FF when it is less
; ------------------------------------------------------------------------
compare:
        jsr     load_both
        jsr     negate_second
        jsr     add_core
        jsr     w_is_zero
        bcs     @equal
        lda     w_sign
        bmi     @less
        lda     #1
        clc
        rts
@less:
        lda     #$FF
        clc
        rts
@equal:
        lda     #0
        clc
        rts

; ------------------------------------------------------------------------
; Flips the second operand's sign.
; ------------------------------------------------------------------------
negate_second:
        lda     signs + 1
        eor     #$80
        sta     signs + 1
        rts

; ------------------------------------------------------------------------
; Adds the two operands into W, w_sign and the exponent, not yet
; rounded: the one with the smaller exponent is moved right to line up
; with the other, then their digits are added, or the smaller taken from
; the larger when the signs differ.
; ------------------------------------------------------------------------
add_core:
        ; A 0 adds nothing: the result is the other.
        lda     mans + DEC_SIZE
        bne     @second
        ldx     #0
        jmp     w_from_operand
@second:
        lda     mans
        bne     @both
        ldx     #1
        jmp     w_from_operand

@both:
        ; The first gets the larger exponent; the second moves right by
        ; the difference (26 digits at most: all of it gone).
        jsr     order
        jsr     clear_regs
        ldx     #DEC_SIZE
        jsr     w_from_man
        ldx     count
        beq     @lined_up
@shift:
        jsr     shift_right_w
        dec     count
        bne     @shift
@lined_up:
        jsr     w_to_t
        ldx     #0
        jsr     w_from_operand

        ; The same sign: the digits added, one more at the top if they
        ; carry. Signs that differ: the second taken from the first, and
        ; turned round when it was the larger.
        lda     signs
        cmp     signs + 1
        bne     @differ
        jsr     w_plus_t
        bcc     @done
        jsr     shift_right_w
        lda     w
        ora     #$10
        sta     w
        jmp     inc_exp
@differ:
        jsr     w_minus_t
        bcs     @done
        jsr     negate_w
        lda     w_sign
        eor     #$80
        sta     w_sign
@done:
        rts

; ------------------------------------------------------------------------
; Swaps the operands if the first has the smaller exponent, and puts
; the difference of the exponents in count (26 at most).
; ------------------------------------------------------------------------
order:
        ; The first's exponent less the second's, signed.
        sec
        lda     exps_lo
        sbc     exps_lo + 1
        lda     exps_hi
        sbc     exps_hi + 1
        bvc     @signed
        eor     #$80
@signed:
        bpl     @ordered
        jsr     swap

@ordered:
        sec
        lda     exps_lo
        sbc     exps_lo + 1
        sta     count
        lda     exps_hi
        sbc     exps_hi + 1
        bne     @far
        lda     count
        cmp     #2 * REG
        bcc     @done
@far:
        lda     #2 * REG
        sta     count
@done:
        rts

; ------------------------------------------------------------------------
; Swaps the two operands.
; ------------------------------------------------------------------------
swap:
        ldx     #DEC_SIZE - 1
@digits:
        lda     mans,x
        ldy     mans + DEC_SIZE,x
        sta     mans + DEC_SIZE,x
        tya
        sta     mans,x
        dex
        bpl     @digits

        lda     signs
        ldy     signs + 1
        sta     signs + 1
        sty     signs
        lda     exps_lo
        ldy     exps_lo + 1
        sta     exps_lo + 1
        sty     exps_lo
        lda     exps_hi
        ldy     exps_hi + 1
        sta     exps_hi + 1
        sty     exps_hi
        rts

; ------------------------------------------------------------------------
; DEC_MULTIPLY: r0 * r1, into r2. For each digit of the second, from the
; last, the first is added to W as often as the digit says, and W moves
; one digit right. The first goes in one digit right, so W never
; overflows; W is then a tenth of the product.
;
; @return C  set when it is too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
multiply:
        jsr     load_both
        lda     mans
        beq     zero_result
        lda     mans + DEC_SIZE
        beq     zero_result

        ; T: the first, one digit right.
        jsr     clear_regs
        ldx     #0
        jsr     w_from_man
        jsr     shift_right_w
        jsr     w_to_t
        jsr     clear_w

        lda     #DIGITS
        sta     count
@digit:
        ldx     count
        jsr     digit_of_second
        sta     digit
@times:
        lda     digit
        beq     @next
        jsr     w_plus_t
        dec     digit
        jmp     @times
@next:
        jsr     shift_right_w
        dec     count
        bne     @digit

        ; The signs give the sign; the exponents add, one more for the
        ; tenth.
        lda     signs
        eor     signs + 1
        sta     w_sign
        clc
        lda     exps_lo
        adc     exps_lo + 1
        sta     w_lo
        lda     exps_hi
        adc     exps_hi + 1
        sta     w_hi
        jsr     inc_exp
        jmp     finish

; ------------------------------------------------------------------------
; Writes 0 as the result.
;
; @return C  clear
; ------------------------------------------------------------------------
zero_result:
        jmp     store_zero

; ------------------------------------------------------------------------
; DEC_DIVIDE: r0 / r1, into r2, by long division: for each of 14 digits
; of the quotient, the divisor is taken from the rest as often as it
; goes, and the rest moves one digit left. Both go in one digit right,
; so the first digit is the quotient's units (it is below 10).
;
; @return C  set when the divisor is 0 (A = DEC_ERR_DIV0) or the result
;            too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
divide:
        jsr     load_both
        lda     mans + DEC_SIZE
        bne     @divisor
        lda     #DEC_ERR_DIV0
        sec
        rts
@divisor:
        lda     mans
        beq     zero_result

        ; T: the divisor; W: the first, the rest so far.
        jsr     clear_regs
        ldx     #DEC_SIZE
        jsr     w_from_man
        jsr     shift_right_w
        jsr     w_to_t
        jsr     clear_w
        ldx     #0
        jsr     w_from_man
        jsr     shift_right_w

        lda     #0
        sta     count
@digit:
        lda     #0
        sta     digit
@try:
        jsr     w_minus_t
        bcc     @back
        inc     digit
        jmp     @try
@back:
        jsr     w_plus_t
        ldx     count
        lda     digit
        jsr     put_q
        jsr     shift_left_w
        inc     count
        lda     count
        cmp     #DIGITS + 2
        bne     @digit

        ; The quotient into W: the units first, so one more in the
        ; exponent; the exponents subtract.
        jsr     q_to_w
        lda     signs
        eor     signs + 1
        sta     w_sign
        sec
        lda     exps_lo
        sbc     exps_lo + 1
        sta     w_lo
        lda     exps_hi
        sbc     exps_hi + 1
        sta     w_hi
        jsr     inc_exp
        jmp     finish

; ------------------------------------------------------------------------
; DEC_FROM_BYTE: a whole number 0-255, into r2: its three digits into W.
;
; @param A  the number
; ------------------------------------------------------------------------
from_byte:
        sta     digit
        jsr     clear_regs
        lda     #0
        sta     w_sign
        sta     w_hi
        lda     #3
        sta     w_lo

        ; The hundreds, the tens, and what is left: the units.
        lda     digit
        ldx     #0
@hundreds:
        cmp     #100
        bcc     @tens_from
        sbc     #100
        inx
        jmp     @hundreds
@tens_from:
        stx     count
        ldx     #0
@tens:
        cmp     #10
        bcc     @units
        sbc     #10
        inx
        jmp     @tens
@units:
        asl
        asl
        asl
        asl
        sta     w + 1
        stx     digit
        lda     count
        asl
        asl
        asl
        asl
        ora     digit
        sta     w
        jmp     finish

; ------------------------------------------------------------------------
; DEC_FROM_TEXT: the number a text starts with, into r2. Its digits go
; into Q, leading zeros left out; each digit before the point raises the
; exponent, each leading zero after it lowers it. An E is taken only
; with digits after it.
;
; @param r0  the text
; @return Y  the characters read
; @return C  set when there is no number (A = DEC_ERR_SYNTAX) or it is
;            too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
from_text:
        jsr     clear_regs
        lda     #0
        sta     w_sign
        sta     w_lo
        sta     w_hi
        sta     seen
        sta     point
        sta     ndig

        ; A sign.
        ldy     #0
        lda     (r0),y
        cmp     #'-'
        bne     @plus
        lda     #$80
        sta     w_sign
        iny
        jmp     @digits
@plus:
        cmp     #'+'
        bne     @digits
        iny

@digits:
        lda     (r0),y
        cmp     #'.'
        bne     @digit
        lda     point
        bne     @end
        inc     point
        iny
        jmp     @digits
@digit:
        sec
        sbc     #'0'
        cmp     #10
        bcs     @end
        sta     digit
        lda     #1
        sta     seen
        jsr     take_digit
        iny
        jmp     @digits

@end:
        lda     seen
        bne     @number
        lda     #DEC_ERR_SYNTAX
        sec
        rts
@number:
        sty     length
        jsr     read_exponent
        jsr     q_to_w
        jsr     finish
        ldy     length
        rts

; ------------------------------------------------------------------------
; Takes one digit of the number being read (from_text): a leading zero
; only moves the exponent; any other is kept in Q, up to 26 of them.
; Keeps Y.
;
; @param digit  the digit
; ------------------------------------------------------------------------
take_digit:
        lda     ndig
        bne     @keep
        lda     digit
        bne     @keep

        ; A leading zero after the point makes the number smaller.
        lda     point
        beq     @done
        jmp     dec_exp

@keep:
        lda     ndig
        cmp     #2 * REG
        bcs     @counted
        tax
        lda     digit
        jsr     put_q
        inc     ndig
@counted:
        lda     point
        bne     @done
        jmp     inc_exp
@done:
        rts

; ------------------------------------------------------------------------
; Reads an E and its exponent, if one follows (from_text), and adds it
; to W's; without digits after it, the E is not the number's. An
; exponent over 200 counts as 200 (it is too large either way).
;
; @param Y  where the number's digits ended
; @return length  past the exponent, when there was one
; ------------------------------------------------------------------------
read_exponent:
        lda     (r0),y
        cmp     #'E'
        beq     @e
        cmp     #'e'
        beq     @e
        rts
@e:
        iny
        lda     #0
        sta     exp_neg
        sta     exp_val
        sta     seen
        lda     (r0),y
        cmp     #'-'
        bne     @plus
        inc     exp_neg
        iny
        jmp     @digits
@plus:
        cmp     #'+'
        bne     @digits
        iny

@digits:
        lda     (r0),y
        sec
        sbc     #'0'
        cmp     #10
        bcs     @end
        sta     digit
        lda     #1
        sta     seen
        lda     exp_val
        cmp     #20
        bcs     @cap
        asl                             ; exp_val * 10 + digit
        sta     exp_val
        asl
        asl
        clc
        adc     exp_val
        adc     digit
        sta     exp_val
        iny
        jmp     @digits
@cap:
        lda     #200
        sta     exp_val
        iny
        jmp     @digits

@end:
        lda     seen
        beq     @done
        sty     length
        lda     exp_neg
        bne     @lower
        clc
        lda     w_lo
        adc     exp_val
        sta     w_lo
        lda     w_hi
        adc     #0
        sta     w_hi
        rts
@lower:
        sec
        lda     w_lo
        sbc     exp_val
        sta     w_lo
        lda     w_hi
        sbc     #0
        sta     w_hi
@done:
        rts

; ------------------------------------------------------------------------
; DEC_TO_TEXT: a number as text, in at most the characters given: as it
; is when that fits; else rounded to the digits that fit, with the
; point; else with an exponent (1.5E12).
;
; @param r0  the number
; @param r1  where the text goes (the characters, then 0)
; @param A   the most characters
; @return Y  the text's length
; @return C  set when it cannot fit (A = DEC_ERR_WIDTH)
; ------------------------------------------------------------------------
to_text:
        sta     width
        jsr     text_setup
        lda     mans
        bne     @number
        lda     width
        beq     no_room
        ldy     #0
        lda     #'0'
        jsr     emit
        jmp     text_end

@number:
        ; As it is, if it fits.
        jsr     count_digits
        jsr     plain_length
        cmp     width
        beq     @plain
        bcs     @round
@plain:
        jmp     write_plain

@round:
        ; Fewer digits after the point; then with an exponent.
        jsr     fewer_decimals
        bcs     @exponent
        jmp     write_plain
@exponent:
        jmp     with_exponent

; ------------------------------------------------------------------------
; Says that the number does not fit.
;
; @return C  set, A = DEC_ERR_WIDTH
; ------------------------------------------------------------------------
no_room:
        lda     #DEC_ERR_WIDTH
        sec
        rts

; ------------------------------------------------------------------------
; Unpacks to_text's number into W: its digits, its sign, its exponent
; (as a signed byte in w_lo), and the room its sign takes.
; ------------------------------------------------------------------------
text_setup:
        lda     r0
        sta     r3
        lda     r0 + 1
        sta     r3 + 1
        ldx     #0
        jsr     unpack
        jsr     clear_regs
        ldx     #0
        jsr     w_from_operand
        lda     #0
        sta     neg_len
        lda     w_sign
        beq     @done
        inc     neg_len
@done:
        rts

; ------------------------------------------------------------------------
; Rounds the number to the digits that fit before and after the point,
; when its whole part fits: as many after the point as there is room for
; (none, if that is all), or, below 1, after its leading zeros.
;
; @return C  set when it does not fit that way
; ------------------------------------------------------------------------
fewer_decimals:
        lda     w_lo
        beq     @small
        bmi     @small

        ; Its whole part, and the sign, must fit; a point and decimals
        ; if there is room left for both.
        clc
        adc     neg_len
        cmp     width
        beq     @whole
        bcs     @no
        lda     width
        sec
        sbc     neg_len
        sbc     #1
        jmp     @round
@whole:
        lda     w_lo
        jmp     @round

@small:
        ; "0." and its leading zeros, then at least one digit.
        lda     width
        sec
        sbc     neg_len
        sbc     #2
        clc
        adc     w_lo
        beq     @no
        bmi     @no

@round:
        sta     digit
        jsr     round_to
        jsr     count_digits
        jsr     plain_length
        cmp     width
        beq     @fits
        bcs     @no
@fits:
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Writes the number with an exponent: its first digit, a point and as
; many more as fit, E, and the exponent (one less than W's, as a digit
; comes before the point).
;
; @return as to_text
; ------------------------------------------------------------------------
with_exponent:
        ; The room the digits have.
        jsr     exponent_length
        lda     width
        sec
        sbc     neg_len
        sbc     x_len
        beq     @no
        bmi     @no
        cmp     #3
        bcs     @point
        lda     #1                      ; no room for a point and a digit
        bne     @round
@point:
        sec
        sbc     #1
@round:
        sta     digit
        jsr     round_to
        jsr     count_digits

        ; Rounding may have made the exponent longer: check again.
        jsr     exponent_length
        lda     ndig
        cmp     #2
        bcc     @one
        adc     #0                      ; the point (C is set)
@one:
        clc
        adc     neg_len
        adc     x_len
        cmp     width
        beq     @write
        bcs     @no
@write:
        jmp     write_exponent
@no:
        jmp     no_room

; ------------------------------------------------------------------------
; Works out the length of the exponent's part: E, a - when it is below
; 0, and its one or two digits.
;
; @return x_len  the length
; ------------------------------------------------------------------------
exponent_length:
        lda     #2
        sta     x_len
        ldx     w_lo
        dex
        txa
        bpl     @positive
        inc     x_len
        eor     #$FF
        clc
        adc     #1
@positive:
        cmp     #10
        bcc     @done
        inc     x_len
@done:
        rts

; ------------------------------------------------------------------------
; Works out the length the number has written as it is: its sign, then
; the digits and the zeros to the point, or "0." and the leading zeros.
;
; @param ndig  its digits
; @return A    the length
; ------------------------------------------------------------------------
plain_length:
        lda     w_lo
        beq     @small
        bmi     @small

        ; Whole: its digits to the point, and the rest after it.
        cmp     ndig
        bcs     @whole
        lda     ndig
        clc
        adc     #1
        jmp     @sign
@whole:
        lda     w_lo
        jmp     @sign

@small:
        ; "0.", the leading zeros, the digits.
        lda     ndig
        clc
        adc     #2
        sec
        sbc     w_lo
@sign:
        clc
        adc     neg_len
        rts

; ------------------------------------------------------------------------
; Writes the number as it is: its sign, its digits with the point where
; it falls (zeros up to the point when the digits end before it), or
; "0.", its leading zeros and its digits.
;
; @return as to_text
; ------------------------------------------------------------------------
write_plain:
        ldy     #0
        jsr     write_sign
        lda     w_lo
        beq     @small
        bmi     @small

        ; Whole digits, then the point, then the rest.
        ldx     #1
@whole:
        cpx     ndig
        beq     @digit
        bcc     @digit
        lda     #'0'
        jsr     emit
        jmp     @next
@digit:
        jsr     emit_digit
@next:
        cpx     w_lo
        beq     @point
        inx
        jmp     @whole
@point:
        cpx     ndig
        bcs     @end
        lda     #'.'
        jsr     emit
        inx
        jsr     emit_digits
        jmp     text_end

@small:
        lda     #'0'
        jsr     emit
        lda     #'.'
        jsr     emit
        lda     w_lo
        beq     @digits
        eor     #$FF                    ; its leading zeros: -w_lo
        clc
        adc     #1
        sta     count
@zero:
        lda     #'0'
        jsr     emit
        dec     count
        bne     @zero
@digits:
        ldx     #1
        jsr     emit_digits
@end:
        jmp     text_end

; ------------------------------------------------------------------------
; Writes the number with an exponent: its sign, its first digit, the
; point and the rest when there are more, E and the exponent.
;
; @return as to_text
; ------------------------------------------------------------------------
write_exponent:
        ldy     #0
        jsr     write_sign
        ldx     #1
        jsr     emit_digit
        lda     ndig
        cmp     #2
        bcc     @e
        lda     #'.'
        jsr     emit
        ldx     #2
        jsr     emit_digits

@e:
        lda     #'E'
        jsr     emit
        ldx     w_lo
        dex
        txa
        bpl     @positive
        pha
        lda     #'-'
        jsr     emit
        pla
        eor     #$FF
        clc
        adc     #1
@positive:
        ; Its tens, if any, and its units.
        ldx     #0
@tens:
        cmp     #10
        bcc     @units
        sbc     #10
        inx
        jmp     @tens
@units:
        pha
        txa
        beq     @no_tens
        ora     #'0'
        jsr     emit
@no_tens:
        pla
        ora     #'0'
        jsr     emit
        jmp     text_end

; ------------------------------------------------------------------------
; Writes a - when the number is negative.
;
; @param Y  where in the text
; @return Y  past it
; ------------------------------------------------------------------------
write_sign:
        lda     w_sign
        beq     @done
        lda     #'-'
        jmp     emit
@done:
        rts

; ------------------------------------------------------------------------
; Writes the digits from one on to the last kept (ndig).
;
; @param X  the first, counted from 1
; @param Y  where in the text
; @return Y  past them
; ------------------------------------------------------------------------
emit_digits:
        cpx     ndig
        beq     @digit
        bcs     @done
@digit:
        jsr     emit_digit
        inx
        jmp     emit_digits
@done:
        rts

; ------------------------------------------------------------------------
; Writes one of W's digits. Keeps X.
;
; @param X  the digit, counted from 1
; @param Y  where in the text
; @return Y  past it
; ------------------------------------------------------------------------
emit_digit:
        jsr     digit_w
        ora     #'0'
        ; fall through

; ------------------------------------------------------------------------
; Writes a character of the text. Keeps X.
;
; @param A  the character
; @param Y  where in the text
; @return Y  past it
; ------------------------------------------------------------------------
emit:
        sta     (r1),y
        iny
        rts

; ------------------------------------------------------------------------
; Ends the text with a 0, not counted.
;
; @param Y  its length
; @return C  clear
; ------------------------------------------------------------------------
text_end:
        lda     #0
        sta     (r1),y
        clc
        rts

; ------------------------------------------------------------------------
; Counts W's digits up to its last one that is not 0 (W is not 0).
;
; @return ndig  how many
; ------------------------------------------------------------------------
count_digits:
        ldx     #DIGITS
@digit:
        jsr     digit_w
        bne     @done
        dex
        bne     @digit
@done:
        stx     ndig
        rts

; ------------------------------------------------------------------------
; Rounds W to a number of digits, half away from zero: the digits after
; them become 0, and when the first of those was 5 or more the last kept
; goes up by one, which may carry to the top (999 to 1000: the exponent
; goes up).
;
; @param digit  the digits kept, from 1
; ------------------------------------------------------------------------
round_to:
        lda     digit
        cmp     ndig
        bcs     @done

        ; The first digit dropped says which way.
        tax
        inx
        jsr     digit_w
        pha
@clear:
        jsr     clear_digit_w
        inx
        cpx     #DIGITS + 1
        bcc     @clear
        pla
        cmp     #5
        bcc     @done

        ; Up by one in the last digit kept.
        lda     digit
        sec
        sbc     #1
        lsr
        tax
        lda     #$10
        bcc     @add
        lda     #$01
@add:
        jsr     w_add_at
        bcc     @done
        lda     #$10
        sta     w
        inc     w_lo
@done:
        rts

; ------------------------------------------------------------------------
; Gives one of W's digits. Keeps X and Y.
;
; @param X  the digit, counted from 1
; @return A  its value; Z set when 0
; ------------------------------------------------------------------------
digit_w:
        stx     keep_x
        dex
        txa
        lsr
        tax
        lda     w,x
        bcs     @low
        lsr
        lsr
        lsr
        lsr
        ldx     keep_x
        cmp     #0
        rts
@low:
        and     #$0F
        ldx     keep_x
        cmp     #0
        rts

; ------------------------------------------------------------------------
; Sets one of W's digits to 0. Keeps X and Y.
;
; @param X  the digit, counted from 1
; ------------------------------------------------------------------------
clear_digit_w:
        stx     keep_x
        dex
        txa
        lsr
        tax
        lda     #$0F
        bcc     @high
        lda     #$F0
@high:
        and     w,x
        sta     w,x
        ldx     keep_x
        rts

; ------------------------------------------------------------------------
; Adds to one of W's bytes, carrying up to the first. Keeps Y.
;
; @param A  what to add, in BCD
; @param X  the byte
; @return C  set when it carried out of the top
; ------------------------------------------------------------------------
w_add_at:
        sed
        clc
        adc     w,x
        sta     w,x
@carry:
        dex
        bmi     @done
        lda     w,x
        adc     #0
        sta     w,x
        jmp     @carry
@done:
        cld
        rts

; ------------------------------------------------------------------------
; Gives one of the second operand's digits.
;
; @param X  the digit, counted from 1
; @return A  its value
; ------------------------------------------------------------------------
digit_of_second:
        dex
        txa
        lsr
        tax
        lda     mans + DEC_SIZE,x
        bcs     @low
        lsr
        lsr
        lsr
        lsr
        rts
@low:
        and     #$0F
        rts

; ------------------------------------------------------------------------
; Puts a digit into Q (which was 0 there).
;
; @param A  the digit
; @param X  where, counted from 0
; ------------------------------------------------------------------------
put_q:
        sta     digit
        txa
        lsr
        tax
        lda     digit
        bcs     @low
        asl
        asl
        asl
        asl
@low:
        ora     q,x
        sta     q,x
        rts

; ------------------------------------------------------------------------
; Rounds W to 12 digits after moving its first digit that is not 0 to
; the top, and writes it to r2: or 0, when it is 0 or too small to hold.
;
; @return C  set when it is too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
finish:
        jsr     w_is_zero
        bcs     store_zero
@normal:
        lda     w
        cmp     #$10
        bcs     @round
        jsr     shift_left_w
        jsr     dec_exp
        jmp     @normal

@round:
        ; The 13th digit says which way.
        lda     w + DIGITS / 2
        cmp     #$50
        bcc     @range
        ldx     #DIGITS / 2 - 1
        lda     #$01
        jsr     w_add_at
        bcc     @range
        lda     #$10
        sta     w
        jsr     inc_exp

@range:
        ; The exponent from -64 to 63.
        lda     w_hi
        bmi     @below
        bne     @over
        lda     w_lo
        cmp     #EXCESS
        bcs     @over
        bcc     store_w
@below:
        cmp     #$FF
        bne     store_zero
        lda     w_lo
        cmp     #$100 - EXCESS
        bcc     store_zero
        bcs     store_w
@over:
        lda     #DEC_ERR_OVER
        sec
        rts

; ------------------------------------------------------------------------
; Writes W, rounded and with its exponent in range, to r2.
;
; @return C  clear
; ------------------------------------------------------------------------
store_w:
        lda     w_lo
        clc
        adc     #EXCESS
        ora     w_sign
        ldy     #0
        sta     (r2),y
@digits:
        lda     w,y
        iny
        sta     (r2),y
        cpy     #DEC_SIZE - 1
        bne     @digits
        clc
        rts

; ------------------------------------------------------------------------
; Writes 0 to r2.
;
; @return C  clear
; ------------------------------------------------------------------------
store_zero:
        lda     #0
        ldy     #DEC_SIZE - 1
@byte:
        sta     (r2),y
        dey
        bpl     @byte
        clc
        rts

; ------------------------------------------------------------------------
; Unpacks r0 into the first operand and r1 into the second.
; ------------------------------------------------------------------------
load_both:
        lda     r0
        sta     r3
        lda     r0 + 1
        sta     r3 + 1
        ldx     #0
        jsr     unpack
        lda     r1
        sta     r3
        lda     r1 + 1
        sta     r3 + 1
        ldx     #1
        ; fall through

; ------------------------------------------------------------------------
; Unpacks a number into an operand: its sign, its exponent less EXCESS
; (16 bits) and its digits.
;
; @param r3  the number
; @param X   the operand: 0 or 1
; ------------------------------------------------------------------------
unpack:
        ldy     #0
        lda     (r3),y
        and     #$80
        sta     signs,x
        lda     (r3),y
        and     #$7F
        sec
        sbc     #EXCESS
        sta     exps_lo,x
        lda     #0
        sbc     #0
        sta     exps_hi,x

        lda     man_at,x
        tax
        ldy     #1
@digits:
        lda     (r3),y
        sta     mans,x
        inx
        iny
        cpy     #DEC_SIZE
        bne     @digits
        lda     #0
        sta     mans,x
        rts

; ------------------------------------------------------------------------
; Makes W an operand: its digits, sign and exponent (the rest of W 0).
;
; @param X  the operand: 0 or 1
; ------------------------------------------------------------------------
w_from_operand:
        lda     signs,x
        sta     w_sign
        lda     exps_lo,x
        sta     w_lo
        lda     exps_hi,x
        sta     w_hi
        txa
        pha
        jsr     clear_w
        pla
        tax
        lda     man_at,x
        tax
        ; fall through

; ------------------------------------------------------------------------
; Puts an operand's digits at the top of W.
;
; @param X  where they are in mans
; ------------------------------------------------------------------------
w_from_man:
        ldy     #0
@digits:
        lda     mans,x
        sta     w,y
        inx
        iny
        cpy     #DEC_SIZE
        bne     @digits
        rts

; ------------------------------------------------------------------------
; Clears W, T and Q.
; ------------------------------------------------------------------------
clear_regs:
        ldx     #3 * REG - 1
        bne     clear

; ------------------------------------------------------------------------
; Clears W.
; ------------------------------------------------------------------------
clear_w:
        ldx     #REG - 1
clear:
        lda     #0
@byte:
        sta     w,x
        dex
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Copies W into T.
; ------------------------------------------------------------------------
w_to_t:
        ldx     #REG - 1
@byte:
        lda     w,x
        sta     t,x
        dex
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Copies Q into W.
; ------------------------------------------------------------------------
q_to_w:
        ldx     #REG - 1
@byte:
        lda     q,x
        sta     w,x
        dex
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Says whether W is 0.
;
; @return C  set when it is
; ------------------------------------------------------------------------
w_is_zero:
        ldx     #REG - 1
@byte:
        lda     w,x
        bne     @not
        dex
        bpl     @byte
        sec
        rts
@not:
        clc
        rts

; ------------------------------------------------------------------------
; W + T, into W.
;
; @return C  set when it carried out of the top
; ------------------------------------------------------------------------
w_plus_t:
        sed
        clc
        ldx     #REG - 1
@byte:
        lda     w,x
        adc     t,x
        sta     w,x
        dex
        bpl     @byte
        cld
        rts

; ------------------------------------------------------------------------
; W - T, into W.
;
; @return C  clear when T was the larger (W then T's complement)
; ------------------------------------------------------------------------
w_minus_t:
        sed
        sec
        ldx     #REG - 1
@byte:
        lda     w,x
        sbc     t,x
        sta     w,x
        dex
        bpl     @byte
        cld
        rts

; ------------------------------------------------------------------------
; 0 - W, into W: a complement turned back into its size.
; ------------------------------------------------------------------------
negate_w:
        sed
        sec
        ldx     #REG - 1
@byte:
        lda     #0
        sbc     w,x
        sta     w,x
        dex
        bpl     @byte
        cld
        rts

; ------------------------------------------------------------------------
; Moves W one digit right (a tenth). Keeps X.
; ------------------------------------------------------------------------
shift_right_w:
        ldy     #4
@bit:
        lsr     w
    .repeat REG - 1, i
        ror     w + 1 + i
    .endrep
        dey
        bne     @bit
        rts

; ------------------------------------------------------------------------
; Moves W one digit left (ten times). Keeps X.
; ------------------------------------------------------------------------
shift_left_w:
        ldy     #4
@bit:
        asl     w + REG - 1
    .repeat REG - 1, i
        rol     w + REG - 2 - i
    .endrep
        dey
        bne     @bit
        rts

; ------------------------------------------------------------------------
; Raises W's exponent by one.
; ------------------------------------------------------------------------
inc_exp:
        inc     w_lo
        bne     @done
        inc     w_hi
@done:
        rts

; ------------------------------------------------------------------------
; Lowers W's exponent by one.
; ------------------------------------------------------------------------
dec_exp:
        lda     w_lo
        bne     @low
        dec     w_hi
@low:
        dec     w_lo
        rts
