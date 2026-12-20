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
        .export draw_view, contains_mouse, clear_event, select, make_first
        .export move_to, owner_to_self

        .importzp r0, self, vector, target, event
        .import buf_at, buf_fill, write_row, self_rect, vrect, view_origin
        .import origin_x, origin_y, mark_dirty
        .import link_front, unlink, reset_current, set_current, message_owner

        .segment "RODATA"

        .segment "BSS"

call_a:     .res 1              ; call_method's arguments
call_x:     .res 1
call_entry: .res 1
row:        .res 1              ; view_draw's row
new_place:  .res RECT_SIZE      ; move_to's rectangle
bounds:     .res RECT_SIZE      ; view_change_bounds' copy of it

        .segment "CODE"

; ------------------------------------------------------------------------
; Calls an entry point of self's class (METHOD), passing A and X on.
; Changes Y and vector.
;
; @param Y  the entry (CLASS_)
; ------------------------------------------------------------------------
call_method:
        sta     call_a
        stx     call_x
        sty     call_entry
        ldy     #V_CLASS
        lda     (self),y
        sta     vector
        iny
        lda     (self),y
        sta     vector+1
        ldy     call_entry
        lda     (vector),y
        tax
        iny
        lda     (vector),y
        sta     vector+1
        stx     vector

        lda     call_a
        ldx     call_x
        jmp     (vector)

; ------------------------------------------------------------------------
; Draws self as blanks (TView::draw).
; ------------------------------------------------------------------------
view_draw:
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
        ; Falls through to fill_view.

; ------------------------------------------------------------------------
; Fills self with one character in one colour.
;
; @param A  the character's code
; @param X  its colour
; ------------------------------------------------------------------------
fill_view:
        ldy     #0
        sty     buf_at
        pha
        ldy     #V_W
        lda     (self),y
        tay
        pla
        jsr     buf_fill

        lda     #0
        sta     row
@row:
        ldy     #V_H
        lda     row
        cmp     (self),y
        beq     @done
        ldy     #V_W
        lda     (self),y
        tay
        lda     #0
        ldx     row
        jsr     write_row
        inc     row
        bne     @row                    ; always: row stops at the height
@done:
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
        beq     @shown
        cmp     #SF_SHADOW
        beq     @drawn
        cmp     #SF_FOCUSED
        bne     @done

        ; cmReceivedFocus or cmReleasedFocus, with self as the info.
        lda     #CM_RECEIVED_FOCUS
        cpx     #0
        bne     @tell
        lda     #CM_RELEASED_FOCUS
@tell:
        jmp     message_owner
@drawn:
        jmp     draw_view
@done:
        rts

@shown:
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
        beq     @done
        PUSH_SELF
        jsr     owner_to_self
        beq     @none
        jsr     reset_current
@none:
        POP_SELF
@done:
        rts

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
        ; Copied first, as draw_view changes r0.
        ldy     #RECT_SIZE - 1
@copy:
        lda     (r0),y
        sta     bounds,y
        dey
        bpl     @copy

        jsr     draw_view
        lda     bounds + RECT_AX
        ldy     #V_X
        sta     (self),y
        lda     bounds + RECT_AY
        ldy     #V_Y
        sta     (self),y
        lda     bounds + RECT_BX
        sec
        sbc     bounds + RECT_AX
        ldy     #V_W
        sta     (self),y
        lda     bounds + RECT_BY
        sec
        sbc     bounds + RECT_AY
        ldy     #V_H
        sta     (self),y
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
; Tells whether the mouse event in event is over self (mouseInView).
;
; @return C  set when it is
; ------------------------------------------------------------------------
contains_mouse:
        jsr     view_origin
        lda     event + EVENT_COLUMN
        LESS_SIGNED origin_x
        bmi     @out
        lda     origin_x
        clc
        ldy     #V_W
        adc     (self),y
        sta     origin_x
        lda     event + EVENT_COLUMN
        LESS_SIGNED origin_x
        bpl     @out

        lda     event + EVENT_ROW
        LESS_SIGNED origin_y
        bmi     @out
        lda     origin_y
        clc
        ldy     #V_H
        adc     (self),y
        sta     origin_y
        lda     event + EVENT_ROW
        LESS_SIGNED origin_y
        bpl     @out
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
; Selects self (TView::select): put in front if it has OF_TOP_SELECT, else
; made its owner's current view.
; ------------------------------------------------------------------------
select:
        ldy     #V_OPTIONS
        lda     (self),y
        and     #OF_SELECTABLE
        beq     @done
        lda     (self),y
        and     #OF_TOP_SELECT
        bne     make_first

        lda     self                    ; target and the stack: self
        sta     target
        pha
        lda     self+1
        sta     target+1
        pha
        jsr     owner_to_self
        beq     @none
        lda     #SELECT_NORMAL
        jsr     set_current
@none:
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Puts self in front of its owner's other views (TView::makeFirst),
; redraws it, and resets the owner's current view.
; ------------------------------------------------------------------------
make_first:
        ldy     #V_PREV
        lda     (self),y
        iny
        ora     (self),y
        beq     @current                ; in front already

        lda     self                    ; target and the stack: self
        sta     target
        pha
        lda     self+1
        sta     target+1
        pha
        jsr     owner_to_self
        beq     @none
        jsr     unlink
        jsr     link_front
@none:
        POP_SELF
        jsr     draw_view
@current:
        jmp     reset_if_selectable
