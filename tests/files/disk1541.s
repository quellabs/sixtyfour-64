; A storage extension for test_ext: takes the drives that say they are a
; 1541 (device_message), but not drive 9. Its priority is above
; ANYDISK's, so it takes them first. Its requests are done at once, with
; RQ_ACTUAL $41; its idle routine counts in $0340.

        .include "sixtyfour.inc"
        .include "request.inc"

MODEL_AT        = 16            ; "73,CBM DOS V2.6 1541,00,00"

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 2, 0, start, 0, 0, take, work, 0, 0, "DISK1541"

        .segment "BSS"

drive:  .res 1

        .segment "CODE"

start:
        lda     #8
        sta     drive
@drive:
        lda     drive
        cmp     #9
        beq     @next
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

take:
        cpx     #0
        beq     @none                   ; a program ends: none waits here
        sta     r0
        stx     r0+1
        lda     #$41
        ldy     #RQ_ACTUAL
        sta     (r0),y
        lda     r0
        ldx     r0+1
        jmp     io_reply
@none:
        rts

work:
        inc     $0340
        rts

model:  .byte   "1541"
