; A storage extension for test_ext that only takes a 1581, which no
; drive in the test is: it takes none, so it must be given back. Its
; idle routine would count in $0342.

        .include "sixtyfour.inc"

MODEL_AT        = 16            ; "73,CBM DOS V2.6 1541,00,00"

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 3, 0, start, 0, 0, 0, work, 0, 0, "DISK1581"

        .segment "BSS"

drive:  .res 1

        .segment "CODE"

start:
        lda     #8
        sta     drive
@drive:
        lda     drive
        jsr     device_message
        bcs     @next
        sta     r0
        stx     r0+1
        ldx     #0
        ldy     #MODEL_AT
@char:
        lda     (r0),y
        cmp     model,x
        bne     @next
        iny
        inx
        cpx     #4
        bne     @char
        lda     drive
        jsr     device_take
@next:
        inc     drive
        lda     drive
        cmp     #16
        bcc     @drive
        clc
        rts

work:
        inc     $0342
        rts

model:  .byte   "1581"
