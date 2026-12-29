; The desk: the program as Turbo Vision builds one, the menu bar in front
; of the desktop and its pattern; the About window; and the start of the
; shell.
;
; The kernel calls desk_boot while the boot loader still reads fast, to
; read SHELL (apps/shell.s) and its widgets; then desk_start, which puts
; the desk together, starts the shell and runs the program for ever. The
; shell gives the menus shown while no window has its own (desk_menus,
; app.s). Without a SHELL the desk has only the system menu.

        .include "event.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "commands.inc"
        .include "controls.inc"
        .include "tag.inc"
        .include "boot.inc"

        .export desk_boot, desk_start, desk_setup, desk_put, desk_run
        .export desk_program, desk_handle_event, shell_name, desk_add
        .export desk_open, select_target, desk_shell, background
        .export with_desktop

        .importzp self, target, event
        .import desk_chime, clip_start
        .import queue_flush, pointer_init, lib_use, lib_release
        .import view_shutdown, program_handle_event, group_set_state
        .import group_change_bounds, group_valid, group_class
        .import background_class, window_init, window_class, frame_class
        .import insert, select, clear_event, execute
        .import menu_bar_class, the_menu_bar, the_desktop, root_view
        .import static_text_class, app_start, app_run, app_load, draw_view
        .import redraw_menu_bar, redraw, enable_all_commands
        .import with_view, target_call  ; view.s, group.s
        .import settings_boot, look_set
        .import make_box                ; dialog.s

        .segment "DATA"

desk_program: GROUP desk_class, 0, 0, 40, 25, SF_VISIBLE | SF_SELECTED | SF_FOCUSED | SF_MODAL, 0, $FF
menu_bar:   VIEW  menu_bar_class, 0, 0, 40, 1, SF_VISIBLE, OF_PRE_PROCESS, EV_MOUSE_DOWN | EV_KEY_DOWN
desktop:    GROUP group_class,   0, 1, 40, 24, SF_VISIBLE, OF_SELECTABLE, $FF
background: VIEW  background_class, 0, 0, 40, 24, SF_VISIBLE, 0, 0
about:      WINDOW 9, 8, 22, 6, about_title, WF_MOVE | WF_CLOSE, 0
about_text: STATIC_TEXT 2, 2, 18, 2, about_lines

        .segment "RODATA"

desk_class:
        .word   view_draw_none, desk_handle_event, group_set_state
        .word   group_change_bounds, group_valid, view_shutdown

about_title:    .byte " About ", 0
about_lines:    .byte "SIXTYFOUR/64", KEY_RETURN
                .byte "Quellabs 2026-2027", 0
shell_name:     .byte "SHELL", 0

        .segment "ONCE"

; What menu.s's the_menu_bar and the_desktop, which follows it, point at.
bar_and_desktop: .word menu_bar, desktop

font_call:  jmp     $0000       ; FONT's entry, once desk_boot took it
font_name:  .byte "FONT", 0
no_shell:   .byte 0             ; bit 7 set when desk_boot could not read the shell

; ------------------------------------------------------------------------
; Takes the settings the boot loader read, then reads the FONT library,
; the shell and its widgets while it reads fast; desk_start starts them.
; ------------------------------------------------------------------------
desk_boot:
        lda     BOOT_SETTINGS
        ldx     BOOT_SETTINGS + 1
        jsr     settings_boot
        lda     #<font_name
        ldx     #>font_name
        jsr     lib_use
        bcs     @no_font
        sta     font_call + 1
        stx     font_call + 2
@no_font:
        lda     #<shell_name
        ldx     #>shell_name
        ldy     SYSTEM_DRIVE
        jsr     app_load
        ror     no_shell                ; the carry into bit 7
        rts

; ------------------------------------------------------------------------
; Builds the font, starts the pointer, puts the desk together, plays the
; chord, starts the shell and runs the program. Never returns. A shell not read
; at boot is read again now, which says why it cannot start.
; ------------------------------------------------------------------------
desk_start:
        ; The desktop's font, built with FONT, which is given back as it
        ; is used once. Without it the kernel's font stays.
        lda     font_call + 2
        beq     @built
        jsr     font_call
        lda     #<font_name
        ldx     #>font_name
        jsr     lib_release
@built:
        jsr     queue_flush             ; keys pressed before there was a desk
        jsr     pointer_init
        jsr     desk_setup
        jsr     desk_put

        ; Drawn at once: the splash screen is still in screen memory, and
        ; the shell first reads the system drive's directory.
        jsr     look_set
        jsr     draw_view
        jsr     redraw_menu_bar
        jsr     redraw                  ; painted now, not by the loop
        jsr     clip_start
        jsr     desk_chime
        bit     no_shell
        jmp     desk_first_run

        .segment "CODE"

; The start's end, in memory that stays: the shell may open a menu.
desk_first_run:
        bmi     desk_shell
        jsr     app_run
        bcc     desk_run                ; always: app_run clears C

; ------------------------------------------------------------------------
; Reads the shell and starts it, then runs the program (app.s's end_owner
; too, when the shell has gone).
; ------------------------------------------------------------------------
desk_shell:
        lda     #<shell_name
        ldx     #>shell_name
        ldy     SYSTEM_DRIVE
        jsr     app_start
        ; fall through

; ------------------------------------------------------------------------
; Runs the program for ever; RUN/STOP+RESTORE restarts here (app.s).
; ------------------------------------------------------------------------
desk_run:
        lda     #<desk_program
        sta     self
        lda     #>desk_program
        sta     self + 1
        jsr     execute
        jmp     desk_run

        .segment "ONCE"

; ------------------------------------------------------------------------
; Puts the desk's views together: the desktop with its pattern; the About
; window, not yet on the desktop.
; ------------------------------------------------------------------------
desk_setup:
        jsr     enable_all_commands     ; the set of windows without one
        lda     #<desk_program
        sta     root_view
        lda     #>desk_program
        sta     root_view + 1
        ldx     #2 * 2 - 1
@views:
        lda     bar_and_desktop,x
        sta     the_menu_bar,x          ; and the_desktop, after it
        dex
        bpl     @views

        lda     #<about
        sta     self
        lda     #>about
        sta     self + 1
        jsr     window_init
        lda     #<about_text
        ldx     #>about_text
        jsr     put_in_self
        jsr     make_box

        jsr     with_desktop            ; the rest with self the desktop
        lda     #<background
        ldx     #>background
        jmp     put_in_self

; ------------------------------------------------------------------------
; Puts the desktop in the program, and the menu bar in front of it. Leaves
; self the program.
; ------------------------------------------------------------------------
desk_put:
        lda     #<desk_program
        sta     self
        lda     #>desk_program
        sta     self + 1
        lda     #<desktop
        ldx     #>desktop
        jsr     put_in_self
        lda     #<menu_bar
        ldx     #>menu_bar
        ; fall through

; ------------------------------------------------------------------------
; Inserts a view in the group self.
;
; @param A  the view, low byte (X high byte)
; ------------------------------------------------------------------------
put_in_self:
        sta     target
        stx     target + 1
        jmp     insert

        .segment "CODE"

; ------------------------------------------------------------------------
; The program's events (program_handle_event's first); then About shows
; the About window.
; ------------------------------------------------------------------------
desk_handle_event:
        jsr     program_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     no_command
        lda     event + EVENT_COMMAND
        cmp     #CM_ABOUT
        bne     no_command
        jsr     clear_event
        ; fall through

; ------------------------------------------------------------------------
; Brings the About window forward, putting it on the desktop if it is not
; there. Keeps self.
; ------------------------------------------------------------------------
show_about:
        lda     #<about
        sta     target
        lda     #>about
        sta     target + 1
        lda     about + V_OWNER + 1
        bne     select_target
        ; fall through

; ------------------------------------------------------------------------
; Puts a window on the desktop in front, its old selection and focus
; cleared: insert sets them. Keeps self.
;
; @param target  the window
; ------------------------------------------------------------------------
desk_open:
        ldy     #V_STATE
        lda     (target),y
        and     #<~(SF_SELECTED | SF_FOCUSED | SF_ACTIVE)
        sta     (target),y
        ; fall through

; ------------------------------------------------------------------------
; Puts a view of the shell's on the desktop, in front (jump table). The
; shell adds its drive icons before any window opens, so windows come in
; front of them. Keeps self.
;
; @param target  the view
; ------------------------------------------------------------------------
desk_add:
        jsr     with_desktop            ; the rest with self the desktop
        jmp     insert

; ------------------------------------------------------------------------
; Runs the code after the JSR to it as a subroutine with self the desktop,
; as with_view does (view.s).
; ------------------------------------------------------------------------
with_desktop:
        lda     #<desktop
        ldx     #>desktop
        jmp     with_view

; ------------------------------------------------------------------------
; Selects a view, bringing it forward. Keeps self and target.
;
; @param target  the view
; ------------------------------------------------------------------------
select_target:
        lda     #<select
        ldx     #>select
        jmp     target_call

; ------------------------------------------------------------------------
; Draws nothing: the program's views cover it.
; ------------------------------------------------------------------------
view_draw_none:
no_command:
        rts
