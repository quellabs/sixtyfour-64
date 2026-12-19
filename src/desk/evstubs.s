; The desktop's JMPs to the EVENTS library's entries (sdk/events.inc),
; which events_link (evlink.s) points at them: Turbo Vision's get_event,
; the menus, the controls and the windows call queue_get as before, the
; pointer queue_put. The unit tests link the library itself in their
; place, which has routines of the same names.

        .export queue_get, queue_put

        .segment "DATA"

queue_get:  jmp     $0000       ; EV_GET
queue_put:  jmp     $0000       ; EV_PUT
