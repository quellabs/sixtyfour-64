; Expansion memory (docs/plan.md, "The REU itself"): the entries of a
; KIND_MEMORY driver (tag.inc, "Drivers"), such as REU's (ext/reu.s).
; A program asks for it with driver_find (A = KIND_MEMORY), refuses one
; whose version (Y) is below XM_VERSION, and calls its entries through
; JMPs of its own (LIB_ENTRY). Without one there is no expansion memory.
;
; It comes in units of XM_UNIT bytes, each with an owner; a block is
; given back when its owner's memory goes, as the heap's blocks are. A
; handle is the number of the block's first unit. Copying is not checked
; against the block's size.
;
; From version 2 it also lends pages of XM_PAGE bytes, the system's (the
; kernel's allocator keeps handles' blocks there: docs/plan.md, step B),
; packed into units: a place is its first page's number, 0 never one. A
; handle of 0 copies from the REU's own addresses: r2 and r3's low byte
; the address itself, a page's number times XM_PAGE.

XM_VERSION      = 3             ; the order of the entries below
XM_UNIT         = 4096
XM_PAGE         = 256

XM_ENDED        = DRIVER_ENDED  ; the kernel's (tag.inc)
XM_SIZE         = 1             ; A/X the free units, r0 all of them
XM_ALLOC        = 2             ; A/X units, Y owner: A/X a handle; C no room
XM_FREE         = 3             ; A/X a handle
XM_STASH        = 4             ; r0 a C64 address, r1 a handle, r2 and r3's
                                ; low byte the offset in it (24 bits), A/X
                                ; how many bytes: from the C64 to the block
XM_FETCH        = 5             ; the same, from the block to the C64
XM_TAKE         = 6             ; A pages (1 to 255): A/X a place; C no room
XM_GIVE         = 7             ; A/X a place, Y its pages

; The kernel allocator's (memory.inc), for a swappable handle's block
; (r0, its header) going out to a place and back; the kernel keeps the
; place in the handle's master pointer, and gives it back when the
; handle goes. Each keeps r0 to r3.
XM_OUT          = 8             ; r0: a place taken, the block copied there,
                                ; header and all: A/X the place; C no room
XM_LOOK         = 9             ; A/X a place: A/X the block's size, Y its
                                ; flags (H_FLAGS)
XM_IN           = 10            ; A/X a place, r0 a block as large: the data
                                ; copied into it, the place given back
XM_DROP         = 11            ; A/X a place given back
