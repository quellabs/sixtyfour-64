; The desktop's own sounds, played by a KEXT of KIND_SOUND when there is
; one (docs/plan.md, "Sound"): the chord it starts with. As the main
; program it is always heard.

        .include "tag.inc"
        .include "sound.inc"

        .export desk_chime
        .import kext_find

        .segment "RODATA"

; A chord of C over three voices, struck at once and dying away in three
; seconds; their pulses change width each at its own pace, so it shimmers.
; One step each: reading the disk meanwhile cannot make it stumble.
.macro VOICE note, pulse, sweep
        EFFECT  100, $2C, $00, pulse, sweep
        STEP    150, WAVE_PULSE, note, 0
        EFFECT_END
.endmacro
chord:
        VOICE   NOTE_C3, $40, 6
CHORD_VOICE     = * - chord             ; bytes of each
        VOICE   NOTE_G3, $60, -5
        VOICE   NOTE_E4, $80, 4
CHORD_END       = * - chord

        .segment "BSS"

next:   .res 1                  ; the voice's place in chord

        .segment "CODE"

; ------------------------------------------------------------------------
; Plays the chord. Without sound it does nothing.
; ------------------------------------------------------------------------
desk_chime:
        lda     #KIND_SOUND
        jsr     kext_find
        bcs     @done
        adc     #<(3 * SND_PLAY)        ; C clear
        sta     @play + 1
        txa
        adc     #>(3 * SND_PLAY)
        sta     @play + 2
        lda     #0
@voice:
        sta     next
        ldx     #>chord
        clc
        adc     #<chord
        bcc     @play
        inx
@play:
        jsr     $0000                   ; its SND_PLAY, written above
        lda     next
        clc
        adc     #CHORD_VOICE
        cmp     #CHORD_END
        bcc     @voice
@done:
        rts
