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
; thrown away. The four entries of the KEXT's used here are called where
; they are needed: until a memory KEXT is taken (mem_xm) each call is of
; no_block, which only fails. A block out keeps its place in its master pointer: its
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
        .export mem_purgeable, mem_unpurgeable, mem_dispose_owner, mem_dispose_owners
        .export owned                   ; io.s's, frame.s's
        .export owner_to_end, owners_to_end, owners_go ; owner.s's, frame.s's
        .export first_owner, last_owner ; kext.s's, library.s's: the owners that end
        .export mem_swappable, mem_unswappable
        .export mem_compact, mem_largest, mem_grow, mem_owner_of, mem_reserve
        .export mem_grow_fixed, mem_grow_down
        .export copy_down               ; mainprog.s's too
        .exportzp block_size
        .export mem_new_data, mem_cut_block, set_want ; the o65 loader's, not in the jump table
        .export brk_at                  ; irq.s's too
        .export address_of_r1           ; the o65 loader's too
        .export word_at_r1, r1_at_r0, set_r1 ; file.s's, library.s's, and for all
        .export set_flag, clear_flag    ; library.s's too
        .export mem_fixed_high          ; the start's end's, not in the jump table
        .export mem_xm                  ; kext.s's: the memory KEXT's entry table

        .importzp r0, r1, r2, r3
        .import kexts_ended

        .ifdef DEBUG                    ; debug.s's: the heap's check
        .exportzp heap_start, heap_end, groups
        .import wrapped_back
        .endif

        .assert XM_LOOK = XM_OUT + 1 && XM_IN = XM_OUT + 2 && XM_DROP = XM_OUT + 3, error, "mem_xm takes the four entries in this order"

; A fixed block that must be at target (mem_reserve), as a handle's that
; stays must start a page.
BK_AT_TARGET    = BK_FIXED | BF_STAYS

; The debug build's (shake): a block moved already, while the others are;
; and what room that is left is filled with.
BF_MOVED        = %00010000
POISON          = $FF

        .assert GROUP_NEXT = 0, error, "first_group reads groups as a group"

        .segment "KERNELZP": zeropage

heap_start: .res 2
heap_end:   .res 2
groups:     .res 2              ; the first group of master pointers, or 0
clock:      .res 1              ; counts locks: the age of a purgeable handle

want:       .res 2              ; allocate's arguments: the whole block,
kind:       .res 1              ; its H_FLAGS, its owner and its master
owner:      .res 1              ; pointer, the handle worked on (in the
master:     .res 2              ; header's order, for take)
        .assert H_OWNER = H_FLAGS + 1 && H_MASTER = H_FLAGS + 2, error, "take writes the header from kind on"

req_owner:  .res 1              ; a caller's owner
lead:       .res 2              ; fits': the room before a page starts
block_size  = r3                ; copy_down's
best:       .res 2              ; the block purge_one or find_high found
                                ; (high byte 0: none yet)
largest     = best              ; mem_largest's
best_age:   .res 1              ; purge_one's
may_go:     .res 1              ; purge_one's: what may go (BF_SWAP off
                                ; once one could not go out)
target:     .res 2              ; mem_reserve's: the block's address
old:        .res 2              ; mem_set_size's: the block it had
flag:       .res 1              ; change_flag's: the flag to set,
flip:       .res 1              ; and to flip back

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
        sta     fixed_high              ; no kind: fixed blocks first fit
        jmp     mem_grow                ; from nothing to r1

; ------------------------------------------------------------------------
; Takes fixed blocks from the heap's top from now on: called when the
; start is over and the heap has all its memory. Until then they are
; taken first fit, so what the start loads lies together at the bottom.
; ------------------------------------------------------------------------
mem_fixed_high:
        lda     #BK_FIXED
        sta     fixed_high
        rts

; ------------------------------------------------------------------------
; Takes the memory KEXT's entry table (kext.s, as it is taken for its
; kind): the calls of XM_OUT, XM_LOOK, XM_IN and XM_DROP go to its
; entries from now on.
;
; @param A  the table, low byte (X high byte)
; @return C  clear
; ------------------------------------------------------------------------
mem_xm:
        clc
        adc     #3 * XM_OUT
        bcc     @out
        inx
@out:
        sta     xm_out + 1
        stx     xm_out + 2
        jsr     @next
        sta     xm_look + 1
        stx     xm_look + 2
        jsr     @next
        sta     xm_in + 1
        stx     xm_in + 2
        jsr     @next
        sta     xm_drop + 1
        stx     xm_drop + 2
        clc
        rts
@next:                                  ; the entry after it
        clc
        adc     #3
        bcc     @same
        inx
@same:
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
        lda     #BK_AT_TARGET
        bne     new_fixed               ; always

; ------------------------------------------------------------------------
; Allocates a fixed block that goes with a handle's: it is given back when
; that is, or is purged. (A program's data and bss, for the o65 loader.)
;
; @param A   its size, low byte (X high byte)
; @param Y   its owner
; @param r1  the handle
; @return A  its data, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
mem_new_data:
        sty     owner
        jsr     want_handle
        lda     #BK_FIXED
        bne     new_kind                ; always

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
        lda     #BK_FIXED
new_fixed:                              ; A its kind, want and owner set
        ldx     #0
        stx     master
        stx     master + 1
new_kind:                               ; and master
        sta     kind
        jsr     allocate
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
        pla
        tax
        pla
        bcs     @done
        jsr     want_handle
        jsr     fill_handle
        lda     master
        ldx     master + 1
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
; Gives the handle r1 (also in master), which has no block, a movable one
; of want bytes.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
refill:
        lda     #BK_HANDLE
        sta     kind
        ; fall through

; ------------------------------------------------------------------------
; Allocates the block of the handle r1 (also in master) from want and
; kind, of its owner, and points the master pointer at it.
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
; Cuts a fixed block down to a smaller size, where it is, the rest a free
; block when it can hold a header. The size is given first, to set_want.
;
; @param A  the block (its data), low byte (X high byte)
; ------------------------------------------------------------------------
mem_cut_block:
        jsr     r0_from_data
        jsr     header_of_r0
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
        jsr     bring_sized             ; r1 its handle, kind its flags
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
xm_out:
        jsr     no_block                ; XM_OUT, written by mem_xm
        bcs     out_done
        ldy     #MP_ADDRESS
        sta     (r1),y
        iny
        .assert MP_OUT = MP_ADDRESS + 1, error, "send_out takes MP_OUT from Y"
        tya
        sta     (r1),y
        ldy     #MP_USED
        txa
        sta     (r1),y
        jmp     free_block              ; keeps C (clear)
out_done:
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
; Locks a handle's block against moving, purging and going out (HLock),
; first bringing it back when it is out; it counts as used now. When
; there is no room for it (what is locked and fixed fills the heap), the
; program that asked is stopped, as on a BRK where it called.
;
; @param A  the handle, low byte (X high byte)
; @return A  its block's address, low byte (X high byte); 0 when purged
; ------------------------------------------------------------------------
mem_lock:
        jsr     r1_from_handle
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
word_at_r1:                             ; file.s's too: the word ending at r1 + Y
        lda     (r1),y
        tax
        dey
        lda     (r1),y
        rts

; ------------------------------------------------------------------------
; A BRK, from the interrupt (irq.s): Y, X, A and the status on the stack,
; then the address. Hands MAIN_BRK where the BRK was, the stack started
; again.
; ------------------------------------------------------------------------
brk_at:
        pla
        pla
        pla
        pla
        ; fall through

        ; Stops the program that called mem_lock the same way, its return
        ; address on the stack: as a BRK's, 2 past where the JSR was.
lock_no_room:
        .ifdef DEBUG
        ; Through the debug build's wrapper (debug.s): the program's own
        ; address is the one after the wrapper's.
        tsx
        lda     $0101,x
        cmp     #<(wrapped_back - 1)
        bne     @own
        lda     $0102,x
        cmp     #>(wrapped_back - 1)
        bne     @own
        pla
        pla
@own:
        .endif
        pla
        sec
        sbc     #2
        tay
        pla
        sbc     #0
        ldx     #$FF
        txs
        tax
        tya
        jmp     MAIN_BRK

; ------------------------------------------------------------------------
; Brings the block of the handle r1 (also in master) back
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
; Brings the block of the handle r1 (also in master), which is out, back
; into a new block of want bytes and kind. r1 is the handle again after it.
;
; @return C  set when there is no room; it stays out
; ------------------------------------------------------------------------
bring_sized:
        jsr     allocate_r1
        lda     master                  ; (these keep C)
        ldx     master + 1
        jsr     set_r1
        bcs     bring_done
        jsr     place_of_r1             ; its data into the block r0, the
xm_in:                                  ; place given back
        jsr     no_block                ; XM_IN, written by mem_xm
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
        jsr     place_of_r1
xm_look:
        jsr     no_block                ; XM_LOOK, written by mem_xm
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
; Gives the place of the handle r1's block, which is out, as the memory
; KEXT's entries take it.
;
; @return A  the place, low byte (X high byte)
; ------------------------------------------------------------------------
place_of_r1:
        ldy     #MP_USED
        lda     (r1),y
        tax
        ldy     #MP_ADDRESS
        lda     (r1),y
        rts

; ------------------------------------------------------------------------
; Gives back every block and handle of an owner (jump table), as when an
; application quits; mem_dispose_owners those of the owners from one to
; another ($FF: from it on, when another main program takes over). Not for
; OWNER_SYSTEM, whose blocks hold the master pointers.
;
; @param Y  the owner; mem_dispose_owners: the first, A the last
; ------------------------------------------------------------------------
mem_dispose_owner:
        tya
mem_dispose_owners:
        jsr     owners_to_end
owners_go:                              ; owner_end's: they are noted already
        jsr     kexts_ended             ; what KEXTs hold for them too

        ; Their handles, purged ones and those out too.
        jsr     first_group
        beq     @blocks
@group:
        ldy     #GROUP_ENTRIES + MP_OWNER
@entry:
        lda     (r2),y
        jsr     owner_wanted
        bcs     @next
        tya
        pha
        jsr     entry_to_r1
        jsr     drop_master             ; keeps r2
        pla
        tay
@next:
        .assert MP_SIZE = 4, error, "four inys"
        iny
        iny
        iny
        iny
        cpy     #MP_GROUP_SIZE + MP_OWNER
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
; Notes the owners that end, for owner_wanted: one (owner_to_end), or from
; one to another. They stay noted until the next are: owner_end notes them
; once, and all that takes back what they have asks owned or owner_wanted,
; whatever an extension told of the end does meanwhile.
;
; @param Y  the owner, or the first; owners_to_end: A the last ($FF: every
;           one from the first on)
; ------------------------------------------------------------------------
owner_to_end:
        tya
owners_to_end:
        sty     first_owner
        sta     last_owner
        rts

; ------------------------------------------------------------------------
; Tells whether an address is in the memory of an owner that ends. For
; what is taken back before the memory itself: hooks, requests. Keeps r2
; and r3.
;
; @param A  the address, low byte (X high byte)
; @return C  clear when it is
; ------------------------------------------------------------------------
owned:
        jsr     mem_owner_of
        bcs     owner_done
        ; fall through

; ------------------------------------------------------------------------
; Tells whether an owner is one of those that end: first_owner to
; last_owner, written here by owners_to_end.
;
; @param A  the owner
; @return C  clear when it is (A changed)
; ------------------------------------------------------------------------
owner_wanted:
first_owner = * + 1
        cmp     #0                      ; the first, written elsewhere
        bcc     not_found
        clc                             ; A - the last - 1: borrows when
last_owner  = * + 1
        sbc     #0                      ; at most the last, written elsewhere
owner_done:
        rts

; ------------------------------------------------------------------------
; Finds whose block an address is in. The heap may be broken when this is
; asked: a block of size 0 or running past 64 KiB ends the walk, and no
; block has what is past where the heap ever ends (the kernel). Keeps r2
; and r3.
;
; @param A  the address, low byte (X high byte)
; @return A  the block's owner; C set when the address is in no block
; ------------------------------------------------------------------------
mem_owner_of:
        jsr     set_r1
        .assert <HEAP_END = 0, error, "mem_owner_of compares HEAP_END's high byte"
        cpx     #>HEAP_END
        bcs     not_found               ; past the heap
        cmp     heap_start
        txa
        sbc     heap_start + 1
        bcc     not_found               ; below the heap
        jsr     first_block
@block:
        ldy     #H_SIZE + 1
        lda     (r0),y
        dey
        ora     (r0),y
        beq     not_found               ; size 0
        jsr     end_of_r0
        bcs     not_found
        tay                             ; the block's end in X and Y

        ; Before the block's end: in this one, as the ones before it ended
        ; at or before the address.
        txa
        sbc     r1                      ; C clear: end - address - 1
        tya
        sbc     r1 + 1
        bcs     found
        jsr     next_block
        bcc     @block
not_found:                              ; owner_wanted's too: past the last one
        sec
        rts
found:
        ldy     #H_OWNER
        lda     (r0),y
        clc
        rts

; ------------------------------------------------------------------------
; The largest block that could be allocated now, without compacting.
;
; @return A  its size, low byte (X high byte)
; ------------------------------------------------------------------------
mem_largest:
        lda     #0
        tax
        jsr     set_want                ; a header alone
        jsr     first_none
@block:
        jsr     coalesce
        bne     @next

        jsr     rest_of_r0              ; what it holds beside its header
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
; Allocates a block for the handle r1, as allocate, of its owner.
; ------------------------------------------------------------------------
allocate_r1:
        ldy     #MP_OWNER
        lda     (r1),y
        sta     owner
        ; fall through

; ------------------------------------------------------------------------
; Finds room for a block of want bytes, of kind, owner and master:
; compacting, then purging, when none is free. Takes it.
;
; @return C  set when there is no room; else r0 is the block
; ------------------------------------------------------------------------
allocate:
        .ifdef DEBUG
        jsr     shake
        .endif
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
; Finds the first free block that fits want (and kind), joining free
; blocks on the way.
;
; @return C  set when none fits; else r0 is it, cut at the front to start
;            the data on a page, or at target, when kind says so
; ------------------------------------------------------------------------
find_fit:
        lda     kind
@high:
        cmp     #BK_FREE                ; fixed_high, written elsewhere: a plain
        beq     find_high               ; fixed block once the start is over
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

fixed_high = @high + 1                  ; the kind taken from the top: BK_FIXED
                                        ; once the start is over (mem_fixed_high),
                                        ; none (BK_FREE) before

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
        jsr     best_is_r0
@next:
        jsr     next_block
        bcc     @block
        jsr     r0_from_best
        beq     lead_done               ; none fits: C set
        jsr     rest_of_r0              ; the room before the top want bytes
        stx     lead
        sta     lead + 1
        bne     cut_lead
        cpx     #HEADER
        bcs     cut_lead
        bcc     lead_ok                 ; too little alone: take keeps it

; ------------------------------------------------------------------------
; Tells whether the free block r0 holds want bytes: a handle's that stays
; from the first page start leaving no room or a header's at least before
; it; BK_AT_TARGET from target on. The room before is cut off as a free
; block.
;
; @return C  clear when it fits, r0 then the part that does
; ------------------------------------------------------------------------
fits:
        lda     #0
        sta     lead
        sta     lead + 1
        .assert BK_FIXED & 1 = 1 && BK_HANDLE & 1 = 0, error, "fits tells a fixed block by bit 0"
        lda     kind
        lsr                             ; C: a fixed block
        and     #BF_STAYS / 2
        beq     lead_fits
        bcs     holds_target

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
        lda     r3
        sta     r0
        lda     r3+1
        sta     r0+1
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
; @return r3  the rest (r0 stays the first part)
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
        lda     #BK_FREE
        iny                             ; H_FLAGS
        sta     (r3),y
        iny
        sta     (r3),y                  ; H_OWNER
        rts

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
        jsr     best_is_r0
@next:
        jsr     next_block
        bcc     @block
        jsr     r0_from_best
        beq     @done                   ; none: C set
        ldy     #H_FLAGS
        lda     (r0),y
        and     may_go
        and     #BF_SWAP
        bne     @out
        jsr     master_of_r0            ; thrown away
        jmp     forget                  ; C clear after it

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
r1_at_r0:                               ; library.s's too: r1 the word at r0 + Y
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Points r2 at the first group of master pointers (first_group), or at
; the one after the group r2 (next_group).
;
; @return Z  set when there is none
; ------------------------------------------------------------------------
first_group:
        ldx     groups
        lda     groups + 1
        jmp     group_is
next_group:
        ldy     #GROUP_NEXT
        lda     (r2),y
        tax
        iny
        lda     (r2),y
group_is:
        stx     r2
        sta     r2+1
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
        ldy     #GROUP_ENTRIES + MP_OWNER
@entry:
        lda     (r2),y
        beq     @found
        iny                             ; MP_SIZE on
        iny
        iny
        iny
        cpy     #MP_GROUP_SIZE + MP_OWNER
        bne     @entry
        jsr     next_group
        bne     @group
@grow:
        jsr     new_group
        bcc     new_master
        rts

@found:                                 ; its address is 0
        lda     req_owner
        sta     (r2),y
        iny                             ; MP_USED
        lda     clock
        sta     (r2),y
        dey
        ; fall through

; ------------------------------------------------------------------------
; Points r1 at the master pointer of the group r2 whose MP_OWNER is at
; r2 + Y.
;
; @return C  clear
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
        lda     #BK_GROUP              ; not a plain one, so it stays low
        jsr     new_fixed
        bcs     @done
        jsr     set_r1

        ; Its entries 0, its GROUP_NEXT the first group so far.
        ldy     #MP_GROUP_SIZE - 1
@clear:
        lda     #0
        cpy     #GROUP_NEXT + 2
        bcs     @store
        lda     groups,y
@store:
        sta     (r1),y
        dey
        bpl     @clear
        stx     groups + 1              ; (the loop left X)
        lda     r1
        sta     groups
@done:                                  ; C clear from new_fixed
        rts

; ------------------------------------------------------------------------
; Sets want to a size with the header, and master to the handle r1.
;
; @param A  the size, low byte (X high byte)
; ------------------------------------------------------------------------
want_handle:
        jsr     set_want
        ; fall through

; ------------------------------------------------------------------------
; Sets master to the handle r1.
; ------------------------------------------------------------------------
handle_is_r1:
        lda     r1
        ldx     r1+1
        ; fall through

; ------------------------------------------------------------------------
; Points r1 and master at a handle. Keeps A, X and Y. Whoever is not in
; the allocator calls it set_r1, for r1 alone: master is of no one's then.
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
set_r1:
r1_from_handle:
        sta     r1
        stx     r1+1
        sta     master
        stx     master + 1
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
        bne     set_flag                ; always
done_swap:
        rts

; ------------------------------------------------------------------------
; Takes the mark back (mem_swappable): the block back first if out. It
; stays out when there is no room for it.
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
mem_unswappable:
        jsr     r1_from_handle
        jsr     bring_in
        bcs     done_swap
        lda     #BF_SWAP
        bne     clear_flag              ; always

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
        .byte   $2C                     ; bit abs: skips the ldy
        ; fall through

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
        sta     flag
        sty     flip
        jsr     r0_of_handle
        bcs     @done
        ldy     #H_FLAGS
        lda     flag                    ; set, then flipped back to clear it
        ora     (r0),y
        eor     flip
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
        bcc     free_block              ; always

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
; out, and a data block that goes with it; its master pointer stays, at
; 0. Keeps r1 and r2.
; ------------------------------------------------------------------------
free_handle_block:
        jsr     is_out
        bne     forget
        jsr     place_of_r1
xm_drop:
        jsr     no_block                ; XM_DROP, written by mem_xm
        ; fall through

; ------------------------------------------------------------------------
; Makes the master pointer r1 0, and frees the blocks that have it in
; their headers: the handle's own, if there, and one mem_new_data gave.
; (A free block's may still name it: freed again.) Keeps r1 and r2.
;
; @return C  clear
; ------------------------------------------------------------------------
forget:
        .assert MP_ADDRESS = 0, error, "forget takes MP_ADDRESS from A"
        lda     #0
        tay
        sta     (r1),y
        iny
        sta     (r1),y
        jsr     first_block
@block:
        ldy     #H_MASTER
        lda     (r0),y
        cmp     r1
        bne     @next
        iny
        lda     (r0),y
        cmp     r1+1
        bne     @next
        jsr     free_block
@next:
        jsr     next_block
        bcc     @block
        clc
        rts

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
        jsr     past_end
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
first_none:                             ; best (largest) 0 first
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
past_end:                               ; C set when X (A the high byte) is
        cpx     heap_end                ; at the heap's end or past it
        sbc     heap_end + 1
        rts

; ------------------------------------------------------------------------
; Keeps the block r0 in best (best_is_r0), or gives it back
; (r0_from_best). Both keep C.
;
; @return Z  set by r0_from_best when there is none (best 0)
; ------------------------------------------------------------------------
best_is_r0:
        lda     r0
        sta     best
        lda     r0+1
        sta     best + 1
        rts
r0_from_best:
        lda     best
        sta     r0
        lda     best + 1
        sta     r0+1
        rts

        .ifdef DEBUG
; ------------------------------------------------------------------------
; The debug build's (docs/plan.md, "A build that shows mistakes"), before
; every allocation: all that may go goes, and every handle's block that
; may move is moved to other room, so that an address kept across a call
; that allocates is wrong at once. The room a block leaves is filled with
; POISON. A block with no room to go to stays where it is.
;
; A block moved is marked (BF_MOVED) until all are, as it may lie ahead.
; Keeps want, kind, owner and master.
; ------------------------------------------------------------------------
shake:
        ldx     #master + 1 - want
@keep:
        lda     want,x
        pha
        dex
        bpl     @keep

        lda     #BF_SWAP | BF_PURGEABLE
        sta     may_go
@purge:
        jsr     purge_one
        bcs     @move
        jsr     r0_from_best            ; the one that went, unless it had
        jsr     poison                  ; no place out there
        jmp     @purge

@move:
        jsr     first_block
@block:
        ldy     #H_FLAGS
        lda     (r0),y
        and     #BK_KIND | BF_LOCKED | BF_STAYS | BF_MOVED
        cmp     #BK_HANDLE
        bne     @next
        lda     r0                      ; kept: all that follows changes r0
        sta     shake_at
        lda     r0+1
        sta     shake_at + 1
        jsr     header_of_r0            ; a block as this one, marked
        lda     kind
        ora     #BF_MOVED
        sta     kind
        ldy     #H_SIZE
        lda     (r0),y
        sta     want
        iny
        lda     (r0),y
        sta     want + 1
        jsr     find_fit
        bcs     @stays
        jsr     take
        jsr     point_master
        lda     shake_at
        sta     r1
        lda     shake_at + 1
        sta     r1+1
        jsr     copy_data
        jsr     @there
        jsr     free_block
        jsr     poison
@stays:
        jsr     @there
@next:
        jsr     next_block
        bcc     @block

        jsr     first_block
@unmark:
        ldy     #H_FLAGS
        lda     (r0),y
        and     #<~BF_MOVED
        sta     (r0),y
        jsr     next_block
        bcc     @unmark

        ldx     #0
@back:
        pla
        sta     want,x
        inx
        cpx     #master + 2 - want
        bne     @back
        rts

@there:                                 ; r0 the block looked at again
        lda     shake_at
        sta     r0
        lda     shake_at + 1
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; Fills the data of the block r0 with POISON, when the block is free.
; Keeps r0; changes r1 and r3.
; ------------------------------------------------------------------------
poison:
        ldy     #H_FLAGS
        lda     (r0),y
        and     #BK_KIND
        bne     @done
        ldy     #H_SIZE
        lda     (r0),y
        sta     r3
        iny
        lda     (r0),y
        tax                             ; whole pages
        lda     r0
        sta     r1
        lda     r0+1
        sta     r1+1
        ldy     #HEADER
        lda     #POISON
        cpx     #0
        beq     @tail
@fill:
        sta     (r1),y
        iny
        bne     @fill
        inc     r1+1
        dex
        bne     @fill
@tail:
        cpy     r3
        beq     @done
        sta     (r1),y
        iny
        bne     @tail                   ; always
@done:
        rts

        .segment "BSS"

shake_at:   .res 2              ; shake's: the block looked at

        .segment "HICODE"
        .endif
