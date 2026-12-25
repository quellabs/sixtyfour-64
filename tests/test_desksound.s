; Unit test of the desktop's sound (src/desk/sound.s) under sim65: the
; chord, and which owner the KEXT is told, when. The KEXT and the active
; window are stand-ins.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: sound

        .include "tag.inc"
        .include "sound.inc"

        .export _main, kext_find, active_owner
        .import _exit
        .import desk_chime, sound_gained, sound_follow

        .segment "DATA"

there:   .byte 0                ; not 0: there is a KEXT
active:  .byte 0
check:   .byte 0
plays:   .byte 0                ; the calls of each entry
tells:   .byte 0
told:    .byte $55
last:    .res 2

        .segment "CODE"

        KEXT_TABLE SND_VERSION
table:
        jmp     fail
        jmp     t_play
        jmp     fail
        jmp     t_focus

t_play:
        sta     last
        stx     last + 1
        inc     plays
        rts
t_focus:
        sta     told
        inc     tells
        ldx     #0
        ldy     #0
        rts

kext_find:
        cmp     #KIND_SOUND
        beq     @sound
        jmp     fail
@sound:
        lda     there
        cmp     #1                      ; C set when there
        bcc     @none
        lda     #<table
        ldx     #>table
        ldy     #SND_VERSION
        clc
        rts
@none:
        sec
        rts

active_owner:
        lda     active
        rts

.macro EXPECT address, value
        inc     check
        lda     address
        cmp     #<(value)
        beq     :+
        jmp     fail
:
.endmacro
.macro ACTIVE owner, routine
        lda     #owner
        sta     active
        jsr     routine
.endmacro

_main:
        ; Without a KEXT nothing happens.
        jsr     desk_chime
        ACTIVE  16, sound_follow
        EXPECT  plays, 0
        EXPECT  tells, 0

        ; The chord: three effects, each one voice's.
        inc     there
        jsr     desk_chime
        EXPECT  plays, 3
        lda     last
        sta     @effect + 1
        lda     last + 1
        sta     @effect + 2
        ldx     #EF_STEPS + ES_NOTE
@effect:
        lda     $FFFF,x
        sta     last
        EXPECT  last, NOTE_E4

        ; Told once for each change; not of the moment without one while
        ; another window is being selected.
        ACTIVE  17, sound_gained
        EXPECT  told, 17
        EXPECT  tells, 1
        ACTIVE  17, sound_follow
        ACTIVE  0, sound_gained
        ACTIVE  17, sound_gained
        EXPECT  tells, 1
        ACTIVE  18, sound_gained
        EXPECT  told, 18
        ACTIVE  0, sound_gained
        ACTIVE  0, sound_follow
        EXPECT  told, 0
        EXPECT  tells, 3
        lda     #0
        beq     exit
fail:
        lda     check
exit:
        ldx     #0
        jmp     _exit
