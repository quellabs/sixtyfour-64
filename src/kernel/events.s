; The events: their queue, and key events made of the keyboard's state
; (keyboard.s). The kernel's work in each frame's round (irq.s) puts them
; in; the main program takes them out (queue_get), or reads the state
; itself (key_down, input_read) and leaves them: a full queue loses the
; new event.
;
; The queue is a ring of 64 events of 4 bytes, one always empty to tell
; full from empty, so it holds 63. Its head moves only with interrupts
; off, so events may be put from the interrupt (the desktop's pointer
; hook) and the main loop alike; its tail moves only from the main loop.
;
; key_frame compares the keyboard's matrix with the last frame's and sends
; EV_KEY_DOWN or EV_KEY_UP with key_char's code and the modifiers; a held
; key repeats after REPEAT_DELAY frames, then every REPEAT_RATE.

        .include "event.inc"

        .export queue_get, queue_peek, queue_put, queue_flush
        .export key_frame, events_init
        .import matrix, modifiers, key_char, column_bit
        .importzp event

QUEUE_BYTES     = 64 * EVENT_SIZE   ; 256: head and tail are bytes, and wrap
        .assert QUEUE_BYTES = 256, error, "head and tail wrap as bytes"
REPEAT_DELAY    = 24            ; frames before a held key repeats (PAL: 0.5 s)
REPEAT_RATE     = 3             ; frames between repeats
NO_KEY          = $FF           ; bit 7: no key's number
ROWS            = 8

        .segment "MAINBSS"

; Cleared when the main program ends, its events with it.
head:        .res 1             ; where the next event goes
tail:        .res 1             ; where the next event comes from

        .segment "BSS"

queue:       .res QUEUE_BYTES
previous:    .res ROWS          ; the matrix as the last frame had it
repeat_key:  .res 1             ; the key that repeats; bit 7 set: none
repeat_wait: .res 1             ; frames until it repeats
changed:     .res 1             ; key_frame's: a row's bits that changed,
now:         .res 1             ; and the row, both shifted a column a time
key_event:   .res EVENT_SIZE    ; the key event being made

        .segment "BOOT"

; ------------------------------------------------------------------------
; Has no key repeat yet.
; ------------------------------------------------------------------------
events_init:
        lda     #NO_KEY
        sta     repeat_key
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Empties the queue (jump table): the tail goes to the head, so an event
; the interrupt puts meanwhile stays.
; ------------------------------------------------------------------------
queue_flush:
        lda     head
        sta     tail
        rts

; ------------------------------------------------------------------------
; Takes the event at the tail into event, in zero page (jump table).
;
; @return C  set when the queue was empty
; ------------------------------------------------------------------------
queue_get:
        ldy     tail
        cpy     head
        beq     @done                   ; none: C set
        ldx     #<-EVENT_SIZE
@copy:
        lda     queue,y
        sta     event + EVENT_SIZE,x    ; event on: X wraps in page 0
        iny
        inx
        bne     @copy
        sty     tail
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Tells the type of the next event without taking it out (jump table),
; from the main loop or the interrupt. Changes A and X.
;
; @return A  its type
; @return C  set when the queue is empty
; ------------------------------------------------------------------------
queue_peek:
        ldx     tail
        cpx     head
        beq     @done                   ; none: C set
        lda     queue + EVENT_TYPE,x
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Each frame, after keyboard_scan, from the interrupt: an event for each
; key that went down or up since the last frame, by the rows that changed,
; then the held key's repeat. Uses no zero page.
; ------------------------------------------------------------------------
key_frame:
        ldx     #ROWS - 1
@row:
        lda     matrix,x
        sta     now
        eor     previous,x
        beq     @same
        sta     changed
        lda     now
        sta     previous,x
        txa                             ; the row waits on the stack
        pha
        asl     a                       ; its last key: row * 8 + 7
        asl     a
        asl     a
        ora     #7
        sta     key_event + EVENT_KEY

        ; A column a round, from the last: bit 7 of changed says whether
        ; its key changed, bit 7 of now whether it is down.
@column:
        bit     changed
        bpl     @next
        bit     now
        bpl     @up

        ; Down: it repeats from now on, unless it is a modifier.
        lda     #EV_KEY_DOWN
        jsr     send_key
        beq     @next
        lda     key_event + EVENT_KEY
        sta     repeat_key
        lda     #REPEAT_DELAY
        sta     repeat_wait
        bne     @next                   ; always

        ; Up: it no longer repeats.
@up:
        lda     key_event + EVENT_KEY
        cmp     repeat_key
        bne     @send
        ror     repeat_key              ; C set: bit 7, no key
@send:
        lda     #EV_KEY_UP
        jsr     send_key
@next:
        dec     key_event + EVENT_KEY
        asl     now
        asl     changed
        bne     @column                 ; until no more of them changed
        pla
        tax
@same:
        dex
        bpl     @row

        ; The held key repeats while it stays down.
        lda     repeat_key
        bmi     key_done                ; none
        dec     repeat_wait
        bne     key_done
        sta     key_event + EVENT_KEY
        lda     #REPEAT_RATE
        sta     repeat_wait
        lda     #EV_KEY_DOWN
        ; fall through

; ------------------------------------------------------------------------
; Queues the key event with its type, code and modifiers, unless the key
; is a modifier on its own.
;
; @param A  the type
; @return Z  set when nothing was sent (KEY_NONE)
; ------------------------------------------------------------------------
send_key:
        sta     key_event + EVENT_TYPE
        lda     modifiers
        sta     key_event + EVENT_MODS
        tax
        lda     key_event + EVENT_KEY
        jsr     key_char
        beq     key_done
        sta     key_event + EVENT_CODE
        lda     #<key_event
        ldx     #>key_event             ; Z clear, which queue_put keeps
        .assert >key_event <> 0, error, "send_key's Z"
        ; fall through

; ------------------------------------------------------------------------
; Adds an event at the head, from the main loop or the interrupt; lost if
; the queue is full (jump table). Uses no zero page.
;
; @param A  the event's 4 bytes, low byte of their address (X high byte)
; @return C  set when the queue was full; the other flags as they were
; ------------------------------------------------------------------------
queue_put:
        php
        sei
        sta     @from + 1
        stx     @from + 2
        ldx     head                    ; full if the new head meets the tail
        txa
        clc
        adc     #EVENT_SIZE
        cmp     tail
        beq     put_full
        ldy     #0
@from:
        lda     $FFFF,y
        sta     queue,x
        inx
        iny
        cpy     #EVENT_SIZE
        bne     @from
        stx     head                    ; last: the main loop never sees half
        plp                             ; an event
        clc
key_done:
        rts
put_full:
        plp
        sec
        rts
