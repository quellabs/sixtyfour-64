; Groups (docs/plan.md, "Step 3"): views that hold views, as Turbo
; Vision's TGroup. Putting views in and taking them out, the current view,
; state passed on to the views, and events passed on: focused ones (keys
; and commands) to the views that pre-process, the current view and the
; views that post-process; mouse events to the view under the pointer;
; the rest to all.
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

        .importzp r0, r1, self, target, event
        .import call_method, view_draw, view_handle_event, view_set_state
        .import view_change_bounds, view_shutdown, draw_view, contains_mouse
        .import select

        .segment "RODATA"

; A plain group's class: Turbo Vision's TGroup.

        .segment "ZEROPAGE"

vector_tmp: .res 2              ; a neighbour, while links change

        .segment "BSS"

method_a:   .res 1              ; target_method's A
state_bit:  .res 1              ; set_state_of's and group_set_state's
state_on:   .res 1              ; arguments, while they are passed on
command:    .res 1              ; group_valid's
child_rect: .res RECT_SIZE      ; a view's new rectangle, as it grows
grow_bits:  .res 1
delta_x:    .res 1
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

        ; Nothing in front of it; behind it, the one that was first.
        lda     #0
        ldy     #V_PREV
        sta     (target),y
        iny
        sta     (target),y
        ldy     #G_FIRST
        lda     (self),y
        ldy     #V_NEXT
        sta     (target),y
        ldy     #G_FIRST + 1
        lda     (self),y
        ldy     #V_NEXT + 1
        sta     (target),y

        ; That one has target in front of it now.
        ldy     #V_NEXT
        lda     (target),y
        sta     vector_tmp
        iny
        lda     (target),y
        sta     vector_tmp + 1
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
; Calls an entry of target's class, as METHOD does for self's: self is
; target meanwhile, and kept. A and X go to the method as they are;
; what it returns in C comes back.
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
;
; @param A  the view, low byte (X high byte)
; ------------------------------------------------------------------------
draw_view_of:
        sta     target
        stx     target+1
        lda     #<draw_view
        ldx     #>draw_view
        ; Falls through to target_call.

; ------------------------------------------------------------------------
; Calls a routine with self target meanwhile; self is kept, and what the
; routine returns in C comes back.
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
        lda     (self),y
        sta     target
        iny
        lda     (self),y
        sta     target+1
        ora     target
        rts

; ------------------------------------------------------------------------
; Takes target out of self's list of views, and clears its links.
; ------------------------------------------------------------------------
unlink:
        ; The one in front of it now has the one behind it behind it.
        ldy     #V_PREV
        lda     (target),y
        sta     vector_tmp
        iny
        lda     (target),y
        sta     vector_tmp + 1
        ora     vector_tmp
        bne     @behind_prev
        ldy     #V_NEXT
        lda     (target),y
        ldy     #G_FIRST
        sta     (self),y
        ldy     #V_NEXT + 1
        lda     (target),y
        ldy     #G_FIRST + 1
        sta     (self),y
        jmp     @front_of_next
@behind_prev:
        ldy     #V_NEXT
        lda     (target),y
        sta     (vector_tmp),y
        iny
        lda     (target),y
        sta     (vector_tmp),y

@front_of_next:
        ; And the one behind it has the one in front of it in front.
        ldy     #V_NEXT
        lda     (target),y
        sta     vector_tmp
        iny
        lda     (target),y
        sta     vector_tmp + 1
        ora     vector_tmp
        beq     @clear
        ldy     #V_PREV
        lda     (target),y
        sta     (vector_tmp),y
        iny
        lda     (target),y
        sta     (vector_tmp),y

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
; Puts target in front of self's views (TGroup::insert): it shares the
; group's being active, is drawn, and may become the current view.
; ------------------------------------------------------------------------
insert:
        jsr     link_front

        ldy     #V_STATE
        lda     (self),y
        and     #SF_ACTIVE
        beq     @shown
        lda     #SF_ACTIVE
        ldx     #1
        jsr     set_state_of

@shown:
        ldy     #V_STATE
        lda     (target),y
        and     #SF_VISIBLE
        beq     @done
        lda     #<draw_view
        ldx     #>draw_view
        jsr     target_call
        ldy     #V_OPTIONS
        lda     (target),y
        and     #OF_SELECTABLE
        beq     @done
        jmp     reset_current
@done:
        rts

; ------------------------------------------------------------------------
; Takes target out of self (TGroup::remove): its place is drawn again and
; another view may become current. It keeps its state, and has no owner
; afterwards.
; ------------------------------------------------------------------------
remove:
        lda     target+1
        pha
        lda     target
        pha

        ; Hidden first, so that it is not chosen as the current view.
        ldy     #V_STATE
        lda     (target),y
        pha
        and     #SF_VISIBLE
        beq     @hidden
        lda     #SF_VISIBLE
        ldx     #0
        jsr     set_state_of
@hidden:
        pla
        tax
        pla
        sta     target
        pla
        sta     target+1

        ; No longer current, and out of the list, with its state back.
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
        jsr     unlink                  ; which clears its owner too
        txa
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
        sta     state_bit
        lda     target+1
        pha
        lda     target
        pha
        lda     state_bit
        ldy     #CLASS_SET_STATE
        jsr     target_method
        pla
        sta     target
        pla
        sta     target+1
        rts

; ------------------------------------------------------------------------
; Makes the frontmost of self's views that is visible, enabled and
; selectable the current one (TGroup::resetCurrent), or none.
; ------------------------------------------------------------------------
reset_current:
        jsr     first_to_target

@view:
        lda     target
        ora     target+1
        beq     @found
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
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y
        sta     target+1
        stx     target
        jmp     @view

@found:
        lda     #SELECT_NORMAL
        ; fall through

; ------------------------------------------------------------------------
; Makes target (or 0, none) self's current view (TGroup::setCurrent): the
; old one loses the focus and its selection, the new one gets them.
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
; set_current's first half: the old view loses the focus, if the group
; has it, and its selection, unless the mode is SELECT_ENTER.
; ------------------------------------------------------------------------
old_loses:
        ; Our caller's locals are 2 bytes further: the return address.
        tsx
        lda     $0103,x
        sta     target
        lda     $0104,x
        sta     target+1
        ora     target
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
; set_current's second half: the new view is selected, unless the mode is
; SELECT_LEAVE, becomes current, and gets the focus if the group has it.
; ------------------------------------------------------------------------
new_gets:
        tsx
        lda     $0105,x
        sta     target
        lda     $0106,x
        sta     target+1

        ; Current, whether there is one or not.
        ldy     #G_CURRENT
        lda     target
        sta     (self),y
        iny
        lda     target+1
        sta     (self),y
        ora     target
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
; Sets or clears a state bit of self and passes it on (TGroup::setState):
; being active to all its views, the focus to its current one.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
group_set_state:
        sta     state_bit
        pha
        txa
        pha
        lda     state_bit
        jsr     view_set_state
        pla
        sta     state_on
        pla
        sta     state_bit

        cmp     #SF_ACTIVE
        beq     @all
        cmp     #SF_FOCUSED
        bne     @done

        ; The focus: to the current view.
        ldy     #G_CURRENT
        lda     (self),y
        sta     target
        iny
        lda     (self),y
        sta     target+1
        ora     target
        beq     @done
        lda     state_bit
        ldx     state_on
        jmp     set_state_of

@all:
        jsr     first_to_target
@view:
        lda     target
        ora     target+1
        beq     @done
        lda     state_on
        pha
        lda     state_bit
        pha
        ldx     state_on
        jsr     set_state_of
        pla
        sta     state_bit
        pla
        sta     state_on
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y
        sta     target+1
        stx     target
        jmp     @view
@done:
        rts

; ------------------------------------------------------------------------
; Passes the event in event on (TGroup::handleEvent): keys and commands
; to the views that pre-process, the current view, and the views that
; post-process; mouse events to the frontmost view under the pointer;
; broadcasts to all.
; ------------------------------------------------------------------------
group_handle_event:
        jsr     view_handle_event

        lda     event + EVENT_TYPE
        and     #EV_KEY_DOWN | EV_COMMAND
        beq     @other

        lda     #PH_PRE_PROCESS
        jsr     set_phase
        jsr     pass_to_all
        lda     #PH_FOCUSED
        jsr     set_phase
        ldy     #G_CURRENT
        lda     (self),y
        sta     target
        iny
        lda     (self),y
        sta     target+1
        jsr     pass_event
        lda     #PH_POST_PROCESS
        jsr     set_phase
        jsr     pass_to_all
        lda     #PH_FOCUSED
        jmp     set_phase

@other:
        lda     #PH_FOCUSED
        jsr     set_phase
        lda     event + EVENT_TYPE
        and     #EV_MOUSE
        beq     pass_to_all
        jsr     view_under_mouse
        jmp     pass_event

; ------------------------------------------------------------------------
; Sets self's phase.
;
; @param A  PH_
; ------------------------------------------------------------------------
set_phase:
        ldy     #G_PHASE
        sta     (self),y
        rts

; ------------------------------------------------------------------------
; Passes the event to each of self's views, front to back.
; ------------------------------------------------------------------------
pass_to_all:
        jsr     first_to_target

@view:
        lda     target
        ora     target+1
        beq     @done
        ; The one behind it, taken now: passing may move it.
        ldy     #V_NEXT + 1
        lda     (target),y
        pha
        dey
        lda     (target),y
        pha
        jsr     pass_event
        pla
        sta     target
        pla
        sta     target+1
        jmp     @view
@done:
        rts

; ------------------------------------------------------------------------
; Sets target to the frontmost of self's visible views under the pointer,
; or 0.
; ------------------------------------------------------------------------
view_under_mouse:
        jsr     first_to_target

@view:
        lda     target
        ora     target+1
        beq     @done
        ldy     #V_STATE
        lda     (target),y
        and     #SF_VISIBLE
        beq     @next
        lda     #<contains_mouse
        ldx     #>contains_mouse
        jsr     target_call
        bcs     @done
@next:
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y
        sta     target+1
        stx     target
        jmp     @view
@done:
        rts

; ------------------------------------------------------------------------
; Gives target (or 0, nobody) the event, if self's phase and target's
; options, state and event mask let it have it (doHandleEvent).
; ------------------------------------------------------------------------
pass_event:
        lda     target
        ora     target+1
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
        ldx     #OF_PRE_PROCESS
        cmp     #PH_PRE_PROCESS
        beq     @option
        ldx     #OF_POST_PROCESS
@option:
        txa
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
; Asks each of self's views whether a command may go ahead
; (TGroup::valid).
;
; @param A  the command
; @return C  set when one refuses
; ------------------------------------------------------------------------
group_valid:
        sta     command
        jsr     first_to_target

@view:
        lda     target
        ora     target+1
        beq     @valid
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
        pla
        sta     target+1
        bcs     @refused
        jmp     @view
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
        ; How much the width and the height change: on the stack, as a
        ; view inside may be a group that changes too.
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

        ; Moved only: the views move with it.
        tsx
        lda     $0101,x
        ora     $0102,x
        beq     @done
        jsr     first_to_target
@view:
        lda     target
        ora     target+1
        beq     @done
        ldy     #V_NEXT + 1
        lda     (target),y
        pha
        dey
        lda     (target),y
        pha
        jsr     grow_view
        pla
        sta     target
        pla
        sta     target+1
        jmp     @view
@done:
        pla
        pla
        rts

; ------------------------------------------------------------------------
; group_change_bounds for one view, target: its edges moved by the size's
; change, as its grow mode says. The changes are on the stack: the height
; at $0105 and the width at $0106 from the stack pointer.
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

        ; Its rectangle now.
        ldy     #V_X
        lda     (target),y
        sta     child_rect + RECT_AX
        ldy     #V_W
        clc
        adc     (target),y
        sta     child_rect + RECT_BX
        ldy     #V_Y
        lda     (target),y
        sta     child_rect + RECT_AY
        ldy     #V_H
        clc
        adc     (target),y
        sta     child_rect + RECT_BY

        ; Each edge its grow mode names moves.
        ldx     #RECT_AX
        lda     #GF_GROW_LO_X
        jsr     move_edge_x
        ldx     #RECT_BX
        lda     #GF_GROW_HI_X
        jsr     move_edge_x
        ldx     #RECT_AY
        lda     #GF_GROW_LO_Y
        jsr     move_edge_y
        ldx     #RECT_BY
        lda     #GF_GROW_HI_Y
        jsr     move_edge_y

        lda     #<child_rect
        sta     r0
        lda     #>child_rect
        sta     r0+1
        ldy     #CLASS_CHANGE_BOUNDS
        jsr     target_method
@done:
        rts

; ------------------------------------------------------------------------
; Moves an edge of child_rect by delta_x, if grow_bits has a bit.
;
; @param A  the bit
; @param X  the edge's place in the rectangle
; ------------------------------------------------------------------------
move_edge_x:
        and     grow_bits
        beq     edge_done
        lda     child_rect,x
        clc
        adc     delta_x
        sta     child_rect,x
edge_done:
        rts

; ------------------------------------------------------------------------
; Moves an edge of child_rect by delta_y, if grow_bits has a bit.
;
; @param A  the bit
; @param X  the edge's place in the rectangle
; ------------------------------------------------------------------------
move_edge_y:
        and     grow_bits
        beq     edge_done
        lda     child_rect,x
        clc
        adc     delta_y
        sta     child_rect,x
        rts

; ------------------------------------------------------------------------
; Selects the next view that can be selected, in the order the views were
; put in (TGroup::selectNext): how ← and SHIFT+← go from one control to
; the next in a dialog. The first one put in is the backmost, so going
; forwards goes to the front, round to the back.
;
; @param A  0 forwards, else backwards
; ------------------------------------------------------------------------
select_next:
        sta     backwards
        ldy     #G_FIRST + 1
        lda     (self),y
        beq     @done
        ldy     #G_CURRENT
        lda     (self),y
        sta     target
        sta     start
        iny
        lda     (self),y
        sta     target+1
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
; Moves target to the next view of self in the order they were put in,
; or the one before: round the ends; from none, to the first.
; ------------------------------------------------------------------------
step_target:
        lda     target
        ora     target+1
        beq     @wrap
        ldy     #V_PREV
        lda     backwards
        beq     @link
        ldy     #V_NEXT
@link:
        lda     (target),y
        tax
        iny
        lda     (target),y
        sta     target+1
        stx     target
        ora     target
        bne     @done

@wrap:
        ; Forwards round to the backmost view, backwards to the frontmost.
        jsr     first_to_target
        lda     backwards
        bne     @done
@back:
        ldy     #V_NEXT + 1
        lda     (target),y
        beq     @done
        tax
        dey
        lda     (target),y
        sta     target
        stx     target+1
        jmp     @back
@done:
        rts
