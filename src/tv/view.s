; Views: calling a class's entry points, the base view's (Turbo Vision's
; TView), and what every view can do.

        .include "hw.inc"
        .include "view.inc"
        .include "event.inc"
        .include "rect.inc"
        .include "commands.inc"
        .include "overlay.inc"

        .export call_method
        .export view_draw, fill_view, view_handle_event, view_set_state
        .export view_change_bounds, view_valid, view_shutdown
        .export draw_view, draw_part, contains_mouse, clear_event, select, make_first
        .export mouse_rel
        .export blank_row, fill_row, write_first_row, write_row_x, mark_end
        .export with_view, with_field, with_owner, target_with_owner
        .export with_target, pop_self, rel_inside, redraw, root_view

        .importzp r0, self, vector, target, event
        .import buf_at, buf_fill, write_row, self_rect, vrect, view_origin
        .import origin_x, mark_dirty    ; origin_y after origin_x
        .import new_part, mark_new      ; dirty.s
        .import dirty, dirty_count
        .import paint, paint_area, full_paint_area
        .import rel_x                   ; shared.s; rel_y after it
        .import overlay                 ; overlay.s
        .import link_front, unlink, reset_current, set_current, message_owner

        .segment "RODATA"

        ; view_handle_event and select shift the options out.
        .assert V_OPTIONS = V_STATE + 1, error
        .assert OF_SELECTABLE = 1 && OF_TOP_SELECT = 2, error
        ; draw_part takes the column's origin for a rectangle's even bytes.
        .assert RECT_AX = 0 && RECT_BX = 2 && RECT_SIZE = 4, error

        .segment "BSS"

        OVERLAY OV_VIEW
        OV      bounds, RECT_SIZE       ; view_change_bounds' copy of it
        OV      mark_end, 1             ; fill_row's: self's width (controls.s)
        OVERLAY_END OV_APP

        .segment "BSS"

root_view:  .res 2              ; the view redraw paints: the root of all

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
; @return A  0
; ------------------------------------------------------------------------
blank_row:
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
fill_row:
        pha
        jsr     @start                  ; Y the width
        pla
        jsr     buf_fill
@start:
        ldy     #V_W
        lda     (self),y
        sta     mark_end
        tay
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

        ; The height and the width (a far edge less the near one), then
        ; the row and the column.
        ldx     #RECT_SIZE - 1
        ldy     #V_H
@edge:
        lda     bounds,x
        cpx     #RECT_BX
        bcc     @put
        sbc     bounds - RECT_BX,x      ; C is set
@put:
        sta     (self),y
        dey
        dex
        bpl     @edge
        bmi     draw_view               ; always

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
; Sets rel_x and rel_y to the mouse in event, from self's top left: the
; row, then the column. rel_y follows rel_x (shared.s), as origin_y does
; origin_x (draw.s).
; ------------------------------------------------------------------------
mouse_rel:
        .if EVENT_ROW <> EVENT_COLUMN + 1
        .error "mouse_rel needs the row after the column"
        .endif
        jsr     view_origin
        ldx     #1
@axis:
        lda     event + EVENT_COLUMN,x
        sec
        sbc     origin_x,x
        sta     rel_x,x
        dex
        bpl     @axis
        rts

; ------------------------------------------------------------------------
; Tells whether the mouse event in event is over self (mouseInView): the
; row, then the column. It is when the mouse in self (mouse_rel, which
; this sets) is below self's size, unsigned: left of it or above it, it
; is past any size. rel_inside tells it of rel_x and rel_y as they are.
;
; @return C  set when it is
; ------------------------------------------------------------------------
contains_mouse:
        .if V_H <> V_W + 1
        .error "contains_mouse needs the height after the width"
        .endif
        jsr     mouse_rel
rel_inside:
        ldx     #1
        ldy     #V_H
@axis:
        lda     rel_x,x
        cmp     (self),y
        bcs     @out
        dey
        dex
        bpl     @axis
        sec
        rts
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
        iny                             ; V_OPTIONS
        lda     (self),y
        lsr     a                       ; OF_SELECTABLE
        bcc     handle_done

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
        cmp     #SF_SHADOW              ; its place is drawn again, taken
        beq     shadow_view             ; or given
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
; Marks self for redrawing, with its shadow's place if it has one
; (TView::drawView): a view without one marks its own cells and no more,
; so that drawing it draws no view beside it. Changes r0; keeps X.
;
; shadow_view marks the shadow's place whenever A has SF_SHADOW, as when
; the shadow has just been taken away.
; ------------------------------------------------------------------------
draw_view:
        ldy     #V_STATE
        lda     (self),y
shadow_view:
        and     #SF_SHADOW
        sta     has_shadow              ; waits in the code below
        txa
        pha
        jsr     self_rect
shadow_test:
        lda     #0                      ; not 0 with a shadow
        beq     @plain
        inc     vrect + RECT_BX
        inc     vrect + RECT_BY
@plain:
        lda     #<vrect
        sta     r0
        lda     #>vrect
        sta     r0+1
        jsr     mark_dirty
        pla
        tax
        rts

has_shadow = shadow_test + 1            ; draw_view's: the operand there

; ------------------------------------------------------------------------
; Selects self (TView::select): put in front if it has OF_TOP_SELECT, else
; made its owner's current view.
; ------------------------------------------------------------------------
select:
        ldy     #V_OPTIONS
        lda     (self),y
        lsr     a                       ; OF_SELECTABLE
        bcc     no_reset
        lsr     a                       ; OF_TOP_SELECT
        bcs     make_first

        jsr     target_with_owner
        lda     #SELECT_NORMAL
        jmp     set_current

; ------------------------------------------------------------------------
; Puts self in front of its owner's other views (TView::makeFirst),
; redraws it, and resets the owner's current view.
; ------------------------------------------------------------------------
make_first:
        ldy     #V_PREV + 1
        lda     (self),y                ; 0 only for none: no view is in
        beq     reset_if_selectable     ; page 0. In front already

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
        lsr     a                       ; OF_SELECTABLE
        bcc     no_reset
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
; was; that code's A and C come back, and Z as for that A. With no view
; (0), the code is skipped and C comes back clear. Changes X, Y and
; vector, and A before the code.
;
; target_with_owner first sets target to self; with_owner and with_field
; take self's owner, or the view pointer at offset Y of self; with_view
; the view in A (low) and X (high); with_target the view in target.
; ------------------------------------------------------------------------
with_target:
        lda     target
        ldx     target+1
        jmp     with_view
target_with_owner:
        lda     self
        sta     target
        lda     self+1
        sta     target+1
with_owner:
        ldy     #V_OWNER
with_field:
        iny
        lda     (self),y
        tax
        dey
        lda     (self),y
with_view:
        tay
        pla                             ; the code's place, less 1
        sta     vector
        pla
        sta     vector+1
        txa
        beq     with_none               ; no view is in page 0
        PUSH_SELF
        sty     self
        stx     self+1
        jsr     with_call
        ; fall through

; ------------------------------------------------------------------------
; Takes self back from the stack (POP_SELF) and returns, A and C kept and
; Z as for A: the tail of routines that keep self. Changes X.
; ------------------------------------------------------------------------
pop_self:
        tax
        POP_SELF
        txa
        rts

with_call:
        lda     vector+1
        pha
        lda     vector
        pha
        rts
with_none:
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
        jsr     view_origin             ; keeps r0
        ldy     #RECT_SIZE - 1
@edge:
        tya                             ; to the screen: the column's
        and     #1                      ; origin, or the row's
        tax
        lda     (r0),y
        clc
        adc     origin_x,x
        sta     new_part,y
        dey
        bpl     @edge
        jmp     mark_new

; ------------------------------------------------------------------------
; Redraws each waiting part (dirty.s) by painting the root view into it,
; the first first, and empties the list; a part a draw asks for meanwhile
; is painted too when it comes after. Keeps self.
; ------------------------------------------------------------------------
redraw:
        .assert RECT_SIZE = 4, error
        lda     root_view
        ldx     root_view+1
        jsr     with_view               ; the rest with self the root view
        lda     #0
@part:
        cmp     dirty_count
        bcs     @done
        pha                             ; the part's number
        asl     a
        asl     a
        tax
        ldy     #0
@copy:
        lda     dirty,x
        sta     paint_area,y
        inx
        iny
        cpy     #RECT_SIZE
        bne     @copy
        jsr     paint                   ; keeps self
        pla
        clc
        adc     #1
        bne     @part                   ; always
@done:
        jsr     full_paint_area
        sta     dirty_count             ; A is 0
        rts
