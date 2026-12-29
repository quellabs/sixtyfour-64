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
H_MASTER        = 4             ; 2: a handle's master pointer; a program's
                                ; data block's: its code's; else 0
HEADER          = 6

; Kinds, and flags.
BK_FREE         = 0
BK_FIXED        = 1
BK_HANDLE       = 2
BK_KIND         = %00000011
BF_SWAP         = %00001000     ; may wait in expansion memory (mem_swappable)
BF_PAGE         = %00000100     ; its data starts a page (code timed to the
                                ; cycle: a file's mode says so, src/io/o65.s)
BF_STAYS        = %00100000     ; never moved (code)
BF_LOCKED       = %01000000     ; not moved, not purged, while locked
BF_PURGEABLE    = %10000000     ; may be thrown away when room is needed
BK_GROUP        = BK_FIXED | BF_LOCKED  ; the system's: a group of master pointers

; A master pointer. A handle marked swappable (mem_swappable, with
; expansion memory there) may have its block wait in expansion memory
; while room is short, its address's high byte then MP_OUT: the program
; locks it before reading the address, and mem_lock brings it back and
; gives it. Unmarked handles never go out.
MP_ADDRESS      = 0             ; 2: the data of its block, 0, or out
MP_OWNER        = 2             ; 1: whose it is; OWNER_NONE when unused
MP_USED         = 3             ; 1: when it was last locked
MP_SIZE         = 4
MP_OUT          = 1             ; MP_ADDRESS + 1 of a block out (no block is
                                ; there): its place in expansion memory in
                                ; MP_ADDRESS, high byte in MP_USED
MP_PER_GROUP    = 16            ; master pointers in a group (a fixed block)
GROUP_NEXT      = 0             ; 2: the next group, or 0
GROUP_ENTRIES   = 2
MP_GROUP_SIZE   = GROUP_ENTRIES + MP_PER_GROUP * MP_SIZE

; The heap (docs/plan.md, "Memory"): one block after the other, from
; HEAP_LOW, once the start is over, to its end, the character set; the
; screen and the pointer's sprite are in a fixed block of it.
HEAP_LOW        = $0200
HEAP_END        = $C800

; Owners: the kernel and the extensions; the libraries; the main program
; (step 10b: all from OWNER_LIBRARY on goes when another main program
; takes over); applications, as they come (the desktop's, from 16).
OWNER_NONE      = 0
OWNER_SYSTEM    = 1
OWNER_LIBRARY   = 2
OWNER_MAIN      = 3
