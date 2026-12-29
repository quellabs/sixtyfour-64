; The debug build's allocator and heap check (shake in src/kernel/memory.s,
; src/kernel/debug.s) under sim65. An allocation moves a handle's block,
; leaves a locked one and purges a purgeable one; the room left holds
; POISON. The wrappers pass arguments and results through, and each
; check stops with its number, the call's address and whether the heap
; was whole before the call.
;
; Exits with 0, or with the number of what went wrong (see FAIL).
;
; links: memory debug kext zp
; defines: DEBUG

        .include "memory.inc"
        .include "tag.inc"

        .export _main
        .export error_halt, owner_end   ; stand-ins
        .import _exit
        .import mem_init, mem_fixed_high, mem_new_handle, mem_new_block
        .import mem_new_code, mem_lock, mem_purgeable, mem_dispose_block
        .import dbg_mem_new_block, dbg_mem_new_handle, dbg_mem_lock
        .import dbg_mem_unlock, dbg_mem_set_size, dbg_mem_dispose_block
        .importzp r0, r1, groups

TEST_HEAP       = $3400
TEST_END        = TEST_HEAP + $0800
OWNER           = OWNER_MAIN
STRANGER        = 20            ; an owner with no program
SIZE            = 40            ; the handles'
FILL            = $A5
POISON          = $FF

; Where the page's text has what is looked at (debug.s).
T_RULE          = 11
T_CALL          = 46
T_WHOLE         = 75

        .segment "ZEROPAGE"

ptr:    .res 2
old:    .res 2

        .segment "BSS"

h_a:    .res 2                  ; a plain handle
h_b:    .res 2                  ; a locked one
h_c:    .res 2                  ; a purgeable one
h_d:    .res 2                  ; one made through the wrapper
old_a:  .res 2
old_b:  .res 2
block:  .res 2                  ; a fixed block
kept:   .res 2
expect: .res 1                  ; the check expected to fail, 0: none
whole:  .res 1                  ; 'y' or 'n': the page's last word
sp_at:  .res 1
resume: .res 2
call:   .res 2                  ; the call's address, when looked at

        .segment "CODE"

.macro FAIL number
        lda     #number
        jmp     failed
.endmacro

; A handle of SIZE bytes: its handle in A and X.
.macro NEW_HANDLE
        lda     #SIZE
        ldx     #0
        ldy     #OWNER
        jsr     mem_new_handle
.endmacro

; From here to DONE with the same label the check `number` must fail, the
; page saying `answer` to whether the heap was whole before the call.
.macro FAULT number, answer, after
        lda     #number
        sta     expect
        lda     #answer
        sta     whole
        lda     #<after
        sta     resume
        lda     #>after
        sta     resume + 1
        tsx
        stx     sp_at
.endmacro
.macro DONE number, after
        FAIL    number                  ; it came back: nothing was found
after:
        lda     #0
        sta     expect
.endmacro

_main:
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0 + 1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1 + 1
        jsr     mem_init
        jsr     mem_fixed_high
        lda     #0
        sta     expect
        sta     call + 1

        ; 1 to 9: an allocation moves what may move.
        NEW_HANDLE
        bcc     :+
        FAIL    1
:       sta     h_a
        stx     h_a + 1
        NEW_HANDLE
        sta     h_b
        stx     h_b + 1
        jsr     mem_lock
        NEW_HANDLE
        sta     h_c
        stx     h_c + 1
        jsr     mem_purgeable

        lda     h_a                     ; a filled, where it is now
        ldx     h_a + 1
        jsr     address
        sta     old_a
        stx     old_a + 1
        ldy     #SIZE - 1
        lda     #FILL
:       sta     (ptr),y
        dey
        bpl     :-
        lda     h_b
        ldx     h_b + 1
        jsr     address
        sta     old_b
        stx     old_b + 1

        jsr     new_block
        sta     block
        stx     block + 1

        lda     h_a                     ; a: elsewhere, with what it held
        ldx     h_a + 1
        jsr     address
        cmp     old_a
        bne     :+
        cpx     old_a + 1
        bne     :+
        FAIL    2
:       ldy     #SIZE - 1
:       lda     (ptr),y
        cmp     #FILL
        beq     :+
        FAIL    3
:       dey
        bpl     :--
        lda     old_a                   ; where it was: POISON
        sta     old
        lda     old_a + 1
        sta     old + 1
        ldy     #SIZE - 1
:       lda     (old),y
        cmp     #POISON
        beq     :+
        FAIL    4
:       dey
        bpl     :--
        lda     h_b                     ; b: where it was
        ldx     h_b + 1
        jsr     address
        cmp     old_b
        bne     :+
        cpx     old_b + 1
        beq     :++
:       FAIL    5
:       lda     h_c                     ; c: gone
        ldx     h_c + 1
        jsr     address
        txa
        beq     :+
        FAIL    6
:
        lda     h_a                     ; once more: a moves again
        ldx     h_a + 1
        jsr     address
        sta     old_a
        stx     old_a + 1
        jsr     new_block
        lda     h_a
        ldx     h_a + 1
        jsr     address
        cmp     old_a
        bne     :+
        cpx     old_a + 1
        bne     :+
        FAIL    7
:       ldy     #SIZE - 1
:       lda     (ptr),y
        cmp     #FILL
        beq     :+
        FAIL    8
:       dey
        bpl     :--

        ; 10 to 19: the wrappers pass arguments and results through, the
        ; heap whole.
        lda     #SIZE
        ldx     #0
        ldy     #OWNER
        jsr     dbg_mem_new_handle
        bcc     :+
        FAIL    10
:       sta     h_d
        stx     h_d + 1
        jsr     dbg_mem_lock            ; A and X: where its block is
        sta     kept
        stx     kept + 1
        lda     h_d
        ldx     h_d + 1
        jsr     address
        cmp     kept
        bne     :+
        cpx     kept + 1
        beq     :++
:       FAIL    11
:       ldy     #0                      ; (locked: it stays for this)
        lda     #FILL
        sta     (ptr),y
        lda     h_d
        ldx     h_d + 1
        jsr     dbg_mem_unlock
        lda     h_d                     ; r1 the handle, A and X the size
        sta     r1
        lda     h_d + 1
        sta     r1 + 1
        lda     #<(SIZE * 2)
        ldx     #>(SIZE * 2)
        jsr     dbg_mem_set_size
        bcc     :+
        FAIL    12
:       lda     h_d
        ldx     h_d + 1
        jsr     address
        ldy     #0
        lda     (ptr),y
        cmp     #FILL
        beq     :+
        FAIL    13
:
        ; 20 on: each check, the heap broken by hand and mended after.

        ; Check 2: a block of no size.
        jsr     header                  ; ptr the fixed block's header
        ldy     #H_SIZE
        lda     (ptr),y
        sta     kept
        lda     #0
        sta     (ptr),y
        FAULT   2, 'n', found1
        jsr     wrapped_call
        DONE    20, found1
        jsr     header
        ldy     #H_SIZE
        lda     kept
        sta     (ptr),y

        ; Check 3: a flag no block has.
        ldy     #H_FLAGS
        lda     (ptr),y
        sta     kept
        ora     #%00010000
        sta     (ptr),y
        FAULT   3, 'n', found2
        jsr     wrapped_call
        DONE    21, found2
        jsr     header
        ldy     #H_FLAGS
        lda     kept
        sta     (ptr),y

        ; Check 4: a master pointer that names another place.
        lda     h_b
        sta     ptr
        lda     h_b + 1
        sta     ptr + 1
        ldy     #MP_ADDRESS
        lda     (ptr),y
        sta     kept
        eor     #$02
        sta     (ptr),y
        FAULT   4, 'n', found3
        jsr     wrapped_call
        DONE    22, found3
        lda     h_b
        sta     ptr
        lda     h_b + 1
        sta     ptr + 1
        ldy     #MP_ADDRESS
        lda     kept
        sta     (ptr),y

        ; Check 1: a group that is no group's block.
        lda     groups
        sec
        sbc     #HEADER
        sta     ptr
        lda     groups + 1
        sbc     #0
        sta     ptr + 1
        ldy     #H_FLAGS
        lda     #BK_FIXED
        sta     (ptr),y
        FAULT   1, 'n', found4
        jsr     wrapped_call
        DONE    23, found4
        lda     groups
        sec
        sbc     #HEADER
        sta     ptr
        lda     groups + 1
        sbc     #0
        sta     ptr + 1
        ldy     #H_FLAGS
        lda     #BK_GROUP
        sta     (ptr),y

        ; Check 6: a block of an owner with no program; with code of its
        ; own, the same block is in order.
        lda     #8
        ldx     #0
        ldy     #STRANGER
        jsr     mem_new_block
        sta     kept
        stx     kept + 1
        FAULT   6, 'n', found5
        jsr     wrapped_call
        DONE    24, found5
        lda     #8
        ldx     #0
        ldy     #STRANGER
        clc
        jsr     mem_new_code
        bcc     :+
        FAIL    25
:       jsr     wrapped_call            ; (no check is expected to fail)

        ; Check 5, found after the call: a handle's block given back as
        ; a fixed block. The page has the call's address.
        lda     h_b
        ldx     h_b + 1
        jsr     address
        sta     kept
        stx     kept + 1
        lda     #<bad_call
        sta     call
        lda     #>bad_call
        sta     call + 1
        FAULT   5, 'y', found6
        lda     kept
        ldx     kept + 1
bad_call:
        jsr     dbg_mem_dispose_block
        DONE    26, found6

        lda     #0
        tax
        jmp     _exit

failed:
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; A call through a wrapper that changes nothing: a's block unlocked.
; ------------------------------------------------------------------------
wrapped_call:
        lda     h_a
        ldx     h_a + 1
        jmp     dbg_mem_unlock

; ------------------------------------------------------------------------
; A fixed block of 8 bytes: its data in A and X.
; ------------------------------------------------------------------------
new_block:
        lda     #8
        ldx     #0
        ldy     #OWNER
        jsr     mem_new_block
        bcc     :+
        FAIL    9
:       rts

; ------------------------------------------------------------------------
; Where the block of the handle in A and X is: in A and X, and in ptr.
; ------------------------------------------------------------------------
address:
        sta     ptr
        stx     ptr + 1
        ldy     #MP_ADDRESS + 1
        lda     (ptr),y
        tax
        dey
        lda     (ptr),y
        sta     ptr
        stx     ptr + 1
        rts

; ------------------------------------------------------------------------
; Points ptr at the header of the fixed block made first.
; ------------------------------------------------------------------------
header:
        lda     block
        sec
        sbc     #HEADER
        sta     ptr
        lda     block + 1
        sbc     #0
        sta     ptr + 1
        rts

; ------------------------------------------------------------------------
; The kernel's error_halt: the heap check's page, its text in A and X.
; Unexpected, or another check, or another answer, or another address for
; the call: the test fails (90 to 93). Else it goes on after DONE.
; ------------------------------------------------------------------------
error_halt:
        sta     ptr
        stx     ptr + 1
        lda     expect
        bne     :+
        FAIL    90
:       ora     #'0'
        ldy     #T_RULE
        cmp     (ptr),y
        beq     :+
        FAIL    91
:       ldy     #T_WHOLE
        lda     (ptr),y
        cmp     whole
        beq     :+
        FAIL    92
:       lda     call + 1
        beq     @go
        ldy     #T_CALL
        jsr     digits
        cmp     call + 1
        bne     :+
        jsr     digits
        cmp     call
        beq     @go
:       FAIL    93
@go:
        ldx     sp_at
        txs
        jmp     (resume)

; ------------------------------------------------------------------------
; Reads two hexadecimal digits of the text at ptr + Y: the byte in A, Y
; two on.
; ------------------------------------------------------------------------
digits:
        jsr     @digit
        asl
        asl
        asl
        asl
        sta     old
        jsr     @digit
        ora     old
        rts
@digit:
        lda     (ptr),y
        iny
        cmp     #'A'
        bcc     :+
        sbc     #'A' - 10 - '0'
:       sec
        sbc     #'0'
        rts

; The debug build wraps owner_end too; nothing here calls it.
owner_end:
        rts
