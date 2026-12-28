; The main program DESKTOP: Turbo Vision and the desk, which the kernel
; loads at start. Its tag comes first; then its room, which the kernel
; copies to MAIN_ROOM: the jump table (sdk/desktop.inc), then at
; CLASS_TABLE the class tables (sdk/classes.inc). The desktop refers to
; its classes there too, so a class has the same address for all.

        .include "view.inc"
        .include "tag.inc"

        .import desk_boot, desk_start
        .export room                    ; overlay.s

CLASS_TABLE     = MAIN_ROOM + $0100
SHARED          = MAIN_ROOM + $01C0     ; shared.s's draw buffer

; Imports a routine, once.
.macro IMPORT routine
    .ifndef routine
        .import routine
    .endif
.endmacro

; An entry: a JMP to the routine of that name.
.macro J name
        IMPORT  name
        jmp     name
.endmacro

; A class's table of six entry points, named by where the kernel puts it.
.macro CLASS name, draw, handle_event, set_state, change_bounds, valid, shutdown
        .export name
        IMPORT  draw
        IMPORT  handle_event
        IMPORT  set_state
        IMPORT  change_bounds
        IMPORT  valid
        IMPORT  shutdown
        name    = CLASS_TABLE + (* - classes)
        .word   draw, handle_event, set_state, change_bounds, valid, shutdown
.endmacro

        .segment "TAG"

        PROGRAM 1, desk_boot, desk_start, room, room_end - room, "DESKTOP"

        .segment "ROOM"

room:
        .include "desktop.inc"
    .if * - room > CLASS_TABLE - MAIN_ROOM
        .error "the desktop's jump table is full"
    .endif
        .res    CLASS_TABLE - MAIN_ROOM - (* - room)
classes:
        .include "classes.inc"
    .if * - classes > 16 * CLASS_SIZE
        .error "no room for more classes"
    .endif
room_end:
    .if room_end - room > SHARED - MAIN_ROOM
        .error "the room runs into the draw buffer"
    .endif
