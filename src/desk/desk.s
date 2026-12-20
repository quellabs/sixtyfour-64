; The desk (docs/plan.md, "Step 7g"): the program as Turbo Vision builds
; one, the menu bar in front and the desktop behind it with its pattern;
; the system menu's About window; and the start of the shell.
;
; The kernel loads the desktop as its main program (main.s) and calls
; desk_boot while the boot loader still reads fast: it reads the
; application SHELL (the shell, apps/shell.s) and its widgets, with the
; splash screen still on. Once the kernel has started everything, it
; calls desk_start, which puts these together, starts the shell and runs
; the program for ever. The shell gives the menus
; shown while no window has its own, and handles their commands, through
; desk_menus (app.s). Without a SHELL on the disk the desk stays empty but
; for the system menu.

        .include "event.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "commands.inc"
        .include "controls.inc"
        .include "tag.inc"

        .export desk_boot, desk_start, desk_setup, desk_put, desk_run
        .export desk_program, desk_handle_event, shell_name, desk_add

        .importzp self, target, event
        .import events_link, pointer_init, lib_use, lib_release
        .import view_shutdown, program_handle_event, group_set_state
        .import group_change_bounds, group_valid, group_class
        .import background_class, window_init, window_class, frame_class
        .import insert, select, clear_event, execute
        .import menu_bar_class, the_menu_bar, the_desktop, root_view
        .import static_text_class, app_start, app_run, app_load, draw_view
        .import redraw_menu_bar, redraw, enable_all_commands

        .segment "DATA"

desk_program: GROUP desk_class, 0, 0, 40, 25, SF_VISIBLE | SF_SELECTED | SF_FOCUSED | SF_MODAL, 0, $FF
menu_bar:   VIEW  menu_bar_class, 0, 0, 40, 1, SF_VISIBLE, OF_PRE_PROCESS, EV_MOUSE_DOWN | EV_KEY_DOWN
desktop:    GROUP group_class,   0, 1, 40, 24, SF_VISIBLE, OF_SELECTABLE, $FF
background: VIEW  background_class, 0, 0, 40, 24, SF_VISIBLE, 0, 0
about:      WINDOW 9, 8, 22, 6, about_title, 0, WF_MOVE | WF_CLOSE, 0
about_text: STATIC_TEXT 2, 1, 18, 2, about_lines

        .segment "RODATA"

desk_class:
        .word   view_draw_none, desk_handle_event, group_set_state
        .word   group_change_bounds, group_valid, view_shutdown

about_title:    .byte " About ", 0
about_lines:    .byte "SIXTYFOUR/64", KEY_RETURN
                .byte "Turbo Vision, C64", 0
shell_name:     .byte "SHELL", 0

        .segment "DATA"

shell_read: .byte 0             ; 1 when desk_boot read the shell
font_call:  jmp     $0000       ; FONT's entry, once desk_boot took it
font_name:  .byte "FONT", 0

        .segment "CODE"

; ------------------------------------------------------------------------
; Reads the FONT library, the shell and its widgets while the boot loader
; reads fast (the main program's boot, main.s); desk_start starts them.
; ------------------------------------------------------------------------
desk_boot:
        ; The font, read now while the boot loader reads fast.
        lda     #<font_name
        ldx     #>font_name
        jsr     lib_use
        bcs     @shell
        sta     font_call + 1
        stx     font_call + 2

@shell:
        lda     #<shell_name
        ldx     #>shell_name
        ldy     SYSTEM_DRIVE
        jsr     app_load
        lda     #0
        rol     a
        eor     #1
        sta     shell_read
        rts

; ------------------------------------------------------------------------
; Builds the desktop's font with the FONT library desk_boot took, and
; gives the library back: used once, its memory is the heap's again when
; room is needed. Without it the kernel's font stays.
; ------------------------------------------------------------------------
build_font:
        lda     font_call + 2
        beq     @done
        jsr     font_call
        lda     #<font_name
        ldx     #>font_name
        jmp     lib_release
@done:
        rts

; ------------------------------------------------------------------------
; Builds the desktop's font, starts EVENTS and the pointer, puts the desk together, starts the shell
; and runs the program. Never
; returns. A shell not read at start is read again now, which
; says why it cannot start.
; ------------------------------------------------------------------------
desk_start:
        jsr     build_font
        jsr     events_link             ; events, then the pointer that makes some
        jsr     pointer_init
        jsr     desk_setup
        jsr     desk_put

        ; Drawn at once: the splash screen's cells are still in screen
        ; memory, and the shell first reads the system drive's directory.
        jsr     draw_view
        jsr     redraw_menu_bar
        jsr     redraw                  ; painted now, not by the loop
        lda     shell_read
        beq     @again
        jsr     app_run
        jmp     desk_run
@again:
        lda     #<shell_name
        ldx     #>shell_name
        ldy     SYSTEM_DRIVE
        jsr     app_start
        ; fall through

; ------------------------------------------------------------------------
; Runs the program for ever; where RUN/STOP+RESTORE starts it again
; (app.s).
; ------------------------------------------------------------------------
desk_run:
        lda     #<desk_program
        sta     self
        lda     #>desk_program
        sta     self + 1
        jsr     execute
        jmp     desk_run

; ------------------------------------------------------------------------
; Puts the desk's views together: the desktop with its pattern; the About
; window, not yet on the desktop. desk_put puts them in the program.
; ------------------------------------------------------------------------
desk_setup:
        jsr     enable_all_commands     ; the set of windows without one
        lda     #<desk_program
        sta     root_view
        lda     #>desk_program
        sta     root_view + 1
        lda     #<menu_bar
        sta     the_menu_bar
        lda     #>menu_bar
        sta     the_menu_bar + 1
        lda     #<desktop
        sta     the_desktop
        lda     #>desktop
        sta     the_desktop + 1

        ; The About window, its text in it.
        lda     #<about
        sta     self
        lda     #>about
        sta     self + 1
        jsr     window_init
        lda     #<about_text
        ldx     #>about_text
        jsr     put_in_self

        ; The desktop's pattern.
        lda     #<desktop
        sta     self
        lda     #>desktop
        sta     self + 1
        lda     #<background
        ldx     #>background
        jmp     put_in_self

; ------------------------------------------------------------------------
; Puts a view of the shell's on the desktop (jump table): in front of
; what is there, so the shell adds its drive icons at start, before any
; window opens, and windows come in front of them. Keeps self.
;
; @param target  the view
; ------------------------------------------------------------------------
desk_add:
        PUSH_SELF
        lda     #<desktop
        sta     self
        lda     #>desktop
        sta     self + 1
        jsr     insert
        POP_SELF
        rts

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

; ------------------------------------------------------------------------
; The program's events (desktop.s's first, with the applications' and the
; shell's): then About shows the About window.
; ------------------------------------------------------------------------
desk_handle_event:
        jsr     program_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_ABOUT
        bne     @done
        jsr     clear_event
        jmp     show_about
@done:
        rts

; ------------------------------------------------------------------------
; Brings the About window forward, putting it on the desktop if it is not
; there: with its old selection and focus cleared. Keeps self.
; ------------------------------------------------------------------------
show_about:
        PUSH_SELF
        lda     #<about
        sta     self
        lda     #>about
        sta     self + 1
        ldy     #V_OWNER + 1
        lda     (self),y
        beq     @insert
        jsr     select
        POP_SELF
        rts

@insert:
        ldy     #V_STATE
        lda     (self),y
        and     #<~(SF_SELECTED | SF_FOCUSED | SF_ACTIVE)
        sta     (self),y
        lda     #<about
        sta     target
        lda     #>about
        sta     target + 1
        lda     #<desktop
        sta     self
        lda     #>desktop
        sta     self + 1
        jsr     insert
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Draws nothing: the program's views cover it.
; ------------------------------------------------------------------------
view_draw_none:
        rts
