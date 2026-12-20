; The decimal library, DECIMAL: 12-digit BCD numbers, added, subtracted,
; multiplied, divided, compared, read from and written as text. Its use is
; described in sdk/decimal.inc.
;
; The work is done on unpacked numbers: a sign, a 16-bit exponent and the
; digits. W holds a result while it is worked out, with 26 digits so that
; nothing is lost before rounding to 12; T and Q are the same size. The
; 6510's decimal mode adds and subtracts the digits; multiplying and
; dividing are done digit by digit, as by hand. Decimal mode is only on
; inside the short loops that add or subtract digits (the interrupts
; clear it for themselves). Nothing of a caller's is kept between calls.

        .include "sixtyfour.inc"
        .include "decimal.inc"

        .export entries                 ; for the tests

REG             = 13            ; the bytes of W, T and Q: 26 digits
DIGITS          = 12            ; a number's digits
EXCESS          = 64            ; added to the exponent in byte 0
OPND            = 3 + DEC_SIZE  ; an operand's bytes, unpacked

        .assert ('E' | $20) = 'e', error, "read_exponent needs E and e a bit apart"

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

        .segment "BSS"

; W's sign and exponent, W, T and Q, and the counts that start from 0:
; clear_regs clears them all, clear_w the sign, the exponent and W.
w_sign:     .res 1              ; W's sign ($80: negative)
w_lo:       .res 1              ; its exponent: W is 0.d1d2... times
w_hi:       .res 1              ; 10 to it
w:          .res REG
t:          .res REG
q:          .res REG
count:      .res 1              ; a loop's counter
ndig:       .res 1              ; digits seen or kept
point:      .res 1              ; from_text: 1 once the point was read
seen:       .res 1              ; from_text: 1 once a digit was read;
                                ; then where the E's digits start
exp_val:    .res 1              ; from_text: the E exponent's value
cleared:

; The two operands, unpacked as W's sign, exponent and first digits are:
; the first, then the second OPND bytes on. unpack and w_from_operand
; take them, and W, by their place from w_sign.
signs:      .res 1              ; $80 when negative
exps_lo:    .res 1              ; the exponent, less EXCESS
exps_hi:    .res 1
mans:       .res DEC_SIZE       ; the 12 digits and a byte of 0
            .res OPND           ; the second

FIRST           = signs - w_sign
SECOND          = FIRST + OPND
SECOND_AT       = 2 * (mans + OPND - w) ; digit_w finds the second's digits
                                        ; from SECOND_AT + 1 on

digit:      .res 1              ; a digit being worked with
exp_neg:    .res 1              ; from_text: bit 7 the E exponent's sign
length:     .res 1              ; from_text: the characters read
width:      .res 1              ; to_text: the most characters
neg_len:    .res 1              ; to_text: 1 when a - goes first
x_len:      .res 1              ; to_text: the length of E and exponent
keep_x:     .res 1              ; digit_w's and round_to's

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
; DEC_SUBTRACT: r0 - r1, into r2.
;
; @return C  set when it is too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
subtract:
        jsr     difference
        jmp     finish

; ------------------------------------------------------------------------
; DEC_COMPARE: r0 against r1, by the sign of their difference.
;
; @return A  0 when equal, 1 when r0 is greater, $FF when it is less
; ------------------------------------------------------------------------
compare:
        jsr     difference
        jsr     w_is_zero
        beq     @done                   ; A = 0
        lda     #1
        bit     w_sign
        bpl     @done
        lda     #$FF
@done:
        clc
        rts

; ------------------------------------------------------------------------
; Makes W an operand: its sign, exponent and digits (the rest of W 0).
;
; @param X  the operand: FIRST or SECOND
; ------------------------------------------------------------------------
w_from_operand:
        jsr     clear_w
        ldy     #0
@byte:
        lda     w_sign,x
        sta     w_sign,y
        inx
        iny
        cpy     #OPND
        bne     @byte
        rts

; ------------------------------------------------------------------------
; Works out r0 - r1 in W, not yet rounded: the first plus the second
; negated.
; ------------------------------------------------------------------------
difference:
        jsr     load_both
        lda     signs + OPND
        eor     #$80
        sta     signs + OPND
        ; fall through

; ------------------------------------------------------------------------
; Adds the two operands into W, w_sign and the exponent, not yet
; rounded: the one with the smaller exponent is lined up with the other,
; then the digits are added, or subtracted when the signs differ.
; ------------------------------------------------------------------------
add_core:
        ; Either is 0: the result is the other.
        ldx     #FIRST
        lda     mans + OPND
        beq     w_from_operand
        ldx     #SECOND
        lda     mans
        beq     w_from_operand

@order:
        ; The first must have the larger exponent. Both are from -64 to
        ; 63, so the low bytes' difference has the right sign.
        sec
        lda     exps_lo
        sbc     exps_lo + OPND
        bpl     @ordered
        ldx     #OPND - 1
@swap:
        lda     signs,x
        ldy     signs + OPND,x
        sta     signs + OPND,x
        tya
        sta     signs,x
        dex
        bpl     @swap
        bmi     @order                  ; always

@ordered:
        ; The second moves right by the difference (26 digits at most:
        ; all of it gone).
        cmp     #2 * REG
        bcc     @count
        lda     #2 * REG
@count:
        sta     count
        ldx     #SECOND
        jsr     w_from_operand
        lda     count
        beq     @lined_up
@shift:
        jsr     shift_right_w
        dec     count
        bne     @shift
@lined_up:
        jsr     w_to_t
        ldx     #FIRST
        jsr     w_from_operand

        ; Same sign: add, with a 1 at the top on a carry. Different
        ; signs: subtract, negating when the second was the larger.
        lda     signs
        cmp     signs + OPND
        bne     @differ
        jsr     w_plus_t
        bcc     @done
        jsr     shift_in
        jmp     inc_exp
@differ:
        jsr     w_minus_t
        bcs     @done
        sed                             ; 0 - W: the complement turned
        sec                             ; back into its size
        ldx     #REG - 1
@negate:
        lda     #0
        sbc     w,x
        sta     w,x
        dex
        bpl     @negate
        cld
        lda     w_sign
        eor     #$80
        sta     w_sign
@done:
        rts

; ------------------------------------------------------------------------
; DEC_FROM_BYTE: a whole number 0-255, into r2. Its bits go in from the
; top, doubling W's first four digits each time, in decimal.
;
; @param A  the number
; ------------------------------------------------------------------------
from_byte:
        sta     digit
        jsr     clear_w
        lda     #4
        sta     w_lo
        sed
        ldx     #8
@bit:
        asl     digit
        lda     w + 1
        adc     w + 1
        sta     w + 1
        lda     w
        adc     w
        sta     w
        dex
        bne     @bit
        cld
        jmp     finish

; ------------------------------------------------------------------------
; DEC_FROM_TEXT: the number a text starts with, into r2. An E is taken
; only with digits after it.
;
; @param r0  the text
; @return Y  the characters read
; @return C  set when there is no number (A = DEC_ERR_SYNTAX) or it is
;            too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
from_text:
        jsr     clear_regs
        ldy     #0
        jsr     read_sign
        ror     w_sign

@digits:
        lda     (r0),y
        cmp     #'.'
        bne     @digit
        lda     point
        bne     @end
        inc     point
        bne     @next                   ; always
@digit:
        eor     #'0'                    ; only '0' to '9' give 0 to 9
        cmp     #10
        bcs     @end
        sta     digit
        lda     #1
        sta     seen
        jsr     take_digit
@next:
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
; Takes a digit for from_text: leading zeros are left out, the rest kept
; in Q (up to 26). Each digit before the point raises the exponent, each
; leading zero after it lowers it. Keeps Y.
;
; @param digit  the digit
; ------------------------------------------------------------------------
take_digit:
        lda     ndig
        ora     digit
        bne     @keep

        lda     point
        beq     @done
        jmp     dec_exp

@keep:
        ldx     ndig
        cpx     #2 * REG
        bcs     @counted
        jsr     put_q
        inc     ndig
@counted:
        lda     point
        bne     @done
        jmp     inc_exp
@done:
        rts

; ------------------------------------------------------------------------
; Reads a - or a + for from_text, if there is one.
;
; @param Y  where in the text
; @return C  set for a -
; @return Y  past it
; ------------------------------------------------------------------------
read_sign:
        lda     (r0),y
        cmp     #'-'
        beq     @skip                   ; C set
        cmp     #'+'
        clc
        bne     @done
@skip:
        iny
@done:
        rts

; ------------------------------------------------------------------------
; Reads an E and its exponent for from_text, if digits follow, and adds
; it to W's. Over 200 counts as 200 (too large either way).
;
; @param Y  where the number's digits ended
; @return length  past the exponent, when there was one
; ------------------------------------------------------------------------
read_exponent:
        lda     (r0),y
        ora     #$20                    ; E or e
        cmp     #'e'
        bne     @done
        iny
        jsr     read_sign
        ror     exp_neg
        sty     seen

@digits:
        lda     (r0),y
        eor     #'0'
        cmp     #10
        bcs     @end
        sta     digit
        lda     exp_val
        cmp     #20
        bcs     @cap
        asl                             ; exp_val * 10 + digit (C stays
        sta     exp_val                 ; clear)
        asl
        asl
        adc     exp_val
        adc     digit
        bcc     @store                  ; always
@cap:
        lda     #200
@store:
        sta     exp_val
        iny
        jmp     @digits

@end:
        cpy     seen
        beq     @done                   ; no digits
        sty     length
        ldx     exp_val
        beq     @done
@step:
        lda     exp_neg
        jsr     step_exp
        dex
        bne     @step
@done:
        rts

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
; DEC_TO_TEXT: a number as text in at most the characters given: as it
; is if it fits, else rounded after the point, else with an exponent
; (1.5E12).
;
; @param r0  the number
; @param r1  where the text goes (the characters, then 0)
; @param A   the most characters
; @return Y  the text's length
; @return C  set when it cannot fit (A = DEC_ERR_WIDTH)
; ------------------------------------------------------------------------
to_text:
        sta     width
        ldx     #0                      ; W: the number, its exponent as
        jsr     unpack_r0               ; a signed byte in w_lo (only its
                                        ; first 12 digits are used)
        lda     w_sign
        asl
        rol
        sta     neg_len
        ldy     #0                      ; (kept until the text is written)
        lda     w
        bne     @number
        ldx     width
        beq     no_room
        jsr     emit_0                  ; A = 0
        jmp     text_end

@number:
        jsr     plain_fits
        bcc     write_plain

        ; Rounded to as many digits after the point (or, below 1, after
        ; its leading zeros) as there is room for, if its whole part
        ; fits. The sign and whole part must fit; a point and decimals
        ; only if there is room for both.
        lda     w_lo
        beq     @small
        bmi     @small
        clc
        adc     neg_len
        cmp     width
        beq     @whole
        bcs     with_exponent
        lda     width
        sec
        sbc     neg_len
        sbc     #1
        bne     @round                  ; always: w_lo at least
@whole:
        lda     w_lo
        bne     @round                  ; always

@small:
        ; "0." and its leading zeros, then at least one digit.
        lda     width
        sec
        sbc     neg_len
        sbc     #2
        clc
        adc     w_lo
        beq     with_exponent
        bmi     with_exponent

@round:
        sta     digit
        jsr     round_to
        jsr     plain_fits
        bcs     with_exponent
        ; fall through

; ------------------------------------------------------------------------
; Writes the number as it is: the digits with the point where it falls
; (zeros up to it when the digits end first), or "0.", the leading zeros
; and the digits.
;
; @param Y  0
; @return as to_text
; ------------------------------------------------------------------------
write_plain:
        jsr     write_sign
        lda     w_lo
        beq     @small
        bmi     @small

        ldx     #1
@whole:
        lda     #0                      ; a 0 past the last digit
        cpx     ndig
        beq     @digit
        bcs     @zero
@digit:
        jsr     digit_w
@zero:
        jsr     emit_0
        cpx     w_lo
        inx
        bcc     @whole
        cpx     ndig                    ; a point if digits follow
        beq     @point
        bcs     @digits
@point:
        lda     #'.'
        jsr     emit
@digits:
        jsr     emit_digits
        jmp     text_end

@small:
        lda     #'0'
        jsr     emit
        ldx     w_lo                    ; -w_lo leading zeros
        lda     #'.'
@zeros:
        jsr     emit
        lda     #'0'
        inx
        bmi     @zeros
        beq     @zeros
        ldx     #1
        bne     @digits                 ; always

; ------------------------------------------------------------------------
; Writes the number with an exponent, rounded to the digits that fit.
;
; @param Y  0
; @return as to_text
; ------------------------------------------------------------------------
with_exponent:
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
        sbc     #1                      ; (C is set)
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
        clc
        sbc     width                   ; C set when it is too long
        bcc     write_exponent
@no:
        jmp     no_room

; ------------------------------------------------------------------------
; Writes the number as d.dddEx, without the point for one digit.
;
; @param Y  0
; @return as to_text
; ------------------------------------------------------------------------
write_exponent:
        jsr     write_sign
        ldx     #1
        jsr     emit_digit
        cpx     ndig
        bcs     @e
        lda     #'.'
        jsr     emit
        inx
        jsr     emit_digits

@e:
        lda     #'E'
        jsr     emit
        jsr     shown_exp
        pha
        txa
        bpl     @positive
        lda     #'-'
        jsr     emit
@positive:
        pla
        ldx     #0
@tens:
        cmp     #10
        bcc     @units
        sbc     #10
        inx
        bcs     @tens                   ; always
@units:
        pha
        txa
        beq     @no_tens
        jsr     emit_0
@no_tens:
        pla
        jsr     emit_0
        ; fall through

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
; Works out the length of the exponent's part: E, any -, one or two
; digits.
;
; @return x_len  the length
; ------------------------------------------------------------------------
exponent_length:
        jsr     shown_exp
        cmp     #10                     ; C: two digits
        lda     #1
        adc     #1                      ; E and the digits
        cpx     #$80                    ; C: a -
        adc     #0
        sta     x_len
        rts

; ------------------------------------------------------------------------
; Gives the exponent written: one less than W's, as a digit comes before
; the point.
;
; @return X  the exponent
; @return A  its size, without the sign
; ------------------------------------------------------------------------
shown_exp:
        ldx     w_lo
        dex
        txa
        bpl     @done
        eor     #$FF
        clc
        adc     #1
@done:
        rts

; ------------------------------------------------------------------------
; Works out whether the number fits written as it is: counts W's digits,
; then its length.
;
; @return ndig  W's digits
; @return C     set when it is longer than width
; ------------------------------------------------------------------------
plain_fits:
        jsr     count_digits
        lda     w_lo
        beq     @small
        bmi     @small

        ; Whole: the digits to the point, a point and the rest.
        cmp     ndig
        bcs     @sign
        lda     ndig
        adc     #1                      ; (C is clear)
        bne     @sign                   ; always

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
        clc
        sbc     width
        rts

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
        bne     emit                    ; always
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
        bne     emit_digits             ; always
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
        ; fall through

; ------------------------------------------------------------------------
; Writes a digit's character. Keeps X.
;
; @param A  the digit
; @param Y  where in the text
; @return Y  past it
; ------------------------------------------------------------------------
emit_0:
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
; Rounds W to a number of digits, half away from zero; a carry out of
; the top (999 to 1000) raises the exponent. Keeps Y.
;
; @param digit  the digits kept, from 1
; ------------------------------------------------------------------------
round_to:
        lda     digit
        cmp     ndig
        bcs     add_done

        tax
        inx
        jsr     digit_w                 ; the first one dropped
        pha
@clear:
        stx     keep_x                  ; the rest to 0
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
        inx
        cpx     #DIGITS + 1
        bcc     @clear
        pla
        cmp     #5
        bcc     add_done

        ldx     digit                   ; 1 in the last one kept
        dex
        txa
        lsr
        tax
        lda     #$10
        bcc     w_add_at
        lda     #$01
        ; fall through

; ------------------------------------------------------------------------
; Adds to one of W's bytes, carrying up to the first; a carry out of the
; top (999 to 1000) raises the exponent. Keeps Y.
;
; @param A  what to add, in BCD
; @param X  the byte
; ------------------------------------------------------------------------
w_add_at:
        sed
        clc
@byte:
        adc     w,x
        sta     w,x
        lda     #0
        dex
        bpl     @byte
        cld
        bcc     add_done
        lda     #$10
        sta     w
        jmp     inc_exp
add_done:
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
        ldx     keep_x
        bcs     @low
        lsr
        lsr
        lsr
        lsr
@low:
        and     #$0F
        rts

; ------------------------------------------------------------------------
; Puts a digit into Q (which was 0 there).
;
; @param digit  the digit
; @param X      where, counted from 0
; ------------------------------------------------------------------------
put_q:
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
; DEC_MULTIPLY: r0 * r1, into r2. For each digit of the second, from the
; last, the first is added to W that many times, then W moves one digit
; right. The first goes in one digit right so W never overflows; W is
; then a tenth of the product.
;
; @return C  set when it is too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
multiply:
        jsr     load_both
        lda     mans
        beq     zero_result
        lda     mans + OPND
        beq     zero_result

        ; T: the first, one digit right.
        ldx     #FIRST
        jsr     t_tenth
        jsr     clear_w

        ; digit_w counts on past W, to the second's digits.
        ldx     #SECOND_AT + DIGITS
@digit:
        stx     count
        jsr     digit_w
        sta     digit
        beq     @next
@times:
        jsr     w_plus_t
        dec     digit
        bne     @times
@next:
        jsr     shift_right_w
        ldx     count
        dex
        cpx     #SECOND_AT
        bne     @digit

        ; The exponents add, plus one for the tenth.
        clc
        lda     exps_lo
        adc     exps_lo + OPND
        sta     w_lo
        lda     exps_hi
        adc     exps_hi + OPND
        bvc     signed_result           ; always: the high bytes are 0 or
                                        ; $FF, the sum small

; ------------------------------------------------------------------------
; Writes 0 as the result.
;
; @return C  clear
; ------------------------------------------------------------------------
zero_result:
        jmp     store_zero

; ------------------------------------------------------------------------
; DEC_DIVIDE: r0 / r1, into r2, by long division over 14 quotient
; digits. Both go in one digit right, so the first digit is the
; quotient's units (it is below 10).
;
; @return C  set when the divisor is 0 (A = DEC_ERR_DIV0) or the result
;            too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
divide:
        jsr     load_both
        lda     mans + OPND
        bne     @divisor
        lda     #DEC_ERR_DIV0
        sec
        rts
@divisor:
        lda     mans
        beq     zero_result

        ; T: the divisor; W: the dividend, then the remainder; Q and
        ; count 0.
        jsr     clear_regs
        ldx     #SECOND
        jsr     t_tenth
        ldx     #FIRST
        jsr     w_tenth

@digit:
        lda     #$FF
        sta     digit
@try:
        inc     digit
        jsr     w_minus_t
        bcs     @try
        jsr     w_plus_t
        ldx     count
        jsr     put_q
        jsr     shift_left_w
        inc     count
        lda     count
        cmp     #DIGITS + 2
        bne     @digit

        ; The exponents subtract, plus one as Q starts with the units.
        jsr     q_to_w
        sec
        lda     exps_lo
        sbc     exps_lo + OPND
        sta     w_lo
        lda     exps_hi
        sbc     exps_hi + OPND
        ; fall through

; ------------------------------------------------------------------------
; Ends a product or a quotient: its sign from both, one more on the
; exponent, and the result written.
;
; @param A  the exponent's high byte (w_lo has the low one)
; @return as finish
; ------------------------------------------------------------------------
signed_result:
        sta     w_hi
        lda     signs
        eor     signs + OPND
        sta     w_sign
        jsr     inc_exp
        jmp     finish

; ------------------------------------------------------------------------
; Normalises W, rounds it to 12 digits and writes it to r2; 0 when it is
; 0 or too small to hold.
;
; @return C  set when it is too large (A = DEC_ERR_OVER)
; ------------------------------------------------------------------------
finish:
        jsr     w_is_zero
        beq     store_zero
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

@range:
        ; The exponent from -64 to 63: 0 to 127 with EXCESS added.
        lda     w_lo
        clc
        adc     #EXCESS
        tax
        lda     w_hi
        adc     #0
        bmi     store_zero
        bne     @over
        txa
        bpl     store_w
@over:
        lda     #DEC_ERR_OVER
        sec
        rts

; ------------------------------------------------------------------------
; Writes 0 to r2.
;
; @return C  clear
; ------------------------------------------------------------------------
store_zero:
        jsr     clear_w                 ; A = 0, and the sign
        ; fall through

; ------------------------------------------------------------------------
; Writes W, rounded and with its exponent in range, to r2.
;
; @param A  the exponent, EXCESS added
; @return C  clear
; ------------------------------------------------------------------------
store_w:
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
; Unpacks r0 into the first operand and r1 into the second.
; ------------------------------------------------------------------------
load_both:
        ldx     #SECOND
        lda     r1
        ldy     r1 + 1
        jsr     unpack_ay
        ldx     #FIRST
        ; fall through

; ------------------------------------------------------------------------
; Unpacks r0 (into r3, as unpack).
; ------------------------------------------------------------------------
unpack_r0:
        lda     r0
        ldy     r0 + 1
        ; fall through

; ------------------------------------------------------------------------
; Unpacks a number given in A (low) and Y (high), into r3, as unpack.
; ------------------------------------------------------------------------
unpack_ay:
        sta     r3
        sty     r3 + 1
        ; fall through

; ------------------------------------------------------------------------
; Unpacks a number into an operand, or W: its sign, its exponent less
; EXCESS (16 bits), its digits and a byte of 0.
;
; @param r3  the number
; @param X   the place: FIRST, SECOND, or 0 for W
; ------------------------------------------------------------------------
unpack:
        ldy     #0
        lda     (r3),y
        and     #$80
        sta     w_sign,x
        eor     (r3),y                  ; the exponent's 7 bits
        sec
        sbc     #EXCESS
        sta     w_lo,x
        lda     #0
        sbc     #0
        sta     w_hi,x
        iny
@digits:
        lda     (r3),y
        sta     w,x
        inx
        iny
        cpy     #DEC_SIZE
        bne     @digits
        lda     #0
        sta     w,x
        rts

; ------------------------------------------------------------------------
; Clears W, T, Q, their sign and exponent and the counts. Keeps X.
; ------------------------------------------------------------------------
clear_regs:
        ldy     #cleared - w_sign - 1
        bne     clear                   ; always

; ------------------------------------------------------------------------
; Clears W, its sign and its exponent. Keeps X.
;
; @return A  0
; ------------------------------------------------------------------------
clear_w:
        ldy     #3 + REG - 1
clear:
        lda     #0
@byte:
        sta     w_sign,y
        dey
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Makes T an operand, one digit right (W too).
;
; @param X  the operand: FIRST or SECOND
; ------------------------------------------------------------------------
t_tenth:
        jsr     w_tenth
        ; fall through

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
; Makes W an operand, one digit right.
;
; @param X  the operand: FIRST or SECOND
; ------------------------------------------------------------------------
w_tenth:
        jsr     w_from_operand
        ; fall through

; ------------------------------------------------------------------------
; Moves W one digit right (a tenth); from shift_in, C comes in as its
; first digit. X runs up to 0 over W's bytes, so that the carry goes
; from one to the next.
; ------------------------------------------------------------------------
shift_right_w:
        clc
shift_in:
        ldy     #4
@bit:
        ldx     #$100 - REG
@byte:
        ror     w + REG - $100,x
        inx
        bne     @byte
        clc
        dey
        bne     @bit
        rts

; ------------------------------------------------------------------------
; Moves W one digit left (ten times).
; ------------------------------------------------------------------------
shift_left_w:
        ldy     #4
@bit:
        ldx     #REG - 1
        clc
@byte:
        rol     w,x
        dex
        bpl     @byte
        dey
        bne     @bit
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
; @return Z  set when it is (A = 0)
; ------------------------------------------------------------------------
w_is_zero:
        ldx     #REG - 1
        lda     #0
@byte:
        ora     w,x
        dex
        bpl     @byte
        tax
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
; Lowers W's exponent by one when N is set, else raises it. Keeps X.
; ------------------------------------------------------------------------
step_exp:
        bmi     dec_exp
        ; fall through

; ------------------------------------------------------------------------
; Raises W's exponent by one. Keeps X.
; ------------------------------------------------------------------------
inc_exp:
        inc     w_lo
        bne     @done
        inc     w_hi
@done:
        rts

; ------------------------------------------------------------------------
; Lowers W's exponent by one. Keeps X.
; ------------------------------------------------------------------------
dec_exp:
        lda     w_lo
        bne     @low
        dec     w_hi
@low:
        dec     w_lo
        rts
