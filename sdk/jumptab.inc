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

        ; The pointer (src/pointer.s), for pointer extensions' interrupt
        ; routines: they use no zero page and keep nothing but the pointer.
        J       pointer_move            ; A across, Y down, signed
        J       pointer_buttons         ; A the BUTTON_ bits a device holds
        J       pointer_port1           ; A control port 1's lines, 1 = active

        ; Requests (src/io.s, request.inc).
        J       begin_io                ; A/X the request
        J       do_io                   ; A/X the request: A its RQ_ERROR
        J       io_reply                ; A/X the request (for extensions)
