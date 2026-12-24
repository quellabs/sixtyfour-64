; KEXTs' entry tables (docs/plan.md, "The REU itself"): KEXTs (kernel
; extensions) that programs call directly. Once one has started, the
; extension manager gives its entry table (TAG_TABLE) to kext_take for
; its kind; a program asks for the kind (kext_find), keeps the table's
; address and calls through it, as a library's (LIB_ENTRY). So a program
; asks for expansion memory, not for an REU, and another KEXT of the
; kind takes its place.
;
; An entry table (tag.inc, "Entry tables"): a JMP an entry, the kind's
; own in their order (sdk/xmem.inc for KIND_MEMORY), the byte before it
; the version of that order. Entry 0 of every kind is the kernel's: when
; owners' memory goes (mem_dispose_owner, mem_dispose_from) each KEXT is
; told, and gives back what it holds for them.

        .include "tag.inc"

        .export kext_take, kext_find, kext_none, kexts_ended, call_r0
        .importzp r0
        .import mem_xm

KEXT_KINDS      = 7             ; the extensions' kinds are below it
        .assert KIND_SERIAL < KEXT_KINDS, error, "a kind too high"

        .segment "BSS"

entries_lo: .res KEXT_KINDS     ; each kind's KEXT's entry table, or a
entries_hi: .res KEXT_KINDS     ; high byte of 0


        .segment "BOOT"                 ; extensions start only then

; ------------------------------------------------------------------------
; Takes a KEXT's entry table for its kind, once it has started (ext.s).
;
; @param A  the table, low byte (X high byte)
; @param Y  the kind
; @return C  set when the kind has an entry table already, or is none
;
; The memory KEXT's goes to the allocator too, which calls its entries
; itself (mem_xm).
; ------------------------------------------------------------------------
kext_take:
        cpy     #KEXT_KINDS
        bcs     @done
        pha
        lda     entries_hi,y
        cmp     #1                      ; C set: taken
        bcs     @taken
        txa
        sta     entries_hi,y
@taken:
        pla
        bcs     @done
        sta     entries_lo,y
        cpy     #KIND_MEMORY
        clc
        bne     @done
        jmp     mem_xm                  ; C clear after it
@done:
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Gives the entry table of a kind's KEXT. Uses no zero page.
;
; @param A  the kind
; @return C  set when there is none (A/X 0); else A the entry table, low
;            byte (X high byte), Y the version of its entries
; ------------------------------------------------------------------------
kext_find:
        cmp     #KEXT_KINDS
        bcs     kext_none
        tax
        ldy     entries_hi,x
        beq     kext_none
        dey                             ; a page below the table, plus $FF:
        sty     @version + 2            ; the byte before it, the version
        lda     entries_lo,x
        sta     @version + 1
        ldx     #$FF
@version:
        ldy     $FF00,x                 ; (its address written above)
        ldx     @version + 2
        inx
        clc
        rts
kext_none:                              ; also where only failing is wanted (ext.s)
        lda     #0
        tax
        sec
        rts

; ------------------------------------------------------------------------
; Tells every KEXT that owners' memory went (entry 0), from
; mem_dispose_owner and mem_dispose_from. Changes r0 to r3.
;
; @param Y  the first owner
; @param A  the last ($FF: every one from the first on)
; ------------------------------------------------------------------------
kexts_ended:
        sta     @last + 1
        sty     @first + 1
        ldx     #KEXT_KINDS - 1
@kind:
        lda     entries_hi,x
        beq     @next
        sta     r0+1
        lda     entries_lo,x
        sta     r0
        txa                             ; X on the stack round the call
        pha
@first:
        ldy     #0                      ; the owners, written above
@last:
        lda     #0
        jsr     call_r0
        pla
        tax
@next:
        dex
        bne     @kind                   ; kind 0 is none
        rts

; ------------------------------------------------------------------------
; Jumps to the routine r0 points at: jsr call_r0 calls it.
; ------------------------------------------------------------------------
call_r0:
        jmp     (r0)
