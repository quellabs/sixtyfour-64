; The test screen of step 3 (docs/plan.md, "Step 3"), built as Turbo
; Vision builds a program: a program group holding the menu bar in front
; and the desktop behind it; the desktop holding its pattern and three
; windows; each window a group holding its frame and a line to type on.
;
; A click on a window brings it to the front and makes it active; its
; title dragged moves it, as an outline (as on the Mac). Keys go down the
; chain of focused views to the active window's line. C=+<- is turned
; into the command cmNext, which the desktop takes to bring the window at
; the back to the front.
;
; Step 4 makes the windows real ones, with their keys and boxes.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "rect.inc"
        .include "commands.inc"

        .export demo_start, demo_setup

        .importzp r0, self, target, event
        .import call_method, view_draw, view_handle_event, view_set_state
        .import view_change_bounds, view_valid, view_shutdown
        .import group_handle_event, group_set_state, group_valid, group_class
        .import insert, select, clear_event, draw_view, move_to
        .import get_event, put_event, execute, enable_all_commands
        .import buf_at, buf_fill, buf_text, buf_code, buf_color, write_row
        .import view_origin, origin_x, origin_y
        .import queue_get, redraw, dirty_count, root_view, outline, invert_outline

; A window's fields, after the group's.
W_TITLE = GROUP_SIZE            ; 2: its title

; A line's fields, after the view's.
L_LENGTH = VIEW_SIZE            ; 1: the characters typed
L_TEXT   = VIEW_SIZE + 1        ; up to L_MAX of them
L_MAX    = 16

WINDOW_OPTIONS = OF_SELECTABLE | OF_TOP_SELECT | OF_FIRST_CLICK
WINDOW_EVENTS  = EV_MOUSE_DOWN | EV_KEY_DOWN | EV_COMMAND | EV_BROADCAST

; Declares a window, its frame and its line.
.macro WINDOW name, xx, yy, ww, hh, title, text
name:
        GROUP   window_class, xx, yy, ww, hh, SF_VISIBLE | SF_SHADOW, WINDOW_OPTIONS, WINDOW_EVENTS
        .word   title
.ident(.concat(.string(name), "_frame")):
        VIEW    frame_class, 0, 0, ww, hh, SF_VISIBLE, 0, EV_MOUSE_DOWN
.ident(.concat(.string(name), "_line")):
        VIEW    line_class, 2, 2, ww - 4, 1, SF_VISIBLE, OF_SELECTABLE, EV_MOUSE_DOWN | EV_KEY_DOWN
        .byte   .strlen(text), text
        .res    L_MAX - .strlen(text)
.endmacro

        .segment "DATA"

program:    GROUP program_class, 0, 0, 40, 25, SF_VISIBLE | SF_SELECTED | SF_FOCUSED | SF_MODAL, 0, $FF
menu_bar:   VIEW  menu_bar_class, 0, 0, 40, 1, SF_VISIBLE, 0, 0
desktop:    GROUP desktop_class, 0, 1, 40, 24, SF_VISIBLE, OF_SELECTABLE, $FF
background: VIEW  background_class, 0, 0, 40, 24, SF_VISIBLE, 0, 0

            WINDOW window1, 4, 2, 20, 8, title1, "Type here"
            WINDOW window2, 14, 6, 22, 10, title2, "Shadows on me"
            WINDOW window3, 2, 12, 18, 8, title3, "C=+<- next"

        .segment "RODATA"

program_class:
        .word   view_draw, program_handle_event, group_set_state
        .word   view_change_bounds, group_valid, view_shutdown
desktop_class:
        .word   view_draw, desktop_handle_event, group_set_state
        .word   view_change_bounds, group_valid, view_shutdown
window_class:
        .word   view_draw, group_handle_event, window_set_state
        .word   view_change_bounds, group_valid, view_shutdown
frame_class:
        .word   draw_frame, frame_handle_event, frame_set_state
        .word   view_change_bounds, view_valid, view_shutdown
line_class:
        .word   draw_line, line_handle_event, line_set_state
        .word   view_change_bounds, view_valid, view_shutdown
menu_bar_class:
        .word   draw_menu_bar, view_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown
background_class:
        .word   draw_background, view_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

menu_text:  .byte "File  Edit  View  Window", 0
title1:     .byte " Window one ", 0
title2:     .byte " Window two ", 0
title3:     .byte " Window three ", 0

        .segment "BSS"

rows:        .res 1             ; the row a draw routine is at
frame_code:  .res 1             ; a frame's side, and its colour
frame_color: .res 1
grab:        .res 1             ; the column of the title the pointer holds
start_x:     .res 1             ; the window's place when dragging began
start_y:     .res 1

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

        ; Each window's frame at the back, its line in front.
        lda     #<window1
        ldx     #>window1
        jsr     put_window
        lda     #<window2
        ldx     #>window2
        jsr     put_window
        lda     #<window3
        ldx     #>window3
        jsr     put_window

        ; The desktop: its pattern at the back, then the windows, the
        ; last one in front and active.
        lda     #<desktop
        sta     self
        lda     #>desktop
        sta     self+1
        lda     #<background
        ldx     #>background
        jsr     put_in_self
        lda     #<window3
        ldx     #>window3
        jsr     put_in_self
        lda     #<window2
        ldx     #>window2
        jsr     put_in_self
        lda     #<window1
        ldx     #>window1
        jsr     put_in_self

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
; Puts a window's frame and line in it. The line follows the frame in
; memory, the frame the window.
;
; @param A  the window, low byte
; @param X  its high byte
; ------------------------------------------------------------------------
put_window:
        sta     self
        stx     self+1
        clc
        adc     #GROUP_SIZE + 2
        tay
        txa
        adc     #0
        tax
        tya
        pha
        txa
        pha
        tya
        jsr     put_in_self                 ; the frame

        pla
        tax
        pla
        clc
        adc     #VIEW_SIZE
        bcc     :+
        inx
:       jmp     put_in_self                 ; the line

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
; The program's events: its views' first; then C=+<- becomes cmNext.
; ------------------------------------------------------------------------
program_handle_event:
        jsr     group_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @done
        lda     event + EVENT_CODE
        cmp     #KEY_ARROW
        bne     @done
        lda     event + EVENT_MODS
        and     #MOD_CBM
        beq     @done

        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     #CM_NEXT
        sta     event + EVENT_COMMAND
        jsr     put_event
        jmp     clear_event
@done:
        rts

; ------------------------------------------------------------------------
; The desktop's events: its views' first; then cmNext brings the window
; at the back to the front.
; ------------------------------------------------------------------------
desktop_handle_event:
        jsr     group_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_NEXT
        bne     @done

        ; The last view that can be selected.
        lda     #0
        sta     r0
        sta     r0+1
        ldy     #G_FIRST
        lda     (self),y
        sta     target
        iny
        lda     (self),y
        sta     target+1
@view:
        lda     target
        ora     target+1
        beq     @found
        ldy     #V_OPTIONS
        lda     (target),y
        and     #OF_SELECTABLE
        beq     @next
        lda     target
        sta     r0
        lda     target+1
        sta     r0+1
@next:
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y
        sta     target+1
        stx     target
        jmp     @view

@found:
        jsr     clear_event
        lda     r0
        ora     r0+1
        beq     @done
        PUSH_SELF
        lda     r0
        sta     self
        lda     r0+1
        sta     self+1
        jsr     select
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; A window's state (TWindow::setState): being selected makes it active,
; and so its frame and line.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
window_set_state:
        pha
        jsr     group_set_state
        pla
        cmp     #SF_SELECTED
        bne     @done
        lda     #SF_ACTIVE
        jmp     group_set_state
@done:
        rts

; ------------------------------------------------------------------------
; A frame's state: when it becomes active or not, it is drawn again.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
frame_set_state:
        pha
        jsr     view_set_state
        pla
        cmp     #SF_ACTIVE
        bne     @done
        jmp     draw_view
@done:
        rts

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
; A frame's events: the left button down on its top row drags the window.
; ------------------------------------------------------------------------
frame_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     @done
        jsr     view_origin
        lda     event + EVENT_ROW
        cmp     origin_y
        bne     @done
        jsr     clear_event

        PUSH_SELF
        ldy     #V_OWNER
        lda     (self),y
        tax
        iny
        lda     (self),y
        sta     self+1
        stx     self
        jsr     drag
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Drags the window self by its title until the button is let go: an
; outline follows the pointer, and the window moves there at the end.
; ------------------------------------------------------------------------
drag:
        ; What waits is drawn first, so the outline goes on the screen
        ; as it will stay.
        lda     dirty_count
        beq     @drawn
        PUSH_SELF
        jsr     redraw
        POP_SELF
@drawn:
        jsr     view_origin
        lda     origin_x
        sta     start_x
        lda     origin_y
        sta     start_y
        lda     event + EVENT_COLUMN
        sec
        sbc     origin_x
        sta     grab
        lda     origin_x
        ldx     origin_y
        jsr     set_outline
        jsr     invert_outline

@event:
        jsr     queue_get
        bcs     @event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_UP
        beq     @drop
        cmp     #EV_MOUSE_MOVE
        bne     @event
        jsr     follow
        jmp     @event

@drop:
        jsr     invert_outline
        ldy     #V_X
        lda     (self),y
        clc
        adc     outline + RECT_AX
        sec
        sbc     start_x
        pha
        ldy     #V_Y
        lda     (self),y
        clc
        adc     outline + RECT_AY
        sec
        sbc     start_y
        tax
        pla
        jmp     move_to

; ------------------------------------------------------------------------
; Moves the outline to where the pointer puts the window, keeping its top
; row below the menu bar.
; ------------------------------------------------------------------------
follow:
        lda     event + EVENT_ROW
        bne     @row
        lda     #1
@row:
        tax
        lda     event + EVENT_COLUMN
        sec
        sbc     grab
        cmp     outline + RECT_AX
        bne     @move
        cpx     outline + RECT_AY
        beq     @done
@move:
        pha
        txa
        pha
        jsr     invert_outline
        pla
        tax
        pla
        jsr     set_outline
        jmp     invert_outline
@done:
        rts

; ------------------------------------------------------------------------
; Sets outline to self's size at a place on the screen.
;
; @param A  its column
; @param X  its row
; ------------------------------------------------------------------------
set_outline:
        sta     outline + RECT_AX
        clc
        ldy     #V_W
        adc     (self),y
        sta     outline + RECT_BX
        txa
        sta     outline + RECT_AY
        clc
        ldy     #V_H
        adc     (self),y
        sta     outline + RECT_BY
        rts

; ------------------------------------------------------------------------
; A line's events: a click selects it (the base view's); a character is
; added, DEL takes the last one away.
; ------------------------------------------------------------------------
line_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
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

        ; Room for it, and for the cursor after it?
        pha
        txa
        clc
        adc     #2
        ldy     #V_W
        cmp     (self),y
        pla
        bcs     @taken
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
; Draws a line: its text in white, a reversed cell for the cursor while
; it has the focus, blanks after.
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
        lda     #0
        sta     rows
        jmp     write_whole_row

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

; ------------------------------------------------------------------------
; Draws the desktop's background: its pattern in every cell.
; ------------------------------------------------------------------------
draw_background:
        lda     #0
        sta     buf_at
        jsr     width
        lda     #CH_DESKTOP
        ldx     #COLOR_LIGHTBLUE
        jsr     buf_fill

        lda     #0
        sta     rows
@row:
        jsr     write_whole_row
        inc     rows
        lda     rows
        ldy     #V_H
        cmp     (self),y
        bne     @row
        rts

; ------------------------------------------------------------------------
; Writes the draw buffer across row rows of self.
; ------------------------------------------------------------------------
write_whole_row:
        jsr     width
        lda     #0
        ldx     rows
        jmp     write_row

; ------------------------------------------------------------------------
; Draws a window's frame: the active one with double white lines and the
; title reversed in white, the others with single light blue lines.
; ------------------------------------------------------------------------
draw_frame:
        jsr     frame_top
        jsr     frame_sides
        jmp     frame_bottom

; ------------------------------------------------------------------------
; Tells whether self is active.
;
; @return Z  clear when it is
; ------------------------------------------------------------------------
is_active:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_ACTIVE
        rts

; ------------------------------------------------------------------------
; Draws a frame's top row, with its window's title from the third column.
; ------------------------------------------------------------------------
frame_top:
        lda     #0
        sta     buf_at
        jsr     is_active
        beq     @inactive

        ; A double white line, the title reversed in it.
        lda     #CH_DTOPLEFT
        ldx     #CH_DHLINE
        ldy     #CH_DTOPRIGHT
        jsr     buf_line
        jsr     recolor_white
        lda     #REVERSED
        ldx     #COLOR_WHITE
        jmp     @title

@inactive:
        lda     #CH_TOPLEFT
        ldx     #CH_HLINE
        ldy     #CH_TOPRIGHT
        jsr     buf_line
        lda     #0
        ldx     #COLOR_LIGHTBLUE

@title:
        ; The reversal and the colour, kept while the title is found.
        pha
        txa
        pha
        lda     #2
        sta     buf_at
        jsr     point_r0_at_title
        pla
        tax
        pla
        jsr     buf_text

        lda     #0
        sta     rows
        jmp     write_whole_row

; ------------------------------------------------------------------------
; Points r0 at the title of self's window, its owner.
; ------------------------------------------------------------------------
point_r0_at_title:
        ldy     #V_OWNER
        lda     (self),y
        sta     r0
        iny
        lda     (self),y
        sta     r0+1
        ldy     #W_TITLE
        lda     (r0),y
        tax
        iny
        lda     (r0),y
        sta     r0+1
        stx     r0
        rts

; ------------------------------------------------------------------------
; Draws a frame's sides on every row but the top and bottom ones, with
; blank cells between.
; ------------------------------------------------------------------------
frame_sides:
        jsr     is_active
        bne     @active
        lda     #CH_VLINE
        ldx     #COLOR_LIGHTBLUE
        bne     @set
@active:
        lda     #CH_DVLINE
        ldx     #COLOR_WHITE
@set:
        sta     frame_code
        stx     frame_color

        ; One row's cells: side, blanks, side.
        lda     #0
        sta     buf_at
        lda     frame_code
        ldx     frame_color
        ldy     #1
        jsr     buf_fill
        jsr     width
        dey
        dey
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
        jsr     buf_fill
        lda     frame_code
        ldx     frame_color
        ldy     #1
        jsr     buf_fill

        lda     #1
        sta     rows
@row:
        jsr     write_whole_row
        inc     rows
        lda     rows
        clc
        adc     #1
        ldy     #V_H
        cmp     (self),y
        bne     @row
        rts

; ------------------------------------------------------------------------
; Draws a frame's bottom row.
; ------------------------------------------------------------------------
frame_bottom:
        lda     #0
        sta     buf_at
        jsr     is_active
        beq     @inactive
        lda     #CH_DBOTTOMLEFT
        ldx     #CH_DHLINE
        ldy     #CH_DBOTTOMRIGHT
        jsr     buf_line
        jsr     recolor_white
        jmp     @write
@inactive:
        lda     #CH_BOTTOMLEFT
        ldx     #CH_HLINE
        ldy     #CH_BOTTOMRIGHT
        jsr     buf_line
@write:
        ldy     #V_H
        lda     (self),y
        sec
        sbc     #1
        sta     rows
        jmp     write_whole_row

; ------------------------------------------------------------------------
; Puts a line across self's width in the draw buffer, in light blue: a
; left end, the middle, a right end.
;
; @param A  the left end
; @param X  the middle
; @param Y  the right end
; ------------------------------------------------------------------------
buf_line:
        sty     frame_code              ; borrowed: the right end
        stx     frame_color             ; borrowed: the middle
        ldx     #COLOR_LIGHTBLUE
        ldy     #1
        jsr     buf_fill
        jsr     width
        dey
        dey
        lda     frame_color
        ldx     #COLOR_LIGHTBLUE
        jsr     buf_fill
        lda     frame_code
        ldx     #COLOR_LIGHTBLUE
        ldy     #1
        jmp     buf_fill

; ------------------------------------------------------------------------
; Makes every cell of the draw buffer across self's width white.
; ------------------------------------------------------------------------
recolor_white:
        jsr     width
        dey
        lda     #COLOR_WHITE
@cell:
        sta     buf_color,y
        dey
        bpl     @cell
        rts

; ------------------------------------------------------------------------
; Loads self's width.
;
; @return Y  the width
; ------------------------------------------------------------------------
width:
        ldy     #V_W
        lda     (self),y
        tay
        rts
