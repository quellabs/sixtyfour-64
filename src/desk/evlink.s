; The desktop's link to the EVENTS library (sdk/events.inc). The desktop
; names EVENTS in its tag, so the kernel loads it with DESKTOP.

        .include "events.inc"

        .export events_link
        .import lib_find, queue_get, queue_put

        .segment "DATA"

ev_start:   jmp     $0000       ; EV_START

        .segment "RODATA"

events_name: .byte "EVENTS", 0

        .segment "CODE"

.if EV_START <> 0
        .error "events_link takes EV_START to be the first entry"
.endif

; ------------------------------------------------------------------------
; Points the JMPs (evstubs.s) at EVENTS' entries and starts it: its hook
; in the kernel's frame, an empty queue. The kernel loaded it for the
; tag, so it is there. EV_START is the table's first entry, so its JMP
; gets the table itself; that JMP then holds the table for the others.
; ------------------------------------------------------------------------
events_link:
        lda     #<events_name
        ldx     #>events_name
        jsr     lib_find
        sta     ev_start + 1
        stx     ev_start + 2

        clc
        adc     #EV_GET * 3
        sta     queue_get + 1
        txa
        adc     #0
        sta     queue_get + 2

        lda     ev_start + 1
        clc
        adc     #EV_PUT * 3
        sta     queue_put + 1
        txa
        adc     #0
        sta     queue_put + 2
        jmp     ev_start
