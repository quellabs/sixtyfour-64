; Frames: waiting for the next frame, and frame hooks, routines the raster
; interrupt (irq.s) calls after its own work, in the frame's round (below
; the text area) or in that and the half-way one. A hook gets the round in
; A (0 the frame's, 1 the half-way one). It runs in the interrupt: short,
; nothing that waits, and no zero page the main loop uses.

        .include "tag.inc"

        .export frame_wait, frame_hook, frame_unhook, hooks_run, hooks_forget
        .exportzp hook_count            ; for the tests
        .importzp ticks

HOOKS_MAX       = 8

        .segment "KERNELZP2": zeropage

hook_count: .res 1              ; the hooks in use
hook_lo:    .res HOOKS_MAX      ; each one's routine
hook_hi:    .res HOOKS_MAX
hook_both:  .res HOOKS_MAX      ; 1: both rounds; 0: the frame's alone
round:      .res 1              ; hooks_run's
want_hi:    .res 1              ; frame_unhook's routine, high byte

        .segment "DATA"

hook_call:  jmp     $0000

        .segment "HICODE"

; ------------------------------------------------------------------------
; Waits for the next frame: until the interrupt changes ticks.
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
        rts                             ; C clear from the cpx
@full:
        pla
        rts                             ; C set

; ------------------------------------------------------------------------
; Takes a frame hook out; one that is not there is no error. Changes Y.
;
; @param A  the routine, low byte (X high byte)
; ------------------------------------------------------------------------
frame_unhook:
        stx     want_hi
        ldx     hook_count
@find:
        dex
        bmi     @done
        cmp     hook_lo,x
        bne     @find
        ldy     hook_hi,x
        cpy     want_hi
        bne     @find

        ; The ones after it move down with interrupts off.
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
; @return C  set (irq.s counts on it)
; ------------------------------------------------------------------------
hooks_run:
        sta     round
        ldx     #0
@hook:
        cpx     hook_count
        bcs     @done
        txa                             ; X on the stack round the call
        pha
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
        pla
        tax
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
