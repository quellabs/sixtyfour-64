; Clears the kernel's zero page, as system.s's clear_bss does at start
; (sim65's crt0 clears only BSS), for the tests of files with variables
; there.

        .export clear_zp
        .import __KERNELZP_RUN__, __KERNELZP_SIZE__
        .import __KERNELZP2_RUN__, __KERNELZP2_SIZE__

        .segment "CODE"

clear_zp:
        lda     #0
        ldx     #<__KERNELZP_SIZE__
@byte:
        sta     __KERNELZP_RUN__ - 1,x
        dex
        bne     @byte
        ldx     #<__KERNELZP2_SIZE__
        beq     @done
@byte2:
        sta     __KERNELZP2_RUN__ - 1,x
        dex
        bne     @byte2
@done:
        rts
