; For the games' tests: a stand-in for the KEXT that plays (sound.inc's
; play_effect jumps to it, after HEAR_SOUNDS) keeps the last two effects.
; SOUNDS fails unless they are what was played since the last SOUNDS or
; QUIET: one effect, or two in their order. The test gives t_check and
; t_fail, and includes this after what declares the effects.

        .segment "BSS"
t_sounds:   .res 1              ; how many since
t_last:     .res 2              ; the last,
t_before:   .res 2              ; and the one before it

        .segment "CODE"

; As the KEXT, changes A, X, Y, r0 and r1.
t_sound:
        ldy     t_last
        sty     t_before
        ldy     t_last + 1
        sty     t_before + 1
        sta     t_last
        stx     t_last + 1
        inc     t_sounds
        lda     #$EE
        sta     r0
        sta     r0 + 1
        sta     r1
        sta     r1 + 1
        tax
        tay
        rts

.macro HEAR_SOUNDS
        lda     #<t_sound
        sta     play_effect + 1
        lda     #>t_sound
        sta     play_effect + 2
        QUIET
.endmacro
.macro QUIET
        lda     #0
        sta     t_sounds
.endmacro
.macro IS_EFFECT address, effect
        lda     address
        cmp     #<(effect)
        bne     :+
        lda     address + 1
        cmp     #>(effect)
        beq     :++
:       jmp     t_fail
:
.endmacro
.macro SOUNDS first, second
        inc     t_check
        lda     t_sounds
    .ifblank second
        cmp     #1
    .else
        cmp     #2
    .endif
        beq     :+
        jmp     t_fail
:
    .ifblank second
        IS_EFFECT t_last, first
    .else
        IS_EFFECT t_before, first
        IS_EFFECT t_last, second
    .endif
        QUIET
.endmacro
.macro NO_SOUND
        inc     t_check
        lda     t_sounds
        beq     :+
        jmp     t_fail
:
.endmacro
