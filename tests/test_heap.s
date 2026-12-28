; Stress test of the kernel's allocator (src/kernel/memory.s), with the
; memory KEXT (ext/reu.s) and test_swap's stand-in for the REU, under
; sim65: ROUNDS random calls on SLOTS handles, code handles and fixed
; blocks, in a heap too small for them all. Each is filled with a byte of
; its own. After every call the heap must be whole (its blocks one after
; the other up to its end) and each block there hold its byte, with a
; header that names its handle; only a purgeable one may be gone.
;
; Exits with 0, or with 1 to 9 for what was found broken (see FAIL).
;
; links: memory kext ../ext/reu zp

        .include "memory.inc"
        .include "tag.inc"
        .include "xmem.inc"

        .export _main
        .import _exit
        .import units, init_table, dma, entries, kext_take
        .import mem_init, mem_fixed_high, mem_new_code, mem_compact
        .import mem_swappable, mem_unswappable, mem_purgeable, mem_largest

; With DEBUG (test_heap_debug.s) the calls the debug build wraps go through
; their wrappers, as the jump table's do.
.macro CALLS name
        .ifdef DEBUG
        .import .ident(.concat("dbg_", .string(name)))
name    = .ident(.concat("dbg_", .string(name)))
        .else
        .import name
        .endif
.endmacro
        CALLS   mem_new_handle
        CALLS   mem_new_block
        CALLS   mem_dispose_handle
        CALLS   mem_dispose_block
        CALLS   mem_lock
        CALLS   mem_unlock
        CALLS   mem_set_size
        CALLS   mem_dispose_owner
        CALLS   mem_reallocate
        .ifdef DEBUG
        .export error_halt, owner_end   ; stand-ins
        .import wrapped_back
        .endif
        .importzp r0, r1

        .ifdef DEBUG                    ; (each call checks the heap twice)
ROUNDS          = 800
        .else
ROUNDS          = 1400
        .endif
        .ifndef SEED
SEED            = $ACE1         ; (another: -D SEED=)
        .endif
SLOTS           = 16
FAKE            = $4000         ; the stand-in's memory
FAKE_UNITS      = 4
TEST_HEAP       = $3400
TEST_END        = TEST_HEAP + $0B00
        .ifdef DEBUG                    ; owners that need no program
OWNER           = OWNER_LIBRARY
        .else
OWNER           = 20            ; the even slots'; the odd ones' the next
        .endif

; A slot's state.
S_USED          = $01
S_FIXED         = $02
S_LOCKED        = $04
S_PURGE         = $08
S_CODE          = $10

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
ptr:    .res 2
end:    .res 2

        .segment "BSS"

state:  .res SLOTS
h_lo:   .res SLOTS              ; the handle, or the fixed block's data
h_hi:   .res SLOTS
s_lo:   .res SLOTS              ; its size
s_hi:   .res SLOTS
fill:   .res SLOTS              ; its byte
seed:   .res 2
rounds: .res 2
slot:   .res 1
new_lo: .res 1
new_hi: .res 1
next:   .res 1                  ; the last fill byte given
left:   .res 2
stash:  .res 1
stops:  .res 1                  ; with DEBUG: how often mem_lock was stopped

        .segment "CODE"

.macro FAIL number
        lda     #number
        jmp     failed
.endmacro

_main:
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
        lda     #<entries
        ldx     #>entries
        ldy     #KIND_MEMORY
        jsr     kext_take
        ldx     #SLOTS - 1
        lda     #0
        sta     next
@none:
        sta     state,x
        dex
        bpl     @none
        lda     #<SEED
        sta     seed
        lda     #>SEED
        sta     seed + 1
        lda     #<ROUNDS
        sta     rounds
        lda     #>ROUNDS
        sta     rounds + 1

round:
        jsr     random
        and     #SLOTS - 1
        sta     slot
        tax
        lda     state,x
        bne     @used
        jsr     random
        jsr     make
        jmp     @check
@used:
        jsr     random
        jsr     change
@check:
        jsr     whole
        jsr     contents
        lda     rounds
        bne     :+
        dec     rounds + 1
:       dec     rounds
        lda     rounds
        ora     rounds + 1
        bne     round
        .ifdef DEBUG                    ; mem_lock was stopped at least once
        lda     stops
        bne     :+
        FAIL    12
:
        .endif
        lda     #0
        tax
        jmp     _exit

failed:
        ldx     #0
        jmp     _exit
broken:
        FAIL    9

        .ifdef DEBUG
; The kernel's error_halt: the debug build's heap check found the heap
; broken. owner_end is wrapped too; nothing here calls it.
error_halt:
        FAIL    10
owner_end:
        rts
        .endif

; mem_lock found no room: it is stopped where it called. The block is
; still out; go on (the stack was started again). With DEBUG the address
; given must be the test's own call, not the wrapper's.
stopped:
        .ifdef DEBUG
        cmp     #<(wrapped_back - 3)
        bne     :+
        cpx     #>(wrapped_back - 3)
        bne     :+
        FAIL    11
:       inc     stops
        .endif
        jmp     round

; ------------------------------------------------------------------------
; A random byte, in A.
; ------------------------------------------------------------------------
random:
        ldy     #8
@bit:
        lsr     seed + 1
        ror     seed
        bcc     @next
        lda     seed + 1
        eor     #$B4
        sta     seed + 1
@next:
        dey
        bne     @bit
        lda     seed
        eor     seed + 1
        rts

; A random size of 1 to 512, in new_lo and new_hi.
random_size:
        jsr     random
        sta     new_lo
        jsr     random
        and     #1
        sta     new_hi
        inc     new_lo
        bne     @done
        inc     new_hi
@done:
        rts

; ------------------------------------------------------------------------
; Makes something in the empty slot, by the random A: no room is fine.
; ------------------------------------------------------------------------
make:
        pha
        jsr     random_size
        lda     slot
        and     #1
        clc
        adc     #OWNER
        tay                             ; the owner
        pla
        and     #7
        beq     @code
        cmp     #1
        beq     @fixed
        lda     new_lo
        ldx     new_hi
        jsr     mem_new_handle
        ldy     #S_USED
        bne     @made
@code:
        lda     new_lo
        ldx     new_hi
        jsr     mem_new_code
        ldy     #S_USED | S_CODE
        bne     @made
@fixed:
        lda     new_lo
        ldx     new_hi
        jsr     mem_new_block
        ldy     #S_USED | S_FIXED
@made:
        bcs     no_room
        sty     left
        ldy     slot
        sta     h_lo,y
        txa
        sta     h_hi,y
        lda     left
        sta     state,y
        ; fall through

; Takes new_lo and new_hi as the slot's size and fills it anew.
filled:
        ldx     slot
        lda     new_lo
        sta     s_lo,x
        lda     new_hi
        sta     s_hi,x
        inc     next
        lda     next
        sta     fill,x
        jsr     data_of
        jsr     start
        ldx     slot
        ldy     #0
@byte:
        lda     fill,x
        sta     (ptr),y
        jsr     step
        bne     @byte
        rts

no_room:
        rts

; ------------------------------------------------------------------------
; Does something with the slot in use, by the random A.
; ------------------------------------------------------------------------
change:
        ldx     slot
        tay
        bne     :+
        jmp     owner_gone
:       and     #7
        asl     a
        tay
        lda     @calls + 1,y
        pha
        lda     @calls,y
        pha
        rts
@calls:
        .word   dispose - 1, dispose - 1, resize - 1, resize - 1
        .word   lock - 1, unlock - 1, swappable - 1, other - 1

handle_ax:
        ldx     slot
        lda     h_hi,x
        pha
        lda     h_lo,x
        tay
        pla
        tax
        tya
nothing:
        rts

dispose:
        lda     #S_FIXED
        and     state,x
        bne     @fixed
        jsr     handle_ax
        jsr     mem_dispose_handle
        jmp     @gone
@fixed:
        jsr     handle_ax
        jsr     mem_dispose_block
@gone:
        ldx     slot
        lda     #0
        sta     state,x
        rts

; Every odd slot's owner goes.
owner_gone:
        ldy     #OWNER + 1
        jsr     mem_dispose_owner
        ldx     #SLOTS - 1
        lda     #0
@odd:
        sta     state,x
        dex
        dex
        bpl     @odd
        rts

resize:
        lda     state,x
        and     #S_FIXED
        bne     nothing
        jsr     random_size
        jsr     handle_ax
        sta     r1
        stx     r1 + 1
        lda     new_lo
        ldx     new_hi
        jsr     mem_set_size
        bcs     nothing                 ; as it was
        ; What it keeps: the smaller of the sizes.
        ldx     slot
        lda     new_lo
        cmp     s_lo,x
        lda     new_hi
        sbc     s_hi,x
        bcs     @old
        lda     new_lo
        sta     s_lo,x
        lda     new_hi
        sta     s_hi,x
@old:
        lda     state,x                 ; a purged one starts anew
        and     #S_PURGE
        bne     @anew
        jsr     data_of
        jsr     one
@anew:
        ldx     slot                    ; (refilled ones lose their marks)
        jmp     filled

lock:
        lda     state,x
        and     #S_FIXED
        bne     nothing2
        jsr     handle_ax
        jsr     mem_lock
        cpx     #0
        beq     nothing2                ; purged
        ldx     slot
        lda     state,x
        ora     #S_LOCKED
        sta     state,x
nothing2:
        rts

unlock:
        lda     state,x
        and     #S_FIXED
        bne     nothing2
        lda     state,x
        and     #<~S_LOCKED
        sta     state,x
        jsr     handle_ax
        jmp     mem_unlock

swappable:
        lda     state,x
        and     #S_FIXED
        bne     nothing2
        jsr     handle_ax
        jmp     mem_swappable

other:
        jsr     random
        ldx     slot
        and     #7
        beq     @purgeable
        cmp     #1
        beq     @back
        cmp     #2
        bne     @compact
        jsr     mem_largest
        rts
@compact:
        jmp     mem_compact
@back:
        lda     state,x
        and     #S_FIXED
        bne     nothing2
        jsr     handle_ax
        jmp     mem_unswappable
@purgeable:
        lda     state,x
        and     #S_FIXED
        bne     nothing2
        lda     state,x
        ora     #S_PURGE
        sta     state,x
        jsr     handle_ax
        jmp     mem_purgeable

; ------------------------------------------------------------------------
; Points ptr at slot X's data. Z set when it has none here.
; ------------------------------------------------------------------------
data_of:
        lda     h_lo,x
        sta     ptr
        lda     h_hi,x
        sta     ptr + 1
        lda     state,x
        and     #S_FIXED
        bne     @done
        ldy     #MP_ADDRESS
        lda     (ptr),y
        pha
        iny
        lda     (ptr),y
        sta     ptr + 1
        pla
        sta     ptr
        lda     ptr + 1
@done:
        rts

; Sets left to slot X's size, for step.
start:
        lda     s_lo,x
        sta     left
        lda     s_hi,x
        sta     left + 1
        rts

; Moves ptr on by a byte. Z set when that was the last. Keeps X, Y.
step:
        inc     ptr
        bne     :+
        inc     ptr + 1
:       lda     left
        bne     :+
        dec     left + 1
:       dec     left
        lda     left
        ora     left + 1
        rts

; ------------------------------------------------------------------------
; Walks the heap: every block ends where the next starts, the last at
; its end.
; ------------------------------------------------------------------------
whole:
        lda     #<TEST_HEAP
        sta     ptr
        lda     #>TEST_HEAP
        sta     ptr + 1
@block:
        ldy     #H_SIZE + 1
        lda     (ptr),y
        bne     @large
        dey
        lda     (ptr),y
        cmp     #HEADER
        bcs     @large
        FAIL    1                       ; smaller than a header
@large:
        ldy     #H_SIZE
        lda     (ptr),y
        clc
        adc     ptr
        tax
        iny
        lda     (ptr),y
        adc     ptr + 1
        stx     ptr
        sta     ptr + 1
        cpx     #<TEST_END
        sbc     #>TEST_END
        bcc     @block
        lda     ptr
        cmp     #<TEST_END
        bne     @past
        lda     ptr + 1
        cmp     #>TEST_END
        bne     @past
        rts
@past:
        FAIL    2                       ; past the heap's end

; ------------------------------------------------------------------------
; Checks every slot in use.
; ------------------------------------------------------------------------
contents:
        ldx     #SLOTS - 1
@slot:
        lda     state,x
        beq     @next
        jsr     data_of
        jsr     one
@next:
        dex
        bpl     @slot
        rts

; Checks slot X, its data at ptr. Keeps X.
one:
        lda     ptr + 1
        beq     @purged
        cmp     #MP_OUT
        bne     @here
        lda     state,x
        and     #S_PURGE | S_CODE       ; (purged code filled anew is no code)
        cmp     #S_CODE
        beq     @not_out
        lda     state,x
        and     #S_LOCKED | S_FIXED
        beq     @done
@not_out:
        FAIL    3                       ; out, but locked or code
@purged:
        lda     state,x
        and     #S_PURGE
        bne     @gone
        FAIL    4                       ; purged, but not purgeable
@gone:
        lda     state,x
        and     #S_LOCKED
        beq     @done
        FAIL    5                       ; purged while locked
@done:
        rts

@here:
        lda     state,x
        and     #S_CODE
        beq     @header
        lda     ptr
        beq     @header
        lda     state,x
        and     #S_PURGE
        bne     @header                 ; (one filled anew is no code)
        FAIL    6                       ; code not at a page's start
@header:
        lda     ptr
        sec
        sbc     #HEADER
        sta     end
        lda     ptr + 1
        sbc     #0
        sta     end + 1
        lda     state,x
        and     #S_FIXED
        bne     @bytes
        ldy     #H_MASTER
        lda     (end),y
        cmp     h_lo,x
        bne     @master
        iny
        lda     (end),y
        cmp     h_hi,x
        beq     @bytes
@master:
        FAIL    7                       ; a header of another's
@bytes:
        jsr     start
        ldy     #0
@byte:
        lda     (ptr),y
        cmp     fill,x
        beq     :+
        FAIL    8                       ; its bytes changed
:       jsr     step
        bne     @byte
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
        jmp     broken                  ; past the stand-in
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
