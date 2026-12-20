; Windows and their frames, as Turbo Vision's TWindow and TFrame.
;
; The frame shows the title and the window's number; an active window's
; frame is double and white, with close and zoom boxes. The mouse moves
; a window by its title and sizes it by its bottom right corner, as an
; outline while the button is held (as on the Mac).

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "rect.inc"
        .include "commands.inc"
        .include "window.inc"

        .export window_init, draw_frame, frame_handle_event, frame_set_state
        .export window_handle_event, window_set_state, for_self

        .importzp r0, r1, self, target, event
        .import call_method, view_draw, view_set_state, view_valid
        .import view_change_bounds, view_shutdown
        .import group_handle_event, group_set_state, group_change_bounds
        .import group_valid, insert, remove, select, clear_event, draw_view
        .import select_next, app_window_closed
        .import get_event, post_command, queue_get, redraw, dirty_count
        .import load_commands, save_commands, redraw_menu_bar
        .import buf_at, buf_fill, buf_code, buf_color, write_row
        .import view_origin, origin_x, origin_y, outline, invert_outline
        .import owner_to_self, mouse_rel, rel_x, rel_y, text_length
        .import field_to_r1

        .segment "RODATA"


        .segment "BSS"

was_active:  .res 1             ; the window was active before the click
press_x:     .res 1             ; where a box was pressed, on the screen
press_y:     .res 1
box_command: .res 1
growing:     .res 1             ; not 0 when the outline sizes the window
grab:        .res 1             ; the column of the title the pointer holds
start_x:     .res 1             ; the window's place when dragging began
start_y:     .res 1
min_y:       .res 1             ; the highest row the title may go to
new_rect:    .res RECT_SIZE     ; a rectangle to give the window
rows:        .res 1             ; the row the frame is drawing
side_code:   .res 1             ; a frame's side, and its colour
side_color:  .res 1
title_len:   .res 1
title_room:  .res 1
ink:         .res 1             ; the title's colour and reversal
reverse:     .res 1
owner_w:     .res 1             ; is_zoomed's
owner_h:     .res 1
zoomed:      .res 1             ; put_boxes'

        .segment "CODE"

; ------------------------------------------------------------------------
; Puts self's frame, the record after the window's, into it.
; ------------------------------------------------------------------------
window_init:
        lda     self
        clc
        adc     #<W_FRAME
        sta     target
        lda     self+1
        adc     #>W_FRAME
        sta     target+1
        jmp     insert

; ------------------------------------------------------------------------
; A window's events (TWindow::handleEvent): its views' first; then ← and
; SHIFT+← go to the next and previous control (Turbo Vision's Tab),
; cmClose and cmZoom for it are done, and the broadcast naming its number
; selects it.
; ------------------------------------------------------------------------
window_handle_event:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_ACTIVE
        sta     was_active
        jsr     group_handle_event

        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        beq     @command
        cmp     #EV_KEY_DOWN
        beq     @key
        cmp     #EV_BROADCAST
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_SELECT_WINDOW_NUM
        bne     @done
        ldy     #W_NUMBER
        lda     (self),y
        beq     @done
        cmp     event + EVENT_INFO
        bne     @done
        jsr     select
        jmp     clear_event

@command:
        jsr     for_self
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_CLOSE
        beq     @close
        cmp     #CM_ZOOM
        beq     @zoom
        rts
@key:
        lda     event + EVENT_CODE
        cmp     #KEY_ARROW
        bne     @done
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        lda     event + EVENT_MODS
        and     #MOD_SHIFT
        jsr     select_next
        jmp     clear_event
@close:
        jsr     clear_event
        jmp     close
@zoom:
        jsr     clear_event
        jmp     zoom
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the command in event is for self: its info is self or 0.
;
; @return Z  set when it is
; ------------------------------------------------------------------------
for_self:
        lda     event + EVENT_INFO
        ora     event + EVENT_INFO + 1
        beq     @done
        lda     event + EVENT_INFO
        cmp     self
        bne     @done
        lda     event + EVENT_INFO + 1
        cmp     self+1
@done:
        rts

; ------------------------------------------------------------------------
; A window's state (TWindow::setState): being selected makes it active
; and loads its command set; being deselected saves the set in force
; into it. The menu bar shows the active window's menus.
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
        txa
        pha
        jsr     switch_commands
        pla
        tax
        lda     #SF_ACTIVE
        jsr     group_set_state
        jmp     redraw_menu_bar
@done:
        rts

; ------------------------------------------------------------------------
; Loads self's command set, or saves into it, if it has one.
;
; @param X  0 to save, else load
; ------------------------------------------------------------------------
switch_commands:
        ldy     #W_COMMANDS
        jsr     field_to_r1
        ora     r1
        beq     @done
        cpx     #0
        beq     @save
        jmp     load_commands
@save:
        jmp     save_commands
@done:
        rts

; ------------------------------------------------------------------------
; Closes self (TWindow::close), if it may be closed and its views agree.
; ------------------------------------------------------------------------
close:
        ldy     #W_FLAGS
        lda     (self),y
        and     #WF_CLOSE
        beq     @done
        lda     #CM_CLOSE
        METHOD  CLASS_VALID
        bcs     @done

        lda     self
        sta     target
        lda     self+1
        sta     target+1
        PUSH_SELF
        jsr     owner_to_self
        jsr     remove
        POP_SELF
        METHOD  CLASS_SHUTDOWN

        ; An application with no window left ends (app.s).
        ldy     #W_OWNER
        lda     (self),y
        beq     @done
        jmp     app_window_closed
@done:
        rts

; ------------------------------------------------------------------------
; Zooms self (TWindow::zoom): to fill its owner, or back to where it was.
; ------------------------------------------------------------------------
zoom:
        ldy     #W_FLAGS
        lda     (self),y
        and     #WF_ZOOM
        beq     @done
        jsr     is_zoomed
        beq     @back

        ; Keep the rectangle, then fill the owner.
        jsr     rect_to_new
        ldx     #RECT_SIZE - 1
        ldy     #W_ZOOM + RECT_SIZE - 1
@keep:
        lda     new_rect,x
        sta     (self),y
        dey
        dex
        bpl     @keep
        jsr     owner_size
        lda     #0
        sta     new_rect + RECT_AX
        sta     new_rect + RECT_AY
        stx     new_rect + RECT_BX
        sty     new_rect + RECT_BY
        jmp     bounds_to_new

@back:
        ldx     #RECT_SIZE - 1
        ldy     #W_ZOOM + RECT_SIZE - 1
@restore:
        lda     (self),y
        sta     new_rect,x
        dey
        dex
        bpl     @restore
        jmp     bounds_to_new
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether self fills its owner.
;
; @return Z  set when it does
; ------------------------------------------------------------------------
is_zoomed:
        jsr     owner_size
        stx     owner_w
        sty     owner_h
        ldy     #V_W
        lda     (self),y
        cmp     owner_w
        bne     @done
        ldy     #V_H
        lda     (self),y
        cmp     owner_h
        bne     @done
        ldy     #V_X
        lda     (self),y
        ldy     #V_Y
        ora     (self),y
@done:
        rts

; ------------------------------------------------------------------------
; Loads the size of self's owner.
;
; @return X  its width
; @return Y  its height
; ------------------------------------------------------------------------
owner_size:
        ldy     #V_OWNER
        jsr     field_to_r1
        ldy     #V_W
        lda     (r1),y
        tax
        ldy     #V_H
        lda     (r1),y
        tay
        rts

; ------------------------------------------------------------------------
; Sets new_rect to self's rectangle in its owner.
; ------------------------------------------------------------------------
rect_to_new:
        ldy     #V_X
        lda     (self),y
        sta     new_rect + RECT_AX
        ldy     #V_W
        clc
        adc     (self),y
        sta     new_rect + RECT_BX
        ldy     #V_Y
        lda     (self),y
        sta     new_rect + RECT_AY
        ldy     #V_H
        clc
        adc     (self),y
        sta     new_rect + RECT_BY
        rts

; ------------------------------------------------------------------------
; Gives self the rectangle new_rect, through its class.
; ------------------------------------------------------------------------
bounds_to_new:
        lda     #<new_rect
        sta     r0
        lda     #>new_rect
        sta     r0+1
        METHOD  CLASS_CHANGE_BOUNDS
        rts

; ------------------------------------------------------------------------
; Adds to one byte of new_rect.
;
; @param A  how much, signed
; @param X  the byte
; ------------------------------------------------------------------------
add_to_new:
        clc
        adc     new_rect,x
        sta     new_rect,x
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
; A frame's events (TFrame::handleEvent): clicks on the boxes, the title
; and the bottom right corner.
; ------------------------------------------------------------------------
frame_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     @done
        jsr     mouse_rel

        ; Kept, as clearing the event overwrites the row.
        lda     event + EVENT_COLUMN
        sta     press_x
        lda     event + EVENT_ROW
        sta     press_y
        jsr     clear_event

        PUSH_SELF
        jsr     owner_to_self
        jsr     frame_click
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Acts on a click on the frame of the window self, at rel_x and rel_y.
; ------------------------------------------------------------------------
frame_click:
        lda     rel_y
        bne     @corner

        ; The top row: a box (only when active), else the title.
        lda     was_active
        beq     @title
        lda     rel_x
        cmp     #1
        bne     @zoom_box
        lda     #WF_CLOSE
        jsr     has_flag
        beq     @title
        lda     #CM_CLOSE
        jmp     track_box
@zoom_box:
        jsr     zoom_column
        cmp     rel_x
        bne     @title
        lda     #WF_ZOOM
        jsr     has_flag
        beq     @title
        lda     #CM_ZOOM
        jmp     track_box
@title:
        lda     #WF_MOVE
        jsr     has_flag
        beq     @done
        lda     #0
        jmp     drag

@corner:
        ldy     #V_H
        lda     (self),y
        sec
        sbc     #1
        cmp     rel_y
        bne     @done
        ldy     #V_W
        lda     (self),y
        sec
        sbc     #1
        cmp     rel_x
        bne     @done
        lda     #WF_GROW
        jsr     has_flag
        beq     @done
        lda     #1
        jmp     drag
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether self has a WF_ flag.
;
; @param A  the flag
; @return Z  clear when it has
; ------------------------------------------------------------------------
has_flag:
        ldy     #W_FLAGS
        and     (self),y
        rts

; ------------------------------------------------------------------------
; @return A  the column of the zoom box in self's frame
; ------------------------------------------------------------------------
zoom_column:
        ldy     #V_W
        lda     (self),y
        sec
        sbc     #2
        rts

; ------------------------------------------------------------------------
; Waits for the button to be let go; if over the pressed box (press_x,
; press_y), posts the command.
;
; @param A  the command
; ------------------------------------------------------------------------
track_box:
        sta     box_command
@event:
        jsr     queue_get
        bcs     @event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_UP
        bne     @event
        lda     event + EVENT_COLUMN
        cmp     press_x
        bne     @done
        lda     event + EVENT_ROW
        cmp     press_y
        bne     @done

        lda     box_command
        jmp     post_command
@done:
        rts

; ------------------------------------------------------------------------
; Drags self's outline until the button is let go, then gives the window
; the outline's place and size.
;
; @param A  0 to move, 1 to size
; ------------------------------------------------------------------------
drag:
        sta     growing

        ; Pending drawing first, so it cannot overwrite the inverted outline.
        lda     dirty_count
        beq     @drawn
        jsr     redraw
@drawn:
        jsr     drag_limits
        lda     press_x
        sec
        sbc     start_x
        sta     grab
        jsr     outline_on_self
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
        jmp     drop

; ------------------------------------------------------------------------
; Sets start_x and start_y to self's place on the screen, and min_y to
; its owner's top row there.
; ------------------------------------------------------------------------
drag_limits:
        PUSH_SELF
        jsr     owner_to_self
        jsr     view_origin
        lda     origin_y
        sta     min_y
        POP_SELF
        jsr     view_origin
        lda     origin_x
        sta     start_x
        lda     origin_y
        sta     start_y
        rts

; ------------------------------------------------------------------------
; Sets outline to self's rectangle on the screen.
; ------------------------------------------------------------------------
outline_on_self:
        lda     start_x
        sta     outline + RECT_AX
        ldy     #V_W
        clc
        adc     (self),y
        sta     outline + RECT_BX
        lda     start_y
        sta     outline + RECT_AY
        ldy     #V_H
        clc
        adc     (self),y
        sta     outline + RECT_BY
        rts

; ------------------------------------------------------------------------
; Moves the outline with the pointer, keeping the title row inside the
; owner and the size at least the smallest window's.
; ------------------------------------------------------------------------
follow:
        jsr     invert_outline
        lda     growing
        bne     @size

        lda     event + EVENT_ROW
        cmp     min_y
        bcs     @row
        lda     min_y
@row:
        sta     outline + RECT_AY
        ldy     #V_H
        clc
        adc     (self),y
        sta     outline + RECT_BY
        lda     event + EVENT_COLUMN
        sec
        sbc     grab
        sta     outline + RECT_AX
        ldy     #V_W
        clc
        adc     (self),y
        sta     outline + RECT_BX
        jmp     invert_outline

@size:
        ; The corner just past the pointer.
        ldx     event + EVENT_COLUMN
        inx
        txa
        sec
        sbc     outline + RECT_AX
        cmp     #WINDOW_MIN_W
        bcs     @width
        lda     #WINDOW_MIN_W
@width:
        clc
        adc     outline + RECT_AX
        sta     outline + RECT_BX
        ldx     event + EVENT_ROW
        inx
        txa
        sec
        sbc     outline + RECT_AY
        cmp     #WINDOW_MIN_H
        bcs     @height
        lda     #WINDOW_MIN_H
@height:
        clc
        adc     outline + RECT_AY
        sta     outline + RECT_BY
        jmp     invert_outline

; ------------------------------------------------------------------------
; Gives self the outline's place and size, in its owner.
; ------------------------------------------------------------------------
drop:
        jsr     rect_to_new

        ldx     #RECT_AX
        lda     outline + RECT_AX
        sec
        sbc     start_x
        jsr     add_to_new
        ldx     #RECT_AY
        lda     outline + RECT_AY
        sec
        sbc     start_y
        jsr     add_to_new

        ; The far corner from the outline's size.
        lda     outline + RECT_BX
        sec
        sbc     outline + RECT_AX
        clc
        adc     new_rect + RECT_AX
        sta     new_rect + RECT_BX
        lda     outline + RECT_BY
        sec
        sbc     outline + RECT_AY
        clc
        adc     new_rect + RECT_AY
        sta     new_rect + RECT_BY
        jmp     bounds_to_new

; ------------------------------------------------------------------------
; Draws a frame: double white lines when active, else single light blue.
; ------------------------------------------------------------------------
draw_frame:
        jsr     frame_top
        jsr     frame_sides
        jmp     frame_bottom

; ------------------------------------------------------------------------
; Puts the single-line sizing corner (TFrame's drag icon) in the draw
; buffer, if the window can be sized.
; ------------------------------------------------------------------------
put_grip:
        jsr     window_to_r0
        ldy     #W_FLAGS
        lda     (r0),y
        and     #WF_GROW
        beq     @done
        jsr     width
        dey
        lda     #CH_BOTTOMRIGHT
        sta     buf_code,y
@done:
        rts

; ------------------------------------------------------------------------
; Points r0 at the frame's window, its owner.
; ------------------------------------------------------------------------
window_to_r0:
        ldy     #V_OWNER
        lda     (self),y
        sta     r0
        iny
        lda     (self),y
        sta     r0+1
        rts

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
; Draws a frame's top row: line, title, number and, when active, boxes.
; ------------------------------------------------------------------------
frame_top:
        lda     #0
        sta     buf_at
        jsr     is_active
        beq     @inactive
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
        sta     reverse
        stx     ink

        jsr     window_to_r0
        jsr     put_title
        jsr     put_number
        jsr     is_active
        beq     @write
        jsr     put_boxes
@write:
        lda     #0
        sta     rows
        jmp     write_whole_row

; ------------------------------------------------------------------------
; Puts the title of the window r0 in the draw buffer from column 3, cut
; to the width less 8 so it ends before the number.
; ------------------------------------------------------------------------
put_title:
        ldy     #W_TITLE
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1+1
        jsr     text_length
        sta     title_len
        jsr     width
        tya
        sec
        sbc     #8
        bcc     @done
        beq     @done
        sta     title_room
        cmp     title_len
        bcs     @fits
        sta     title_len
@fits:
        ldx     #3
        ldy     #0
@char:
        cpy     title_len
        beq     @done
        lda     (r1),y
        ora     reverse
        sta     buf_code,x
        lda     ink
        sta     buf_color,x
        inx
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Puts the number of the window r0, if it has one, 4 before the end.
; ------------------------------------------------------------------------
put_number:
        ldy     #W_NUMBER
        lda     (r0),y
        beq     @done
        clc
        adc     #'0'
        pha
        jsr     width
        tya
        sec
        sbc     #4
        tax
        pla
        sta     buf_code,x
        lda     ink
        sta     buf_color,x
@done:
        rts

; ------------------------------------------------------------------------
; Puts the close and zoom boxes of the window r0 in the draw buffer, as
; its flags allow; the zoom box shows whether it fills its owner.
; ------------------------------------------------------------------------
put_boxes:
        ldy     #W_FLAGS
        lda     (r0),y
        and     #WF_CLOSE
        beq     @zoom
        lda     #CH_CLOSE
        sta     buf_code + 1

@zoom:
        ldy     #W_FLAGS
        lda     (r0),y
        and     #WF_ZOOM
        beq     @done
        PUSH_SELF
        lda     r0
        sta     self
        lda     r0+1
        sta     self+1
        jsr     is_zoomed
        sta     zoomed                  ; 0 when it fills its owner
        jsr     zoom_column
        tax
        POP_SELF
        lda     #CH_ZOOM
        ldy     zoomed
        bne     @box
        lda     #CH_UNZOOM
@box:
        sta     buf_code,x
@done:
        rts

; ------------------------------------------------------------------------
; Draws a frame's sides on every row but the top and bottom.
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
        sta     side_code
        stx     side_color

        lda     #0
        sta     buf_at
        lda     side_code
        ldx     side_color
        ldy     #1
        jsr     buf_fill
        jsr     width
        dey
        dey
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
        jsr     buf_fill
        lda     side_code
        ldx     side_color
        ldy     #1
        jsr     buf_fill

        lda     #1
        sta     rows
@row:
        lda     rows
        clc
        adc     #1
        ldy     #V_H
        cmp     (self),y
        bcs     @done
        jsr     write_whole_row
        inc     rows
        jmp     @row
@done:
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
        jsr     put_grip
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
        ; fall through

; ------------------------------------------------------------------------
; Writes the draw buffer across row rows of self.
; ------------------------------------------------------------------------
write_whole_row:
        jsr     width
        lda     #0
        ldx     rows
        jmp     write_row

; ------------------------------------------------------------------------
; Puts a light blue line across self's width in the draw buffer.
;
; @param A  the left end
; @param X  the middle
; @param Y  the right end
; ------------------------------------------------------------------------
buf_line:
        sty     side_code               ; borrowed for the right end
        stx     side_color              ; and the middle
        ldx     #COLOR_LIGHTBLUE
        ldy     #1
        jsr     buf_fill
        jsr     width
        dey
        dey
        lda     side_color
        ldx     #COLOR_LIGHTBLUE
        jsr     buf_fill
        lda     side_code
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
