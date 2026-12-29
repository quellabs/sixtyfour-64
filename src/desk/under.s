; The RAM under the I/O chips, $D000 to $DFFF: copying to and from it.
; under.inc says who has which part. Nothing a program would have to save
; may be there alone.

        .include "hw.inc"

        .export under_copy

        .importzp r0, r1
        .import nmi_hold, nmi_free

        .segment "CODE"

; ------------------------------------------------------------------------
; Copies bytes, to or from the RAM under the I/O chips. An interrupt needs
; the chips, so they are out for a byte at a time (some 30 cycles), with
; interrupts off; the caller's may be off already and stay so. sei does
; not stop the NMI, whose handler would take that RAM for the CIAs: it is
; held off for the whole copy, some 40 ms for 1 KB. Changes A, X, Y, r0
; and r1.
;
; @param r0  where they are
; @param r1  where they go
; @param A   how many, low byte (X high byte)
; @param Y   0, or $FF to turn every bit round
; ------------------------------------------------------------------------
under_copy:
        sty     @flip + 1
        tay                             ; the part of a page, copied first,
        txa                             ; from its end down
        clc
        adc     r0 + 1
        sta     r0 + 1
        txa
        clc
        adc     r1 + 1
        sta     r1 + 1
        jsr     nmi_hold                ; keeps X and Y
@next:
        tya
        bne     @byte
        dex
        bmi     @done                   ; less than 128 pages
        dec     r0 + 1
        dec     r1 + 1
@byte:
        dey
        php
        sei
        dec     CPU_PORT                ; BANK_IO to BANK_RAM
        lda     (r0),y
@flip:
        eor     #0                      ; written above
        sta     (r1),y
        inc     CPU_PORT
        plp
        jmp     @next
@done:
        jmp     nmi_free
