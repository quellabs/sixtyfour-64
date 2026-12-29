; Unit test of the event queue (src/kernel/events.s), run under
; sim65.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: events keyboard devices zp

        .include "event.inc"

        .export _main
        .import _exit
        .import queue_flush, queue_put, queue_get
        .importzp event

        .segment "BSS"

check:  .res 1                  ; the number of the check running
an_event: .res EVENT_SIZE       ; put_event's

        .segment "CODE"

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        jsr     queue_flush

        ; 1: an empty queue gives nothing.
        inc     check
        jsr     queue_get
        bcc     fail

        ; 2-4: two events come out in the order they went in, then none.
        lda     #$11
        jsr     put_event
        bcs     fail_2
        lda     #$22
        jsr     put_event
        inc     check
        inc     check
        jsr     queue_get
        bcs     fail
        lda     event + EVENT_TYPE
        cmp     #$11
        bne     fail
        lda     event + EVENT_KEY
        cmp     #$11 + 3
        bne     fail
        inc     check
        jsr     queue_get
        bcs     fail
        lda     event + EVENT_TYPE
        cmp     #$22
        bne     fail
        jsr     queue_get
        bcc     fail

        ; 5: it holds 63, and the 64th is refused.
        inc     check
        ldx     #63
@fill:
        txa
        pha
        jsr     put_event
        pla
        tax
        bcs     fail
        dex
        bne     @fill
        lda     #$99
        jsr     put_event
        bcc     fail

        ; 6: after taking one out, there is room for one again.
        inc     check
        jsr     queue_get
        bcs     fail
        lda     #$77
        jsr     put_event
        bcs     fail

        ; 7: emptied, it gives nothing.
        inc     check
        jsr     queue_flush
        jsr     queue_get
        bcc     fail

        lda     #0
        tax
        rts

fail_2:
        lda     #2
        sta     check
; Ends the program with the failed check's number, from however deep.
fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Puts an event whose bytes are A, A+1, A+2 and A+3.
;
; @param A  the first byte
; @return C  as queue_put
; ------------------------------------------------------------------------
put_event:
        ldx     #0
@byte:
        sta     an_event,x
        clc
        adc     #1
        inx
        cpx     #EVENT_SIZE
        bne     @byte
        lda     #<an_event
        ldx     #>an_event
        jmp     queue_put
