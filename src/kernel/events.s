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

QUEUE_BYTES     = 64 * EVENT_SIZE   ; at most 256: head and tail are bytes
QUEUE_MASK      = QUEUE_BYTES - 1
REPEAT_DELAY    = 24            ; frames before a held key repeats (PAL: 0.5 s)
REPEAT_RATE     = 3             ; frames between repeats
NO_KEY          = $FF
ROWS            = 8

        .segment "MAINBSS"

; Cleared when the main program ends, its events with it.
head:        .res 1             ; where the next event goes
tail:        .res 1             ; where the next event comes from

        .segment "BSS"

queue:       .res QUEUE_BYTES
previous:    .res ROWS          ; the matrix as the last frame had it
repeat_key:  .res 1             ; the key that repeats, or NO_KEY
repeat_wait: .res 1             ; frames until it repeats
row:         .res 1             ; key_frame's: the row being compared
changed:     .res 1             ; and the bits of it that changed
column:      .res 1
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
; Empties the queue (jump table).
; ------------------------------------------------------------------------
queue_flush:
        php
        sei
        lda     tail
        sta     head
        plp
        rts

; ------------------------------------------------------------------------
; Adds an event at the head, from the main loop or the interrupt; lost if
; the queue is full (jump table). Uses no zero page.
;
; @param A  the event's 4 bytes, low byte of their address (X high byte)
; @return C  set when the queue was full
; ------------------------------------------------------------------------
queue_put:
        php
        sei
        sta     @from + 1
        stx     @from + 2

        lda     head                    ; full if the new head meets the tail
        clc
        adc     #EVENT_SIZE
        and     #QUEUE_MASK
        cmp     tail
        beq     @full
        pha
        ldx     head
        ldy     #0
@from:
        lda     $FFFF,y
        sta     queue,x
        inx
        iny
        cpy     #EVENT_SIZE
        bne     @from

        ; Move the head last, so the main loop never sees half an event.
        pla
        sta     head
        plp
        clc
        rts
@full:
        plp
        sec
        rts

; ------------------------------------------------------------------------
; Takes the event at the tail into event, in zero page (jump table).
;
; @return C  set when the queue was empty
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
; Tells the type of the next event without taking it out (jump table).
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

; ------------------------------------------------------------------------
; Each frame, after keyboard_scan, from the interrupt: an event for each
; key that went down or up since the last frame, then the held key's
; repeat. Uses no zero page.
; ------------------------------------------------------------------------
key_frame:
        ldx     #ROWS - 1
@row:
        stx     row
        lda     matrix,x
        eor     previous,x
        beq     @same
        jsr     row_changed
        ldx     row
@same:
        lda     matrix,x
        sta     previous,x
        dex
        bpl     @row
        jmp     repeat

; ------------------------------------------------------------------------
; Sends an event for each column of a row that went down or up.
;
; @param A  the row's changed bits
; @param X  the row
; ------------------------------------------------------------------------
row_changed:
        sta     changed
        lda     #7
        sta     column
@column:
        ldy     column
        lda     changed
        and     column_bit,y
        beq     @next

        ; The key: row * 8 + column; down or up by this frame's matrix.
        lda     row
        asl     a
        asl     a
        asl     a
        ora     column
        sta     key_event + EVENT_KEY
        ldx     row
        lda     matrix,x
        and     column_bit,y
        beq     @up
        jsr     went_down
        jmp     @next
@up:
        jsr     went_up
@next:
        dec     column
        bpl     @column
        rts

; ------------------------------------------------------------------------
; Sends EV_KEY_DOWN for the key in key_event and makes it repeat.
; Modifiers on their own send nothing.
; ------------------------------------------------------------------------
went_down:
        lda     #EV_KEY_DOWN
        jsr     send_key
        beq     @done
        lda     key_event + EVENT_KEY
        sta     repeat_key
        lda     #REPEAT_DELAY
        sta     repeat_wait
@done:
        rts

; ------------------------------------------------------------------------
; Sends EV_KEY_UP for the key in key_event, and stops it repeating.
; ------------------------------------------------------------------------
went_up:
        lda     key_event + EVENT_KEY
        cmp     repeat_key
        bne     @send
        lda     #NO_KEY
        sta     repeat_key
@send:
        lda     #EV_KEY_UP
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
        beq     @done
        sta     key_event + EVENT_CODE
        lda     #<key_event
        ldx     #>key_event
        jsr     queue_put
        lda     #1                      ; Z clear: sent
@done:
        rts

; ------------------------------------------------------------------------
; Repeats the held key while it stays down.
; ------------------------------------------------------------------------
repeat:
        lda     repeat_key
        cmp     #NO_KEY
        beq     @done
        dec     repeat_wait
        bne     @done
        lda     #REPEAT_RATE
        sta     repeat_wait
        lda     repeat_key
        sta     key_event + EVENT_KEY
        lda     #EV_KEY_DOWN
        jmp     send_key
@done:
        rts
