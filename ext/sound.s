; The SID as the system's sound (docs/plan.md, "Sound"): a KEXT of
; KIND_SOUND (tag.inc, "Entry tables") that plays effects (sdk/sound.inc),
; its entry table in its tag. Every C64 has a SID, so there is no probe.
;
; An effect plays on one of the three voices, from a copy in that voice's
; buffer: the program's own may move or go while the interrupt reads. The
; interrupt moves each voice that plays on, once a frame; the entries,
; from the main loop, take a voice from it (playing 0) before they change
; it, and give it back last, so interrupts stay on.
;
; Heard are the main program and one owner more, the active window's
; application, which the desktop names (SND_FOCUS).
;
; X is a voice, 0 to 2, all through; the interrupt uses no zero page.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "sound.inc"

        .export entries, start, interrupt, playing, owner ; for the tests

VOICES          = 3
BUFFER          = 64            ; a voice's: a whole effect
GATE            = %00000001     ; in SID_CONTROL: the note is held
NTSC_RATE       = 60
LAST_BYTE       = EF_STEPS + ES_MAX * ES_SIZE
        .assert LAST_BYTE < BUFFER, error, "an effect does not fit a buffer"
        .assert VOICES * BUFFER <= 256, error, "the buffers must fit an index"

        .segment "TAG"

        EXTENSION KIND_SOUND, 1, 0, 0, start, 0, 0, 0, 0, interrupt, entries, "SOUND"

        .segment "RODATA"

; Each voice's registers and buffer.
registers: .byte 0, SID_VOICE, 2 * SID_VOICE
buffer_at: .byte 0, BUFFER, 2 * BUFFER

; The SID's frequencies of octave 6, C to B: 2^24 * Hz / the clock. PAL's
; (985248 Hz), then NTSC's (1022727 Hz).
.define TOP_NOTES 17820, 18880, 20003, 21192, 22452, 23787, 25202, 26700, 28288, 29970, 31752, 33640
.define TOP_NTSC 17167, 18188, 19270, 20415, 21629, 22916, 24278, 25722, 27251, 28872, 30589, 32407
top_lo: .lobytes TOP_NOTES
        .lobytes TOP_NTSC
top_hi: .hibytes TOP_NOTES
        .hibytes TOP_NTSC
TOP_OCTAVE      = 6

        .segment "BSS"

buffers:    .res VOICES * BUFFER
playing:    .res VOICES         ; not 0: the interrupt plays it
owner:      .res VOICES         ; whose effect it has, or had; 0 for none
priority:   .res VOICES
left:       .res VOICES         ; frames to go in this step
at:         .res VOICES         ; the next step, in buffers
wave:       .res VOICES         ; SID_CONTROL without the gate
freq_lo:    .res VOICES
freq_hi:    .res VOICES
slide_lo:   .res VOICES
slide_hi:   .res VOICES
pulse_lo:   .res VOICES
pulse_hi:   .res VOICES
focus:      .res 1              ; the owner heard beside the main program
last_voice: .res 1              ; the voice taken last
caller:     .res 1              ; whose call it is
rate:       .res 1              ; 0 for PAL's notes, 12 for NTSC's
sixth:      .res 1              ; NTSC: frames until the one passed over
temp:       .res 1              ; x_play's
halvings:   .res 1              ; set_pitch's: octaves below the top one

        .segment "CODE"

; The entry table (sdk/sound.inc).
        KEXT_TABLE SND_VERSION
entries:
        jmp     x_ended                 ; SND_ENDED
        jmp     x_play                  ; SND_PLAY
        jmp     x_stop                  ; SND_STOP
        jmp     x_focus                 ; SND_FOCUS
                                        ; SND_VOLUME: on into it
; ------------------------------------------------------------------------
; Sets the volume.
;
; @param A  0 to 15 (the filter's bits stay 0)
; ------------------------------------------------------------------------
x_volume:
        and     #%00001111
        sta     SID_VOLUME
        rts

; ------------------------------------------------------------------------
; Quiet, at full volume; the notes for this machine's clock.
;
; @return C  clear
; ------------------------------------------------------------------------
start:
        ldx     #SID_VOLUME - SID - 1
        lda     #0
@register:
        sta     SID,x
        dex
        bpl     @register
        ldx     #VOICES - 1
@voice:
        sta     playing,x
        sta     owner,x
        dex
        bpl     @voice
        sta     focus
        sta     last_voice
        sta     rate
        ldx     FRAME_RATE
        cpx     #NTSC_RATE
        bne     @pal
        lda     #12
        sta     rate
        lda     #6
@pal:
        sta     sixth                   ; 0 on PAL: never counted
        lda     #15
        jsr     x_volume
        clc
        rts

; ------------------------------------------------------------------------
; Plays an effect of the caller's.
;
; @param A  the effect, low byte (X high byte)
; @return C  set when it is not played
; Changes r0 and r1.
; ------------------------------------------------------------------------
x_play:
        sta     @priority + 1
        sta     @byte + 1
        stx     @priority + 2
        stx     @byte + 2
        jsr     find_caller
        bcs     @no
        cmp     #OWNER_MAIN
        beq     @heard
        cmp     focus
        bne     @no
@heard:
@priority:
        ldy     $FFFF                   ; EF_PRIORITY (address written above)
        .assert EF_PRIORITY = 0, error

        ; A free voice, from the one after the last taken on, so a note
        ; that dies away is left to do so.
        ldx     last_voice
        jsr     next_voice
        lda     playing,x
        beq     @take
        jsr     next_voice
        lda     playing,x
        beq     @take
        jsr     next_voice
        lda     playing,x
        beq     @take

        ; None: the one of the lowest priority, unless that is higher.
        ldx     #0
        lda     priority
        cmp     priority + 1
        bcc     @third
        inx
        lda     priority + 1
@third:
        cmp     priority + 2
        bcc     @lowest
        ldx     #2
        lda     priority + 2
@lowest:
        sta     temp
        cpy     temp
        bcs     @take
@no:
        sec
        rts

@take:
        lda     #0
        sta     playing,x               ; the interrupt leaves it alone
        stx     last_voice
        tya
        sta     priority,x
        lda     caller
        sta     owner,x

        ; The effect, or what is there: at most LAST_BYTE bytes and an end.
        lda     buffer_at,x
        clc
        adc     #EF_STEPS
        sta     at,x
        adc     #LAST_BYTE - EF_STEPS
        tay
        lda     #0
        sta     buffers,y
        stx     temp
        ldx     #LAST_BYTE - 1
@copy:
        dey
@byte:
        lda     $FFFF,x                 ; (its address written above)
        sta     buffers,y
        dex
        bpl     @copy
        ldx     temp

        ; Its pulse width: 8 bits to 12.
        lda     #0
        sta     pulse_hi,x
        lda     buffers + EF_PULSE,y
        asl     a
        rol     pulse_hi,x
        asl     a
        rol     pulse_hi,x
        asl     a
        rol     pulse_hi,x
        asl     a
        rol     pulse_hi,x
        sta     pulse_lo,x
        lda     #0
        sta     left,x
        inc     playing,x               ; the interrupt's from here
        clc
        rts

; The voice after X, round.
next_voice:
        inx
        cpx     #VOICES
        bcc     @done
        ldx     #0
@done:
        rts

; ------------------------------------------------------------------------
; Finds whose code called the entry this is called from.
;
; @return A  its owner, in caller too; C set when it is in no block
; Changes r0 and r1. Keeps nothing.
; ------------------------------------------------------------------------
find_caller:
        tsx
        lda     $0103,x                 ; past this routine's own return
        pha
        lda     $0104,x
        tax
        pla
        jsr     mem_owner_of
        sta     caller
        rts

; ------------------------------------------------------------------------
; Stops the caller's effects. Changes r0 and r1.
; ------------------------------------------------------------------------
x_stop:
        jsr     find_caller
        bcs     done
        tay
        bne     x_ended                 ; always: the owners from it to it

; ------------------------------------------------------------------------
; Names the owner heard beside the main program; the others' effects stop,
; those dying away too.
;
; @param A  the owner, or 0 for none
; ------------------------------------------------------------------------
x_focus:
        sta     focus
        sec
        sbc     #1                      ; 0: $FF, all of them
        ldy     #OWNER_MAIN + 1
        jsr     x_ended
        ldy     focus
        beq     done
        iny
        lda     #$FF
        ; fall through

; ------------------------------------------------------------------------
; Stops owners' effects (KEXT_ENDED: their memory went). Changes A and X.
;
; @param Y  the first owner
; @param A  the last
; ------------------------------------------------------------------------
x_ended:
        sta     @last + 1
        sty     @first + 1
        ldx     #VOICES - 1
@voice:
        lda     owner,x
        beq     @next
@first:
        cmp     #0                      ; the owners, written above
        bcc     @next
@last:
        cmp     #0
        beq     @stop
        bcs     @next
@stop:
        lda     #0
        sta     playing,x               ; first: the interrupt leaves it
        sta     owner,x
        ldy     registers,x
        sta     SID_CONTROL,y           ; no waveform: silent at once
        sta     SID_AD,y
        sta     SID_SR,y
@next:
        dex
        bpl     @voice
done:
        rts

; ------------------------------------------------------------------------
; From the interrupt, twice a frame: in the frame's round moves the voices
; that play on, but in every sixth frame on NTSC, so a second has 50.
;
; @param A  the round: 0 for the frame's
; ------------------------------------------------------------------------
interrupt:
        cmp     #0
        bne     done
        lda     sixth
        beq     @play                   ; PAL
        dec     sixth
        bne     @play
        lda     #6
        sta     sixth
        rts
@play:
        ldx     #VOICES - 1
@voice:
        lda     playing,x
        beq     @next
        jsr     play_voice
@next:
        dex
        bpl     @voice
        rts

; ------------------------------------------------------------------------
; Moves a voice on by a frame.
; ------------------------------------------------------------------------
play_voice:
        lda     left,x
        beq     next_step
        dec     left,x

        ; The slide, to the lowest or the highest pitch at most.
        lda     freq_lo,x
        clc
        adc     slide_lo,x
        sta     freq_lo,x
        lda     freq_hi,x
        adc     slide_hi,x
        sta     freq_hi,x
        lda     slide_hi,x
        bmi     @down
        bcc     @slid
        lda     #$FF
        bne     @end                    ; always
@down:
        bcs     @slid
        lda     #0
@end:
        sta     freq_lo,x
        sta     freq_hi,x
@slid:

        ; The pulse width's sweep, within its 12 bits.
        ldy     buffer_at,x
        lda     buffers + EF_SWEEP,y
        beq     write_voice
        ldy     #0
        asl     a                       ; its sign
        bcc     @up
        dey
@up:
        ror     a
        clc
        adc     pulse_lo,x
        sta     pulse_lo,x
        tya
        adc     pulse_hi,x
        cmp     #$10
        bcc     @width                  ; still 12 bits
        tya                             ; below 0: 0; past the widest: $FFF
        eor     #$FF
        sta     pulse_lo,x
        and     #$0F
@width:
        sta     pulse_hi,x
        ; fall through

; ------------------------------------------------------------------------
; Writes a voice's pitch and pulse width.
; ------------------------------------------------------------------------
write_voice:
        ldy     registers,x
        lda     freq_lo,x
        sta     SID_FREQ,y
        lda     freq_hi,x
        sta     SID_FREQ + 1,y
        lda     pulse_lo,x
        sta     SID_PULSE,y
        lda     pulse_hi,x
        sta     SID_PULSE + 1,y
        rts

; ------------------------------------------------------------------------
; Starts a voice's next step; at the end lets the note go, and the voice is
; free.
; ------------------------------------------------------------------------
next_step:
        ldy     at,x
        lda     buffers + ES_FRAMES,y
        bne     @step
        sta     playing,x
        ldy     registers,x
        lda     wave,x
        sta     SID_CONTROL,y
        rts
@step:
        sec
        sbc     #1
        sta     left,x                  ; this frame is its first
        lda     buffers + ES_WAVE,y
        and     #$F0
        sta     wave,x

        ; The slide, times 8.
        lda     #0
        sta     slide_hi,x
        lda     buffers + ES_SLIDE,y
        sta     slide_lo,x
        bpl     @times
        dec     slide_hi,x
@times:
        asl     slide_lo,x
        rol     slide_hi,x
        asl     slide_lo,x
        rol     slide_hi,x
        asl     slide_lo,x
        rol     slide_hi,x

        lda     buffers + ES_NOTE,y
        pha
        tya
        clc
        adc     #ES_SIZE
        sta     at,x
        pla
        cmp     #NOTE_HOLD
        beq     @hold                   ; C set
        bcs     @rest
        pha
        jsr     set_pitch
        pla                             ; N: tied
        bmi     @hold

        ; A note struck: let go first.
        lda     wave,x
        ldy     registers,x
        sta     SID_CONTROL,y
@hold:
        jsr     write_voice             ; Y the voice's registers
        stx     @voice + 1
        lda     buffer_at,x
        tax
        lda     buffers + EF_AD,x
        sta     SID_AD,y
        lda     buffers + EF_SR,x
        sta     SID_SR,y
@voice:
        ldx     #0                      ; (written above)
        lda     wave,x
        ora     #GATE
        sta     SID_CONTROL,y
        rts
@rest:
        lda     wave,x
        ldy     registers,x
        sta     SID_CONTROL,y
        rts

; ------------------------------------------------------------------------
; Sets a voice's pitch to a note: octave 6's, halved for each one below.
;
; @param A  the note, with or without NOTE_TIED
; ------------------------------------------------------------------------
set_pitch:
        and     #<~NOTE_TIED
        cmp     #NOTES
        bcc     @known
        lda     #NOTES - 1
@known:
        ldy     #TOP_OCTAVE + 1
        sec
@octave:
        dey
        sbc     #12
        bcs     @octave
        adc     #12                     ; C clear: the note in its octave
        sty     halvings
        clc
        adc     rate
        tay
        lda     top_hi,y
        sta     freq_hi,x
        lda     top_lo,y
        ldy     halvings
        beq     @set
@halve:
        lsr     freq_hi,x
        ror     a
        dey
        bne     @halve
@set:
        sta     freq_lo,x
        rts
