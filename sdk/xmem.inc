; Expansion memory (docs/plan.md, "The REU itself"): the entries of a
; KIND_MEMORY KEXT (tag.inc, "Entry tables"), such as REU's (ext/reu.s).
; A program asks for it with kext_find (A = KIND_MEMORY), refuses one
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
;
; A program using it directly shares it with the system: the kernel's
; allocator (its swappable handles' blocks), the RAM disk. One table of
; units serves them all, so they never overlap, but none has room kept
; for it. A program:
; - takes units with XM_ALLOC under its own owner and gives them back
;   with XM_FREE; when its memory goes (it quits, or is stopped) the
;   kernel gives back all it still has (XM_ENDED). The system's own
;   units (OWNER_SYSTEM) never go that way.
; - never copies with handle 0: those addresses are the system's (the
;   table, the pages, the RAM disk).
; - checks C after XM_ALLOC: the REU may be full, of swapped blocks too.
; - does not count on XM_SIZE's free units being together: a block is
;   units together, and the system's pages lie among them.
; - keeps what it needs from r0 over XM_SIZE, which returns there.

XM_VERSION      = 4             ; the order of the entries below
XM_UNIT         = 4096
XM_PAGE         = 256

XM_ENDED        = KEXT_ENDED    ; the kernel's (tag.inc)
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

XM_OWNED        = 12            ; Y an owner: A/X the units it has
