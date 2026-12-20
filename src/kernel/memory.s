; The one allocator (docs/plan.md, "Memory", "Step 7a"), as the first
; Macintosh's Memory Manager: one heap of blocks, fixed ones and handles.
;
; Finding room: the first free block that fits, the free blocks after it
; joined to it on the way. When none fits, the heap is compacted: every
; handle that is neither locked nor staying is moved down over the gaps,
; its master pointer changed. When none fits still, purgeable handles are
; thrown away, the one locked longest ago first, until one fits or none
; is left.
;
; Every routine changes r0 to r3.

        .include "memory.inc"

        .export mem_init, mem_new_block, mem_dispose_block
        .export mem_new_handle, mem_new_code, mem_dispose_handle
        .export mem_reallocate, mem_set_size, mem_lock, mem_unlock
        .export mem_purgeable, mem_unpurgeable, mem_dispose_owner, mem_dispose_from
        .export mem_compact, mem_largest, mem_grow, mem_owner_of, mem_reserve

        .importzp r0, r1, r2, r3

        .segment "BSS"

heap_start: .res 2
heap_end:   .res 2
groups:     .res 2              ; the first group of master pointers, or 0
clock:      .res 1              ; counts locks: the age of a purgeable handle

want:       .res 2              ; allocate's arguments: the whole block,
kind:       .res 1              ; its H_FLAGS, its owner, whether its data
owner:      .res 1              ; starts a page, and its master pointer
align:      .res 1
master:     .res 2

req_owner:  .res 1              ; a caller's owner and handle
req_last:   .res 1              ; mem_dispose_owner's: the last owner to go
handle:     .res 2
mp_owner:   .res 1              ; new_master's owner
count:      .res 1
lead:       .res 2              ; fits': the room before a page starts
block_size: .res 2              ; mem_compact's
have_gap:   .res 1
found:      .res 1              ; purge_one's
best:       .res 2
best_age:   .res 1
largest:    .res 2              ; mem_largest's
reserve_at: .res 2              ; mem_reserve's: the data's address
target:     .res 2              ; and its header's
old:        .res 2              ; mem_set_size's: the block it had

        .segment "HICODE"

; ------------------------------------------------------------------------
; Makes the heap one free block, with no master pointers yet.
;
; @param r0  its start
; @param r1  its end (the first byte after it)
; ------------------------------------------------------------------------
mem_init:
        lda     r0
        sta     heap_start
        lda     r0+1
        sta     heap_start + 1
        lda     r1
        sta     heap_end
        lda     r1+1
        sta     heap_end + 1
        lda     #0
        sta     groups
        sta     groups + 1
        sta     clock

        ldy     #H_SIZE
        lda     r1
        sec
        sbc     r0
        sta     (r0),y
        iny
        lda     r1+1
        sbc     r0+1
        sta     (r0),y
        jmp     free_block

; ------------------------------------------------------------------------
; Adds the memory from the heap's end up to a new end to the heap, as a
; free block (the boot loader's, once the system has started).
;
; @param r1  the new end (the first byte after it)
; ------------------------------------------------------------------------
mem_grow:
        lda     heap_end
        sta     r0
        lda     heap_end + 1
        sta     r0+1
        ldy     #H_SIZE
        lda     r1
        sec
        sbc     r0
        sta     (r0),y
        iny
        lda     r1+1
        sbc     r0+1
        sta     (r0),y
        lda     r1
        sta     heap_end
        lda     r1+1
        sta     heap_end + 1
        jmp     free_block

; ------------------------------------------------------------------------
; Allocates a fixed block (NewPtr).
;
; @param A  its size, low byte
; @param X  its high byte
; @param Y  its owner
; @return A  its data, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
mem_new_block:
        jsr     take_request
        lda     #BK_FIXED
        sta     kind
        lda     #0
        sta     align
        sta     master
        sta     master + 1
        jsr     allocate
        bcs     @done
        jmp     data_of_r0
@done:
        rts

; ------------------------------------------------------------------------
; Gives a fixed block back (DisposePtr).
;
; @param A  its data, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
mem_dispose_block:
        jsr     r0_from_data
        jmp     free_block

; ------------------------------------------------------------------------
; Allocates a handle and its block (NewHandle).
;
; @param A  the size, low byte
; @param X  its high byte
; @param Y  its owner
; @return A  the handle, low byte (X high byte); C set when there is no
;            room
; ------------------------------------------------------------------------
mem_new_handle:
        jsr     take_request
        lda     #BK_HANDLE
        sta     kind
        lda     #0
        sta     align
        jmp     new_handle

; ------------------------------------------------------------------------
; Allocates a handle for code relocated by pages: its data starts a page,
; and its block is never moved (until code can be moved, step 7h).
;
; @param A  the size, low byte
; @param X  its high byte
; @param Y  its owner
; @return A  the handle, low byte (X high byte); C set when there is no
;            room
; ------------------------------------------------------------------------
mem_new_code:
        jsr     take_request
        lda     #BK_HANDLE | BF_STAYS
        sta     kind
        lda     #1
        sta     align
        ; fall through

; ------------------------------------------------------------------------
; Allocates a handle: a master pointer first, then its block, with the
; kind and alignment set.
;
; @return A  the handle, low byte (X high byte); C set when there is no
;            room
; ------------------------------------------------------------------------
new_handle:
        ; new_master may allocate a group: keep the block's arguments.
        lda     want
        pha
        lda     want + 1
        pha
        lda     kind
        pha
        lda     align
        pha
        lda     req_owner
        sta     mp_owner
        jsr     new_master
        pla
        sta     align
        pla
        sta     kind
        pla
        sta     want + 1
        pla
        sta     want
        bcs     @done

        lda     r1
        sta     handle
        sta     master
        lda     r1+1
        sta     handle + 1
        sta     master + 1
        jsr     fill_handle
        bcc     @done

        ; No room for the block: the master pointer is not used after all.
        lda     handle
        sta     r1
        lda     handle + 1
        sta     r1+1
        ldy     #MP_OWNER
        lda     #OWNER_NONE
        sta     (r1),y
        sec
@done:
        lda     handle
        ldx     handle + 1
        rts

; ------------------------------------------------------------------------
; Allocates the block of the handle in handle (and master), from want,
; kind, align and req_owner, and points the master pointer at it.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
fill_handle:
        lda     req_owner
        sta     owner
        jsr     allocate
        bcs     @done
        lda     handle
        sta     r1
        lda     handle + 1
        sta     r1+1
        ldy     #MP_ADDRESS
        lda     r0
        clc
        adc     #HEADER
        sta     (r1),y
        iny
        lda     r0+1
        adc     #0
        sta     (r1),y
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Gives a handle back, its block and its master pointer (DisposeHandle).
;
; @param A  the handle, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
mem_dispose_handle:
        jsr     r1_from_handle
        jsr     free_handle_block
        ldy     #MP_OWNER
        lda     #OWNER_NONE
        sta     (r1),y
        rts

; ------------------------------------------------------------------------
; Gives a handle a new block of another size, its old one given back
; first if it has one: how a purged handle is filled again
; (ReallocHandle). What was in the block is lost.
;
; @param A   the size, low byte
; @param X   its high byte
; @param r1  the handle
; @return C  set when there is no room; the handle then has no block
; ------------------------------------------------------------------------
mem_reallocate:
        jsr     set_want
        lda     r1
        sta     handle
        sta     master
        lda     r1+1
        sta     handle + 1
        sta     master + 1
        jsr     free_handle_block
        ; fall through

; ------------------------------------------------------------------------
; Gives the handle r1 (also in handle and master), which has no block, a
; new one of want bytes: of its owner, one that may move.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
refill:
        ldy     #MP_OWNER
        lda     (r1),y
        sta     req_owner
        lda     #BK_HANDLE
        sta     kind
        lda     #0
        sta     align
        jmp     fill_handle

; Changing a handle's size lives in the low part: the high one is full.
        .segment "CODE"

; ------------------------------------------------------------------------
; Changes the size of a handle's block, keeping what it holds
; (SetHandleSize): the first bytes, as many as both sizes have. It
; shrinks where it is; it grows where it is when the blocks after it are
; free, else it moves to a block that fits (compacting or purging other
; handles, as any allocation), unless it is locked or stays. A purged
; handle gets a new block, of nothing kept.
;
; @param A   the size, low byte
; @param X   its high byte
; @param r1  the handle
; @return C  set when there is no room; the handle then stays as it was
; ------------------------------------------------------------------------
mem_set_size:
        jsr     set_want
        lda     r1
        sta     handle
        sta     master
        lda     r1+1
        sta     handle + 1
        sta     master + 1
        jsr     r0_of_handle
        bcc     @has
        jmp     refill                  ; purged: a new block
@has:

        ; The new header as the old: its kind, flags and owner.
        ldy     #H_FLAGS
        lda     (r0),y
        sta     kind
        iny
        lda     (r0),y
        sta     owner
        lda     #0
        sta     align

        ; Smaller, or room in the free blocks after it: where it is.
        jsr     room_after
        bcs     move_block
        jsr     take
        clc
        rts

; ------------------------------------------------------------------------
; Tells whether the block r0 holds want bytes, joined to the free blocks
; after it if they are needed; it is joined to them only when it then
; does.
;
; @return C  clear when it does
; ------------------------------------------------------------------------
room_after:
        jsr     size_of_r0
        jsr     holds_want
        bcc     @done

        ; The free blocks after it, joined, if there are any.
        lda     r0
        clc
        adc     block_size
        sta     r3
        lda     r0+1
        adc     block_size + 1
        sta     r3+1
        cmp     heap_end + 1
        bne     @inside
        lda     r3
        cmp     heap_end
        beq     @no
@inside:
        ldy     #H_FLAGS
        lda     (r3),y
        and     #BK_KIND
        bne     @no
        jsr     swap_r0_r3
        jsr     coalesce
        jsr     swap_r0_r3

        ; Both together.
        ldy     #H_SIZE
        lda     block_size
        clc
        adc     (r3),y
        sta     block_size
        iny
        lda     block_size + 1
        adc     (r3),y
        sta     block_size + 1
        jsr     holds_want
        bcs     @done
        ldy     #H_SIZE
        lda     block_size
        sta     (r0),y
        iny
        lda     block_size + 1
        sta     (r0),y
        clc
@done:
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Tells whether block_size holds want.
;
; @return C  clear when it does
; ------------------------------------------------------------------------
holds_want:
        lda     block_size
        cmp     want
        lda     block_size + 1
        sbc     want + 1
        bcc     @no
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Moves the handle's block r0 to a new one of want bytes, with what it
; holds; the old one given back. It is locked meanwhile, so the
; allocation neither moves nor purges it.
;
; @return C  set when there is no room; the block then stays
; ------------------------------------------------------------------------
move_block:
        lda     kind
        and     #BF_LOCKED | BF_STAYS
        beq     @free
        sec                             ; its address must not change
        rts
@free:
        lda     r0
        sta     old
        lda     r0+1
        sta     old + 1
        ldy     #H_FLAGS
        lda     kind
        ora     #BF_LOCKED
        sta     (r0),y
        jsr     allocate
        bcs     @failed

        ; Its data: as much as the old block held (it is smaller).
        lda     old
        sta     r2
        lda     old + 1
        sta     r2+1
        ldy     #H_SIZE
        lda     (r2),y
        sec
        sbc     #HEADER
        sta     block_size
        iny
        lda     (r2),y
        sbc     #0
        sta     block_size + 1
        jsr     data_of_r0
        sta     r1
        stx     r1+1
        jsr     point_master
        lda     r2
        clc
        adc     #HEADER
        sta     r2
        bcc     @copy
        inc     r2+1
@copy:
        jsr     copy_down

        ; The old block given back.
        lda     old
        sta     r0
        lda     old + 1
        sta     r0+1
        jsr     free_block
        clc
        rts

@failed:
        lda     old
        sta     r0
        lda     old + 1
        sta     r0+1
        ldy     #H_FLAGS
        lda     kind
        sta     (r0),y
        sec
        rts

; ------------------------------------------------------------------------
; Points the master pointer in handle at data.
;
; @param r1  the data
; ------------------------------------------------------------------------
point_master:
        lda     handle
        sta     r3
        lda     handle + 1
        sta     r3+1
        ldy     #MP_ADDRESS
        lda     r1
        sta     (r3),y
        iny
        lda     r1+1
        sta     (r3),y
        rts

; ------------------------------------------------------------------------
; Reads the size of the block r0, header included, into block_size.
; ------------------------------------------------------------------------
size_of_r0:
        ldy     #H_SIZE
        lda     (r0),y
        sta     block_size
        iny
        lda     (r0),y
        sta     block_size + 1
        rts

; ------------------------------------------------------------------------
; Swaps r0 and r3.
; ------------------------------------------------------------------------
swap_r0_r3:
        ldx     #1
@byte:
        lda     r0,x
        ldy     r3,x
        sta     r3,x
        sty     r0,x
        dex
        bpl     @byte
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Locks a handle's block: it is not moved nor purged until unlocked
; (HLock). It counts as used now, for purging.
;
; @param A  the handle, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
mem_lock:
        jsr     r1_from_handle
        inc     clock
        ldy     #MP_USED
        lda     clock
        sta     (r1),y
        lda     #BF_LOCKED
        jmp     set_flag

; ------------------------------------------------------------------------
; Unlocks a handle's block (HUnlock).
;
; @param A  the handle, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
mem_unlock:
        jsr     r1_from_handle
        lda     #BF_LOCKED
        jmp     clear_flag

; ------------------------------------------------------------------------
; Lets a handle's block be thrown away when room is needed (HPurge).
;
; @param A  the handle, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
mem_purgeable:
        jsr     r1_from_handle
        lda     #BF_PURGEABLE
        jmp     set_flag

; ------------------------------------------------------------------------
; Keeps a handle's block from being thrown away (HNoPurge).
;
; @param A  the handle, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
mem_unpurgeable:
        jsr     r1_from_handle
        lda     #BF_PURGEABLE
        jmp     clear_flag

; ------------------------------------------------------------------------
; Gives back every block and handle of the owners from one on: how the
; main program's memory goes when another takes over (system.s). Not
; from OWNER_SYSTEM, whose blocks hold the master pointers.
;
; @param Y  the first owner
; ------------------------------------------------------------------------
mem_dispose_from:
        lda     #$FF
        bne     dispose

; ------------------------------------------------------------------------
; Gives back every block and handle of an owner: how an application's
; memory goes when it quits. Not for OWNER_SYSTEM, whose blocks hold the
; master pointers.
;
; @param Y  the owner
; ------------------------------------------------------------------------
mem_dispose_owner:
        tya
dispose:
        sta     req_last
        sty     req_owner
        jsr     first_block
@block:
        jsr     at_end
        bcs     @masters
        ldy     #H_FLAGS
        lda     (r0),y
        and     #BK_KIND
        beq     @next                   ; free
        ldy     #H_OWNER
        lda     (r0),y
        jsr     owner_wanted
        bcs     @next
        jsr     free_block
@next:
        jsr     next_block
        jmp     @block

@masters:
        ; Its master pointers, purged ones too.
        lda     groups
        sta     r1
        lda     groups + 1
        sta     r1+1
@group:
        lda     r1+1
        beq     @done
        jsr     dispose_owner_in_group
        ldy     #GROUP_NEXT
        lda     (r1),y
        tax
        iny
        lda     (r1),y
        sta     r1+1
        stx     r1
        jmp     @group
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether an owner is one of req_owner to req_last.
;
; @param A  the owner
; @return C  clear when it is
; ------------------------------------------------------------------------
owner_wanted:
        cmp     req_owner
        bcc     @not
        cmp     req_last
        beq     @is
        bcs     @not
@is:
        clc
        rts
@not:
        sec
        rts

; ------------------------------------------------------------------------
; Frees the master pointers of req_owner to req_last in the group r1.
; ------------------------------------------------------------------------
dispose_owner_in_group:
        ldy     #GROUP_ENTRIES + MP_OWNER
        ldx     #MP_PER_GROUP
@entry:
        lda     (r1),y
        jsr     owner_wanted
        bcs     @next
        lda     #OWNER_NONE
        sta     (r1),y
@next:
        tya
        clc
        adc     #MP_SIZE
        tay
        dex
        bne     @entry
        rts

; ------------------------------------------------------------------------
; Finds whose block an address is in, by walking the heap from its start.
; A block of size 0, or one running past the heap, ends the walk: the
; heap may be broken when this is asked (the desktop's app_brk).
;
; @param A  the address, low byte (X high byte)
; @return A  the block's owner; C set when the address is in no block
; ------------------------------------------------------------------------
mem_owner_of:
        sta     r1
        stx     r1 + 1
        lda     heap_start
        sta     r0
        lda     heap_start + 1
        sta     r0 + 1
@block:
        ; The block's end, in r2; past the heap's end, the walk stops.
        ldy     #H_SIZE
        lda     (r0),y
        clc
        adc     r0
        sta     r2
        iny
        lda     (r0),y
        adc     r0 + 1
        sta     r2 + 1
        bcs     @none
        lda     r0
        cmp     r2
        lda     r0 + 1
        sbc     r2 + 1
        bcs     @none                   ; size 0
        lda     heap_end
        cmp     r2
        lda     heap_end + 1
        sbc     r2 + 1
        bcc     @none

        ; The address before the block's end: it is in this one (the
        ; blocks before it ended at or before the address).
        lda     r1
        cmp     r2
        lda     r1 + 1
        sbc     r2 + 1
        bcc     @found
        lda     r2
        sta     r0
        lda     r2 + 1
        sta     r0 + 1
        jmp     @block
@found:
        lda     r1
        cmp     heap_start
        lda     r1 + 1
        sbc     heap_start + 1
        bcc     @none                   ; below the heap
        ldy     #H_OWNER
        lda     (r0),y
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; The largest block that could be allocated now, without compacting.
;
; @return A  its size, low byte (X high byte)
; ------------------------------------------------------------------------
mem_largest:
        lda     #0
        sta     largest
        sta     largest + 1
        jsr     first_block
@block:
        jsr     at_end
        bcs     @done
        ldy     #H_FLAGS
        lda     (r0),y
        and     #BK_KIND
        bne     @next
        jsr     coalesce

        ; Bigger than the largest so far?
        ldy     #H_SIZE
        lda     (r0),y
        sec
        sbc     #HEADER
        tax
        iny
        lda     (r0),y
        sbc     #0
        bcc     @next                   ; smaller than a header
        cmp     largest + 1
        bcc     @next
        bne     @bigger
        cpx     largest
        bcc     @next
@bigger:
        sta     largest + 1
        stx     largest
@next:
        jsr     next_block
        jmp     @block
@done:
        lda     largest
        ldx     largest + 1
        rts

; ------------------------------------------------------------------------
; Moves every handle's block that may move down over the gaps before it,
; so the free room comes together (CompactMem).
; ------------------------------------------------------------------------
mem_compact:
        lda     #0
        sta     have_gap
        jsr     first_block
@block:
        jsr     at_end
        bcs     @end
        ldy     #H_FLAGS
        lda     (r0),y
        tax
        and     #BK_KIND
        beq     @free
        cmp     #BK_HANDLE
        bne     @stays
        txa
        and     #BF_LOCKED | BF_STAYS
        bne     @stays

        ; A block that may move: down to the gap, if there is one.
        lda     have_gap
        beq     @next
        jsr     move_to_gap
        jmp     @block

@free:
        lda     have_gap
        bne     @next
        lda     r0
        sta     r3
        lda     r0+1
        sta     r3+1
        inc     have_gap
        bne     @next

@stays:
        ; The gap before it ends here.
        lda     have_gap
        beq     @next
        jsr     close_gap
@next:
        jsr     next_block
        jmp     @block

@end:
        lda     have_gap
        beq     @done
        jmp     close_gap
@done:
        rts

; ------------------------------------------------------------------------
; Moves the block r0 down to the gap at r3, changes its master pointer,
; and moves r0 to the block after where it was and r3 past it.
; ------------------------------------------------------------------------
move_to_gap:
        ldy     #H_SIZE
        lda     (r0),y
        sta     block_size
        iny
        lda     (r0),y
        sta     block_size + 1

        ; Copied down: the copy may run over its old place.
        lda     r0
        sta     r2
        lda     r0+1
        sta     r2+1
        lda     r3
        sta     r1
        lda     r3+1
        sta     r1+1
        jsr     copy_down

        ; Its master pointer to its new data.
        ldy     #H_MASTER
        lda     (r3),y
        sta     r1
        iny
        lda     (r3),y
        sta     r1+1
        ldy     #MP_ADDRESS
        lda     r3
        clc
        adc     #HEADER
        sta     (r1),y
        iny
        lda     r3+1
        adc     #0
        sta     (r1),y

        ; On past it, at both ends.
        lda     r0
        clc
        adc     block_size
        sta     r0
        lda     r0+1
        adc     block_size + 1
        sta     r0+1
        lda     r3
        clc
        adc     block_size
        sta     r3
        lda     r3+1
        adc     block_size + 1
        sta     r3+1
        rts

; ------------------------------------------------------------------------
; Copies block_size bytes from r2 down to r1 (r1 below r2, or apart),
; first to last. Changes r1 and r2.
; ------------------------------------------------------------------------
copy_down:
        ldy     #0
        ldx     block_size + 1
        beq     @tail
@page:
        lda     (r2),y
        sta     (r1),y
        iny
        bne     @page
        inc     r2+1
        inc     r1+1
        dex
        bne     @page
@tail:
        ldx     block_size
        beq     @done
@byte:
        lda     (r2),y
        sta     (r1),y
        iny
        dex
        bne     @byte
@done:
        rts

; ------------------------------------------------------------------------
; Makes the gap from r3 up to r0 (or the heap's end) one free block.
; ------------------------------------------------------------------------
close_gap:
        lda     #0
        sta     have_gap
        jsr     at_end
        bcc     @size
        lda     heap_end
        sta     r0
        lda     heap_end + 1
        sta     r0+1
@size:
        ldy     #H_SIZE
        lda     r0
        sec
        sbc     r3
        sta     (r3),y
        iny
        lda     r0+1
        sbc     r3+1
        sta     (r3),y
        lda     #BK_FREE
        ldy     #H_FLAGS
        sta     (r3),y
        iny
        sta     (r3),y                  ; H_OWNER
        iny
        sta     (r3),y                  ; H_MASTER
        iny
        sta     (r3),y
        rts

; ------------------------------------------------------------------------
; Takes memory at a fixed address (jump table), for what must be there: a
; bank for the VIC-II, a screen, a character set. A fixed block of the
; main program's (OWNER_MAIN), its data at the address asked for (its
; header just before it); given back with mem_dispose_block, or when the
; main program ends. Handles in the way are moved (compacting), and
; purgeable ones thrown away, as for any block; taken first, before much
; is loaded, the room is always free.
;
; @param A  the address, low byte (X high byte)
; @param Y  how many pages (256 bytes), 1 to 255
; @return A  the address, low byte (X high byte); C set when something
;            fixed or locked is there, or it is not in the heap
; ------------------------------------------------------------------------
mem_reserve:
        sta     reserve_at
        stx     reserve_at + 1
        tya
        beq     @fail
        sta     want + 1
        lda     #HEADER
        sta     want
        lda     #BK_FIXED
        sta     kind
        lda     #OWNER_MAIN
        sta     owner
        lda     #0
        sta     align
        sta     master
        sta     master + 1
        lda     reserve_at
        sec
        sbc     #HEADER
        sta     target
        lda     reserve_at + 1
        sbc     #0
        sta     target + 1

        ; Free there now, or after compacting, or after purging.
        jsr     find_at
        bcc     @take
        jsr     mem_compact
@again:
        jsr     find_at
        bcc     @take
        jsr     purge_one
        bcs     @fail
        jsr     mem_compact
        jmp     @again
@take:
        jsr     take
        lda     reserve_at
        ldx     reserve_at + 1
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; Finds the free block that holds want bytes from target on, free blocks
; after one joined to it first, and cuts the room before target off it
; as a free block of its own.
;
; @return C  set when there is none; else r0 is the block at target
; ------------------------------------------------------------------------
find_at:
        jsr     first_block
@block:
        jsr     at_end
        bcs     @done

        ; Blocks are in order: one past target means none holds it.
        lda     target
        cmp     r0
        lda     target + 1
        sbc     r0 + 1
        bcc     @none
        ldy     #H_FLAGS
        lda     (r0),y
        and     #BK_KIND
        bne     @next
        jsr     coalesce
        jsr     holds_target
        bcc     @done
@next:
        jsr     next_block
        jmp     @block
@none:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the free block r0, which starts at or before target,
; holds want bytes from target on, with room before target for a free
; block's header or none; if so, cuts that room off (cut_lead).
;
; @return C  clear when it does, r0 then the block at target
; ------------------------------------------------------------------------
holds_target:
        ; lead = target - r0, which must be 0 or a header at least.
        lda     target
        sec
        sbc     r0
        sta     lead
        lda     target + 1
        sbc     r0 + 1
        sta     lead + 1
        bne     @room
        lda     lead
        beq     @room
        cmp     #HEADER
        bcc     @no

@room:
        ; lead + want <= size?
        lda     lead
        clc
        adc     want
        sta     r1
        lda     lead + 1
        adc     want + 1
        sta     r1 + 1
        bcs     @no
        ldy     #H_SIZE + 1
        lda     (r0),y
        cmp     r1 + 1
        bcc     @no
        bne     @yes
        dey
        lda     (r0),y
        cmp     r1
        bcc     @no
@yes:
        lda     lead
        ora     lead + 1
        beq     @fit
        jmp     cut_lead
@fit:
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Finds room for a block of want bytes, of kind, owner, align and master:
; compacting, then purging, when none is free. Takes it.
;
; @return C  set when there is no room; else r0 is the block
; ------------------------------------------------------------------------
allocate:
        jsr     find_fit
        bcc     @take
        jsr     mem_compact
@again:
        jsr     find_fit
        bcc     @take
        jsr     purge_one
        bcs     @done
        jsr     mem_compact
        jmp     @again
@take:
        jsr     take
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Finds the first free block that fits want (and align): free blocks
; after one are joined to it first.
;
; @return C  set when none fits; else r0 is it, cut at the front to start
;            the data on a page when align is set
; ------------------------------------------------------------------------
find_fit:
        jsr     first_block
@block:
        jsr     at_end
        bcs     @done
        ldy     #H_FLAGS
        lda     (r0),y
        and     #BK_KIND
        bne     @next
        jsr     coalesce
        jsr     fits
        bcc     @done
@next:
        jsr     next_block
        jmp     @block
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the free block r0 holds want bytes; with align, from the
; first page start where a free block fits before it (none, or a header
; at least). Then cuts that room off as a free block of its own.
;
; @return C  clear when it fits, r0 then the part that does
; ------------------------------------------------------------------------
fits:
        lda     #0
        sta     lead
        sta     lead + 1
        lda     align
        beq     @check

        ; The room to the next page start for the data: -(r0 + HEADER).
        lda     r0
        clc
        adc     #HEADER
        eor     #$FF
        clc
        adc     #1
        sta     lead
        beq     @check
        cmp     #HEADER
        bcs     @check
        inc     lead + 1                ; too small for a free block: a page on

@check:
        ; lead + want <= size?
        lda     lead
        clc
        adc     want
        sta     r1
        lda     lead + 1
        adc     want + 1
        sta     r1+1
        ldy     #H_SIZE + 1
        lda     (r0),y
        cmp     r1+1
        bcc     @no
        bne     @yes
        dey
        lda     (r0),y
        cmp     r1
        bcc     @no
@yes:
        lda     lead
        ora     lead + 1
        beq     @fit
        jmp     cut_lead
@fit:
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Cuts lead bytes off the front of the free block r0 as a free block of
; their own, and points r0 at the rest.
;
; @return C  clear
; ------------------------------------------------------------------------
cut_lead:
        ; The rest: lead bytes on, the size less lead.
        lda     r0
        clc
        adc     lead
        sta     r1
        lda     r0+1
        adc     lead + 1
        sta     r1+1
        ldy     #H_SIZE
        lda     (r0),y
        sec
        sbc     lead
        sta     (r1),y
        iny
        lda     (r0),y
        sbc     lead + 1
        sta     (r1),y

        ; The front: lead bytes.
        ldy     #H_SIZE
        lda     lead
        sta     (r0),y
        iny
        lda     lead + 1
        sta     (r0),y
        lda     r1
        sta     r0
        lda     r1+1
        sta     r0+1
        jsr     free_block
        clc
        rts

; ------------------------------------------------------------------------
; Takes want bytes of the free block r0: what is left after them becomes
; a free block, if it can hold a header; then the header is written.
; ------------------------------------------------------------------------
take:
        ; The rest: size - want.
        ldy     #H_SIZE
        lda     (r0),y
        sec
        sbc     want
        sta     r2
        iny
        lda     (r0),y
        sbc     want + 1
        sta     r2+1
        bne     @cut
        lda     r2
        cmp     #HEADER
        bcc     @header                 ; too little: it stays in the block

@cut:
        lda     r0
        clc
        adc     want
        sta     r1
        lda     r0+1
        adc     want + 1
        sta     r1+1
        ldy     #H_SIZE
        lda     r2
        sta     (r1),y
        iny
        lda     r2+1
        sta     (r1),y
        lda     #BK_FREE
        ldy     #H_FLAGS
        sta     (r1),y
        iny
        sta     (r1),y
        iny
        sta     (r1),y
        iny
        sta     (r1),y
        ldy     #H_SIZE
        lda     want
        sta     (r0),y
        iny
        lda     want + 1
        sta     (r0),y

@header:
        ldy     #H_FLAGS
        lda     kind
        sta     (r0),y
        iny
        lda     owner
        sta     (r0),y
        iny
        lda     master
        sta     (r0),y
        iny
        lda     master + 1
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Throws away the purgeable handle's block that was locked longest ago,
; of those not locked now (its master pointer becomes 0).
;
; @return C  set when there is none
; ------------------------------------------------------------------------
purge_one:
        lda     #0
        sta     found
        sta     best_age
        jsr     first_block
@block:
        jsr     at_end
        bcs     @chosen
        ldy     #H_FLAGS
        lda     (r0),y
        and     #BK_KIND | BF_LOCKED | BF_PURGEABLE
        cmp     #BK_HANDLE | BF_PURGEABLE
        bne     @next

        ; Its age: the locks since its last one.
        ldy     #H_MASTER
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1+1
        ldy     #MP_USED
        lda     clock
        sec
        sbc     (r1),y
        ldx     found
        beq     @best
        cmp     best_age
        bcc     @next
        beq     @next
@best:
        sta     best_age
        lda     r0
        sta     best
        lda     r0+1
        sta     best + 1
        lda     #1
        sta     found
@next:
        jsr     next_block
        jmp     @block

@chosen:
        lda     found
        beq     @none
        lda     best
        sta     r0
        lda     best + 1
        sta     r0+1
        jsr     purge_block
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Throws away the handle's block r0: its master pointer becomes 0.
; ------------------------------------------------------------------------
purge_block:
        ldy     #H_MASTER
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1+1
        lda     #0
        ldy     #MP_ADDRESS
        sta     (r1),y
        iny
        sta     (r1),y
        jmp     free_block

; ------------------------------------------------------------------------
; Finds a master pointer not in use and gives it to mp_owner, adding a
; group of them when all are used.
;
; @return C  set when there is no room for a group; else r1 is it
; ------------------------------------------------------------------------
new_master:
        lda     groups
        sta     r2
        lda     groups + 1
        sta     r2+1
@group:
        lda     r2+1
        beq     @grow
        jsr     free_master_in_group
        bcc     @done
        ldy     #GROUP_NEXT
        lda     (r2),y
        tax
        iny
        lda     (r2),y
        sta     r2+1
        stx     r2
        jmp     @group

@grow:
        jsr     new_group
        bcc     new_master
@done:
        rts

; ------------------------------------------------------------------------
; Finds a master pointer not in use in the group r2, and gives it to
; mp_owner.
;
; @return C  set when there is none; else r1 is it
; ------------------------------------------------------------------------
free_master_in_group:
        lda     r2
        clc
        adc     #GROUP_ENTRIES
        sta     r1
        lda     r2+1
        adc     #0
        sta     r1+1
        lda     #MP_PER_GROUP
        sta     count
@entry:
        ldy     #MP_OWNER
        lda     (r1),y
        beq     @found
        lda     r1
        clc
        adc     #MP_SIZE
        sta     r1
        bcc     @more
        inc     r1+1
@more:
        dec     count
        bne     @entry
        sec
        rts

@found:
        lda     mp_owner
        sta     (r1),y
        lda     #0
        ldy     #MP_ADDRESS
        sta     (r1),y
        iny
        sta     (r1),y
        ldy     #MP_USED
        lda     clock
        sta     (r1),y
        clc
        rts

; ------------------------------------------------------------------------
; Adds a group of master pointers, none in use: a fixed block of the
; system's, first in the list.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
new_group:
        lda     #<(MP_GROUP_SIZE + HEADER)
        sta     want
        lda     #>(MP_GROUP_SIZE + HEADER)
        sta     want + 1
        lda     #BK_FIXED
        sta     kind
        lda     #OWNER_SYSTEM
        sta     owner
        lda     #0
        sta     align
        sta     master
        sta     master + 1
        jsr     allocate
        bcs     @done

        ; Its data: the link, then the master pointers, all 0.
        jsr     data_of_r0
        sta     r1
        stx     r1+1
        ldy     #MP_GROUP_SIZE - 1
        lda     #0
@clear:
        sta     (r1),y
        dey
        bpl     @clear
        ldy     #GROUP_NEXT
        lda     groups
        sta     (r1),y
        iny
        lda     groups + 1
        sta     (r1),y
        lda     r1
        sta     groups
        lda     r1+1
        sta     groups + 1
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Keeps a caller's size, as a whole block in want, and owner.
;
; @param A  the size, low byte
; @param X  its high byte
; @param Y  the owner
; ------------------------------------------------------------------------
take_request:
        sty     req_owner
        sty     owner
        ; fall through

; ------------------------------------------------------------------------
; Sets want to a size with the header.
;
; @param A  the size, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
set_want:
        clc
        adc     #HEADER
        sta     want
        txa
        adc     #0
        sta     want + 1
        rts

; ------------------------------------------------------------------------
; Gives back the block of the handle r1, if it has one; the handle keeps
; its master pointer, at 0.
; ------------------------------------------------------------------------
free_handle_block:
        ldy     #MP_ADDRESS + 1
        lda     (r1),y
        beq     @done
        tax
        dey
        lda     (r1),y
        jsr     r0_from_data
        jsr     free_block
        lda     #0
        ldy     #MP_ADDRESS
        sta     (r1),y
        iny
        sta     (r1),y
@done:
        rts

; ------------------------------------------------------------------------
; Sets a flag of the block of the handle r1, if it has one.
;
; @param A  the flag
; ------------------------------------------------------------------------
set_flag:
        pha
        jsr     r0_of_handle
        pla
        bcs     @done
        ldy     #H_FLAGS
        ora     (r0),y
        sta     (r0),y
@done:
        rts

; ------------------------------------------------------------------------
; Clears a flag of the block of the handle r1, if it has one.
;
; @param A  the flag
; ------------------------------------------------------------------------
clear_flag:
        eor     #$FF
        pha
        jsr     r0_of_handle
        pla
        bcs     @done
        ldy     #H_FLAGS
        and     (r0),y
        sta     (r0),y
@done:
        rts

; ------------------------------------------------------------------------
; Points r0 at the block of the handle r1.
;
; @return C  set when it has none (purged)
; ------------------------------------------------------------------------
r0_of_handle:
        ldy     #MP_ADDRESS + 1
        lda     (r1),y
        beq     @none
        tax
        dey
        lda     (r1),y
        jsr     r0_from_data
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Points r1 at a handle.
;
; @param A  the handle, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
r1_from_handle:
        sta     r1
        stx     r1+1
        rts

; ------------------------------------------------------------------------
; Points r0 at the block whose data is at A and X.
;
; @param A  the data, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
r0_from_data:
        sec
        sbc     #HEADER
        sta     r0
        txa
        sbc     #0
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; The data of the block r0.
;
; @return A  its address, low byte (X high byte); C clear
; ------------------------------------------------------------------------
data_of_r0:
        lda     r0+1
        tax
        lda     r0
        clc
        adc     #HEADER
        bcc     @done
        inx
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Marks the block r0 free, of no one.
; ------------------------------------------------------------------------
free_block:
        lda     #BK_FREE
        ldy     #H_FLAGS
        sta     (r0),y
        iny
        sta     (r0),y                  ; H_OWNER
        iny
        sta     (r0),y                  ; H_MASTER
        iny
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Joins the free blocks after the free block r0 to it.
; ------------------------------------------------------------------------
coalesce:
        ; The block after it: r1.
        ldy     #H_SIZE
        lda     (r0),y
        clc
        adc     r0
        sta     r1
        iny
        lda     (r0),y
        adc     r0+1
        sta     r1+1

        ; At the end, or not free: done.
        cmp     heap_end + 1
        bcc     @inside
        bne     @done
        lda     r1
        cmp     heap_end
        bcs     @done
@inside:
        ldy     #H_FLAGS
        lda     (r1),y
        and     #BK_KIND
        bne     @done

        ldy     #H_SIZE
        lda     (r0),y
        clc
        adc     (r1),y
        sta     (r0),y
        iny
        lda     (r0),y
        adc     (r1),y
        sta     (r0),y
        jmp     coalesce
@done:
        rts

; ------------------------------------------------------------------------
; Points r0 at the first block.
; ------------------------------------------------------------------------
first_block:
        lda     heap_start
        sta     r0
        lda     heap_start + 1
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; Points r0 at the block after it.
; ------------------------------------------------------------------------
next_block:
        ldy     #H_SIZE
        lda     (r0),y
        clc
        adc     r0
        tax
        iny
        lda     (r0),y
        adc     r0+1
        sta     r0+1
        stx     r0
        rts

; ------------------------------------------------------------------------
; Tells whether r0 is at the heap's end.
;
; @return C  set when it is
; ------------------------------------------------------------------------
at_end:
        lda     r0+1
        cmp     heap_end + 1
        bne     @done
        lda     r0
        cmp     heap_end
@done:
        rts
