; The end of a program: the one call that takes back all the kernel gave
; an owner, so that whoever ends one can forget nothing, nor do it in the
; wrong order.

        .export owner_end, owners_end

        .import hooks_drop, io_end, lib_end
        .import owners_to_end, owners_go ; memory.s's

        .segment "HICODE"

; ------------------------------------------------------------------------
; Takes back what an owner has (jump table): its frame hooks, its requests,
; its segments and the libraries it uses, then its memory, which all of
; those may be in. owners_end does so for the owners from one to another
; (mainprog.s: all but the system's, whose libraries are forgotten there).
; Changes r0 to r3.
;
; The owners are noted once, with the allocator (owners_to_end, memory.s),
; which then tells what is in their memory (owned) and gives that back
; last (owners_go).
;
; @param Y  the owner: not the system's or the libraries'; owners_end: the
;           first, A the last
; ------------------------------------------------------------------------
owner_end:
        tya
owners_end:
        jsr     owners_to_end
        jsr     hooks_drop
        jsr     io_end
        jsr     lib_end
        jmp     owners_go               ; their memory (memory.s)
