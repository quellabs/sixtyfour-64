; Test of the numbers windows get (open_window, src/desk/app.s) under
; sim65, with the real desktop: a window that opens gets the lowest number
; from 1 to 9 that no window on the desktop has, or none when all nine are
; taken; a window that closed has given its number up; the frame shows the
; number; and C= with it brings the window forward.
;
; The windows are the system's (owner 0), so closing one ends no
; application. A window is closed while it is in front, as its command
; goes to the active window.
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
        .import open_window, window_init, post_command
        .import window_class, frame_class
        .import queue_flush, queue_put, queue_peek, get_event, pending
        .import call_method, redraw, dirty_count
        .importzp r0, r1, self

TEST_HEAP       = $9400
TEST_END        = $BC00
WINDOWS         = 10            ; one more than there are numbers
WIDTH           = 14

        .segment "BSS"

check:      .res 1
program:    .res 2
an_event:   .res EVENT_SIZE     ; QUEUE's

        .segment "DATA"

; Window i is at (2 * i, i) on the desktop, so at row i + 1 of the screen:
; each one's top row stays in sight under those opened after it.
.repeat WINDOWS, i
.ident(.sprintf("window%d", i)):
        WINDOW  2 * i, i, WIDTH, 4, title, WF_ALL
.endrepeat

        .segment "RODATA"

no_settings: .byte  "64S", 0
title:      .byte   " W ", 0

        .segment "CODE"

; Window i's record is the label window with i after it.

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

; Fails the test unless Z is set.
.macro CHECK
        jsr     expect_equal
.endmacro

; Opens window i.
.macro OPEN i
        lda     #<.ident(.sprintf("window%d", i))
        ldx     #>.ident(.sprintf("window%d", i))
        jsr     open
.endmacro

; Closes window i, which is in front.
.macro CLOSE i
        lda     #<.ident(.sprintf("window%d", i))
        ldx     #>.ident(.sprintf("window%d", i))
        jsr     close
.endmacro

; Presses C= with a number.
.macro KEY number
        QUEUE   EV_KEY_DOWN, '0' + number, MOD_CBM, 0
        jsr     run_events
.endmacro

; Fails the test unless window i has the number (0: none).
.macro EXPECT_NUMBER i, number
        lda     .ident(.sprintf("window%d", i)) + W_NUMBER
        cmp     #number
        CHECK
.endmacro

; Fails the test unless window i is the active one, or is not.
.macro EXPECT_ACTIVE i
        lda     .ident(.sprintf("window%d", i)) + V_STATE
        and     #SF_ACTIVE
        cmp     #SF_ACTIVE
        CHECK
.endmacro

.macro EXPECT_INACTIVE i
        lda     .ident(.sprintf("window%d", i)) + V_STATE
        and     #SF_ACTIVE
        CHECK
.endmacro

; Fails the test unless window i is on the desktop, or is not.
.macro EXPECT_OPEN i
        lda     .ident(.sprintf("window%d", i)) + V_OWNER + 1
        cmp     #1                      ; C set when it has an owner
        lda     #0
        rol     a
        cmp     #1
        CHECK
.endmacro

.macro EXPECT_CLOSED i
        lda     .ident(.sprintf("window%d", i)) + V_OWNER + 1
        CHECK
.endmacro

; Fails the test unless the cell at (column, row) holds code.
.macro EXPECT_CELL column, row, code
        lda     SCREEN + (row) * 40 + (column)
        cmp     #code
        CHECK
.endmacro

; Fails the test unless window i's frame shows the code where its number
; goes: 4 before the end of its top row.
.macro EXPECT_SHOWN i, code
        EXPECT_CELL 2 * (i) + WIDTH - 4, (i) + 1, code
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

        ; Every window gets its frame once; it is opened and closed after.
.repeat WINDOWS, i
        lda     #<.ident(.sprintf("window%d", i))
        sta     self
        lda     #>.ident(.sprintf("window%d", i))
        sta     self + 1
        jsr     window_init
.endrepeat
        jsr     run_events

        ; 1-3: before it opens a window has no number.
        EXPECT_NUMBER 0, 0
        EXPECT_NUMBER 1, 0
        EXPECT_NUMBER 9, 0

        ; 4-9: the first three get 1, 2 and 3 in the order they open, and
        ; each frame shows its number.
        OPEN    0
        OPEN    1
        OPEN    2
        EXPECT_NUMBER 0, 1
        EXPECT_NUMBER 1, 2
        EXPECT_NUMBER 2, 3
        EXPECT_SHOWN 0, '1'
        EXPECT_SHOWN 1, '2'
        EXPECT_SHOWN 2, '3'

        ; 10-14: C= with a number brings that window forward.
        EXPECT_ACTIVE 2
        KEY     1
        EXPECT_ACTIVE 0
        EXPECT_INACTIVE 2
        KEY     2
        EXPECT_ACTIVE 1
        EXPECT_INACTIVE 0

        ; 15-19: the second closes, and the window opened next gets its
        ; number, the lowest free one; the key is the new window's.
        CLOSE   1
        EXPECT_CLOSED 1
        OPEN    3
        EXPECT_NUMBER 3, 2
        EXPECT_SHOWN 3, '2'
        KEY     1
        EXPECT_ACTIVE 0
        KEY     2
        EXPECT_ACTIVE 3

        ; 20-22: with none free below, the next one up; the window that
        ; closed opens again with the number free now, not the one it had.
        OPEN    4
        EXPECT_NUMBER 4, 4
        OPEN    1
        EXPECT_NUMBER 1, 5
        EXPECT_SHOWN 1, '5'

        ; 23-26: up to nine.
        OPEN    5
        OPEN    6
        OPEN    7
        OPEN    8
        EXPECT_NUMBER 5, 6
        EXPECT_NUMBER 6, 7
        EXPECT_NUMBER 7, 8
        EXPECT_NUMBER 8, 9

        ; 27-30: the tenth has none: it opens, in front, and its frame
        ; shows its line where a number would be.
        OPEN    9
        EXPECT_OPEN 9
        EXPECT_NUMBER 9, 0
        EXPECT_ACTIVE 9
        EXPECT_SHOWN 9, CH_DHLINE

        ; 31-33: the others keep theirs, and their keys.
        EXPECT_NUMBER 8, 9
        KEY     9
        EXPECT_ACTIVE 8
        EXPECT_INACTIVE 9

        ; 34-36: the first closes: 1 is free again though a window
        ; without a number is open, and the first gets it back.
        KEY     1
        CLOSE   0
        EXPECT_CLOSED 0
        OPEN    0
        EXPECT_NUMBER 0, 1
        EXPECT_NUMBER 9, 0

        ; 37-40: two close, 3 and 7: the next two opened get them, the
        ; lower first.
        KEY     3
        EXPECT_ACTIVE 2
        CLOSE   2
        KEY     7
        EXPECT_ACTIVE 6
        CLOSE   6
        OPEN    6
        EXPECT_NUMBER 6, 3
        OPEN    2
        EXPECT_NUMBER 2, 7

        ; 41-49: no two windows have a number alike: 1 to 9 once each.
        EXPECT_NUMBER 0, 1
        EXPECT_NUMBER 3, 2
        EXPECT_NUMBER 6, 3
        EXPECT_NUMBER 4, 4
        EXPECT_NUMBER 1, 5
        EXPECT_NUMBER 5, 6
        EXPECT_NUMBER 2, 7
        EXPECT_NUMBER 7, 8
        EXPECT_NUMBER 8, 9

        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; Opens a window as open_window's caller would: one of the system's.
;
; @param A  the window, low byte (X high byte)
; ------------------------------------------------------------------------
open:
        ldy     #0
        jsr     open_window
        jmp     run_events

; ------------------------------------------------------------------------
; Closes the window in front.
;
; @param A  the window, low byte (X high byte)
; ------------------------------------------------------------------------
close:
        sta     self
        stx     self + 1
        lda     #CM_CLOSE
        jsr     post_command
        jmp     run_events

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
