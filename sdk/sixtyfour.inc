; What a program built for SIXTYFOUR/64 needs of the system: the jump
; table's addresses, the zero page it shares, the tag and the memory
; constants. Programs are linked with cfg/program.cfg into o65 files and
; start with a TAG (tag.inc).

        .include "tag.inc"
        .include "memory.inc"

JUMP_TABLE      = $0400

; The system's zero page, at fixed addresses (src/zp.s checks them).
; A program may use r0 to r3 inside a handler; they are not kept between
; events, nor across calls into the system.
r0              = $02
r1              = $04
r2              = $06
r3              = $08
self            = $0A
target          = $0C
vector          = $0E
event           = $10
ticks           = $14

; Each jump table entry's address, under its routine's name.
_jt_entry       .set 0
.macro J name
        name    = JUMP_TABLE + 3 * _jt_entry
        _jt_entry .set _jt_entry + 1
.endmacro
        .include "jumptab.inc"
