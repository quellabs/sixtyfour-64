; Drivers (docs/plan.md, "The REU itself"): extensions that programs call
; directly. Once one has started, the extension manager gives its entry
; table (TAG_DRIVER) to driver_take for its kind; a program asks for the
; kind (driver_find), keeps the table's address and calls through it, as
; a library's (LIB_ENTRY). So a
; program asks for expansion memory, not for an REU, and another driver
; of the kind takes its place.
;
; An entry table (tag.inc, "Drivers"): a JMP an entry, the kind's own in
; their order (sdk/xmem.inc for KIND_MEMORY), the byte before it the
; version of that order. Entry 0 of every kind is the kernel's: when
; owners' memory goes (mem_dispose_owner, mem_dispose_from) each driver
; is told, and gives back what it holds for them.

        .include "tag.inc"

        .export driver_take, driver_find, drivers_ended
        .importzp r0

DRIVER_KINDS    = 16            ; the extensions' kinds are below it

        .segment "BSS"

entries_lo: .res DRIVER_KINDS   ; each kind's driver's entry table, or a
entries_hi: .res DRIVER_KINDS   ; high byte of 0
first:      .res 1              ; drivers_ended's owners
last:       .res 1
kind:       .res 1

        .segment "DATA"

; Calls the entry written into it.
call:   jmp     $0000

        .segment "HICODE"

; ------------------------------------------------------------------------
; Takes a driver's entry table for its kind, once it has started (ext.s).
;
; @param A  the table, low byte (X high byte)
; @param Y  the kind
; @return C  set when the kind has a driver already, or is none
; ------------------------------------------------------------------------
driver_take:
        cpy     #DRIVER_KINDS
        bcs     @done
        pha
        lda     entries_hi,y
        bne     @taken
        txa
        sta     entries_hi,y
        pla
        sta     entries_lo,y
        clc
@done:
        rts
@taken:
        pla
        sec
        rts

; ------------------------------------------------------------------------
; Gives the driver of a kind (jump table). Changes r0.
;
; @param A  the kind
; @return C  set when there is none (A/X 0); else A the entry table, low
;            byte (X high byte), Y the version of its entries
; ------------------------------------------------------------------------
driver_find:
        cmp     #DRIVER_KINDS
        bcs     @none
        tax
        lda     entries_hi,x
        beq     @none
        sta     r0+1
        lda     entries_lo,x
        sta     r0
        bne     @low
        dec     r0+1
@low:
        dec     r0                      ; the byte before it: the version
        ldy     #0
        lda     (r0),y
        tay
        lda     entries_lo,x
        pha
        lda     entries_hi,x
        tax
        pla
        clc
        rts
@none:
        lda     #0
        tax
        sec
        rts

; ------------------------------------------------------------------------
; Tells every driver that owners' memory went (entry 0), from
; mem_dispose_owner and mem_dispose_from. Changes r0 to r3.
;
; @param Y  the first owner
; @param A  the last ($FF: every one from the first on)
; ------------------------------------------------------------------------
drivers_ended:
        sta     last
        sty     first
        ldx     #DRIVER_KINDS - 1
@kind:
        lda     entries_hi,x
        beq     @next
        sta     call + 2
        lda     entries_lo,x
        sta     call + 1
        stx     kind
        ldy     first
        lda     last
        jsr     call
        ldx     kind
@next:
        dex
        bne     @kind                   ; kind 0 is none
        rts
