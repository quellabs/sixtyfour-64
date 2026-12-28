; Unit test of step B (docs/plan.md): swappable handles in the kernel's
; allocator (src/kernel/memory.s) going out to expansion memory and back,
; through the memory KEXT (ext/reu.s, found by its kind as the kernel
; finds it), run under sim65 with a stand-in for the REU as test_reu's:
; 8 units of plain memory at FAKE.
;
; A heap of 2 KiB holds three handles of 512 bytes. First with no KEXT:
; a fourth has no room, and the marks stay. Then with one: marking takes
; no place, a fourth sends the one locked longest ago out (its place in
; its master pointer), locking brings it back whole and gives the place
; back, an unmarked handle never goes out, giving an owner's memory back
; gives its places back. Last, locking one with every other block locked
; or unmarked stops the program, as a BRK where it called (MAIN_BRK).
;
; Between, the ways a block out is given up: a handle out given back,
; filled anew, or failing to come back and then its owner's memory gone,
; each giving its place back; and with the REU full, nothing taken, the
; master pointers as they were and the marks kept, a block going out
; once there is room there again. And a swappable block grown where
; moving it finds no room: out, and back at its new size.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: memory kext ../ext/reu zp

        .include "memory.inc"
        .include "tag.inc"
        .include "xmem.inc"

        .export _main
        .import _exit
        .import units, init_table, dma, entries
        .import mem_init, mem_new_handle, mem_lock, mem_unlock
        .import mem_swappable, mem_dispose_owner, mem_set_size
        .import mem_dispose_handle, mem_reallocate
        .import kext_take
        .importzp r0, r1, r2, r3

x_size          = entries + 3 * XM_SIZE
x_alloc         = entries + 3 * XM_ALLOC
x_free          = entries + 3 * XM_FREE

FAKE            = $4000         ; the stand-in's memory
FAKE_UNITS      = 8
TEST_HEAP       = $3400
TEST_END        = TEST_HEAP + 2048
SIZE            = 512           ; each handle's
OWNER           = 20

REU_C64         = $DF02
REU_REU         = $DF04
REU_LENGTH      = $DF07
REU_CONTROL     = $DF0A

        .segment "ROOM"         ; at MAIN_ROOM: the main program's entries

        .res    MAIN_BRK - MAIN_ROOM
        jmp     stopped

        .segment "ZEROPAGE"

from:   .res 2                  ; the stand-in's pointers
to:     .res 2
ptr:    .res 2                  ; a block's data

        .segment "BSS"

check:  .res 1                  ; the number of the check running
h_a:    .res 2                  ; the handles
h_b:    .res 2
h_c:    .res 2
h_d:    .res 2
taken:  .res 2                  ; units taken to fill the REU
left:   .res 2                  ; the stand-in's bytes to go
stash:  .res 1                  ; not 0: the C64 to the REU
fill:   .res 1                  ; the byte a block is filled with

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

; A new handle of SIZE bytes into var, filled with byte; C as given.
.macro NEW var, byte
        lda     #<SIZE
        ldx     #>SIZE
        ldy     #OWNER
        jsr     mem_new_handle
        sta     var
        stx     var + 1
        php
        bcs     :+
        jsr     address_of
        sta     ptr
        stx     ptr + 1
        lda     #byte
        jsr     fill_at
:       plp
.endmacro

; Fails unless the handle's block is out (or, EXPECT_IN, there).
.macro EXPECT_OUT var
        lda     var
        ldx     var + 1
        jsr     address_of
        txa
        ldx     #0
        EXPECT_AX MP_OUT
.endmacro
.macro EXPECT_IN var
        lda     var
        ldx     var + 1
        jsr     address_of
        jsr     is_real
        EXPECT_CC
.endmacro

; Locks the handle and fails unless its data are all byte.
.macro EXPECT_DATA var, byte
        lda     var
        ldx     var + 1
        jsr     mem_lock
        sta     ptr
        stx     ptr + 1
        lda     #byte
        jsr     all_are
        EXPECT_CC
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        lda     #$20                    ; JSR
        sta     dma
        lda     #<fake_dma
        sta     dma + 1
        lda     #>fake_dma
        sta     dma + 2
        lda     #FAKE_UNITS
        sta     units
        lda     #0
        sta     units + 1
        jsr     init_table
        jsr     new_heap

        ; 1-3: no KEXT: marked, it stays as any handle; a fourth has no
        ; room, and the mark stays.
        NEW     h_a, 'A'
        EXPECT_CC
        lda     h_a
        ldx     h_a + 1
        jsr     mem_swappable
        NEW     h_b, 'B'
        NEW     h_c, 'C'
        NEW     h_d, 'D'
        EXPECT_CS
        lda     h_a
        ldx     h_a + 1
        jsr     flags_of
        and     #BF_SWAP
        ldx     #0
        EXPECT_AX BF_SWAP
        ldy     #OWNER
        jsr     mem_dispose_owner

        ; With the KEXT, as the extension manager gives it.
        jsr     new_heap
        lda     #<entries
        ldx     #>entries
        ldy     #KIND_MEMORY
        jsr     kext_take

        ; 4-7: three marked: each with BF_SWAP, no place taken yet.
        NEW     h_a, 'A'
        NEW     h_b, 'B'
        NEW     h_c, 'C'
        jsr     mark_all
        lda     h_c
        ldx     h_c + 1
        jsr     flags_of
        and     #BF_SWAP
        ldx     #0
        EXPECT_AX BF_SWAP
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1
        EXPECT_IN h_a
        EXPECT_IN h_c

        ; 8-11: a fourth, unmarked: A (locked longest ago, never) goes out,
        ; to a place in a pool unit.
        NEW     h_d, 'D'
        EXPECT_CC
        EXPECT_OUT h_a
        EXPECT_IN h_b
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 2

        ; 12-14: A locked: back whole; B out for it; D stays.
        EXPECT_DATA h_a, 'A'
        EXPECT_OUT h_b
        EXPECT_IN h_d

        ; 15-17: B locked, A held: C out, B back whole.
        EXPECT_DATA h_b, 'B'
        EXPECT_OUT h_c
        EXPECT_IN h_a

        ; 18-19: A let go, C given its size again while out: back first,
        ; whole (A out for it).
        lda     h_a
        ldx     h_a + 1
        jsr     mem_unlock
        lda     h_c
        sta     r1
        lda     h_c + 1
        sta     r1 + 1
        lda     #<SIZE
        ldx     #>SIZE
        jsr     mem_set_size
        EXPECT_CC
        EXPECT_DATA h_c, 'C'

        ; 20-21: the owner's memory gone: its places too, the pool unit
        ; back; D's data were never moved out (unmarked).
        lda     h_d
        ldx     h_d + 1
        jsr     address_of
        jsr     is_real
        EXPECT_CC
        ldy     #OWNER
        jsr     mem_dispose_owner
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1

        jsr     cleanup_checks

        ; 41-42: A grown to twice its size, B swappable, C locked: moving
        ; it finds only B's room (and the end's), as its own block is in
        ; the way; so it goes out and comes back at its new size, whole.
        jsr     new_heap
        NEW     h_a, 'A'
        NEW     h_b, 'B'
        NEW     h_c, 'C'
        lda     h_a
        ldx     h_a + 1
        jsr     mem_swappable
        lda     h_b
        ldx     h_b + 1
        jsr     mem_swappable
        lda     h_c
        ldx     h_c + 1
        jsr     mem_lock
        lda     h_a
        sta     r1
        lda     h_a + 1
        sta     r1 + 1
        lda     #<(2 * SIZE)
        ldx     #>(2 * SIZE)
        jsr     mem_set_size
        EXPECT_CC
        EXPECT_DATA h_a, 'A'
        ldy     #OWNER
        jsr     mem_dispose_owner

        ; 43: no room for a lock: everything else locked or unmarked. A
        ; out for D, B and C locked: locking A stops the program where it
        ; called.
        jsr     new_heap
        NEW     h_a, 'A'
        NEW     h_b, 'B'
        NEW     h_c, 'C'
        jsr     mark_all
        NEW     h_d, 'D'                ; A out
        lda     h_b
        ldx     h_b + 1
        jsr     mem_lock
        lda     h_c
        ldx     h_c + 1
        jsr     mem_lock
        inc     check
        lda     h_a
        ldx     h_a + 1
lock_call:
        jsr     mem_lock
        jmp     fail                    ; it returned

; MAIN_BRK: A/X where the program was stopped.
stopped:
        cmp     #<lock_call
        bne     @wrong
        cpx     #>lock_call
        bne     @wrong
        lda     #0
        tax
        jmp     _exit
@wrong:
        jmp     fail

; ------------------------------------------------------------------------
; The ways a block out is given up, and a full REU.
; ------------------------------------------------------------------------
cleanup_checks:
        ; 22-24: A out given back (mem_dispose_handle): its place back
        ; (the pool unit with it), its master pointer no longer out.
        jsr     four_a_out
        lda     h_a
        ldx     h_a + 1
        jsr     mem_dispose_handle
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1
        lda     h_a
        ldx     h_a + 1
        jsr     address_of
        txa
        ldx     #0
        EXPECT_AX 0
        ldy     #OWNER
        jsr     mem_dispose_owner

        ; 25-28: A out filled anew (mem_reallocate), with room for it (D
        ; given back): its place back, a block of its own.
        jsr     four_a_out
        lda     h_d
        ldx     h_d + 1
        jsr     mem_dispose_handle
        lda     h_a
        sta     r1
        lda     h_a + 1
        sta     r1 + 1
        lda     #<SIZE
        ldx     #>SIZE
        jsr     mem_reallocate
        EXPECT_CC
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1
        EXPECT_IN h_a
        ldy     #OWNER
        jsr     mem_dispose_owner

        ; 29-33: A out, no room to bring it back (B, C and D locked):
        ; mem_set_size fails, A stays out with its place; its owner's
        ; memory gone, the place goes too.
        jsr     four_a_out
        jsr     lock_bcd
        lda     h_a
        sta     r1
        lda     h_a + 1
        sta     r1 + 1
        lda     #<SIZE
        ldx     #>SIZE
        jsr     mem_set_size
        EXPECT_CS
        EXPECT_OUT h_a
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 2
        ldy     #OWNER
        jsr     mem_dispose_owner
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1

        ; 34-40: the REU full (all its units another owner's): a fourth
        ; has no room, nothing went out, the marks stay, nothing taken.
        ; The units given back, a fourth again: B (A is locked) goes out.
        jsr     x_size
        ldy     #OWNER + 1
        jsr     x_alloc
        sta     taken
        stx     taken + 1
        EXPECT_CC
        jsr     new_heap
        NEW     h_a, 'A'
        NEW     h_b, 'B'
        NEW     h_c, 'C'
        jsr     mark_all
        NEW     h_d, 'D'
        EXPECT_CS
        lda     h_a
        ldx     h_a + 1
        jsr     flags_of
        and     #BF_SWAP
        ldx     #0
        EXPECT_AX BF_SWAP
        EXPECT_DATA h_a, 'A'
        jsr     x_size
        EXPECT_AX 0
        lda     taken
        ldx     taken + 1
        jsr     x_free
        NEW     h_d, 'D'
        EXPECT_CC
        EXPECT_OUT h_b
        ldy     #OWNER
        jmp     mem_dispose_owner

; ------------------------------------------------------------------------
; A new heap with A, B and C marked, then D: A goes out.
; ------------------------------------------------------------------------
four_a_out:
        jsr     new_heap
        NEW     h_a, 'A'
        NEW     h_b, 'B'
        NEW     h_c, 'C'
        jsr     mark_all
        NEW     h_d, 'D'
        EXPECT_OUT h_a
        rts

; ------------------------------------------------------------------------
; Locks B, C and D.
; ------------------------------------------------------------------------
lock_bcd:
        lda     h_b
        ldx     h_b + 1
        jsr     mem_lock
        lda     h_c
        ldx     h_c + 1
        jsr     mem_lock
        lda     h_d
        ldx     h_d + 1
        jmp     mem_lock

; ------------------------------------------------------------------------
; Makes the heap anew, empty.
; ------------------------------------------------------------------------
new_heap:
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0+1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1+1
        jmp     mem_init

; ------------------------------------------------------------------------
; Marks A, B and C swappable.
; ------------------------------------------------------------------------
mark_all:
        lda     h_a
        ldx     h_a + 1
        jsr     mem_swappable
        lda     h_b
        ldx     h_b + 1
        jsr     mem_swappable
        lda     h_c
        ldx     h_c + 1
        jmp     mem_swappable

; ------------------------------------------------------------------------
; Fills SIZE bytes at ptr with A.
; ------------------------------------------------------------------------
fill_at:
        ldy     #0
        ldx     #>SIZE
@byte:
        sta     (ptr),y
        iny
        bne     @byte
        inc     ptr + 1
        dex
        bne     @byte
        rts

; ------------------------------------------------------------------------
; Tells whether all SIZE bytes at ptr are A.
;
; @return C  clear when they are
; ------------------------------------------------------------------------
all_are:
        sta     fill
        ldy     #0
        ldx     #>SIZE
@byte:
        lda     (ptr),y
        cmp     fill
        bne     @no
        iny
        bne     @byte
        inc     ptr + 1
        dex
        bne     @byte
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; The address in the master pointer of the handle A/X.
;
; @return A  low byte (X high byte)
; ------------------------------------------------------------------------
address_of:
        sta     ptr
        stx     ptr + 1
        ldy     #MP_ADDRESS + 1
        lda     (ptr),y
        tax
        dey
        lda     (ptr),y
        rts

; ------------------------------------------------------------------------
; Tells whether A/X is a block's data address in the heap.
;
; @return C  clear when it is
; ------------------------------------------------------------------------
is_real:
        cpx     #>TEST_HEAP
        bcc     @no
        cpx     #>TEST_END
        bcs     @no
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; The flags of the block of the handle A/X (there).
;
; @return A  its H_FLAGS
; ------------------------------------------------------------------------
flags_of:
        jsr     address_of
        sec
        sbc     #HEADER
        sta     ptr
        txa
        sbc     #0
        sta     ptr + 1
        ldy     #H_FLAGS
        lda     (ptr),y
        rts

; ------------------------------------------------------------------------
; The stand-in's copy, as test_reu's: the REU registers' bytes moved one
; at a time between the C64 address and FAKE plus the REU address.
;
; @param A  the command (bit 0: fetch)
; ------------------------------------------------------------------------
fake_dma:
        and     #1
        eor     #1
        sta     stash
        lda     REU_REU + 2
        beq     :+
        jmp     fail                    ; past the stand-in
:       lda     REU_LENGTH
        sta     left
        lda     REU_LENGTH + 1
        sta     left + 1
        ldy     #0
@byte:
        lda     REU_C64
        sta     from
        lda     REU_C64 + 1
        sta     from + 1
        lda     REU_REU
        sta     to
        lda     REU_REU + 1
        clc
        adc     #>FAKE
        sta     to + 1
        lda     stash
        beq     @fetch
        lda     (from),y
        sta     (to),y
        jmp     @moved
@fetch:
        lda     (to),y
        sta     (from),y
@moved:
        bit     REU_CONTROL
        bmi     @reu                    ; the C64 address stays
        inc     REU_C64
        bne     @reu
        inc     REU_C64 + 1
@reu:
        inc     REU_REU
        bne     @count
        inc     REU_REU + 1
@count:
        lda     left
        bne     :+
        dec     left + 1
:       dec     left
        lda     left
        ora     left + 1
        bne     @byte
        lda     #1
        sta     REU_LENGTH
        lda     #0
        sta     REU_LENGTH + 1
        rts

fail:
        lda     check
        ldx     #0
        jmp     _exit
