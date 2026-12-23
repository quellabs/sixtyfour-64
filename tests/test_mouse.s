; Unit test of the pointer's arithmetic (src/kernel/pointer.s) and the 1351's
; (ext/1351.s), run under sim65:
; decoding paddle readings into movements, and keeping the pointer on the
; screen; a double click within half a second, on PAL and NTSC.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: pointer devices keyboard frame video zp ../libraries/events ../ext/1351

        .export _main
        .import decode, add_x, subtract_y, mouse_x, mouse_y
        .import double_click, double
        .importzp ticks

        .include "tag.inc"

        .segment "BSS"

check:    .res 1                ; the number of the check running
got_a:    .res 1
got_x:    .res 1
got_y:    .res 1
got_none: .res 1                ; 1 when decode said there was no movement

        .segment "RODATA"

; double_click: the frame rate, the frames since the last press, double.
double_cases:
        .byte   50, 100, 0
        .byte   50, 24,  $80            ; just in time
        .byte   50, 1,   0              ; a third is a first again
        .byte   50, 25,  0              ; just late
        .byte   60, 29,  $80
        .byte   60, 0,   0
        .byte   60, 30,  0
        .byte   60, 128, 0
        .byte   60, 200, 0
        .byte   60, 5,   $80
double_end:

; decode: new reading, old reading, movement (A), its high byte (X),
; 1 when there is none. The readings carry the position in bits 1-6.
decode_cases:
        .byte   $44, $40,  2,   $00, 0  ; +2 steps
        .byte   $3C, $40,  $FE, $FF, 0  ; -2 steps
        .byte   $41, $40,  0,   $00, 1  ; +1 in the noise bit only
        .byte   $3F, $40,  0,   $00, 1  ; -1: jitter
        .byte   $02, $7E,  2,   $00, 0  ; +2 across the wrap at 128
        .byte   $7E, $02,  $FE, $FF, 0  ; -2 across the wrap
        .byte   $C4, $40,  2,   $00, 0  ; bit 7 is not part of the reading
        .byte   $52, $40,  9,   $00, 0  ; +9 stays: doubling starts at 10
        .byte   $54, $40,  20,  $00, 0  ; +10 doubled to 20
        .byte   $2C, $40,  $EC, $FF, 0  ; -10 doubled to -20
decode_end:

        .segment "CODE"

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        jsr     decode_checks
        bcs     fail
        jsr     x_edge_checks
        bcs     fail
        jsr     y_edge_checks
        bcs     fail
        jsr     double_checks
        bcs     fail
        lda     #0
        tax
        rts
fail:
        lda     check
        ldx     #0
        rts

; ------------------------------------------------------------------------
; Runs decode on each case of decode_cases.
;
; @return C  set at the first case that fails (its number in check)
; ------------------------------------------------------------------------
decode_checks:
        ldx     #0
@case:
        inc     check
        txa
        pha
        lda     decode_cases + 1,x
        tay
        lda     decode_cases,x
        jsr     decode
        jsr     keep_result
        pla
        tax

        lda     got_none
        cmp     decode_cases + 4,x
        bne     @fail
        lda     got_none
        bne     @next                   ; no movement: A and X do not matter
        lda     got_a
        cmp     decode_cases + 2,x
        bne     @fail
        lda     got_x
        cmp     decode_cases + 3,x
        bne     @fail
        lda     got_y
        cmp     decode_cases,x          ; Y is the new reading
        bne     @fail
@next:
        txa
        clc
        adc     #5
        tax
        cpx     #decode_end - decode_cases
        bne     @case
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; Presses in one cell, so many frames apart: each a double click or not.
;
; @return C  set at the first that fails (its number in check)
; ------------------------------------------------------------------------
double_checks:
        ldx     #0
@case:
        inc     check
        lda     double_cases,x
        sta     FRAME_RATE
        lda     ticks
        clc
        adc     double_cases + 1,x
        sta     ticks
        lda     #0
        sta     double
        jsr     double_click            ; changes only A
        lda     double
        cmp     double_cases + 2,x
        bne     @fail
        inx
        inx
        inx
        cpx     #double_end - double_cases
        bne     @case
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; Keeps what decode returned: A, X, Y and whether Z was set.
; ------------------------------------------------------------------------
keep_result:
        php
        sta     got_a
        stx     got_x
        sty     got_y
        pla
        and     #%00000010              ; Z
        lsr     a
        sta     got_none
        rts

; ------------------------------------------------------------------------
; Moves the pointer past the left and right edges: it must stop there.
;
; @return C  set at the first check that fails (its number in check)
; ------------------------------------------------------------------------
x_edge_checks:
        ; Right: 310 + 20 stops at 319.
        inc     check
        lda     #<310
        sta     mouse_x
        lda     #>310
        sta     mouse_x+1
        lda     #20
        ldx     #0
        jsr     add_x
        lda     mouse_x
        cmp     #<319
        bne     @fail
        lda     mouse_x+1
        cmp     #>319
        bne     @fail

        ; Left: 5 - 10 stops at 0.
        inc     check
        lda     #5
        sta     mouse_x
        lda     #0
        sta     mouse_x+1
        lda     #<-10
        ldx     #$FF
        jsr     add_x
        lda     mouse_x
        ora     mouse_x+1
        bne     @fail

        ; Inside: 100 + 3 is 103.
        inc     check
        lda     #100
        sta     mouse_x
        lda     #0
        sta     mouse_x+1
        lda     #3
        ldx     #0
        jsr     add_x
        lda     mouse_x
        cmp     #103
        bne     @fail
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; Moves the pointer past the top and bottom edges: it must stop there.
;
; @return C  set at the first check that fails (its number in check)
; ------------------------------------------------------------------------
y_edge_checks:
        ; Up (a positive movement): 5 - 10 stops at 0.
        inc     check
        lda     #5
        sta     mouse_y
        lda     #10
        ldx     #0
        jsr     subtract_y
        lda     mouse_y
        bne     @fail

        ; Down: 195 + 10 stops at 199.
        inc     check
        lda     #195
        sta     mouse_y
        lda     #<-10
        ldx     #$FF
        jsr     subtract_y
        lda     mouse_y
        cmp     #199
        bne     @fail

        ; Down by more than is left below 256: 190 + 70 must not wrap
        ; round to the top.
        inc     check
        lda     #190
        sta     mouse_y
        lda     #<-70
        ldx     #$FF
        jsr     subtract_y
        lda     mouse_y
        cmp     #199
        bne     @fail

        ; Inside: 100 - 3 is 97.
        inc     check
        lda     #100
        sta     mouse_y
        lda     #3
        ldx     #0
        jsr     subtract_y
        lda     mouse_y
        cmp     #97
        bne     @fail

        clc
        rts
@fail:
        sec
        rts
