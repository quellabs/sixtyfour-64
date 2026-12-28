; The desktop's own sounds, played by a KEXT of KIND_SOUND when there is
; one (docs/plan.md, "Sound"): the chord it starts with. As the main
; program it is always heard. And whose effects are heard beside it: the
; active window's application's, which it tells the KEXT.

        .include "tag.inc"
        .include "sound.inc"

        .export desk_chime, sound_gained, sound_follow, heard
        .import kext_find, active_owner

        .segment "ONCE"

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

        .segment "DATA"

; The KEXT's entries, their addresses written by desk_chime. Without one
; they do nothing.
play:       jmp no_sound
set_focus:  jmp no_sound

heard:      .byte $FF           ; the owner the KEXT was told last; none yet
                                ; (app.s's NMI takes the active one from it)

        .segment "BSS"


        .segment "ONCE"

; ------------------------------------------------------------------------
; Finds the KEXT and plays the chord. Without one it does nothing.
; ------------------------------------------------------------------------
desk_chime:
        lda     #KIND_SOUND
        jsr     kext_find
        bcs     @done
        pha
        adc     #<(3 * SND_PLAY)        ; C clear
        sta     play + 1
        txa
        adc     #>(3 * SND_PLAY)
        sta     play + 2
        pla
        clc
        adc     #<(3 * SND_FOCUS)
        sta     set_focus + 1
        txa
        adc     #>(3 * SND_FOCUS)
        sta     set_focus + 2
        lda     #0
@voice:
        sta     next
        ldx     #>chord
        clc
        adc     #<chord
        bcc     @play
        inx
@play:
        jsr     play
@next:
        lda     #0
        clc
        adc     #CHORD_VOICE
        cmp     #CHORD_END
        bcc     @voice
@done:
        rts

        .segment "CODE"

next = @next + 1                        ; the voice's place in chord

; ------------------------------------------------------------------------
; A window was selected (window.s): its application has the sound from now
; on, so it may play something for the very click that chose it. None
; active is left to sound_follow, as between two windows there is none for
; a moment. Changes r0.
; ------------------------------------------------------------------------
sound_gained:
        jsr     active_owner
        bne     tell
no_sound:
        rts

; ------------------------------------------------------------------------
; From the event loop: tells the KEXT when another application is the
; active one, or none. Changes r0.
; ------------------------------------------------------------------------
sound_follow:
        jsr     active_owner
tell:
        cmp     heard
        beq     no_sound
        sta     heard
        jmp     set_focus
