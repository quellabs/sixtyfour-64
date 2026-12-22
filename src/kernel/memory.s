; The one allocator, as the first Macintosh's Memory Manager: one heap of
; fixed blocks and handles. Room is the first free block that fits; failing
; that, the heap is compacted (handles neither locked nor staying move
; down), then purgeable handles go, the one locked longest ago first.
;
; Once the start is over (mem_fixed_high), fixed blocks are taken from the
; top of the highest free block that fits instead, so they lie together at
; the heap's top, away from the handles and code that compacting moves
; down. Master pointer groups, which never move either, stay low.
;
; Step B (docs/plan.md): a handle marked swappable (mem_swappable) has
; BF_SWAP. When room runs out, after compacting, the unlocked handle's
; block locked longest ago that is swappable or purgeable goes: a
; swappable one out to a place the memory KEXT (KIND_MEMORY, its
; XM_VERSION 3 or later) gives it in expansion memory, a purgeable one
; thrown away. A block out keeps its place in its master pointer: its
; address's high byte MP_OUT, the place in the low byte and MP_USED.
; mem_lock brings a block back, wherever there is room, its place given
; back. Unmarked handles never go out. With no memory KEXT, or the REU full,
; nothing more goes out while that allocation lasts; the marks stay, and
; the next allocation short of room tries again.
;
; Every routine changes r0 to r3.

        .include "memory.inc"
        .include "tag.inc"
        .include "xmem.inc"

        .export mem_init, mem_new_block, mem_dispose_block
        .export mem_new_handle, mem_new_code, mem_dispose_handle
        .export mem_reallocate, mem_set_size, mem_lock, mem_unlock
        .export mem_purgeable, mem_unpurgeable, mem_dispose_owner, mem_dispose_from
        .export mem_swappable, mem_unswappable
        .export mem_compact, mem_largest, mem_grow, mem_owner_of, mem_reserve
        .export mem_grow_fixed, mem_grow_down
        .export copy_down               ; mainprog.s's too
        .exportzp block_size
        .export mem_cut_block           ; the o65 loader's, not in the jump table
        .export mem_fixed_high          ; the start's end's, not in the jump table

        .importzp r0, r1, r2, r3
        .import kexts_ended, kext_find

XM_PAGES        = 3             ; the memory KEXT's version with places

AT_TARGET       = $80           ; align: the data at target (mem_reserve)

        .assert GROUP_NEXT = 0, error, "first_group reads groups as a group"

        .segment "KERNELZP": zeropage

heap_start: .res 2
heap_end:   .res 2
groups:     .res 2              ; the first group of master pointers, or 0
clock:      .res 1              ; counts locks: the age of a purgeable handle
fixed_high: .res 1              ; not 0: fixed blocks from the top (mem_fixed_high)

want:       .res 2              ; allocate's arguments: the whole block,
kind:       .res 1              ; its H_FLAGS, its owner and its master
owner:      .res 1              ; pointer (in the header's order, for
master:     .res 2              ; take), its data's alignment (a page or
align:      .res 1              ; AT_TARGET)
ARGS        = align + 1 - want  ; new_handle keeps want to align
        .assert H_OWNER = H_FLAGS + 1 && H_MASTER = H_FLAGS + 2, error, "take writes the header from kind on"

req_owner:  .res 1              ; a caller's owner and handle
req_last:   .res 1              ; mem_dispose_owner's: the last owner to go
handle:     .res 2
mp_owner:   .res 1              ; new_master's owner
lead:       .res 2              ; fits': the room before a page starts
block_size: .res 2              ; mem_compact's
have_gap:   .res 1
best:       .res 2              ; purge_one's (high byte 0: none yet)
largest     = best              ; mem_largest's
last        = best              ; find_high's: the last free block that fits
best_age:   .res 1
may_go:     .res 1              ; purge_one's: what may go (BF_SWAP off
                                ; once one could not go out)
target:     .res 2              ; mem_reserve's: the block's address
old:        .res 2              ; mem_set_size's: the block it had
entry:      .res 1              ; xm_call's: the entry, A and X
xm_a:       .res 1
xm_x:       .res 1
lock_sp:    .res 1              ; mem_lock's caller's stack pointer

        .segment "DATA"

; Calls the memory KEXT's entry xm_call found.
xm_jmp: jmp     $0000

        .segment "HICODE"

        .segment "BOOT"

; ------------------------------------------------------------------------
; Makes the heap one free block, with no master pointers yet.
;
; @param r0  its start
; @param r1  its end (the first byte after it)
; ------------------------------------------------------------------------
mem_init:
        lda     r0
        sta     heap_start
        sta     heap_end
        lda     r0+1
        sta     heap_start + 1
        sta     heap_end + 1
        lda     #0
        sta     groups
        sta     groups + 1
        sta     clock
        sta     fixed_high
        jmp     mem_grow                ; from nothing to r1

; ------------------------------------------------------------------------
; Takes fixed blocks from the heap's top from now on: called when the
; start is over and the heap has all its memory. Until then they are
; taken first fit, so what the start loads lies together at the bottom.
; ------------------------------------------------------------------------
mem_fixed_high:
        lda     #1
        sta     fixed_high
        rts

; ------------------------------------------------------------------------
; Adds the memory from the heap's end up to a new end, as a free block
; (mem_grow) or as a fixed block of the system's (mem_grow_fixed: what
; the heap goes round, such as the screen).
;
; @param r1  the new end (the first byte after it)
; ------------------------------------------------------------------------
mem_grow_fixed:
        lda     #BK_FIXED
        ldx     #OWNER_SYSTEM
        bne     grow                    ; always
mem_grow:
        lda     #BK_FREE
        tax
grow:
        pha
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
set_kind:
        pla
        ldy     #H_FLAGS
        sta     (r0),y
        iny
        txa
        sta     (r0),y                  ; H_OWNER
        lda     #0
        iny
        sta     (r0),y                  ; H_MASTER
        iny
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Adds the memory from a new start up to the heap's start, before it, as
; a block of a kind and owner.
;
; @param r1  the new start
; @param A   the block's kind (BK_FREE or BK_FIXED; X its owner, or 0)
; ------------------------------------------------------------------------
mem_grow_down:
        pha
        lda     r1
        sta     r0
        lda     r1+1
        sta     r0+1
        ldy     #H_SIZE
        lda     heap_start
        sec
        sbc     r0
        sta     (r0),y
        iny
        lda     heap_start + 1
        sbc     r0+1
        sta     (r0),y
        lda     r0
        sta     heap_start
        lda     r0+1
        sta     heap_start + 1
        jmp     set_kind

        .segment "HICODE"

; ------------------------------------------------------------------------
; Takes memory at a fixed address, for what must be there (a VIC-II bank,
; a screen, a character set): a fixed block of OWNER_MAIN's, its header
; just before the address. Handles in the way are moved or purged; taken
; before much is loaded, the room is always free.
;
; @param A  the address, low byte (X high byte)
; @param Y  how many pages (256 bytes), 1 to 255
; @return A  the address, low byte (X high byte); C set when something
;            fixed or locked is there, or it is not in the heap
; ------------------------------------------------------------------------
mem_reserve:
        sec
        sbc     #HEADER
        sta     target
        txa
        sbc     #0
        sta     target + 1
        tya
        beq     @fail
        sta     want + 1
        lda     #HEADER
        sta     want
        lda     #OWNER_MAIN
        sta     owner
        lda     #AT_TARGET
        jsr     allocate_aligned
        bcc     data_of_r0              ; r0 is the block at target
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; Allocates a fixed block (NewPtr).
;
; @param A  its size, low byte (X high byte)
; @param Y  its owner
; @return A  its data, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
mem_new_block:
        jsr     take_request
        jsr     allocate_fixed
        bcs     data_done
        ; fall through

; ------------------------------------------------------------------------
; The data of the block r0.
;
; @return A  its address, low byte (X high byte); C clear
; ------------------------------------------------------------------------
data_of_r0:
        lda     r0
        clc
        adc     #HEADER
        ldx     r0+1
        bcc     data_done
        inx
        clc
data_done:
        rts

; ------------------------------------------------------------------------
; Allocates a handle and its block (NewHandle).
;
; @param A  the size, low byte (X high byte)
; @param Y  its owner
; @return A  the handle, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
mem_new_handle:
        jsr     take_request
        lda     #BK_HANDLE
        ldy     #0
        beq     new_handle              ; always

; ------------------------------------------------------------------------
; Allocates a handle for code relocated by pages: its data starts a page,
; and its block is never moved.
;
; @param A  the size, low byte (X high byte)
; @param Y  its owner
; @return A  the handle, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
mem_new_code:
        jsr     take_request
        lda     #BK_HANDLE | BF_STAYS
        ldy     #1
        ; fall through

; ------------------------------------------------------------------------
; Allocates a handle: a master pointer, then its block.
;
; @param A  its kind
; @param Y  its align
; @return A  the handle, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
new_handle:
        sta     kind
        sty     align

        ; Kept across new_master, which may allocate a group.
        ldx     #ARGS - 1
@keep:
        lda     want,x
        pha
        dex
        bpl     @keep
        lda     req_owner
        sta     mp_owner
        jsr     new_master
        ldx     #<-ARGS
@back:
        pla
        sta     want + ARGS,x           ; from want on: X wraps in page 0
        inx
        bne     @back
        bcs     @done

        jsr     handle_is_r1
        jsr     fill_handle
        bcc     @done

        ; No room for the block: the master pointer goes back.
        lda     handle
        ldx     handle + 1
        jsr     mem_dispose_handle
        sec
@done:
        lda     handle
        ldx     handle + 1
        rts

; ------------------------------------------------------------------------
; Gives a handle a new block, its old one given back and its contents
; lost: how a purged handle is filled again (ReallocHandle).
;
; @param A   the size, low byte (X high byte)
; @param r1  the handle
; @return C  set when there is no room; the handle then has no block
; ------------------------------------------------------------------------
mem_reallocate:
        jsr     want_handle
        jsr     free_handle_block
        ; fall through

; ------------------------------------------------------------------------
; Gives the handle r1 (also in handle and master), which has no block, a
; movable one of want bytes (align 0), of its owner.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
refill:
        ldy     #MP_OWNER
        lda     (r1),y
        sta     req_owner
        lda     #BK_HANDLE
        sta     kind
        ; fall through

; ------------------------------------------------------------------------
; Allocates the block of the handle in handle (and master) from want,
; kind, align and req_owner, and points the master pointer at it.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
fill_handle:
        lda     req_owner
        sta     owner
        jsr     allocate
        bcs     point_done
        ; fall through, C clear

; ------------------------------------------------------------------------
; Points the master pointer in handle at the data of the block r0.
; Changes r1 and r3; keeps C clear.
; ------------------------------------------------------------------------
point_master_r0:
        lda     handle
        sta     r3
        lda     handle + 1
        sta     r3+1
        jsr     data_of_r0
        sta     r1
        stx     r1+1
        ldy     #MP_ADDRESS
        sta     (r3),y
        iny
        txa
        sta     (r3),y
point_done:
        rts

; ------------------------------------------------------------------------
; Changes the size of a handle's block, keeping what fits (SetHandleSize).
; It stays put when it shrinks or the free blocks after it are enough,
; else it moves, unless locked or staying. A purged handle gets a new block.
;
; @param A   the size, low byte (X high byte)
; @param r1  the handle
; @return C  set when there is no room; the handle then stays as it was
; ------------------------------------------------------------------------
mem_set_size:
        pha
        txa
        pha
        jsr     handle_is_r1
        jsr     bring_in                ; out: back first, as it was
        pla
        tax
        pla
        bcs     point_done
        ; fall through

set_size:
        jsr     want_handle
        jsr     r0_of_handle
        bcs     refill                  ; purged: a new block
        jsr     kind_of_r0              ; the new header as the old

        ; Smaller, or room in the free blocks after it: where it is.
        jsr     room_after
        bcs     move_block
        jmp     take

; ------------------------------------------------------------------------
; Cuts a program's data block (data and bss, the o65 loader's) down to a
; smaller size, where it is, the rest a free block when it can hold a
; header, and marks it as a program's data block (BF_DATA).
;
; @param A   the size, low byte (X high byte)
; @param r1  the block (its data)
; ------------------------------------------------------------------------
mem_cut_block:
        jsr     set_want
        lda     r1
        ldx     r1+1
        jsr     r0_from_data
        lda     #0
        sta     master
        sta     master + 1
        jsr     kind_of_r0
        lda     kind
        ora     #BF_DATA
        sta     kind
        jmp     take

; ------------------------------------------------------------------------
; Reads the block r0's kind and owner from its header.
; ------------------------------------------------------------------------
kind_of_r0:
        ldy     #H_FLAGS
        lda     (r0),y
        sta     kind
        iny
        lda     (r0),y
        sta     owner
        rts

; ------------------------------------------------------------------------
; Moves the handle's block r0 to a new one of want bytes, with what it
; holds. It is locked meanwhile, so the allocation neither moves nor
; purges it. When that finds no room and the block is swappable, it
; goes out and comes back in at its new size (out_and_in): the room it
; held counts then.
;
; @return C  set when there is no room; the block then stays (out, when
;            it went out and there was no room to bring it back)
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
        bcs     @back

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
        jsr     point_master_r0
        lda     r2
        clc
        adc     #HEADER
        sta     r2
        bcc     @copy
        inc     r2+1
@copy:
        jsr     copy_down
        clc

        ; The old block: given back when moved (C clear), else its flags
        ; as they were.
@back:
        ldx     old
        stx     r0
        ldx     old + 1
        stx     r0+1
        ldy     #H_FLAGS
        lda     kind
        bcs     @kept
        jmp     free_block
@kept:
        sta     (r0),y
        and     #BF_SWAP                ; keeps C (set)
        bne     out_and_in
        rts

; ------------------------------------------------------------------------
; Grows the swappable block r0 (of the handle in handle) to want bytes
; through its place: out, its room given back, then back in a block of
; want bytes. When even that finds no room it comes back as it was, if
; it can; it stays out when it cannot.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
out_and_in:
        lda     want                    ; the new size, kept
        pha
        lda     want + 1
        pha
        jsr     send_out
        bcs     @none                   ; no memory KEXT, or no place
        jsr     look_out                ; its flags, into kind
        pla
        sta     want + 1
        pla
        sta     want
        jsr     bring_sized
        bcc     @done
        jsr     bring_in                ; as large as it was, if it can
        sec
@done:
        rts
@none:
        pla
        pla
        rts

; ------------------------------------------------------------------------
; Sends the handle's block r0 out to a place the memory KEXT gives it,
; kept in its master pointer, and frees the block.
;
; @return C  set when there is no memory KEXT or no place; r1 the master
;            pointer
; ------------------------------------------------------------------------
send_out:
        jsr     master_of_r0
        ldy     #XM_OUT
        jsr     xm_call
        bcs     @done
        ldy     #MP_ADDRESS
        sta     (r1),y
        iny
        lda     #MP_OUT
        sta     (r1),y
        ldy     #MP_USED
        txa
        sta     (r1),y
        jmp     free_block              ; keeps C (clear)
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the block r0 holds want bytes, joined to the free blocks
; after it only if that makes it fit.
;
; @return C  clear when it does
; ------------------------------------------------------------------------
room_after:
        jsr     size_of_r0
        jsr     holds_want
        bcc     @done

        ; The free blocks after it, joined, at r0; the block itself at r3.
        lda     r0
        sta     r3
        lda     r0+1
        sta     r3+1
        jsr     next_block
        bcs     @back                   ; at the heap's end
        jsr     coalesce
        sec
        bne     @back                   ; not free
        ldy     #H_SIZE
        lda     block_size
        clc
        adc     (r0),y
        sta     block_size
        iny
        lda     block_size + 1
        adc     (r0),y
        sta     block_size + 1
        jsr     holds_want
@back:
        jsr     swap_r0_r3              ; keeps C
        bcs     @done
        ldy     #H_SIZE
        lda     block_size
        sta     (r0),y
        iny
        lda     block_size + 1
        sta     (r0),y
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether block_size holds want: want - block_size - 1, borrowing.
;
; @return C  clear when it does
; ------------------------------------------------------------------------
holds_want:
        lda     want
        clc
        sbc     block_size
        lda     want + 1
        sbc     block_size + 1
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
; Swaps r0 and r3. Keeps C.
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

; ------------------------------------------------------------------------
; Locks a handle's block against moving, purging and going out (HLock),
; first bringing it back when it is out; it counts as used now. When
; there is no room for it (what is locked and fixed fills the heap), the
; program that asked is stopped, as on a BRK where it called.
;
; @param A  the handle, low byte (X high byte)
; @return A  its block's address, low byte (X high byte); 0 when purged
; ------------------------------------------------------------------------
mem_lock:
        jsr     r1_from_handle          ; and handle_is_r1
        tsx
        stx     lock_sp
        jsr     bring_in
        bcs     @no_room
        inc     clock
        ldy     #MP_USED
        lda     clock
        sta     (r1),y
        lda     #BF_LOCKED
        jsr     set_flag
        ldy     #MP_ADDRESS + 1
        lda     (r1),y
        tax
        dey
        lda     (r1),y
        rts

        ; The main program's BRK handler gets where it was called from (the
        ; JSR's address: the address pushed is its last byte's).
@no_room:
        ldx     lock_sp
        lda     $0101,x
        sec
        sbc     #2
        tay
        lda     $0102,x
        sbc     #0
        ldx     #$FF
        txs
        tax
        tya
        jmp     MAIN_BRK

; ------------------------------------------------------------------------
; Marks a handle swappable: its block may wait in expansion memory while
; room is short. Without expansion memory, or with it full, the block
; stays when room runs out, still marked. Not code (BF_STAYS).
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
mem_swappable:
        jsr     r1_from_handle
        jsr     r0_of_handle
        bcs     done_swap               ; purged, or out (marked)
        ldy     #H_FLAGS
        lda     (r0),y
        tax
        and     #BF_STAYS
        bne     done_swap
        txa
        ora     #BF_SWAP
        sta     (r0),y
done_swap:
        rts

; ------------------------------------------------------------------------
; Takes the mark back (mem_swappable): the block back first if out. It
; stays out when there is no room for it.
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
mem_unswappable:
        jsr     r1_from_handle          ; and handle_is_r1
        jsr     bring_in
        bcs     done_swap
        lda     #BF_SWAP
        jmp     clear_flag

; ------------------------------------------------------------------------
; Brings the block of the handle r1 (also in handle and master) back
; from its place, when it is out, wherever there is room. r1 is the
; handle again after it.
;
; @return C  set when there is no room; it stays out
; ------------------------------------------------------------------------
bring_in:
        jsr     is_out
        beq     @out
        clc                             ; there, or purged
        rts
@out:
        jsr     look_out
        bcs     bring_back
        sta     want
        stx     want + 1
        ; fall through

; ------------------------------------------------------------------------
; Brings the block of the handle r1 (also in handle and master), which
; is out, back into a new block of want bytes and kind. r1 is the handle
; again after it.
;
; @return C  set when there is no room; it stays out
; ------------------------------------------------------------------------
bring_sized:
        ldy     #MP_OWNER
        lda     (r1),y
        sta     owner
        lda     #0
        sta     align
        jsr     allocate
        bcs     bring_back
        jsr     r1_is_handle
        jsr     place_of
        ldy     #XM_IN                  ; its data into the block r0, the
        jsr     xm_call                 ; place given back
        ldy     #MP_USED                ; used now, not the place's byte
        lda     clock
        sta     (r1),y
        jsr     point_master_r0         ; C clear
bring_back:
        jmp     r1_is_handle            ; keeps C

; ------------------------------------------------------------------------
; Reads the size and flags of the block of the handle r1, which is out.
;
; @return A  its size, low byte (X high byte); kind its flags; C set
;            when there is no memory KEXT
; ------------------------------------------------------------------------
look_out:
        jsr     place_of
        ldy     #XM_LOOK
        jsr     xm_call
        sty     kind
        rts

; ------------------------------------------------------------------------
; Tells whether the block of the handle r1 is out.
;
; @return Z  set when it is
; ------------------------------------------------------------------------
is_out:
        ldy     #MP_ADDRESS + 1
        lda     (r1),y
        cmp     #MP_OUT
        rts

; ------------------------------------------------------------------------
; Gives the place of the handle r1's block, which is out.
;
; @return A  the place, low byte (X high byte)
; ------------------------------------------------------------------------
place_of:
        ldy     #MP_USED
        lda     (r1),y
        tax
        ldy     #MP_ADDRESS
        lda     (r1),y
        rts

; ------------------------------------------------------------------------
; Calls an entry of the memory KEXT, if there is one with places
; (XM_PAGES); the entry gets A, X, r0 to r3 as given.
;
; @param Y  the entry (XM_)
; @return C  set when there is no memory KEXT; else as the entry returns
; ------------------------------------------------------------------------
xm_call:
        sta     xm_a
        stx     xm_x
        sty     entry
        lda     r0                      ; kext_find changes it
        pha
        lda     r0+1
        pha
        lda     #KIND_MEMORY
        jsr     kext_find
        bcs     @back
        cpy     #XM_PAGES
        bcc     @back                   ; C set: too old
        sta     xm_jmp + 1
        stx     xm_jmp + 2
        lda     entry                   ; times 3 (C clear)
        asl
        adc     entry
        adc     xm_jmp + 1
        sta     xm_jmp + 1
        bcc     @back
        inc     xm_jmp + 2
        clc
@back:
        pla
        sta     r0+1
        pla
        sta     r0
        bcs     @done
        lda     xm_a
        ldx     xm_x
        jmp     xm_jmp
@done:
        rts

; ------------------------------------------------------------------------
; Points r1 at the handle in handle.
; ------------------------------------------------------------------------
r1_is_handle:
        lda     handle
        sta     r1
        lda     handle + 1
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Gives back every block and handle of the owners from one on, when
; another main program takes over. Not from OWNER_SYSTEM, whose blocks
; hold the master pointers.
;
; @param Y  the first owner
; ------------------------------------------------------------------------
mem_dispose_from:
        lda     #$FF
        bne     dispose

; ------------------------------------------------------------------------
; Gives back every block and handle of an owner, as when an application
; quits. Not for OWNER_SYSTEM.
;
; @param Y  the owner
; ------------------------------------------------------------------------
mem_dispose_owner:
        tya
dispose:
        sta     req_last
        sty     req_owner
        jsr     kexts_ended             ; what KEXTs hold for them too
        jsr     first_block
        bcs     @masters
@block:
        jsr     kind_r0
        beq     @next                   ; free
        ldy     #H_OWNER
        lda     (r0),y
        jsr     owner_wanted
        bcs     @next
        jsr     free_block
@next:
        jsr     next_block
        bcc     @block

@masters:
        ; Its master pointers, purged ones too.
        jsr     first_group
        beq     @done
@group:
        jsr     dispose_owner_in_group
        jsr     next_group
        bne     @group
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether an owner is one of req_owner to req_last.
;
; @param A  the owner
; @return C  clear when it is (A changed)
; ------------------------------------------------------------------------
owner_wanted:
        cmp     req_owner
        bcc     @not
        clc                             ; A - req_last - 1: borrows when
        sbc     req_last                ; at most req_last
        rts
@not:
        sec
        rts

; ------------------------------------------------------------------------
; Frees the master pointers of req_owner to req_last in the group r2,
; giving back the places of those out.
; ------------------------------------------------------------------------
dispose_owner_in_group:
        ldy     #GROUP_ENTRIES + MP_OWNER
        ldx     #MP_PER_GROUP
@entry:
        lda     (r2),y
        jsr     owner_wanted
        bcs     @next
        lda     #OWNER_NONE
        sta     (r2),y
        dey                             ; MP_ADDRESS + 1
        lda     (r2),y
        cmp     #MP_OUT
        bne     @in
        lda     #0                      ; out: no longer
        sta     (r2),y
        txa
        pha
        tya
        pha
        iny                             ; MP_USED
        iny
        lda     (r2),y
        tax
        dey                             ; MP_ADDRESS
        dey
        dey
        lda     (r2),y
        ldy     #XM_DROP
        jsr     xm_call
        pla
        tay
        pla
        tax
@in:
        iny                             ; MP_OWNER again
@next:
        .assert MP_SIZE = 4, error, "four inys"
        iny
        iny
        iny
        iny
        dex
        bne     @entry
        rts

; ------------------------------------------------------------------------
; Finds whose block an address is in. A block of size 0 or running past
; the heap ends the walk: the heap may be broken when this is asked.
;
; @param A  the address, low byte (X high byte)
; @return A  the block's owner; C set when the address is in no block
; ------------------------------------------------------------------------
mem_owner_of:
        sta     r1
        stx     r1 + 1
        jsr     first_block
@block:
        ; The block's end, in r2.
        jsr     end_of_r0
        stx     r2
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

        ; Before the block's end: in this one, as the ones before it ended
        ; at or before the address.
        lda     r1
        cmp     r2
        lda     r1 + 1
        sbc     r2 + 1
        bcc     @found
        lda     r2
        sta     r0
        lda     r2 + 1
        sta     r0 + 1
        bne     @block                  ; always: not in page zero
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
        bcs     @done
@block:
        jsr     coalesce
        bne     @next

        ldy     #H_SIZE
        lda     (r0),y
        sec
        sbc     #HEADER
        tax
        iny
        lda     (r0),y
        sbc     #0
        bcc     @next                   ; smaller than a header
        cpx     largest
        tay
        sbc     largest + 1
        bcc     @next
        sty     largest + 1
        stx     largest
@next:
        jsr     next_block
        bcc     @block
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
        jsr     kind_r0
        beq     @free
        cmp     #BK_HANDLE
        bne     @stays
        txa
        and     #BF_LOCKED | BF_STAYS
        bne     @stays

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
        bne     close_gap
        rts

; ------------------------------------------------------------------------
; Makes the gap from r3 up to r0 (a block, or the heap's end) one free
; block.
; ------------------------------------------------------------------------
close_gap:
        lda     #0
        sta     have_gap
        ldy     #H_SIZE
        lda     r0
        sec
        sbc     r3
        sta     (r3),y
        iny
        lda     r0+1
        sbc     r3+1
        sta     (r3),y
        jsr     swap_r0_r3
        jsr     free_block
        jmp     swap_r0_r3

; ------------------------------------------------------------------------
; Moves the block r0 down to the gap at r3, changes its master pointer,
; and moves r0 and r3 on past it.
; ------------------------------------------------------------------------
move_to_gap:
        jsr     size_of_r0

        ; The copy may run over its old place.
        ldx     #1
@from:
        lda     r0,x
        sta     r2,x
        lda     r3,x
        sta     r1,x
        dex
        bpl     @from
        jsr     copy_down

        ; Its master pointer at its new place, r0 (the old one in r3).
        jsr     swap_r0_r3
        jsr     master_of_r0
        jsr     data_of_r0
        ldy     #MP_ADDRESS
        sta     (r1),y
        iny
        txa
        sta     (r1),y

        ; The gap now starts after it; the old place's header may be
        ; overwritten, so the block after that is reached by its size.
        jsr     next_block
        lda     r3
        clc
        adc     block_size
        sta     r3
        lda     r3+1
        adc     block_size + 1
        sta     r3+1
        jmp     swap_r0_r3

; ------------------------------------------------------------------------
; Copies block_size bytes from r2 down to r1 (r1 below r2, or apart),
; first to last. Changes r1 and r2; keeps C.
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
; Allocates a fixed block of want bytes for owner, aligned as A says
; (allocate_aligned) or not (allocate_fixed).
;
; @param A  allocate_aligned's align
; @return C  set when there is no room; else r0 is the block
; ------------------------------------------------------------------------
allocate_fixed:
        lda     #0
allocate_aligned:
        sta     align
        lda     #BK_FIXED
        sta     kind
        lda     #0
        sta     master
        sta     master + 1
        ; fall through

; ------------------------------------------------------------------------
; Finds room for a block of want bytes, of kind, owner, align and master:
; compacting, then purging, when none is free. Takes it.
;
; @return C  set when there is no room; else r0 is the block
; ------------------------------------------------------------------------
allocate:
        lda     #BF_SWAP | BF_PURGEABLE ; out or thrown away, as they may
        sta     may_go
        jsr     find_fit
        bcc     take
@squeeze:
        jsr     mem_compact
        jsr     find_fit
        bcc     take
        jsr     purge_one
        bcc     @squeeze
        rts

; ------------------------------------------------------------------------
; Takes want bytes of the free block r0, the rest a free block if it can
; hold a header, and writes the header.
;
; @return C  clear
; ------------------------------------------------------------------------
take:
        ldy     #H_SIZE
        lda     (r0),y
        sec
        sbc     want
        tax
        iny
        lda     (r0),y
        sbc     want + 1
        bne     @cut
        cpx     #HEADER
        bcc     @header                 ; too little: it stays in the block
@cut:
        ldx     #want - want
        jsr     split
        jsr     swap_r0_r3

@header:
        ldy     #H_MASTER + 1
        ldx     #master + 1 - kind
@field:
        lda     kind,x
        sta     (r0),y
        dey
        dex
        bpl     @field
        clc
        rts

; ------------------------------------------------------------------------
; Finds the first free block that fits want (and align), joining free
; blocks on the way.
;
; @return C  set when none fits; else r0 is it, cut at the front to start
;            the data on a page when align is set
; ------------------------------------------------------------------------
find_fit:
        lda     fixed_high              ; a plain fixed block once the start
        beq     @first                  ; is over: from the top
        lda     align
        bne     @first
        lda     kind
        cmp     #BK_FIXED
        beq     find_high
@first:
        jsr     first_block
        bcs     @done
@block:
        jsr     coalesce
        bne     @next
        jsr     fits
        bcc     @done
@next:
        jsr     next_block
        bcc     @block
@done:
        rts

; ------------------------------------------------------------------------
; Finds the last free block that holds want bytes, joining free blocks on
; the way, and cuts its top want bytes off: the room before them stays a
; free block when it can hold a header, else it goes with them.
;
; @return C  set when none fits; else r0 is the part to take
; ------------------------------------------------------------------------
find_high:
        lda     #0
        sta     last + 1                ; none yet
        jsr     first_block
        bcs     @chosen
@block:
        jsr     coalesce
        bne     @next
        jsr     size_of_r0
        jsr     holds_want
        bcs     @next
        lda     r0
        sta     last
        lda     r0+1
        sta     last + 1
@next:
        jsr     next_block
        bcc     @block

@chosen:
        lda     last + 1
        bne     @found
        sec                             ; none fits
        rts
@found:
        sta     r0+1
        lda     last
        sta     r0
        jsr     size_of_r0
        lda     block_size              ; the room before the top want bytes
        sec
        sbc     want
        sta     lead
        lda     block_size + 1
        sbc     want + 1
        sta     lead + 1
        bne     @cut
        lda     lead
        cmp     #HEADER
        bcc     @done                   ; too little alone: take keeps it
@cut:
        ldx     #lead - want
        jsr     split
@done:
        clc
        rts

; ------------------------------------------------------------------------
; Tells whether the free block r0 holds want bytes: with align, from the
; first page start leaving no room or a header's at least before it; with
; AT_TARGET, from target on. The room before is cut off as a free block.
;
; @return C  clear when it fits, r0 then the part that does
; ------------------------------------------------------------------------
fits:
        lda     #0
        sta     lead
        sta     lead + 1
        lda     align
        beq     lead_fits
        bmi     holds_target

        ; The room to the next page start for the data: -(r0 + HEADER).
        lda     #<-HEADER
        sec
        sbc     r0
        sta     lead
        beq     lead_fits
        cmp     #HEADER
        bcs     lead_fits
        inc     lead + 1                ; too small for a free block: a page on
        bne     lead_fits               ; (always)

; ------------------------------------------------------------------------
; Tells whether the free block r0 holds want bytes from target on, with
; no room or a header's at least before it; if so, cuts that off.
;
; @return C  clear when it does, r0 then the block at target
; ------------------------------------------------------------------------
holds_target:
        lda     target
        sec
        sbc     r0
        sta     lead
        lda     target + 1
        sbc     r0 + 1
        sta     lead + 1
        bcc     no_fit                  ; the block starts past target
        bne     lead_fits
        lda     lead
        beq     lead_fits
        cmp     #HEADER
        bcc     no_fit
        ; fall through

; ------------------------------------------------------------------------
; Tells whether the free block r0 holds lead + want bytes; if so, cuts
; the lead off as a free block of its own, r0 then the rest.
;
; @return C  clear when it does, r0 then the part after the lead
; ------------------------------------------------------------------------
lead_fits:
        lda     lead
        clc
        adc     want
        sta     r1
        lda     lead + 1
        adc     want + 1
        sta     r1+1
        bcs     no_fit
        ldy     #H_SIZE
        lda     (r0),y
        cmp     r1
        iny
        lda     (r0),y
        sbc     r1+1
        bcc     no_fit
        lda     lead
        ora     lead + 1
        beq     @done
        ldx     #lead - want
        jsr     split
@done:
        clc
        rts
no_fit:
        sec
        rts

; ------------------------------------------------------------------------
; Cuts the block r0 in two: the first part as long as the variable X
; bytes on from want (want or lead), the rest a free block.
;
; @return r0  the rest (r3 the first part)
; ------------------------------------------------------------------------
split:
        lda     r0
        clc
        adc     want,x
        sta     r3
        lda     r0+1
        adc     want + 1,x
        sta     r3+1
        ldy     #H_SIZE
        lda     (r0),y
        sec
        sbc     want,x
        sta     (r3),y
        lda     want,x
        sta     (r0),y
        iny
        lda     (r0),y
        sbc     want + 1,x
        sta     (r3),y
        lda     want + 1,x
        sta     (r0),y
        jsr     swap_r0_r3
        jmp     free_block

; ------------------------------------------------------------------------
; Makes room: of the unlocked handles' blocks that may go (may_go), the
; one locked longest ago goes, out to expansion memory when swappable,
; else thrown away.
;
; @return C  set when there is none
; ------------------------------------------------------------------------
purge_one:
        lda     #0
        sta     best + 1                ; none yet
        jsr     first_block
        bcs     @chosen
@block:
        jsr     kind_r0
        txa
        and     #BK_KIND | BF_LOCKED
        cmp     #BK_HANDLE
        bne     @next
        txa
        and     may_go
        beq     @next

        ; Its age: the locks since its last one.
        jsr     master_of_r0
        ldy     #MP_USED
        lda     clock
        sec
        sbc     (r1),y
        ldx     best + 1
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
@next:
        jsr     next_block
        bcc     @block

@chosen:
        lda     best + 1
        beq     @none
        sta     r0+1
        lda     best
        sta     r0
        ldy     #H_FLAGS
        lda     (r0),y
        and     may_go
        and     #BF_SWAP
        bne     @out
        clc
        jmp     purge_block             ; keeps C
@none:
        sec
        rts

        ; Swappable: out to a place, kept in its master pointer.
@out:
        jsr     send_out
        bcc     @done
        lda     #BF_PURGEABLE           ; no room out there: it stays, and
        sta     may_go                  ; only purgeable ones go now
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Points r1 at the master pointer of the handle's block r0.
; ------------------------------------------------------------------------
master_of_r0:
        ldy     #H_MASTER
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Finds a master pointer not in use and gives it to mp_owner, adding a
; group of them when all are used.
;
; @return C  set when there is no room for a group; else r1 is it
; ------------------------------------------------------------------------
new_master:
        jsr     first_group
        beq     @grow
@group:
        jsr     free_master_in_group
        bcc     @done
        jsr     next_group
        bne     @group
@grow:
        jsr     new_group
        bcc     new_master
@done:
        rts

; ------------------------------------------------------------------------
; Points r2 at the first group of master pointers (first_group), or at
; the one after the group r2 (next_group).
;
; @return Z  set when there is none
; ------------------------------------------------------------------------
first_group:
        lda     #<groups
        sta     r2
        lda     #>groups
        sta     r2+1
        ; fall through: groups is read as a group's GROUP_NEXT
next_group:
        ldy     #GROUP_NEXT
        lda     (r2),y
        tax
        iny
        lda     (r2),y
        stx     r2
        sta     r2+1
        rts

; ------------------------------------------------------------------------
; Finds a free master pointer in the group r2 and gives it to mp_owner.
;
; @return C  set when there is none; else r1 is it
; ------------------------------------------------------------------------
free_master_in_group:
        ldy     #GROUP_ENTRIES + MP_OWNER
        ldx     #MP_PER_GROUP
@entry:
        lda     (r2),y
        beq     @found
        iny                             ; MP_SIZE on
        iny
        iny
        iny
        dex
        bne     @entry
        sec
        rts

@found:
        ; It is at r2 + Y - MP_OWNER.
        .assert MP_OWNER = 2, error, "two deys"
        dey
        dey
        tya
        clc
        adc     r2
        sta     r1
        lda     r2+1
        adc     #0
        sta     r1+1
        ldy     #MP_OWNER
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
; Adds a group of free master pointers, a system block first in the list.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
new_group:
        lda     #<(MP_GROUP_SIZE + HEADER)
        sta     want
        lda     #>(MP_GROUP_SIZE + HEADER)
        sta     want + 1
        lda     #OWNER_SYSTEM
        sta     owner
        lda     fixed_high              ; low, as it never moves: first fit
        pha
        lda     #0
        sta     fixed_high
        jsr     allocate_fixed
        pla
        sta     fixed_high              ; keeps C
        bcs     @done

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
; Sets want to a size with the header, align to 0, and handle_is_r1.
;
; @param A  the size, low byte (X high byte)
; ------------------------------------------------------------------------
want_handle:
        jsr     set_want
        lda     #0
        sta     align
        beq     handle_is_r1            ; always

; ------------------------------------------------------------------------
; Points r1, handle and master at a handle.
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
r1_from_handle:
        sta     r1
        stx     r1+1
        ; fall through

; ------------------------------------------------------------------------
; Sets handle and master to the handle r1.
; ------------------------------------------------------------------------
handle_is_r1:
        lda     r1
        sta     handle
        sta     master
        lda     r1+1
        sta     handle + 1
        sta     master + 1
        rts

; ------------------------------------------------------------------------
; Keeps a caller's size (as a whole block in want) and owner.
;
; @param A  the size, low byte (X high byte)
; @param Y  the owner
; ------------------------------------------------------------------------
take_request:
        sty     req_owner
        sty     owner
        ; fall through

; ------------------------------------------------------------------------
; Sets want to a size with the header.
;
; @param A  the size, low byte (X high byte)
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
; Lets a handle's block be thrown away when room is needed (HPurge).
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
mem_purgeable:
        jsr     r1_from_handle
        lda     #BF_PURGEABLE
        ; fall through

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
; Unlocks a handle's block (HUnlock).
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
mem_unlock:
        ldy     #BF_LOCKED
        bne     clear_of                ; always

; ------------------------------------------------------------------------
; Keeps a handle's block from being thrown away (HNoPurge).
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
mem_unpurgeable:
        ldy     #BF_PURGEABLE
        ; fall through

; ------------------------------------------------------------------------
; Clears a flag of the block of a handle, if it has one.
;
; @param A  the handle, low byte (X high byte)
; @param Y  the flag
; ------------------------------------------------------------------------
clear_of:
        jsr     r1_from_handle
        tya
        ; fall through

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
        cmp     #MP_OUT + 1
        bcc     @none                   ; purged, or out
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
; Points r0 at the block whose data is at A and X.
;
; @param A  the data, low byte (X high byte)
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
; Gives a fixed block back (DisposePtr).
;
; @param A  its data, low byte (X high byte)
; ------------------------------------------------------------------------
mem_dispose_block:
        jsr     r0_from_data
        jmp     free_block

; ------------------------------------------------------------------------
; Gives a handle back, its block and its master pointer (DisposeHandle).
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
mem_dispose_handle:
        jsr     r1_from_handle
        ldy     #MP_OWNER
        lda     #OWNER_NONE
        sta     (r1),y
        ; fall through

; ------------------------------------------------------------------------
; Gives back the block of the handle r1, if any; its master pointer
; stays, at 0.
; ------------------------------------------------------------------------
free_handle_block:
        jsr     give_place
        jsr     r0_of_handle
        bcc     forget
        lda     #0                      ; out: no longer
        ldy     #MP_ADDRESS + 1
        sta     (r1),y
        rts

; ------------------------------------------------------------------------
; Gives the place of the handle r1 back, if its block is out. Keeps r1.
; ------------------------------------------------------------------------
give_place:
        jsr     is_out
        bne     @done
        jsr     place_of
        ldy     #XM_DROP
        jmp     xm_call
@done:
        rts

; ------------------------------------------------------------------------
; Throws away the handle's block r0: its master pointer becomes 0.
; ------------------------------------------------------------------------
purge_block:
        jsr     master_of_r0
forget:
        lda     #0
        ldy     #MP_ADDRESS
        sta     (r1),y
        iny
        sta     (r1),y
        ; fall through

; ------------------------------------------------------------------------
; Marks the block r0 free, of no one. Keeps C.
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
; Joins the free blocks after the block r0 to it, when it is free.
;
; @return Z  set when it is free
; ------------------------------------------------------------------------
coalesce:
        jsr     kind_r0
        bne     @done
@join:
        jsr     end_of_r0
        stx     r1
        sta     r1+1
        cpx     heap_end
        sbc     heap_end + 1
        bcs     @free
        ldy     #H_FLAGS
        lda     (r1),y
        and     #BK_KIND
        bne     @free

        ldy     #H_SIZE
        lda     (r0),y
        clc
        adc     (r1),y
        sta     (r0),y
        iny
        lda     (r0),y
        adc     (r1),y
        sta     (r0),y
        bcc     @join                   ; always: the heap is below 64 KiB
@free:
        lda     #0
@done:
        rts

; ------------------------------------------------------------------------
; Gives where the block r0 ends, by its size.
;
; @return X  the address after it, low byte (A high byte); C set when it
;            is past 64 KiB
; ------------------------------------------------------------------------
end_of_r0:
        ldy     #H_SIZE
        lda     (r0),y
        clc
        adc     r0
        tax
        iny
        lda     (r0),y
        adc     r0+1
        rts

; ------------------------------------------------------------------------
; Reads the kind of the block r0.
;
; @return A  its kind (BK_), Z set when free; X its H_FLAGS
; ------------------------------------------------------------------------
kind_r0:
        ldy     #H_FLAGS
        lda     (r0),y
        tax
        and     #BK_KIND
        rts

; ------------------------------------------------------------------------
; Points r0 at the first block (first_block) or at the block after it
; (next_block).
;
; @return C  set when that is the heap's end
; ------------------------------------------------------------------------
first_block:
        lda     heap_start
        sta     r0
        lda     heap_start + 1
        sta     r0+1
        bne     at_end                  ; always: the heap is not in page zero
next_block:
        jsr     end_of_r0
        sta     r0+1
        stx     r0
        ; fall through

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
