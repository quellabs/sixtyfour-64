; The jump table (docs/plan.md, "Objects in machine code"): at $0400, a
; JMP to each routine programs may call, in the order sdk/jumptab.inc
; gives, so the system can change without breaking them.

; Each entry: a JMP to the routine of that name.
.macro J name
        .import name
        jmp     name
.endmacro

        .segment "JUMPTAB"

        .assert * = $0400, error, "the jump table must start at $0400"
        .include "jumptab.inc"
