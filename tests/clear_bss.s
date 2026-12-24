; Clears the kernel's variables that sim65's crt0 leaves as they are (it
; clears only BSS): HIBSS and MAINBSS, as system.s's clear_bss does at
; start. Linked into every test (build.ps1) and run before _main, as a
; constructor.

        .constructor clear_high
        .import __HIBSS_RUN__, __HIBSS_SIZE__
        .import __MAINBSS_RUN__, __MAINBSS_SIZE__

        .assert __HIBSS_SIZE__ < 256 && __MAINBSS_SIZE__ < 256, lderror, "too large to clear so"

; A byte in each, so both are there (and have a size) in every test.
        .segment "HIBSS"
        .res    1
        .segment "MAINBSS"
        .res    1

        .segment "CODE"

clear_high:
        lda     #0
        ldx     #<__HIBSS_SIZE__
@high:
        sta     __HIBSS_RUN__ - 1,x
        dex
        bne     @high
        ldx     #<__MAINBSS_SIZE__
@byte:
        sta     __MAINBSS_RUN__ - 1,x
        dex
        bne     @byte
        rts
