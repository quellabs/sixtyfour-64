; The standard serial bus (docs/plan.md, "Step 7d"): IEC.KXT, the storage
; extension for any drive, in place of the KERNAL's disk routines.
;
; The bus has three lines on CIA 2's port A: ATN, CLK and DATA, each
; pulled low by whoever asserts it (an output bit of 1) and read back
; high or low (an input bit of 1 is high). The C64 calls devices with ATN:
; LISTEN or TALK and a secondary address. A byte goes from the talker to
; the listener with a handshake: the talker lets CLK go (ready to send),
; the listener lets DATA go (ready for data), and the talker clocks eight
; bits out, least significant first, each valid while CLK is high, then
; the listener pulls DATA to say it has the byte. A talker that waits
; more than 200 microseconds before the bits marks the last byte (EOI);
; the listener acknowledges with a pulse on DATA.
;
; Requests are worked off one at a time, in pieces of up to PIECE bytes
; each time the system is idle. Reading never stops the machine between
; bytes: the drive, as talker, waits for the C64 to be ready, and the C64
; looks once and comes back next time, for up to PATIENCE ticks. Writing
; can: once the C64 has said it is ready to send, it must start the bits
; within 200 microseconds of the drive being ready for data, or the
; drive takes the pause for EOI. So it waits with interrupts off, and the
; pointer stops while a drive opens a file or stores a sector (up to a
; few seconds, as with the KERNAL); the same goes for the bytes under ATN,
; which a busy drive takes only when it is done.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "request.inc"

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
TIMER_B_DONE    = %00000010     ; in CIA1_ICR
EOI_WAIT        = 1             ; 256 cycles: the 200 microseconds of EOI
ONE_MS          = 4             ; 1024 cycles

; Commands under ATN.
LISTEN          = $20
TALK            = $40
UNLISTEN        = $3F
UNTALK          = $5F
SA_DATA         = $60
SA_CLOSE        = $E0
SA_OPEN         = $F0

PIECE           = 8             ; bytes a piece
WAIT_MS         = 10000         ; a drive that is not ready this long has failed
PATIENCE        = 250           ; ticks the other side may take to get ready
NOT_READY       = $FF           ; receive_byte and send_next: not yet

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 0, start, 0, 0, 0, take_request, work, 0, "IEC"

        .segment "BSS"

first:      .res 2              ; the requests waiting: the oldest
last:       .res 2              ; and the newest
current:    .res 2              ; the request being worked on, or 0
state:      .res 1              ; 0 before its device was called
device:     .res 1
secondary:  .res 1
byte:       .res 1              ; the byte being sent or received
eoi:        .res 1              ; 1: the last byte
left:       .res 1              ; bytes left in this piece
waited:     .res 1              ; ticks when the other side was last ready
pending:    .res 1              ; 1: send_next's byte waits for a listener
mask:       .res 1              ; wait_line's
want:       .res 1
count:      .res 2

        .segment "CODE"

; ------------------------------------------------------------------------
; Takes a drive: nothing to do, the bus serves them all.
;
; @param A  the device
; @return C  clear
; ------------------------------------------------------------------------
start:
        clc
        rts

; ------------------------------------------------------------------------
; Takes a request (its begin_io): it waits its turn behind the others.
;
; @param A  the request, low byte (X high byte)
; ------------------------------------------------------------------------
take_request:
        sta     r0
        stx     r0+1
        lda     #0
        ldy     #RQ_NEXT
        sta     (r0),y
        iny
        sta     (r0),y
        lda     first + 1
        bne     @after
        lda     r0
        sta     first
        lda     r0+1
        sta     first + 1
        bne     @last
@after:
        lda     last
        sta     r1
        lda     last + 1
        sta     r1+1
        ldy     #RQ_NEXT
        lda     r0
        sta     (r1),y
        iny
        lda     r0+1
        sta     (r1),y
@last:
        lda     r0
        sta     last
        lda     r0+1
        sta     last + 1
        rts

; ------------------------------------------------------------------------
; Does a piece of the work (its idle): of the request being worked on, or of the
; next one waiting.
; ------------------------------------------------------------------------
work:
        lda     current + 1
        bne     @work
        lda     first + 1
        beq     @done
        sta     current + 1
        sta     r0+1
        lda     first
        sta     current
        sta     r0
        ldy     #RQ_NEXT
        lda     (r0),y
        sta     first
        iny
        lda     (r0),y
        sta     first + 1
        lda     #0
        sta     state
        sta     pending
@work:
        jsr     current_r0
        ldy     #RQ_DEVICE
        lda     (r0),y
        sta     device
        ldy     #RQ_UNIT
        lda     (r0),y
        and     #$0F
        sta     secondary
        ldy     #RQ_COMMAND
        lda     (r0),y
        cmp     #IO_OPEN
        beq     do_open
        cmp     #IO_READ
        bne     @not_read
        jmp     do_read
@not_read:
        cmp     #IO_WRITE
        bne     @not_write
        jmp     do_write
@not_write:
        cmp     #IO_CLOSE
        beq     do_close
        lda     #IO_BAD_COMMAND
        jmp     finish
@done:
        rts

; ------------------------------------------------------------------------
; IO_OPEN: the name to the unit, all at once (it is short).
; ------------------------------------------------------------------------
do_open:
        lda     #SA_OPEN
        jsr     listen
        bcs     @failed
        jsr     send_all
        bcs     @failed
        jsr     unlisten
        lda     #IO_OK
        jmp     finish
@failed:
        jmp     fail

; ------------------------------------------------------------------------
; IO_CLOSE.
; ------------------------------------------------------------------------
do_close:
        lda     #SA_CLOSE
        jsr     listen
        bcs     @failed
        jsr     unlisten
        lda     #IO_OK
        jmp     finish
@failed:
        jmp     fail

; ------------------------------------------------------------------------
; Sends all RQ_LENGTH bytes at RQ_DATA, the last with EOI.
;
; @return C  set when the drive failed (A: the error)
; ------------------------------------------------------------------------
send_all:
        lda     pending
        bne     @send
        jsr     sent_all
        bcs     @done
@send:
        jsr     send_next
        bcc     send_all
        cmp     #NOT_READY
        beq     send_all
        rts
@done:
        clc
        rts

; ------------------------------------------------------------------------
; IO_READ: the device made talker, then up to PIECE bytes a piece, until
; RQ_LENGTH are read or the file ends.
; ------------------------------------------------------------------------
do_read:
        lda     state
        bne     @bytes
        lda     #SA_DATA
        jsr     talk
        bcc     @talking
        jmp     fail
@talking:
        inc     state
        lda     ticks
        sta     waited

@bytes:
        lda     #PIECE
        sta     left
@byte:
        jsr     current_r0
        jsr     sent_all                ; as many read as asked for?
        bcc     @receive
        lda     #IO_OK
        jmp     finish_read
@receive:
        jsr     receive_byte
        bcc     @got
        cmp     #NOT_READY
        bne     @timeout

        ; Not ready yet: again next time, unless it is taking too long.
        jsr     out_of_patience
        bcs     @timeout
        rts

@got:
        jsr     store_next
        lda     ticks
        sta     waited
        lda     eoi
        bne     @end
        dec     left
        bne     @byte
        rts
@end:
        lda     #IO_END
        jmp     finish_read
@timeout:
        lda     #IO_TIMEOUT
        ; fall through

; ------------------------------------------------------------------------
; Ends a read: the device stops talking.
;
; @param A  the request's error
; ------------------------------------------------------------------------
finish_read:
        pha
        jsr     untalk
        pla
        jmp     finish

; ------------------------------------------------------------------------
; IO_WRITE: the device made listener, then up to PIECE bytes a piece, the
; last with EOI.
; ------------------------------------------------------------------------
do_write:
        lda     state
        bne     @bytes
        lda     #SA_DATA
        jsr     listen
        bcs     @failed
        inc     state
@bytes:
        lda     #PIECE
        sta     left
@byte:
        jsr     current_r0
        lda     pending
        bne     @send
        jsr     sent_all
        bcs     @all
@send:
        jsr     send_next
        bcc     @sent
        cmp     #NOT_READY
        bne     @failed
        rts                             ; again next time
@sent:
        dec     left
        bne     @byte
        rts
@all:
        jsr     unlisten
        lda     #IO_OK
        jmp     finish
@failed:
        jmp     fail

; ------------------------------------------------------------------------
; Tells whether RQ_ACTUAL has reached RQ_LENGTH.
;
; @return C  set when it has
; ------------------------------------------------------------------------
sent_all:
        ldy     #RQ_ACTUAL + 1
        lda     (r0),y
        ldy     #RQ_LENGTH + 1
        cmp     (r0),y
        bne     @differ
        ldy     #RQ_ACTUAL
        lda     (r0),y
        ldy     #RQ_LENGTH
        cmp     (r0),y
@differ:
        rts

; ------------------------------------------------------------------------
; Points r1 at RQ_DATA + RQ_ACTUAL, and counts the byte in RQ_ACTUAL.
; ------------------------------------------------------------------------
next_place:
        ldy     #RQ_DATA
        lda     (r0),y
        ldy     #RQ_ACTUAL
        clc
        adc     (r0),y
        sta     r1
        ldy     #RQ_DATA + 1
        lda     (r0),y
        ldy     #RQ_ACTUAL + 1
        adc     (r0),y
        sta     r1+1
        ldy     #RQ_ACTUAL
        lda     (r0),y
        clc
        adc     #1
        sta     (r0),y
        iny
        lda     (r0),y
        adc     #0
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Stores byte as the next byte read.
; ------------------------------------------------------------------------
store_next:
        jsr     next_place
        lda     byte
        ldy     #0
        sta     (r1),y
        rts

; ------------------------------------------------------------------------
; Sends the next byte to write, with EOI when it is the last. A drive
; still busy with the last command may take a while to listen (hold
; DATA): until it does the byte waits in byte (pending) for the next
; call. Then the C64 says it is ready to send (CLK let go) and waits,
; interrupts off, for the drive to be ready for data.
;
; @return C  clear when it was sent; else A is NOT_READY or the error
; ------------------------------------------------------------------------
send_next:
        lda     pending
        bne     @listening
        jsr     next_place
        ldy     #0
        lda     (r1),y
        sta     byte
        jsr     sent_all
        lda     #0
        rol
        sta     eoi
        inc     pending
        lda     ticks
        sta     waited

@listening:
        jsr     bus
        bcc     @send
        jsr     out_of_patience
        bcs     @no_device
        lda     #NOT_READY
        rts
@send:
        lda     #0
        sta     pending
        php
        sei
        jsr     send_byte
        tax
        pla
        and     #%00000100              ; the I flag as it was
        bne     @off
        cli
@off:
        txa
        cmp     #IO_OK + 1              ; C set when not IO_OK
        rts
@no_device:
        lda     #IO_NO_DEVICE
        rts

; ------------------------------------------------------------------------
; Tells whether the other side has kept the bus waiting for PATIENCE
; ticks since waited.
;
; @return C  set when it has
; ------------------------------------------------------------------------
out_of_patience:
        lda     ticks
        sec
        sbc     waited
        cmp     #PATIENCE
        rts

; ------------------------------------------------------------------------
; Ends the request with an error after the bus failed: lets the lines go.
;
; @param A  the error
; ------------------------------------------------------------------------
fail:
        pha
        jsr     release
        pla
        ; fall through

; ------------------------------------------------------------------------
; Ends the request being worked on and replies.
;
; @param A  its error
; ------------------------------------------------------------------------
finish:
        pha
        jsr     current_r0
        pla
        ldy     #RQ_ERROR
        sta     (r0),y
        lda     #0
        sta     current + 1
        lda     r0
        ldx     r0+1
        jmp     io_reply

; ------------------------------------------------------------------------
; Points r0 at the request being worked on.
; ------------------------------------------------------------------------
current_r0:
        lda     current
        sta     r0
        lda     current + 1
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; Makes the device listener on the unit (LISTEN, then the secondary
; address with ATN).
;
; @param A  SA_ and the unit is added
; @return C  set when it does not answer (A: the error)
; ------------------------------------------------------------------------
listen:
        ora     secondary
        pha
        lda     device
        ora     #LISTEN
        jsr     under_atn
        bcs     @pull
        pla
        jsr     under_atn
        bcs     @done
        jsr     atn_off
        clc
@done:
        rts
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
        ora     secondary
        pha
        lda     device
        ora     #TALK
        jsr     under_atn
        bcs     @pull
        pla
        jsr     under_atn
        bcs     @done

        ; Turned round.
        php
        sei
        jsr     data_low
        jsr     atn_off
        jsr     clk_high
        lda     #CLK_IN
        ldx     #0
        jsr     wait_line
        lda     #IO_NO_DEVICE
        bcs     @failed
        plp
        clc
@done:
        rts
@failed:
        plp
        sec
        rts
@pull:
        tax
        pla
        txa
        rts

; ------------------------------------------------------------------------
; Ends listening: UNLISTEN, then all lines let go.
; ------------------------------------------------------------------------
unlisten:
        lda     #UNLISTEN
        jsr     under_atn
        jmp     release

; ------------------------------------------------------------------------
; Ends talking: the C64 takes CLK, UNTALK, then all lines let go.
; ------------------------------------------------------------------------
untalk:
        jsr     clk_low
        lda     #UNTALK
        jsr     under_atn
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
        jmp     data_high

; ------------------------------------------------------------------------
; Sends a byte with ATN: every device listens, and must answer by pulling
; DATA within a millisecond. ATN stays asserted.
;
; @param A  the byte
; @return C  set when no device answers (A: the error), else A = IO_OK
; ------------------------------------------------------------------------
under_atn:
        sta     byte
        php
        sei
        jsr     data_high
        jsr     atn_on
        jsr     clk_low
        lda     #ONE_MS
        jsr     start_timer
@wait:
        jsr     expired
        beq     @wait
        lda     #0
        sta     eoi
        jsr     send_byte
        tax
        pla
        and     #%00000100
        bne     @off
        cli
@off:
        txa
        cmp     #IO_OK + 1
        rts

; ------------------------------------------------------------------------
; Sends byte (with EOI when eoi is 1) to the listening devices, as
; talker, holding CLK, waiting for them to be ready. Interrupts must be
; off. Changes X and Y.
;
; @return A  IO_OK, IO_NO_DEVICE or IO_TIMEOUT
; ------------------------------------------------------------------------
send_byte:
        ; Someone listening holds DATA.
        jsr     bus
        bcs     @no_device

        ; Ready to send; the listener lets DATA go when ready for data.
        jsr     clk_high
        lda     #DATA_IN
        tax
        jsr     wait_line
        bcs     @timeout
        lda     eoi
        beq     @bits

        ; EOI: not starting; the listener pulls DATA and lets it go.
        lda     #DATA_IN
        ldx     #0
        jsr     wait_line
        bcs     @timeout
        lda     #DATA_IN
        tax
        jsr     wait_line
        bcs     @timeout

@bits:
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

        ; The listener pulls DATA when it has the byte.
        lda     #DATA_IN
        ldx     #0
        jsr     wait_line
        bcs     @timeout
        lda     #IO_OK
        rts
@no_device:
        lda     #IO_NO_DEVICE
        rts
@timeout:
        lda     #IO_TIMEOUT
        rts

; ------------------------------------------------------------------------
; Receives a byte from the talking device, as listener, if it is ready to
; send (CLK let go); else returns at once. Interrupts are off within the
; byte only.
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
@start:
        jsr     bus
        bpl     @bits
        jsr     expired
        beq     @start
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
        ldx     #8
@high:
        lda     CIA2_PRA
        cmp     CIA2_PRA
        bne     @high
        asl                             ; DATA into C, CLK into N
        bpl     @high
        ror     byte
@low:
        lda     CIA2_PRA
        cmp     CIA2_PRA
        bne     @low
        asl
        bmi     @low
        dex
        bne     @high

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
wait_line:
        sta     mask
        stx     want
        lda     #<WAIT_MS
        sta     count
        lda     #>WAIT_MS
        sta     count + 1
@millisecond:
        lda     #ONE_MS
        jsr     start_timer
@poll:
        lda     CIA2_PRA
        cmp     CIA2_PRA
        bne     @poll
        and     mask
        cmp     want
        beq     @came
        jsr     expired
        beq     @poll
        lda     count
        bne     @low
        dec     count + 1
@low:
        dec     count
        lda     count
        ora     count + 1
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
; Starts CIA 1's timer B for a number of 256-cycle steps.
;
; @param A  the steps
; ------------------------------------------------------------------------
start_timer:
        sta     TIMER_B_HIGH
        lda     #0
        sta     TIMER_B_LOW
        lda     #ONE_SHOT
        sta     TIMER_B_CONTROL
        lda     CIA1_ICR                ; clears what was pending
        rts

; ------------------------------------------------------------------------
; Tells whether the timer ran out.
;
; @return Z  clear when it has
; ------------------------------------------------------------------------
expired:
        lda     CIA1_ICR
        and     #TIMER_B_DONE
        rts

; ------------------------------------------------------------------------
; Pull or let go of a line. Each keeps X and Y.
; ------------------------------------------------------------------------
atn_on:
        lda     CIA2_PRA
        ora     #ATN_OUT
        sta     CIA2_PRA
        rts
atn_off:
        lda     CIA2_PRA
        and     #<~ATN_OUT
        sta     CIA2_PRA
        rts
clk_low:
        lda     CIA2_PRA
        ora     #CLK_OUT
        sta     CIA2_PRA
        rts
clk_high:
        lda     CIA2_PRA
        and     #<~CLK_OUT
        sta     CIA2_PRA
        rts
data_low:
        lda     CIA2_PRA
        ora     #DATA_OUT
        sta     CIA2_PRA
        rts
data_high:
        lda     CIA2_PRA
        and     #<~DATA_OUT
        sta     CIA2_PRA
        rts
