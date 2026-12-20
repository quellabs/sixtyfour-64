; The kernel as the desktop sees it: each jump table routine at its
; entry's address (sdk/kernel.inc), and the kernel's zero page. The
; desktop links with this, not the kernel, so it calls the kernel only
; through its jump table. Unit tests link the kernel's sources instead.

        .include "tag.inc"

JUMP_TABLE      = $0400

; Each entry's address, under its routine's name.
_entry          .set 0
.macro J name
        .export name
        name    = JUMP_TABLE + 3 * _entry
        _entry  .set _entry + 1
.endmacro
        .include "kernel.inc"

        .exportzp r0, r1, r2, r3, event, ticks

r0              = $02
r1              = $04
r2              = $06
r3              = $08
event           = $10
ticks           = $14
