; Unit test of the frame hooks (src/kernel/frame.s), run under sim65:
; hooks put in and taken out, and which round calls which.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: frame zp

        .include "tag.inc"

        .export _main
        .import _exit
        .import frame_hook, frame_unhook, hooks_run, hooks_forget
        .importzp hook_count

        .segment "BSS"

check:  .res 1                  ; the number of the check running
calls_a: .res 1                 ; how often each hook was called
calls_b: .res 1
calls_c: .res 1
round_b: .res 1                 ; the round hook_b got in A

        .segment "CODE"

; Fails unless the variable holds the value.
.macro EXPECT var, value
        inc     check
        lda     var
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        jsr     hooks_forget

        ; 1-3: hook_a in the frame's round, hook_b in both; the frame's
        ; round calls both, the half-way one hook_b alone, with its round.
        lda     #<hook_a
        ldx     #>hook_a
        ldy     #HOOK_FRAME
        jsr     frame_hook
        lda     #<hook_b
        ldx     #>hook_b
        ldy     #HOOK_BOTH
        jsr     frame_hook
        lda     #0
        jsr     hooks_run
        lda     #1
        jsr     hooks_run
        EXPECT  calls_a, 1
        EXPECT  calls_b, 2
        EXPECT  round_b, 1

        ; 4-6: hook_a taken out; hook_c put in; hook_b and hook_c called.
        lda     #<hook_a
        ldx     #>hook_a
        jsr     frame_unhook
        lda     #<hook_c
        ldx     #>hook_c
        ldy     #HOOK_FRAME
        jsr     frame_hook
        lda     #0
        jsr     hooks_run
        EXPECT  calls_a, 1
        EXPECT  calls_b, 3
        EXPECT  calls_c, 1

        ; 7: taking out one that is not there changes nothing.
        lda     #<hook_a
        ldx     #>hook_a
        jsr     frame_unhook
        EXPECT  hook_count, 2

        ; 8: there is room for 8, and the ninth is refused.
        jsr     hooks_forget
        ldy     #8
@fill:
        tya
        pha
        lda     #<hook_c
        ldx     #>hook_c
        ldy     #HOOK_FRAME
        jsr     frame_hook
        pla
        tay
        bcs     fail_8
        dey
        bne     @fill
        inc     check
        lda     #<hook_c
        ldx     #>hook_c
        ldy     #HOOK_FRAME
        jsr     frame_hook
        bcc     fail

        ; 9: forgetting takes them all out.
        jsr     hooks_forget
        EXPECT  hook_count, 0

        lda     #0
        tax
        rts

fail_8:
        lda     #8
        sta     check
; Ends the program with the failed check's number.
fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; The hooks: each counts its calls.
; ------------------------------------------------------------------------
hook_a:
        inc     calls_a
        rts

hook_b:
        sta     round_b
        inc     calls_b
        rts

hook_c:
        inc     calls_c
        rts
