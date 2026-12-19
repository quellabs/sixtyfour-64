; Frames (docs/plan.md, "Frames, not only events", step 10c): waiting for
; the next frame, and frame hooks: routines of libraries and the main
; program that the kernel's raster interrupt (irq.s) calls at its own
; lines, after its own work, as the extensions' chain is called. A hook
; is called in the frame's round (below the text area) or in both, the
; frame's and the half-way one; it gets the round in A (0 the frame's, 1
; the half-way one). It runs in the interrupt: short, nothing that waits,
; and no zero page the main loop uses.
;
; A hook is put in by writing its entry first and counting it after, so
; the interrupt never calls half of one; taking one out moves the rest
; with interrupts off. When the main program ends, its hooks and its
; libraries' go (hooks_forget, mainprog.s).

        .include "tag.inc"

        .export frame_wait, frame_hook, frame_unhook, hooks_run, hooks_forget
        .export hook_count              ; for the tests
        .importzp ticks

HOOKS_MAX       = 8

        .segment "BSS"

hook_count: .res 1              ; the hooks in use
hook_lo:    .res HOOKS_MAX      ; each one's routine
hook_hi:    .res HOOKS_MAX
hook_both:  .res HOOKS_MAX      ; 1: both rounds; 0: the frame's alone
round:      .res 1              ; hooks_run's
link:       .res 1
want:       .res 2              ; frame_unhook's routine

        .segment "DATA"

; The interrupt's call to a hook.
hook_call:  jmp     $0000

        .segment "HICODE"

; ------------------------------------------------------------------------
; Waits for the next frame: until ticks, which the interrupt counts once
; a frame, changes.
; ------------------------------------------------------------------------
frame_wait:
        lda     ticks
@wait:
        cmp     ticks
        beq     @wait
        rts

; ------------------------------------------------------------------------
; Puts in a frame hook.
;
; @param A  the routine, low byte (X high byte)
; @param Y  HOOK_FRAME: the frame's round alone; HOOK_BOTH: both rounds
; @return C  set when there is no room for another
; ------------------------------------------------------------------------
frame_hook:
        pha
        txa
        ldx     hook_count
        cpx     #HOOKS_MAX
        bcs     @full

        ; The entry first, then the count: the interrupt sees it whole.
        sta     hook_hi,x
        pla
        sta     hook_lo,x
        tya
        sta     hook_both,x
        inc     hook_count
        clc
        rts
@full:
        pla
        sec
        rts

; ------------------------------------------------------------------------
; Takes a frame hook out; one that is not there is no error.
;
; @param A  the routine, low byte (X high byte)
; ------------------------------------------------------------------------
frame_unhook:
        sta     want
        stx     want + 1
        ldx     hook_count
@find:
        dex
        bmi     @done
        lda     hook_lo,x
        cmp     want
        bne     @find
        lda     hook_hi,x
        cmp     want + 1
        bne     @find

        ; Moves the ones after it down, with interrupts off.
        php
        sei
@move:
        lda     hook_lo + 1,x
        sta     hook_lo,x
        lda     hook_hi + 1,x
        sta     hook_hi,x
        lda     hook_both + 1,x
        sta     hook_both,x
        inx
        cpx     hook_count
        bcc     @move
        dec     hook_count
        plp
@done:
        rts

; ------------------------------------------------------------------------
; Calls the hooks of a round, from the interrupt.
;
; @param A  the round: 0 the frame's (every hook), 1 the half-way one
;           (the hooks of both rounds)
; ------------------------------------------------------------------------
hooks_run:
        sta     round
        ldx     #0
@hook:
        cpx     hook_count
        bcs     @done
        stx     link
        lda     round
        beq     @call
        lda     hook_both,x
        beq     @next
@call:
        lda     hook_lo,x
        sta     hook_call + 1
        lda     hook_hi,x
        sta     hook_call + 2
        lda     round
        jsr     hook_call
@next:
        ldx     link
        inx
        bne     @hook
@done:
        rts

; ------------------------------------------------------------------------
; Takes every hook out: when the main program ends (mainprog.s).
; ------------------------------------------------------------------------
hooks_forget:
        lda     #0
        sta     hook_count
        rts
