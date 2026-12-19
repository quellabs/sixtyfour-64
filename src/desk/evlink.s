; The desktop's link to the EVENTS library (sdk/events.inc, docs/plan.md,
; "Events, a library"): the desktop names EVENTS in its tag, so the
; kernel reads it with DESKTOP; events_link points the desktop's JMPs
; (evstubs.s) at its entries and starts it.

        .include "events.inc"

        .export events_link
        .import lib_find, queue_get, queue_put
        .importzp r2, r3

        .segment "DATA"

ev_start:   jmp     $0000       ; EV_START

        .segment "RODATA"

events_name: .byte "EVENTS", 0

        .segment "CODE"

; ------------------------------------------------------------------------
; Points the JMPs at EVENTS' entries and starts it: its hook in the
; kernel's frame, an empty queue. The kernel read it for the tag, so it
; is there.
; ------------------------------------------------------------------------
events_link:
        lda     #<events_name
        ldx     #>events_name
        jsr     lib_find
        sta     r2
        stx     r2 + 1

        ; Each JMP at its entry.
        lda     #<queue_get
        ldy     #>queue_get
        ldx     #EV_GET
        jsr     point
        lda     #<queue_put
        ldy     #>queue_put
        ldx     #EV_PUT
        jsr     point
        lda     #<ev_start
        ldy     #>ev_start
        ldx     #EV_START
        jsr     point
        jmp     ev_start

; ------------------------------------------------------------------------
; Points a JMP at an entry: r2 plus 3 times its number. Changes r3.
;
; @param A  the JMP, low byte (Y high byte)
; @param X  the entry's number
; ------------------------------------------------------------------------
point:
        sta     r3
        sty     r3 + 1
        lda     #0
@times:
        dex
        bmi     @add
        clc
        adc     #3
        bcc     @times
@add:
        clc
        adc     r2
        ldy     #1
        sta     (r3),y
        lda     r2 + 1
        adc     #0
        iny
        sta     (r3),y
        rts
