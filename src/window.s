; Windows and their frames (docs/plan.md, "Step 4"), as Turbo Vision's
; TWindow and TFrame.
;
; The frame shows the title, centred, and the window's number; an active
; window's frame is double and white, with a close box at its top left and
; a zoom box at its top right. With the mouse: the close and zoom boxes,
; the title to move the window and the bottom right corner to size it,
; both as an outline while the button is held (as on the Mac). With the
; keys (cmResize): the cursor keys move it, C= with them sizes it, RETURN
; keeps it so and RUN/STOP puts it back.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "rect.inc"
        .include "commands.inc"
        .include "window.inc"

        .export window_class, frame_class, window_init

        .importzp r0, r1, self, target, event
        .import call_method, view_draw, view_set_state, view_valid
        .import view_change_bounds, view_shutdown
        .import group_handle_event, group_set_state, group_change_bounds
        .import group_valid, insert, remove, select, clear_event, draw_view
        .import get_event, put_event, queue_get, redraw, dirty_count
        .import buf_at, buf_fill, buf_code, buf_color, write_row
        .import view_origin, origin_x, origin_y, outline, invert_outline

        .segment "RODATA"

window_class:
        .word   view_draw, window_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown
frame_class:
        .word   draw_frame, frame_handle_event, frame_set_state
        .word   view_change_bounds, view_valid, view_shutdown

        .segment "BSS"

was_active:  .res 1             ; the window was active before the click
rel_x:       .res 1             ; the click, in the frame
rel_y:       .res 1
press_x:     .res 1             ; where a box was pressed, on the screen
press_y:     .res 1
box_command: .res 1
growing:     .res 1             ; not 0 when the outline sizes the window
grab:        .res 1             ; the column of the title the pointer holds
start_x:     .res 1             ; the window's place when dragging began
start_y:     .res 1
min_y:       .res 1             ; the highest row the title may go to
new_rect:    .res RECT_SIZE     ; a rectangle to give the window
saved_rect:  .res RECT_SIZE     ; its rectangle when keyboard sizing began
step_x:      .res 1             ; a cursor key's step
step_y:      .res 1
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
; A window's events (TWindow::handleEvent): its views' first; then the
; commands for it (cmClose, cmZoom, cmResize, with it or 0 as the info),
; and the broadcast that names its number.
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
        cmp     #CM_RESIZE
        bne     @done
        jsr     clear_event
        jmp     key_drag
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
; A window's state (TWindow::setState): being selected makes it active,
; and so its frame and views.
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
; Closes self (TWindow::close), if it may be closed and its views agree:
; it leaves its owner, which makes another window current.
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
@done:
        rts

; ------------------------------------------------------------------------
; Points self at its owner. Changes A, X and Y.
; ------------------------------------------------------------------------
owner_to_self:
        ldy     #V_OWNER
        lda     (self),y
        tax
        iny
        lda     (self),y
        sta     self+1
        stx     self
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

        ; Kept, then the owner's whole size.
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
        lda     (self),y
        sta     r1
        iny
        lda     (self),y
        sta     r1+1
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
; Moves and sizes self with the keys (cmResize, TView::dragView with the
; keyboard): the cursor keys move it a cell, with C= they size it;
; RETURN keeps it so, RUN/STOP puts it back. It is drawn at each step.
; ------------------------------------------------------------------------
key_drag:
        jsr     rect_to_new
        ldx     #RECT_SIZE - 1
@save:
        lda     new_rect,x
        sta     saved_rect,x
        dex
        bpl     @save

@event:
        jsr     get_event
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @event
        lda     event + EVENT_CODE
        cmp     #KEY_RETURN
        beq     @done
        cmp     #KEY_STOP
        beq     @cancel
        jsr     key_step
        bcs     @event
        jsr     key_move_or_size
        jmp     @event

@cancel:
        ldx     #RECT_SIZE - 1
@restore:
        lda     saved_rect,x
        sta     new_rect,x
        dex
        bpl     @restore
        jmp     bounds_to_new
@done:
        rts

; ------------------------------------------------------------------------
; Turns a cursor key into a step.
;
; @param A   the key's code
; @return C  set when it is not a cursor key; else step_x and step_y
; ------------------------------------------------------------------------
key_step:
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
        dey
:       cmp     #KEY_DOWN
        bne     :+
        iny
:       stx     step_x
        sty     step_y
        txa
        bne     @step
        tya
        bne     @step
        sec
        rts
@step:
        clc
        rts

; ------------------------------------------------------------------------
; Takes a step: with C= the bottom right corner moves (WF_GROW), not
; below the smallest size nor past the owner's; else the whole window
; (WF_MOVE), its title row kept in the owner.
; ------------------------------------------------------------------------
key_move_or_size:
        jsr     rect_to_new
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     key_size
        jmp     key_move

; ------------------------------------------------------------------------
; Sizes self by a step, if it may be sized, not below the smallest size
; nor past its owner's.
; ------------------------------------------------------------------------
key_size:
        ldy     #W_FLAGS
        lda     (self),y
        and     #WF_GROW
        beq     @done
        jsr     owner_size
        stx     r1                      ; the owner's size, for the limits
        sty     r1+1
        ldy     #V_W
        lda     (self),y
        clc
        adc     step_x
        cmp     #WINDOW_MIN_W
        bcc     @done
        cmp     r1
        beq     :+
        bcs     @done
:       ldy     #V_H
        lda     (self),y
        clc
        adc     step_y
        cmp     #WINDOW_MIN_H
        bcc     @done
        cmp     r1+1
        beq     :+
        bcs     @done
:       lda     new_rect + RECT_BX
        clc
        adc     step_x
        sta     new_rect + RECT_BX
        lda     new_rect + RECT_BY
        clc
        adc     step_y
        sta     new_rect + RECT_BY
        jmp     bounds_to_new
@done:
        rts

; ------------------------------------------------------------------------
; Moves self by a step, if it may be moved, its title row kept in its
; owner.
; ------------------------------------------------------------------------
key_move:
        ldy     #W_FLAGS
        lda     (self),y
        and     #WF_MOVE
        beq     @done
        jsr     owner_size
        sty     r1
        ldy     #V_Y
        lda     (self),y
        clc
        adc     step_y
        bmi     @done                   ; above the owner
        cmp     r1
        bcs     @done                   ; below it
        ldx     #RECT_AX
        lda     step_x
        jsr     add_to_new
        ldx     #RECT_BX
        lda     step_x
        jsr     add_to_new
        ldx     #RECT_AY
        lda     step_y
        jsr     add_to_new
        ldx     #RECT_BY
        lda     step_y
        jsr     add_to_new
        jmp     bounds_to_new
@done:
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
; A frame's events (TFrame::handleEvent): the left button on the close
; or zoom box of an active window, on the title to move it, on the bottom
; right corner to size it.
; ------------------------------------------------------------------------
frame_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     @done
        jsr     view_origin
        lda     event + EVENT_COLUMN
        sec
        sbc     origin_x
        sta     rel_x
        lda     event + EVENT_ROW
        sec
        sbc     origin_y
        sta     rel_y

        ; Kept: clearing the event overwrites the row.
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

        ; The top row: a box, else the title.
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
        ; The bottom right corner sizes it.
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
; The column of the zoom box in self's frame.
;
; @return A  it
; ------------------------------------------------------------------------
zoom_column:
        ldy     #V_W
        lda     (self),y
        sec
        sbc     #2
        rts

; ------------------------------------------------------------------------
; Waits for the button to be let go over a pressed box (at press_x and
; press_y); if it is let go over the same cell, the command goes to the
; window self.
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

        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     box_command
        sta     event + EVENT_COMMAND
        lda     self
        sta     event + EVENT_INFO
        lda     self+1
        sta     event + EVENT_INFO + 1
        jmp     put_event
@done:
        rts

; ------------------------------------------------------------------------
; Drags self's outline until the button is let go, then gives the window
; the outline's place and size: moving it by the title, or sizing it by
; the bottom right corner.
;
; @param A  0 to move, 1 to size
; ------------------------------------------------------------------------
drag:
        sta     growing

        ; What waits is drawn first, so the outline goes on the screen
        ; as it will stay.
        lda     dirty_count
        beq     @drawn
        PUSH_SELF
        jsr     redraw
        POP_SELF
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
; Moves the outline with the pointer: all of it, its title row kept from
; going above the owner, or its bottom right corner, kept from making it
; smaller than the smallest window.
; ------------------------------------------------------------------------
follow:
        jsr     invert_outline
        lda     growing
        bne     @size

        ; Moving: the same size at the pointer's place.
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
        ; Sizing: the corner just past the pointer.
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
        lda     outline + RECT_AX
        sec
        sbc     start_x
        sta     step_x
        lda     outline + RECT_AY
        sec
        sbc     start_y
        sta     step_y
        ldx     #RECT_AX
        lda     step_x
        jsr     add_to_new
        ldx     #RECT_AY
        lda     step_y
        jsr     add_to_new

        ; The far corner: as far from the near one as in the outline.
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
; Draws a frame: the active window's with double white lines, its boxes,
; and the title reversed in white; the others with single light blue
; lines.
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
; Draws a frame's top row: the line, the title, the number and, when it
; is active, the boxes.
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

        ; The window's fields, through r0: the frame's owner.
        ldy     #V_OWNER
        lda     (self),y
        sta     r0
        iny
        lda     (self),y
        sta     r0+1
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
; Puts the title of the window r0 in the draw buffer, centred between
; the boxes and cut to fit.
; ------------------------------------------------------------------------
put_title:
        ; Its length, and the room: from column 3 to 6 before the end.
        ldy     #W_TITLE
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1+1
        ldy     #0
@length:
        lda     (r1),y
        beq     @counted
        iny
        bne     @length
@counted:
        sty     title_len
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
        ; Centred: 3 + (room - length) / 2.
        lda     title_room
        sec
        sbc     title_len
        lsr     a
        clc
        adc     #3
        tax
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
; its flags allow: the zoom box shows whether it fills its owner.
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
        sta     side_code
        stx     side_color

        ; One row's cells: side, blanks, side.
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
; Puts a line across self's width in the draw buffer, in light blue: a
; left end, the middle, a right end.
;
; @param A  the left end
; @param X  the middle
; @param Y  the right end
; ------------------------------------------------------------------------
buf_line:
        sty     side_code               ; borrowed: the right end
        stx     side_color              ; borrowed: the middle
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
