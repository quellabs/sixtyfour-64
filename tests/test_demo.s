; Test of the step 5 screen (tests/demo.s), its windows, desktop and menus,
; under sim65: events are put in
; the queue as the interrupt would, the program handles them as its modal
; loop would, and the screen is read back.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../tests/demo owner desk sound clip main fullscreen under document app seg timer dos file library segments dialog controls cluster input menu window desktop view group program draw rect math dirty events pointer devices keyboard frame video zp io ext o65 decrunch memory kext error ../tests/directory shared deskzp settings ../tests/overlay

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "controls.inc"
        .include "settings.inc"
        .include "commands.inc"

        .export _main
        .import _exit, demo_setup, get_event, pending, call_method
        .import queue_flush, queue_put, queue_peek
        .import redraw, dirty_count, menu_idle
        .import settings_boot, settings_read, look_set
        .import desk_pattern, desk_color, desk_border
        .import name_input, options, colours, cancel_button
        .import full_owner, message_box, redraw_menu_bar, enable_command
        .importzp self, r1

        .segment "BSS"

check:    .res 1
program:  .res 2
snapshot: .res 4
an_event: .res EVENT_SIZE       ; QUEUE's

        .segment "RODATA"

; Settings with the desktop's record too short and one it does not know.
no_settings:
        .byte   "64S", SET_DESKTOP, 2, 1, 2, 99, 2, 1, 2, 0
; And with it one byte longer than it knows, after another.
some_settings:
        .byte   "64S", 99, 2, 10, 99, SET_DESKTOP, 11, 1, 2, 3, 4, 5, 6, 7, $F8, 7, 2, 99, 0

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

; Fails the test unless the cell at (column, row) has colour.
.macro EXPECT_COLOR column, row, color
        inc     check
        lda     COLOR_RAM + (row) * 40 + (column)
        and     #$0F
        cmp     #color
        beq     :+
        jmp     fail
:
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

; Fails the test unless the byte at address is value.
.macro EXPECT_BYTE address, value
        inc     check
        lda     address
        cmp     #value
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
        jsr     queue_flush
        lda     #<no_settings
        ldx     #>no_settings
        jsr     settings_boot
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

        ; 9: C=+3 brings window three, at the back, to the front.
        QUEUE   EV_KEY_DOWN, '3', MOD_CBM, 0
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
        jsr     menu_checks
        jsr     dialog_checks
        jsr     full_checks
        ; Settings: the defaults where the record is too short, then those
        ; of one longer than known.
        EXPECT_BYTE desk_pattern, $88
        EXPECT_BYTE desk_color, DEFAULT_COLOR
        EXPECT_BYTE desk_border, DEFAULT_BORDER
        lda     #<some_settings
        ldx     #>some_settings
        jsr     settings_read
        jsr     look_set
        EXPECT_BYTE CHARSET + 8 * CH_DESKTOP, 1
        EXPECT_BYTE CHARSET + 8 * CH_DESKTOP + 7, $F8
        EXPECT_BYTE CHARSET + 8 * (CH_DESKTOP | REVERSED) + 7, $07
        EXPECT_BYTE desk_color, 7
        EXPECT_BYTE VIC_BORDER, 2

        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; While an application has the whole screen: the bar has the system menu
; alone, with one item, C=+number brings no window forward, and a message
; box is cancelled at once. Afterwards all is as before.
; ------------------------------------------------------------------------
full_checks:
        QUEUE   EV_KEY_DOWN, '1', MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 4, 3, CH_DTOPLEFT
        EXPECT_CELL 4, 0, 'E' | REVERSED
        lda     #CM_QUIT                ; the demo's windows have it off
        jsr     enable_command
        lda     #17
        sta     full_owner
        QUEUE   EV_KEY_DOWN, '2', MOD_CBM, 0
        jsr     redraw_menu_bar
        jsr     run_events
        EXPECT_CELL 4, 3, CH_DTOPLEFT
        EXPECT_CELL 1, 0, CH_SYSTEM | REVERSED
        EXPECT_CELL 4, 0, ' ' | REVERSED
        ; The menu open (see_quit): Quit on its first row, then its bottom.
        lda     #<see_quit
        sta     menu_idle
        lda     #>see_quit
        sta     menu_idle + 1
        QUEUE   EV_KEY_DOWN, KEY_F1, 0, 0
        jsr     run_events
        EXPECT_BYTE snapshot, 'Q' | REVERSED
        EXPECT_BYTE snapshot + 1, CH_BOTTOMLEFT
        lda     #<no_settings
        sta     r1
        lda     #>no_settings
        sta     r1 + 1
        lda     #MB_YES_NO
        jsr     message_box
        cmp     #CM_CANCEL
        jsr     expect_equal
        lda     #0
        sta     full_owner
        jsr     redraw_menu_bar
        QUEUE   EV_KEY_DOWN, '2', MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 4, 3, CH_TOPLEFT
        rts

; Called by the open menu while it waits: keeps two cells of its box, then
; closes it.
see_quit:
        lda     SCREEN + 2 * 40 + 2
        sta     snapshot
        lda     SCREEN + 3 * 40 + 0
        sta     snapshot + 1
        lda     #<no_more
        sta     menu_idle
        lda     #>no_more
        sta     menu_idle + 1
        QUEUE   EV_KEY_DOWN, KEY_STOP, 0, 0
        rts

; ------------------------------------------------------------------------
; Closing, zooming, choosing by number and sizing with the mouse.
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

        ; 18-20: a click on its zoom box (34,7) zooms it; one on the box
        ; again (38,1) puts it back.
        EXPECT_CELL 34, 7, CH_ZOOM
        QUEUE   EV_MOUSE_DOWN, 34, 7, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 34, 7, 0
        jsr     run_events
        EXPECT_CELL 0, 1, CH_DTOPLEFT
        QUEUE   EV_MOUSE_DOWN, 38, 1, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 38, 1, 0
        jsr     run_events
        EXPECT_CELL 14, 7, CH_DTOPLEFT

        ; 21: C=+1 brings window one forward.
        QUEUE   EV_KEY_DOWN, '1', MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 4, 3, CH_DTOPLEFT

        ; 22-24: window two's bottom right corner (35,16) dragged to
        ; (30,14) brings it forward and sizes it; its line grows with it,
        ; here smaller.
        QUEUE   EV_MOUSE_DOWN, 35, 16, BUTTON_LEFT
        QUEUE   EV_MOUSE_MOVE, 30, 14, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 30, 14, 0
        jsr     run_events
        EXPECT_CELL 30, 14, CH_BOTTOMRIGHT
        EXPECT_CELL 29, 14, CH_DHLINE
        EXPECT_CELL 35, 16, CH_DESKTOP
        EXPECT_CELL 29, 9, ' '

        rts

; ------------------------------------------------------------------------
; The menu bar: clicking a menu open and an item in it, the keys, the
; shortcuts, the system menu, and the bar following the active window.
; Window one is at (4,3), its line at (6,5); the bar then shows the
; system menu at 1, Edit at 4 to 7 and Window at 10 to 15.
; ------------------------------------------------------------------------
menu_checks:
        ; 25-26: window two is active: its bar has only Window, at 4.
        EXPECT_CELL 4, 0, 'W' | REVERSED
        ; C=+1: window one, with Edit first.
        QUEUE   EV_KEY_DOWN, '1', MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 4, 0, 'E' | REVERSED

        ; 27-32: a click on Edit opens its box (3,1)-(14,7), which stays
        ; open (read while the menu waits: see_box); Cut is grey, with its
        ; shortcut C=+X. A click on Clear then empties the line.
        QUEUE   EV_MOUSE_DOWN, 5, 0, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 5, 0, 0
        lda     #<see_box
        sta     menu_idle
        lda     #>see_box
        sta     menu_idle + 1
        jsr     run_events
        lda     snapshot
        cmp     #CH_TOPLEFT
        jsr     expect_equal
        lda     snapshot + 1
        cmp     #'C'
        jsr     expect_equal
        lda     snapshot + 2
        cmp     #CH_CBM
        jsr     expect_equal
        lda     snapshot + 3
        and     #$0F
        cmp     #COLOR_GREY
        jsr     expect_equal
        EXPECT_CELL 6, 5, ' ' | REVERSED
        EXPECT_CELL 4, 3, CH_DTOPLEFT

        ; 33-34: the keys: F1, right twice (Window, Zoom chosen), RETURN
        ; zooms; C=+M, its shortcut, puts it back.
        QUEUE   EV_KEY_DOWN, KEY_F1, 0, 0
        QUEUE   EV_KEY_DOWN, KEY_RIGHT, 0, 0
        QUEUE   EV_KEY_DOWN, KEY_RIGHT, 0, 0
        QUEUE   EV_KEY_DOWN, KEY_RETURN, 0, 0
        jsr     run_events
        EXPECT_CELL 0, 1, CH_DTOPLEFT
        QUEUE   EV_KEY_DOWN, 'm', MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 4, 3, CH_DTOPLEFT

        ; 35-36: C=+K clears what was typed; C=+X (disabled) does not
        ; reach the line as an X.
        QUEUE   EV_KEY_DOWN, 'a', 0, 0
        QUEUE   EV_KEY_DOWN, 'k', MOD_CBM, 0
        QUEUE   EV_KEY_DOWN, 'x', MOD_CBM, 0
        jsr     run_events
        EXPECT_CELL 6, 5, ' ' | REVERSED
        EXPECT_CELL 7, 5, ' '

        ; 37-38: the system menu, pressed and dragged to About, opens the
        ; About window at (9,9); RUN/STOP closes a menu opened with F1.
        QUEUE   EV_MOUSE_DOWN, 1, 0, BUTTON_LEFT
        QUEUE   EV_MOUSE_MOVE, 3, 2, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 3, 2, 0
        QUEUE   EV_KEY_DOWN, KEY_F1, 0, 0
        QUEUE   EV_KEY_DOWN, KEY_STOP, 0, 0
        jsr     run_events
        EXPECT_CELL 9, 9, CH_DTOPLEFT
        EXPECT_COLOR 1, 0, COLOR_LIGHTBLUE
        rts

; ------------------------------------------------------------------------
; The test dialog, run with the keys only: typing a name, ← to the check
; boxes, SPACE and a letter there, ← to the radio buttons, down, and
; RETURN for the default button; then RETURN closes the message box
; that follows. A message box with three buttons closes with RUN/STOP.
; ------------------------------------------------------------------------
dialog_checks:
        QUEUE   EV_KEY_DOWN, 'd', MOD_CBM, 0
        QUEUE   EV_KEY_DOWN, 'B', MOD_SHIFT, 0
        QUEUE   EV_KEY_DOWN, 'o', 0, 0
        QUEUE   EV_KEY_DOWN, 'x', 0, 0
        QUEUE   EV_KEY_DOWN, KEY_DELETE, 0, 0
        QUEUE   EV_KEY_DOWN, 'b', 0, 0
        QUEUE   EV_KEY_DOWN, KEY_ARROW, 0, 0
        QUEUE   EV_KEY_DOWN, ' ', 0, 0
        QUEUE   EV_KEY_DOWN, 'w', 0, 0
        QUEUE   EV_KEY_DOWN, KEY_ARROW, 0, 0
        QUEUE   EV_KEY_DOWN, KEY_DOWN, 0, 0
        QUEUE   EV_KEY_DOWN, KEY_RETURN, 0, 0
        QUEUE   EV_KEY_DOWN, KEY_RETURN, 0, 0
        jsr     run_events

        ; 39-43: the name is "Bob", Shadows and Wrap are checked, Green
        ; is chosen.
        lda     name_input + IL_LEN
        cmp     #3
        jsr     expect_equal
        lda     name_input + IL_DATA
        cmp     #'B'
        jsr     expect_equal
        lda     name_input + IL_DATA + 2
        cmp     #'b'
        jsr     expect_equal
        lda     options + CL_VALUE
        cmp     #%101
        jsr     expect_equal
        lda     colours + CL_VALUE
        cmp     #1
        jsr     expect_equal

        ; 44-45: the dialog opens with the focus where it was left; C=+N
        ; (the label's letter) goes to the name, SHIFT+<- from there back
        ; to Cancel, and SPACE presses it; the name stays.
        QUEUE   EV_KEY_DOWN, 'd', MOD_CBM, 0
        QUEUE   EV_KEY_DOWN, 'n', MOD_CBM, 0
        QUEUE   EV_KEY_DOWN, KEY_ARROW, MOD_SHIFT, 0
        QUEUE   EV_KEY_DOWN, ' ', 0, 0
        QUEUE   EV_KEY_DOWN, KEY_RETURN, 0, 0
        jsr     run_events
        lda     name_input + IL_LEN
        cmp     #3
        jsr     expect_equal
        EXPECT_CELL 3, 4, CH_DESKTOP

        ; 46: the message box with Yes, No and Cancel closes with
        ; RUN/STOP, and the desktop is drawn again where it was.
        QUEUE   EV_KEY_DOWN, 'b', MOD_CBM, 0
        QUEUE   EV_KEY_DOWN, KEY_STOP, 0, 0
        jsr     run_events
        EXPECT_CELL 3, 4, CH_DESKTOP

        ; 48-51: the mouse on Cancel (screen 21 to 30, row 16): pressed
        ; and dragged off, it does nothing; pressed and let go on it (or
        ; where it sank to), it cancels. It is back in its place, with
        ; its shadow, afterwards.
        QUEUE   EV_KEY_DOWN, 'd', MOD_CBM, 0
        QUEUE   EV_MOUSE_DOWN, 22, 16, BUTTON_LEFT
        QUEUE   EV_MOUSE_MOVE, 30, 20, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 30, 20, 0
        QUEUE   EV_MOUSE_DOWN, 22, 16, BUTTON_LEFT
        QUEUE   EV_MOUSE_MOVE, 23, 17, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 23, 17, 0
        QUEUE   EV_KEY_DOWN, KEY_RETURN, 0, 0
        jsr     run_events
        lda     cancel_button + V_X
        cmp     #18
        jsr     expect_equal
        lda     cancel_button + V_Y
        cmp     #12
        jsr     expect_equal
        lda     cancel_button + BT_DOWN
        cmp     #0
        jsr     expect_equal
        lda     cancel_button + V_STATE
        and     #SF_SHADOW
        cmp     #SF_SHADOW
        jsr     expect_equal
        rts

; ------------------------------------------------------------------------
; Called by the open menu while it waits (menu_idle): keeps cells of its
; box in snapshot, then queues a click on Clear and is not called again.
; ------------------------------------------------------------------------
see_box:
        lda     SCREEN + 1 * 40 + 3
        sta     snapshot
        lda     SCREEN + 2 * 40 + 5
        sta     snapshot + 1
        lda     SCREEN + 2 * 40 + 11
        sta     snapshot + 2
        lda     COLOR_RAM + 2 * 40 + 5
        sta     snapshot + 3
        lda     #<no_more
        sta     menu_idle
        lda     #>no_more
        sta     menu_idle + 1
        QUEUE   EV_MOUSE_DOWN, 6, 6, BUTTON_LEFT
        QUEUE   EV_MOUSE_UP, 6, 6, 0
no_more:
        rts

; ------------------------------------------------------------------------
; Fails the test unless Z is set.
; ------------------------------------------------------------------------
expect_equal:
        php
        inc     check
        plp
        beq     :+
        jmp     fail
:       rts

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
