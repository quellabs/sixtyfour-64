; Unit test of the REU's allocator and copying (ext/reu.s), run under
; sim65 with a stand-in for the REU: 8 units (32 KiB) of plain memory at
; FAKE, copied to and from as the REU would, its registers moving on.
; Its entries are called through its entry table, as a program does.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../ext/reu zp

        .include "memory.inc"
        .include "tag.inc"
        .include "xmem.inc"

        .export _main
        .import _exit
        .import units, init_table, dma, entries

; Its entries.
x_ended         = entries + 3 * XM_ENDED
x_size          = entries + 3 * XM_SIZE
x_alloc         = entries + 3 * XM_ALLOC
x_free          = entries + 3 * XM_FREE
x_stash         = entries + 3 * XM_STASH
x_fetch         = entries + 3 * XM_FETCH
x_take          = entries + 3 * XM_TAKE
x_give          = entries + 3 * XM_GIVE
x_out           = entries + 3 * XM_OUT
x_look          = entries + 3 * XM_LOOK
x_in            = entries + 3 * XM_IN
x_drop          = entries + 3 * XM_DROP
x_owned         = entries + 3 * XM_OWNED
        .importzp r0, r1, r2, r3

FAKE            = $4000         ; the stand-in's memory
FAKE_UNITS      = 8
COPY_LEN        = 1000          ; more than a piece (512)
COPY_AT         = 100           ; into the block
BLOCK           = $C400         ; a heap block's stand-in, past the stack
BIG             = 5000          ; its size: 20 pages, 2 units of their own
SMALL           = 600           ; 3 pages, in a pool unit

REU_C64         = $DF02
REU_REU         = $DF04
REU_LENGTH      = $DF07
REU_CONTROL     = $DF0A

        .segment "ZEROPAGE"

from:   .res 2                  ; the stand-in's pointers
to:     .res 2

        .segment "BSS"

check:  .res 1                  ; the number of the check running
handle: .res 2                  ; the last handle given
big:    .res 2                  ; the block copied to
place:  .res 2                  ; a block's place
left:   .res 2                  ; the stand-in's bytes to go
stash:  .res 1                  ; not 0: the C64 to the REU
source: .res COPY_LEN
back:   .res COPY_LEN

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

; Fails unless C is clear (or set).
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

; Takes n units for owner o; keeps the handle.
.macro ALLOC n, o
        lda     #<(n)
        ldx     #>(n)
        ldy     #o
        jsr     x_alloc
        sta     handle
        stx     handle + 1
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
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

        ; 1-3: all free but the table's unit, which is the system's; the
        ; entries' version before them.
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1
        lda     FAKE
        ldx     #0
        EXPECT_AX OWNER_SYSTEM
        lda     entries - 1
        ldx     #0
        EXPECT_AX XM_VERSION

        ; 4-7: 3 units, then 2: the first free ones, after the table.
        ALLOC   3, 20
        EXPECT_CC
        lda     handle
        ldx     handle + 1
        EXPECT_AX 1
        ALLOC   2, 21
        lda     handle
        ldx     handle + 1
        EXPECT_AX 4
        jsr     x_size
        EXPECT_AX 2

        ; 8-9: 3 more: no room; none for 0 either.
        ALLOC   3, 22
        EXPECT_CS
        ALLOC   0, 22
        EXPECT_CS

        ; 10-12: the first block given back, 2 units go in its place.
        lda     #1
        ldx     #0
        jsr     x_free
        jsr     x_size
        EXPECT_AX 5
        ALLOC   2, 22
        lda     handle
        ldx     handle + 1
        EXPECT_AX 1
        jsr     x_size
        EXPECT_AX 3

        ; 13: 3 units are free, but not together: no room.
        ALLOC   3, 23
        EXPECT_CS

        ; 14: a handle that is no block's start: nothing changes.
        lda     #2
        ldx     #0
        jsr     x_free
        jsr     x_size
        EXPECT_AX 3

        ; 15-17: owner 21's block given back: 5 together, all taken.
        ldy     #21                     ; owner 21's memory went
        lda     #21
        jsr     x_ended
        jsr     x_size
        EXPECT_AX 5
        ALLOC   5, 24
        lda     handle
        ldx     handle + 1
        EXPECT_AX 3
        lda     handle
        sta     big
        lda     handle + 1
        sta     big + 1
        jsr     x_size
        EXPECT_AX 0

        ; 18-20: copied there, in pieces, across a unit's end, and back.
        jsr     copy_checks

        ; 21-22: every owner from 22 on gone: all free but owner 20's
        ; none, so all but the table; the table's unit is still the
        ; system's.
        ldy     #22                     ; all from 22 on went
        lda     #$FF
        jsr     x_ended
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1
        lda     FAKE
        ldx     #0
        EXPECT_AX OWNER_SYSTEM

        jsr     page_checks
        jsr     block_checks
        jsr     large_checks
        jsr     owned_checks

        lda     #0
        tax
        jmp     _exit

; ------------------------------------------------------------------------
; The units an owner has (XM_OWNED), in blocks one after another and
; apart; the system's; none.
; ------------------------------------------------------------------------
.macro OWNED o, n
        ldy     #o
        jsr     x_owned
        EXPECT_AX n
.endmacro

owned_checks:
        ldy     #16
        lda     #$FF
        jsr     x_ended
        ALLOC   2, 20
        ALLOC   1, 21
        ALLOC   1, 20
        ALLOC   1, 20
        OWNED   20, 4
        OWNED   21, 1
        OWNED   22, 0
        OWNED   OWNER_SYSTEM, 1
        jsr     x_size                  ; nothing changed by it
        EXPECT_AX FAKE_UNITS - 6
        ldy     #20
        lda     #20
        jsr     x_ended
        OWNED   20, 0
        OWNED   21, 1
        rts

; ------------------------------------------------------------------------
; A block going out and back (XM_OUT, XM_LOOK, XM_IN), and given up
; (XM_DROP): a large one, its place units of its own, and a small one,
; its place in a pool unit; every unit free again after each.
; ------------------------------------------------------------------------
block_checks:
        ; 31-36: BIG out: 2 units taken; its header read back; its data
        ; (cleared meanwhile) back whole, both units free.
        lda     #<BIG
        ldx     #>BIG
        jsr     make_block
        jsr     x_out
        sta     place
        stx     place + 1
        EXPECT_CC
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 3
        jsr     at_block                ; x_size changed r0
        lda     #0
        jsr     fill_block
        lda     place
        ldx     place + 1
        jsr     x_look
        cpy     #BK_HANDLE | BF_SWAP
        php
        EXPECT_AX BIG
        inc     check
        plp
        beq     :+
        jmp     fail
:       lda     place
        ldx     place + 1
        jsr     x_in
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1
        jsr     at_block
        jsr     check_block
        EXPECT_CC

        ; 37-38: out again, then dropped: the units free.
        jsr     x_out
        EXPECT_CC
        jsr     x_drop
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1

        ; 39-41: SMALL out: a pool unit taken; dropped: the unit free.
        lda     #<SMALL
        ldx     #>SMALL
        jsr     make_block
        jsr     x_out
        EXPECT_CC
        sta     place
        stx     place + 1
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 2
        lda     place
        ldx     place + 1
        jsr     x_drop
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1
        rts

; ------------------------------------------------------------------------
; Makes a block at BLOCK of A/X bytes, header included, a swappable
; handle's, its data a pattern; r0 points at it.
; ------------------------------------------------------------------------
make_block:
        sta     BLOCK + H_SIZE
        stx     BLOCK + H_SIZE + 1
        lda     #BK_HANDLE | BF_SWAP
        sta     BLOCK + H_FLAGS
        jsr     at_block
        lda     #$FF                    ; the pattern
        ; fall through

; ------------------------------------------------------------------------
; Fills the data of the block r0 with A, or (A = $FF) with each byte's
; offset's low byte plus its high byte.
; ------------------------------------------------------------------------
fill_block:
        sta     stash
        jsr     walk_block
@byte:
        lda     stash
        cmp     #$FF
        bne     @put
        jsr     pattern_at
@put:
        sta     (to),y
        jsr     next_byte
        bne     @byte
        rts

; ------------------------------------------------------------------------
; Tells whether the block r0's data are the pattern.
;
; @return C  clear when they are
; ------------------------------------------------------------------------
check_block:
        jsr     walk_block
@byte:
        jsr     pattern_at
        cmp     (to),y
        bne     @no
        jsr     next_byte
        bne     @byte
        clc
        rts
@no:
        sec
        rts

; Points r0 at the block.
at_block:
        lda     #<BLOCK
        sta     r0
        lda     #>BLOCK
        sta     r0+1
        rts

; Points to at the block's data, left at its bytes, Y at 0.
walk_block:
        lda     r0
        clc
        adc     #HEADER
        sta     to
        lda     r0+1
        adc     #0
        sta     to + 1
        ldy     #H_SIZE
        lda     (r0),y
        sec
        sbc     #HEADER
        sta     left
        iny
        lda     (r0),y
        sbc     #0
        sta     left + 1
        ldy     #0
        rts

; The pattern's byte at to: its address's low byte plus its high byte.
pattern_at:
        lda     to
        clc
        adc     to + 1
        rts

; Moves to on and counts left down. Z set when none are left.
next_byte:
        inc     to
        bne     :+
        inc     to + 1
:       lda     left
        bne     :+
        dec     left + 1
:       dec     left
        lda     left
        ora     left + 1
        rts

; ------------------------------------------------------------------------
; A 16 MiB REU's start (4096 units), only its table and the pool's map
; touched, which fit the stand-in: they fill 3 units (3 bytes a unit),
; the system's; the map after the table.
; ------------------------------------------------------------------------
large_checks:
        ; 42-46
        lda     #0
        sta     units
        lda     #>4096
        sta     units + 1
        jsr     init_table
        jsr     x_size
        EXPECT_AX 4096 - 3
        lda     FAKE                    ; one block
        ldx     FAKE + 2
        EXPECT_AX OWNER_SYSTEM | $FF00
        lda     FAKE + 3
        ldx     #0
        EXPECT_AX OWNER_NONE
        lda     FAKE + 4096             ; after the table: no block goes on
        ldx     #0
        EXPECT_AX OWNER_NONE
        lda     FAKE + 4096 - 1         ; the last unit's: free
        ldx     #0
        EXPECT_AX OWNER_NONE

        ; Back to the stand-in's own size.
        lda     #FAKE_UNITS
        sta     units
        lda     #0
        sta     units + 1
        jmp     init_table

; ------------------------------------------------------------------------
; Places (XM_TAKE, XM_GIVE): small ones packed in a pool unit, the next
; where pages are free together; a large one units of its own.
; ------------------------------------------------------------------------
page_checks:
        ; 23-25: 3 pages, then 5: one pool unit (unit 1: pages 16 on).
        lda     #3
        jsr     x_take
        EXPECT_AX 16
        lda     #5
        jsr     x_take
        EXPECT_AX 16 + 3
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 2

        ; 26-27: the 3 given back: 2 pages fit in their room; 9 do not
        ; fit in the unit's 8 left with them taken: a new pool unit.
        lda     #16
        ldx     #0
        ldy     #3
        jsr     x_give
        lda     #2
        jsr     x_take
        EXPECT_AX 16
        lda     #9
        jsr     x_take
        EXPECT_AX 32

        ; 28-29: 20 pages: 2 units of their own (units 3 and 4).
        lda     #20
        jsr     x_take
        EXPECT_AX 48
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 5

        ; 30: all given back: every unit free but the table's.
        lda     #48
        ldx     #0
        ldy     #20
        jsr     x_give
        lda     #32
        ldx     #0
        ldy     #9
        jsr     x_give
        lda     #16
        ldx     #0
        ldy     #2
        jsr     x_give
        lda     #16 + 3
        ldx     #0
        ldy     #5
        jsr     x_give
        jsr     x_size
        EXPECT_AX FAKE_UNITS - 1
        rts

; ------------------------------------------------------------------------
; Copies COPY_LEN bytes to big at COPY_AT on, after its first unit's
; first 4000 bytes so it runs into the next, and back.
; ------------------------------------------------------------------------
copy_checks:
        ldx     #0
@fill:
        txa
        eor     #$5A
        sta     source,x
        sta     source + 256,x
        sta     source + 512,x
        sta     source + 744,x
        inx
        bne     @fill
        jsr     set_args
        lda     #<source
        sta     r0
        lda     #>source
        sta     r0+1
        lda     #<COPY_LEN
        ldx     #>COPY_LEN
        jsr     x_stash
        EXPECT_CC

        ; Where it went: big's unit times 4 KiB, plus the offset.
        lda     FAKE + 3 * XM_UNIT + 4000 + COPY_AT
        ldx     #0
        cmp     source
        php
        inc     check
        plp
        beq     :+
        jmp     fail
:
        jsr     set_args
        lda     #<back
        sta     r0
        lda     #>back
        sta     r0+1
        lda     #<COPY_LEN
        ldx     #>COPY_LEN
        jsr     x_fetch

        ; Every byte back as it was.
        inc     check
        lda     #<source
        sta     from
        lda     #>source
        sta     from + 1
        lda     #<back
        sta     to
        lda     #>back
        sta     to + 1
        lda     #<COPY_LEN
        sta     left
        lda     #>COPY_LEN
        sta     left + 1
        ldy     #0
@byte:
        lda     (from),y
        cmp     (to),y
        beq     :+
        jmp     fail
:       inc     from
        bne     :+
        inc     from + 1
:       inc     to
        bne     :+
        inc     to + 1
:       lda     left
        bne     :+
        dec     left + 1
:       dec     left
        lda     left
        ora     left + 1
        bne     @byte
        rts

; Sets r1 to big, r2/r3 to 4000 + COPY_AT.
set_args:
        lda     big
        sta     r1
        lda     big + 1
        sta     r1+1
        lda     #<(4000 + COPY_AT)
        sta     r2
        lda     #>(4000 + COPY_AT)
        sta     r2+1
        lda     #0
        sta     r3
        rts

; ------------------------------------------------------------------------
; The stand-in for the REU's copy: as the registers say, between the C64
; and FAKE + the REU's address (bank 0 only), the C64 address kept when
; REU_CONTROL says so; the addresses moved on after.
;
; @param A  the command: bit 0 clear to stash, set to fetch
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
