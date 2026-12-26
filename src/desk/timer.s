; Timer events (docs/plan.md, "Timer events"): a view of an application
; gets CM_TIMER every so many frames. One timer an application, in its
; slot (app.s).
;
; The event loop sends them (get_event), when no other event waits, so no
; code of an application runs in the interrupt; one a round, each
; application in turn. Frames missed (a disk read, a slow redraw) make
; one event, with the frames since the last as its info. An open menu and
; a window being dragged have loops of their own, so none is sent then.
;
; An application gets none while it has a dialog open, nor while it still
; handles one (it may open a dialog from there). While a full-screen
; application runs, only it gets them.

        .include "view.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "app.inc"

        .export timer_set, timer_deliver, timer_forget, timers_free
        .export every                   ; for the tests

        .importzp r0, ticks
        .import mem_owner_of
        .import the_desktop, active_owner, full_owner
        .import with_view, message, msg_info

        .segment "BSS"

every:      .res APPS_MAX       ; each slot's frames between events; 0: none
view_low:   .res APPS_MAX       ; the view that gets them
view_high:  .res APPS_MAX
from_low:   .res APPS_MAX       ; ticks at the last one
from_high:  .res APPS_MAX
busy:       .res 1              ; a bit for each slot handling one
slot:       .res 1              ; the slot looked at last
now:        .res 2              ; ticks
view:       .res 2              ; timer_set's
frames:     .res 1

        .segment "RODATA"

slot_bit:
        .repeat APPS_MAX, n
        .byte   1 << n
        .endrepeat

        .segment "CODE"

; ------------------------------------------------------------------------
; Has a view get CM_TIMER every so many frames (jump table), whether it
; has the focus or not, in place of the application's timer until now.
; Stop it before the view's memory is given back; it stops by itself when
; the application ends.
;
; @param A  the view, in the application's own memory; low byte (X high)
; @param Y  the frames, or 0 to stop
; @return C  set when the view is no application's (nothing changed)
; ------------------------------------------------------------------------
timer_set:
        sty     frames
        sta     view
        stx     view + 1
        jsr     mem_owner_of
        bcs     @not
        sbc     #OWNER_FIRST_APP - 1    ; C clear: one more
        cmp     #APPS_MAX
        bcs     @not
        tax
        lda     view
        sta     view_low,x
        lda     view + 1
        sta     view_high,x
        lda     frames
        sta     every,x
        jsr     read_ticks
        jsr     note_time
        clc
@not:
        rts

; ------------------------------------------------------------------------
; Stops the timer of an application that ends.
;
; @param X  its slot
; ------------------------------------------------------------------------
timer_forget:
        lda     #0
        sta     every,x
        rts

; ------------------------------------------------------------------------
; Forgets which applications handle an event: the stack was started
; again.
; ------------------------------------------------------------------------
timers_free:
        lda     #0
        sta     busy
        rts

; ------------------------------------------------------------------------
; Sends one timer event that is due, if any. Keeps self and event.
; ------------------------------------------------------------------------
timer_deliver:
        jsr     read_ticks
        ldy     #APPS_MAX
@slot:
        ldx     slot
        inx
        cpx     #APPS_MAX
        bcc     @look
        ldx     #0
@look:
        stx     slot
        lda     every,x
        beq     @next
        lda     full_owner              ; that one's alone, when one has the
        beq     @may                    ; screen
        eor     slot
        eor     #OWNER_FIRST_APP
        bne     @next
@may:
        lda     slot_bit,x
        and     busy
        bne     @next
        lda     now
        sec
        sbc     from_low,x
        sta     msg_info
        lda     now + 1
        sbc     from_high,x
        sta     msg_info + 1
        bne     @due                    ; 256 frames or more
        lda     msg_info
        cmp     every,x
        bcc     @next
@due:
        jsr     in_dialog
        bne     @send
@next:
        dey
        bne     @slot
        rts

@send:
        ldx     slot
        jsr     note_time
        lda     busy
        pha
        ora     slot_bit,x
        sta     busy
        jsr     @deliver
        pla
        sta     busy
        rts

@deliver:
        lda     view_high,x
        pha
        lda     view_low,x
        tay
        pla
        tax
        tya
        jsr     with_view               ; the rest with self the view
        lda     #EV_BROADCAST
        ldx     #CM_TIMER
        jmp     message

; ------------------------------------------------------------------------
; Tells whether the application in slot has a dialog open: one runs, in
; front on the desktop, and the active window is the application's.
; Keeps Y. Changes r0.
;
; @return Z  set when it has
; ------------------------------------------------------------------------
in_dialog:
        tya
        pha
        lda     the_desktop
        sta     r0
        lda     the_desktop + 1
        sta     r0 + 1
        ldy     #G_FIRST
        lda     (r0),y
        tax
        iny
        lda     (r0),y
        beq     @no                     ; no view at all
        sta     r0 + 1
        stx     r0
        ldy     #V_STATE
        lda     (r0),y
        and     #SF_MODAL
        beq     @no
        jsr     active_owner
        eor     slot
        eor     #OWNER_FIRST_APP
        sta     r0
        pla
        tay
        lda     r0
        rts
@no:
        pla
        tay
        lda     #1                      ; Z clear
        rts

; ------------------------------------------------------------------------
; Reads ticks into now, both bytes of the same frame. Keeps X and Y.
; ------------------------------------------------------------------------
read_ticks:
        lda     ticks + 1
        sta     now + 1
        lda     ticks
        sta     now
        lda     ticks + 1
        cmp     now + 1
        bne     read_ticks
        rts

; ------------------------------------------------------------------------
; Notes now as slot X's last event. Keeps X and Y.
; ------------------------------------------------------------------------
note_time:
        lda     now
        sta     from_low,x
        lda     now + 1
        sta     from_high,x
        rts
