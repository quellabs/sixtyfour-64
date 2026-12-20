; The kernel's zero page: the virtual registers r0 to r3 (scratch for every
; routine), the main program's bytes (tag.inc's MAIN_ZP), the event being
; worked on and the frame count. Programs use them too, so their addresses
; are fixed, as sdk/sixtyfour.inc gives them.

        .exportzp r0, r1, r2, r3, event, ticks

        .segment "SYSZP": zeropage

r0:     .res    2
r1:     .res    2
r2:     .res    2
r3:     .res    2
main:   .res    6               ; the main program's
event:  .res    4               ; EVENT_SIZE (event.inc)
ticks:  .res    2               ; frames since start, counted by the IRQ

        .assert r0 = $02 && r1 = $04 && r2 = $06 && r3 = $08, error, "r0 to r3 moved"
        .assert main = $0A, error, "the main program's zero page moved"
        .assert event = $10 && ticks = $14, error, "event moved"
