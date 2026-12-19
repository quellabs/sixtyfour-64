; Unit test of the arithmetic (src/kernel/math.s), run under sim65.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: math zp

        .export _main
        .import _exit
        .import mul8, mul32, div32
        .importzp r0, r2

        .segment "DATA"

check:  .byte 0                 ; the number of the check running

; Each case: the first number, the second, then what r0 and r2 must hold
; after, and whether C must be set (mul32 cases, then div32 cases).
mul_cases:
        .dword  0, 12345, 0, 12345
        .byte   0
        .dword  1000, 1000, 1000000, 1000
        .byte   0
        .dword  $FFFF, $FFFF, $FFFE0001, $FFFF
        .byte   0
        .dword  $10000, $10000, 0, $10000
        .byte   1
        .dword  123456789, 7, 864197523, 7
        .byte   0
MUL_CASES = 5

div_cases:
        .dword  1000000, 1000, 1000, 0
        .byte   0
        .dword  100, 7, 14, 2
        .byte   0
        .dword  $FFFFFFFF, $FFFFFFFF, 1, 0
        .byte   0
        .dword  $FFFFFFFE, $80000001, 1, $7FFFFFFD
        .byte   0
        .dword  5, 0, 5, 0
        .byte   1
        .dword  3, 10, 0, 3
        .byte   0
DIV_CASES = 6

CASE_SIZE = 17

        .segment "BSS"

case:   .res 2                  ; the case being run
left:   .res 1                  ; cases still to run
carry:  .res 1                  ; the C the routine gave

        .segment "CODE"

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        ; 1-3: a byte times a byte.
        inc     check
        lda     #200
        ldx     #200
        jsr     mul8
        cmp     #<40000
        bne     fail
        cpx     #>40000
        bne     fail
        inc     check
        lda     #0
        ldx     #77
        jsr     mul8
        cmp     #0
        bne     fail
        cpx     #0
        bne     fail
        inc     check
        lda     #255
        ldx     #255
        jsr     mul8
        cmp     #<65025
        bne     fail
        cpx     #>65025
        bne     fail

        ; 4-: the 32-bit multiplications, then the divisions.
        lda     #<mul_cases
        ldx     #>mul_cases
        ldy     #MUL_CASES
        jsr     run_mul
        bcs     fail
        lda     #<div_cases
        ldx     #>div_cases
        ldy     #DIV_CASES
        jsr     run_div
        bcs     fail

        lda     #0
        tax
        jmp     _exit

fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Runs mul32 on each case of a table.
;
; @param A  the table's low byte
; @param X  its high byte
; @param Y  how many cases
; @return C  set when one failed
; ------------------------------------------------------------------------
run_mul:
        jsr     start_cases
@case:
        inc     check
        jsr     load_case
        jsr     mul32
        jsr     compare
        bcs     @done
        dec     left
        bne     @case
@done:
        rts

; ------------------------------------------------------------------------
; Runs div32 on each case of a table.
;
; @param A  the table's low byte
; @param X  its high byte
; @param Y  how many cases
; @return C  set when one failed
; ------------------------------------------------------------------------
run_div:
        jsr     start_cases
@case:
        inc     check
        jsr     load_case
        jsr     div32
        jsr     compare
        bcs     @done
        dec     left
        bne     @case
@done:
        rts

; ------------------------------------------------------------------------
; Sets case to a table's first case, and left to its count.
;
; @param A  the table's low byte
; @param X  its high byte
; @param Y  how many cases
; ------------------------------------------------------------------------
start_cases:
        sta     case
        stx     case + 1
        sty     left
        rts

; ------------------------------------------------------------------------
; Puts the case's two numbers into r0 and r2.
; ------------------------------------------------------------------------
load_case:
        lda     case
        sta     @first + 1
        lda     case + 1
        sta     @first + 2
        ldx     #7
@first:
        lda     $FFFF,x
        sta     r0,x
        dex
        bpl     @first
        rts

; ------------------------------------------------------------------------
; Compares r0, r2 and C with what the case wants, then moves to the next
; case.
;
; @param C  the routine's C
; @return C  set when they differ
; ------------------------------------------------------------------------
compare:
        lda     #0
        rol     a
        sta     carry
        lda     case
        clc
        adc     #8
        sta     @want + 1
        sta     @flag + 1
        lda     case + 1
        adc     #0
        sta     @want + 2
        sta     @flag + 2
        ldx     #7
@byte:
        lda     r0,x
@want:
        cmp     $FFFF,x
        bne     @differ
        dex
        bpl     @byte

        ; The carry the case wants, after its eight bytes.
        ldx     #8
        lda     carry
@flag:
        cmp     $FFFF,x
        bne     @differ
        jsr     next_case
        clc
        rts
@differ:
        sec
        rts

; ------------------------------------------------------------------------
; Moves case on to the next case.
; ------------------------------------------------------------------------
next_case:
        lda     case
        clc
        adc     #CASE_SIZE
        sta     case
        bcc     @done
        inc     case + 1
@done:
        rts
