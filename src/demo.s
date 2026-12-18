; The test screen of step 5 (docs/plan.md, "Step 5"), built as Turbo
; Vision builds a program: the program holds the menu bar in front and the
; desktop behind it; the desktop holds its pattern and three windows, each
; with a line to type on that grows with it.
;
; The windows can be moved, sized, zoomed, closed and brought forward with
; the mouse and the system's C= keys (desktop.s, window.s). Each has its
; own menus and command set: the bar changes with the active window. Edit's
; Clear empties the line, except in window three, where it is disabled;
; Cut, Copy and Paste are disabled everywhere (no clipboard yet). The
; system menu's About opens a window.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "commands.inc"

        .export demo_start, demo_setup

        .importzp r0, r1, self, target, event
        .import view_handle_event, view_set_state
        .import view_change_bounds, view_valid, view_shutdown
        .import program_handle_event, group_set_state, group_change_bounds
        .import group_valid, desktop_class, background_class
        .import window_class, frame_class, window_init
        .import insert, select, clear_event, draw_view, execute
        .import enable_all_commands, enable_command, disable_command
        .import save_commands
        .import menu_bar_class, the_menu_bar, the_desktop, default_menus
        .import buf_at, buf_fill, buf_text, buf_code, write_row, root_view

; A line's fields, after the view's.
L_LENGTH = VIEW_SIZE            ; 1: the characters typed
L_TEXT   = VIEW_SIZE + 1        ; up to L_MAX of them
L_MAX    = 32

; Declares a line to type on, growing with its window.
.macro LINE ww, text
        VIEW    line_class, 2, 2, ww, 1, SF_VISIBLE, OF_SELECTABLE, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_COMMAND, GF_GROW_HI_X
        .byte   .strlen(text), text
        .res    L_MAX - .strlen(text)
.endmacro

        .segment "DATA"

program:    GROUP demo_class, 0, 0, 40, 25, SF_VISIBLE | SF_SELECTED | SF_FOCUSED | SF_MODAL, 0, $FF
menu_bar:   VIEW  menu_bar_class, 0, 0, 40, 1, SF_VISIBLE, OF_PRE_PROCESS, EV_MOUSE_DOWN | EV_KEY_DOWN
desktop:    GROUP desktop_class, 0, 1, 40, 24, SF_VISIBLE, OF_SELECTABLE, $FF
background: VIEW  background_class, 0, 0, 40, 24, SF_VISIBLE, 0, 0

window1:    WINDOW 4, 2, 20, 8, title1, 1, WF_ALL, edit_list, commands1
line1:      LINE   16, "Type here"
window2:    WINDOW 14, 6, 22, 10, title2, 2, WF_ALL, window_list, commands2
line2:      LINE   18, "Shadows on me"
window3:    WINDOW 2, 12, 18, 8, title3, 3, WF_ALL, edit_list, commands3
line3:      LINE   14, "No Clear here"
about:      WINDOW 9, 8, 22, 6, about_title, 0, WF_MOVE | WF_CLOSE, window_list
about_line: VIEW   line_class, 2, 2, 18, 1, SF_VISIBLE, 0, 0, 0
            .byte  17, "Turbo Vision, C64"
            .res   L_MAX - 17

        .segment "BSS"

commands1:  .res 32             ; the windows' command sets
commands2:  .res 32
commands3:  .res 32
counter:    .res 1              ; setup_commands'

        .segment "RODATA"

; Commands of the demo's own.
CM_CUT   = CM_USER
CM_COPY  = CM_USER + 1
CM_PASTE = CM_USER + 2
CM_CLEAR = CM_USER + 3

; The commands disabled in every window.
disabled:   .byte CM_QUIT, CM_CUT, CM_COPY, CM_PASTE
DISABLED = * - disabled

demo_class:
        .word   view_draw_none, demo_handle_event, group_set_state
        .word   group_change_bounds, group_valid, view_shutdown

; The menu lists: windows one and three have Edit and Window, two and
; the About window only Window.
edit_list:      .byte 2
                .word edit_menu, window_menu
window_list:    .byte 1
                .word window_menu

edit_menu:      .word edit_title
                .byte 5
                ITEM  CM_CUT, 'x', cut_text
                ITEM  CM_COPY, 'c', copy_text
                ITEM  CM_PASTE, 'v', paste_text
                SEPARATOR
                ITEM  CM_CLEAR, 'k', clear_text
window_menu:    .word window_title
                .byte 2
                ITEM  CM_ZOOM, 'm', zoom_text
                ITEM  CM_CLOSE, 'w', close_text

edit_title:     .byte "Edit", 0
cut_text:       .byte "Cut", 0
copy_text:      .byte "Copy", 0
paste_text:     .byte "Paste", 0
clear_text:     .byte "Clear", 0
window_title:   .byte "Window", 0
zoom_text:      .byte "Zoom", 0
close_text:     .byte "Close", 0
about_title:    .byte " About ", 0

line_class:
        .word   draw_line, line_handle_event, line_set_state
        .word   view_change_bounds, view_valid, view_shutdown
title1:     .byte " Window one ", 0
title2:     .byte " Window two ", 0
title3:     .byte " Window three ", 0

; The windows, each with its line, back to front.
windows:    .word window3, window2, window1
lines:      .word line3, line2, line1
WINDOWS = 3

        .segment "CODE"

; ------------------------------------------------------------------------
; Puts the views together and runs the program. Never returns.
; ------------------------------------------------------------------------
demo_start:
        jsr     demo_setup
@run:
        jsr     execute
        jmp     @run

; ------------------------------------------------------------------------
; Puts the views together, with self the program afterwards.
; ------------------------------------------------------------------------
demo_setup:
        jsr     setup_commands
        jsr     setup_menus
        lda     #<program
        sta     root_view
        lda     #>program
        sta     root_view+1

        ; The desktop: its pattern at the back, then the windows, the
        ; last one in front and active.
        lda     #<desktop
        sta     self
        lda     #>desktop
        sta     self+1
        lda     #<background
        ldx     #>background
        jsr     put_in_self
        ldx     #0
@window:
        txa
        pha
        jsr     put_window
        pla
        tax
        inx
        inx
        cpx     #WINDOWS * 2
        bne     @window

        ; The program: the desktop, and the menu bar in front of it.
        lda     #<program
        sta     self
        lda     #>program
        sta     self+1
        lda     #<desktop
        ldx     #>desktop
        jsr     put_in_self
        lda     #<menu_bar
        ldx     #>menu_bar
        jmp     put_in_self

; ------------------------------------------------------------------------
; Puts a window together, its frame and its line, and puts it into the
; group self.
;
; @param X  its place in windows and lines
; ------------------------------------------------------------------------
put_window:
        PUSH_SELF
        lda     windows,x
        sta     self
        lda     windows+1,x
        sta     self+1
        txa
        pha
        jsr     window_init
        pla
        tax
        lda     lines,x
        sta     target
        lda     lines+1,x
        sta     target+1
        jsr     insert

        lda     self
        sta     target
        lda     self+1
        sta     target+1
        POP_SELF
        jmp     insert

; ------------------------------------------------------------------------
; Fills the windows' command sets: everything but Quit (step 7) and the
; clipboard's; and window three's without Clear either.
; ------------------------------------------------------------------------
setup_commands:
        jsr     enable_all_commands
        lda     #0
        sta     counter
@off:
        ldx     counter
        lda     disabled,x
        jsr     disable_command         ; changes X and Y
        inc     counter
        lda     counter
        cmp     #DISABLED
        bne     @off

        lda     #<commands1
        ldx     #>commands1
        jsr     save_set
        lda     #<commands2
        ldx     #>commands2
        jsr     save_set
        lda     #CM_CLEAR
        jsr     disable_command
        lda     #<commands3
        ldx     #>commands3
        jsr     save_set
        lda     #CM_CLEAR
        jmp     enable_command

; ------------------------------------------------------------------------
; Keeps the command set in force.
;
; @param A  where, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
save_set:
        sta     r1
        stx     r1+1
        jmp     save_commands

; ------------------------------------------------------------------------
; Tells the menu bar where its views and default list are, and puts the
; About window together, not yet on the desktop.
; ------------------------------------------------------------------------
setup_menus:
        lda     #<menu_bar
        sta     the_menu_bar
        lda     #>menu_bar
        sta     the_menu_bar + 1
        lda     #<desktop
        sta     the_desktop
        lda     #>desktop
        sta     the_desktop + 1
        lda     #<window_list
        sta     default_menus
        lda     #>window_list
        sta     default_menus + 1

        lda     #<about
        sta     self
        lda     #>about
        sta     self+1
        jsr     window_init
        lda     #<about_line
        ldx     #>about_line
        jmp     put_in_self

; ------------------------------------------------------------------------
; The program's events (program.s's first): About shows the About window,
; on the desktop again if it was closed.
; ------------------------------------------------------------------------
demo_handle_event:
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
        sta     self+1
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
        sta     target+1
        lda     #<desktop
        sta     self
        lda     #>desktop
        sta     self+1
        jsr     insert
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Draws nothing: the program's views cover it.
; ------------------------------------------------------------------------
view_draw_none:
        rts

; ------------------------------------------------------------------------
; Inserts a view in the group self.
;
; @param A  the view, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
put_in_self:
        sta     target
        stx     target+1
        jmp     insert

; ------------------------------------------------------------------------
; A line's state: when it gets or loses the focus, it is drawn again, as
; it shows a cursor while it has it.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
line_set_state:
        pha
        jsr     view_set_state
        pla
        cmp     #SF_FOCUSED
        bne     @done
        jmp     draw_view
@done:
        rts

; ------------------------------------------------------------------------
; A line's events: a click selects it (the base view's); a character is
; added, DEL takes the last one away; Clear empties it. Keys with C= are
; the system's.
; ------------------------------------------------------------------------
line_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @key
        lda     event + EVENT_COMMAND
        cmp     #CM_CLEAR
        bne     @done
        ldx     #0
        jmp     @store
@key:
        cmp     #EV_KEY_DOWN
        bne     @done
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done

        ldy     #L_LENGTH
        lda     (self),y
        tax
        lda     event + EVENT_CODE
        cmp     #KEY_DELETE
        beq     @delete
        cmp     #' '
        bcc     @done
        cmp     #127
        bcs     @done

        ; Room for it?
        cpx     #L_MAX
        bcs     @taken
        pha
        txa
        clc
        adc     #L_TEXT
        tay
        pla
        sta     (self),y
        inx
        jmp     @store

@delete:
        cpx     #0
        beq     @taken
        dex
@store:
        txa
        ldy     #L_LENGTH
        sta     (self),y
        jsr     draw_view
@taken:
        jmp     clear_event
@done:
        rts

; ------------------------------------------------------------------------
; Draws a line: as much of its text as fits, in white, with a reversed
; cell for the cursor after it while it has the focus; blanks after.
; ------------------------------------------------------------------------
draw_line:
        lda     #0
        sta     buf_at
        ldy     #V_W
        lda     (self),y
        tay
        lda     #' '
        ldx     #COLOR_WHITE
        jsr     buf_fill

        ldy     #L_LENGTH
        lda     (self),y
        beq     @cursor
        tax
        ldy     #L_TEXT
@char:
        lda     (self),y
        sta     buf_code - L_TEXT,y
        iny
        dex
        bne     @char

@cursor:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @write
        ldy     #L_LENGTH
        lda     (self),y
        tax
        lda     #' ' | REVERSED
        sta     buf_code,x
@write:
        ldy     #V_W
        lda     (self),y
        tay
        lda     #0
        tax
        jmp     write_row
