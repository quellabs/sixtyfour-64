; The starting program: a BASIC line that calls the start-up code, and the
; copier that puts the system's parts where they run (docs/plan.md,
; "Memory" and "Step 1").
;
; The C64's KERNAL loads the whole file at $0801 and BASIC runs it. The
; first part of the system runs at $0400, over the place it was loaded
; to, so the copier first moves itself to $0340, out of the way.

        .include "hw.inc"

        .import system_start
        .import __COPIER_LOAD__, __COPIER_RUN__, __COPIER_SIZE__
        .import __JUMPTAB_LOAD__, __JUMPTAB_RUN__, __JUMPTAB_SIZE__
        .import __RODATA_SIZE__, __DATA_SIZE__
        .import __HICODE_LOAD__, __HICODE_RUN__, __HICODE_SIZE__
        .import __VECTORS_LOAD__, __VECTORS_RUN__, __VECTORS_SIZE__
        .import __BOOT_LOAD__, __BOOT_RUN__, __BOOT_SIZE__

; Zero page bytes for copying, used only before the system starts.
copy_src  = $FB
copy_dst  = $FD
copy_len  = $02                 ; 2 bytes: low byte, then whole pages

; Code, constant data and data: one block at $E000.
HIGH_SIZE = __HICODE_SIZE__ + __RODATA_SIZE__ + __DATA_SIZE__
        .import __RODATA_LOAD__, __RODATA_RUN__, __DATA_LOAD__, __DATA_RUN__
        .assert __RODATA_LOAD__ = __HICODE_LOAD__ + __HICODE_SIZE__, error, "RODATA must follow HICODE"
        .assert __RODATA_RUN__ = __HICODE_RUN__ + __HICODE_SIZE__, error, "RODATA must follow HICODE"
        .assert __DATA_LOAD__ = __RODATA_LOAD__ + __RODATA_SIZE__, error, "DATA must follow RODATA"
        .assert __DATA_RUN__ = __RODATA_RUN__ + __RODATA_SIZE__, error, "DATA must follow RODATA"

        .segment "LOADADDR"
        .word   $0801

; 10 SYS 2061
        .segment "STARTUP"
        .word   @next_line
        .word   10
        .byte   $9E, "2061", 0
@next_line:
        .word   0

; ------------------------------------------------------------------------
; Moves the copier to $0340 and runs it. Interrupts stay off from here
; until the system has its own vectors.
; ------------------------------------------------------------------------
start:
        sei
        ldx     #0
@copy:
        lda     __COPIER_LOAD__,x
        sta     __COPIER_RUN__,x
        inx
        cpx     #<__COPIER_SIZE__
        bne     @copy
        jmp     copy_system

        .segment "COPIER"

; ------------------------------------------------------------------------
; Copies the second part and the vectors under the KERNAL ROM (writes go
; to the RAM even while the ROM is in), then the first part down to
; $0400, banks BASIC and the KERNAL out and starts the system.
; ------------------------------------------------------------------------
copy_system:
        lda     #<__HICODE_LOAD__
        ldx     #>__HICODE_LOAD__
        ldy     #<__HICODE_RUN__
        jsr     set_source
        lda     #>__HICODE_RUN__
        ldx     #<HIGH_SIZE
        ldy     #>HIGH_SIZE
        jsr     copy

        lda     #<__VECTORS_LOAD__
        ldx     #>__VECTORS_LOAD__
        ldy     #<__VECTORS_RUN__
        jsr     set_source
        lda     #>__VECTORS_RUN__
        ldx     #<__VECTORS_SIZE__
        ldy     #>__VECTORS_SIZE__
        jsr     copy

        ; The start-up code (BOOT), the heap's after start.
        lda     #<__BOOT_LOAD__
        ldx     #>__BOOT_LOAD__
        ldy     #<__BOOT_RUN__
        jsr     set_source
        lda     #>__BOOT_RUN__
        ldx     #<__BOOT_SIZE__
        ldy     #>__BOOT_SIZE__
        jsr     copy

        ; The first part last: it lands below where it was loaded, which
        ; a forward copy may do, and over the start-up code at $0801.
        lda     #<__JUMPTAB_LOAD__
        ldx     #>__JUMPTAB_LOAD__
        ldy     #<__JUMPTAB_RUN__
        jsr     set_source
        lda     #>__JUMPTAB_RUN__
        ldx     #<__JUMPTAB_SIZE__
        ldy     #>__JUMPTAB_SIZE__
        jsr     copy

        lda     #BANK_IO
        sta     CPU_PORT
        jmp     system_start

; ------------------------------------------------------------------------
; Sets where a copy comes from, and the low byte of where it goes.
;
; @param A  the source's low byte
; @param X  the source's high byte
; @param Y  the destination's low byte
; ------------------------------------------------------------------------
set_source:
        sta     copy_src
        stx     copy_src+1
        sty     copy_dst
        rts

; ------------------------------------------------------------------------
; Copies a block forwards, whole pages first, then the rest. A forward
; copy is right when the destination lies below the source, or apart.
;
; @param A  the destination's high byte (its low byte from set_source)
; @param X  the length's low byte
; @param Y  the length's high byte: the number of whole pages
; ------------------------------------------------------------------------
copy:
        sta     copy_dst+1
        stx     copy_len
        sty     copy_len+1

        ldy     #0
        ldx     copy_len+1
        beq     @tail
@page:
        lda     (copy_src),y
        sta     (copy_dst),y
        iny
        bne     @page
        inc     copy_src+1
        inc     copy_dst+1
        dex
        bne     @page

@tail:
        ldx     copy_len
        beq     @done
@byte:
        lda     (copy_src),y
        sta     (copy_dst),y
        iny
        dex
        bne     @byte
@done:
        rts
