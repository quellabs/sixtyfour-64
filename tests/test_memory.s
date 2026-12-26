; Test of the one allocator (src/kernel/memory.s) under sim65, on a heap of
; 2 KiB at $8003 (an odd start, so that code's page start is tested).
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: memory kext zp

        .include "memory.inc"

        .export _main
        .import _exit
        .import mem_init, mem_new_block, mem_dispose_block
        .import mem_new_handle, mem_new_code, mem_dispose_handle
        .import mem_reallocate, mem_lock, mem_unlock
        .import mem_purgeable, mem_unpurgeable, mem_dispose_owner, mem_dispose_owners
        .import mem_compact, mem_largest, mem_grow, mem_owner_of, mem_grow_fixed
        .import mem_grow_down
        .import mem_reserve, mem_set_size, mem_cut_block, mem_fixed_high
        .import mem_new_data
        .import set_want                ; mem_cut_block's size
        .importzp r0, r1

TEST_HEAP     = $8003
TEST_END = TEST_HEAP + 2048
RESERVED = TEST_HEAP - 3 + $0400    ; a page start well inside the heap
GROUP_BLOCK = MP_GROUP_SIZE + HEADER

        .segment "ZEROPAGE"

p:      .res 2                  ; a block's data, for the checks

        .segment "BSS"

check:  .res 1
h1:     .res 2                  ; handles and blocks made by the checks
h2:     .res 2
p1:     .res 2
p2:     .res 2
code:   .res 2
b1:     .res 2
was:    .res 2
room:   .res 2
left:   .res 1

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

; Fails unless A (low) and X (high) are the value of a variable.
.macro EXPECT_AX_VAR var
        inc     check
        cmp     var
        beq     :+
        jmp     fail
:       cpx     var + 1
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

; Points p at the data of a handle (a variable holding it).
.macro DEREF h
        lda     h
        sta     r1
        lda     h + 1
        sta     r1+1
        ldy     #MP_ADDRESS
        lda     (r1),y
        sta     p
        iny
        lda     (r1),y
        sta     p+1
.endmacro

; Calls a routine with A and X from a variable.
.macro WITH routine, var
        lda     var
        ldx     var + 1
        jsr     routine
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0 (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0+1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1+1
        jsr     mem_init

        ; 1: all of it is free.
        jsr     mem_largest
        EXPECT_AX 2048 - HEADER

        ; 2-3: the first handle brings a group of master pointers, at the
        ; start, fixed; given back, the rest is free again.
        lda     #10
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        EXPECT_CC
        jsr     mem_dispose_handle
        jsr     mem_largest
        EXPECT_AX 2048 - GROUP_BLOCK - HEADER

        jsr     size_checks
        jsr     block_checks
        jsr     move_checks
        jsr     purge_checks
        jsr     code_checks
        jsr     reserve_checks
        jsr     grow_checks
        jsr     group_checks
        jsr     place_checks
        jsr     data_checks

        lda     #0
        tax
        rts

; Gives the handle in var a new size, contents kept (mem_set_size).
.macro SET_SIZE var, size
        lda     var
        sta     r1
        lda     var + 1
        sta     r1+1
        lda     #<(size)
        ldx     #>(size)
        jsr     mem_set_size
.endmacro

; Keeps the data address of the handle in var in was.
.macro KEEP_DATA var
        DEREF   var
        lda     p
        sta     was
        lda     p+1
        sta     was + 1
.endmacro

; ------------------------------------------------------------------------
; Changing a handle's size, keeping what it holds (mem_set_size): moved
; when the block after it is taken, grown and shrunk where it is when it
; can be; a locked one, and one too large, refused and kept as it was.
; ------------------------------------------------------------------------
size_checks:
        lda     #100
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        sta     h2
        stx     h2 + 1
        jsr     fill_h2
        lda     #50
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        sta     h1
        stx     h1 + 1

        ; 4-6: 300 bytes: h1 is in the way, so it moves, its bytes with it.
        KEEP_DATA h2
        SET_SIZE h2, 300
        EXPECT_CC
        DEREF   h2
        lda     p
        cmp     was
        jsr     expect_not_zero_z
        jsr     check_h2

        ; 7-9: 400 bytes: free room after it, so it stays.
        KEEP_DATA h2
        SET_SIZE h2, 400
        EXPECT_CC
        DEREF   h2
        lda     p
        ldx     p+1
        EXPECT_AX_VAR was
        jsr     check_h2

        ; 10-12: back to 100: where it is, the rest free again.
        SET_SIZE h2, 100
        EXPECT_CC
        DEREF   h2
        lda     p
        ldx     p+1
        EXPECT_AX_VAR was
        jsr     check_h2

        ; 13-15: h1 locked cannot grow past h2 by moving; h2 cannot be
        ; larger than the heap. Both stay as they were.
        WITH    mem_lock, h1
        KEEP_DATA h1
        SET_SIZE h1, 1000
        EXPECT_CS
        DEREF   h1
        lda     p
        ldx     p+1
        EXPECT_AX_VAR was
        SET_SIZE h2, 3000
        EXPECT_CS
        jsr     check_h2

        ; 16: all given back: all but the group is free.
        ldy     #2
        jsr     mem_dispose_owner
        jsr     mem_largest
        EXPECT_AX 2048 - GROUP_BLOCK - HEADER
        rts

; ------------------------------------------------------------------------
; Fails when Z is set (the last compare found them equal).
; ------------------------------------------------------------------------
expect_not_zero_z:
        php
        inc     check
        plp
        bne     @done
        jmp     fail
@done:
        rts

; ------------------------------------------------------------------------
; Fixed blocks: where they go, first fit, no room.
; ------------------------------------------------------------------------
block_checks:
        ; 4: the first block's data after the group and a header.
        lda     #100
        ldx     #0
        ldy     #2
        jsr     mem_new_block
        sta     b1
        stx     b1 + 1
        EXPECT_AX TEST_HEAP + GROUP_BLOCK + HEADER

        ; 5: given back, a smaller one goes in the same place.
        WITH    mem_dispose_block, b1
        lda     #50
        ldx     #0
        ldy     #2
        jsr     mem_new_block
        EXPECT_AX TEST_HEAP + GROUP_BLOCK + HEADER
        jsr     mem_dispose_block

        ; 6: more than there is: no room.
        lda     #<3000
        ldx     #>3000
        ldy     #2
        jsr     mem_new_block
        EXPECT_CS
        rts

; ------------------------------------------------------------------------
; Handles moving: a gap before one is closed by compacting, its data
; going with it; a locked one stays.
; ------------------------------------------------------------------------
move_checks:
        lda     #200
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        sta     h1
        stx     h1 + 1
        lda     #100
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        sta     h2
        stx     h2 + 1
        jsr     fill_h2

        ; 7-8: h1 given back, compacting moves h2 to where h1 was, its
        ; data with it.
        DEREF   h1
        lda     p
        sta     was
        lda     p+1
        sta     was + 1
        WITH    mem_dispose_handle, h1
        jsr     mem_compact
        DEREF   h2
        lda     p
        ldx     p+1
        EXPECT_AX TEST_HEAP + GROUP_BLOCK + HEADER
        jsr     check_h2

        ; 9: a locked handle stays where it is when the block before it
        ; goes: h1, then b1 (a handle here) locked; h1 given back.
        lda     #50
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        sta     h1
        stx     h1 + 1
        lda     #100
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        sta     b1
        stx     b1 + 1
        WITH    mem_lock, b1
        DEREF   b1
        lda     p
        sta     was
        lda     p+1
        sta     was + 1
        WITH    mem_dispose_handle, h1
        jsr     mem_compact
        DEREF   b1
        lda     p
        ldx     p+1
        EXPECT_AX_VAR was

        ; 10: everything of owner 2 given back: all but the group is free.
        ldy     #2
        jsr     mem_dispose_owner
        jsr     mem_largest
        EXPECT_AX 2048 - GROUP_BLOCK - HEADER
        ; fall through

; ------------------------------------------------------------------------
; Giving back the owners from one on (mem_dispose_owners): a block of the
; system's stays, the blocks and handles of owners 2, 3 and 20 go.
; ------------------------------------------------------------------------
from_checks:
        lda     #100
        ldx     #0
        ldy     #OWNER_SYSTEM
        jsr     mem_new_block
        sta     b1
        stx     b1 + 1
        jsr     mem_largest
        sta     was
        stx     was + 1
        lda     #50
        ldx     #0
        ldy     #2
        jsr     mem_new_block
        lda     #50
        ldx     #0
        ldy     #3
        jsr     mem_new_handle
        lda     #50
        ldx     #0
        ldy     #20
        jsr     mem_new_block

        ; 11: owners 2 on given back: the room is as before them.
        ldy     #2
        lda     #$FF
        jsr     mem_dispose_owners
        jsr     mem_compact
        jsr     mem_largest
        EXPECT_AX_VAR was

        ; 12: the system's block is still its own.
        lda     b1
        ldx     b1 + 1
        jsr     mem_owner_of
        ldx     #0
        EXPECT_AX OWNER_SYSTEM
        WITH    mem_dispose_block, b1
        jsr     mem_largest
        EXPECT_AX 2048 - GROUP_BLOCK - HEADER
        rts

; ------------------------------------------------------------------------
; Purging: when there is no room, the purgeable handle locked longest ago
; goes first; a locked one never; a purged one can be filled again.
; ------------------------------------------------------------------------
purge_checks:
        lda     #<300
        ldx     #>300
        ldy     #3
        jsr     mem_new_handle
        sta     p1
        stx     p1 + 1
        lda     #<300
        ldx     #>300
        ldy     #3
        jsr     mem_new_handle
        sta     p2
        stx     p2 + 1
        WITH    mem_purgeable, p1
        WITH    mem_purgeable, p2
        WITH    mem_lock, p1            ; p1 used first, so longest ago
        WITH    mem_unlock, p1
        WITH    mem_lock, p2
        WITH    mem_unlock, p2

        ; 11-13: one byte more than is free: p1 goes, p2 stays.
        jsr     mem_largest
        clc
        adc     #1
        bcc     :+
        inx
:       ldy     #3
        jsr     mem_new_block
        EXPECT_CC
        DEREF   p1
        lda     p
        ldx     p+1
        EXPECT_AX 0
        DEREF   p2
        lda     p+1
        jsr     expect_not_zero

        ; 14-15: p2 locked is not purged: no room for another big block.
        WITH    mem_lock, p2
        lda     #<1500
        ldx     #>1500
        ldy     #3
        jsr     mem_new_block
        EXPECT_CS
        DEREF   p2
        lda     p+1
        jsr     expect_not_zero

        ; 16: no longer purgeable, it stays when unlocked too.
        WITH    mem_unpurgeable, p2
        WITH    mem_unlock, p2
        lda     #<1500
        ldx     #>1500
        ldy     #3
        jsr     mem_new_block
        DEREF   p2
        lda     p+1
        jsr     expect_not_zero

        ; 17-18: after its owner's blocks go, p1 is filled again.
        ldy     #3
        jsr     mem_dispose_owner
        lda     #<300
        ldx     #>300
        ldy     #3
        jsr     mem_new_handle
        sta     p1
        stx     p1 + 1
        WITH    mem_purgeable, p1
        lda     #<2000
        ldx     #>2000
        ldy     #3
        jsr     mem_new_block           ; fails, but purges p1 trying
        DEREF   p1
        lda     p+1
        jsr     expect_zero
        lda     p1
        sta     r1
        lda     p1 + 1
        sta     r1+1
        lda     #50
        ldx     #0
        jsr     mem_reallocate
        DEREF   p1
        lda     p+1
        jsr     expect_not_zero
        ldy     #3
        jmp     mem_dispose_owner

; ------------------------------------------------------------------------
; Code: its data starts a page, wherever the free room starts.
; ------------------------------------------------------------------------
code_checks:
        ; 19-20: after a small block, so the room does not start a page.
        lda     #7
        ldx     #0
        ldy     #4
        jsr     mem_new_block
        lda     #<300
        ldx     #>300
        ldy     #4
        jsr     mem_new_code
        sta     code
        stx     code + 1
        EXPECT_CC
        DEREF   code
        lda     p
        jsr     expect_zero

        ; 21: given back, all but the group is free and in one piece.
        ldy     #4
        jsr     mem_dispose_owner
        jsr     mem_largest
        EXPECT_AX 2048 - GROUP_BLOCK - HEADER
        rts

; ------------------------------------------------------------------------
; Growing: the boot loader's memory added at the end joins the free room;
; a fixed block of the system's (the screen) is gone round.
; ------------------------------------------------------------------------
grow_checks:
        ; 22-23: 512 bytes more; a block larger than the old heap fits.
        lda     #<(TEST_END + 512)
        sta     r1
        lda     #>(TEST_END + 512)
        sta     r1+1
        jsr     mem_grow
        jsr     mem_largest
        EXPECT_AX 2048 + 512 - GROUP_BLOCK - HEADER
        lda     #<2300
        ldx     #>2300
        ldy     #2
        jsr     mem_new_block
        EXPECT_CC

        ; 31-34: 256 bytes of the system's, then 768 free after them: the
        ; system's, the largest free room is after them, and a block goes
        ; there.
        lda     #<(TEST_END + 768)
        sta     r1
        lda     #>(TEST_END + 768)
        sta     r1+1
        jsr     mem_grow_fixed
        lda     #<(TEST_END + 1536)
        sta     r1
        lda     #>(TEST_END + 1536)
        sta     r1+1
        jsr     mem_grow
        lda     #<(TEST_END + 512 + HEADER)
        ldx     #>(TEST_END + 512 + HEADER)
        jsr     mem_owner_of
        ldx     #0
        EXPECT_AX OWNER_SYSTEM
        jsr     mem_largest
        EXPECT_AX 768 - HEADER
        lda     #<700
        ldx     #>700
        ldy     #2
        jsr     mem_new_block
        EXPECT_CC
        EXPECT_AX TEST_END + 768 + HEADER

        ; 35-36: 256 free bytes added below the heap's start: a block
        ; that fits nowhere else goes there.
        lda     #<(TEST_HEAP - 256)
        sta     r1
        lda     #>(TEST_HEAP - 256)
        sta     r1+1
        lda     #BK_FREE
        tax
        jsr     mem_grow_down
        lda     #<240
        ldx     #>240
        ldy     #2
        jsr     mem_new_block
        EXPECT_CC
        EXPECT_AX TEST_HEAP - 256 + HEADER
        rts

; ------------------------------------------------------------------------
; A second group of master pointers: made when the first is used up, and
; its master pointers given back and used again (no third group).
; ------------------------------------------------------------------------
group_checks:
        ldy     #2
        jsr     mem_dispose_owner

        ; 54-55: 20 handles: the 17th brings a second group; given back,
        ; the two groups stay.
        lda     #20
        jsr     make_handles
        ldy     #2
        jsr     mem_dispose_owner
        jsr     mem_largest
        EXPECT_AX 2048 + 512 - 2 * GROUP_BLOCK - HEADER

        ; 56-57: 32 handles use both groups' master pointers, so the room
        ; is as before when they are given back (mem_dispose_owners).
        lda     #32
        jsr     make_handles
        ldy     #2
        lda     #$FF
        jsr     mem_dispose_owners
        jsr     mem_largest
        EXPECT_AX 2048 + 512 - 2 * GROUP_BLOCK - HEADER
        rts

; ------------------------------------------------------------------------
; Placing once the start is over (mem_fixed_high): fixed blocks from the
; heap's top down, handles still low, a new group of master pointers low;
; a program's data block cut.
; ------------------------------------------------------------------------
place_checks:
        jsr     mem_fixed_high

        ; 58-59: the first fixed block ends at the heap's end; the second is just
        ; below it.
        lda     #100
        ldx     #0
        ldy     #2
        jsr     mem_new_block
        sta     b1
        stx     b1 + 1
        EXPECT_AX TEST_END + 1536 - 100
        lda     #100
        ldx     #0
        ldy     #2
        jsr     mem_new_block
        sta     p1
        stx     p1 + 1
        EXPECT_AX TEST_END + 1536 - 100 - (100 + HEADER)

        ; 60: a handle goes low, below the old heap's end.
        lda     #100
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        sta     h1
        stx     h1 + 1
        DEREF   h1
        lda     p + 1
        cmp     #>TEST_END
        jsr     expect_below

        ; 61: the first block cut to 50 bytes, as the loader does with a data
        ; block, where it is.
        lda     #50
        ldx     #0
        jsr     set_want
        lda     b1
        ldx     b1 + 1
        jsr     mem_cut_block
        lda     b1
        sec
        sbc     #HEADER - H_SIZE
        sta     p
        lda     b1 + 1
        sbc     #0
        sta     p + 1
        ldy     #1
        lda     (p),y
        tax
        dey
        lda     (p),y
        EXPECT_AX 50 + HEADER

        ; 62-63: 40 more handles bring a third group: it goes low, so the room just
        ; below the second block stays free.
        lda     #40
        jsr     make_handles
        lda     p1
        sec
        sbc     #HEADER + 1
        tay
        lda     p1 + 1
        sbc     #0
        tax
        tya
        jsr     mem_owner_of
        ldx     #0
        EXPECT_AX OWNER_NONE

        ldy     #2
        lda     #$FF
        jmp     mem_dispose_owners

; ------------------------------------------------------------------------
; Code with a data block of its own (mem_new_data): the block goes when
; the code is given back or purged, another code's stays.
; ------------------------------------------------------------------------
data_checks:
        ldy     #2
        lda     #$FF
        jsr     mem_dispose_owners
        jsr     mem_largest
        sta     was
        stx     was + 1

        ; Two codes, each with its data, the first's cut as the loader does.
        jsr     code_with_data
        sta     p1
        stx     p1 + 1
        lda     code
        sta     h1
        lda     code + 1
        sta     h1 + 1
        lda     #<200
        ldx     #>200
        jsr     set_want
        lda     p1
        ldx     p1 + 1
        jsr     mem_cut_block
        jsr     code_with_data
        sta     p2
        stx     p2 + 1

        ; The first given back: its data too, the second's not.
        WITH    mem_dispose_handle, h1
        WITH    mem_owner_of, p1
        ldx     #0
        EXPECT_AX OWNER_NONE
        WITH    mem_owner_of, p2
        ldx     #0
        EXPECT_AX 2

        ; Not purged while locked; then all the room is had again, so its
        ; data went with it.
        WITH    mem_purgeable, code
        WITH    mem_lock, code
        lda     was
        ldx     was + 1
        ldy     #3
        jsr     mem_new_block
        EXPECT_CS
        WITH    mem_owner_of, p2
        ldx     #0
        EXPECT_AX 2
        WITH    mem_unlock, code
        lda     was
        ldx     was + 1
        ldy     #3
        jsr     mem_new_block
        EXPECT_CC
        DEREF   code
        lda     p + 1
        jsr     expect_zero

        ; All given back: as it was.
        ldy     #2
        lda     #$FF
        jsr     mem_dispose_owners
        jsr     mem_largest
        EXPECT_AX_VAR was
        rts

; ------------------------------------------------------------------------
; Makes code of 100 bytes and its data of 300, of owner 2.
;
; @return A  the data, low byte (X high byte); code the handle
; ------------------------------------------------------------------------
code_with_data:
        lda     #100
        ldx     #0
        ldy     #2
        jsr     mem_new_code
        sta     code
        stx     code + 1
        sta     r1
        stx     r1 + 1
        lda     #<300
        ldx     #>300
        ldy     #2
        jsr     mem_new_data
        EXPECT_CC
        rts

; ------------------------------------------------------------------------
; Fails unless the last compare found A below the value (C clear).
; ------------------------------------------------------------------------
expect_below:
        inc     check
        bcc     @done
        jmp     fail
@done:
        rts

; ------------------------------------------------------------------------
; Makes A handles of 10 bytes of owner 2; fails unless all are made.
; ------------------------------------------------------------------------
make_handles:
        sta     left
        inc     check
@one:
        lda     #10
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        bcc     @made
        jmp     fail
@made:
        dec     left
        bne     @one
        rts

; ------------------------------------------------------------------------
; Memory at a fixed address (mem_reserve): outside the heap, free, taken
; already, and a handle there moved down into a gap below it.
; ------------------------------------------------------------------------
reserve_checks:
        ; 24: not in the heap.
        lda     #<$2000
        ldx     #>$2000
        ldy     #1
        jsr     mem_reserve
        EXPECT_CS

        ; 25-27: free: its address back, the main program's, then taken.
        lda     #<RESERVED
        ldx     #>RESERVED
        ldy     #2
        jsr     mem_reserve
        EXPECT_AX RESERVED
        lda     #<RESERVED
        ldx     #>RESERVED
        jsr     mem_owner_of
        ldx     #0
        EXPECT_AX OWNER_MAIN
        lda     #<(RESERVED + $100)
        ldx     #>(RESERVED + $100)
        ldy     #1
        jsr     mem_reserve
        EXPECT_CS
        lda     #<RESERVED
        ldx     #>RESERVED
        jsr     mem_dispose_block

        ; 28-30: a block, then h2 after it; the block given back leaves a
        ; gap below h2. The page h2's data ends in is taken: h2 moves down
        ; into the gap, its bytes kept.
        lda     #<300
        ldx     #>300
        ldy     #2
        jsr     mem_new_block
        sta     b1
        stx     b1 + 1
        lda     #100
        ldx     #0
        ldy     #2
        jsr     mem_new_handle
        sta     h2
        stx     h2 + 1
        jsr     fill_h2
        WITH    mem_dispose_block, b1
        DEREF   h2
        lda     p
        clc
        adc     #99
        lda     p + 1
        adc     #0
        sta     room + 1                ; the page h2's last byte is in
        lda     #0
        sta     room
        lda     room
        ldx     room + 1
        ldy     #1
        jsr     mem_reserve
        EXPECT_AX_VAR room
        jsr     check_h2
        DEREF   h2
        lda     p + 1
        cmp     room + 1
        inc     check
        bcc     @below
        jmp     fail
@below:
        WITH    mem_dispose_handle, h2
        lda     room
        ldx     room + 1
        jmp     mem_dispose_block

; ------------------------------------------------------------------------
; Fills h2's 100 bytes with 0 to 99.
; ------------------------------------------------------------------------
fill_h2:
        DEREF   h2
        ldy     #99
@byte:
        tya
        sta     (p),y
        dey
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Fails unless h2's 100 bytes are 0 to 99.
; ------------------------------------------------------------------------
check_h2:
        inc     check
        DEREF   h2
        ldy     #99
@byte:
        tya
        cmp     (p),y
        bne     fail
        dey
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Fails unless A is 0, or not 0.
; ------------------------------------------------------------------------
expect_zero:
        inc     check
        cmp     #0
        bne     fail
        rts
expect_not_zero:
        inc     check
        cmp     #0
        beq     fail
        rts

; ------------------------------------------------------------------------
; Ends the program with the failed check's number.
; ------------------------------------------------------------------------
fail:
        lda     check
        ldx     #0
        jmp     _exit
