; The kernel's jump table (docs/plan.md, "The kernel on its own"): at
; $0400, a JMP to each routine programs may call, in the order
; sdk/kernel.inc gives, so the kernel can change without breaking them.
;
; After it, up to $0800, is the main program's room (tag.inc's MAIN_ROOM),
; which the kernel fills when it loads the main program (system.s). Until
; then its two entries for the kernel go to the kernel's own: an NMI is
; ignored, a BRK stops the machine (error.s's system_crash).

        .include "tag.inc"

; Each entry: a JMP to the routine of that name.
.macro J name
        .import name
        jmp     name
.endmacro

        .import nmi_ignore

        .segment "JUMPTAB"

JUMP_TABLE      = $0400

table:
        .assert table = JUMP_TABLE, error, "the jump table must start at $0400"
        .include "kernel.inc"
        .assert * - table <= SYSTEM_DRIVE - JUMP_TABLE, error, "the kernel's jump table is full"

        .res    SYSTEM_DRIVE - JUMP_TABLE - (* - table)
        .byte   0                       ; SYSTEM_DRIVE, the boot loader's (system.s)
        jmp     nmi_ignore              ; MAIN_NMI
        jmp     system_crash            ; MAIN_BRK
        .res    MAIN_ROOM + MAIN_ROOM_SIZE - JUMP_TABLE - (* - table)
