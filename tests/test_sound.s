; Unit test of the SOUND extension (ext/sound.s), run under sim65, where the
; SID's registers are plain memory: what is written there, frame by frame,
; for PAL and NTSC. Its entries are called through its entry table, as a
; program does; whose code calls is a stand-in's to say.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../ext/sound

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "sound.inc"

        .export _main
        .import _exit
        .import entries, start, interrupt, playing, owner

s_ended         = entries + 3 * SND_ENDED
s_play          = entries + 3 * SND_PLAY
s_stop          = entries + 3 * SND_STOP
s_focus         = entries + 3 * SND_FOCUS
s_volume        = entries + 3 * SND_VOLUME

APP             = 16
OTHER           = 17
V2              = SID_VOICE     ; the registers of voices 1 and 2
V3              = 2 * SID_VOICE
A4_PAL          = 29970 / 4
A4_NTSC         = 28872 / 4

        .segment "BSS"

check:   .res 1
START_SIZE = 48                 ; as much as start's code, or more
t_start: .res START_SIZE
t_owner: .res 1                 ; whose code calls, 0 no block's
frames:  .res 1
made:    .res 80                ; an effect made in memory

        .segment "RODATA"

; Two steps, sliding up; a tied note; let go; held.
tune:
        EFFECT  50, $12, $34, $80, 0
        STEP    2, WAVE_SAWTOOTH, NOTE_A4, 10
        STEP    1, WAVE_PULSE, NOTE_C6 | NOTE_TIED, 0
        STEP    1, WAVE_PULSE, NOTE_REST, 0
        STEP    1, WAVE_NOISE, NOTE_HOLD, 0
        EFFECT_END
low:
        EFFECT  10, 0, 0, 0, 0
        STEP    200, WAVE_TRIANGLE, NOTE_C0, -128
        EFFECT_END
high:
        EFFECT  60, 0, 0, $FF, 127
        STEP    200, WAVE_PULSE, NOTE_B6, 127
        EFFECT_END
narrow:
        EFFECT  40, 0, 0, 1, -10
        STEP    200, WAVE_PULSE, NOTE_A4, 0
        EFFECT_END

        .segment "CODE"

.macro EXPECT address, value
        inc     check
        lda     address
        cmp     #<(value)
        beq     :+
        jmp     fail
:
.endmacro
.macro EXPECT16 address, value
        EXPECT  address, <(value)
        EXPECT  address + 1, >(value)
.endmacro
.macro EXPECT_CC
        inc     check
        bcc     :+
        jmp     fail
:
.endmacro
.macro EXPECT_CS
        inc     check
        bcs     :+
        jmp     fail
:
.endmacro
.macro PLAY effect, who
        lda     #who
        sta     t_owner
        lda     #<(effect)
        ldx     #>(effect)
        jsr     s_play
.endmacro
.macro FRAMES n
        lda     #n
        jsr     run_frames
.endmacro

; Runs A frames, each with its half-way round.
run_frames:
        sta     frames
@frame:
        lda     #0
        jsr     interrupt
        lda     #1
        jsr     interrupt
        dec     frames
        bne     @frame
        rts

; Whose code: t_owner.
who_calls:
        lda     #$EE                    ; r0 and r1 are the call's to change
        sta     r0
        sta     r1
        lda     t_owner
        cmp     #1                      ; C set when there is one
        bcs     @one
        sec
        rts
@one:
        clc
        rts

_main:
        lda     #0
        sta     check
        lda     #$4C
        sta     mem_owner_of
        lda     #<who_calls
        sta     mem_owner_of + 1
        lda     #>who_calls
        sta     mem_owner_of + 2

        ldx     #SID_VOLUME - SID
        lda     #$55
@fill:
        sta     SID,x
        dex
        bpl     @fill
        lda     #50
        sta     FRAME_RATE
        ldx     #START_SIZE - 1         ; variables lie over it once it is done
@keep:
        lda     start,x
        sta     t_start,x
        dex
        bpl     @keep
        jsr     start
        EXPECT_CC
        EXPECT  SID_VOLUME, 15
        EXPECT  SID_CONTROL + V3, 0
        EXPECT  SID, 0
        lda     #$F7
        jsr     s_volume
        EXPECT  SID_VOLUME, 7

        ; Who is heard.
        PLAY    tune, APP
        EXPECT_CS
        PLAY    tune, OWNER_LIBRARY
        EXPECT_CS
        PLAY    tune, 0
        EXPECT_CS
        EXPECT  playing + 1, 0
        lda     #APP
        jsr     s_focus

        ; The tune, on voice 1 (the one after the last taken).
        PLAY    tune, APP
        EXPECT_CC
        EXPECT  owner + 1, APP
        EXPECT  SID_CONTROL + V2, 0     ; not before the frame
        FRAMES  1
        EXPECT16 SID_FREQ + V2, A4_PAL
        EXPECT16 SID_PULSE + V2, $800
        EXPECT  SID_AD + V2, $12
        EXPECT  SID_SR + V2, $34
        EXPECT  SID_CONTROL + V2, WAVE_SAWTOOTH | 1
        FRAMES  1
        EXPECT16 SID_FREQ + V2, A4_PAL + 80
        FRAMES  1
        EXPECT16 SID_FREQ + V2, 17820
        EXPECT  SID_CONTROL + V2, WAVE_PULSE | 1
        FRAMES  1
        EXPECT  SID_CONTROL + V2, WAVE_PULSE
        FRAMES  1
        EXPECT  SID_CONTROL + V2, WAVE_NOISE | 1
        EXPECT16 SID_FREQ + V2, 17820
        EXPECT  playing + 1, 1
        FRAMES  1
        EXPECT  SID_CONTROL + V2, WAVE_NOISE
        EXPECT  playing + 1, 0
        EXPECT  owner + 1, APP          ; it may still die away

        ; The ends of the slides and the sweep; the voices in turn.
        PLAY    low, APP
        PLAY    high, APP
        PLAY    narrow, APP
        EXPECT_CC
        FRAMES  1
        EXPECT16 SID_FREQ + V3, 278     ; C0: 17820 / 64
        EXPECT16 SID_FREQ, 33640
        EXPECT16 SID_PULSE, $FF0
        EXPECT16 SID_PULSE + V2, $010
        FRAMES  1
        EXPECT16 SID_FREQ + V3, 0
        EXPECT16 SID_FREQ, 33640 + 127 * 8
        EXPECT16 SID_PULSE, $FFF
        EXPECT16 SID_PULSE + V2, $006
        FRAMES  1
        EXPECT16 SID_PULSE + V2, 0
        FRAMES  40
        EXPECT16 SID_FREQ, $FFFF
        EXPECT16 SID_FREQ + V3, 0
        EXPECT16 SID_PULSE, $FFF

        ; All taken: the lowest priority gives way (10, on voice 2), then
        ; the next (40, voice 1); not to a lower one.
        PLAY    tune, OWNER_MAIN
        EXPECT_CC
        EXPECT  owner + 2, OWNER_MAIN
        PLAY    low, APP
        EXPECT_CS
        PLAY    tune, APP
        EXPECT_CC
        FRAMES  1
        EXPECT16 SID_FREQ + V2, A4_PAL

        ; Another application's window: the main program's goes on.
        lda     #OTHER
        jsr     s_focus
        EXPECT  playing, 0
        EXPECT  playing + 1, 0
        EXPECT  playing + 2, 1
        EXPECT  SID_CONTROL, 0
        EXPECT  SID_SR + V2, 0
        EXPECT  SID_CONTROL + V3, WAVE_SAWTOOTH | 1
        PLAY    low, APP
        EXPECT_CS
        PLAY    low, OTHER
        EXPECT_CC
        EXPECT  owner + 0, OTHER

        ; Stopped by whoever started it; none heard; the owners that ended.
        lda     #APP
        sta     t_owner
        jsr     s_stop
        EXPECT  playing, 1
        lda     #OWNER_MAIN
        sta     t_owner
        jsr     s_stop
        EXPECT  playing + 2, 0
        EXPECT  playing, 1
        PLAY    low, OWNER_MAIN
        lda     #0
        jsr     s_focus
        EXPECT  playing, 0
        EXPECT  playing + 1, 1
        PLAY    low, OTHER
        EXPECT_CS
        lda     #OTHER
        jsr     s_focus
        PLAY    low, OTHER
        ldy     #OTHER + 1
        lda     #$FF
        jsr     s_ended
        EXPECT  playing + 2, 1
        ldy     #OTHER
        lda     #OTHER
        jsr     s_ended
        EXPECT  playing + 2, 0
        EXPECT  playing + 1, 1
        ldy     #OWNER_LIBRARY
        lda     #$FF
        jsr     s_ended
        EXPECT  playing + 1, 0

        ; One without an end ends after its last step, and its memory is
        ; free once it is played.
        ldx     #79
        lda     #1
@make:
        sta     made,x
        dex
        bpl     @make
        PLAY    made, OTHER
        ldx     #79
        lda     #0
@gone:
        sta     made,x
        dex
        bpl     @gone
        FRAMES  ES_MAX
        EXPECT  playing, 1
        FRAMES  1
        EXPECT  playing, 0

        ; NTSC: its own notes, every sixth frame passed over.
        lda     #60
        sta     FRAME_RATE
        jsr     t_start
        PLAY    low, OWNER_MAIN
        PLAY    tune, OWNER_MAIN
        PLAY    high, OWNER_MAIN
        FRAMES  1
        EXPECT16 SID_FREQ + V3, A4_NTSC
        EXPECT16 SID_FREQ, 32407
        FRAMES  4
        EXPECT16 SID_FREQ, 32407 + 4 * 127 * 8
        FRAMES  1
        EXPECT16 SID_FREQ, 32407 + 4 * 127 * 8
        FRAMES  6
        EXPECT16 SID_FREQ, 32407 + 9 * 127 * 8

        lda     #0
        tax
        jmp     _exit
fail:
        lda     check
        ldx     #0
        jmp     _exit
