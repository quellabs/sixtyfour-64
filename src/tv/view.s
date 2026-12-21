; Views: calling a class's entry points, the base view's (Turbo Vision's
; TView), and what every view can do.

        .include "hw.inc"
        .include "view.inc"
        .include "event.inc"
        .include "rect.inc"
        .include "commands.inc"

        .export call_method
        .export view_draw, fill_view, view_handle_event, view_set_state
        .export view_change_bounds, view_valid, view_shutdown
        .export draw_view, draw_part, contains_mouse, clear_event, select, make_first
        .export move_to, owner_to_self
        .export blank_row, fill_row, write_first_row, write_row_x, mark_end
        .export with_view, with_field, with_owner

        .importzp r0, self, vector, target, event
        .import buf_at, buf_fill, write_row, self_rect, vrect, view_origin
        .import origin_x, mark_dirty    ; origin_y after origin_x
        .import link_front, unlink, reset_current, set_current, message_owner

        .segment "RODATA"

        .segment "BSS"

new_place:  .res RECT_SIZE      ; move_to's rectangle
bounds:     .res RECT_SIZE      ; view_change_bounds' copy of it
mark_end:   .res 1              ; fill_row's: self's width (controls.s)

        .segment "CODE"

; ------------------------------------------------------------------------
; Calls an entry point of self's class (METHOD), passing A and X on.
; Changes Y and vector.
;
; @param Y  the entry (CLASS_)
; ------------------------------------------------------------------------
call_method:
        .if V_CLASS <> 0
        .error "call_method needs V_CLASS at 0"
        .endif
        pha
        tya                             ; vector: the entry's place
        ldy     #V_CLASS
        clc
        adc     (self),y
        sta     vector
        iny
        lda     #0
        adc     (self),y
        sta     vector+1
        lda     (vector),y              ; Y is 1: the entry's high byte
        pha
        dey
        lda     (vector),y
        sta     vector
        pla
        sta     vector+1

        pla
        jmp     (vector)

; ------------------------------------------------------------------------
; Draws self as blanks (TView::draw).
; ------------------------------------------------------------------------
view_draw:
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
        ; Falls through to fill_view.

; ------------------------------------------------------------------------
; Fills self with one character in one colour, from the bottom row up.
;
; @param A  the character's code
; @param X  its colour
; ------------------------------------------------------------------------
fill_view:
        jsr     fill_row
        ldy     #V_H
        lda     (self),y
        beq     @done
@row:
        tax                             ; the rows left; the next is one less
        dex
        txa
        pha
        jsr     write_row_x
        pla
        bne     @row
@done:
        rts

; ------------------------------------------------------------------------
; Fills the draw buffer across self's width with light blue blanks, or
; (fill_row) with the cell in A and X, and sets buf_at and mark_end to its
; start and self's width.
;
; @param A  the screen code (fill_row)
; @param X  its colour (fill_row)
; ------------------------------------------------------------------------
blank_row:
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
fill_row:
        pha
        lda     #0
        sta     buf_at
        ldy     #V_W
        lda     (self),y
        sta     mark_end
        tay
        pla
        jsr     buf_fill
        lda     #0
        sta     buf_at
        rts

; ------------------------------------------------------------------------
; Writes the draw buffer across row 0 of self, or (write_row_x) row X.
; ------------------------------------------------------------------------
write_first_row:
        ldx     #0
write_row_x:
        ldy     #V_W
        lda     (self),y
        tay
        lda     #0
        jmp     write_row

; ------------------------------------------------------------------------
; Points self at its owner. Changes A, X and Y.
;
; @return Z  set when there is none (self is then 0)
; ------------------------------------------------------------------------
owner_to_self:
        ldy     #V_OWNER
        lda     (self),y
        tax
        iny
        lda     (self),y
        sta     self+1
        stx     self
        ora     self
        rts

; ------------------------------------------------------------------------
; Gives self a new place and size (TView::changeBounds), redrawing both
; the old and the new place.
;
; @param r0  the rectangle, in its owner
; ------------------------------------------------------------------------
view_change_bounds:
        .if V_Y <> V_X + 1 || V_W <> V_X + 2 || V_H <> V_X + 3
        .error "view_change_bounds needs V_X, V_Y, V_W and V_H in a row"
        .endif
        .if RECT_AY <> RECT_AX + 1 || RECT_BX <> RECT_AX + 2 || RECT_BY <> RECT_AX + 3
        .error "view_change_bounds needs the corners in a row"
        .endif

        ; Copied first, as draw_view changes r0.
        ldy     #RECT_SIZE - 1
@copy:
        lda     (r0),y
        sta     bounds,y
        dey
        bpl     @copy

        jsr     draw_view

        ; The row and height, then the column and width.
        ldx     #1
        ldy     #V_Y
@axis:
        lda     bounds + RECT_AX,x
        sta     (self),y
        iny
        iny
        lda     bounds + RECT_BX,x
        sec
        sbc     bounds + RECT_AX,x
        sta     (self),y
        dey
        dey
        dey
        dex
        bpl     @axis
        jmp     draw_view

; ------------------------------------------------------------------------
; Moves self in its owner, keeping its size, through its class's
; change_bounds. Changes r0.
;
; @param A  the column
; @param X  the row
; ------------------------------------------------------------------------
move_to:
        sta     new_place + RECT_AX
        stx     new_place + RECT_AY
        clc
        ldy     #V_W
        adc     (self),y
        sta     new_place + RECT_BX
        txa
        clc
        ldy     #V_H
        adc     (self),y
        sta     new_place + RECT_BY
        lda     #<new_place
        sta     r0
        lda     #>new_place
        sta     r0+1
        ldy     #CLASS_CHANGE_BOUNDS
        jmp     call_method

; ------------------------------------------------------------------------
; Agrees to every command (TView::valid).
;
; @param A  the command
; @return C  clear: valid
; ------------------------------------------------------------------------
view_valid:
        clc
        ; Falls through to view_shutdown's rts.

; ------------------------------------------------------------------------
; Nothing to let go of (TView::shutDown).
; ------------------------------------------------------------------------
view_shutdown:
        rts

; ------------------------------------------------------------------------
; Tells whether the mouse event in event is over self (mouseInView): the
; column, then the row. origin_y must follow origin_x (draw.s).
;
; @return C  set when it is
; ------------------------------------------------------------------------
contains_mouse:
        .if EVENT_ROW <> EVENT_COLUMN + 1 || V_H <> V_W + 1
        .error "contains_mouse needs the row after the column"
        .endif
        jsr     view_origin
        ldx     #0
        ldy     #V_W
@axis:
        lda     event + EVENT_COLUMN,x
        LESS_SIGNED {origin_x,x}
        bmi     @out
        lda     origin_x,x
        clc
        adc     (self),y
        sta     origin_x,x
        lda     event + EVENT_COLUMN,x
        LESS_SIGNED {origin_x,x}
        bpl     @out
        iny
        inx
        cpx     #2
        bcc     @axis
        rts                             ; C set by the cpx: it is
@out:
        clc
handle_done:
        rts

; ------------------------------------------------------------------------
; A click selects self if it can be (TView::handleEvent), and is used up
; unless self has OF_FIRST_CLICK.
; ------------------------------------------------------------------------
view_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     handle_done
        ldy     #V_STATE
        lda     (self),y
        and     #SF_SELECTED | SF_DISABLED
        bne     handle_done
        ldy     #V_OPTIONS
        lda     (self),y
        and     #OF_SELECTABLE
        beq     handle_done

        jsr     select
        ldy     #V_OPTIONS
        lda     (self),y
        and     #OF_FIRST_CLICK
        bne     handle_done
        ; Falls through to clear_event.

; ------------------------------------------------------------------------
; Marks the event as taken by self (clearEvent): EV_NOTHING, info self.
; Changes only A.
; ------------------------------------------------------------------------
clear_event:
        lda     #EV_NOTHING
        sta     event + EVENT_TYPE
        lda     self
        sta     event + EVENT_INFO
        lda     self+1
        sta     event + EVENT_INFO + 1
        rts

; ------------------------------------------------------------------------
; Sets or clears a state bit (TView::setState). SF_VISIBLE and SF_SHADOW
; redraw, and SF_VISIBLE may change the owner's current view; SF_FOCUSED
; tells the owner.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
view_set_state:
        pha
        ldy     #V_STATE
        cpx     #0
        beq     @clear
        ora     (self),y
        bne     @store
@clear:
        eor     #$FF
        and     (self),y
@store:
        sta     (self),y
        pla

        cmp     #SF_VISIBLE
        beq     shown
        cmp     #SF_SHADOW
        beq     draw_view
        cmp     #SF_FOCUSED
        bne     no_reset

        ; cmReceivedFocus when set, cmReleasedFocus when cleared, with self
        ; as the info.
        .if CM_RECEIVED_FOCUS <> CM_RELEASED_FOCUS ^ 1
        .error "view_set_state needs cmReceivedFocus as cmReleasedFocus ^ 1"
        .endif
        cpx     #1                      ; C set when set
        lda     #0
        rol     a
        eor     #CM_RELEASED_FOCUS
        jmp     message_owner

; ------------------------------------------------------------------------
; Marks self for redrawing, with its shadow's place whether it has one or
; not (TView::drawView). Changes r0; keeps X.
; ------------------------------------------------------------------------
draw_view:
        txa
        pha
        jsr     self_rect
        inc     vrect + RECT_BX
        inc     vrect + RECT_BY
        lda     #<vrect
        sta     r0
        lda     #>vrect
        sta     r0+1
        jsr     mark_dirty
        pla
        tax
        rts

; ------------------------------------------------------------------------
; Selects self (TView::select): put in front if it has OF_TOP_SELECT, else
; made its owner's current view.
; ------------------------------------------------------------------------
select:
        ldy     #V_OPTIONS
        lda     (self),y
        and     #OF_SELECTABLE
        beq     no_reset
        lda     (self),y
        and     #OF_TOP_SELECT
        bne     make_first

        jsr     target_with_owner
        lda     #SELECT_NORMAL
        jmp     set_current

; ------------------------------------------------------------------------
; Puts self in front of its owner's other views (TView::makeFirst),
; redraws it, and resets the owner's current view.
; ------------------------------------------------------------------------
make_first:
        ldy     #V_PREV
        lda     (self),y
        iny
        ora     (self),y
        beq     reset_if_selectable     ; in front already

        jsr     front_in_owner
shown:                                  ; also view_set_state's
        jsr     draw_view
        ; Falls through to reset_if_selectable.

; ------------------------------------------------------------------------
; If self is selectable, makes the frontmost selectable view of self's
; owner its current one.
; ------------------------------------------------------------------------
reset_if_selectable:
        ldy     #V_OPTIONS
        lda     (self),y
        and     #OF_SELECTABLE
        beq     no_reset
        jsr     with_owner
        jmp     reset_current
no_reset:
        rts

; ------------------------------------------------------------------------
; make_first's work in the owner: takes target (self) out of its views and
; links it in again at the front.
; ------------------------------------------------------------------------
front_in_owner:
        jsr     target_with_owner
        jsr     unlink
        jmp     link_front

; ------------------------------------------------------------------------
; Runs the code after the JSR to it as a subroutine with self pointing at
; another view, and then returns to the caller's caller with self as it
; was; that code's C comes back. With no view (0), the code is skipped
; and C comes back clear. Changes A, X, Y and vector.
;
; target_with_owner first sets target to self; with_owner and with_field
; take self's owner, or the view pointer at offset Y of self; with_view
; the view in A (low) and X (high).
; ------------------------------------------------------------------------
target_with_owner:
        lda     self
        sta     target
        lda     self+1
        sta     target+1
with_owner:
        ldy     #V_OWNER
with_field:
        lda     (self),y
        pha
        iny
        lda     (self),y
        tax
        pla
with_view:
        tay
        pla                             ; the code's place, less 1
        sta     vector
        pla
        sta     vector+1
        txa
        beq     @none                   ; no view is in page 0
        PUSH_SELF
        sty     self
        stx     self+1
        jsr     @call
        POP_SELF
        rts
@call:
        lda     vector+1
        pha
        lda     vector
        pha
        rts
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Marks a part of self for redrawing (as draw_view, for less than all of
; it): only what lies there is drawn again, and a view's draw may ask
; for that part (clip_of) and leave the rest out. Changes r0 to r2.
;
; @param r0  the part: a rectangle in self's coordinates
; ------------------------------------------------------------------------
draw_part:
        ldy     #RECT_SIZE - 1
@copy:
        lda     (r0),y
        sta     part,y
        dey
        bpl     @copy
        jsr     view_origin             ; to the screen
        ldx     #RECT_AY
@axis:
        lda     part + RECT_AX,x
        clc
        adc     origin_x,x
        sta     part + RECT_AX,x
        lda     part + RECT_BX,x
        clc
        adc     origin_x,x
        sta     part + RECT_BX,x
        dex
        bpl     @axis
        lda     #<part
        sta     r0
        lda     #>part
        sta     r0+1
        jmp     mark_dirty

        .segment "BSS"
part:   .res RECT_SIZE                  ; draw_part's, on the screen
        .segment "CODE"
