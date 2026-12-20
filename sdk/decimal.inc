; The decimal library, DECIMAL (libraries/decimal.s): numbers as a pocket
; calculator has them, in decimal digits, so sums of money come out exact
; (0.1 + 0.2 is 0.3). CALC64 uses it (docs/spreadsheet.md).
;
; A program that uses it names "DECIMAL" in its tag and points a JMP at
; each entry it calls (LIB_ENTRY), from lib_find.
;
; A number is DEC_SIZE bytes:
;
;   byte 0     bit 7 the sign (set: negative); bits 0-6 the exponent,
;              excess 64
;   bytes 1-6  12 digits, two to a byte (packed BCD), the first not 0
;              unless the number is 0
;
; Its value is 0.d1d2...d12 times 10 to the exponent less 64: from about
; 10^-65 to just under 10^63. Zero is all bytes 0. Results are rounded
; to 12 digits, half away from zero; one too small to hold is 0.
;
; The entries take their numbers by address: r0 the first, r1 the second,
; r2 where the result goes (it may be one of the two). They change r0 to
; r3, and give C set on an error, A then a DEC_ERR_ code; the result is
; then not written.

DEC_SIZE        = 7             ; a number's bytes

; Its entries.
DEC_ADD         = 0             ; r0 + r1, into r2
DEC_SUBTRACT    = 1             ; r0 - r1, into r2
DEC_MULTIPLY    = 2             ; r0 * r1, into r2
DEC_DIVIDE      = 3             ; r0 / r1, into r2
DEC_COMPARE     = 4             ; r0 against r1: A 0 equal, 1 greater,
                                ; $FF less
DEC_FROM_TEXT   = 5             ; r0 a text: the number it starts with,
                                ; into r2 (an optional - or +, digits
                                ; with at most one point, an optional E
                                ; and exponent); Y the characters read
DEC_TO_TEXT     = 6             ; r0 the number, r1 where its text goes,
                                ; A the most characters: as many digits
                                ; as fit, rounded, ending in 0; Y its
                                ; length; C set when it cannot fit
DEC_FROM_BYTE   = 7             ; A a whole number 0-255, into r2

; The errors, in A with C set.
DEC_ERR_DIV0    = 1             ; divided by 0
DEC_ERR_OVER    = 2             ; too large to hold
DEC_ERR_SYNTAX  = 3             ; DEC_FROM_TEXT: no number there
DEC_ERR_WIDTH   = 4             ; DEC_TO_TEXT: does not fit
