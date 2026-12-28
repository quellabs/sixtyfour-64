; Unit test of the timer events (src/desk/timer.s) under sim65: when one
; is due, to which view, each application in turn, frames missed, and
; none for an application in a dialog or still handling one, nor for the
; others while one has the whole screen.
;
; The desktop and the messages are stand-ins: an address's owner is its
; high byte less $40; message counts, and keeps what it was given.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: timer ../tests/overlay

        .include "view.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "app.inc"

        .export _main
        .export mem_owner_of, desk_first, active_owner, with_view, message
        .export bits
        .export msg_info, full_owner
        .exportzp r0, ticks
        .import _exit
        .import timer_set, timer_deliver, timer_forget, timers_free

FIRST           = OWNER_FIRST_APP + $40         ; slot 0's memory's page

        .segment "ZEROPAGE"

r0:         .res 2
ticks:      .res 2

        .segment "DATA"

bits:       .byte 1, 2, 4, 8, 16, 32, 64, 128   ; program.s's
desktop:    .res GROUP_SIZE
front:      .res VIEW_SIZE
active:     .byte 0             ; the active window's owner
full_owner: .byte 0             ; the full-screen application

        .segment "BSS"

check:      .res 1
view:       .res 2              ; the last event's view,
type:       .res 1              ; type,
command:    .res 1              ; and command
msg_info:   .res 2
info:       .res 2              ; and info
count:      .res 1              ; how many were sent
nested:     .res 1              ; not 0: message lets the loop run on

        .segment "CODE"

.macro EXPECT address, value
        inc     check
        lda     address
        cmp     #<(value)
        beq     :+
        jmp     fail
:
.endmacro

.macro SET address, frames
        lda     #<(address)
        ldx     #>(address)
        ldy     #frames
        jsr     timer_set
.endmacro

.macro TICKS value
        lda     #<(value)
        sta     ticks
        lda     #>(value)
        sta     ticks + 1
.endmacro

; Runs the loop's piece so many times; count has the events sent.
.macro ROUNDS times
        lda     #0
        sta     count
        .repeat times
        jsr     timer_deliver
        .endrepeat
.endmacro

_main:
        TICKS   0
        lda     #0
        sta     check
        sta     nested
        lda     #<front                 ; a window in front, no dialog
        sta     desktop + G_FIRST
        lda     #>front
        sta     desktop + G_FIRST + 1

        ; 1-2: no timer: nothing. 3-4: only an application's view.
        ROUNDS  2
        EXPECT  count, 0
        SET     $1234, 5
        jsr     carry
        EXPECT  type, 1
        SET     (FIRST + APPS_MAX) * 256, 5
        jsr     carry
        EXPECT  type, 1
        SET     FIRST * 256 + $34, 5
        jsr     carry
        EXPECT  type, 0

        ; 5-11: not before its time; then once, to its view, with the
        ; frames.
        TICKS   4
        ROUNDS  2
        EXPECT  count, 0
        TICKS   5
        ROUNDS  2
        EXPECT  count, 1
        EXPECT  view, $34
        EXPECT  view + 1, FIRST
        EXPECT  type, EV_BROADCAST
        EXPECT  command, CM_TIMER
        EXPECT  info, 5

        ; 12-15: 514 frames missed (2 in the low byte: before its time by
        ; that alone): one event that says so, the next five frames on.
        TICKS   519
        ROUNDS  3
        EXPECT  count, 1
        EXPECT  info, 514
        EXPECT  info + 1, >514
        TICKS   523
        ROUNDS  2
        EXPECT  count, 0

        ; 16-18: ticks going round to 0.
        TICKS   $FFFE
        ROUNDS  1
        TICKS   3
        ROUNDS  2
        EXPECT  count, 1
        EXPECT  info, 5
        EXPECT  info + 1, 0

        ; 19-21: a second application's, each frame: both get theirs, one a
        ; round.
        SET     (FIRST + 5) * 256 + $78, 1
        TICKS   8
        ROUNDS  1
        EXPECT  count, 1
        ROUNDS  1
        EXPECT  count, 1
        ROUNDS  2
        EXPECT  count, 0

        ; 22-25: a dialog of the first's: only the second gets events; the
        ; first again once it is closed.
        lda     #SF_MODAL
        sta     front + V_STATE
        lda     #OWNER_FIRST_APP
        sta     active
        TICKS   20
        ROUNDS  3
        EXPECT  count, 1
        EXPECT  view, $78
        lda     #0
        sta     front + V_STATE
        ROUNDS  3
        EXPECT  count, 1
        EXPECT  view, $34

        ; 26: no window at all on the desktop.
        lda     #0
        sta     desktop + G_FIRST + 1
        TICKS   21
        ROUNDS  2
        EXPECT  count, 1
        lda     #>front
        sta     desktop + G_FIRST + 1

        ; 27-28: while the second handles one, no other for it, though it
        ; is due; after that, again.
        inc     nested
        TICKS   22
        ROUNDS  1
        EXPECT  count, 1
        dec     nested
        TICKS   23
        ROUNDS  1
        EXPECT  count, 1

        ; 29: the stack started again while one was handled.
        lda     #2
        sta     nested
        TICKS   24
        tsx
        stx     type
        jsr     timer_deliver           ; message comes back to restarted
restarted:
        jsr     timers_free
        lda     #0
        sta     nested
        TICKS   25
        ROUNDS  2
        EXPECT  count, 2

        ; 30-33: while the second has the whole screen, only it gets them.
        lda     #OWNER_FIRST_APP + 5
        sta     full_owner
        TICKS   50
        ROUNDS  4
        EXPECT  count, 1
        EXPECT  view, $78
        lda     #0
        sta     full_owner
        ROUNDS  2
        EXPECT  count, 1
        EXPECT  view, $34

        ; 34: stopped, and the other forgotten: nothing more.
        SET     FIRST * 256 + $34, 0
        ldx     #5
        jsr     timer_forget
        TICKS   100
        ROUNDS  3
        EXPECT  count, 0

        lda     #0
        tax
        jmp     _exit

fail:
        lda     check
        ldx     #0
        jmp     _exit

; Keeps C in type.
carry:
        lda     #0
        rol
        sta     type
        rts

; ------------------------------------------------------------------------
; The stand-ins.
; ------------------------------------------------------------------------
mem_owner_of:
        cpx     #$40
        bcc     @none
        txa
        sbc     #$40
        ldx     #$FF
        clc
        rts
@none:
        sec
        rts

active_owner:
        ldx     #$FF
        lda     active
        rts

desk_first:                             ; menu.s's: r0 the frontmost view
        lda     desktop + G_FIRST
        sta     r0
        lda     desktop + G_FIRST + 1
        sta     r0 + 1
        rts

with_view:
        sta     view
        stx     view + 1
        rts

message:
        inc     count
        ldy     nested
        beq     @keep
        dey
        beq     @again
        ldx     type                    ; as RUN/STOP+RESTORE does
        txs
        jmp     restarted
@again:
        inc     ticks                   ; due again, were it not busy
        jsr     timer_deliver
        jsr     timer_deliver
        rts
@keep:
        sta     type
        stx     command
        lda     msg_info
        sta     info
        lda     msg_info + 1
        sta     info + 1
        rts
