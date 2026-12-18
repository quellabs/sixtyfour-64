; Test of the step 4 screen (src/demo.s), its windows and desktop, under sim65: events are put in
; the queue as the interrupt would, the program handles them as its modal
; loop would, and the screen is read back.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: demo window desktop view group program draw rect dirty queue zp

        .include "../src/hw.inc"
        .include "../src/charset.inc"
        .include "../src/event.inc"
        .include "../src/view.inc"

        .export _main
        .import _exit, demo_setup, get_event, pending, call_method
        .import queue_init, queue_put, queue_peek, irq_event
        .import redraw, dirty_count
        .importzp self

        .segment "BSS"

check:   .res 1
program: .res 2

        .segment "CODE"

; Puts an event in the queue.
.macro QUEUE type, b1, b2, b3
        lda     #type
        sta     irq_event
        lda     #b1
        sta     irq_event + 1
        lda     #b2
        sta     irq_event + 2
        lda     #b3
        sta     irq_event + 3
        jsr     queue_put
.endmacro

; Fails the test unless the cell at (column, row) holds code.
.macro EXPECT_CELL column, row, code
        inc     check
        lda     SCREEN + (row) * 40 + (column)
        cmp     #code
        beq     :+
        jmp     fail
:
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0 (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        jsr     queue_init
        jsr     demo_setup
        lda     self
        sta     program
        lda     self+1
        sta     program+1
        jsr     run_events

        ; 1-3: window one in front, active, its line focused.
        EXPECT_CELL 4, 3, CH_DTOPLEFT
        EXPECT_CELL 6, 5, 'T'
        EXPECT_CELL 15, 5, ' ' | REVERSED

        ; 4-8: a click on window two's title brings it to the front and
        ; makes it active; a key goes to its line.
        QUEUE   EV_MOUSE_DOWN, 28, 7, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 28, 7, 0
        QUEUE   EV_KEY_DOWN, 'a', 0, 0
        jsr     run_events
        EXPECT_CELL 14, 7, CH_DTOPLEFT
        EXPECT_CELL 4, 3, CH_TOPLEFT
        EXPECT_CELL 29, 9, 'a'
        EXPECT_CELL 30, 9, ' ' | REVERSED
        EXPECT_CELL 15, 5, ' '

        ; 9: C=+<- brings the window at the back, three, to the front.
        QUEUE   EV_KEY_DOWN, KEY_ARROW, MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 2, 13, CH_DTOPLEFT

        ; 10-11: dragging its title moves it.
        QUEUE   EV_MOUSE_DOWN, 6, 13, BUTTON_LEFT
        QUEUE   EV_MOUSE_MOVE, 8, 15, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 8, 15, 0
        jsr     run_events
        EXPECT_CELL 4, 15, CH_DTOPLEFT
        EXPECT_CELL 2, 13, CH_DESKTOP

        jsr     window_checks
        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; Closing, zooming, choosing by number, sending to the back, sizing with
; the mouse and moving with the keys.
; ------------------------------------------------------------------------
window_checks:
        ; 12-14: window three's close box (5,15: it is at 4,15) closes it; window
        ; two is active again.
        QUEUE   EV_MOUSE_DOWN, 5, 15, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 5, 15, 0
        jsr     run_events
        EXPECT_CELL 4, 15, CH_DESKTOP
        EXPECT_CELL 14, 7, CH_DTOPLEFT
        EXPECT_CELL 32, 7, '2'

        ; 15-17: C=+M zooms it to fill the desktop; again puts it back.
        QUEUE   EV_KEY_DOWN, 'm', MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 0, 1, CH_DTOPLEFT
        EXPECT_CELL 38, 1, CH_UNZOOM
        QUEUE   EV_KEY_DOWN, 'm', MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 14, 7, CH_DTOPLEFT

        ; 18: C=+1 brings window one forward.
        QUEUE   EV_KEY_DOWN, '1', MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 4, 3, CH_DTOPLEFT

        ; 19-20: C=+SHIFT+<- sends it to the back; two is active.
        QUEUE   EV_KEY_DOWN, KEY_ARROW, MOD_CBM | MOD_SHIFT, 0
        jsr     run_events
        EXPECT_CELL 14, 7, CH_DTOPLEFT
        EXPECT_CELL 4, 3, CH_TOPLEFT

        ; 21-23: its bottom right corner (35,16) dragged to (30,14) sizes
        ; it; its line grows with it, here smaller.
        QUEUE   EV_MOUSE_DOWN, 35, 16, BUTTON_LEFT
        QUEUE   EV_MOUSE_MOVE, 30, 14, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 30, 14, 0
        jsr     run_events
        EXPECT_CELL 30, 14, CH_DBOTTOMRIGHT
        EXPECT_CELL 35, 16, CH_DESKTOP
        EXPECT_CELL 29, 9, ' '

        ; 24-25: C=+R, then the right key and RETURN, moves it a cell;
        ; C=+R, C=+right and RUN/STOP leaves it as it was.
        QUEUE   EV_KEY_DOWN, 'r', MOD_CBM, 0
        QUEUE   EV_KEY_DOWN, KEY_RIGHT, 0, 0
        QUEUE   EV_KEY_DOWN, KEY_RETURN, 0, 0
        QUEUE   EV_KEY_DOWN, 'r', MOD_CBM, 0
        QUEUE   EV_KEY_DOWN, KEY_RIGHT, MOD_CBM, 0
        QUEUE   EV_KEY_DOWN, KEY_STOP, 0, 0
        jsr     run_events
        EXPECT_CELL 15, 7, CH_DTOPLEFT
        EXPECT_CELL 31, 14, CH_DBOTTOMRIGHT
        rts

; Ends the program with the failed check's number, from however deep.
fail:
        lda     check
        ldx     #0
        jmp     _exit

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
        lda     program+1
        sta     self+1
        METHOD  CLASS_HANDLE_EVENT
        jmp     run_events
@drawn:
        lda     dirty_count
        beq     @done
        jmp     redraw
@done:
        rts
