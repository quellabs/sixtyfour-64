; What a program built for SIXTYFOUR/64's desktop needs of the system:
; the addresses of the kernel's jump table and of the desktop's, the zero
; page it shares, the tag and the memory constants. Programs are linked with cfg/program.cfg into o65 files and
; start with a TAG (tag.inc).

        .include "tag.inc"
        .include "memory.inc"

JUMP_TABLE      = $0400                 ; the kernel's
DESKTOP_TABLE   = MAIN_ROOM             ; the desktop's (tag.inc)
CLASS_TABLE     = MAIN_ROOM + $0100

; The zero page, at fixed addresses: the kernel's (src/kernel/zp.s checks
; them) and the desktop's, in the main program's (src/desk/deskzp.s). A
; program may use r0 to r3 inside a handler; they are not kept between
; events, nor across calls into the system.
r0              = $02
r1              = $04
r2              = $06
r3              = $08
event           = $0A
ticks           = $0E
self            = $60
target          = $62
vector          = $64

; The variables programs share with the desktop, at fixed addresses in
; the main program's room (src/desk/shared.s): the draw buffer a view
; fills before write_row, and where the mouse is in self after mouse_rel.
buf_code        = $06C0         ; 40 screen codes
buf_color       = $06E8         ; 40 colours
buf_at          = $0710         ; where buf_fill and buf_text write next
rel_x           = $0711
rel_y           = $0712
cursor_on       = $0713         ; 1 while the blinking cursor is shown
desk_pattern    = $0714         ; 8: the shape of the desktop's pattern, CH_DESKTOP,
desk_color      = $071C         ; its colour, for a view that lies on the desktop,
desk_border     = $071D         ; and the screen's border's (settings.inc)
clip_type       = $071E         ; what is in the clipboard: CLIP_, 0 when it is
                                ; empty (clipboard.inc)
doc_name        = $071F         ; 17: the file app_open's drive goes with,
                                ; ending in 0 (document.inc)

; Each jump table entry's address, under its routine's name: the
; kernel's, then the desktop's.
_jt_base        .set JUMP_TABLE
_jt_entry       .set 0
.macro J name
        name    = _jt_base + 3 * _jt_entry
        _jt_entry .set _jt_entry + 1
.endmacro
        .include "kernel.inc"
_jt_base        .set DESKTOP_TABLE
_jt_entry       .set 0
        .include "desktop.inc"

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

; Calls entry n of a segment of the application's own (docs/applications.md,
; "Segments"), A, X, Y, the flags and r0 to r3 going to it and coming
; back.
.macro SEG_CALL segment, n
        jsr     seg_call
        .byte   segment, n
.endmacro
