; The serial bus's routines, a device called and a byte sent or received
; (ext/iec.s tells how the bus works), for IEC.KXT and for the boot
; loader, before that one is loaded (boot/reader.s). Included in the segment
; they are to be in; bus.inc and sdk/request.inc come before, and these
; variables are the includer's:
;
;   device, secondary   what listen and talk call
;   byte, eoi           the byte sent or received; 1: it is the last
;   mask, want          wait_line's
;   count               2 bytes: wait_line's and send_byte's
;
; and, if the includer has one before this is included:
;
;   patient             the high byte of READY_TRIES: send_byte waits for a
;                       listener that is not ready. Or 0: after a moment
;                       it gives NOT_READY, with the lines as they were,
;                       for its caller to come back with the same byte;
;                       unlisten and untalk then return with C set.
;   offered             send_byte's, with patient: not 0 after NOT_READY,
;                       until it is called again. The includer clears it
;                       when that byte is not sent after all. A step under
;                       ATN that comes back starts with its first byte
;                       again: a device that answered meanwhile takes it
;                       as one more command byte, which does no harm.
;
; Interrupts must not come from CIA 1's timer B.

; ------------------------------------------------------------------------
; Makes the device listener on the unit (LISTEN, then the secondary
; address with ATN).
;
; @param A  SA_ and the unit is added
; @return C  set when it does not answer (A: the error)
; ------------------------------------------------------------------------
listen:
        ldx     #LISTEN
        jsr     address
        bcs     @done
        jsr     atn_off                 ; (C kept: clear)
@done:
        rts

; ------------------------------------------------------------------------
; Sends the device LISTEN or TALK, then the secondary address, with ATN;
; ATN stays asserted.
;
; @param A  SA_ and the unit is added
; @param X  LISTEN or TALK
; @return C  set when it does not answer (A: the error)
; ------------------------------------------------------------------------
address:
        ora     secondary
        pha
        txa
        ora     device
        jsr     under_atn
        bcs     @pull
        pla
        jmp     under_atn
@pull:
        tax
        pla
        txa
        rts

; ------------------------------------------------------------------------
; Makes the device talker on the unit (TALK, the secondary address), and
; the C64 listener: it holds DATA, lets ATN and CLK go, and waits for the
; device to take CLK.
;
; @param A  SA_ and the unit is added
; @return C  set when it does not answer (A: the error)
; ------------------------------------------------------------------------
talk:
        ldx     #TALK
        jsr     address
        bcs     @done

        ; Turned round: the device pulls CLK, then lets it go when it
        ; has its first byte. A fast drive (the 1581) holds it for so
        ; short a time that a poll a bad line holds up can miss it, so
        ; one not seen within a millisecond counts as missed: the bytes
        ; that follow wait for the device anyway, and time out if it
        ; does not talk. (Waiting for it on, as before, failed now and
        ; then on a 1581.)
        php
        sei
        jsr     data_low
        jsr     atn_off
        jsr     clk_high
        jsr     time_ms
@turned:
        LINES_LOW
        asl
        bpl     @talking                ; CLK pulled
        lda     TIMER_B_HIGH
        bmi     @turned
@talking:
        plp                             ; (C clear)
@done:
        rts

; ------------------------------------------------------------------------
; Sends a byte with ATN: every device listens, and must answer by pulling
; DATA within a millisecond. ATN stays asserted.
;
; ATN is pulled before DATA is let go. At UNTALK the C64 still holds DATA
; from the last byte, and the talker has its next one ready: DATA let go
; first tells it to send that. A fast drive (the 1581) then began now and
; then before ATN stopped it, and after the next TALK sent that byte with
; its first bit gone.
;
; @param A  the byte
; @return C  set when no device answers (A: the error), else A = IO_OK
; ------------------------------------------------------------------------
under_atn:
        sta     byte
        php
        sei
        jsr     atn_on
        jsr     clk_low
        jsr     data_high
        plp
        jsr     time_ms
@wait:
        lda     TIMER_B_HIGH
        bmi     @wait
        lda     #0
        sta     eoi
        jsr     send_byte
        cmp     #IO_OK + 1
        rts

; ------------------------------------------------------------------------
; Sends byte (with EOI when eoi is 1) to the listening devices, as
; talker, holding CLK, waiting for them to be ready. Changes X and Y.
;
; A listener that is ready lets DATA go once it sees CLK let go, and then
; takes 200 microseconds without the bits for EOI. So a byte that is not
; the last cannot wait with CLK let go and interrupts on: an interrupt
; would make it one. Instead CLK is let go for a moment only, interrupts
; off, and pulled again when no answer came. A listener that saw it just
; then lets DATA go all the same, and takes the CLK pulled for the start
; of the bits, for which it waits without a limit. Under ATN, where every
; device listens, one that is ready waits for the others to let DATA go
; before it looks at CLK again (in the DOS of every drive but the 1540),
; so it takes none of these moments for a bit.
;
; The last byte waits with CLK let go: there an interrupt only makes the
; pause longer, which is what tells EOI.
;
; Interrupts are off only for such a moment and for the bits.
;
; With patient 0 the moments end after some 4 milliseconds: NOT_READY,
; with CLK pulled and byte as it was, so the same byte can be sent again
; whenever the caller likes. The last byte is waited for all the same.
; A listener may answer the last of those moments just after it ended:
; when the byte comes again (offered) DATA let go means that it is ready
; and waits for the bits, not that no one listens.
;
; @return A  IO_OK, IO_NO_DEVICE or IO_TIMEOUT; NOT_READY (patient 0)
; ------------------------------------------------------------------------
send_byte:
        ; Someone listening holds DATA: or has answered a byte offered
        ; before.
        jsr     bus
        .ifdef patient
        ldx     offered
        lda     #0
        sta     offered                 ; (C is still bus's)
        bcc     @held
        txa
        beq     @no_device
@held:
        .else
        bcs     @no_device
        .endif
        php                             ; the I flag, for between the tries
        lda     eoi
        bne     @last

        lda     #<READY_TRIES
        sta     count
        .ifdef patient
        ldx     patient
        inx
        .else
        ldx     #>READY_TRIES + 1
        .endif
        stx     count + 1               ; (one more, as it is counted down)
@try:
        sei
        jsr     bus
        bcs     @bits                   ; answered the last try after all
        jsr     clk_high
        ldx     #READY_POLLS
@poll:
        LINES_HIGH
        bmi     @bits                   ; DATA let go: ready
        dex
        bne     @poll
        jsr     clk_low
        plp
        php
        ldx     #SETTLE
@settle:
        dex
        bne     @settle
        dec     count
        bne     @try
        dec     count + 1
        bne     @try
        .ifdef patient
        lda     patient
        bne     @late
        plp
        inc     offered
        lda     #NOT_READY              ; the caller comes back
        rts
        .endif
@late:
        plp
@timeout:
        lda     #IO_TIMEOUT
        rts
@no_device:
        lda     #IO_NO_DEVICE
        rts

@last:
        jsr     clk_high
        lda     #DATA_IN
        jsr     wait_high
        bcs     @late

        ; EOI: not starting; the listener answers by pulling DATA for a
        ; moment (some 60 microseconds, about 250 after it was ready).
        ; A poll a bad line or an interrupt holds up can miss so short a
        ; pulse: one not seen within a millisecond was missed, and the
        ; listener already waits for the bits. (Waiting for it then lost
        ; the byte now and then: a name or a command cut short.)
        jsr     time_ms
@answer:
        LINES_LOW
        bpl     @answered               ; DATA pulled
        lda     TIMER_B_HIGH
        bmi     @answer
        bpl     @bits                   ; always
@answered:
        lda     #DATA_IN
        jsr     wait_high
        bcs     @late

@bits:
        sei
        ; CLK pulled: the bits come. Each goes onto DATA (released is 1)
        ; while CLK is low, about 55 cycles, and is valid while CLK is let
        ; go, about 25; then CLK is pulled and DATA let go again.
        jsr     clk_low
        ldx     #8
@bit:
        lda     CIA2_PRA
        and     #<~DATA_OUT
        lsr     byte
        bcs     @set
        ora     #DATA_OUT
@set:
        sta     CIA2_PRA
        ldy     #6
@setup:
        dey
        bne     @setup
        and     #<~CLK_OUT
        sta     CIA2_PRA
        ldy     #3
@valid:
        dey
        bne     @valid
        ora     #CLK_OUT
        and     #<~DATA_OUT
        sta     CIA2_PRA
        dex
        bne     @bit

        ; The listener pulls DATA when it has the byte, within a
        ; millisecond, and holds it. Under ATN a device that is not the
        ; one called lets it go again after some 45 cycles, which a poll
        ; can miss: not seen in time, no one was called who is there.
        plp
        jsr     time_ms
@taken:
        LINES_LOW
        bpl     @ok                     ; DATA pulled
        lda     TIMER_B_HIGH
        bmi     @taken
        LINES_LOW                       ; an interrupt may have taken the
        bpl     @ok                     ; millisecond: a listener holds it
        lda     #IO_TIMEOUT
        rts
@ok:
        lda     #IO_OK
        rts

; ------------------------------------------------------------------------
; Receives a byte from the talking device, as listener, if it is ready to
; send (CLK let go); else returns at once. Interrupts are off within the
; byte only. Changes X and Y.
;
; @return C  clear with the byte in A and byte (eoi 1 when it is the
;            last); else A is NOT_READY, or IO_TIMEOUT when the device
;            sent nothing
; ------------------------------------------------------------------------
receive_byte:
        jsr     bus
        bmi     @ready
        lda     #NOT_READY
        sec
        rts

@ready:
        php
        sei
        lda     #0
        sta     eoi
@ready_for_data:
        ; DATA let go: ready for data. The talker pulls CLK to start;
        ; one that waits EOI_WAIT marks the last byte.
        lda     #EOI_WAIT
        jsr     start_timer
        jsr     data_high
        ; A short loop, as a bad line may add some 43 cycles to it: were
        ; CLK let go again before it is seen pulled, a bit would be lost.
@start:
        LINES_LOW
        asl
        bpl     @bits                   ; CLK pulled
        lda     TIMER_B_HIGH            ; TIMER_RUNNING
        bmi     @start
        lda     eoi
        bne     @timeout

        ; EOI: acknowledged with DATA pulled for at least 60 microseconds.
        inc     eoi
        jsr     data_low
        ldx     #16
@hold:
        dex
        bne     @hold
        jmp     @ready_for_data

@bits:
        ; Each bit is there while CLK is let go. A wait for either has an
        ; end, some 4 milliseconds: interrupts are off.
        ;
        ; The wait for CLK let go looks once a turn, of 13 cycles: a 1581
        ; lets it go for so short a time that a turn of 19, held up by a bad
        ; line, misses a bit (17 does not, in VICE). Once seen, the
        ; bit is looked at again: when only DATA differs, that was a spike.
        ; The bit's end takes two looks that agree (bus.inc): CLK let go is
        ; held up by a resistor only, and a spike there would make one bit
        ; two.
        ldx     #8
@bit:
        ldy     #0
@high:
        lda     CIA2_PRA
        asl                             ; DATA into C, CLK into N
        bmi     @valid
        dey
        bne     @high
        beq     @timeout
@valid:
        ror
        tay
        eor     CIA2_PRA
        cmp     #DATA_IN
        beq     @high                   ; (Y is not 0: CLK's bit)
        tya
        asl
        ror     byte
        ldy     #0
@low:
        LINES_LOW
        asl
        bpl     @pulled
        dey
        bne     @low
        beq     @timeout
@pulled:
        dex
        bne     @bit

        ; Got it: DATA pulled.
        jsr     data_low
        plp
        lda     byte
        clc
        rts
@timeout:
        plp
        lda     #IO_TIMEOUT
        sec
        rts

; ------------------------------------------------------------------------
; Waits until the line in mask is as wanted, for up to about WAIT_MS
; milliseconds.
;
; @param A  the line: DATA_IN or CLK_IN
; @param X  what it must read: the line's bit (high) or 0 (low)
; @return C  set when it did not come
; ------------------------------------------------------------------------
wait_high:                              ; as wait_line, for the line in A high
        tax
wait_line:
        sta     mask
        stx     want
        lda     #<WAIT_MS
        sta     count
        lda     #>WAIT_MS + 1           ; (one more, as it is counted down)
        sta     count + 1
@millisecond:
        jsr     time_ms
@poll:
        lda     CIA2_PRA
        cmp     CIA2_PRA
        bne     @poll
        and     mask
        cmp     want
        beq     @came
        lda     TIMER_B_HIGH
        bmi     @poll
        dec     count
        bne     @millisecond
        dec     count + 1
        bne     @millisecond
        sec
        rts
@came:
        clc
        rts

; ------------------------------------------------------------------------
; Reads the lines, steadily.
;
; @return C  DATA (1 = high), N  CLK (1 = high)
; ------------------------------------------------------------------------
bus:
        lda     CIA2_PRA
        cmp     CIA2_PRA
        bne     bus
        asl
        rts

; ------------------------------------------------------------------------
; Starts CIA 1's timer B for a number of 256-cycle steps. It counts down
; from there with bit 15 set, and on, so that bit, bit 7 of TIMER_B_HIGH,
; is 0 when they have gone by (for the next 32768 cycles). It is not a one-shot timer, stopped when
; it runs out: one that does so just as it is started again stops the new
; one at once, and bytes some 1 ms apart, each with a wait of 1 ms, made
; that happen now and then.
;
; @param A  the steps (time_ms: a millisecond's)
; ------------------------------------------------------------------------
time_ms:
        lda     #ONE_MS
start_timer:
        ora     #TIMER_RUNNING
        sta     TIMER_B_HIGH
        lda     #0
        sta     TIMER_B_LOW
        lda     #COUNT_ON
        sta     TIMER_B_CONTROL
        rts

; ------------------------------------------------------------------------
; Pull a line. Each keeps X, Y and C. clk_low is the last, as it is the
; soonest done: send_byte's moment with CLK let go must stay below the
; pause that says EOI. (Each BIT abs, of RAM, skips the LDA after it.)
; ------------------------------------------------------------------------
atn_on:
        lda     #ATN_OUT
        .byte   $2C
data_low:
        lda     #DATA_OUT
        .byte   $2C
clk_low:
        lda     #CLK_OUT
        ora     CIA2_PRA
        sta     CIA2_PRA
        rts

; ------------------------------------------------------------------------
; Ends listening: UNLISTEN, then all lines let go.
;
; @return C  with patient 0: set when the device is not ready for it yet
;            (nothing is let go: again later), else clear
; ------------------------------------------------------------------------
unlisten:
        lda     #UNLISTEN
        bne     ending                  ; always

; ------------------------------------------------------------------------
; Ends talking: the C64 takes CLK, UNTALK, then all lines let go.
;
; @return C  as unlisten's
; ------------------------------------------------------------------------
untalk:
        jsr     clk_low
        lda     #UNTALK
ending:
        jsr     under_atn
        .ifdef patient
        cmp     #NOT_READY
        bne     release                 ; (C clear, and release keeps it)
        rts
        .endif
        ; fall through

; ------------------------------------------------------------------------
; Lets every line go, ATN first.
; ------------------------------------------------------------------------
release:
        jsr     atn_off
        ldx     #10
@wait:
        dex
        bne     @wait
        jsr     clk_high
        ; fall through

; ------------------------------------------------------------------------
; Let go of a line. Each keeps X, Y and C. (Each BIT abs, of the RAM under
; the KERNAL, skips the LDA after it. DATA is first: its would be a read of
; the I/O at $DFA9.)
; ------------------------------------------------------------------------
data_high:
        lda     #<~DATA_OUT
        .byte   $2C
atn_off:
        lda     #<~ATN_OUT
        .byte   $2C
clk_high:
        lda     #<~CLK_OUT
        and     CIA2_PRA
        sta     CIA2_PRA
        rts
