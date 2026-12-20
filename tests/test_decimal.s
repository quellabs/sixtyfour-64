; Unit test of the DECIMAL library (libraries/decimal.s), run under sim65:
; each case reads one or two numbers from text, works them out and writes
; the result as text in a width, which must be the text expected: sums
; of money, rounding, division, the edges of the range, and the errors.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../libraries/decimal zp

        .include "decimal.inc"

        .export _main
        .import _exit
        .import entries
        .importzp r0, r1, r2

; A case: what to do, the first number's text, the second's, the width,
; and the text expected: the result, or ! and the error's number. "c"
; compares (<, = or >); "=" only reads and writes the first; "b" makes a
; number of the width as a byte, and writes it 20 wide.
.macro CASE op, first, second, wide, expected
        .byte   op, first, 0, second, 0, wide, expected, 0
.endmacro

        .segment "ZEROPAGE"

at:     .res 2                  ; the case being run

        .segment "DATA"

cases:
        CASE    '+', "0.1", "0.2", 20, "0.3"
        CASE    '-', "0.3", "0.1", 20, "0.2"
        CASE    '+', "1", "-1", 20, "0"
        CASE    '-', "10", "0.01", 20, "9.99"
        CASE    '+', "999999999999", "1", 20, "1000000000000"
        CASE    '+', "1.00000000001", "-1", 20, "0.00000000001"
        CASE    '+', "1E20", "1", 30, "100000000000000000000"
        CASE    '*', "1.5", "4", 20, "6"
        CASE    '*', "12345.678", "-2", 20, "-24691.356"
        CASE    '*', "9E62", "9E62", 20, "!2"
        CASE    '*', "1E-60", "1E-60", 20, "0"
        CASE    '/', "1", "3", 20, "0.333333333333"
        CASE    '/', "2", "3", 20, "0.666666666667"
        CASE    '/', "10", "4", 20, "2.5"
        CASE    '/', "-7", "2", 20, "-3.5"
        CASE    '/', "1", "0", 20, "!1"
        CASE    '/', "1", "3", 8, "0.333333"
        CASE    '=', "123456", "", 4, "1E5"
        CASE    '=', "123456", "", 5, "1.2E5"
        CASE    '=', "-0.000125", "", 20, "-0.000125"
        CASE    '=', "1.5E-10", "", 20, "0.00000000015"
        CASE    '=', "1.5E-10", "", 8, "1.5E-10"
        CASE    '=', "0.99999", "", 4, "1"
        CASE    '=', "12.5", "", 2, "13"
        CASE    '=', "2.5", "", 1, "3"
        CASE    '=', "-2.5", "", 2, "-3"
        CASE    '=', "1E70", "", 20, "!2"
        CASE    '=', "abc", "", 20, "!3"
        CASE    '=', "-", "", 20, "!3"
        CASE    '=', "007.50", "", 20, "7.5"
        CASE    '=', "5", "", 0, "!4"
        CASE    'c', "2", "10", 20, "<"
        CASE    'c', "5", "5.0", 20, "="
        CASE    'c', "-1", "-2", 20, ">"
        CASE    'c', "0", "-0.5", 20, ">"
        CASE    'b', "", "", 255, "255"
        CASE    'b', "", "", 7, "7"
        CASE    'b', "", "", 0, "0"
        ; Remainders, rounding carried into a new digit, negative zero,
        ; the ends of the range, texts with and without an exponent.
        CASE    '/', "2", "7", 20, "0.285714285714"
        CASE    '/', "100", "7", 20, "14.2857142857"
        CASE    '/', "-1", "-8", 20, "0.125"
        CASE    '=', "9999999999995", "", 20, "10000000000000"
        CASE    '=', "9999999999995E50", "", 20, "!2"
        CASE    '=', "9.96", "", 3, "10"
        CASE    '=', "9.99E20", "", 5, "1E21"
        CASE    '=', "9.9E9", "", 3, "!4"
        CASE    '=', "-0", "", 20, "0"
        CASE    '*', "-1", "0", 20, "0"
        CASE    'c', "-0", "0", 20, "="
        CASE    '-', "-0.5", "-0.5", 20, "0"
        CASE    '=', "9.99999999999E62", "", 20, "9.99999999999E62"
        CASE    '=', "1E63", "", 20, "!2"
        CASE    '=', "1E-65", "", 20, "1E-65"
        CASE    '=', "1E-66", "", 20, "0"
        CASE    '*', "1E-33", "1E-32", 20, "1E-65"
        CASE    '/', "1E60", "1E-5", 20, "!2"
        CASE    '/', "1E-60", "1E10", 20, "0"
        CASE    '=', "-1.5e+3", "", 20, "-1500"
        CASE    '=', "2E", "", 20, "2"
        CASE    '=', ".05", "", 20, "0.05"
        CASE    '=', "0.000123", "", 5, "1E-4"
        CASE    '+', "1E12", "-1", 20, "999999999999"
        .byte   0

        .segment "BSS"

check:  .res 1                  ; the number of the check running
op:     .res 1
wide:   .res 1
first:  .res DEC_SIZE
second: .res DEC_SIZE
result: .res DEC_SIZE
first_text: .res 2
second_text: .res 2
expected: .res 2
got:    .res 32                 ; the text made

        .segment "CODE"

; ------------------------------------------------------------------------
; Runs the cases.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #<cases
        sta     at
        lda     #>cases
        sta     at + 1
        lda     #0
        sta     check
@case:
        ldy     #0
        lda     (at),y
        beq     @passed
        inc     check
        jsr     read_case
        jsr     run_case
        jsr     same_text
        bne     @failed
        jmp     @case
@passed:
        lda     #0
        jmp     _exit
@failed:
        lda     check
        jmp     _exit

; ------------------------------------------------------------------------
; Takes a case apart: its op, where its texts are, its width; at moves on
; to the next case.
; ------------------------------------------------------------------------
read_case:
        ldy     #0
        lda     (at),y
        sta     op
        jsr     next
        lda     at
        sta     first_text
        lda     at + 1
        sta     first_text + 1
        jsr     skip_text
        lda     at
        sta     second_text
        lda     at + 1
        sta     second_text + 1
        jsr     skip_text
        ldy     #0
        lda     (at),y
        sta     wide
        jsr     next
        lda     at
        sta     expected
        lda     at + 1
        sta     expected + 1
        jmp     skip_text

; ------------------------------------------------------------------------
; Moves at past a text and its 0.
; ------------------------------------------------------------------------
skip_text:
        ldy     #0
        lda     (at),y
        php
        jsr     next
        plp
        bne     skip_text
        rts

; ------------------------------------------------------------------------
; Moves at one byte on.
; ------------------------------------------------------------------------
next:
        inc     at
        bne     @done
        inc     at + 1
@done:
        rts

; ------------------------------------------------------------------------
; Works the case out into got.
; ------------------------------------------------------------------------
run_case:
        lda     op
        cmp     #'b'
        bne     @read
        lda     #<result
        sta     r2
        lda     #>result
        sta     r2 + 1
        lda     wide
        jsr     entries + 3 * DEC_FROM_BYTE
        lda     #20
        sta     wide
        jmp     write

@read:
        ; The first number, and the second unless only one is read.
        lda     #<first
        sta     r2
        lda     #>first
        sta     r2 + 1
        lda     first_text
        ldx     first_text + 1
        jsr     read_number
        bcs     error
        lda     op
        cmp     #'='
        bne     @second
        ldx     #DEC_SIZE - 1
@copy:
        lda     first,x
        sta     result,x
        dex
        bpl     @copy
        jmp     write
@second:
        lda     #<second
        sta     r2
        lda     #>second
        sta     r2 + 1
        lda     second_text
        ldx     second_text + 1
        jsr     read_number
        bcs     error
        jsr     operate
        bcs     error
        tax
        lda     op
        cmp     #'c'
        bne     write
        txa
        jmp     compared

; ------------------------------------------------------------------------
; Writes result into got, in the case's width.
; ------------------------------------------------------------------------
write:
        lda     #<result
        sta     r0
        lda     #>result
        sta     r0 + 1
        lda     #<got
        sta     r1
        lda     #>got
        sta     r1 + 1
        lda     wide
        jsr     entries + 3 * DEC_TO_TEXT
        bcs     error
        rts

; ------------------------------------------------------------------------
; Writes an error into got: ! and its number.
;
; @param A  the error
; ------------------------------------------------------------------------
error:
        ora     #'0'
        sta     got + 1
        lda     #'!'
        sta     got
        lda     #0
        sta     got + 2
        rts

; ------------------------------------------------------------------------
; Writes a comparison into got: <, = or >.
;
; @param A  what DEC_COMPARE gave
; ------------------------------------------------------------------------
compared:
        tax
        inx
        lda     signs,x
        sta     got
        lda     #0
        sta     got + 1
        rts

signs:  .byte   "<=>"

; ------------------------------------------------------------------------
; Reads a number from a text, into r2.
;
; @param A  the text, low byte (X high byte)
; @return C  set on an error, A its number
; ------------------------------------------------------------------------
read_number:
        sta     r0
        stx     r0 + 1
        jmp     entries + 3 * DEC_FROM_TEXT

; ------------------------------------------------------------------------
; Does the case's operation on first and second, into result.
;
; @return C  set on an error, A its number; A the comparison for "c"
; ------------------------------------------------------------------------
operate:
        lda     #<first
        sta     r0
        lda     #>first
        sta     r0 + 1
        lda     #<second
        sta     r1
        lda     #>second
        sta     r1 + 1
        lda     #<result
        sta     r2
        lda     #>result
        sta     r2 + 1
        lda     op
        cmp     #'+'
        beq     @add
        cmp     #'-'
        beq     @subtract
        cmp     #'*'
        beq     @multiply
        cmp     #'/'
        beq     @divide
        jmp     entries + 3 * DEC_COMPARE
@add:
        jmp     entries + 3 * DEC_ADD
@subtract:
        jmp     entries + 3 * DEC_SUBTRACT
@multiply:
        jmp     entries + 3 * DEC_MULTIPLY
@divide:
        jmp     entries + 3 * DEC_DIVIDE

; ------------------------------------------------------------------------
; Compares got with the text expected.
;
; @return Z  set when they are the same
; ------------------------------------------------------------------------
same_text:
        lda     expected
        sta     r0
        lda     expected + 1
        sta     r0 + 1
        ldy     #0
@char:
        lda     got,y
        cmp     (r0),y
        bne     @done
        cmp     #0
        beq     @done
        iny
        jmp     @char
@done:
        rts
