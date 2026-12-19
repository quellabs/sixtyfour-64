; The events library, EVENTS (libraries/events.s): the event queue, and
; key events made of the keyboard's state each frame (docs/plan.md,
; "Events, a library"). A main program that wants events names "EVENTS"
; in its tag, points a JMP of its own at each entry it calls (LIB_ENTRY,
; from lib_find), and calls EV_START once; a game that polls the state
; (key_down, input_read) leaves it out.
;
; Events are 4 bytes (event.inc). Other sources (the desktop's pointer,
; a timer) add theirs with EV_PUT, from the main loop or a frame hook.

; Its entries.
EV_START        = 0             ; an empty queue, the hook in the frame:
                                ; C set when the kernel had no room for it
EV_STOP         = 1             ; the hook out: before giving EVENTS back
EV_GET          = 2             ; the oldest event into event; C none
EV_PEEK         = 3             ; A the next event's type; C none
EV_PUT          = 4             ; A/X an event's 4 bytes: put at the head;
                                ; C the queue was full (uses no zero page)
EV_FLUSH        = 5             ; empties the queue
