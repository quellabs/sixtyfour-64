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
        .import get_event, post_command, take_event, redraw, dirty_count
        .import load_commands, save_commands, redraw_menu_bar
        .import buf_at, buf_fill, buf_code, buf_color, write_row
        .import view_origin, origin_x, origin_y, outline, invert_outline
        .import owner_to_self, mouse_rel, rel_x, rel_y, text_length
        .import field_to_r1
        .import sound_gained            ; sound.s

        .segment "RODATA"

        ; drop, follow and outline_far_edges go through the rectangles and
        ; the view's place and size by axis.
        .assert RECT_AY = RECT_AX + 1 && RECT_BY = RECT_BX + 1, error
        .assert V_Y = V_X + 1 && V_H = V_W + 1, error
        .assert EVENT_ROW = EVENT_COLUMN + 1, error
        ; rect_to_new goes through the place and size together.
        .assert V_W = V_Y + 1, error
        ; window_handle_event takes SHIFT and C= in one compare.
        .assert MOD_SHIFT < MOD_CBM, error
        ; buf_line makes a single line character double by setting its
        ; bit 3, which adds 8 to the characters below CH_TEELEFT.
        .assert CH_DHLINE = CH_HLINE + 8 && CH_DVLINE = CH_VLINE + 8, error
        .assert CH_DTOPLEFT = CH_TOPLEFT + 8 && CH_DTOPRIGHT = CH_TOPRIGHT + 8, error
        .assert CH_DBOTTOMLEFT = CH_BOTTOMLEFT + 8, error
        .assert CH_DBOTTOMRIGHT = CH_BOTTOMRIGHT + 8, error
        .assert CH_BOTTOMRIGHT < CH_TEELEFT && CH_TEELEFT <= 8, error

; The smallest window, by axis as follow takes it.
min_size:       .byte WINDOW_MIN_W, WINDOW_MIN_H

        .segment "BSS"

was_active:  .res 1             ; the window was active before the click
press_x:     .res 1             ; where a box was pressed, on the screen
press_y:     .res 1
box_command: .res 1
growing:     .res 1             ; not 0 when the outline sizes the window
grab:        .res 1             ; the column of the title the pointer holds
start_x:     .res 1             ; the window's place when dragging began;
start_y:     .res 1             ; start_y must follow start_x (drop)
min_y:       .res 1             ; the highest row the title may go to
new_rect:    .res RECT_SIZE     ; a rectangle to give the window
rows:        .res 1             ; the row the frame is drawing
line_chars:  .res 3             ; buf_line's left end, middle and right end
title_len:   .res 1
ink:         .res 1             ; the title's colour and reversal
reverse:     .res 1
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
; A window's state (TWindow::setState): being selected makes it active
; and loads its command set; being deselected saves the set in force
; into it. The menu bar shows the active window's menus, and its
; application has the sound.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
window_set_state:
        pha
        jsr     group_set_state
        pla
        cmp     #SF_SELECTED
        bne     no_commands
        txa
        pha
        jsr     switch_commands
        pla
        tax
        lda     #SF_ACTIVE
        jsr     group_set_state
        jsr     sound_gained            ; nothing when deselected
        jmp     redraw_menu_bar

; ------------------------------------------------------------------------
; Loads self's command set, or saves into it, if it has one.
;
; @param X  0 to save, else load
; ------------------------------------------------------------------------
switch_commands:
        ldy     #W_COMMANDS
        jsr     field_to_r1
        ora     r1
        beq     no_commands
        cpx     #0
        beq     @save
        jmp     load_commands
@save:
        jmp     save_commands
no_commands:                            ; also window_set_state's way out
        rts

; ------------------------------------------------------------------------
; Tells whether the command in event is for self: its info is self or 0.
;
; @return Z  set when it is
; ------------------------------------------------------------------------
for_self:
        lda     event + EVENT_INFO
        ora     event + EVENT_INFO + 1
        beq     for_self_done
        lda     event + EVENT_INFO
        cmp     self
        bne     for_self_done
        lda     event + EVENT_INFO + 1
        cmp     self+1
for_self_done:                          ; also window_handle_event's way out
        rts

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
        bne     for_self_done
        lda     event + EVENT_COMMAND
        cmp     #CM_SELECT_WINDOW_NUM
        bne     for_self_done
        ldy     #W_NUMBER
        lda     (self),y
        beq     for_self_done
        cmp     event + EVENT_INFO
        bne     for_self_done
        jsr     select
        jmp     clear_event

@key:
        ; ← without C=; SHIFT (MOD_SHIFT, below MOD_CBM) for backwards.
        lda     event + EVENT_CODE
        cmp     #KEY_ARROW
        bne     for_self_done
        lda     event + EVENT_MODS
        and     #MOD_CBM | MOD_SHIFT
        cmp     #MOD_CBM
        bcs     for_self_done
        jsr     select_next
        jmp     clear_event

@command:
        jsr     for_self
        bne     for_self_done
        ldx     event + EVENT_COMMAND   ; X, as clear_event changes only A
        cpx     #CM_CLOSE
        beq     @act
        cpx     #CM_ZOOM
        bne     for_self_done
@act:
        jsr     clear_event
        cpx     #CM_ZOOM
        beq     zoom
        ; Falls through to close.

; ------------------------------------------------------------------------
; Closes self (TWindow::close), if it may be closed and its views agree.
; ------------------------------------------------------------------------
close:
        ldy     #W_FLAGS
        lda     (self),y
        and     #WF_CLOSE
        beq     close_done
        lda     #CM_CLOSE
        METHOD  CLASS_VALID
        bcs     close_done

        lda     self                    ; target and the stack: self
        sta     target
        pha
        lda     self+1
        sta     target+1
        pha
        jsr     owner_to_self
        jsr     remove
        POP_SELF
        METHOD  CLASS_SHUTDOWN

        ; An application with no window left ends (app.s).
        ldy     #W_OWNER
        lda     (self),y
        beq     close_done
        jmp     app_window_closed
close_done:                             ; also zoom's way out
        rts

; ------------------------------------------------------------------------
; Zooms self (TWindow::zoom): to fill its owner, or back to where it was.
; The rectangle kept in the window and self's own are swapped, so either
; way new_rect is the one to go back to.
; ------------------------------------------------------------------------
zoom:
        ldy     #W_FLAGS
        lda     (self),y
        and     #WF_ZOOM
        beq     close_done
        jsr     rect_to_new
        ldx     #RECT_SIZE - 1
        ldy     #W_ZOOM + RECT_SIZE - 1
@swap:
        lda     (self),y
        pha
        lda     new_rect,x
        sta     (self),y
        pla
        sta     new_rect,x
        dey
        dex
        bpl     @swap
        jsr     is_zoomed
        beq     @bounds                 ; back to the kept rectangle

        ; Fill the owner.
        jsr     owner_size
        lda     #0
        sta     new_rect + RECT_AX
        sta     new_rect + RECT_AY
        stx     new_rect + RECT_BX
        sty     new_rect + RECT_BY
@bounds:
        beq     bounds_to_new           ; always

; ------------------------------------------------------------------------
; Drags self's outline until the button is let go, then gives the window
; the outline's place and size.
;
; @param A  0 to move, else size
; ------------------------------------------------------------------------
drag:
        sta     growing

        ; Pending drawing first, so it cannot overwrite the inverted outline.
        jsr     redraw

        ; min_y: the owner's top row on the screen; start_x and start_y,
        ; and the outline's top left: self's place there.
        PUSH_SELF
        jsr     owner_to_self
        jsr     view_origin
        lda     origin_y
        sta     min_y
        POP_SELF
        jsr     view_origin
        lda     origin_x
        sta     start_x
        sta     outline + RECT_AX
        lda     origin_y
        sta     start_y
        sta     outline + RECT_AY
        lda     press_x
        sec
        sbc     start_x
        sta     grab
        jsr     outline_far_edges

@event:
        jsr     take_event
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
        ; Falls through to drop.

; ------------------------------------------------------------------------
; Gives self the outline's place and size, in its owner.
; ------------------------------------------------------------------------
drop:
        jsr     rect_to_new

        ; For the columns (X 0) and the rows (X 1): moved as far as the
        ; outline was, and the far edge from the outline's size.
        ldx     #1
@axis:
        lda     outline + RECT_AX,x
        sec
        sbc     start_x,x
        clc
        adc     new_rect + RECT_AX,x
        sta     new_rect + RECT_AX,x
        lda     outline + RECT_BX,x
        sec
        sbc     outline + RECT_AX,x
        clc
        adc     new_rect + RECT_AX,x
        sta     new_rect + RECT_BX,x
        dex
        bpl     @axis
        ; Falls through to bounds_to_new.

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
; Tells whether self fills its owner.
;
; @return Z  set when it does
; ------------------------------------------------------------------------
is_zoomed:
        jsr     owner_size
        tya
        ldy     #V_H
        cmp     (self),y
        bne     @done
        txa
        ldy     #V_W
        cmp     (self),y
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
; Sets new_rect to self's rectangle in its owner: for the rows (X 1),
; then the columns.
; ------------------------------------------------------------------------
rect_to_new:
        ldx     #1
        ldy     #V_H
@axis:
        lda     (self),y                ; the size
        dey
        dey
        clc
        adc     (self),y                ; and the place
        sta     new_rect + RECT_BX,x
        lda     (self),y
        sta     new_rect + RECT_AX,x
        iny                             ; V_Y to V_W
        dex
        bpl     @axis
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
        bne     frame_done
        jmp     draw_view

; ------------------------------------------------------------------------
; A frame's events (TFrame::handleEvent): clicks on the boxes, the title
; and the bottom right corner.
; ------------------------------------------------------------------------
frame_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     frame_done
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
frame_done:                             ; also frame_set_state's way out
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
        bne     track_box               ; always

@corner:
        ; The last row and column: one less than each size.
        ldy     #V_H
        lda     (self),y
        clc
        sbc     rel_y
        bne     @done
        ldy     #V_W
        lda     (self),y
        clc
        sbc     rel_x
        bne     @done
        lda     #WF_GROW
        jsr     has_flag
        bne     @drag                   ; A WF_GROW: sizes
@done:
        rts

@title:
        lda     #WF_MOVE
        jsr     has_flag
        beq     @done
        lda     #0                      ; moves
@drag:
        jmp     drag

@zoom_box:
        jsr     zoom_column
        cmp     rel_x
        bne     @title
        lda     #WF_ZOOM
        jsr     has_flag
        beq     @title
        lda     #CM_ZOOM
        ; Falls through to track_box.

; ------------------------------------------------------------------------
; Waits for the button to be let go; if over the pressed box (press_x,
; press_y), posts the command.
;
; @param A  the command
; ------------------------------------------------------------------------
track_box:
        sta     box_command
@event:
        jsr     take_event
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
; Moves the outline with the pointer, keeping the title row inside the
; owner and the size at least the smallest window's.
; ------------------------------------------------------------------------
follow:
        jsr     invert_outline
        lda     growing
        beq     @move

        ; The corner just past the pointer, for the rows (X 1) and the
        ; columns (X 0).
        ldx     #1
@axis:
        lda     event + EVENT_COLUMN,x
        clc
        adc     #1
        sec
        sbc     outline + RECT_AX,x
        cmp     min_size,x
        bcs     @big
        lda     min_size,x
@big:
        clc
        adc     outline + RECT_AX,x
        sta     outline + RECT_BX,x
        dex
        bpl     @axis
        bmi     invert                  ; always

@move:
        lda     event + EVENT_ROW
        cmp     min_y
        bcs     @row
        lda     min_y
@row:
        sta     outline + RECT_AY
        lda     event + EVENT_COLUMN
        sec
        sbc     grab
        sta     outline + RECT_AX
        ; Falls through to outline_far_edges.

; ------------------------------------------------------------------------
; Sets the outline's bottom right from its top left and self's size, and
; inverts it on the screen.
; ------------------------------------------------------------------------
outline_far_edges:
        ldx     #1                      ; the rows, then the columns
        ldy     #V_H
@axis:
        lda     outline + RECT_AX,x
        clc
        adc     (self),y
        sta     outline + RECT_BX,x
        dey
        dex
        bpl     @axis
invert:
        jmp     invert_outline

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
; @return A  0 when it is not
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
        lda     #CH_TOPLEFT
        ldx     #CH_HLINE
        ldy     #CH_TOPRIGHT
        jsr     buf_line
        beq     @inactive               ; A 0: not reversed
        jsr     recolor_white
        tax                             ; A white
        lda     #REVERSED
        bne     @title                  ; always
@inactive:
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
        ldx     #0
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
        sec
        sbc     #8
        bcc     @done
        beq     @done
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
        and     #$FF ^ REVERSED         ; shifted letters: buf_text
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
        jsr     width
        sec
        sbc     #4
        tax
        ldy     #W_NUMBER
        lda     (r0),y
        beq     @done
        clc
        adc     #'0'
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
        lda     (r0),y                  ; W_FLAGS still in Y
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
; Draws a frame's sides on every row but the top and bottom, white on
; the ends when active.
; ------------------------------------------------------------------------
frame_sides:
        lda     #CH_VLINE
        ldx     #' '
        ldy     #CH_VLINE
        jsr     buf_line
        beq     @rows
        jsr     width
        lda     #COLOR_WHITE
        sta     buf_color
        sta     buf_color - 1,y

@rows:
        lda     #1
        sta     rows
@row:
        ldx     rows
        inx
        txa
        ldy     #V_H
        cmp     (self),y
        bcs     @done
        dex
        jsr     write_whole_row
        inc     rows
        bne     @row                    ; always: rows stops below the height
@done:
        rts

; ------------------------------------------------------------------------
; Draws a frame: double white lines when active, else single light blue.
; ------------------------------------------------------------------------
draw_frame:
        jsr     frame_top
        jsr     frame_sides
        ; Falls through to frame_bottom.

; ------------------------------------------------------------------------
; Draws a frame's bottom row; when active, white and with the
; single-line sizing corner (TFrame's drag icon) if the window can be
; sized.
; ------------------------------------------------------------------------
frame_bottom:
        lda     #CH_BOTTOMLEFT
        ldx     #CH_HLINE
        ldy     #CH_BOTTOMRIGHT
        jsr     buf_line
        beq     @write
        jsr     recolor_white
        jsr     window_to_r0
        ldy     #W_FLAGS
        lda     (r0),y
        and     #WF_GROW
        beq     @write
        jsr     width
        lda     #CH_BOTTOMRIGHT
        sta     buf_code - 1,y
@write:
        ldy     #V_H
        lda     (self),y
        tax
        dex
        ; Falls through to write_whole_row.

; ------------------------------------------------------------------------
; Writes the draw buffer across a row of self.
;
; @param X  the row
; ------------------------------------------------------------------------
write_whole_row:
        jsr     width
        lda     #0
        jmp     write_row

; ------------------------------------------------------------------------
; Puts a line across self's width at the start of the draw buffer, light
; blue: single, or double when self is active (each double character is
; its single one + 8; a middle that is not a line is left as it is).
;
; @param A  the left end, single
; @param X  the middle
; @param Y  the right end
; @return Z  clear when self is active
; @return A  0 when it is not
; ------------------------------------------------------------------------
buf_line:
        sta     line_chars
        stx     line_chars + 1
        sty     line_chars + 2
        jsr     is_active
        beq     @put
        ldx     #2
@double:
        lda     line_chars,x
        cmp     #CH_TEELEFT             ; the single lines are below it
        bcs     @next
        ora     #CH_DHLINE - CH_HLINE
        sta     line_chars,x
@next:
        dex
        bpl     @double

@put:
        lda     #0
        sta     buf_at
        jsr     width
        lda     line_chars + 1
        ldx     #COLOR_LIGHTBLUE
        jsr     buf_fill
        lda     line_chars
        sta     buf_code
        jsr     width
        lda     line_chars + 2
        sta     buf_code - 1,y
        jmp     is_active

; ------------------------------------------------------------------------
; Makes every cell of the draw buffer across self's width white.
;
; @return A  COLOR_WHITE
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
; @return Y  the width (A too)
; ------------------------------------------------------------------------
width:
        ldy     #V_W
        lda     (self),y
        tay
        rts
