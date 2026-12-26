; Unit test of the KEXTs' entry tables (src/kernel/kext.s), run under
; sim65: a KEXT's entry table taken for its kind (as the extension
; manager does from its tag) and found by it, with
; its version; a second for the kind refused; owners' memory going told
; to each KEXT (entry 0), and through mem_dispose_owner.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: kext memory zp

        .include "memory.inc"
        .include "tag.inc"

        .export _main
        .import _exit
        .import kext_take, kext_find, kexts_ended
        .import mem_init, mem_dispose_owner
        .importzp r0, r1
        .import owners_to_end           ; the allocator's: notes the owners that go

TEST_HEAP       = $8000

        .segment "BSS"

check:  .res 1
got_y:  .res 1                  ; what entry 0 was given
got_a:  .res 1
calls:  .res 1                  ; how often

        .segment "CODE"

; Fails unless A (low) and X (high) are the 16-bit value.
.macro EXPECT_AX value
        inc     check
        cmp     #<(value)
        beq     :+
        jmp     fail
:       cpx     #>(value)
        beq     :+
        jmp     fail
:
.endmacro

.macro EXPECT_CC
        inc     check
        bcc     :+
        jmp     fail
:
.endmacro
.macro EXPECT_CS
        inc     check
        bcs     :+
        jmp     fail
:
.endmacro

; A KEXT's entry table: entry 0 the kernel's, one of its own.
        KEXT_TABLE 7
table:  jmp     ended
        jmp     ended

_main:
        lda     #0
        sta     check
        sta     calls

        ; 1-2: nothing is found before an entry table is added.
        lda     #KIND_MEMORY
        jsr     kext_find
        EXPECT_CS
        EXPECT_AX 0

        ; 3-6: added, it is found for its kind, with its version.
        lda     #<table
        ldx     #>table
        ldy     #KIND_MEMORY
        jsr     kext_take
        EXPECT_CC
        lda     #KIND_MEMORY
        jsr     kext_find
        EXPECT_CC
        EXPECT_AX table
        tya
        ldx     #0
        EXPECT_AX 7

        ; 7-9: a second for the kind, and a kind past the extensions',
        ; refused; another kind has none.
        lda     #<ended
        ldx     #>ended
        ldy     #KIND_MEMORY
        jsr     kext_take
        EXPECT_CS
        ldy     #16
        jsr     kext_take
        EXPECT_CS
        lda     #KIND_PRINTER
        jsr     kext_find
        EXPECT_CS

        ; 10-11: owners' memory going is told to it: the first and last
        ; owner to go, as the allocator has them noted.
        ldy     #20
        lda     #$FF
        jsr     owners_to_end
        jsr     kexts_ended
        lda     got_y
        ldx     got_a
        EXPECT_AX 20 + 256 * $FF
        lda     calls
        ldx     #0
        EXPECT_AX 1

        ; 12-13: and from mem_dispose_owner, the owner first and last.
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0+1
        lda     #<(TEST_HEAP + 1024)
        sta     r1
        lda     #>(TEST_HEAP + 1024)
        sta     r1+1
        jsr     mem_init
        ldy     #21
        jsr     mem_dispose_owner
        lda     got_y
        ldx     got_a
        EXPECT_AX 21 + 256 * 21
        lda     calls
        ldx     #0
        EXPECT_AX 2

        lda     #0
        tax
        jmp     _exit

; The KEXT's entry 0: keeps what it was given.
ended:
        sty     got_y
        sta     got_a
        inc     calls
        rts

fail:
        lda     check
        ldx     #0
        jmp     _exit
