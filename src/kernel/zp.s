; The kernel's zero page (docs/plan.md, "Objects in machine code"): the
; virtual registers r0 to r3 (named as in quellabs/c64), scratch pointers
; every routine may use; the event being worked on; and the frames
; counted. Between them, the main program's (tag.inc's MAIN_ZP: the
; desktop's self, target and vector, src/desk/deskzp.s).
;
; Programs use them too, so they sit at fixed addresses, the first of the
; zero page, as sdk/sixtyfour.inc gives them.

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
