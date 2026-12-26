; The debug build (build.ps1 -Debug; docs/plan.md, "A build that shows
; mistakes"): the kernel's entries that change the heap. The jump table
; goes to each through a wrapper that checks the heap before and after it
; (src/kernel/debug.s). The entries that only change a flag are left out,
; for the kernel's room: what they break shows at the next one.
; mem_owner_of must stay out: the NMI asks it while the heap may be half
; changed.
;
; Whoever includes this defines ENTRY.

.macro HEAP_ENTRIES
        ENTRY   mem_new_block
        ENTRY   mem_dispose_block
        ENTRY   mem_new_handle
        ENTRY   mem_dispose_handle
        ENTRY   mem_reallocate
        ENTRY   mem_set_size
        ENTRY   mem_lock
        ENTRY   mem_unlock
        ENTRY   mem_dispose_owner
        ENTRY   owner_end
.endmacro
