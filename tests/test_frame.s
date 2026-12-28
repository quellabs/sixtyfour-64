; Unit test of the frame hooks (src/kernel/frame.s), run under sim65:
; hooks put in and taken out, which round calls which, and the first of
; the list (the system's own) kept when programs' are forgotten. Those
; HOOK_FIRST's place is before those, one routine at a time. Hooks
; in an owner's memory taken out, the others kept in their order: the
; stand-in for the allocator's owned gives hook_a and hook_c one owner,
; hook_b another, and hook_d none.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: frame zp

        .include "tag.inc"

        .export _main
        .import _exit
        .import frame_hook, frame_unhook, hooks_run, hooks_forget
        .import hook_count, hook_lo, hook_hi, hooks_kept, hooks_end
        .export owned, owner_to_end
        .importzp r0, r1

T_OWNER         = 20
T_OTHER         = 21
        .import HOOKS_MAX:absolute

        .segment "BSS"

ending: .res 1                  ; the allocator's: the owner hooks_end is about
check:  .res 1                  ; the number of the check running
calls_a: .res 1                 ; how often each hook was called
calls_b: .res 1
calls_c: .res 1
calls_d: .res 1
a_before: .res 1                ; hook_a's calls when hook_b was called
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

; Puts a hook in.
.macro PUT hook, rounds
        lda     #<hook
        ldx     #>hook
        ldy     #rounds
        jsr     frame_hook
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
        jsr     first_checks
        jsr     hooks_forget
        lda     #0
        sta     calls_a
        sta     calls_b
        sta     calls_c
        sta     calls_d
        sta     check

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
        EXPECT  hook_count, 3

        ; 8: there is room for HOOKS_MAX, and one more is refused.
        jsr     hooks_forget
        ldy     #<HOOKS_MAX - 1         ; the first place is there
@fill:
        tya
        pha
        lda     #<hook_c
        ldx     #>hook_c
        ldy     #HOOK_FRAME
        jsr     frame_hook
        pla
        tay
        bcc     :+
        jmp     fail_8
:       dey
        bne     @fill
        inc     check
        lda     #<hook_c
        ldx     #>hook_c
        ldy     #HOOK_FRAME
        jsr     frame_hook
        bcs     :+
        jmp     fail
:

        ; 9: forgetting takes them all out.
        jsr     hooks_forget
        EXPECT  hook_count, 1

        ; 10-12: but for those kept: hook_b stays, and is called alone.
        lda     #<hook_b
        ldx     #>hook_b
        ldy     #HOOK_BOTH
        jsr     frame_hook
        lda     hook_count
        sta     hooks_kept
        lda     #<hook_c
        ldx     #>hook_c
        ldy     #HOOK_FRAME
        jsr     frame_hook
        jsr     hooks_forget
        lda     #0
        jsr     hooks_run
        EXPECT  hook_count, 2
        EXPECT  calls_b, 4
        EXPECT  calls_c, 1

        ; 13-: an owner's: first, two in a row, and last, the system's own
        ; among those left.
        lda     #1
        sta     hooks_kept
        jsr     hooks_forget
        PUT     hook_a, HOOK_BOTH
        PUT     hook_d, HOOK_BOTH
        PUT     hook_c, HOOK_FRAME
        PUT     hook_a, HOOK_BOTH
        PUT     hook_b, HOOK_FRAME
        PUT     hook_c, HOOK_BOTH
        ldy     #T_OWNER + 2            ; one without any
        jsr     hooks_end
        EXPECT  hook_count, 7
        ldy     #T_OWNER
        jsr     hooks_end
        EXPECT  hook_count, 3
        EXPECT  hook_lo + 1, <hook_d
        EXPECT  hook_hi + 1, >hook_d
        EXPECT  hook_lo + 2, <hook_b
        EXPECT  hook_hi + 2, >hook_b
        lda     #1                      ; and their rounds came along
        jsr     hooks_run
        EXPECT  calls_b, 4
        EXPECT  calls_d, 1
        lda     #0
        jsr     hooks_run
        EXPECT  calls_b, 5
        EXPECT  calls_d, 2
        EXPECT  calls_c, 1

        ; The last ones taken out, and none there.
        ldy     #T_OTHER
        jsr     hooks_end
        EXPECT  hook_count, 2
        jsr     hooks_forget
        ldy     #T_OWNER
        jsr     hooks_end
        EXPECT  hook_count, 1

        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; HOOK_FIRST: called in both rounds before one put in earlier; a second is
; refused; taken out by its address, by its owner's end and by forgetting,
; the others staying; and its place free again each time.
; ------------------------------------------------------------------------
first_checks:
        PUT     hook_b, HOOK_BOTH       ; notes calls_a as it is called
        PUT     hook_a, HOOK_FIRST
        inc     check
        bcc     :+
        jmp     fail
:       EXPECT  hook_count, 2
        lda     #1
        jsr     hooks_run
        EXPECT  calls_a, 1
        EXPECT  calls_b, 1
        EXPECT  a_before, 1             ; hook_a came first
        EXPECT  round_b, 1
        lda     #0
        jsr     hooks_run
        EXPECT  calls_a, 2
        EXPECT  a_before, 2
        PUT     hook_c, HOOK_FIRST      ; taken
        inc     check
        bcs     :+
        jmp     fail
:       lda     #0
        jsr     hooks_run
        EXPECT  calls_a, 3
        EXPECT  calls_c, 0

        ; Out by its address; another in, out with its owner.
        lda     #<hook_a
        ldx     #>hook_a
        jsr     frame_unhook
        EXPECT  hook_count, 2
        lda     #0
        jsr     hooks_run
        EXPECT  calls_a, 3
        EXPECT  calls_b, 4
        PUT     hook_c, HOOK_FIRST
        inc     check
        bcc     :+
        jmp     fail
:       ldy     #T_OWNER
        jsr     hooks_end
        EXPECT  hook_count, 2
        lda     #1
        jsr     hooks_run
        EXPECT  calls_c, 0
        EXPECT  calls_b, 5

        ; Out as all are forgotten.
        PUT     hook_a, HOOK_FIRST
        inc     check
        bcc     :+
        jmp     fail
:       jsr     hooks_forget
        lda     #0
        jsr     hooks_run
        EXPECT  calls_a, 3
        EXPECT  calls_b, 5
        rts

; The stand-ins for the allocator's: the owner that ends noted, and owned,
; r0 and r1 changed, as the real one does; C clear when the hook's owner
; is the one noted.
owner_to_end:
        sty     ending
        rts
owned:
        sta     r0
        stx     r1
        cpx     #>hook_b
        bne     @first
        cmp     #<hook_b
        bne     @first
        lda     #T_OTHER
        bne     @owner                  ; always
@first:
        cpx     #>hook_a
        bne     @third
        cmp     #<hook_a
        beq     @mine
@third:
        cpx     #>hook_c
        bne     @none                   ; hook_d, and the first place's rts
        cmp     #<hook_c
        bne     @none
@mine:
        lda     #T_OWNER
@owner:
        cmp     ending
        clc
        beq     @done
@none:
        sec
@done:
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

hook_d:
        inc     calls_d
        rts

hook_b:
        sta     round_b
        lda     calls_a
        sta     a_before
        inc     calls_b
        rts

hook_c:
        inc     calls_c
        rts
