; The serial bus's lines, times and commands, for ext/buscode.inc and what
; is built on it: IEC.KXT (ext/iec.s) and the boot loader
; (boot/reader.s). Needs sdk/hw.inc.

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
COUNT_ON        = %00010001     ; start, going on at 0, load the latch
TIMER_RUNNING   = %10000000     ; in TIMER_B_HIGH, until the wait is over
EOI_WAIT        = 1             ; 256 cycles: the 200 microseconds of EOI
ONE_MS          = 4             ; 1024 cycles

; send_byte's wait for a listener, in tries of some 400 cycles.
READY_POLLS     = 12            ; looks at DATA with CLK let go, 15 cycles each
SETTLE          = 30            ; 5 cycles each: a listener's answer to CLK
READY_TRIES     = $610A         ; some 10 seconds; its low byte alone is a
                                ; moment, some 4 milliseconds (patient)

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

; ------------------------------------------------------------------------
; Read the lines twice, as on a real bus one look may meet a spike on a
; line and take it for the other side's answer, or a bit for two. (An
; emulator's lines have none.) A wait for a line looks at it with one of
; these: LINES_HIGH gives a line high only when it was so both times,
; LINES_LOW low only when it was so both times.
;
; @return A  the lines, DATA in N
; ------------------------------------------------------------------------
.macro LINES_HIGH
        lda     CIA2_PRA
        and     CIA2_PRA
.endmacro
.macro LINES_LOW
        lda     CIA2_PRA
        ora     CIA2_PRA
.endmacro
