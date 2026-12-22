; For unit tests that include a program in whole (test_calc64): the
; kernel's jump table at $0400, as the system has it, with the
; allocator's block and handle entries going to the real allocator
; (src/kernel/memory.s, linked with the test); the other entries are 0,
; never called.

        .export mem_table

.macro J name
    .if .xmatch(name, mem_new_block) || .xmatch(name, mem_dispose_block) || .xmatch(name, mem_new_handle) || .xmatch(name, mem_dispose_handle) || .xmatch(name, mem_lock) || .xmatch(name, mem_unlock) || .xmatch(name, mem_set_size) || .xmatch(name, mem_swappable) || .xmatch(name, mem_largest)
        .import name
        .word   name
    .else
        .word   0
    .endif
.endmacro

        .segment "RODATA"

routines:
        .include "kernel.inc"
routines_end:

        .segment "CODE"

; ------------------------------------------------------------------------
; Puts the jump table at $0400: a JMP to each routine.
; ------------------------------------------------------------------------
mem_table:
        ldx     #0
        ldy     #0
@entry:
        lda     #$4C                    ; JMP
        sta     $0400,y
        lda     routines,x
        sta     $0401,y
        lda     routines + 1,x
        sta     $0402,y
        iny
        iny
        iny
        inx
        inx
        cpx     #routines_end - routines
        bne     @entry
        rts
