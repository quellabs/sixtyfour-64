; The packed system (docs/plan.md, "The boot loader"): build.ps1 packs
; system.prg with exomizer (Magnus Lind's, tools/exomizer; "level -f": the
; address to unpack to, then the packed bytes), and this puts the
; unpacking in front of it, so SYSTEM on the disk is about a third
; smaller and loads that much faster, and still starts on its own (LOAD,
; RUN).
;
; Started at 2061, it moves the packed bytes up to end at BOOT_TABLE, out
; of the way, and exomizer's decruncher (exodecrunch.s, linked in) to
; $0400; that unpacks the system to $0801, over this, forwards, staying
; below the packed bytes. Then it starts the system at 2061, with the
; memory and interrupts as it found them.

        .include "boot.inc"

        .import decrunch
        .export get_crunched_byte
        .import __CODE_LOAD__, __CODE_RUN__, __CODE_SIZE__
        .import __PACKED_LOAD__, __PACKED_SIZE__

CPU_PORT        = $01
ALL_RAM         = $34
SYSTEM_LOAD     = $0801
PACKED_RUN      = BOOT_TABLE - __PACKED_SIZE__

; The zero page used for moving (exodecrunch.s uses $9E, $9F, $A7, $A8,
; $AE, $AF and $FD to $FF; the boot loader's table, $FB to $FE, is not
; called meanwhile).
from            = $FB
to              = $FD

        .segment "LOADADDR"
        .word   SYSTEM_LOAD

        .segment "STARTUP"

; 10 SYS 2061
        .word   @next_line
        .word   10
        .byte   $9E, "2061", 0
@next_line:
        .word   0

; ------------------------------------------------------------------------
; Moves the decruncher and the packed bytes out of the way, and unpacks.
; ------------------------------------------------------------------------
start:
        .assert start = SYSTEM_START, error, "the start moved"
        php
        sei
        lda     CPU_PORT
        pha
        lda     #ALL_RAM
        sta     CPU_PORT

        ; The decruncher, forwards (it goes lower).
        lda     #<__CODE_LOAD__
        sta     from
        lda     #>__CODE_LOAD__
        sta     from + 1
        lda     #<__CODE_RUN__
        sta     to
        lda     #>__CODE_RUN__
        sta     to + 1
        ldx     #>(__CODE_SIZE__ + 255)
        ldy     #0
@code:
        lda     (from),y
        sta     (to),y
        iny
        bne     @code
        inc     from + 1
        inc     to + 1
        dex
        bne     @code

        ; The packed bytes, from the last page down (they go higher).
        lda     #<(__PACKED_LOAD__ + (__PACKED_SIZE__ & $FF00))
        sta     from
        lda     #>(__PACKED_LOAD__ + (__PACKED_SIZE__ & $FF00))
        sta     from + 1
        lda     #<(PACKED_RUN + (__PACKED_SIZE__ & $FF00))
        sta     to
        lda     #>(PACKED_RUN + (__PACKED_SIZE__ & $FF00))
        sta     to + 1
        ldx     #>__PACKED_SIZE__
        ldy     #<__PACKED_SIZE__
        beq     @page
@byte:
        dey
        lda     (from),y
        sta     (to),y
        tya
        bne     @byte
@page:
        dex
        bmi     @moved
        dec     from + 1
        dec     to + 1
        jmp     @byte
@moved:
        jmp     unpack

        .segment "CODE"

; ------------------------------------------------------------------------
; Unpacks the system and starts it (run at $0400).
; ------------------------------------------------------------------------
unpack:
        jsr     decrunch
        pla
        sta     CPU_PORT
        plp
        jmp     SYSTEM_START

; ------------------------------------------------------------------------
; Gives the decruncher the next packed byte, keeping X, Y, C and V.
; ------------------------------------------------------------------------
get_crunched_byte:
        lda     PACKED_RUN
        inc     get_crunched_byte + 1
        bne     @done
        inc     get_crunched_byte + 2
@done:
        rts

        .segment "PACKED"

        .incbin "system.exo"
