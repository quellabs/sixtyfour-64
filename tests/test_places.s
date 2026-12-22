; Unit test of the places kept (src/io/places.s) under sim65: found by
; name and drive, not by another name, drive or order of letters; the
; oldest gives way; one dropped; a drive's forgotten and another's kept;
; no place (0) not kept.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: places zp

        .include "request.inc"

        .export _main
        .import _exit
        .import place_find, place_keep, place_drop, place_forget
        .import __HIBSS_RUN__, __HIBSS_SIZE__
        .importzp r0, r1

        .segment "BSS"

check:  .res 1
number: .res 1
rq:     .res RQ_SIZE

        .segment "DATA"

many:   .byte "FILE"
digit:  .byte "0", 0

        .segment "RODATA"

listbox:    .byte "LISTBOX", 0
swapped:    .byte "LISTBXO", 0
nearly:     .byte "LISTBO", 0

        .segment "CODE"

; Looks for a name on a drive, and checks that it is found, with a place
; that starts with first (and goes on first + 1 to first + 3).
.macro FOUND name, device, first
        LOOK    name, device
        bcc     :+
        jmp     fail
:       ldx     #3
:       txa
        clc
        adc     first
        cmp     rq + RQ_PLACE,x
        beq     :+
        jmp     fail
:       dex
        bpl     :--
.endmacro
.macro MISSING name, device
        LOOK    name, device
        bcs     :+
        jmp     fail
:
.endmacro
.macro LOOK name, device
        inc     check
        lda     #<name
        ldx     #>name
        ldy     #device
        jsr     look
.endmacro
.macro KEEP first
        lda     first
        jsr     keep
.endmacro

_main:
        lda     #0
        sta     check
        tax
@clear:
        sta     __HIBSS_RUN__,x
        inx
        cpx     #<__HIBSS_SIZE__
        bne     @clear
        lda     #<rq
        sta     r0
        lda     #>rq
        sta     r0 + 1

        ; 1: nothing known; then kept, and found by name and drive only.
        MISSING listbox, 8
        KEEP    #20
        FOUND   listbox, 8, #20
        MISSING listbox, 9
        KEEP    #40
        MISSING swapped, 8
        MISSING nearly, 8
        FOUND   listbox, 8, #20
        FOUND   listbox, 9, #40

        ; 8: no place is not kept.
        MISSING nearly, 8
        KEEP    #0
        MISSING nearly, 8

        ; 10: drive 8 written to: its places go, 9's stay.
        lda     #8
        ldy     #77
        jsr     place_forget
        cmp     #8
        bne     @failed
        cpy     #77
        bne     @failed
        MISSING listbox, 8
        FOUND   listbox, 9, #40

        ; 12: dropped.
        jsr     place_drop
        MISSING listbox, 9
        jmp     @fill
@failed:
        jmp     fail

        ; 13 on: ten files, of which the last eight stay.
@fill:
        lda     #0
        sta     number
@keep:
        jsr     name_it
        MISSING many, 8
        ldx     number
        inx
        txa
        jsr     keep
        inc     number
        lda     number
        cmp     #10
        bne     @keep
        lda     #0
        sta     number
@old:
        jsr     name_it
        MISSING many, 8
        inc     number
        lda     number
        cmp     #2
        bne     @old
@new:
        jsr     name_it
        inc     number
        FOUND   many, 8, number
        lda     number
        cmp     #10
        bne     @new

        lda     #0
        tax
        jmp     _exit

fail:
        lda     check
        ldx     #0
        jmp     _exit

name_it:
        lda     number
        ora     #'0'
        sta     digit
        rts

look:
        sta     r1
        stx     r1 + 1
        tya
        jmp     place_find

; Keeps the place A, A + 1, A + 2, A + 3 (all 0 for 0).
keep:
        ldx     #0
@byte:
        sta     rq + RQ_PLACE,x
        clc
        adc     #1
        inx
        cpx     #PLACE_SIZE
        bne     @byte
        jmp     place_keep
