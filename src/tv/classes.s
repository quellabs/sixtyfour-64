; The system's classes programs may use (sdk/classes.inc): their tables,
; in that file's order, in the CLASSES segment, which the system puts at
; $0340 when it starts (system.s), where programs know to find them.

        .include "view.inc"

; A class's table: its six entry points, each imported from where it is.
.macro CLASS name, draw, handle_event, set_state, change_bounds, valid, shutdown
        .export name
        IMPORT  draw
        IMPORT  handle_event
        IMPORT  set_state
        IMPORT  change_bounds
        IMPORT  valid
        IMPORT  shutdown
name:   .word   draw, handle_event, set_state, change_bounds, valid, shutdown
.endmacro

; Imports a routine, once.
.macro IMPORT routine
    .ifndef routine
        .import routine
    .endif
.endmacro

        .segment "CLASSES"

        .include "classes.inc"

        .assert * - view_class <= 16 * CLASS_SIZE, error, "no room for more classes"
