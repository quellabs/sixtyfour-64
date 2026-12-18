; The one allocator (docs/plan.md, "Memory", "Step 7a"): every block of
; memory the system, its extensions, applications and widgets use comes
; from one heap, as on the first Macintosh.
;
; A block is a header and its data. A fixed block stays where it is; a
; handle's block may move, when it is not locked, to close gaps, and be
; thrown away when it is purgeable. A handle is the address of its master
; pointer, which holds the block's data address (0 once purged), so it
; stays valid while its block moves or goes.

; A block's header, before its data.
H_SIZE          = 0             ; 2: the whole block, header included
H_FLAGS         = 2             ; 1: its kind, and BF_ bits
H_OWNER         = 3             ; 1: whose it is
H_MASTER        = 4             ; 2: a handle's master pointer, else 0
HEADER          = 6

; Kinds, and flags.
BK_FREE         = 0
BK_FIXED        = 1
BK_HANDLE       = 2
BK_KIND         = %00000011
BF_STAYS        = %00100000     ; never moved (code, relocated by pages)
BF_LOCKED       = %01000000     ; not moved, not purged, while locked
BF_PURGEABLE    = %10000000     ; may be thrown away when room is needed

; A master pointer.
MP_ADDRESS      = 0             ; 2: the data of its block, or 0
MP_OWNER        = 2             ; 1: whose it is; OWNER_NONE when unused
MP_USED         = 3             ; 1: when it was last locked
MP_SIZE         = 4
MP_PER_GROUP    = 16            ; master pointers in a group (a fixed block)
GROUP_NEXT      = 0             ; 2: the next group, or 0
GROUP_ENTRIES   = 2
GROUP_SIZE      = GROUP_ENTRIES + MP_PER_GROUP * MP_SIZE

; The heap of the system (docs/plan.md, "Memory"): from the end of the
; system's first part to the screen.
HEAP_START      = $4E00
HEAP_END        = $C000

; Owners: the system, then extensions, applications, as they come.
OWNER_NONE      = 0
OWNER_SYSTEM    = 1
