; What a program built for SIXTYFOUR/64 needs of the system: the jump
; table's addresses, the zero page it shares, the tag and the memory
; constants. Programs are linked with cfg/program.cfg into o65 files and
; start with a TAG (tag.inc).

        .include "tag.inc"
        .include "memory.inc"

JUMP_TABLE      = $0400
CLASS_TABLE     = $0340

; The system's zero page, at fixed addresses (src/kernel/zp.s checks them).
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

; The variables programs share with the system, at fixed addresses
; (src/kernel/shared.s checks them): the draw buffer a view fills before
; write_row, and where the mouse is in self after mouse_rel.
buf_code        = $C440         ; 40 screen codes
buf_color       = $C468         ; 40 colours
buf_at          = $C490         ; where buf_fill and buf_text write next
rel_x           = $C491
rel_y           = $C492
cursor_on       = $C493         ; 1 while the blinking cursor is shown

; Each jump table entry's address, under its routine's name.
_jt_entry       .set 0
.macro J name
        name    = JUMP_TABLE + 3 * _jt_entry
        _jt_entry .set _jt_entry + 1
.endmacro
        .include "jumptab.inc"

; The library entries under the widgets' names, as programs built first
; call them.
widget_find     = lib_find
widget_use      = lib_use
widget_release  = lib_release

; Each system class's table, under its name.
_class_entry    .set 0
.macro CLASS name, draw, handle_event, set_state, change_bounds, valid, shutdown
        name    = CLASS_TABLE + 12 * _class_entry
        _class_entry .set _class_entry + 1
.endmacro
        .include "classes.inc"

; Puts class n of a widget's class tables (r1, as widget_find gives them)
; into a view's class field.
.macro WIDGET_CLASS view, n
        lda     r1
        clc
        adc     #<(12 * (n))
        sta     view
        lda     r1 + 1
        adc     #>(12 * (n))
        sta     view + 1
.endmacro

; Points a JMP of the program's own at entry n of a library's entry table
; (in r2, from lib_find's A/X): a call to the JMP is a call to the entry.
; LIB_ENTRY is its other name.
.macro LIB_ENTRY jump, n
        WIDGET_ENTRY jump, n
.endmacro
.macro WIDGET_ENTRY jump, n
        lda     r2
        clc
        adc     #<(3 * (n))
        sta     jump + 1
        lda     r2 + 1
        adc     #>(3 * (n))
        sta     jump + 2
.endmacro
