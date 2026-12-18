; The event queue (docs/plan.md, "Step 3", started in step 1): the
; interrupt puts events in, the main loop takes them out.
;
; A ring of 64 events of 4 bytes, one of them always empty to tell full
; from empty, so it holds 63: some 30 keys, each going down and up, while
; the main loop draws. Only the interrupt moves the head and only
; the main loop moves the tail, and each is one byte written at once, so
; neither side needs to turn interrupts off.

        .include "event.inc"

        .export queue_init, queue_put, queue_get, queue_peek, irq_event
        .importzp event

QUEUE_BYTES = 64 * EVENT_SIZE  ; at most 256: head and tail are bytes
QUEUE_MASK  = QUEUE_BYTES - 1

        .segment "HIBSS"

queue:     .res QUEUE_BYTES

        .segment "BSS"

head:      .res 1               ; where the next event goes
tail:      .res 1               ; where the next event comes from
irq_event: .res EVENT_SIZE      ; the event the interrupt is building

        .segment "CODE"

; ------------------------------------------------------------------------
; Empties the queue.
; ------------------------------------------------------------------------
queue_init:
        lda     #0
        sta     head
        sta     tail
        rts

; ------------------------------------------------------------------------
; Adds irq_event at the head. When the queue is full the event is lost.
;
; @return C  clear when added, set when the queue was full
; ------------------------------------------------------------------------
queue_put:
        ; The head after this event; if it meets the tail, the queue is full.
        lda     head
        clc
        adc     #EVENT_SIZE
        and     #QUEUE_MASK
        cmp     tail
        beq     @full
        pha

        ldx     head
        ldy     #0
@copy:
        lda     irq_event,y
        sta     queue,x
        inx
        iny
        cpy     #EVENT_SIZE
        bne     @copy

        ; Only now move the head, so the main loop never sees half an event.
        pla
        sta     head
        clc
        rts

@full:
        sec
        rts

; ------------------------------------------------------------------------
; Takes the event at the tail into event (zero page).
;
; @return C  clear when there was one, set when the queue was empty
; ------------------------------------------------------------------------
queue_get:
        ldx     tail
        cpx     head
        beq     @empty

        ldy     #0
@copy:
        lda     queue,x
        sta     event,y
        inx
        iny
        cpy     #EVENT_SIZE
        bne     @copy

        txa
        and     #QUEUE_MASK
        sta     tail
        clc
        rts

@empty:
        sec
        rts

; ------------------------------------------------------------------------
; Tells the type of the next event without taking it out.
;
; @return A  its type
; @return C  set when the queue is empty
; ------------------------------------------------------------------------
queue_peek:
        ldx     tail
        cpx     head
        beq     @empty
        lda     queue + EVENT_TYPE,x
        clc
        rts
@empty:
        sec
        rts
