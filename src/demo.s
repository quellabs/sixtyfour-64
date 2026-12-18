; The test screen of step 4 (docs/plan.md, "Step 4"), built as Turbo
; Vision builds a program: the program holds the menu bar in front and the
; desktop behind it; the desktop holds its pattern and three windows, each
; with a line to type on that grows with it.
;
; The windows can be moved, sized, zoomed, closed and brought forward with
; the mouse and the system's C= keys (desktop.s, window.s).

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "window.inc"

        .export demo_start, demo_setup

        .importzp r0, self, target, event
        .import view_handle_event, view_set_state
        .import view_change_bounds, view_valid, view_shutdown
        .import program_class, desktop_class, background_class
        .import window_class, frame_class, window_init
        .import insert, clear_event, draw_view, execute, enable_all_commands
        .import buf_at, buf_fill, buf_text, buf_code, write_row, root_view

; A line's fields, after the view's.
L_LENGTH = VIEW_SIZE            ; 1: the characters typed
L_TEXT   = VIEW_SIZE + 1        ; up to L_MAX of them
L_MAX    = 32

; Declares a line to type on, growing with its window.
.macro LINE ww, text
        VIEW    line_class, 2, 2, ww, 1, SF_VISIBLE, OF_SELECTABLE, EV_MOUSE_DOWN | EV_KEY_DOWN, GF_GROW_HI_X
        .byte   .strlen(text), text
        .res    L_MAX - .strlen(text)
.endmacro

        .segment "DATA"

program:    GROUP program_class, 0, 0, 40, 25, SF_VISIBLE | SF_SELECTED | SF_FOCUSED | SF_MODAL, 0, $FF
menu_bar:   VIEW  menu_bar_class, 0, 0, 40, 1, SF_VISIBLE, 0, 0
desktop:    GROUP desktop_class, 0, 1, 40, 24, SF_VISIBLE, OF_SELECTABLE, $FF
background: VIEW  background_class, 0, 0, 40, 24, SF_VISIBLE, 0, 0

window1:    WINDOW 4, 2, 20, 8, title1, 1, WF_ALL
line1:      LINE   16, "Type here"
window2:    WINDOW 14, 6, 22, 10, title2, 2, WF_ALL
line2:      LINE   18, "Shadows on me"
window3:    WINDOW 2, 12, 18, 8, title3, 3, WF_ALL
line3:      LINE   14, "C=+W closes"

        .segment "RODATA"

line_class:
        .word   draw_line, line_handle_event, line_set_state
        .word   view_change_bounds, view_valid, view_shutdown
menu_bar_class:
        .word   draw_menu_bar, view_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

menu_text:  .byte "File  Edit  View  Window", 0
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
        jsr     enable_all_commands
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
; added, DEL takes the last one away. Keys with C= are the system's.
; ------------------------------------------------------------------------
line_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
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

; ------------------------------------------------------------------------
; Draws the menu bar: reversed cells, blue on light blue, the system
; menu's mark and the menu titles.
; ------------------------------------------------------------------------
draw_menu_bar:
        lda     #0
        sta     buf_at
        lda     #' ' | REVERSED
        ldx     #COLOR_LIGHTBLUE
        ldy     #40
        jsr     buf_fill

        lda     #1
        sta     buf_at
        lda     #CH_SYSTEM | REVERSED
        ldx     #COLOR_LIGHTBLUE
        ldy     #1
        jsr     buf_fill

        lda     #4
        sta     buf_at
        lda     #<menu_text
        sta     r0
        lda     #>menu_text
        sta     r0+1
        lda     #REVERSED
        ldx     #COLOR_LIGHTBLUE
        jsr     buf_text

        lda     #0
        ldx     #0
        ldy     #40
        jmp     write_row
