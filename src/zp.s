; The system's zero page (docs/plan.md, "Objects in machine code"): the
; virtual registers r0 to r3 (named as in quellabs/c64), scratch pointers
; every routine may use; self, the view being worked on; and the event the
; main loop is working on.

        .exportzp r0, r1, r2, r3, self, vector, event

        .segment "ZEROPAGE"

r0:     .res    2
r1:     .res    2
r2:     .res    2
r3:     .res    2
self:   .res    2               ; the view a routine works on
vector: .res    2               ; for JMP (vector): a class's entry point
event:  .res    4               ; EVENT_SIZE (event.inc)
