; Test of the commands in force as windows are selected (window_set_state,
; src/tv/window.s) under sim65, with the real desktop: a window with a
; command set of its own has that set while it is selected, with what it
; turned off, and keeps it while another is; a window without one has
; every command each time it is selected, whatever the window before it
; had off, and what it turned off itself does not last.
;
; The windows are the system's (owner 0).
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: owner desk sound clip main fullscreen under document app seg timer dos library segments dialog controls cluster input menu window desktop view group program draw rect math dirty events pointer devices keyboard frame video zp io ext o65 decrunch memory kext error shared deskzp settings ../tests/overlay

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "window.inc"
        .include "commands.inc"

        .export _main, load_file, load_segment
        .export seg_table, seg_table_hi
        .import _exit
        .import mem_init, settings_boot, desk_setup, desk_put
        .import open_window, window_init
        .import window_class, frame_class
        .import enable_command, disable_command, command_enabled
        .import queue_flush, queue_put, queue_peek, get_event, pending
        .import call_method, redraw, dirty_count
        .importzp r0, r1, self

TEST_HEAP       = $9400
TEST_END        = $BC00

        .segment "BSS"

check:      .res 1
program:    .res 2
an_event:   .res EVENT_SIZE     ; QUEUE's
set0:       .res 32             ; window 0's command set
set2:       .res 32             ; and window 2's

        .segment "DATA"

; Windows 0 and 2 have a command set of their own; window 1 has none.
window0:    WINDOW  0, 0, 14, 4, title, WF_ALL, 0, set0
window1:    WINDOW  2, 1, 14, 4, title, WF_ALL
window2:    WINDOW  4, 2, 14, 4, title, WF_ALL, 0, set2

        .segment "RODATA"

no_settings: .byte  "64S", 0
title:      .byte   " W ", 0

        .segment "CODE"

; Puts an event in the queue.
.macro QUEUE type, b1, b2, b3
        lda     #type
        sta     an_event
        lda     #b1
        sta     an_event + 1
        lda     #b2
        sta     an_event + 2
        lda     #b3
        sta     an_event + 3
        lda     #<an_event
        ldx     #>an_event
        jsr     queue_put
.endmacro

; Opens window i.
.macro OPEN i
        lda     #<.ident(.sprintf("window%d", i))
        ldx     #>.ident(.sprintf("window%d", i))
        ldy     #0
        jsr     open_window
        jsr     run_events
.endmacro

; Presses C= with a number: that window comes forward.
.macro KEY number
        QUEUE   EV_KEY_DOWN, '0' + number, MOD_CBM, 0
        jsr     run_events
.endmacro

; Fails the test unless the command is enabled, or is not.
.macro EXPECT_ON command
        lda     #command
        jsr     command_enabled
        lda     #0
        rol     a
        cmp     #1
        jsr     expect_equal
.endmacro

.macro EXPECT_OFF command
        lda     #command
        jsr     command_enabled
        lda     #0
        rol     a
        jsr     expect_equal
.endmacro

; Fails the test unless window i is the active one.
.macro EXPECT_ACTIVE i
        lda     .ident(.sprintf("window%d", i)) + V_STATE
        and     #SF_ACTIVE
        cmp     #SF_ACTIVE
        jsr     expect_equal
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0 (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0 + 1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1 + 1
        jsr     mem_init
        jsr     queue_flush
        lda     #<no_settings
        ldx     #>no_settings
        jsr     settings_boot
        jsr     desk_setup
        jsr     desk_put
        lda     self
        sta     program
        lda     self + 1
        sta     program + 1
.repeat 3, i
        lda     #<.ident(.sprintf("window%d", i))
        sta     self
        lda     #>.ident(.sprintf("window%d", i))
        sta     self + 1
        jsr     window_init
.endrepeat
        jsr     run_events

        ; 1 to 4: window 0 opens with every command; it turns two off.
        OPEN    0
        EXPECT_ACTIVE 0
        EXPECT_ON CM_USER
        lda     #CM_USER
        jsr     disable_command
        lda     #CM_USER + 4
        jsr     disable_command
        EXPECT_OFF CM_USER
        EXPECT_OFF CM_USER + 4

        ; 5 to 8: window 1, which has no set, opens: every command is on
        ; for it, those too; window 0's set keeps them off.
        OPEN    1
        EXPECT_ACTIVE 1
        EXPECT_ON CM_USER
        EXPECT_ON CM_USER + 4
        lda     set0 + CM_USER / 8
        and     #1 << (CM_USER & 7)
        jsr     expect_equal

        ; 9 to 13: it turns one off itself; window 0 forward again has
        ; its own two off, and not that one.
        lda     #CM_USER + 1
        jsr     disable_command
        EXPECT_OFF CM_USER + 1
        KEY     1
        EXPECT_ACTIVE 0
        EXPECT_OFF CM_USER
        EXPECT_OFF CM_USER + 4
        EXPECT_ON CM_USER + 1

        ; 14 to 17: window 1 forward again: every command, the one it
        ; had off too.
        KEY     2
        EXPECT_ACTIVE 1
        EXPECT_ON CM_USER
        EXPECT_ON CM_USER + 4
        EXPECT_ON CM_USER + 1

        ; 18 to 22: window 2 opens with every command, and turns one
        ; off; window 1 after it has every command; window 2 again has
        ; its one off, window 0 its two.
        OPEN    2
        EXPECT_ON CM_USER
        lda     #CM_USER + 2
        jsr     disable_command
        KEY     2
        EXPECT_ON CM_USER + 2
        KEY     3
        EXPECT_OFF CM_USER + 2
        EXPECT_ON CM_USER
        KEY     1
        EXPECT_OFF CM_USER

        ; 23, 24: a command window 0 turns on again while it is selected
        ; is on when it comes forward the next time.
        lda     #CM_USER
        jsr     enable_command
        KEY     2
        KEY     1
        EXPECT_ON CM_USER
        EXPECT_OFF CM_USER + 4

        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; Fails the test unless Z is set.
; ------------------------------------------------------------------------
expect_equal:
        php
        inc     check
        plp
        beq     :+
        lda     check
        ldx     #0
        jmp     _exit
:       rts

; ------------------------------------------------------------------------
; Gives the program every event waiting, as its modal loop would, and
; then draws what is left to draw.
; ------------------------------------------------------------------------
run_events:
        lda     pending
        bne     @event
        jsr     queue_peek
        bcs     @drawn
@event:
        jsr     get_event
        lda     program
        sta     self
        lda     program + 1
        sta     self + 1
        METHOD  CLASS_HANDLE_EVENT
        jmp     run_events
@drawn:
        lda     program
        sta     self
        lda     program + 1
        sta     self + 1
        lda     dirty_count
        beq     @done
        jmp     redraw
@done:
        rts

; The stubs of file.s's: nothing is loaded here.
load_file:
load_segment:
        sec
        rts
seg_table:
        .res    1
seg_table_hi:
        .res    1
