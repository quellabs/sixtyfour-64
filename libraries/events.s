; The events library, EVENTS (docs/plan.md, "Events, a library", step
; 10c): the event queue, and what makes key events of the keyboard's
; state. Any main program may take it: the desktop does (its tag names
; it); a game with only a frame loop leaves it out, and reads the state
; itself (key_down, input_read). How it is used is in sdk/events.inc.
;
; The queue is a ring of 64 events of 4 bytes, one always empty to tell
; full from empty, so it holds 63; a full queue loses the new event. Its
; head moves only with interrupts off, so events may be put from the
; interrupt (a frame hook: the desktop's pointer) and from the main loop
; alike; its tail only from the main loop.
;
; EV_START hooks a routine into the kernel's frame (frame_hook), which
; compares the keyboard's matrix with the last frame's: a key going down
; is EV_KEY_DOWN, one going up EV_KEY_UP, with the code key_char gives
; and the modifiers held; a key held repeats its EV_KEY_DOWN, after
; REPEAT_DELAY frames, then every REPEAT_RATE. EV_STOP takes the hook
; out: a program that gives EVENTS back stops it first, as its code may
; then be thrown away. When the main program ends, the kernel takes its
; hooks out itself.

        .include "sixtyfour.inc"
        .include "event.inc"

        .export queue_init, queue_get, queue_peek, queue_put     ; for the tests
        .export key_frame, matrix_from

QUEUE_BYTES     = 64 * EVENT_SIZE   ; at most 256: head and tail are bytes
QUEUE_MASK      = QUEUE_BYTES - 1
REPEAT_DELAY    = 24            ; frames before a held key repeats (PAL: 0.5 s)
REPEAT_RATE     = 3             ; frames between repeats
NO_KEY          = $FF
ROWS            = 8

        .segment "TAG"

NO_ICON = 1                             ; none on the splash screen
        LIBRARY 1, entries, "EVENTS"

        .segment "CODE"

entries:
        jmp     start
        jmp     stop
        jmp     queue_get
        jmp     queue_peek
        jmp     queue_put
        jmp     queue_init

        .segment "BSS"

queue:       .res QUEUE_BYTES
head:        .res 1             ; where the next event goes
tail:        .res 1             ; where the next event comes from
previous:    .res ROWS          ; the matrix as the last frame had it
modifiers:   .res 1             ; the MOD_ bits held this frame
repeat_key:  .res 1             ; the key that repeats, or NO_KEY
repeat_wait: .res 1             ; frames until it repeats
row:         .res 1             ; key_frame's: the row being compared
changed:     .res 1             ; and the bits of it that changed
column:      .res 1
key_event:   .res EVENT_SIZE    ; the key event being made

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts: an empty queue, the keys held now taken as held (no events for
; them), and the hook in the kernel's frame.
;
; @return C  set when the kernel has no room for the hook
; ------------------------------------------------------------------------
start:
        jsr     queue_init
        jsr     key_matrix
        jsr     matrix_from
        ldx     #ROWS - 1
@row:
        jsr     matrix_row
        sta     previous,x
        dex
        bpl     @row
        lda     #NO_KEY
        sta     repeat_key

        lda     #<key_frame
        ldx     #>key_frame
        ldy     #HOOK_FRAME
        jmp     frame_hook

; ------------------------------------------------------------------------
; Stops: the hook out of the kernel's frame.
; ------------------------------------------------------------------------
stop:
        lda     #<key_frame
        ldx     #>key_frame
        jmp     frame_unhook

; ------------------------------------------------------------------------
; Points matrix_row at the keyboard's state.
;
; @param A  its address, low byte (X high byte), as key_matrix gives it
; ------------------------------------------------------------------------
matrix_from:
        sta     matrix_row + 1
        stx     matrix_row + 2
        rts

; ------------------------------------------------------------------------
; Empties the queue.
; ------------------------------------------------------------------------
queue_init:
        lda     #0
        sta     head
        sta     tail
        rts

; ------------------------------------------------------------------------
; Adds an event at the head; from the main loop or the interrupt. When the
; queue is full the event is lost. Uses no zero page.
;
; @param A  the event's 4 bytes, low byte of their address (X high byte)
; @return C  set when the queue was full
; ------------------------------------------------------------------------
queue_put:
        sta     @from + 1
        stx     @from + 2
        php
        sei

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
@from:
        lda     $FFFF,y
        sta     queue,x
        inx
        iny
        cpy     #EVENT_SIZE
        bne     @from

        ; Only now move the head, so the main loop never sees half an event.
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

; ------------------------------------------------------------------------
; The frame hook: an event for each key that went down or up since the
; last frame, then the held key's repeat. Uses no zero page.
; ------------------------------------------------------------------------
key_frame:
        ldx     #ROWS
        jsr     matrix_row
        sta     modifiers

        ldx     #ROWS - 1
@row:
        stx     row
        jsr     matrix_row
        eor     previous,x
        beq     @same
        jsr     row_changed
        ldx     row
@same:
        jsr     matrix_row
        sta     previous,x
        dex
        bpl     @row
        jmp     repeat

; ------------------------------------------------------------------------
; Reads a byte of the keyboard's state (key_matrix): a row, or after the
; 8 rows the MOD_ bits. Its address is written in by matrix_from.
;
; @param X  which byte
; @return A  the byte; X kept
; ------------------------------------------------------------------------
matrix_row:
        lda     $FFFF,x
        rts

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
        and     bit_of,y
        beq     @next

        ; The key: row * 8 + column; down or up by this frame's matrix.
        lda     row
        asl     a
        asl     a
        asl     a
        ora     column
        sta     key_event + EVENT_KEY
        ldx     row
        jsr     matrix_row
        ldy     column
        and     bit_of,y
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
; Sends EV_KEY_DOWN for the key in key_event, and makes it the one that
; repeats. Modifiers on their own send nothing.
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
; Fills in the key event's type, code and modifiers and puts it in the
; queue, unless the key is a modifier on its own.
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
; Sends the held key again: after REPEAT_DELAY frames, then every
; REPEAT_RATE frames, while it stays down.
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

        .segment "RODATA"

bit_of: .byte   $01, $02, $04, $08, $10, $20, $40, $80
