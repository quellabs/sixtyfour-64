; The test screen of step 2 (docs/plan.md, "Step 2"): a menu bar, the
; desktop's pattern and three overlapping windows with drop shadows, all
; drawn through the views and the cutting in draw.s. The front window
; moves with the cursor keys, or by dragging its title bar with the mouse:
; as on the Mac, an outline follows the pointer and the window is drawn
; again where the button is let go. The parts it leaves and enters are
; drawn again.
;
; The views here are plain records with a draw routine each; step 3 makes
; them real views, and step 4 real windows.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "rect.inc"

        .export demo_start, move_window, move_x, move_y, window1, root

        .importzp r0, self, event
        .import queue_get, buf_at, buf_fill, buf_text, write_row
        .import view_area, area_rect, paint, full_paint_area
        .import mark_dirty, redraw, root_view, buf_color
        .import outline, invert_outline

; A window's own fields, after the view's.
W_TITLE = VIEW_SIZE             ; 2: its title
W_TEXT  = VIEW_SIZE + 2         ; 2: a line of text inside

        .segment "DATA"

root:       VIEW 0, 0, 0, 0, 0, 0, 40, 25, SF_VISIBLE, OF_GROUP
            .word menu_bar
menu_bar:   VIEW menu_bar_class, root, window1, 0, 0, 0, 40, 1, SF_VISIBLE, 0
window1:    VIEW window_class, root, window2, menu_bar, 4, 3, 20, 8, SF_VISIBLE | SF_SHADOW | SF_ACTIVE, 0
            .word title1, text1
window2:    VIEW window_class, root, window3, window1, 14, 7, 22, 10, SF_VISIBLE | SF_SHADOW, 0
            .word title2, text2
window3:    VIEW window_class, root, desktop, window2, 2, 13, 18, 8, SF_VISIBLE | SF_SHADOW, 0
            .word title3, text3
desktop:    VIEW desktop_class, root, 0, window3, 0, 1, 40, 24, SF_VISIBLE, 0

        .segment "RODATA"

menu_bar_class: .word draw_menu_bar
window_class:   .word draw_window
desktop_class:  .word draw_desktop

menu_text:  .byte "File  Edit  View  Window", 0
title1:     .byte " Window one ", 0
title2:     .byte " Window two ", 0
title3:     .byte " Window three ", 0
text1:      .byte "Drag my title", 0
text2:      .byte "Shadows on me", 0
text3:      .byte "Behind both", 0

        .segment "BSS"

rows:        .res 1             ; the row a draw routine is at
frame_code:  .res 1             ; a window's side, and its colour
frame_color: .res 1
move_x:      .res 1             ; move_window's arguments
move_y:      .res 1
dragging:    .res 1             ; not 0 while the title bar is dragged
grab:        .res 1             ; the column in it the pointer holds

        .segment "CODE"

; ------------------------------------------------------------------------
; Draws the screen, then moves the front window as the mouse drags it or
; the cursor keys push it. Never returns.
; ------------------------------------------------------------------------
demo_start:
        lda     #<root
        sta     root_view
        sta     self
        lda     #>root
        sta     root_view+1
        sta     self+1
        jsr     full_paint_area
        jsr     paint

@wait:
        jsr     queue_get
        bcs     @wait
        jsr     handle_event
        jmp     @wait

; ------------------------------------------------------------------------
; Acts on the event in event.
; ------------------------------------------------------------------------
handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     :+
        jmp     on_key
:       cmp     #EV_BUTTON_DOWN
        beq     on_press
        cmp     #EV_MOUSE_MOVE
        beq     on_drag
        cmp     #EV_BUTTON_UP
        beq     on_release
        rts

; ------------------------------------------------------------------------
; Starts dragging when the left button goes down on the front window's
; top row.
; ------------------------------------------------------------------------
on_press:
        lda     event + EVENT_BUTTONS
        and     #BUTTON_LEFT
        beq     @done
        lda     event + EVENT_ROW
        cmp     window1 + V_Y
        bne     @done

        ; Inside its columns? grab is the column within it.
        lda     event + EVENT_COLUMN
        sec
        sbc     window1 + V_X
        cmp     window1 + V_W
        bcs     @done
        sta     grab
        lda     #1
        sta     dragging

        ; The outline starts on the window.
        lda     window1 + V_X
        ldx     window1 + V_Y
        jsr     set_outline
        jmp     invert_outline
@done:
        rts

; ------------------------------------------------------------------------
; Sets outline to the front window's size at a place.
;
; @param A  its column
; @param X  its row
; ------------------------------------------------------------------------
set_outline:
        sta     outline + RECT_AX
        clc
        adc     window1 + V_W
        sta     outline + RECT_BX
        txa
        sta     outline + RECT_AY
        clc
        adc     window1 + V_H
        sta     outline + RECT_BY
        rts

; ------------------------------------------------------------------------
; Moves the outline with the pointer while the title bar is dragged,
; keeping its top row below the menu bar.
; ------------------------------------------------------------------------
on_drag:
        lda     dragging
        beq     @done

        ; Where the pointer would put the window.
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
; Ends dragging: takes the outline away and moves the window to it.
; ------------------------------------------------------------------------
on_release:
        lda     dragging
        beq     @done
        lda     #0
        sta     dragging
        jsr     invert_outline

        lda     outline + RECT_AX
        sec
        sbc     window1 + V_X
        sta     move_x
        lda     outline + RECT_AY
        sec
        sbc     window1 + V_Y
        sta     move_y
        ora     move_x
        beq     @done
        jmp     move_window
@done:
        rts

; ------------------------------------------------------------------------
; Moves the front window a cell with the cursor keys, but not onto the
; menu bar.
; ------------------------------------------------------------------------
on_key:
        lda     event + EVENT_CODE
        ldx     #0
        ldy     #0
        cmp     #KEY_LEFT
        bne     :+
        dex
:       cmp     #KEY_RIGHT
        bne     :+
        inx
:       cmp     #KEY_UP
        bne     :+
        lda     window1 + V_Y
        cmp     #2
        bcc     :+
        dey
:       lda     event + EVENT_CODE
        cmp     #KEY_DOWN
        bne     :+
        iny
:       txa
        bne     @move
        tya
        beq     @done
@move:
        stx     move_x
        sty     move_y
        jmp     move_window
@done:
        rts

; ------------------------------------------------------------------------
; Moves the front window by move_x and move_y, and draws again the cells
; it leaves and the cells it comes to.
; ------------------------------------------------------------------------
move_window:
        jsr     point_at_window1
        jsr     mark_window

        jsr     point_at_window1
        ldy     #V_X
        lda     (self),y
        clc
        adc     move_x
        sta     (self),y
        ldy     #V_Y
        lda     (self),y
        clc
        adc     move_y
        sta     (self),y

        jsr     mark_window
        jmp     redraw

; ------------------------------------------------------------------------
; Points self at the front window.
; ------------------------------------------------------------------------
point_at_window1:
        lda     #<window1
        sta     self
        lda     #>window1
        sta     self+1
        rts

; ------------------------------------------------------------------------
; Marks the cells self and its shadow cover to be drawn again.
; ------------------------------------------------------------------------
mark_window:
        jsr     view_area
        lda     #<area_rect
        sta     r0
        lda     #>area_rect
        sta     r0+1
        jmp     mark_dirty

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
; Draws the desktop: its pattern in every cell.
; ------------------------------------------------------------------------
draw_desktop:
        lda     #0
        sta     buf_at
        ldy     #V_W
        lda     (self),y
        tay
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
        ldy     #V_W
        lda     (self),y
        tay
        lda     #0
        ldx     rows
        jmp     write_row

; ------------------------------------------------------------------------
; Draws a window: the active one with a double white frame and its title
; reversed in white, the others with single light blue lines; and a line
; of text.
; ------------------------------------------------------------------------
draw_window:
        jsr     window_top
        jsr     window_sides
        jsr     window_bottom

        ; The text, two rows down.
        lda     #0
        sta     buf_at
        ldy     #W_TEXT
        jsr     point_r0_at_field
        lda     #0
        ldx     #COLOR_WHITE
        jsr     buf_text
        ldy     buf_at
        lda     #2
        ldx     #2
        jmp     write_row

; ------------------------------------------------------------------------
; Points r0 at the text a field of self points to.
;
; @param Y  the field
; ------------------------------------------------------------------------
point_r0_at_field:
        lda     (self),y
        sta     r0
        iny
        lda     (self),y
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; Tells whether self is the active window.
;
; @return Z  clear when it is
; ------------------------------------------------------------------------
is_active:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_ACTIVE
        rts

; ------------------------------------------------------------------------
; Draws a window's top row, with its title from the third column.
; ------------------------------------------------------------------------
window_top:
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
        pha
        lda     #2
        sta     buf_at
        ldy     #W_TITLE
        jsr     point_r0_at_field
        pla
        jsr     buf_text

        lda     #0
        sta     rows
        jmp     write_whole_row

; ------------------------------------------------------------------------
; Draws a window's sides on every row but the top and bottom ones, with
; blank cells between.
; ------------------------------------------------------------------------
window_sides:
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
; Draws a window's bottom row.
; ------------------------------------------------------------------------
window_bottom:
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
