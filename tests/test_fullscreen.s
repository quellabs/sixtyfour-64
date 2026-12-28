; Unit test of full-screen applications' start and end
; (src/desk/fullscreen.s) under sim65, with stand-ins for the rest of the
; desktop: the screen is one application's at a time; without FONT, or
; when another has it, the application is quit; at its end the characters,
; the look, the paper and the sprites come back, once, and only at its own.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: fullscreen ../tests/overlay

        .include "hw.inc"

        .export _main
        .export lib_use, lib_release, sprite_give, open_window, app_quit
        .export error_box, pointer_set, look_set, enable_all_commands
        .export arrow_again
        .exportzp self
        .import _exit
        .import screen_take, full_end, full_owner

APP             = 17

        .segment "ZEROPAGE"

self:       .res 2

        .segment "BSS"

check:      .res 1
failed:     .res 1              ; the carry
no_file:    .res 1              ; $80: FONT cannot be read
used:       .res 1              ; its users
built:      .res 1              ; how often it was called
looks:      .res 1              ; and look_set, after it
opened:     .res 3              ; open_window's
quitted:    .res 1              ; app_quit's owner
errors:     .res 1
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

        ; FONT not there: said, the application quit, nobody has the screen.
        lda     #$80
        sta     no_file
        TAKE    $1234, APP
        EXPECT  failed, 1
        EXPECT  errors, 1
        EXPECT  quitted, APP
        EXPECT  full_owner, 0

        ; There: the screen blank from under the bar to its end, no
        ; further; the window open, FONT kept and not yet called.
        lda     #0
        sta     no_file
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
        EXPECT  used, 1
        EXPECT  built, 0
        EXPECT  SCREEN + 39, 'x'
        EXPECT  SCREEN + 40, ' '
        EXPECT  SCREEN + 999, ' '
        EXPECT  SCREEN + 1000, 'x'

        ; Another: quit, without a box, and the first keeps it.
        TAKE    $5678, APP + 1
        EXPECT  failed, 1
        EXPECT  errors, 1
        EXPECT  quitted, APP + 1
        EXPECT  full_owner, APP

        ; The end of another application changes nothing.
        lda     #APP + 1
        jsr     full_end
        EXPECT  full_owner, APP
        EXPECT  built, 0

        ; Its own: all back, and FONT given back.
        lda     #0
        sta     VIC_PAPER
        sta     VIC_SPR0_COLOR
        lda     #$FE
        sta     VIC_SPR_WIDE
        lda     #'x'
        sta     SCREEN + 500
        lda     #APP
        jsr     full_end
        EXPECT  full_owner, 0
        EXPECT  built, 1
        EXPECT  looks, 1
        EXPECT  used, 0
        EXPECT  VIC_PAPER, COLOR_BLUE
        EXPECT  VIC_SPR0_COLOR, COLOR_WHITE
        EXPECT  sprites, %11111110
        EXPECT  VIC_SPR_WIDE, 0
        EXPECT  SCREEN + 500, ' '

        ; Again (the error page came first): nothing more.
        lda     #APP
        jsr     full_end
        EXPECT  built, 1

        lda     #0
        tax
        jmp     _exit

fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; The stand-ins.
; ------------------------------------------------------------------------
lib_use:
        asl     no_file
        bcs     @done
        inc     used
        lda     #<font
        ldx     #>font
@done:
        rts
font:
        inc     built
        rts
lib_release:
        dec     used
        rts
look_set:                               ; only once the font is built
        lda     built
        sta     looks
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
error_box:
        inc     errors
        sec
pointer_set:
arrow_again:                            ; app.s's: keeps the flags
        rts
