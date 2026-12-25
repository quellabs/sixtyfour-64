; Sound (docs/plan.md, "Sound"): the entries of a KIND_SOUND KEXT (tag.inc,
; "Entry tables"), such as SOUND (ext/sound.s), and the effects they play.
;
; A program asks for it with kext_find (A = KIND_SOUND), refuses one whose
; version (Y) is below SND_VERSION, and calls its entries through JMPs of
; its own (LIB_ENTRY). Without one there is no sound.
;
; Only the active window's application is heard, and the main program
; always: another's SND_PLAY does nothing. Whose the call is, the entry
; tells by the return address, so a library cannot play for a program.
; They are for the main loop, not for a frame hook.
;
; An effect is data, copied when it starts. The extension never calls a
; program's code. It ends by itself; there is no repeating one.

SND_VERSION     = 1             ; the order of the entries below

SND_ENDED       = KEXT_ENDED    ; the kernel's (tag.inc)
SND_PLAY        = 1             ; A/X an effect: started; C when it is not (the
                                ; caller is not the one heard, or all the voices
                                ; play something of a higher priority). Changes
                                ; r0 and r1
SND_STOP        = 2             ; the caller's effects stop. Changes r0 and r1
SND_FOCUS       = 3             ; A the owner heard beside the main program, 0
                                ; for none; the others' effects stop. The
                                ; desktop's only
SND_VOLUME      = 4             ; A the volume of everything, 0 to 15

; An effect's header.
EF_PRIORITY     = 0             ; 1: the lowest one playing gives way
EF_AD           = 1             ; 1: attack (high 4 bits) and decay, the SID's
EF_SR           = 2             ; 1: sustain (high 4 bits) and release
EF_PULSE        = 3             ; 1: pulse width, the high 8 of its 12 bits:
                                ; $80 is a square
EF_SWEEP        = 4             ; 1: added to the 12 bits each frame, signed
EF_STEPS        = 5             ; then the steps, and a 0

; A step.
ES_FRAMES       = 0             ; 1: how long, 1 to 255 (fiftieths of a second,
                                ; on NTSC too); 0 ends the effect
ES_WAVE         = 1             ; 1: WAVE_
ES_NOTE         = 2             ; 1: NOTE_
ES_SLIDE        = 3             ; 1: added to the pitch each frame, signed, in
                                ; units of 8 of the SID's frequency
ES_SIZE         = 4
ES_MAX          = 14            ; steps at most

WAVE_TRIANGLE   = $10
WAVE_SAWTOOTH   = $20
WAVE_PULSE      = $40
WAVE_NOISE      = $80

; Notes: C, CS (C sharp), D, DS, E, F, FS, G, GS, A, AS and B of octaves 0
; to 6 (NOTE_A4 is 440 Hz). A step strikes its note; with NOTE_TIED added
; it changes the pitch only. NOTE_HOLD goes on with the pitch as it is.
.repeat 7, octave
        .ident(.sprintf("NOTE_C%d", octave))  = 12 * octave
        .ident(.sprintf("NOTE_CS%d", octave)) = 12 * octave + 1
        .ident(.sprintf("NOTE_D%d", octave))  = 12 * octave + 2
        .ident(.sprintf("NOTE_DS%d", octave)) = 12 * octave + 3
        .ident(.sprintf("NOTE_E%d", octave))  = 12 * octave + 4
        .ident(.sprintf("NOTE_F%d", octave))  = 12 * octave + 5
        .ident(.sprintf("NOTE_FS%d", octave)) = 12 * octave + 6
        .ident(.sprintf("NOTE_G%d", octave))  = 12 * octave + 7
        .ident(.sprintf("NOTE_GS%d", octave)) = 12 * octave + 8
        .ident(.sprintf("NOTE_A%d", octave))  = 12 * octave + 9
        .ident(.sprintf("NOTE_AS%d", octave)) = 12 * octave + 10
        .ident(.sprintf("NOTE_B%d", octave))  = 12 * octave + 11
.endrepeat
NOTES           = 84
NOTE_TIED       = $80
NOTE_HOLD       = $FE
NOTE_REST       = $FF           ; the note is let go

; An effect: EFFECT, a STEP or more, EFFECT_END.
.macro EFFECT priority, attack_decay, sustain_release, pulse, sweep
        .byte   priority, attack_decay, sustain_release, pulse, <(sweep)
.endmacro
.macro STEP frames, wave, note, slide
        .assert (frames) > 0 && (frames) < 256, error, "a step is 1 to 255 frames"
        .assert (slide) >= -128 && (slide) < 128, error, "a slide is -128 to 127"
        .byte   frames, wave, note, <(slide)
.endmacro
.macro EFFECT_END
        .byte   0
.endmacro

; The routines a program that only plays effects needs: SOUND_PLAYER in its
; code gives it sound_find, to call once at its start, and play_effect,
; which plays the effect at A/X; without a KEXT for sound it does nothing.
; PLAY_EFFECT plays one by its name. Both change A, X, Y, r0 and r1.
.macro SOUND_PLAYER
sound_find:
        lda     #KIND_SOUND
        jsr     kext_find
        bcs     sound_none
        adc     #3 * SND_PLAY           ; C clear
        sta     play_effect + 1
        txa
        adc     #0
        sta     play_effect + 2
sound_none:
        rts
play_effect:
        jmp     sound_none              ; to SND_PLAY, written by sound_find
.endmacro
.macro PLAY_EFFECT effect
        lda     #<(effect)
        ldx     #>(effect)
        jsr     play_effect
.endmacro
