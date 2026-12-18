; The jump table's entries, in order (docs/plan.md, "Objects in machine
; code"): each a JMP at $0400 + 3 * its number. Entries are only ever
; added at the end, raising API_VERSION (tag.inc), so files built for an
; older table keep working.
;
; Whoever includes this defines J: the system as a JMP to the routine,
; an application (sixtyfour.inc) as the routine's address in the table.

        ; The allocator (src/memory.s); each changes r0 to r3.
        J       mem_new_block           ; A/X size, Y owner: A/X data, C no room
        J       mem_dispose_block       ; A/X data
        J       mem_new_handle          ; A/X size, Y owner: A/X handle, C no room
        J       mem_dispose_handle      ; A/X handle
        J       mem_reallocate          ; A/X size, r1 handle: C no room
        J       mem_lock                ; A/X handle
        J       mem_unlock              ; A/X handle
        J       mem_purgeable           ; A/X handle
        J       mem_unpurgeable         ; A/X handle
        J       mem_compact
        J       mem_largest             ; A/X the largest free block
