; The end of a program: the one call that takes back all the kernel gave
; an owner, so that whoever ends one can forget nothing, nor do it in the
; wrong order.

        .export owner_end

        .import hooks_end, io_end, lib_end, mem_dispose_owner

        .segment "HICODE"

; ------------------------------------------------------------------------
; Takes back what an owner has (jump table): its frame hooks, its requests,
; its segments and the libraries it uses, then its memory, which all of
; those may be in. Changes r0 to r3.
;
; @param Y  the owner: not the system's or the libraries'
; ------------------------------------------------------------------------
owner_end:
        tya
        pha
        jsr     hooks_end
        pla
        pha
        tay
        jsr     io_end
        pla
        pha
        tay
        jsr     lib_end
        pla
        tay
        jmp     mem_dispose_owner
