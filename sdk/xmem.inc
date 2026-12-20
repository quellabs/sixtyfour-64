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

XM_VERSION      = 1             ; the order of the entries below
XM_UNIT         = 4096

XM_ENDED        = DRIVER_ENDED  ; the kernel's (tag.inc)
XM_SIZE         = 1             ; A/X the free units
XM_ALLOC        = 2             ; A/X units, Y owner: A/X a handle; C no room
XM_FREE         = 3             ; A/X a handle
XM_STASH        = 4             ; r0 a C64 address, r1 a handle, r2 and r3's
                                ; low byte the offset in it (24 bits), A/X
                                ; how many bytes: from the C64 to the block
XM_FETCH        = 5             ; the same, from the block to the C64
