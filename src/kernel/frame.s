; Frames: waiting for the next frame, and the list of routines the raster
; interrupt (irq.s) calls, in order: the extensions' interrupt routines
; (ext.s), the kernel's own work (irq.s), then the frame hooks of
; programs. Each is called in the frame's round (below the text area)
; alone, or in that and the half-way one, and gets the round in A (0 the
; frame's, 1 the half-way one). It runs in the interrupt: short, nothing
; that waits, and no zero page the main loop uses.

        .include "tag.inc"

        .export frame_wait, frame_hook, frame_unhook, hooks_run, hooks_forget
        .export hooks_kept, hooks_end, hooks_drop
        .export hook_count, hook_lo, hook_hi, HOOKS_MAX ; for the tests
        .importzp ticks
        .import owned, owner_to_end     ; memory.s's

HOOKS_MAX       = EXT_MAX + 1 + 8       ; every extension's, the kernel's,
                                        ; and 8 or more for programs

        .segment "BSS"

hook_count: .res 1              ; the routines in the list
hook_lo:    .res HOOKS_MAX      ; each one's routine
hook_hi:    .res HOOKS_MAX
hook_both:  .res HOOKS_MAX      ; HOOK_BOTH: both rounds; HOOK_FRAME: the
                                ; frame's alone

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
; Puts a frame hook at the list's end.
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
        stx     @high + 1
        ldx     hook_count
@find:
        dex
        bmi     unhooked
        cmp     hook_lo,x
        bne     @find
        ldy     hook_hi,x
@high:
        cpy     #0                      ; (written above)
        bne     @find
        ; fall through

; ------------------------------------------------------------------------
; Takes a routine out of the list: the ones after it move down, with
; interrupts off.
;
; @param X  its place
; ------------------------------------------------------------------------
take_out:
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
unhooked:
        rts

; ------------------------------------------------------------------------
; Takes out the hooks in an owner's memory (jump table). owner_end does so
; for a program that ends (hooks_drop: for the owners it ends); this is for
; before that: when one of them may have crashed and interrupts are to be
; let in, or must not draw on the screen that is put back. Changes r0 and
; r1.
;
; @param Y  the owner
; ------------------------------------------------------------------------
hooks_end:
        jsr     owner_to_end            ; the allocator's: owned goes by it
hooks_drop:
        ldx     hook_count
@hook:
        dex
        bmi     unhooked
        stx     @place + 1
        ldy     hook_lo,x
        lda     hook_hi,x
        tax
        tya
        jsr     owned                   ; (in no block: the system's)
@place:
        ldx     #0                      ; its place, written above
        bcs     @hook
        jsr     take_out                ; C clear after it, as before
        bcc     hooks_drop              ; always: from the last one again

; ------------------------------------------------------------------------
; Calls the routines of a round, from the interrupt. The list is never
; empty: the kernel's own is in it.
;
; @param A  the round: 0 the frame's (every routine), 1 the half-way one
;           (those of both rounds)
; ------------------------------------------------------------------------
hooks_run:
        sta     @round + 1
        ldx     #0
@hook:
        lda     hook_both,x
@round:
        cmp     #0                      ; the round, written above
        bcc     @next                   ; HOOK_FRAME, half way
        .assert HOOK_FRAME = 0 && HOOK_BOTH = 1, error, "a hook is called up to the round of its number"
        lda     hook_lo,x
        sta     @jump + 1
        lda     hook_hi,x
        sta     @jump + 2
        txa
        pha
        lda     @round + 1
@jump:
        jsr     $0000                   ; the routine, written above
        pla
        tax
@next:
        inx
        cpx     hook_count
        bcc     @hook
        rts

; ------------------------------------------------------------------------
; Takes programs' hooks out: when the main program ends (mainprog.s).
; ------------------------------------------------------------------------
hooks_forget:
hooks_kept  = * + 1                     ; those before them, which stay:
        lda     #0                      ; written at start (irq.s)
        sta     hook_count
        rts
