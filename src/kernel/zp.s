; The kernel's zero page: the virtual registers r0 to r3 (scratch for every
; routine), the event being worked on and the frame count. Programs use
; them too, so their addresses are fixed, as sdk/sixtyfour.inc gives them.
; After them come the unpacker's 6 bytes ($10, decrunch.s; 2 free), the kernel's
; own variables (KERNELZP, $18 to $5F), and from $60 on the main
; program's (tag.inc's MAIN_ZP).
;
; Only what gains much by it is in KERNELZP: the allocator's variables,
; those used for each byte of a file, and arithmetic's. Shorter code
; alone is no reason to put a variable there (docs/plan.md).

        .exportzp r0, r1, r2, r3, event, ticks

        .segment "SYSZP": zeropage

r0:     .res    2
r1:     .res    2
r2:     .res    2
r3:     .res    2
event:  .res    4               ; EVENT_SIZE (event.inc)
ticks:  .res    2               ; frames since start, counted by the IRQ

        .assert r0 = $02 && r1 = $04 && r2 = $06 && r3 = $08, error, "r0 to r3 moved"
        .assert event = $0A && ticks = $0E, error, "event moved"
