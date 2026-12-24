; The serial bus's lines, times and commands, for ext/buscode.inc and what
; is built on it: IEC.KXT (ext/iec.s) and the kernel's start
; (src/io/kxt.s). Needs sdk/hw.inc.

; Port A of CIA 2.
ATN_OUT         = %00001000
CLK_OUT         = %00010000
DATA_OUT        = %00100000
CLK_IN          = %01000000
DATA_IN         = %10000000

; CIA 1's timer B, for timeouts.
TIMER_B_LOW     = $DC06
TIMER_B_HIGH    = $DC07
TIMER_B_CONTROL = $DC0F
ONE_SHOT        = %00011001     ; start, one shot, load the latch
TIMER_RUNNING   = %00000001     ; in TIMER_B_CONTROL, until a one-shot runs out
EOI_WAIT        = 1             ; 256 cycles: the 200 microseconds of EOI
ONE_MS          = 4             ; 1024 cycles

; send_byte's wait for a listener, in tries of some 400 cycles.
READY_POLLS     = 16            ; looks at DATA with CLK let go, 11 cycles each
SETTLE          = 30            ; 5 cycles each: a listener's answer to CLK
READY_TRIES     = 25000         ; some 10 seconds

; Commands under ATN.
LISTEN          = $20
TALK            = $40
UNLISTEN        = $3F
UNTALK          = $5F
SA_DATA         = $60
SA_CLOSE        = $E0
SA_OPEN         = $F0


WAIT_MS         = 10000         ; a drive that is not ready this long has failed
NOT_READY       = $FF           ; receive_byte and send_next: not yet
