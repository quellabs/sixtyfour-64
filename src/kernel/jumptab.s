; The kernel's jump table at $0400: a JMP to each routine programs may
; call, in sdk/kernel.inc's order, so the kernel can change under them.
; After it, up to $0800, is the main program's room (MAIN_ROOM), filled
; when the main program loads; until then an NMI is ignored and a BRK
; stops the machine.

        .include "tag.inc"

; The debug build (debug.inc) goes to the entries that change the heap
; through their wrappers, dbg_ and the name (debug.s).
        .ifdef DEBUG
        .include "debug.inc"
.macro ENTRY name
        .import .ident(.concat("dbg_", .string(name)))
.ident(.concat("wrapped_", .string(name))) = 1
.endmacro
        HEAP_ENTRIES
        .endif

.macro J name
        .ifdef .ident(.concat("wrapped_", .string(name)))
        jmp     .ident(.concat("dbg_", .string(name)))
        .else
        .import name
        jmp     name
        .endif
.endmacro

        .import nmi_ignore

        .segment "JUMPTAB"

JUMP_TABLE      = $0400

table:
        .assert table = JUMP_TABLE, error, "the jump table must start at $0400"
        .include "kernel.inc"
        .import status_text             ; dos.s's: the page's end but FRAME_RATE and SYSTEM_DRIVE
        .assert * <= status_text, lderror, "the kernel's jump table is full"

        .res    FRAME_RATE - JUMP_TABLE - (* - table)
        .byte   0                       ; FRAME_RATE, the boot loader's (system.s)
        .byte   0                       ; SYSTEM_DRIVE, the boot loader's (system.s)
        jmp     nmi_ignore              ; MAIN_NMI
        jmp     system_crash            ; MAIN_BRK
        .res    MAIN_ROOM + MAIN_ROOM_SIZE - JUMP_TABLE - (* - table)
