; The standard serial bus (docs/plan.md, "Step 7d"): IEC, the storage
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
; waits for the drive, which may open a file or store a sector meanwhile
; (up to a few seconds), but with interrupts on, so the pointer moves on
; (see send_byte); the same goes for the bytes under ATN, which a busy
; drive takes only when it is done.
;
; A file opened with UNIT_FAST (the system's loader does, for programs)
; is read fast from a drive that runs a 1541's DOS: the boot loader's
; drive program (ext/fastdrive.inc) is written into the drive and sends
; it two bits at a time, a block a piece (see "Reading fast" below).

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "request.inc"
        .include "fast1541.inc"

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

KEEP_BITS       = %00000111     ; CIA2_PRA: the VIC-II's bank, RS-232's output

; The pointer sprite's lines, for byte_in: from SPRITE_BEFORE lines before
; its first, SPRITE_LINES in all, the VIC-II may take cycles in the next
; three.
SPRITE_BEFORE   = 3
SPRITE_LINES    = 25

; The VIC-II compares only the line's low 8 bits with a sprite's, so one
; above LOW_COPY is fetched a second time from line 256 on, past the last
; of PAL's 312 lines into the first LOW_COPY_LINES of the next frame.
LOW_COPY        = 312 - 256
LOW_COPY_LINES  = 20

; The file read fast: its state, and what a drive is.
F_MORE          = 0
F_ENDED         = 1
F_FAILED        = 2
DOS_1541        = 1             ; dos_kind: runs a 1541's DOS
DOS_OTHER       = 2             ; does not (0: not asked yet)

PIECE           = 8             ; bytes a piece
PLACES_SIZE     = 6             ; d_first, d_count, d_upload and d_at
WAIT_MS         = 10000         ; a drive that is not ready this long has failed
PATIENCE        = 250           ; ticks the other side may take to get ready
NOT_READY       = $FF           ; receive_byte and send_next: not yet

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 0, 0, start, 0, 0, take_request, work, 0, 0, "IEC"

        .segment "BSS"

first:      .res 2              ; the requests waiting, a queue: the oldest
last:       .res 2              ; and the newest (io_queue)
current:    .res 2              ; the request being worked on, or 0
state:      .res 1              ; 0 before its device was called
device:     .res 1
secondary:  .res 1
taking:     .res 1              ; start's: the drive it looks at
byte:       .res 1              ; the byte being sent or received
eoi:        .res 1              ; 1: the last byte
left:       .res 1              ; bytes left in this piece
waited:     .res 1              ; ticks when the other side was last ready
pending:    .res 1              ; 1: send_next's byte waits for a listener
mask:       .res 1              ; wait_line's
want:       .res 1
count:      .res 2

fast_device: .res 1             ; the drive a file is read fast from, or 0
resident:   .res 1              ; the drive the program is still in, or 0
fast_unit:  .res 1              ; and its unit
f_unit_new: .res 1              ; do_fast_open's request's unit
f_state:    .res 1              ; F_MORE while the drive sends blocks
f_buf:      .res 2              ; the block read (256 bytes of the system's)
f_count:    .res 1              ; its bytes
f_pos:      .res 1              ; the next one to give
f_got:      .res 1              ; read_block's
f_ready:    .res 1              ; CIA2_PRA with DATA let go
f_busy:     .res 1              ; and pulled
dos_kind:   .res 8              ; devices 8 to 15: DOS_ or 0
kind_at:    .res 1
m_at:       .res 2              ; upload's: where the next chunk goes
cmd_buf:    .res 6 + CHUNK      ; a memory command: "M-", R/W/E, address,
cmd_len:    .res 1              ; count, data
cmd_at:     .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Takes a drive: nothing to do, the bus serves them all.
;
; @param A  the device
; @return C  clear
; ------------------------------------------------------------------------
; ------------------------------------------------------------------------
; Takes every drive on the bus that answered at start and is not taken
; (its priority is low: one that knows a drive better takes it first).
;
; @return C  clear
; ------------------------------------------------------------------------
start:
        lda     #8
        sta     taking
@drive:
        lda     taking
        jsr     device_message
        bcs     @next                   ; it did not answer
        lda     taking
        jsr     device_take
@next:
        inc     taking
        lda     taking
        cmp     #16
        bcc     @drive
        clc
        rts

; ------------------------------------------------------------------------
; Takes a request (its begin_io): it waits its turn behind the others.
;
; @param A  the request, low byte (X high byte)
; ------------------------------------------------------------------------
take_request:
        ldy     #<first
        sty     r1
        ldy     #>first
        sty     r1+1
        jmp     io_queue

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
        jsr     check_fast
        jsr     check_resident
        jsr     current_r0
        ldy     #RQ_COMMAND
        lda     (r0),y
        cmp     #IO_OPEN
        beq     @open
        cmp     #IO_READ
        beq     @read
        cmp     #IO_WRITE
        bne     @not_write
        jmp     do_write
@not_write:
        cmp     #IO_CLOSE
        beq     @close
        lda     #IO_BAD_COMMAND
        jmp     finish
@done:
        rts

@open:
        ldy     #RQ_UNIT
        lda     (r0),y
        and     #UNIT_FAST
        beq     @usual_open
        jmp     do_fast_open
@usual_open:
        jmp     open_named
@read:
        jsr     for_fast
        bne     @usual_read
        jmp     fast_read
@usual_read:
        jmp     do_read
@close:
        jsr     forget_places
        jsr     for_fast
        bne     do_close
        jmp     fast_close

; ------------------------------------------------------------------------
; IO_OPEN: the name to the unit, all at once (it is short). Only a file
; read fast is read from a place on.
; ------------------------------------------------------------------------
open_named:
        ldy     #RQ_UNIT
        lda     (r0),y
        and     #UNIT_PLACE | UNIT_AT
        beq     do_open
        lda     #IO_BAD_COMMAND
        jmp     finish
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
; call. Then send_byte waits for the drive to be ready for data.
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
        jsr     send_byte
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
        ldx     #LISTEN
        jsr     address
        bcs     @done
        jsr     atn_off
        clc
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
        lda     #ONE_MS
        jsr     start_timer
@turned:
        lda     CIA2_PRA
        and     #CLK_IN
        beq     @talking
        jsr     expired
        beq     @turned
@talking:
        plp
        clc
@done:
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
        plp
        lda     #ONE_MS
        jsr     start_timer
@wait:
        jsr     expired
        beq     @wait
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
; @return A  IO_OK, IO_NO_DEVICE or IO_TIMEOUT
; ------------------------------------------------------------------------
send_byte:
        ; Someone listening holds DATA.
        jsr     bus
        bcs     @no_device
        php                             ; the I flag, for between the tries
        lda     eoi
        bne     @last

        lda     #<READY_TRIES
        sta     count
        lda     #>READY_TRIES
        sta     count + 1
@try:
        sei
        jsr     bus
        bcs     @bits                   ; answered the last try after all
        jsr     clk_high
        ldx     #READY_POLLS
@poll:
        lda     CIA2_PRA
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
        lda     count
        bne     @low
        dec     count + 1
@low:
        dec     count
        lda     count
        ora     count + 1
        bne     @try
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
        tax
        jsr     wait_line
        bcs     @late

        ; EOI: not starting; the listener answers by pulling DATA for a
        ; moment (some 60 microseconds, about 250 after it was ready).
        ; A poll a bad line or an interrupt holds up can miss so short a
        ; pulse: one not seen within a millisecond was missed, and the
        ; listener already waits for the bits. (Waiting for it then lost
        ; the byte now and then: a name or a command cut short.)
        lda     #ONE_MS
        jsr     start_timer
@answer:
        lda     CIA2_PRA
        bpl     @answered               ; DATA pulled
        jsr     expired
        beq     @answer
        bne     @bits
@answered:
        lda     #DATA_IN
        tax
        jsr     wait_line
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

        ; The listener pulls DATA when it has the byte, and holds it.
        plp
        lda     #DATA_IN
        ldx     #0
        jsr     wait_line
        bcs     @timeout
        lda     #IO_OK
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
        rts

; ------------------------------------------------------------------------
; Tells whether the timer ran out: a one-shot timer stops then, clearing
; its start bit. Not by its flag in CIA1_ICR: a read in the very cycle it
; runs out gives 0 and clears the flag, so a loop polling it could wait
; for ever (as it did once, loading a program).
;
; @return Z  clear when it has
; ------------------------------------------------------------------------
expired:
        lda     TIMER_B_CONTROL
        and     #TIMER_RUNNING
        eor     #TIMER_RUNNING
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

; ------------------------------------------------------------------------
; Reading fast (UNIT_FAST, sdk/request.inc): the boot loader's protocol
; (boot/fast.s), with the system running. The drive program is written
; into the drive and started for each file; a block is read in each
; piece of work. Interrupts are off only for a byte and its handshake,
; and a byte waits for a moment when the VIC-II takes no cycles: neither
; a bad line nor the pointer sprite's lines.
; ------------------------------------------------------------------------

; ------------------------------------------------------------------------
; IO_OPEN with UNIT_FAST: on a drive that runs a 1541's DOS, the program
; written in and started, and the first block read (so a file that is
; not there is known at once); on any other, or when the program does
; not start, the usual IO_OPEN, UNIT_FAST taken away.
; ------------------------------------------------------------------------
do_fast_open:
        jsr     asks_places
        and     #UNIT_PLACE
        beq     @somewhere
        ldy     #RQ_PLACE
        lda     (r0),y
        bne     @somewhere
        jmp     open_named              ; no place: refused
@somewhere:
        lda     secondary
        sta     f_unit_new
        lda     #15                     ; the commands go to channel 15
        sta     secondary
        jsr     is_1541
        bcs     usual_open
        lda     #0
        ldx     #1
        ldy     #OWNER_SYSTEM
        jsr     mem_new_block
        bcs     usual_open
        sta     f_buf
        stx     f_buf + 1
        jsr     start_program
        bcs     @lost

        ; Started: the first block.
        lda     device
        sta     fast_device
        lda     f_unit_new
        sta     fast_unit
        lda     #F_MORE
        sta     f_state
        jsr     read_block
        lda     f_state
        cmp     #F_FAILED
        beq     @not_there
        lda     #IO_OK
        jmp     finish
@not_there:
        jsr     fast_done
        lda     #IO_NO_FILE
        jmp     finish

@lost:
        ; The drive did not take the program: the usual way, from now on.
        lda     #0
        sta     resident
        jsr     release
        jsr     give_buffer
        lda     device
        sec
        sbc     #8
        tax
        lda     #DOS_OTHER
        sta     dos_kind,x
        ; fall through

; ------------------------------------------------------------------------
; Opens the file the usual way, UNIT_FAST taken away from the request.
; ------------------------------------------------------------------------
usual_open:
        lda     f_unit_new
        sta     secondary
        jsr     current_r0
        ldy     #RQ_UNIT
        lda     (r0),y
        and     #<~UNIT_FAST
        sta     (r0),y
        jmp     open_named

; ------------------------------------------------------------------------
; Tells whether the device runs a 1541's DOS: asked once (M-R), then
; kept.
;
; @return C  clear when it does
; ------------------------------------------------------------------------
is_1541:
        lda     device
        sec
        sbc     #8
        cmp     #8
        bcs     @done                   ; not a drive: 8 to 15
        sta     kind_at
        tax
        lda     dos_kind,x
        bne     @known
        jsr     ask_version
        lda     #DOS_1541
        bcc     @keep
        lda     #DOS_OTHER
@keep:
        ldx     kind_at
        sta     dos_kind,x
@known:
        cmp     #DOS_OTHER              ; C clear for DOS_1541
@done:
        rts

; ------------------------------------------------------------------------
; Reads DOS_TEXT from the drive's memory (M-R) and compares it.
;
; @return C  clear when it is a 1541's
; ------------------------------------------------------------------------
ask_version:
        lda     #DOS_TEXT_SIZE
        ldx     #<DOS_TEXT
        ldy     #>DOS_TEXT
        jsr     read_memory
        bcs     @done
        ldx     #DOS_TEXT_SIZE - 1
@compare:
        lda     cmd_buf,x
        cmp     dos_text,x
        bne     @differ
        dex
        bpl     @compare
        clc
        rts
@differ:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Reads some of the drive's memory (M-R) into cmd_buf. The unit must be 15.
;
; @param A  how many bytes
; @param X  the address, low byte (Y high byte)
; @return C  set when they did not come
; ------------------------------------------------------------------------
read_memory:
        sta     cmd_buf + 5
        sta     left
        lda     #'R'
        jsr     memory_head
        lda     #6
        jsr     send_command
        bcs     @done
        lda     #SA_DATA
        jsr     talk
        bcs     @done
        ; All of it read (a drive left with some of it unread may not
        ; talk on its other channels).
        ldx     #0
@byte:
        stx     cmd_at
        jsr     get_byte
        bcs     @other
        ldx     cmd_at
        sta     cmd_buf,x
        inx
        cpx     left
        bne     @byte
        jsr     untalk
        clc
        rts
@other:
        jsr     untalk
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Receives a byte from the talking device, waiting up to PATIENCE ticks
; for it.
;
; @return C  clear with the byte in A; set when none came
; ------------------------------------------------------------------------
get_byte:
        lda     ticks
        sta     waited
@try:
        jsr     receive_byte
        bcc     @done
        cmp     #NOT_READY
        bne     @failed
        jsr     out_of_patience
        bcc     @try
@failed:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Writes the drive program into the drive, the file's name (or place) and
; the blocks to pass over into it, and starts it.
;
; @return C  set when the drive did not take it, or did not start it
; ------------------------------------------------------------------------
start_program:
        lda     resident
        cmp     device
        beq     @name                   ; still there
        jsr     upload
        bcs     @done
        lda     device
        sta     resident
@name:

        ; The name, as the directory has it: up to a comma, padded.
        lda     #'W'
        ldx     #<d_name
        ldy     #>d_name
        jsr     memory_head
        lda     #NAME_SIZE + 1          ; and d_skip
        sta     cmd_buf + 5
        jsr     current_r0
        jsr     copy_name
        lda     #6 + NAME_SIZE + 1
        jsr     send_command
        bcs     @done

        lda     #'E'
        ldx     #<D_CODE
        ldy     #>D_CODE
        jsr     memory_head
        lda     #5
        jsr     send_command
        bcs     @done
        jmp     wait_start
@done:
        rts

; ------------------------------------------------------------------------
; Copies the request's name into cmd_buf after an M-W's head: up to its
; first comma or its end, padded with NAME_PAD as the directory pads it;
; or 0 and its place. After it the blocks to pass over.
; ------------------------------------------------------------------------
copy_name:
        ldx     #0
        ldy     #RQ_UNIT
        lda     (r0),y
        and     #UNIT_PLACE | UNIT_AT
        beq     @named
        cmp     #UNIT_AT
        beq     @at

        stx     cmd_buf + 6
        ldy     #RQ_PLACE
@place:
        lda     (r0),y
        sta     cmd_buf + 7 - RQ_PLACE,y
        iny
        cpy     #RQ_PLACE + PLACE_SIZE
        bne     @place
        ldy     #RQ_SKIP
        lda     (r0),y
        sta     cmd_buf + 6 + NAME_SIZE
        rts
@at:
        ldy     #RQ_BLOCK
        lda     (r0),y
        tax
@named:
        stx     cmd_buf + 6 + NAME_SIZE
        ldy     #RQ_DATA
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1 + 1
        ldy     #RQ_LENGTH
        lda     (r0),y
        sta     cmd_len
        ldy     #0
@char:
        cpy     cmd_len
        bcs     @pad
        lda     (r1),y
        cmp     #','
        beq     @pad
        sta     cmd_buf + 6,y
        iny
        cpy     #NAME_SIZE
        bne     @char
        rts
@pad:
        lda     #NAME_PAD
        sta     cmd_buf + 6,y
        iny
        cpy     #NAME_SIZE
        bne     @pad
        rts

; ------------------------------------------------------------------------
; Writes the drive program into the drive at D_CODE, CHUNK bytes to an
; M-W, with a new d_upload: it starts counting disks again, so the places
; told before no longer hold.
;
; @return C  set when the drive did not take it
; ------------------------------------------------------------------------
upload:
        inc     drive_image + (d_upload - d_start)
        lda     #<drive_image
        sta     r1
        lda     #>drive_image
        sta     r1 + 1
        lda     #<D_CODE
        sta     m_at
        lda     #>D_CODE
        sta     m_at + 1
@chunk:
        lda     #'W'
        ldx     m_at
        ldy     m_at + 1
        jsr     memory_head
        lda     #CHUNK
        sta     cmd_buf + 5
        ldy     #0
@copy:
        lda     (r1),y
        sta     cmd_buf + 6,y
        iny
        cpy     #CHUNK
        bne     @copy
        lda     #6 + CHUNK
        jsr     send_command
        bcs     @done

        ; On to the next chunk, until the program is in.
        lda     r1
        clc
        adc     #CHUNK
        sta     r1
        bcc     @at
        inc     r1 + 1
@at:
        lda     m_at
        clc
        adc     #CHUNK
        sta     m_at
        bcc     @more
        inc     m_at + 1
@more:
        cmp     #<(D_CODE + DRIVE_SIZE)
        lda     m_at + 1
        sbc     #>(D_CODE + DRIVE_SIZE)
        bcc     @chunk
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Starts a memory command in cmd_buf: "M-", its letter, an address.
;
; @param A  the letter: R, W or E
; @param X  the address, low byte (Y high byte)
; ------------------------------------------------------------------------
memory_head:
        sta     cmd_buf + 2
        stx     cmd_buf + 3
        sty     cmd_buf + 4
        lda     #'M'
        sta     cmd_buf
        lda     #'-'
        sta     cmd_buf + 1
        rts

; ------------------------------------------------------------------------
; Sends the command in cmd_buf to the drive's command channel, the last
; byte with EOI.
;
; @param A  its length
; @return C  set when the drive did not take it
; ------------------------------------------------------------------------
send_command:
        sta     cmd_len
        lda     #SA_DATA
        jsr     listen
        bcs     @done
        ldx     #0
@byte:
        lda     cmd_buf,x
        sta     byte
        inx
        stx     cmd_at
        ldy     #0
        cpx     cmd_len
        bne     @eoi
        iny
@eoi:
        sty     eoi
        jsr     send_byte
        cmp     #IO_OK + 1
        bcs     @failed
        ldx     cmd_at
        cpx     cmd_len
        bne     @byte
        jsr     unlisten
        clc
@done:
        rts
@failed:
        jsr     release
        sec
        rts

; ------------------------------------------------------------------------
; Waits for the drive program to start: the C64 holds DATA (busy), the
; program holds CLK once it runs. Keeps the lines' values for read_block
; and the bad lines' scroll for byte_in.
;
; @return C  set when it did not start
; ------------------------------------------------------------------------
wait_start:
        lda     CIA2_PRA
        and     #KEEP_BITS
        sta     f_ready
        sta     cmd_at
        lsr
        lsr
        eor     cmd_at
        sta     bi_fix + 1              ; what the other bits add to a byte
        lda     f_ready
        ora     #DATA_OUT
        sta     f_busy
        lda     VIC_CTRL1
        and     #%00000111
        sec
        adc     #0
        sta     bi_scroll + 1

        lda     f_busy
        sta     CIA2_PRA
        lda     #CLK_IN
        ldx     #0
        jsr     wait_line
        bcc     @done
        lda     f_ready
        sta     CIA2_PRA
@done:
        rts

; ------------------------------------------------------------------------
; Reads the next block into the buffer: its count, then its bytes. When
; the count says the file ended, or failed, the drive has gone back to
; its DOS, and DATA is let go.
; ------------------------------------------------------------------------
read_block:
        lda     #0
        sta     f_pos
        sta     f_count

        ; The drive asks whether to go on, once it has the block: yes.
        lda     #CLK_IN
        tax
        jsr     wait_line
        bcs     @failed
        ldx     f_ready
        ldy     f_busy
        php
        sei
        stx     CIA2_PRA
@heard:
        bit     CIA2_PRA
        bvs     @heard                  ; CLK let go: not yet seen
        sty     CIA2_PRA
        plp

        jsr     byte_in
        sta     f_count
        beq     @ended
        cmp     #255
        beq     @failed
        lda     f_buf
        sta     @store + 1
        lda     f_buf + 1
        sta     @store + 2
        lda     #0
        sta     f_got
@byte:
        jsr     byte_in
@store:
        sta     $FFFF
        inc     @store + 1
        bne     @count
        inc     @store + 2
@count:
        inc     f_got
        lda     f_got
        cmp     f_count
        bne     @byte
        rts

@failed:
        lda     #0
        sta     f_count
        lda     #F_FAILED
        .byte   $2C                     ; bit $xxxx: skips the next lda
@ended:
        lda     #F_ENDED
        sta     f_state
        lda     f_ready
        sta     CIA2_PRA
        rts

; ------------------------------------------------------------------------
; Reads a byte from the drive: waits for it to be ready, then, with
; interrupts off, for a raster line where the VIC-II takes no cycles in
; the next three (no bad line: m 5 to 7 from the scroll + 1; not the
; pointer sprite's lines, nor the few before them); lets DATA go, reads
; the four pairs and holds DATA again.
;
; The interrupt may move the sprite while it is drawn: the VIC-II goes on
; at the old lines, which its register no longer tells. So once it has
; moved, this first waits for longer than a sprite's 21 lines. Near the
; top it is fetched in the frame's first lines too (LOW_COPY).
;
; @param X  CIA2_PRA with DATA let go
; @param Y  and pulled
; @return A  the byte
; ------------------------------------------------------------------------
byte_in:
        bit     CIA2_PRA
        bvc     byte_in                 ; CLK held: the drive is busy
bi_line:
        sei
        lda     VIC_SPR0_Y
bi_seen:
        cmp     #0                      ; where it was, written below
        bne     bi_moved
        lda     VIC_RASTER
        sec
        sbc     VIC_SPR0_Y
        clc
        adc     #SPRITE_BEFORE
        cmp     #SPRITE_LINES
        bcc     bi_later
        lda     VIC_RASTER              ; after the sprite's lines: from the
bi_low:                                 ; last line to line 0 one refuses
        cmp     #0                      ; LOW_COPY_LINES near the top, else 0
        bcc     bi_later
        lda     VIC_RASTER
        sec
bi_scroll:
        sbc     #0
        and     #%00000111
        cmp     #5
        bcs     bi_later

        stx     CIA2_PRA                ; ready
        DELAY   FIRST_PAIR
        lda     CIA2_PRA                ; bits 0 and 1 in 6 and 7
        lsr
        lsr
        DELAY   4
        eor     CIA2_PRA                ; bits 2 and 3
        lsr
        lsr
        DELAY   4
        eor     CIA2_PRA                ; bits 4 and 5
        lsr
        lsr
        DELAY   4
        eor     CIA2_PRA                ; bits 6 and 7
        sty     CIA2_PRA                ; not ready
bi_fix:
        eor     #0                      ; the other bits read, undone
        cli
        rts
bi_later:
        cli
        jmp     bi_line
bi_moved:
        sta     bi_seen + 1
        cli
        cmp     #LOW_COPY
        lda     #0
        bcs     @low
        lda     #LOW_COPY_LINES
@low:
        sta     bi_low + 1
        lda     #0
        sec
@wait:
        bit     $00                     ; 256 times 8 cycles: 31 lines or more
        sbc     #1
        bne     @wait
        beq     bi_line                 ; always

; ------------------------------------------------------------------------
; IO_READ on the file read fast: what is left of the block, then the
; next block in the next piece of work.
; ------------------------------------------------------------------------
fast_read:
        jsr     current_r0
        ldx     f_pos
        cpx     f_count
        bcc     @copy
        lda     f_state
        bne     @over
        jmp     read_block              ; the rest next time
@over:
        cmp     #F_ENDED
        beq     @end
        lda     #IO_TIMEOUT
        jmp     finish
@end:
        lda     #IO_END
        jmp     finish

@copy:
        lda     f_buf
        sta     r2
        lda     f_buf + 1
        sta     r2 + 1
@byte:
        jsr     sent_all
        bcs     @full
        jsr     next_place
        ldy     f_pos
        lda     (r2),y
        ldy     #0
        sta     (r1),y
        inc     f_pos
        lda     f_pos
        cmp     f_count
        bne     @byte
        ; The block used up: the next one only when more is asked for, so
        ; that a close tells its place as the one after (tell_places).
        jsr     sent_all
        bcs     @full
        rts
@full:
        lda     #IO_OK
        jmp     finish

; ------------------------------------------------------------------------
; IO_CLOSE on the file read fast: the drive is told to stop, if it has
; not finished.
; ------------------------------------------------------------------------
fast_close:
        lda     f_state
        pha
        bne     @closed
        jsr     stop_fast
@closed:
        pla
        cmp     #F_FAILED
        beq     @told
        jsr     tell_places
@told:
        jsr     fast_done
        lda     #IO_OK
        jmp     finish

; ------------------------------------------------------------------------
; Gives an IO_CLOSE with UNIT_PLACE or UNIT_AT the place it asks for, as
; the drive program left it; it stays 0 when that is no longer in the
; drive.
; ------------------------------------------------------------------------
tell_places:
        jsr     asks_places
        beq     @done
        lda     resident
        cmp     device
        bne     @done
        lda     #15
        sta     secondary
        lda     #PLACES_SIZE
        ldx     #<d_first
        ldy     #>d_first
        jsr     read_memory
        bcs     @done
        .assert d_count = d_first + 2 && d_upload = d_count + 1 && d_at = d_upload + 1, error, "the places are read as one"
        jsr     asks_places
        cmp     #UNIT_AT
        bne     @first
        lda     cmd_buf + 4             ; d_at in d_first's place
        ldx     cmd_buf + 5
        sta     cmd_buf
        stx     cmd_buf + 1
@first:
        lda     cmd_buf
        beq     @done
        ldy     #RQ_PLACE
@byte:
        lda     cmd_buf - RQ_PLACE,y
        sta     (r0),y
        iny
        cpy     #RQ_PLACE + PLACE_SIZE
        bne     @byte
@done:
        rts

; ------------------------------------------------------------------------
; Makes the place an IO_CLOSE asks for 0: not known.
; ------------------------------------------------------------------------
forget_places:
        jsr     asks_places
        beq     @done
        lda     #0
        ldy     #RQ_PLACE + PLACE_SIZE - 1
@byte:
        sta     (r0),y
        dey
        cpy     #RQ_PLACE
        bcs     @byte
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the request has UNIT_PLACE or UNIT_AT.
;
; @return A  them, Z set when it has neither; r0 the request
; ------------------------------------------------------------------------
asks_places:
        jsr     current_r0
        ldy     #RQ_UNIT
        lda     (r0),y
        and     #UNIT_PLACE | UNIT_AT
        rts

; ------------------------------------------------------------------------
; Stops a file being read fast when a request comes that is not for it:
; its reads fail from then on.
; ------------------------------------------------------------------------
check_fast:
        lda     fast_device
        beq     @done
        lda     f_state
        bne     @done                   ; the drive is back in its DOS
        jsr     for_fast
        beq     @done
        jmp     stop_fast
@done:
        rts

; ------------------------------------------------------------------------
; Forgets that the drive program is in a drive when a request comes for
; that drive that is neither a file read fast nor one to be: the DOS
; may then use the buffers the program sits in. Between an application
; and its widgets nothing else asks the drive, so it is written once.
; ------------------------------------------------------------------------
check_resident:
        lda     resident
        cmp     device
        bne     @done
        jsr     for_fast
        beq     @done
        jsr     current_r0
        ldy     #RQ_COMMAND
        lda     (r0),y
        cmp     #IO_OPEN
        bne     @forget
        ldy     #RQ_UNIT
        lda     (r0),y
        and     #UNIT_FAST
        bne     @done
@forget:
        lda     #0
        sta     resident
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the request worked on is for the file read fast.
;
; @return Z  set when it is
; ------------------------------------------------------------------------
for_fast:
        lda     fast_device
        beq     @no
        cmp     device
        bne     @done
        lda     fast_unit
        cmp     secondary
@done:
        rts
@no:
        lda     #1                      ; Z clear
        rts

; ------------------------------------------------------------------------
; Stops the drive in the middle of a file: ATN while DATA is still held,
; which the drive sees when it asks about the next block and goes back
; to its DOS, then UNLISTEN under it.
; ------------------------------------------------------------------------
stop_fast:
        lda     f_busy
        ora     #ATN_OUT
        sta     CIA2_PRA
        jsr     unlisten
        lda     #F_FAILED
        sta     f_state
        lda     #0
        sta     f_count
        sta     f_pos
        rts

; ------------------------------------------------------------------------
; Ends reading fast: the buffer given back.
; ------------------------------------------------------------------------
fast_done:
        lda     #0
        sta     fast_device
        lda     #F_ENDED
        sta     f_state
        ; fall through

; ------------------------------------------------------------------------
; Gives the block's buffer back.
; ------------------------------------------------------------------------
give_buffer:
        lda     f_buf
        ldx     f_buf + 1
        jmp     mem_dispose_block

        .segment "RODATA"

dos_text:
        .byte   "154", '1' | $80

; The drive program (ext/fastdrive.inc, shared with the boot loader).
        .include "fastdrive.inc"
