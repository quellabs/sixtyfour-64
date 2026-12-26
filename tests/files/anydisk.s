; A storage extension for test_ext that takes any drive that answered
; and is not taken yet, at a lower priority than DISK1541. Its requests
; are done at once, with RQ_ACTUAL $42; its idle routine counts in $0341.

        .include "sixtyfour.inc"
        .include "request.inc"

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 1, 0, start, 0, 0, take, work, 0, 0, "ANYDISK"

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
        lda     #$42
        ldy     #RQ_ACTUAL
        sta     (r0),y
        lda     r0
        ldx     r0+1
        jmp     io_reply
@none:
        rts

work:
        inc     $0341
        rts
