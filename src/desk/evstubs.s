; The desktop's JMPs to the EVENTS library's entries (sdk/events.inc),
; set by events_link (evlink.s). The unit tests link the library itself
; in their place, which has routines of the same names.

        .export queue_get, queue_put

        .segment "DATA"

queue_get:  jmp     $0000       ; EV_GET
queue_put:  jmp     $0000       ; EV_PUT
