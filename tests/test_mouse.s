; Unit test of the pointer's arithmetic (src/kernel/pointer.s) and the 1351's
; (ext/1351.s), run under sim65:
; decoding paddle readings into movements, and keeping the pointer on the
; screen; a double click within half a second, on PAL and NTSC; and the
; events the pointer sends (pointer_frame) into the kernel's queue: a
; move only into an empty one, given the pointer's cell of the moment it
; is taken (take_event) unless an event came behind it.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: pointer devices keyboard frame video zp events memory kext ../ext/1351

        .export _main
        .import decode, add_x, subtract_y, mouse_x, mouse_y
        .import double_click, double
        .import pointer_frame, take_event, input_move
        .import buttons                 ; the kernel's: those held
        .import queue_get, queue_peek, queue_put, queue_flush
        .importzp ticks, event

        .include "tag.inc"
        .include "event.inc"

AUTO_DELAY      = 20            ; pointer.s's: frames before a held button
AUTO_RATE       = 3             ; repeats, and between repeats

        .segment "BSS"

check:    .res 1                ; the number of the check running
got_a:    .res 1
got_x:    .res 1
got_y:    .res 1
got_none: .res 1                ; 1 when decode said there was no movement
want:     .res 3                ; took's: the type, byte 1 and byte 3

        .segment "RODATA"

; An event that is not the pointer's, to wait in the queue.
a_key:  .byte   EV_KEY_DOWN, 'A', 0, 10

; double_click: the frame rate, the frames since the last press, double.
double_cases:
        .byte   50, 100, 0
        .byte   50, 24,  $80            ; just in time
        .byte   50, 1,   0              ; a third is a first again
        .byte   50, 25,  0              ; just late
        .byte   60, 29,  $80
        .byte   60, 0,   0
        .byte   60, 30,  0
        .byte   60, 128, 0
        .byte   60, 200, 0
        .byte   60, 5,   $80
double_end:

; decode: new reading, old reading, movement (A), its high byte (X),
; 1 when there is none. The readings carry the position in bits 1-6.
decode_cases:
        .byte   $44, $40,  2,   $00, 0  ; +2 steps
        .byte   $3C, $40,  $FE, $FF, 0  ; -2 steps
        .byte   $41, $40,  0,   $00, 1  ; +1 in the noise bit only
        .byte   $3F, $40,  0,   $00, 1  ; -1: jitter
        .byte   $02, $7E,  2,   $00, 0  ; +2 across the wrap at 128
        .byte   $7E, $02,  $FE, $FF, 0  ; -2 across the wrap
        .byte   $C4, $40,  2,   $00, 0  ; bit 7 is not part of the reading
        .byte   $52, $40,  9,   $00, 0  ; +9 stays: doubling starts at 10
        .byte   $54, $40,  20,  $00, 0  ; +10 doubled to 20
        .byte   $2C, $40,  $EC, $FF, 0  ; -10 doubled to -20
decode_end:

        .segment "CODE"

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        jsr     decode_checks
        bcs     fail
        jsr     x_edge_checks
        bcs     fail
        jsr     y_edge_checks
        bcs     fail
        jsr     double_checks
        bcs     fail
        jsr     move_checks
        bcs     fail
        jsr     press_checks
        bcs     fail
        jsr     auto_checks
        bcs     fail
        jsr     take_checks
        bcs     fail
        lda     #0
        tax
        rts
fail:
        lda     check
        ldx     #0
        rts

; ------------------------------------------------------------------------
; Runs decode on each case of decode_cases.
;
; @return C  set at the first case that fails (its number in check)
; ------------------------------------------------------------------------
decode_checks:
        ldx     #0
@case:
        inc     check
        txa
        pha
        lda     decode_cases + 1,x
        tay
        lda     decode_cases,x
        jsr     decode
        jsr     keep_result
        pla
        tax

        lda     got_none
        cmp     decode_cases + 4,x
        bne     @fail
        lda     got_none
        bne     @next                   ; no movement: A and X do not matter
        lda     got_a
        cmp     decode_cases + 2,x
        bne     @fail
        lda     got_x
        cmp     decode_cases + 3,x
        bne     @fail
        lda     got_y
        cmp     decode_cases,x          ; Y is the new reading
        bne     @fail
@next:
        txa
        clc
        adc     #5
        tax
        cpx     #decode_end - decode_cases
        bne     @case
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; Presses in one cell, so many frames apart: each a double click or not.
;
; @return C  set at the first that fails (its number in check)
; ------------------------------------------------------------------------
double_checks:
        ldx     #0
@case:
        inc     check
        lda     double_cases,x
        sta     FRAME_RATE
        lda     ticks
        clc
        adc     double_cases + 1,x
        sta     ticks
        lda     #0
        sta     double
        jsr     double_click            ; changes only A
        lda     double
        cmp     double_cases + 2,x
        bne     @fail
        inx
        inx
        inx
        cpx     #double_end - double_cases
        bne     @case
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; Keeps what decode returned: A, X, Y and whether Z was set.
; ------------------------------------------------------------------------
keep_result:
        php
        sta     got_a
        stx     got_x
        sty     got_y
        pla
        and     #%00000010              ; Z
        lsr     a
        sta     got_none
        rts

; ------------------------------------------------------------------------
; Moves the pointer past the left and right edges: it must stop there.
;
; @return C  set at the first check that fails (its number in check)
; ------------------------------------------------------------------------
x_edge_checks:
        ; Right: 310 + 20 stops at 319.
        inc     check
        lda     #<310
        sta     mouse_x
        lda     #>310
        sta     mouse_x+1
        lda     #20
        ldx     #0
        jsr     add_x
        lda     mouse_x
        cmp     #<319
        bne     @fail
        lda     mouse_x+1
        cmp     #>319
        bne     @fail

        ; Left: 5 - 10 stops at 0.
        inc     check
        lda     #5
        sta     mouse_x
        lda     #0
        sta     mouse_x+1
        lda     #<-10
        ldx     #$FF
        jsr     add_x
        lda     mouse_x
        ora     mouse_x+1
        bne     @fail

        ; Inside: 100 + 3 is 103.
        inc     check
        lda     #100
        sta     mouse_x
        lda     #0
        sta     mouse_x+1
        lda     #3
        ldx     #0
        jsr     add_x
        lda     mouse_x
        cmp     #103
        bne     @fail
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; A move goes only into an empty queue; once that is empty again, the
; cell of then is told. The pointer starts in cell 20, 12.
;
; @return C  set at the first check that fails (its number in check)
; ------------------------------------------------------------------------
move_checks:
        lda     #160
        sta     mouse_x
        lda     #100
        sta     mouse_y
        lda     #0
        sta     mouse_x+1
        sta     buttons
        sta     double
        jsr     queue_flush
        jsr     half_round              ; tells that cell, if it has to
        jsr     queue_flush

        ; Into the next cell, the queue empty: a move.
        inc     check
        jsr     move_right
        jsr     half_round
        jsr     queue_peek
        bcs     @fail
        cmp     #EV_MOUSE_MOVE
        bne     @fail

        ; Not taken: two cells more, in either round, add none.
        inc     check
        jsr     move_right
        jsr     half_round
        jsr     move_right
        jsr     frame_round
        lda     #EV_MOUSE_MOVE
        ldx     #21
        ldy     #0
        jsr     took
        bcs     @fail
        jsr     queue_peek
        bcc     @fail

        ; Taken: the next round tells the cell of now, 23, though the
        ; pointer stays.
        inc     check
        jsr     half_round
        lda     #EV_MOUSE_MOVE
        ldx     #23
        ldy     #0
        jsr     took
        bcs     @fail
        lda     event + EVENT_ROW
        cmp     #12
        bne     @fail

        ; Told: no more of it.
        inc     check
        jsr     half_round
        jsr     frame_round
        jsr     queue_peek
        bcc     @fail
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; A button pressed is sent whatever waits, after a move with its cell
; when that was not told.
;
; @return C  set at the first check that fails (its number in check)
; ------------------------------------------------------------------------
press_checks:
        ; A key waits; the pointer goes to cell 24: no move yet.
        inc     check
        jsr     put_key
        jsr     move_right
        jsr     half_round
        lda     #BUTTON_LEFT
        sta     buttons
        jsr     frame_round
        lda     #EV_KEY_DOWN
        ldx     #'A'
        ldy     #10
        jsr     took
        bcs     @fail

        ; The move first, the button not yet in it; then the press.
        inc     check
        lda     #EV_MOUSE_MOVE
        ldx     #24
        ldy     #0
        jsr     took
        bcs     @fail
        inc     check
        lda     #EV_MOUSE_DOWN
        ldx     #24
        ldy     #BUTTON_LEFT
        jsr     took
        bcs     @fail
        jsr     queue_peek
        bcc     @fail
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; The held button's repeat: after AUTO_DELAY frames, then every
; AUTO_RATE, whatever waits; it tells the pointer's cell itself. Letting
; go is sent whatever waits. The button is held.
;
; @return C  set at the first check that fails (its number in check)
; ------------------------------------------------------------------------
auto_checks:
        ; None before the delay is over.
        inc     check
        ldx     #AUTO_DELAY - 1
        jsr     frames
        jsr     queue_peek
        bcc     @fail

        ; The first.
        inc     check
        jsr     frame_round
        jsr     queue_peek
        bcs     @fail
        cmp     #EV_MOUSE_AUTO
        bne     @fail

        ; Not taken: the next comes all the same. The pointer went a
        ; cell on: no move tells that while events wait, the repeat does.
        inc     check
        jsr     move_right
        ldx     #AUTO_RATE
        jsr     frames
        lda     #EV_MOUSE_AUTO
        ldx     #24
        ldy     #BUTTON_LEFT
        jsr     took
        bcs     @fail
        lda     #EV_MOUSE_AUTO
        ldx     #25
        ldy     #BUTTON_LEFT
        jsr     took
        bcs     @fail
        jsr     queue_peek
        bcc     @fail

        ; Told by the repeat: no move after it.
        inc     check
        jsr     half_round
        jsr     queue_peek
        bcc     @fail

        ; Let go while a key waits: sent at once, behind it.
        inc     check
        jsr     put_key
        lda     #0
        sta     buttons
        jsr     frame_round
        lda     #EV_KEY_DOWN
        ldx     #'A'
        ldy     #10
        jsr     took
        bcs     @fail
        lda     #EV_MOUSE_UP
        ldx     #25
        ldy     #0
        jsr     took
        bcs     @fail
        jsr     queue_peek
        bcc     @fail
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; take_event gives a move the pointer's cell of now when nothing came
; behind it, and leaves it as it was when something did. The pointer is
; in cell 25, no button held, the queue empty.
;
; @return C  set at the first check that fails (its number in check)
; ------------------------------------------------------------------------
take_checks:
        ; A move to cell 26 waits; the pointer goes on to 28.
        inc     check
        jsr     move_right
        jsr     half_round
        jsr     move_right
        jsr     half_round
        jsr     move_right
        jsr     half_round
        jsr     take_event
        bcs     @fail
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_MOVE
        bne     @fail
        lda     event + EVENT_COLUMN
        cmp     #28
        bne     @fail
        lda     event + EVENT_ROW
        cmp     #12
        bne     @fail

        ; That cell is told now: no move follows.
        inc     check
        jsr     half_round
        jsr     take_event
        bcc     @fail

        ; A move to cell 29 waits, a key behind it; the pointer goes on
        ; to 30. The move stays as it was, the key is the key.
        inc     check
        jsr     move_right
        jsr     half_round
        jsr     put_key
        jsr     move_right
        jsr     half_round
        jsr     take_event
        bcs     @fail
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_MOVE
        bne     @fail
        lda     event + EVENT_COLUMN
        cmp     #29
        bne     @fail
        jsr     take_event
        bcs     @fail
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @fail

        ; All taken: the cell of now in a move of its own.
        inc     check
        jsr     take_event
        bcc     @fail
        jsr     half_round
        jsr     take_event
        bcs     @fail
        lda     event + EVENT_COLUMN
        cmp     #30
        bne     @fail
        jsr     take_event
        bcc     @fail
        clc
        rts
@fail:
        sec
        rts

; ------------------------------------------------------------------------
; The pointer's hook in the half-way round, or in the frame's.
; ------------------------------------------------------------------------
half_round:
        lda     #1
        .byte   $2C                     ; BIT abs: skips the LDA below
frame_round:
        lda     #0
        jmp     pointer_frame

; ------------------------------------------------------------------------
; The frame's round a number of times.
;
; @param X  how many
; ------------------------------------------------------------------------
frames:
        txa
        pha
        jsr     frame_round
        pla
        tax
        dex
        bne     frames
        rts

; ------------------------------------------------------------------------
; Has a device report 8 pixels to the right: a cell.
; ------------------------------------------------------------------------
move_right:
        lda     #8
        ldy     #0
        jmp     input_move

; ------------------------------------------------------------------------
; Puts a key event in the queue.
; ------------------------------------------------------------------------
put_key:
        lda     #<a_key
        ldx     #>a_key
        jmp     queue_put

; ------------------------------------------------------------------------
; Takes the next event and compares it.
;
; @param A  its type
; @param X  its byte 1: a mouse event's column
; @param Y  its byte 3: a mouse event's buttons, BUTTON_DOUBLE aside
; @return C  set when it is another, or there is none
; ------------------------------------------------------------------------
took:
        sta     want
        stx     want + 1
        sty     want + 2
        jsr     queue_get
        bcs     @other
        lda     event + EVENT_TYPE
        cmp     want
        bne     @other
        lda     event + EVENT_COLUMN
        cmp     want + 1
        bne     @other
        lda     event + EVENT_BUTTONS
        and     #<~BUTTON_DOUBLE
        cmp     want + 2
        bne     @other
        clc
        rts
@other:
        sec
        rts

; ------------------------------------------------------------------------
; Moves the pointer past the top and bottom edges: it must stop there.
;
; @return C  set at the first check that fails (its number in check)
; ------------------------------------------------------------------------
y_edge_checks:
        ; Up (a positive movement): 5 - 10 stops at 0.
        inc     check
        lda     #5
        sta     mouse_y
        lda     #10
        ldx     #0
        jsr     subtract_y
        lda     mouse_y
        bne     @fail

        ; Down: 195 + 10 stops at 199.
        inc     check
        lda     #195
        sta     mouse_y
        lda     #<-10
        ldx     #$FF
        jsr     subtract_y
        lda     mouse_y
        cmp     #199
        bne     @fail

        ; Down by more than is left below 256: 190 + 70 must not wrap
        ; round to the top.
        inc     check
        lda     #190
        sta     mouse_y
        lda     #<-70
        ldx     #$FF
        jsr     subtract_y
        lda     mouse_y
        cmp     #199
        bne     @fail

        ; Inside: 100 - 3 is 97.
        inc     check
        lda     #100
        sta     mouse_y
        lda     #3
        ldx     #0
        jsr     subtract_y
        lda     mouse_y
        cmp     #97
        bne     @fail

        clc
        rts
@fail:
        sec
        rts
