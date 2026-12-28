; Groups: views that hold views, as Turbo Vision's TGroup.
;
; The routines here work on the group in self; target is the view they
; take or give.

        .include "view.inc"
        .include "event.inc"
        .include "rect.inc"
        .include "overlay.inc"

        .export group_handle_event, group_set_state, group_valid
        .export group_change_bounds
        .export link_front, unlink, insert, remove, reset_current
        .export set_current
        .export set_state_of, select_next, first_to_target
        .export target_call, draw_view_of
        .export each_view, target_method, next_to_target, field_to_target
        .export self_to_target, link_to_target
        .export is_focused, is_active, set_it_of, clear_it_of

        .importzp r0, r1, self, target, event, vector_tmp
        .import call_method, view_draw, view_handle_event, view_set_state
        .import view_change_bounds, view_shutdown, draw_view, contains_mouse
        .import overlay                 ; overlay.s
        .import select, with_target, pop_self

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

        ; Shifted out: a view's first state and option bits, and
        ; set_current's mode.
        .assert SF_VISIBLE = 1 && OF_SELECTABLE = 1, error
        .assert V_OPTIONS = V_STATE + 1, error
        .assert SELECT_NORMAL = 0 && SELECT_ENTER = 1 && SELECT_LEAVE = 2, error

        .segment "BSS"

        OVERLAY OV_GROUP
        OV      child_rect, RECT_SIZE   ; a view's new rectangle, as it grows
        OV      grow_bits, 1
        OV      delta_x, 1              ; delta_y must follow delta_x (grow_view)
        OV      delta_y, 1
        OV      backwards, 1            ; select_next's
        OV      steps, 1
        OVERLAY_END OV_VIEW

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
; Draws a view again (draw_view on it), self kept; target is the view
; afterwards. draw_target does the same for target.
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
; Calls a routine with target as self. Keeps self and target (the routine
; keeps self); C comes back from it. With no target (0) it is not called,
; and C comes back clear.
;
; @param A  the routine, low byte (X high byte)
; ------------------------------------------------------------------------
target_call:
        sta     on_target + 1
        stx     on_target + 2
        jsr     with_target             ; the rest with self target
on_target:
        jsr     $0000
        ; Falls through to self_to_target.

; ------------------------------------------------------------------------
; Points target at self: the end of what runs with target as self, where
; the routine called may have changed target. Changes only A; keeps C.
; ------------------------------------------------------------------------
self_to_target:
        lda     self
        sta     target
        lda     self+1
        sta     target+1
        rts

; ------------------------------------------------------------------------
; Sets or clears a state bit of target, through its class. Keeps target.
;
; @param A  the SF_ bit
; @param X  0 to clear it (clear_it_of does), else set it (set_it_of)
; ------------------------------------------------------------------------
set_it_of:
        ldx     #1
        .byte   $2C                     ; BIT abs: skips the LDX
clear_it_of:
        ldx     #0
set_state_of:
        ldy     #CLASS_SET_STATE
        ; Falls through to target_method.

; ------------------------------------------------------------------------
; Calls an entry of target's class, as METHOD does for self's. Keeps self
; and target; A and X go to the method, and C comes back from it. With no
; target (0) nothing is called.
;
; @param Y  the entry (CLASS_)
; ------------------------------------------------------------------------
target_method:
        sta     method_a + 1            ; A waits in the code below
        lda     target+1                ; 0 only for none: no view is in
        beq     no_target               ; page 0
        PUSH_SELF
        lda     target
        sta     self
        lda     target+1
        sta     self+1
method_a:
        lda     #0
        jsr     call_method
        jsr     self_to_target
        jmp     pop_self                ; self again; A and C kept
no_target:
        clc
        rts

; ------------------------------------------------------------------------
; Calls the code after the JSR to it once for each of self's views, front
; to back, with target the view, until it comes back with C set; then
; returns to the caller's caller, with that C. Stopped so (C set), target
; is as the code left it; with all views done (C clear), target is 0.
;
; The view after is taken first, so the code may take target out of the
; group. Everything is kept on the stack: the code may come back here for
; another group. Its place is at $0105 from S in the code, the next
; view above it; what the caller's caller pushed starts at $0109.
; Changes A, X and Y.
; ------------------------------------------------------------------------
each_view:
        clc
        jsr     first_to_target
@view:
        beq     @done
        ldy     #V_NEXT + 1
        lda     (target),y
        pha
        dey
        lda     (target),y
        pha
        jsr     @call
        bcs     @stop
        pla
        sta     target
        pla                             ; 0 only for none
        sta     target+1
        bcc     @view                   ; always
@stop:
        pla
        pla
@done:
        pla                             ; the code's place: not gone back to
        pla
        rts
@call:
        tsx
        lda     $0106,x
        pha
        lda     $0105,x
        pha
        rts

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
; Keeps X and C.
;
; @return Z  set when there is none (target is then 0)
; @return A  its high byte
; ------------------------------------------------------------------------
field_to_target:
        lda     (self),y
        sta     target
        iny
        lda     (self),y                ; 0 only for none: no view is in
        sta     target+1                ; page 0
        rts

; ------------------------------------------------------------------------
; Points target at the view behind it, or (link_to_target) at the one in
; its link at offset Y. Changes X.
;
; @return Z  set when there is none (target is then 0)
; ------------------------------------------------------------------------
next_to_target:
        ldy     #V_NEXT
link_to_target:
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
; no owner afterwards. If it still was the current view after it was
; hidden (one run modally, which no other took the place of), its views
; are told that the focus is gone: an input line's cursor stops. A view
; that was invisible already is told nothing (an application ended by
; force, nothing of which is called).
; ------------------------------------------------------------------------
remove:
        ; Hidden first, so that it is not chosen as the current view.
        ldy     #V_STATE
        lda     (target),y
        pha
        and     #SF_VISIBLE             ; A is SF_VISIBLE if it is
        beq     @hidden
        jsr     clear_it_of
@hidden:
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
        pla                             ; its state, as it was
        pha
        lsr     a                       ; SF_VISIBLE
        bcc     @unlink
        jsr     is_focused           ; A SF_FOCUSED if self has it
        beq     @unlink
        jsr     clear_it_of
@unlink:
        jsr     unlink                  ; clears its owner too
        pla                             ; its state back
        ldy     #V_STATE
        sta     (target),y
inserted:                               ; also insert's way out
        rts

; ------------------------------------------------------------------------
; Puts target in front of self's views (TGroup::insert), draws it, and
; may make it current.
; ------------------------------------------------------------------------
insert:
        jsr     link_front

        jsr     is_active               ; A is SF_ACTIVE if it is
        beq     @shown
        jsr     set_it_of

@shown:
        ldy     #V_STATE
        lda     (target),y
        lsr     a                       ; SF_VISIBLE
        bcc     inserted
        jsr     draw_target
        ldy     #V_OPTIONS
        lda     (target),y
        lsr     a                       ; OF_SELECTABLE
        bcc     inserted
        ; Falls through to reset_current.

; ------------------------------------------------------------------------
; Makes the frontmost of self's views that is visible, enabled and
; selectable the current one (TGroup::resetCurrent), or none.
; ------------------------------------------------------------------------
reset_current:
        jsr     front_selectable        ; target: that view, or 0
        lda     #SELECT_NORMAL
        ; Falls through to set_current.

; ------------------------------------------------------------------------
; Makes target (or 0, none) self's current view (TGroup::setCurrent).
; Keeps target.
;
; @param A  SELECT_NORMAL, SELECT_ENTER (the old one stays selected) or
;           SELECT_LEAVE (the new one is not selected)
; ------------------------------------------------------------------------
set_current:
        ; Kept on the stack, as setting a state may come back here: the
        ; mode at $0103 from S, the new view under it.
        pha
        lda     target+1
        pha
        lda     target
        pha
        ldy     #G_CURRENT
        jsr     field_to_target         ; the old one: A its high byte
        tsx
        eor     $0102,x
        bne     @change
        lda     target
        eor     $0101,x
        beq     @same

@change:
        ; The old view loses the focus, and its selection unless the mode
        ; is SELECT_ENTER.
        lda     target+1                ; 0 only for none
        beq     @new
        jsr     is_focused           ; A SF_FOCUSED if it has
        beq     @deselect
        jsr     clear_it_of
@deselect:
        tsx
        lda     $0103,x
        lsr     a                       ; SELECT_ENTER
        bcs     @new
        lda     #SF_SELECTED
        jsr     clear_it_of

@new:
        ; The new view becomes current, is selected unless the mode is
        ; SELECT_LEAVE, and gets the focus if the group has it.
        pla
        sta     target
        ldy     #G_CURRENT
        sta     (self),y
        iny
        pla                             ; 0 only for none
        sta     target+1
        sta     (self),y
        beq     @done
        pla
        pha
        cmp     #SELECT_LEAVE
        beq     @focus
        lda     #SF_SELECTED
        jsr     set_it_of
@focus:
        jsr     is_focused           ; A SF_FOCUSED if it has
        beq     @done
        jsr     set_it_of
        .byte   $2C                     ; BIT abs: skips the two PLAs
@same:
        pla
        pla
@done:
        pla
        rts

; ------------------------------------------------------------------------
; Tells whether self has the focus, or (is_active) is active. Keeps X.
;
; @return Z  clear when it has, or is
; @return A  SF_FOCUSED, or SF_ACTIVE; else 0
; ------------------------------------------------------------------------
is_focused:
        lda     #SF_FOCUSED
        .byte   $2C                     ; BIT abs: skips the LDA
is_active:
        lda     #SF_ACTIVE
        ldy     #V_STATE
        and     (self),y
        rts

; ------------------------------------------------------------------------
; Points target at the frontmost of self's views that can be selected,
; or at none (0).
; ------------------------------------------------------------------------
front_selectable:
        jsr     each_view               ; the rest for each, until one can
        ; Falls through to can_select.

; ------------------------------------------------------------------------
; Tells whether target can be selected: selectable, visible and enabled.
;
; @return C  set when it can
; ------------------------------------------------------------------------
can_select:
        ldy     #V_OPTIONS
        lda     (target),y
        lsr     a                       ; OF_SELECTABLE
        bcc     @done
        dey                             ; V_STATE
        lda     (target),y
        and     #SF_VISIBLE | SF_DISABLED
        cmp     #SF_VISIBLE
        beq     @done                   ; with C set
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Sets or clears a state bit of self (TGroup::setState): SF_ACTIVE goes
; on to all its views, SF_FOCUSED to the current one. Keeps X for the
; other bits.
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
        tax
        pla

        cmp     #SF_ACTIVE
        beq     @all
        cmp     #SF_FOCUSED
        bne     @done

        ldy     #G_CURRENT
        jsr     field_to_target         ; keeps X
        beq     @done
        lda     #SF_FOCUSED
        jmp     set_state_of

@all:
        ; X waits on the stack, as a view may be a group that comes here.
        txa
        pha
        jsr     @views
        pla
@done:
        rts
@views:
        jsr     each_view               ; the rest for each view
        tsx
        lda     $0109,x
        tax
        lda     #SF_ACTIVE
        jsr     set_state_of
        clc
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
        ; A loop of its own, not each_view's: every event comes through
        ; here, at each group on its way.
        jsr     first_to_target
        beq     passed
@view:
        ; The next is taken first, as passing may move target.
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
        rts

; ------------------------------------------------------------------------
; Sets target to self's frontmost visible view under the pointer, or 0.
; ------------------------------------------------------------------------
view_under_mouse:
        jsr     each_view               ; the rest for each, until one is
        ldy     #V_STATE
        lda     (target),y
        lsr     a                       ; SF_VISIBLE
        bcc     passed
        lda     #<contains_mouse
        ldx     #>contains_mouse
        jmp     target_call

; ------------------------------------------------------------------------
; Gives target (or 0, nobody) the event, if self's phase and target's
; options, state and event mask let it have it (doHandleEvent).
; ------------------------------------------------------------------------
pass_event:
        lda     target+1                ; 0 only for none
        beq     passed

        ; A disabled view gets no mouse, keys or commands.
        ldy     #V_STATE
        lda     (target),y
        and     #SF_DISABLED
        beq     @phase
        lda     event + EVENT_TYPE
        and     #EV_MOUSE | EV_KEY_DOWN | EV_COMMAND
        bne     passed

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
        beq     passed

@mask:
        ldy     #V_EVMASK
        lda     (target),y
        and     event + EVENT_TYPE
        beq     passed
        ldy     #CLASS_HANDLE_EVENT
        jmp     target_method
passed:                                 ; also view_under_mouse's way out
        rts

; ------------------------------------------------------------------------
; Asks each of self's views whether a command may go ahead (TGroup::valid).
;
; @param A  the command
; @return C  set when one refuses
; ------------------------------------------------------------------------
group_valid:
        ; The command waits on the stack, as a view may be a group that
        ; comes here.
        pha
        jsr     @views
        pla
        rts
@views:
        jsr     each_view               ; the rest for each, until one refuses
        tsx
        lda     $0109,x
        ldy     #CLASS_VALID
        jmp     target_method

; ------------------------------------------------------------------------
; Gives self a new place and size (TGroup::changeBounds): its views move
; and grow with its right and bottom edges as their grow modes say.
;
; @param r0  the rectangle, in its owner
; ------------------------------------------------------------------------
group_change_bounds:
        ; The size until now goes on the stack, as a view inside may be a
        ; group that comes here.
        ldy     #V_W
        lda     (self),y
        pha
        iny
        lda     (self),y
        pha
        jsr     view_change_bounds
        jsr     @views
        pla
        pla
        rts
@views:
        jsr     each_view               ; the rest for each view
        ; Falls through to grow_view.

; ------------------------------------------------------------------------
; Moves target's edges by the change of self's size, as its grow mode
; says: each_view's code, the size self had on the stack, its height at
; $0109 and its width at $010A from S. With the size as it was (self only
; moved) the views, placed relative to it, need nothing.
;
; @return C  clear
; ------------------------------------------------------------------------
grow_view:
        tsx
        ldy     #V_W
        lda     (self),y
        sec
        sbc     $010A,x
        sta     delta_x
        iny
        lda     (self),y
        sec
        sbc     $0109,x
        sta     delta_y
        ora     delta_x
        beq     @done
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
        clc
        rts

; ------------------------------------------------------------------------
; Selects the next selectable view in insertion order (TGroup::selectNext).
; The first inserted is the backmost, so forwards goes towards the front,
; wrapping to the back. With no other to select, the current one is
; selected again, which changes nothing.
;
; @param A  0 forwards, else backwards
; ------------------------------------------------------------------------
select_next:
        sta     backwards
        ldy     #G_CURRENT
        jsr     field_to_target
        lda     #0
        sta     steps

@step:
        dec     steps                   ; at most 255 steps
        beq     @done
        jsr     step_target
        jsr     can_select
        bcc     @step

        lda     #<select
        ldx     #>select
        jmp     target_call
@done:
        rts

; ------------------------------------------------------------------------
; Steps target forwards or backwards in insertion order, wrapping at the
; ends; from none, to the first. In a group with no views it stays none.
; ------------------------------------------------------------------------
step_target:
        lda     target+1                ; 0 only for none
        beq     @wrap
        ldy     #V_PREV
        lda     backwards
        beq     @link
        ldy     #V_NEXT
@link:
        jsr     link_to_target
        bne     @done

@wrap:
        ; Forwards wraps to the backmost view, backwards to the frontmost.
        jsr     first_to_target
        beq     @done
        lda     backwards
        bne     @done
@back:
        ldy     #V_NEXT + 1
        lda     (target),y              ; 0 only for none
        beq     @done
        jsr     next_to_target
        bne     @back                   ; always
@done:
        rts
