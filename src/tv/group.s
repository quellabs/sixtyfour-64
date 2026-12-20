; Groups: views that hold views, as Turbo Vision's TGroup.
;
; The routines here work on the group in self; target is the view they
; take or give.

        .include "view.inc"
        .include "event.inc"
        .include "rect.inc"

        .export group_handle_event, group_set_state, group_valid
        .export group_change_bounds
        .export link_front, unlink, insert, remove, reset_current
        .export set_current
        .export set_state_of, select_next, first_to_target
        .export target_call, draw_view_of

        .importzp r0, r1, self, target, event, vector_tmp
        .import call_method, view_draw, view_handle_event, view_set_state
        .import view_change_bounds, view_shutdown, draw_view, contains_mouse
        .import select

        .segment "RODATA"

        ; grow_view's loop takes GF_ bit n for rectangle byte n.
        .assert GF_GROW_LO_X = 1 << RECT_AX && GF_GROW_LO_Y = 1 << RECT_AY, error
        .assert GF_GROW_HI_X = 1 << RECT_BX && GF_GROW_HI_Y = 1 << RECT_BY, error
        .assert RECT_AX = 0 && RECT_BY = 3, error

        ; grow_view steps through V_X and V_Y, and V_W and V_H, two on.
        .assert V_Y = V_X + 1 && V_W = V_X + 2 && V_H = V_Y + 2, error

        ; pass_event shifts the phase out and OF_POST_PROCESS down.
        .assert PH_PRE_PROCESS = 1 && PH_POST_PROCESS = 2, error
        .assert OF_PRE_PROCESS * 2 = OF_POST_PROCESS, error

        .segment "BSS"

method_a:   .res 1              ; target_method's A
state_bit:  .res 1              ; set_state_of's and group_set_state's
state_on:   .res 1              ; arguments, while they are passed on
command:    .res 1              ; group_valid's
child_rect: .res RECT_SIZE      ; a view's new rectangle, as it grows
grow_bits:  .res 1
delta_x:    .res 1              ; delta_y must follow delta_x (grow_view)
delta_y:    .res 1
backwards:  .res 1              ; select_next's
start:      .res 2
steps:      .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Links target in at the front of self's views, as one of them.
; ------------------------------------------------------------------------
link_front:
        ldy     #V_OWNER
        lda     self
        sta     (target),y
        iny
        lda     self+1
        sta     (target),y

        ; No prev; next is the old first.
        lda     #0
        ldy     #V_PREV
        sta     (target),y
        iny
        sta     (target),y
        ldy     #G_FIRST
        lda     (self),y
        sta     vector_tmp
        ldy     #V_NEXT
        sta     (target),y
        ldy     #G_FIRST + 1
        lda     (self),y
        sta     vector_tmp + 1
        ldy     #V_NEXT + 1
        sta     (target),y

        ; The old first's prev is target.
        ora     vector_tmp
        beq     @first
        ldy     #V_PREV
        lda     target
        sta     (vector_tmp),y
        iny
        lda     target+1
        sta     (vector_tmp),y
@first:
        ldy     #G_FIRST
        lda     target
        sta     (self),y
        iny
        lda     target+1
        sta     (self),y
        rts

; ------------------------------------------------------------------------
; Calls an entry of target's class, as METHOD does for self's. Keeps self;
; A and X go to the method, and C comes back from it.
;
; @param Y  the entry (CLASS_)
; ------------------------------------------------------------------------
target_method:
        pha
        lda     #<call_method
        sta     on_target + 1
        lda     #>call_method
        sta     on_target + 2
        pla
        jmp     as_target

; ------------------------------------------------------------------------
; Draws a view again (draw_view on it), self kept. Changes target.
; draw_target does the same for target.
;
; @param A  the view, low byte (X high byte)
; ------------------------------------------------------------------------
draw_view_of:
        sta     target
        stx     target+1
draw_target:
        lda     #<draw_view
        ldx     #>draw_view
        ; Falls through to target_call.

; ------------------------------------------------------------------------
; Calls a routine with target as self. Keeps self; C comes back from it.
;
; @param A  the routine, low byte (X high byte)
; ------------------------------------------------------------------------
target_call:
        sta     on_target + 1
        stx     on_target + 2
as_target:
        sta     method_a
        PUSH_SELF
        lda     target
        sta     self
        lda     target+1
        sta     self+1
        lda     method_a
        jsr     on_target
        POP_SELF
        rts
on_target:
        jmp     $0000

; ------------------------------------------------------------------------
; Points target at the group self's first (frontmost) view.
;
; @return Z  set when it has none (target is then 0)
; ------------------------------------------------------------------------
first_to_target:
        ldy     #G_FIRST
        ; Falls through to field_to_target.

; ------------------------------------------------------------------------
; Points target at the view at offset Y of self (G_FIRST, G_CURRENT).
;
; @return Z  set when there is none (target is then 0)
; ------------------------------------------------------------------------
field_to_target:
        lda     (self),y
        sta     target
        iny
        lda     (self),y                ; 0 only for none: no view is in
        sta     target+1                ; page 0
        rts

; ------------------------------------------------------------------------
; Points target at the view behind it. Changes X.
;
; @return Z  set when there is none (target is then 0)
; ------------------------------------------------------------------------
next_to_target:
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y              ; 0 only for none
        sta     target+1
        stx     target
        rts

; ------------------------------------------------------------------------
; Takes target out of self's list of views, and clears its links.
; ------------------------------------------------------------------------
unlink:
        ; Prev's next (or the group's first) becomes target's next. With
        ; no prev, vector_tmp points G_FIRST - V_NEXT into self, so that
        ; its "next" is the group's first.
        ldy     #V_PREV
        jsr     link_to_tmp
        bne     @behind_prev
        lda     self
        clc
        adc     #G_FIRST - V_NEXT
        sta     vector_tmp
        lda     self+1
        adc     #0
        sta     vector_tmp + 1
@behind_prev:
        ldy     #V_NEXT + 1
        jsr     copy_link

        ; Next's prev becomes target's prev.
        jsr     link_to_tmp             ; Y is V_NEXT
        beq     @clear
        ldy     #V_PREV + 1
        jsr     copy_link

@clear:
        lda     #0
        ldy     #V_OWNER
@byte:
        sta     (target),y
        iny
        cpy     #V_PREV + 2
        bne     @byte
        rts

; ------------------------------------------------------------------------
; Points vector_tmp at the view in target's link at offset Y. Moves Y on
; by 1.
;
; @return Z  set when there is none
; ------------------------------------------------------------------------
link_to_tmp:
        lda     (target),y
        sta     vector_tmp
        iny
        lda     (target),y              ; 0 only for none
        sta     vector_tmp + 1
        rts

; ------------------------------------------------------------------------
; Copies target's link at offset Y - 1 (2 bytes) into (vector_tmp)'s.
; Moves Y back by 1.
;
; @param Y  the link's high byte
; ------------------------------------------------------------------------
copy_link:
        lda     (target),y
        sta     (vector_tmp),y
        dey
        lda     (target),y
        sta     (vector_tmp),y
        rts

; ------------------------------------------------------------------------
; Takes target out of self (TGroup::remove). It keeps its state and has
; no owner afterwards.
; ------------------------------------------------------------------------
remove:
        ; Hidden first, so that it is not chosen as the current view.
        ldy     #V_STATE
        lda     (target),y
        pha
        and     #SF_VISIBLE             ; A is SF_VISIBLE if it is
        beq     @hidden
        ldx     #0
        jsr     set_state_of
@hidden:
        pla
        tax

        ldy     #G_CURRENT
        lda     (self),y
        cmp     target
        bne     @unlink
        iny
        lda     (self),y
        cmp     target+1
        bne     @unlink
        lda     #0
        sta     (self),y
        dey
        sta     (self),y
@unlink:
        jsr     unlink                  ; clears its owner too
        txa                             ; its state back
        ldy     #V_STATE
        sta     (target),y
        rts

; ------------------------------------------------------------------------
; Sets or clears a state bit of target, through its class. Keeps target.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
set_state_of:
        tay
        lda     target+1
        pha
        lda     target
        pha
        tya
        ldy     #CLASS_SET_STATE
        jsr     target_method
        pla
        sta     target
        pla
        sta     target+1
state_of_done:
        rts

; ------------------------------------------------------------------------
; Puts target in front of self's views (TGroup::insert), draws it, and
; may make it current.
; ------------------------------------------------------------------------
insert:
        jsr     link_front

        ldy     #V_STATE
        lda     (self),y
        and     #SF_ACTIVE              ; A is SF_ACTIVE if it is
        beq     @shown
        ldx     #1
        jsr     set_state_of

@shown:
        ldy     #V_STATE
        lda     (target),y
        and     #SF_VISIBLE
        beq     state_of_done
        jsr     draw_target
        ldy     #V_OPTIONS
        lda     (target),y
        and     #OF_SELECTABLE
        beq     state_of_done
        ; Falls through to reset_current.

; ------------------------------------------------------------------------
; Makes the frontmost of self's views that is visible, enabled and
; selectable the current one (TGroup::resetCurrent), or none.
; ------------------------------------------------------------------------
reset_current:
        jsr     first_to_target
        beq     @found
@view:
        ldy     #V_STATE
        lda     (target),y
        and     #SF_VISIBLE | SF_DISABLED
        cmp     #SF_VISIBLE
        bne     @next
        ldy     #V_OPTIONS
        lda     (target),y
        and     #OF_SELECTABLE
        bne     @found
@next:
        jsr     next_to_target
        bne     @view

@found:
        lda     #SELECT_NORMAL
        ; fall through

; ------------------------------------------------------------------------
; Makes target (or 0, none) self's current view (TGroup::setCurrent).
;
; @param A  SELECT_NORMAL, SELECT_ENTER (the old one stays selected) or
;           SELECT_LEAVE (the new one is not selected)
; ------------------------------------------------------------------------
set_current:
        ; Kept on the stack, as setting a state may come back here:
        ; $0105 the mode, $0103 the new view, $0101 the old one.
        pha
        lda     target+1
        pha
        lda     target
        pha
        ldy     #G_CURRENT + 1
        lda     (self),y
        pha
        dey
        lda     (self),y
        pha

        tsx
        lda     $0101,x
        cmp     $0103,x
        bne     @change
        lda     $0102,x
        cmp     $0104,x
        beq     @done
@change:
        jsr     old_loses
        jsr     new_gets
@done:
        pla
        pla
        pla
        sta     target
        pla
        sta     target+1
        pla
        rts

; ------------------------------------------------------------------------
; set_current's first half: the old view loses the focus, and its
; selection unless the mode is SELECT_ENTER.
; ------------------------------------------------------------------------
old_loses:
        ; The caller's locals are 2 bytes further, past the return address.
        tsx
        lda     $0103,x
        sta     target
        lda     $0104,x                 ; 0 only for none
        sta     target+1
        beq     @done

        jsr     group_focused
        beq     @selected
        lda     #SF_FOCUSED
        ldx     #0
        jsr     set_state_of
@selected:
        tsx
        lda     $0107,x
        cmp     #SELECT_ENTER
        beq     @done
        lda     #SF_SELECTED
        ldx     #0
        jsr     set_state_of
@done:
        rts

; ------------------------------------------------------------------------
; set_current's second half: the new view becomes current, is selected
; unless the mode is SELECT_LEAVE, and gets the focus if the group has it.
; ------------------------------------------------------------------------
new_gets:
        tsx
        ldy     #G_CURRENT
        lda     $0105,x
        sta     target
        sta     (self),y
        iny
        lda     $0106,x                 ; 0 only for none
        sta     target+1
        sta     (self),y
        beq     @done

        tsx
        lda     $0107,x
        cmp     #SELECT_LEAVE
        beq     @focus
        lda     #SF_SELECTED
        ldx     #1
        jsr     set_state_of
@focus:
        jsr     group_focused
        beq     @done
        lda     #SF_FOCUSED
        ldx     #1
        jmp     set_state_of
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether self has the focus.
;
; @return Z  clear when it has
; ------------------------------------------------------------------------
group_focused:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        rts

; ------------------------------------------------------------------------
; Sets or clears a state bit of self (TGroup::setState): SF_ACTIVE goes
; on to all its views, SF_FOCUSED to the current one.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
group_set_state:
        pha
        tay
        txa
        pha
        tya
        jsr     view_set_state
        pla
        sta     state_on
        pla
        sta     state_bit

        cmp     #SF_ACTIVE
        beq     @all
        cmp     #SF_FOCUSED
        bne     @done

        ldy     #G_CURRENT
        jsr     field_to_target
        beq     @done
        lda     state_bit
        ldx     state_on
        jmp     set_state_of

@all:
        jsr     first_to_target
        beq     @done
@view:
        lda     state_on
        pha
        tax
        lda     state_bit
        pha
        jsr     set_state_of
        pla
        sta     state_bit
        pla
        sta     state_on
        jsr     next_to_target
        bne     @view
@done:
        rts

; ------------------------------------------------------------------------
; Passes the event on (TGroup::handleEvent): keys and commands to the
; pre-processing views, the current view and the post-processing views;
; mouse events to the frontmost view under the pointer; the rest to all.
; ------------------------------------------------------------------------
group_handle_event:
        jsr     view_handle_event

        lda     event + EVENT_TYPE
        and     #EV_KEY_DOWN | EV_COMMAND
        beq     @other

        lda     #PH_PRE_PROCESS
        jsr     phase_to_all
        jsr     focused_phase
        ldy     #G_CURRENT
        jsr     field_to_target
        jsr     pass_event
        lda     #PH_POST_PROCESS
        jsr     phase_to_all
        jmp     focused_phase

@other:
        jsr     focused_phase
        lda     event + EVENT_TYPE
        and     #EV_MOUSE
        beq     pass_to_all
        jsr     view_under_mouse
        jmp     pass_event

; ------------------------------------------------------------------------
; Sets self's phase to PH_FOCUSED; set_phase sets it to A.
;
; @param A  PH_ (set_phase)
; ------------------------------------------------------------------------
focused_phase:
        lda     #PH_FOCUSED
set_phase:
        ldy     #G_PHASE
        sta     (self),y
        rts

; ------------------------------------------------------------------------
; Sets self's phase, then passes the event to each of its views.
;
; @param A  PH_
; ------------------------------------------------------------------------
phase_to_all:
        jsr     set_phase
        ; fall through

; ------------------------------------------------------------------------
; Passes the event to each of self's views, front to back.
; ------------------------------------------------------------------------
pass_to_all:
        jsr     first_to_target
        beq     @done
@view:
        ; Next taken first, as passing may move target.
        ldy     #V_NEXT + 1
        lda     (target),y
        pha
        dey
        lda     (target),y
        pha
        jsr     pass_event
        pla
        sta     target
        pla                             ; 0 only for none
        sta     target+1
        bne     @view
@done:
        rts

; ------------------------------------------------------------------------
; Sets target to self's frontmost visible view under the pointer, or 0.
; ------------------------------------------------------------------------
view_under_mouse:
        jsr     first_to_target
        beq     @done
@view:
        ldy     #V_STATE
        lda     (target),y
        and     #SF_VISIBLE
        beq     @next
        lda     #<contains_mouse
        ldx     #>contains_mouse
        jsr     target_call
        bcs     @done
@next:
        jsr     next_to_target
        bne     @view
@done:
        rts

; ------------------------------------------------------------------------
; Gives target (or 0, nobody) the event, if self's phase and target's
; options, state and event mask let it have it (doHandleEvent).
; ------------------------------------------------------------------------
pass_event:
        lda     target+1                ; 0 only for none
        beq     @done

        ; A disabled view gets no mouse, keys or commands.
        ldy     #V_STATE
        lda     (target),y
        and     #SF_DISABLED
        beq     @phase
        lda     event + EVENT_TYPE
        and     #EV_MOUSE | EV_KEY_DOWN | EV_COMMAND
        bne     @done

@phase:
        ; Before and after the current view, only the views that ask.
        ldy     #G_PHASE
        lda     (self),y
        beq     @mask
        lsr     a                       ; C set for PH_PRE_PROCESS
        lda     #OF_POST_PROCESS
        bcc     @option
        lsr     a                       ; OF_PRE_PROCESS
@option:
        ldy     #V_OPTIONS
        and     (target),y
        beq     @done

@mask:
        ldy     #V_EVMASK
        lda     (target),y
        and     event + EVENT_TYPE
        beq     @done
        ldy     #CLASS_HANDLE_EVENT
        jsr     target_method
@done:
        rts

; ------------------------------------------------------------------------
; Asks each of self's views whether a command may go ahead (TGroup::valid).
;
; @param A  the command
; @return C  set when one refuses
; ------------------------------------------------------------------------
group_valid:
        sta     command
        jsr     first_to_target
        beq     @valid
@view:
        ldy     #V_NEXT + 1
        lda     (target),y
        pha
        dey
        lda     (target),y
        pha
        lda     command
        pha
        ldy     #CLASS_VALID
        jsr     target_method
        pla
        sta     command
        pla
        sta     target
        pla                             ; 0 only for none
        sta     target+1
        bcs     @refused
        bne     @view
@valid:
        clc
@refused:
        rts

; ------------------------------------------------------------------------
; Gives self a new place and size (TGroup::changeBounds): its views move
; and grow with its right and bottom edges as their grow modes say.
;
; @param r0  the rectangle, in its owner
; ------------------------------------------------------------------------
group_change_bounds:
        ; The width and height changes go on the stack, as a view inside
        ; may be a group that recurses here.
        ldy     #RECT_BX
        lda     (r0),y
        ldy     #RECT_AX
        sec
        sbc     (r0),y
        ldy     #V_W
        sec
        sbc     (self),y
        pha
        ldy     #RECT_BY
        lda     (r0),y
        ldy     #RECT_AY
        sec
        sbc     (r0),y
        ldy     #V_H
        sec
        sbc     (self),y
        pha
        jsr     view_change_bounds

        ; Moved only: the views, placed relative to it, need nothing.
        tsx
        lda     $0101,x
        ora     $0102,x
        beq     @done
        jsr     first_to_target
        beq     @done
@view:
        ldy     #V_NEXT + 1
        lda     (target),y
        pha
        dey
        lda     (target),y
        pha
        jsr     grow_view
        pla
        sta     target
        pla                             ; 0 only for none
        sta     target+1
        bne     @view
@done:
        pla
        pla
        rts

; ------------------------------------------------------------------------
; Moves target's edges by the size change, as its grow mode says. The
; changes are on the stack: height at $0105, width at $0106 from S.
; ------------------------------------------------------------------------
grow_view:
        tsx
        lda     $0106,x
        sta     delta_x
        lda     $0105,x
        sta     delta_y
        ldy     #V_GROW
        lda     (target),y
        sta     grow_bits
        beq     @done

        ; Its rectangle, the columns then the rows.
        ldy     #V_X
@axis:
        lda     (target),y
        sta     child_rect + RECT_AX - V_X,y
        iny
        iny
        clc
        adc     (target),y              ; the width, then the height
        sta     child_rect + RECT_BX - V_W,y
        dey
        cpy     #V_W
        bne     @axis

        ; GF_ bit n moves byte n of the rectangle: by delta_x for the
        ; even bytes (the columns), by delta_y for the odd ones.
        ldx     #RECT_AX
@edge:
        lsr     grow_bits
        bcc     @next
        txa
        and     #1
        tay
        lda     child_rect,x
        clc
        adc     delta_x,y
        sta     child_rect,x
@next:
        inx
        cpx     #RECT_SIZE
        bne     @edge

        lda     #<child_rect
        sta     r0
        lda     #>child_rect
        sta     r0+1
        ldy     #CLASS_CHANGE_BOUNDS
        jsr     target_method
@done:
        rts

; ------------------------------------------------------------------------
; Selects the next selectable view in insertion order (TGroup::selectNext).
; The first inserted is the backmost, so forwards goes towards the front,
; wrapping to the back.
;
; @param A  0 forwards, else backwards
; ------------------------------------------------------------------------
select_next:
        sta     backwards
        ldy     #G_FIRST + 1
        lda     (self),y
        beq     @done
        ldy     #G_CURRENT
        jsr     field_to_target
        lda     target
        sta     start
        lda     target+1
        sta     start+1
        lda     #0
        sta     steps

@step:
        dec     steps                   ; at most 255 steps
        beq     @done
        jsr     step_target
        lda     target
        cmp     start
        bne     @check
        lda     target+1
        cmp     start+1
        beq     @done                   ; round to where it began
@check:
        ldy     #V_OPTIONS
        lda     (target),y
        and     #OF_SELECTABLE
        beq     @step
        ldy     #V_STATE
        lda     (target),y
        and     #SF_VISIBLE | SF_DISABLED
        cmp     #SF_VISIBLE
        bne     @step

        lda     #<select
        ldx     #>select
        jsr     target_call
@done:
        rts

; ------------------------------------------------------------------------
; Steps target forwards or backwards in insertion order, wrapping at the
; ends; from none, to the first.
; ------------------------------------------------------------------------
step_target:
        lda     target+1                ; 0 only for none
        beq     @wrap
        ldy     #V_PREV
        lda     backwards
        beq     @link
        ldy     #V_NEXT
@link:
        lda     (target),y
        tax
        iny
        lda     (target),y              ; 0 only for none
        sta     target+1
        stx     target
        bne     @done

@wrap:
        ; Forwards wraps to the backmost view, backwards to the frontmost.
        jsr     first_to_target
        lda     backwards
        bne     @done
@back:
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y
        beq     @done
        sta     target+1
        stx     target
        bne     @back
@done:
        rts
