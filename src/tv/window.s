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
        .import load_commands, save_commands, enable_all_commands, redraw_menu_bar
        .import buf_code, buf_color
        .import outline, invert_outline, self_rect, vrect
        .import owner_x                 ; draw.s; owner_y after it
        .import mouse_rel, rel_x, rel_y
        .import with_owner, target_with_owner
        .import fill_row, write_first_row, write_row_x, mark_end
        .import field_to_r1
        .import sound_gained            ; sound.s

        .segment "RODATA"

        ; zoom, follow and outline_far_edges go through the rectangles and
        ; the view's place and size by axis.
        .assert RECT_AY = RECT_AX + 1 && RECT_BY = RECT_BX + 1, error
        .assert V_Y = V_X + 1 && V_H = V_W + 1, error
        .assert EVENT_ROW = EVENT_COLUMN + 1, error
        ; zoom and is_zoomed go through the place and size together.
        .assert V_W = V_Y + 1, error
        ; drop takes the owner's column for a rectangle's even bytes.
        .assert RECT_AX = 0 && RECT_BX = 2 && RECT_SIZE = 4, error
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
min_y:       .res 1             ; the highest row the title may go to
new_rect:    .res RECT_SIZE     ; a rectangle to give the window
rows:        .res 1             ; the row the frame is drawing
line_chars:  .res 3             ; buf_line's left end, middle and right end
ink:         .res 1             ; the title's colour and reversal
reverse:     .res 1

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
; Loads self's command set, or saves into it, if it has one. A window
; without one has every command while it is selected: what the window
; before it had off does not count for it (a command of that number may
; be its own). Every command is put in force for it either way, as
; what it leaves is no set to keep.
;
; @param X  0 to save, else load
; ------------------------------------------------------------------------
switch_commands:
        ldy     #W_COMMANDS
        jsr     field_to_r1             ; 0 only for none: no set is in
        beq     @none                   ; page 0
        txa
        beq     @save
        jmp     load_commands
@save:
        jmp     save_commands
@none:
        jmp     enable_all_commands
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
        jsr     is_active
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
        lda     #WF_CLOSE
        jsr     has_flag
        beq     close_done
        lda     #CM_CLOSE
        METHOD  CLASS_VALID
        bcs     close_done

        jsr     leave_owner
        METHOD  CLASS_SHUTDOWN

        ; An application with no window left ends (app.s).
        ldy     #W_OWNER
        lda     (self),y
        beq     close_done
        jmp     app_window_closed
close_done:                             ; also zoom's way out
        rts

; ------------------------------------------------------------------------
; Takes self out of its owner (target is self afterwards).
; ------------------------------------------------------------------------
leave_owner:
        jsr     target_with_owner       ; the rest with self the owner
        jmp     remove

; ------------------------------------------------------------------------
; Zooms self (TWindow::zoom): to fill its owner, or back to where it was.
; The rectangle kept in the window and self's own are swapped, so either
; way new_rect is the one to go back to.
; ------------------------------------------------------------------------
zoom:
        lda     #WF_ZOOM
        jsr     has_flag
        beq     close_done

        ; new_rect: self's rectangle in its owner, for the rows (X 1),
        ; then the columns.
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
        beq     bounds_to_new           ; back to the kept rectangle

        ; Fill the owner (r1, from is_zoomed): the rows, then the columns.
        ldx     #1
        ldy     #V_H
@fill:
        lda     (r1),y
        sta     new_rect + RECT_BX,x
        lda     #0
        sta     new_rect + RECT_AX,x
        dey
        dex
        bpl     @fill
        bmi     bounds_to_new           ; always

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

        ; The outline: self's rectangle on the screen. min_y: the owner's
        ; top row there.
        jsr     self_rect
        lda     owner_x + 1
        sta     min_y
        ldx     #RECT_SIZE - 1
@copy:
        lda     vrect,x
        sta     outline,x
        dex
        bpl     @copy
        lda     press_x
        sec
        sbc     outline + RECT_AX
        sta     grab
        jsr     invert_outline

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
; Gives self the outline's place and size, in its owner: each edge less
; the owner's origin on the screen, its column for the even ones.
; ------------------------------------------------------------------------
drop:
        jsr     self_rect               ; owner_x and owner_y
        ldx     #RECT_SIZE - 1
@edge:
        txa
        and     #1
        tay
        lda     outline,x
        sec
        sbc     owner_x,y
        sta     new_rect,x
        dex
        bpl     @edge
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
; Tells whether self fills its owner: for the rows, then the columns, its
; size the owner's and its place 0. Leaves r1 at the owner.
;
; @return Z  set when it does
; @return A  0 when it does
; ------------------------------------------------------------------------
is_zoomed:
        ldy     #V_OWNER
        jsr     field_to_r1
        ldy     #V_H
@axis:
        lda     (r1),y
        eor     (self),y                ; the sizes
        dey
        dey
        ora     (self),y                ; and the place
        bne     frame_done
        iny                             ; V_Y to V_W
        cpy     #V_W
        beq     @axis
        tay                             ; A is 0: Z set
frame_done:                             ; also the frame's ways out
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
        jsr     with_owner              ; the rest with self the window
        ; Falls through to frame_click.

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
        bmi     @small                  ; the pointer is before the corner
        cmp     min_size,x
        bcs     @big
@small:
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
        jmp     write_first_row

; ------------------------------------------------------------------------
; Puts the title of the window r0 in the draw buffer from column 3, cut
; to the width (mark_end) less 8 so it ends before the number.
; ------------------------------------------------------------------------
put_title:
        ldy     #W_TITLE
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1+1
        ldy     #0
@char:
        tya                             ; room for one more?
        clc
        adc     #8
        cmp     mark_end
        bcs     @done
        lda     (r1),y
        beq     @done
        and     #$FF ^ REVERSED         ; shifted letters: buf_text
        ora     reverse
        sta     buf_code + 3,y
        lda     ink
        sta     buf_color + 3,y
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
        ora     #'0'                    ; 1 to 9
        ldx     mark_end
        sta     buf_code - 4,x
        lda     ink
        sta     buf_color - 4,x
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
        jsr     @fills                  ; Z set when it fills its owner
        beq     @unzoom
        lda     #CH_ZOOM
        .byte   $2C                     ; BIT abs: skips the LDA
@unzoom:
        lda     #CH_UNZOOM
        ldx     mark_end                ; the frame is as wide as the window:
        sta     buf_code - 2,x          ; zoom_column
@done:
        rts
@fills:
        jsr     with_owner              ; the rest with self the window
        jmp     is_zoomed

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
        ldy     mark_end
        lda     #COLOR_WHITE
        sta     buf_color
        sta     buf_color - 1,y

        ; From the row over the bottom one up to the one under the top.
@rows:
        ldy     #V_H
        lda     (self),y
        tax
        dex
@row:
        dex
        beq     @done
        bmi     @done
        stx     rows
        jsr     write_row_x
        ldx     rows
        bne     @row                    ; always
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
        ldy     mark_end
        lda     #CH_BOTTOMRIGHT
        sta     buf_code - 1,y
@write:
        ldy     #V_H
        lda     (self),y
        tax
        dex
        jmp     write_row_x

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
        lda     line_chars + 1
        ldx     #COLOR_LIGHTBLUE
        jsr     fill_row                ; mark_end: self's width
        lda     line_chars
        sta     buf_code
        ldy     mark_end
        lda     line_chars + 2
        sta     buf_code - 1,y
        jmp     is_active

; ------------------------------------------------------------------------
; Makes every cell of the draw buffer across self's width white.
;
; @return A  COLOR_WHITE
; ------------------------------------------------------------------------
recolor_white:
        ldy     mark_end
        dey
        lda     #COLOR_WHITE
@cell:
        sta     buf_color,y
        dey
        bpl     @cell
        rts
