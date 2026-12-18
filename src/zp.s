; The system's zero page (docs/plan.md, "Objects in machine code"): the
; virtual registers r0 and r1 (named as in quellabs/c64), scratch pointers
; every routine may use, and the event the main loop is working on.

        .exportzp r0, r1, event

        .segment "ZEROPAGE"

r0:     .res    2
r1:     .res    2
event:  .res    4               ; EVENT_SIZE (event.inc)
