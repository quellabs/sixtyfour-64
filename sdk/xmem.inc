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

XM_VERSION      = 2             ; the order of the entries below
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

; The kernel allocator's (memory.inc): r1 a swappable handle's master
; pointer, r0 its block (its header). The driver keeps each handle's
; place, with its owner's; when that owner's memory goes (XM_ENDED) its
; places go too. Each keeps r0 and r1.
XM_PLACE        = 8             ; r0, r1: the old place given back, one as
                                ; large as the block taken; C no room
XM_UNPLACE      = 9             ; r1: its place given back, if any
XM_OUT          = 10            ; r0, r1: the block copied to its place, as
                                ; much as that holds; C it has none
XM_LOOK         = 11            ; r1, the block out: A/X the size to take
                                ; for it, Y its flags (H_FLAGS)
XM_IN           = 12            ; r0, r1: the data copied back into r0's
