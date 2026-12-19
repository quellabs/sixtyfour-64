; Unit test of the key events the EVENTS library (libraries/events.s)
; makes of the keyboard's state, run under sim65: a key going down and
; up, a modifier on its own, SHIFT, and a held key's repeat. The state is
; a matrix of the test's own (matrix_from); key_char is the kernel's,
; reached through its jump table entry, which the test writes at $0400.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../libraries/events keyboard zp

        .include "event.inc"

        .export _main
        .import _exit
        .import queue_init, queue_get, key_frame, matrix_from
        .import key_char
        .importzp event

KEY_A           = 1 * 8 + 2     ; row 1, column 2 (keyboard.s's table)
KEY_LSHIFT      = 1 * 8 + 7

; The address of key_char's entry in the kernel's jump table.
_n      .set 0
.macro J name
    .if .xmatch(name, key_char)
        KEY_CHAR_AT = $0400 + 3 * _n
    .endif
    _n  .set _n + 1
.endmacro
        .include "kernel.inc"

        .segment "BSS"

check:  .res 1                  ; the number of the check running
matrix: .res 9                  ; 8 rows, then the MOD_ bits
frames: .res 1

        .segment "CODE"

; Fails unless A is the value.
.macro EXPECT_A value
        inc     check
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        lda     #$4C                    ; JMP key_char
        sta     KEY_CHAR_AT
        lda     #<key_char
        sta     KEY_CHAR_AT + 1
        lda     #>key_char
        sta     KEY_CHAR_AT + 2
        jsr     queue_init
        lda     #<matrix
        ldx     #>matrix
        jsr     matrix_from

        ; 1-4: A goes down: EV_KEY_DOWN, 'a', its key, no modifiers.
        lda     #%00000100
        sta     matrix + 1
        jsr     key_frame
        jsr     next_event
        EXPECT_A EV_KEY_DOWN
        lda     event + EVENT_CODE
        EXPECT_A 'a'
        lda     event + EVENT_KEY
        EXPECT_A KEY_A
        lda     event + EVENT_MODS
        EXPECT_A 0

        ; 5-6: A goes up: EV_KEY_UP, and nothing more.
        lda     #0
        sta     matrix + 1
        jsr     key_frame
        jsr     next_event
        EXPECT_A EV_KEY_UP
        inc     check
        jsr     queue_get
        bcc     fail

        ; 7: SHIFT on its own sends nothing.
        lda     #%10000000
        sta     matrix + 1
        lda     #MOD_SHIFT
        sta     matrix + 8
        jsr     key_frame
        inc     check
        jsr     queue_get
        bcc     fail

        ; 8-9: A with SHIFT held: 'A', with MOD_SHIFT.
        lda     #%10000100
        sta     matrix + 1
        jsr     key_frame
        jsr     next_event
        lda     event + EVENT_CODE
        EXPECT_A 'A'
        lda     event + EVENT_MODS
        EXPECT_A MOD_SHIFT

        ; 10-11: held, it repeats in the 24th frame from the press (the
        ; press's own frame counted): none in the 22 after it, then one.
        lda     #22
        jsr     run_frames
        inc     check
        jsr     queue_get
        bcc     fail
        lda     #1
        jsr     run_frames
        jsr     next_event
        EXPECT_A EV_KEY_DOWN

        ; 12: then every 3 frames.
        lda     #3
        jsr     run_frames
        jsr     next_event
        EXPECT_A EV_KEY_DOWN

        lda     #0
        tax
        rts

; Ends the program with the failed check's number.
fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Takes the next event, failing when there is none.
;
; @return A  its type
; ------------------------------------------------------------------------
next_event:
        jsr     queue_get
        bcs     @none
        lda     event + EVENT_TYPE
        rts
@none:
        inc     check
        jmp     fail

; ------------------------------------------------------------------------
; Calls the frame hook a number of times, the state unchanged.
;
; @param A  how many
; ------------------------------------------------------------------------
run_frames:
        sta     frames
@frame:
        jsr     key_frame
        dec     frames
        bne     @frame
        rts
