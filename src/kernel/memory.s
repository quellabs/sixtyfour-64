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
        .export brk_at                  ; irq.s's too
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
        .assert H_OWNER = H_FLAGS + 1 && H_MASTER = H_FLAGS + 2, error, "take writes the header from kind on"

req_owner:  .res 1              ; a caller's owner and handle
req_last:   .res 1              ; mem_dispose_owner's: the last owner to go
handle:     .res 2
lead:       .res 2              ; fits': the room before a page starts
block_size: .res 2              ; copy_down's
best:       .res 2              ; purge_one's (high byte 0: none yet)
largest     = best              ; mem_largest's
last        = best              ; find_high's: the last free block that fits
best_age:   .res 1
may_go:     .res 1              ; purge_one's: what may go (BF_SWAP off
                                ; once one could not go out)
target:     .res 2              ; mem_reserve's: the block's address
old:        .res 2              ; mem_set_size's: the block it had
entry:      .res 1              ; xm_call's: the entry, A and X
xm_a:       .res 1              ; (change_flag's too)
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
        sbc     #0                      ; C set: not in page zero
        sta     target + 1
        tya
        beq     data_done               ; no pages: C set
        sta     want + 1
        lda     #HEADER
        sta     want
        lda     #OWNER_MAIN
        sta     owner
        lda     #AT_TARGET
        bne     new_fixed               ; always

; ------------------------------------------------------------------------
; Allocates a fixed block (NewPtr).
;
; @param A  its size, low byte (X high byte)
; @param Y  its owner
; @return A  its data, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
mem_new_block:
        sty     owner
        jsr     set_want
        lda     #0
new_fixed:
        ldx     #BK_FIXED
        jsr     allocate_aligned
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
        sty     req_owner
        ldy     #BK_HANDLE
        bne     new_handle              ; always

; ------------------------------------------------------------------------
; Allocates a handle for code relocated by pages: its data starts a page,
; and its block is never moved.
;
; @param A  the size, low byte (X high byte)
; @param Y  its owner
; @return A  the handle, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
mem_new_code:
        sty     req_owner
        ldy     #BK_HANDLE | BF_STAYS
        ; fall through

; ------------------------------------------------------------------------
; Allocates a handle: a master pointer, then its block, which starts a
; page when it stays.
;
; @param A  the size, low byte (X high byte)
; @param Y  its kind (req_owner its owner)
; @return A  the handle, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
new_handle:
        ; On the stack across new_master, which may allocate a group.
        pha
        txa
        pha
        tya
        pha
        jsr     new_master
        pla                             ; (pla keeps C)
        sta     kind
        and     #BF_STAYS
        sta     align
        pla
        tax
        pla
        bcs     @done
        jsr     set_want
        jsr     handle_is_r1
        jsr     fill_handle
        lda     handle
        ldx     handle + 1
        bcc     @done
        jsr     mem_dispose_handle      ; no room: the master pointer back
        sec
@done:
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
; movable one of want bytes (align 0).
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
refill:
        lda     #BK_HANDLE
        sta     kind
        ; fall through

; ------------------------------------------------------------------------
; Allocates the block of the handle r1 (also in master) from want, kind
; and align, of its owner, and points the master pointer at it.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
fill_handle:
        jsr     allocate_r1
        bcs     point_done
        ; fall through, C clear

; ------------------------------------------------------------------------
; Points the master pointer of the handle's block r0 at its data.
;
; @return r1  the handle; C clear
; ------------------------------------------------------------------------
point_master:
        jsr     master_of_r0
        jsr     data_of_r0
        ldy     #MP_ADDRESS
        sta     (r1),y
        iny
        txa
        sta     (r1),y
point_done:
        rts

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
        jsr     header_of_r0
        lda     kind
        ora     #BF_DATA
        sta     kind
to_take:
        jmp     take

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
        jsr     want_handle
        jsr     r0_of_handle
        bcs     refill                  ; purged: a new block
        jsr     header_of_r0            ; the new header as the old
        jsr     rest_of_r0
        bcs     to_take                 ; smaller: where it is

        ; With the free blocks after it joined to it? When that is not
        ; enough either, its old size parts them again: their headers
        ; are still there.
        ldy     #H_SIZE + 1
        lda     (r0),y
        pha
        dey
        lda     (r0),y
        pha
        jsr     join
        jsr     rest_of_r0              ; Y H_SIZE + 1
        pla
        tax
        pla
        bcs     to_take
        sta     (r0),y
        dey
        txa
        sta     (r0),y
        ; fall through

; ------------------------------------------------------------------------
; Moves the handle's block r0 to a new one of want bytes, with what it
; holds. It is locked meanwhile, so the allocation neither moves nor
; purges it. When that finds no room and the block is swappable, it goes
; out to its place, and comes back in at its new size: the room it held
; counts then. When even that finds no room it comes back as it was, if
; it can; it stays out when it cannot.
;
; @return C  set when there is no room; the block then stays (or is out)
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
        jsr     point_master
        lda     old
        sta     r1
        lda     old + 1
        sta     r1+1
        jsr     copy_data
        clc

        ; The old block: given back when moved (C clear), else its flags
        ; as they were.
@back:
        ldx     old
        stx     r0
        ldx     old + 1
        stx     r0+1
        lda     kind
        bcs     @kept
        jmp     free_block
@kept:
        ldy     #H_FLAGS
        sta     (r0),y
        and     #BF_SWAP
        beq     @done                   ; C set
        jsr     send_out
        bcs     @done                   ; no memory KEXT, or no place
        jsr     look_out                ; its flags, into kind
        jsr     bring_sized
        bcc     @done
        jsr     bring_in                ; as large as it was, if it can
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Reads the header of the block r0, but its size, into kind, owner and
; master.
; ------------------------------------------------------------------------
header_of_r0:
        ldy     #H_MASTER + 1
        ldx     #master + 1 - kind
@field:
        lda     (r0),y
        sta     kind,x
        dey
        dex
        bpl     @field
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
        ldy     #3 * XM_OUT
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
; Gives what the block r0 holds, header included, over want.
;
; @return A  the rest's high byte (X low byte), Z by it; C set when it
;            holds want; Y H_SIZE + 1
; ------------------------------------------------------------------------
rest_of_r0:
        ldy     #H_SIZE
        lda     (r0),y
        sec
        sbc     want
        tax
        iny
        lda     (r0),y
        sbc     want + 1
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
        bcs     lock_no_room
        inc     clock
        ldy     #MP_USED
        lda     clock
        sta     (r1),y
        lda     #BF_LOCKED
        jsr     set_flag
        ; fall through

; ------------------------------------------------------------------------
; Gives the address in the master pointer r1.
;
; @return A  low byte (X high byte)
; ------------------------------------------------------------------------
address_of_r1:
        ldy     #MP_ADDRESS + 1
        lda     (r1),y
        tax
        dey
        lda     (r1),y
        rts

        ; The main program's BRK handler gets where it was called from
        ; (the JSR's address: the address pushed is its last byte's).
lock_no_room:
        ldx     lock_sp
        dex                             ; its return address is where
        dex                             ; brk_at looks for a BRK's
        dex
        dex
        ; fall through

; ------------------------------------------------------------------------
; Starts the stack again and hands MAIN_BRK an address on it, less 2:
; where the BRK or the JSR was that pushed it (irq.s's too).
;
; @param X  the address's place, less $0105
; ------------------------------------------------------------------------
brk_at:
        lda     $0105,x
        sec
        sbc     #2
        tay
        lda     $0106,x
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
        and     #BF_STAYS
        bne     done_swap
        lda     #BF_SWAP
        jmp     set_flag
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
        clc
        bne     bring_done              ; there, or purged
        jsr     look_out
        bcs     bring_done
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
        lda     #0
        sta     align
        jsr     allocate_r1
        lda     handle
        sta     r1
        lda     handle + 1
        sta     r1+1
        bcs     bring_done
        ldy     #3 * XM_IN              ; its data into the block r0, the
        jsr     xm_place                ; place given back
        ldy     #MP_USED                ; used now, not the place's byte
        lda     clock
        sta     (r1),y
        jmp     point_master            ; C clear
bring_done:
        rts

; ------------------------------------------------------------------------
; Reads the size and flags of the block of the handle r1, which is out.
;
; @return A  its size, low byte (X high byte); kind its flags; C set
;            when there is no memory KEXT
; ------------------------------------------------------------------------
look_out:
        ldy     #3 * XM_LOOK
        jsr     xm_place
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
; Calls an entry of the memory KEXT with the place of the handle r1's
; block, which is out, in A and X.
;
; @param Y  the entry, as xm_call takes it
; @return as xm_call
; ------------------------------------------------------------------------
xm_place:
        sty     entry
        ldy     #MP_USED
        lda     (r1),y
        tax
        ldy     #MP_ADDRESS
        lda     (r1),y
        ldy     entry
        ; fall through

; ------------------------------------------------------------------------
; Calls an entry of the memory KEXT, if there is one; the entry gets A,
; X, r0 to r3 as given.
;
; @param Y  the entry (XM_) times 3: where its JMP is in the table
; @return C  set when there is no memory KEXT; else as the entry returns
; ------------------------------------------------------------------------
xm_call:
        sta     xm_a
        stx     xm_x
        sty     entry
        lda     #KIND_MEMORY
        jsr     kext_find               ; changes no zero page
        bcs     @done
        adc     entry                   ; C clear
        bcc     @entry
        inx
        clc
@entry:
        sta     xm_jmp + 1
        stx     xm_jmp + 2
        lda     xm_a
        ldx     xm_x
        jmp     xm_jmp
@done:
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

        ; Their handles, purged ones and those out too.
        jsr     first_group
        beq     @blocks
@group:
        ldy     #GROUP_ENTRIES + MP_OWNER
        ldx     #MP_PER_GROUP
@entry:
        lda     (r2),y
        jsr     owner_wanted
        bcs     @next
        txa
        pha
        tya
        pha
        jsr     entry_to_r1
        jsr     drop_master             ; keeps r2
        pla
        tay
        pla
        tax
@next:
        .assert MP_SIZE = 4, error, "four inys"
        iny
        iny
        iny
        iny
        dex
        bne     @entry
        jsr     next_group
        bne     @group

        ; Then their fixed blocks. (A free one's owner is OWNER_NONE.)
@blocks:
        jsr     first_block
@block:
        ldy     #H_OWNER
        lda     (r0),y
        jsr     owner_wanted
        bcs     @other
        jsr     free_block
@other:
        jsr     next_block
        bcc     @block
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
        jsr     next_block
        bcc     @block
        rts                             ; past the last one: C set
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
        jsr     first_none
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
; so the free room comes together (CompactMem): a free block and the
; movable one after it change places, until something that stays, or the
; heap's end, follows it.
; ------------------------------------------------------------------------
mem_compact:
        jsr     first_block
@block:
        jsr     coalesce                ; r1 the block after it, when free
        bne     @next
        bcs     @done                   ; at the heap's end
        lda     (r1),y                  ; Y H_FLAGS
        and     #BK_KIND | BF_LOCKED | BF_STAYS
        cmp     #BK_HANDLE
        bne     @next
        ldy     #H_SIZE + 1             ; the free room's size
        lda     (r0),y
        pha
        dey
        lda     (r0),y
        pha
        jsr     copy_block
        jsr     point_master
        jsr     next_block              ; where the free room starts now
        ldy     #H_SIZE
        pla
        sta     (r0),y
        iny
        pla
        sta     (r0),y
        jsr     free_block
        bne     @block                  ; always
@next:
        jsr     next_block
        bcc     @block
@done:
        rts

; ------------------------------------------------------------------------
; Copies the block r1 to r0 (below r1, or apart), header and all
; (copy_block) or its data alone (copy_data). Changes r1 and r2.
; ------------------------------------------------------------------------
copy_data:
        lda     #HEADER
        .byte   $2C                     ; bit abs: skips the lda
copy_block:
        lda     #0
        pha                             ; where it starts
        ldy     #H_SIZE
        lda     (r1),y
        sta     block_size
        iny
        lda     (r1),y
        sta     block_size + 1
        ldx     #1
@from:
        lda     r1,x
        sta     r2,x
        lda     r0,x
        sta     r1,x
        dex
        bpl     @from
        pla
        tay
        .byte   $2C                     ; bit abs: skips the ldy
        ; fall through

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
        cpy     block_size
        beq     @done
        lda     (r2),y
        sta     (r1),y
        iny
        bne     @tail                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Allocates a fixed block of want bytes for owner.
;
; @param A  its align: 0, or AT_TARGET
; @param X  its kind: BK_FIXED, and flags
; @return C  set when there is no room; else r0 is the block
; ------------------------------------------------------------------------
allocate_aligned:
        sta     align
        stx     kind
        lda     #0
        sta     master
        sta     master + 1
        beq     allocate                ; always

; ------------------------------------------------------------------------
; Allocates a block for the handle r1, as allocate, of its owner.
; ------------------------------------------------------------------------
allocate_r1:
        ldy     #MP_OWNER
        lda     (r1),y
        sta     owner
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
        jsr     rest_of_r0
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
        jsr     first_none
@block:
        jsr     coalesce
        bne     @next
        jsr     rest_of_r0
        bcc     @next
        lda     r0
        sta     last
        lda     r0+1
        sta     last + 1
@next:
        jsr     next_block
        bcc     @block
        lda     last + 1
        beq     lead_done               ; none fits: C set
        sta     r0+1
        lda     last
        sta     r0
        jsr     rest_of_r0              ; the room before the top want bytes
        stx     lead
        sta     lead + 1
        bne     cut_lead
        cpx     #HEADER
        bcs     cut_lead
        bcc     lead_ok                 ; too little alone: take keeps it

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
        jsr     rest_of_r0
        bcc     no_fit
        cpx     lead
        sbc     lead + 1
        bcc     no_fit
        lda     lead
        ora     lead + 1
        beq     lead_ok
cut_lead:
        ldx     #lead - want
        jsr     split
lead_ok:
        clc
lead_done:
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
        jsr     first_none
@block:
        ldy     #H_FLAGS
        lda     (r0),y
        tax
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

        lda     best + 1
        beq     @done                   ; none: C set
        sta     r0+1
        lda     best
        sta     r0
        ldy     #H_FLAGS
        lda     (r0),y
        and     may_go
        and     #BF_SWAP
        bne     @out
        jsr     master_of_r0            ; thrown away
        clc
        jmp     forget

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
; Finds a master pointer not in use and gives it to req_owner, adding a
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
; Finds a free master pointer in the group r2 and gives it to req_owner.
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
        jsr     entry_to_r1
        ldy     #MP_OWNER               ; its address is 0
        lda     req_owner
        sta     (r1),y
        iny                             ; MP_USED
        lda     clock
        sta     (r1),y
        clc
        rts

; ------------------------------------------------------------------------
; Points r1 at the master pointer of the group r2 whose MP_OWNER is at
; r2 + Y.
; ------------------------------------------------------------------------
entry_to_r1:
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
        rts

; ------------------------------------------------------------------------
; Adds a group of free master pointers, a system block first in the list.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
new_group:
        lda     #OWNER_SYSTEM
        sta     owner
        lda     #MP_GROUP_SIZE
        ldx     #0
        jsr     set_want
        lda     #0
        ldx     #BK_FIXED | BF_LOCKED   ; not a plain one, so it stays low
        jsr     allocate_aligned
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
@done:                                  ; C clear from data_of_r0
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
        ldy     #0
        beq     change_flag             ; always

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
        tay
        ; fall through

; ------------------------------------------------------------------------
; Changes a flag of the block of the handle r1, if it has one.
;
; @param A  the flag
; @param Y  the flag to clear it, 0 to set it
; ------------------------------------------------------------------------
change_flag:
        sta     xm_a
        sty     xm_x
        jsr     r0_of_handle
        bcs     @done
        ldy     #H_FLAGS
        lda     xm_a                    ; set, then flipped back to clear it
        ora     (r0),y
        eor     xm_x
        sta     (r0),y
@done:
        rts

; ------------------------------------------------------------------------
; Points r0 at the block of the handle r1.
;
; @return C  set when it has none (purged)
; ------------------------------------------------------------------------
r0_of_handle:
        jsr     address_of_r1
        cpx     #MP_OUT + 1
        bcc     no_block                ; purged, or out
        ; fall through

; ------------------------------------------------------------------------
; Points r0 at the block whose data is at A and X.
;
; @param A  the data, low byte (X high byte)
; @return C  clear
; ------------------------------------------------------------------------
r0_from_data:
        sec
        sbc     #HEADER
        sta     r0
        txa
        sbc     #0
        sta     r0+1
        clc
        rts
no_block:
        sec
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
drop_master:                            ; r1 the handle
        ldy     #MP_OWNER
        lda     #OWNER_NONE
        sta     (r1),y
        ; fall through

; ------------------------------------------------------------------------
; Gives back the block of the handle r1, if any, or its place when it is
; out; its master pointer stays, at 0. Keeps r1 and r2.
; ------------------------------------------------------------------------
free_handle_block:
        jsr     is_out
        bne     @in
        ldy     #3 * XM_DROP
        jsr     xm_place
@in:
        jsr     r0_of_handle
        ; fall through

; ------------------------------------------------------------------------
; Makes the master pointer r1 0, and frees its block r0, if it has one.
;
; @param C  set when it has none
; ------------------------------------------------------------------------
forget:
        lda     #0
        ldy     #MP_ADDRESS
        sta     (r1),y
        iny
        sta     (r1),y
        bcs     no_block
        ; fall through

; ------------------------------------------------------------------------
; Marks the block r0 free, of no one. Keeps C.
;
; @return Z  clear
; ------------------------------------------------------------------------
free_block:
        lda     #BK_FREE
        ldy     #H_FLAGS
        sta     (r0),y
        iny
        sta     (r0),y                  ; H_OWNER
        rts

; ------------------------------------------------------------------------
; Joins the free blocks after the block r0 to it, when it is free.
;
; @return Z  set when it is free: then r1 is the block after it, Y
;            H_FLAGS, or C is set at the heap's end
; ------------------------------------------------------------------------
coalesce:
        ldy     #H_FLAGS
        lda     (r0),y
        and     #BK_KIND
        bne     join_done
join:                                   ; also of a block that is not free
        jsr     end_of_r0
        stx     r1
        sta     r1+1
        cpx     heap_end
        sbc     heap_end + 1
        bcs     @last
        ldy     #H_FLAGS
        lda     (r1),y
        and     #BK_KIND
        bne     @last

        ldy     #H_SIZE
        lda     (r0),y
        clc
        adc     (r1),y
        sta     (r0),y
        iny
        lda     (r0),y
        adc     (r1),y
        sta     (r0),y
        bcc     join                   ; always: the heap is below 64 KiB
@last:
        lda     #0
join_done:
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
; Points r0 at the first block (first_block) or at the block after it
; (next_block).
;
; @return C  set by next_block when that is the heap's end
; ------------------------------------------------------------------------
first_none:                             ; best (largest, last) 0 first
        lda     #0
        sta     best
        sta     best + 1
first_block:
        lda     heap_start
        sta     r0
        lda     heap_start + 1
        sta     r0+1
        rts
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
