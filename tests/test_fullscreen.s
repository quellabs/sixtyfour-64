; Unit test of full-screen applications' start and end
; (src/desk/fullscreen.s) under sim65, with stand-ins for the rest of the
; desktop: the screen is one application's at a time, and another that asks
; is quit; at its end the characters, the look, the paper and the sprites
; come back, once, and only at its own. The simulator has no chips over
; $D000: the VIC-II's registers are the first $30 bytes of the characters
; kept there, which are not compared, and that the port is right while they
; are copied is only seen in VICE.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: fullscreen under ../tests/overlay

        .include "hw.inc"

        .export _main
        .export sprite_give, open_window, app_quit
        .export look_set, enable_all_commands
        .exportzp r0, r1
        .import _exit
        .import screen_take, full_end, full_owner
        .import nmi_holds, nmi_frees    ; overlay.s

APP             = 17

        .segment "ZEROPAGE"

r0:         .res 2
r1:         .res 2

        .segment "BSS"

check:      .res 1
failed:     .res 1              ; the carry
looks:      .res 1              ; how often look_set was called
wrong:      .res 1              ; not 0: a character is not as it should be
status:     .res 1              ; the processor's
opened:     .res 3              ; open_window's
quitted:    .res 1              ; app_quit's owner
sprites:    .res 1              ; a bit for each given back
enabled:    .res 1              ; the window open when all were enabled

        .segment "CODE"

.macro EXPECT address, value
        inc     check
        lda     address
        cmp     #<(value)
        beq     :+
        jmp     fail
:
.endmacro
.macro TAKE address, owner
        lda     #<(address)
        ldx     #>(address)
        ldy     #owner
        jsr     screen_take
        lda     #0
        rol     a
        sta     failed
.endmacro

_main:
        lda     #0
        ldx     #enabled - check
@clear:
        sta     check,x
        dex
        bpl     @clear

        ; The desktop's characters, each byte its own.
        lda     #BANK_IO
        sta     CPU_PORT
        ldx     #0
@shape:
        .repeat 4, page
        txa
        eor     #$11 * (page + 1)
        sta     CHARSET + page * $100,x
        .endrepeat
        inx
        bne     @shape

        ; The screen blank from under the bar to its end, no further; the
        ; window open, the characters as they were, the NMI free again.
        lda     #'x'
        sta     SCREEN + 39
        sta     SCREEN + 40
        sta     SCREEN + 999
        sta     SCREEN + 1000
        TAKE    $1234, APP
        EXPECT  failed, 0
        EXPECT  full_owner, APP
        EXPECT  opened, $34
        EXPECT  opened + 1, $12
        EXPECT  opened + 2, APP
        EXPECT  enabled, APP            ; after the window before saved its set
        EXPECT  nmi_holds, 1
        EXPECT  nmi_frees, 1
        EXPECT  CPU_PORT, BANK_IO
        jsr     compare
        EXPECT  wrong, 0
        EXPECT  SCREEN + 39, 'x'
        EXPECT  SCREEN + 40, ' '
        EXPECT  SCREEN + 999, ' '
        EXPECT  SCREEN + 1000, 'x'

        ; Another: quit, without a box, and the first keeps it.
        TAKE    $5678, APP + 1
        EXPECT  failed, 1
        EXPECT  quitted, APP + 1
        EXPECT  full_owner, APP
        EXPECT  nmi_holds, 1            ; nothing kept over the desktop's

        ; It makes shapes of its own, all of them.
        ldx     #0
        lda     #$F0
@own:
        .repeat 8, page
        sta     CHARSET + page * $100,x
        .endrepeat
        inx
        bne     @own

        ; The end of another application changes nothing.
        lda     #APP + 1
        jsr     full_end
        EXPECT  full_owner, APP
        EXPECT  looks, 0
        EXPECT  CHARSET + $80, $F0

        ; Its own: all back, the interrupts left off when they are.
        lda     #0
        sta     VIC_PAPER
        sta     VIC_SPR0_COLOR
        lda     #$FE
        sta     VIC_SPR_WIDE
        lda     #'x'
        sta     SCREEN + 500
        lda     #APP
        sei
        jsr     full_end
        php
        cli
        pla
        and     #%00000100
        sta     status
        EXPECT  status, %00000100
        EXPECT  full_owner, 0
        EXPECT  looks, 1
        EXPECT  nmi_holds, 3
        EXPECT  nmi_frees, 3
        EXPECT  CPU_PORT, BANK_IO
        jsr     compare
        EXPECT  wrong, 0
        ldx     #$30
@reversed:
        .repeat 4, page
        lda     CHARSET + page * $100,x
        eor     CHARSET + $400 + page * $100,x
        eor     #$FF
        ora     wrong
        sta     wrong
        .endrepeat
        inx
        bne     @reversed
        EXPECT  wrong, 0
        EXPECT  VIC_PAPER, COLOR_BLUE
        EXPECT  VIC_SPR0_COLOR, COLOR_WHITE
        EXPECT  sprites, %11111110
        EXPECT  VIC_SPR_WIDE, 0
        EXPECT  SCREEN + 500, ' '

        ; Again (the error page came first): nothing more.
        lda     #APP
        jsr     full_end
        EXPECT  looks, 1
        EXPECT  nmi_holds, 3

        lda     #0
        tax
        jmp     _exit

fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Compares the lower half of the characters with the desktop's.
;
; @return wrong  0 when they are the same
; ------------------------------------------------------------------------
compare:
        lda     #0
        sta     wrong
        ldx     #$30
@byte:
        .repeat 4, page
        txa
        eor     #$11 * (page + 1)
        eor     CHARSET + page * $100,x
        ora     wrong
        sta     wrong
        .endrepeat
        inx
        bne     @byte
        rts

; ------------------------------------------------------------------------
; The stand-ins.
; ------------------------------------------------------------------------
look_set:
        inc     looks
        rts
sprite_give:
        tax
        lda     #0
        sec
@bit:
        rol     a
        dex
        bpl     @bit
        ora     sprites
        sta     sprites
        rts
open_window:
        sta     opened
        stx     opened + 1
        sty     opened + 2
        rts
enable_all_commands:
        lda     opened + 2
        sta     enabled
        rts
app_quit:
        sty     quitted
        rts
