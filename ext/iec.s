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
; each time the system is idle. Neither reading nor writing stops the
; machine for a drive that is not ready. Reading: the drive, as talker,
; waits for the C64 to be ready, and the C64 looks for a moment and comes
; back next time, for up to PATIENCE ticks. Writing, and the bytes under
; ATN: a drive may make a file or store a sector meanwhile (up to some
; seconds), and takes the next byte only when it is done; send_byte tries
; for a moment and says NOT_READY, and the work comes back to the same
; step next time (retry; state says which step). Only a file's last byte
; is waited for, and all of reading fast, where the caller waits anyway
; (patient).
;
; A file the kernel opens to write (write_file) is looked at first: a
; drive that runs out of blocks halfway leaves a file that is not closed,
; whose blocks stay taken until the disk is validated. So the drive is
; asked for its blocks free, a file that would not fit is refused before
; anything of it is sent, and no part of a file is sent that the disk
; has no block for (see "Room on the disk" below).
;
; A file opened with UNIT_FAST (the system's loader does, for programs)
; is read fast from a drive that runs a 1541's DOS (a 1571 too): the boot loader's
; drive program (ext/fastdrive.inc) is written into the drive and sends
; it two bits at a time, a block a piece (see "Reading fast" below).

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "request.inc"
        .include "bus.inc"
        .include "fast1541.inc"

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

; What a drive is.
DOS_1541        = 1             ; dos_kind: runs a 1541's DOS
DOS_OTHER       = 2             ; does not (0: not asked yet)

PIECE           = 8             ; bytes a piece
MOMENT          = 4 * ONE_MS    ; a talker's next byte is waited for this long
PLACES_SIZE     = 6             ; d_first, d_count, d_upload and d_at
PATIENCE        = 250           ; ticks the other side may take to get ready
ROUNDS          = 3             ; and so many times that, when it is busy
ROOM_NAME       = 4             ; the characters of the listing asked for
NO_FILE         = $FF           ; a name no file has
UNKNOWN         = $FF           ; kept_hi: more blocks than a drive has

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 0, 0, start, 0, 0, take_request, work, 0, 0, "IEC"

        .segment "BSS"

first:      .res 2              ; the requests, a queue: the one worked on
last:       .res 2              ; and the newest (io_queue)
was_first:  .res 2              ; drop's
state:      .res 1              ; 0 before its device was called; 1 while
                                ; bytes go; 2 when it is to be let go
result:     .res 1              ; do_read's: the request's error, for then
rounds:     .res 1              ; retry's: times PATIENCE ran out
patient:    .res 1              ; 0: send_byte comes back from a listener
                                ; that is not ready (buscode.inc)
offered:    .res 1              ; send_byte's: the byte was offered, and the
                                ; listener may have answered since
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
files:      .res 8              ; and not 0 while the kernel has a file
                                ; open there (a bit for each of its two
                                ; channels): no reading fast
kind_at:    .res 1
m_at:       .res 2              ; upload's: where the next chunk goes
cmd_buf:    .res 6 + CHUNK      ; a memory command: "M-", R/W/E, address,
cmd_len:    .res 1              ; count, data
cmd_at:     .res 1
asked:      .res 1              ; ask_room's: 1 once the listing is asked
                                ; for, for the open that is next
need:       .res 6              ; the bytes the file takes, or 0,
room        = need + 3          ; and the most one may have there
spare:      .res 3              ; remaining's
free:       .res 2              ; the drive's blocks free: the number of
                                ; the listing's last line so far
kept_lo:    .res 8              ; each device's blocks free when it was
kept_hi:    .res 8              ; asked last, less what files written
                                ; since were given; UNKNOWN
w_dev:      .res 2              ; the kernel's two channels: the drive a
                                ; file is written to there, or 0,
w_most:     .res 6              ; how long it may get, in bytes (the low
                                ; byte of each, then the next ones),
w_fb_lo:    .res 2              ; and its file block
w_fb_hi:    .res 2
line_at:    .res 1              ; where in a line the listing is: 0, 1 its
                                ; link, 2, 3 its number, 4 its text; below
                                ; 0: the load address
lines:      .res 1              ; the lines whose number was read

        .segment "DATA"

; The listing a drive is asked for before a file is written to it:
; requests of the extension's own, its open, its read and its close,
; each linked to the next, and the last to the open they are put before
; (ask_room). No one is told of them, so the links stay. The listing's
; bytes are kept nowhere (room_byte).
.macro LISTING command, length, next
        .word   0
        .byte   0, 0
        .word   0, next
        .byte   8, 0, command
        .dword  0
        .word   length, room_name
.endmacro
        .assert RQ_NEXT = 6, error, "LISTING's link"
room_open:  LISTING IO_OPEN, ROOM_NAME, room_read
room_read:  LISTING IO_READ, $FF, room_close
room_close: LISTING IO_CLOSE, 0, 0

        .segment "RODATA"

room_name:  .byte "$0:", NO_FILE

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
; @param A  the request, low byte (X high byte; 0: none, requests are
;           cancelled)
; ------------------------------------------------------------------------
take_request:
        ldy     #<first
        sty     r1
        ldy     #>first
        sty     r1+1
        cpx     #0
        beq     drop
        jmp     io_queue

; ------------------------------------------------------------------------
; Drops the requests that are cancelled: one, or those of a program that
; ends (io_drop knows which). When the one worked on goes,
; the bus is let go: a drive that was talking or listening forgets that at
; the next ATN.
;
; @param r1  first
; ------------------------------------------------------------------------
drop:
        lda     #0                      ; a listing asked for may be for an
        sta     asked                   ; open that goes: asked for anew
        lda     first
        sta     was_first
        lda     first + 1
        sta     was_first + 1
        jsr     io_drop
        lda     first
        cmp     was_first
        bne     @gone
        lda     first + 1
        cmp     was_first + 1
        beq     @done
@gone:
        lda     #0
        sta     state
        sta     pending
        sta     offered
        sta     rounds
        lda     fast_device
        beq     @release
        jmp     fast_drop               ; its drive must be told
@release:
        jmp     release
@done:
        rts

; ------------------------------------------------------------------------
; Does a piece of the work (its idle): of the queue's first request.
; ------------------------------------------------------------------------
work:
        lda     first + 1
        beq     @done
        lda     #0                      ; until a file is read fast
        sta     patient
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
        jmp     write_part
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
        jsr     ask_room
        bcs     @done                   ; not yet, or not at all
        lda     #1
        jsr     note_file
        jmp     open_named
@read:
        jsr     for_fast
        bne     @usual_read
        jmp     fast_read
@usual_read:
        jmp     do_read
@close:
        lda     #0
        jsr     note_file
        jsr     forget_places
        jsr     for_fast
        bne     do_close
        jmp     fast_close

; ------------------------------------------------------------------------
; IO_OPEN: the name to the unit, as an IO_WRITE's bytes go to it. Only a
; file read fast is read from a place on.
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
        .byte   $2C                     ; bit: passes over do_write's lda
        ; fall through

; ------------------------------------------------------------------------
; IO_WRITE, and IO_OPEN's name: the device made listener, then up to
; PIECE bytes a piece, the last with EOI, then UNLISTEN.
; ------------------------------------------------------------------------
        .assert SA_DATA = $60, error, "do_open's bit reads $60A9"
do_write:
        lda     #SA_DATA
        ldx     state
        bne     @listening
        jsr     listen
        bcs     retry
        inc     state
@listening:
        lda     state
        lsr
        bcc     @all                    ; 2: all sent
        lda     #PIECE
        sta     left
@byte:
        jsr     current_r0
        lda     pending
        bne     @send
        jsr     sent_all
        bcs     @sent
@send:
        jsr     send_next
        bcs     retry
        dec     left
        bne     @byte
        rts
@sent:
        inc     state
@all:
        jsr     unlisten
        bcs     retry
        lda     #IO_OK
        jmp     finish

; ------------------------------------------------------------------------
; A step that did not take place. The device was not ready for it
; (NOT_READY): the work comes back to the step next time, as state says,
; for as long as a drive may take over a file it makes or closes: ROUNDS
; times PATIENCE ticks. Or it failed.
;
; @param A  NOT_READY, or the error
; ------------------------------------------------------------------------
retry:
        cmp     #NOT_READY
        bne     @failed
        jsr     out_of_patience
        bcc     @again
        lda     ticks
        sta     waited
        inc     rounds
        lda     rounds
        cmp     #ROUNDS
        lda     #IO_TIMEOUT
        bcs     @failed
@again:
        rts
@failed:
        jmp     fail

; ------------------------------------------------------------------------
; IO_CLOSE.
; ------------------------------------------------------------------------
do_close:
        lda     state
        bne     @listening
        lda     #SA_CLOSE
        jsr     listen
        bcs     retry
        inc     state
@listening:
        jsr     unlisten
        bcs     retry
        lda     #IO_OK
        jmp     finish

; ------------------------------------------------------------------------
; IO_READ: the device made talker, then up to PIECE bytes a piece, until
; RQ_LENGTH are read or the file ends, then UNTALK.
; ------------------------------------------------------------------------
do_read:
        lda     state
        bne     @talking
        lda     #SA_DATA
        jsr     talk
        bcs     retry
        inc     state
        lda     ticks
        sta     waited
@talking:
        lda     state
        lsr
        bcc     end_read                ; 2: read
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

        ; Not ready yet. A drive has its next byte some 3 milliseconds
        ; after the last, so it is waited for a moment: a piece that ended
        ; here took one byte, and a file two thirds as fast.
        lda     #MOMENT
        jsr     start_timer
@soon:
        jsr     bus
        bmi     @receive                ; CLK let go: ready
        jsr     expired
        beq     @soon

        ; Again next time, unless it is taking too long.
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
        sta     result
        inc     state
end_read:
        jsr     untalk
        bcs     @retry
        lda     result
        jmp     finish
@retry:
        jmp     retry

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
        lda     r0                      ; the listing read for ask_room is
        eor     #<room_read             ; looked at, not kept
        bne     @keep
        lda     r0+1
        eor     #>room_read
        beq     room_byte
@keep:
        lda     byte
        ldy     #0
        sta     (r1),y
        rts

; ------------------------------------------------------------------------
; Takes a byte of the listing read for ask_room: its load address, then
; a line each: its link, its number, its text and a 0; a link's high
; byte of 0 comes after the last. Each line's number goes to free, so
; that the last one's stays: the blocks free.
;
; @param byte  the byte
; ------------------------------------------------------------------------
room_byte:
        lda     byte
        ldx     line_at
        bmi     @on                     ; the load address
        cpx     #4
        beq     @text
        cpx     #2
        bcs     @number
        cpx     #1
        bne     @on                     ; the link's low byte
        cmp     #0                      ; its high byte
        bne     @on
        ldx     #4                      ; the end: what follows is no line
        stx     line_at
        rts
@number:
        sta     free - 2,x
        cpx     #3
        bne     @on
        inc     lines
@on:
        inc     line_at
        rts
@text:
        cmp     #0
        bne     @done
        sta     line_at                 ; its end: the next line's link
@done:
        rts

; ------------------------------------------------------------------------
; Sends the next byte to write, with EOI when it is the last. A drive
; still busy with the last command may take a while to listen (hold
; DATA), and one that listens may not be ready for the byte (send_byte):
; until it is the byte waits in byte (pending) for the next call. Once
; the byte was offered (send_byte), DATA let go no longer means that no
; one listens: the drive may have answered since, and waits for the bits.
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
        lda     offered
        bne     @send
        jsr     out_of_patience
        lda     #IO_NO_DEVICE
        bcs     @done
        lda     #NOT_READY
        sec
        rts
@send:
        jsr     send_byte
        cmp     #NOT_READY
        beq     @done                   ; (C set) it waits on
        ldx     #0
        stx     pending
        cmp     #IO_OK + 1              ; C set when not IO_OK
@done:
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
        ldy     #RQ_NEXT                ; the next one's turn
        lda     (r0),y
        sta     first
        iny
        lda     (r0),y
        sta     first + 1
        lda     #0
        sta     state
        sta     pending
        sta     offered
        sta     rounds
        lda     r0
        ldx     r0+1
        jmp     io_reply

; ------------------------------------------------------------------------
; Points r0 at the request being worked on.
; ------------------------------------------------------------------------
current_r0:
        lda     first
        sta     r0
        lda     first + 1
        sta     r0+1
        rts

; The bus itself (ext/buscode.inc), which the kernel's start shares.
        .include "buscode.inc"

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
        jsr     fast_drop               ; one left open by a program ended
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
        ldx     device                  ; a file of the kernel's is open in
        lda     files - 8,x             ; the drive: its buffers are left
        bne     usual_open              ; alone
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
; Tells whether the request worked on is on one of the kernel's two
; channels for files (UNIT_FILES and the one below), and which.
;
; @return C  clear when it is not; set: X is its place, 0 or 1
; ------------------------------------------------------------------------
slot:
        lda     secondary
        cmp     #UNIT_FILES + 1
        bcs     @none
        sbc     #UNIT_FILES - 2         ; (C clear: less one more) 13: 0;
        tax                             ; 14: 1; below them: C clear
        rts
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Notes that a file of the kernel's on the device is opened or closed (its
; channels: UNIT_FILES and the one below): while one is open (between
; its parts too, for as long as its program takes), no file is read fast
; from that drive, as the drive program and the blocks it reads take the
; DOS's buffers, the open file's among them. A file closed is no longer
; written: what was kept for it on the disk is not (ask_room).
;
; @param A  1: opened; 0: closed
; ------------------------------------------------------------------------
note_file:
        tay
        jsr     slot
        bcc     @done
        tya
        bne     @bit
        sta     w_dev,x                 ; (A 0)
@bit:
        inx                             ; a bit each: 1, 2
        txa
        ldx     device
        cpy     #0
        beq     @closed
        ora     files - 8,x
        bne     @set                    ; always
@closed:
        eor     #$FF
        and     files - 8,x
@set:
        sta     files - 8,x
@done:
        rts

; ------------------------------------------------------------------------
; What the file written on one of the kernel's channels may still take:
; how long it may get, less where it stands (its file block's
; RQ_POSITION, which the kernel moves on past each part written).
;
; @param X       the channel's place
; @return spare  so many bytes; C clear: none, it stands past that
; Changes r1.
; ------------------------------------------------------------------------
remaining:
        lda     w_fb_lo,x
        sta     r1
        lda     w_fb_hi,x
        sta     r1+1
        ldy     #RQ_POSITION
        sec
@byte:
        lda     w_most,x
        sbc     (r1),y
        sta     spare - RQ_POSITION,y
        inx                             ; (w_most: a byte of each place in
        inx                             ; turn)
        iny
        tya                             ; (keeps C)
        eor     #RQ_POSITION + 3
        bne     @byte
        rts

; ------------------------------------------------------------------------
; IO_WRITE. On one of the kernel's channels it is a part of a file: sent
; when the file stays within what was found for it at its open
; (ask_room). Else nothing of the part is sent, and the kernel, told so
; (IO_FULL), closes the file: the drive never runs out of blocks halfway,
; and what is on the disk is a whole file, as far as it got.
; ------------------------------------------------------------------------
write_part:
        jsr     slot
        bcc     @write                  ; another channel
        lda     w_dev,x
        cmp     device
        bne     @write                  ; nothing was found for it
        jsr     remaining
        bcc     @full
        lda     spare + 2
        bne     @write
        ldy     #RQ_LENGTH
        lda     spare
        cmp     (r0),y
        iny
        lda     spare + 1
        sbc     (r0),y
        bcs     @write
@full:
        lda     #IO_FULL
        jmp     finish
@write:
        jmp     do_write

; ------------------------------------------------------------------------
; ask_room's way out for an open that is not looked at.
; ------------------------------------------------------------------------
open_now:
        clc
        rts

; ------------------------------------------------------------------------
; Room on the disk. A drive that has no block left for a file it writes
; says so (72) and lets the file go as it is: not closed, its blocks
; taken, and only a validate puts that right. A drive takes a block when
; the one before it is full, so a file of 254 bytes takes two.
;
; So before the kernel's open of a file to write is sent (on one of its
; two channels; RQ_FILE: its file block), the drive's blocks free are
; asked for: its listing, of a file that is not there, so that it has
; two lines, the disk's name and the blocks free. The listing's open,
; its read and its close are requests of the extension's own, put before
; the open, so that they are worked off as any other, a piece at a time,
; and to their end even when the open is cancelled meanwhile; what is
; read is looked at as it comes (room_byte).
;
; What the file takes is in its block: its length when it is written
; whole, FL_ROOM pages when in parts, if its program says. A file that
; does not fit is refused (IO_FULL), and nothing of it is sent; the
; kernel has the file's first part wait behind its open, which is
; refused with it, so that nothing goes to a channel that is not open.
; A file that fits is opened, RQ_FILE made 0 so that it is not looked at
; again, and what it takes is kept for it (w_most) until it is closed:
; write_part sends no part that goes past it. A file in parts whose program
; does not say what it takes has all there is, as far as it goes.
;
; A listing that does not come to its end, or has no two lines, refuses
; nothing, and nothing is kept.
;
; A drive is asked only while no file of the kernel's is open there: a
; 1581 loses its place in an open file for a listing, and gives the disk's
; own blocks as the file's from then on. So it is asked before a file to
; be read in parts (FL_MORE) is opened too, as that one stays open, and
; the blocks free are kept (kept); what a file written gets comes off
; them. A file opened to be written while another is open is held to what
; is left of them.
;
; @param r0  the request worked on: an IO_OPEN without UNIT_FAST
; @return C  clear: it is opened now; set: not now, or not at all
; ------------------------------------------------------------------------
ask_room:
        jsr     slot                    ; the kernel's channels only: any
        bcc     open_now                ; other open has no file block
        ldy     #RQ_FILE + 1
        lda     (r0),y
        beq     open_now                ; looked at
        sta     r1+1
        dey
        lda     (r0),y
        sta     r1
        lda     #0                      ; nothing is kept for it yet, or at
        sta     w_dev,x                 ; all: a file read
        ldy     #RQ_COMMAND
        lda     (r1),y
        cmp     #IO_WRITE
        beq     @written

        ; Read: asked now if it cannot be while the file is open.
        ldy     #FL_MORE
        lda     (r1),y
        beq     @now
        ldx     device
        lda     files - 8,x
        bne     @now
        lda     asked
        bne     @counted
        jmp     @ask
@counted:
        jsr     keep_count
        jmp     @open
@now:
        jmp     open_now

        ; What the file takes, in bytes. 0: its program does not say.
@written:
        ldy     #FL_MORE
        lda     (r1),y
        beq     @whole
        ldy     #FL_ROOM + 1
        lda     (r1),y
        sta     need + 2
        dey
        lda     (r1),y
        sta     need + 1
        lda     #0
        beq     @said                   ; always
@whole:
        sta     need + 2                ; (A 0)
        ldy     #RQ_LENGTH + 1
        lda     (r1),y
        sta     need + 1
        dey
        lda     (r1),y
@said:
        sta     need

        ; The listing's three requests go before the open, which is
        ; here again when they are done.
        lda     asked
        bne     @answer
        ldx     device
        lda     files - 8,x
        beq     @ask
        lda     kept_lo - 8,x           ; a file is open there: by what
        sta     free                    ; was kept
        lda     kept_hi - 8,x
        sta     free + 1
        cmp     #UNKNOWN
        beq     @open
        bne     @most                   ; always
@ask:
        lda     #0
        inc     asked
        sta     room_open + RQ_ACTUAL   ; (A 0) the name from its start,
        sta     room_read + RQ_ACTUAL   ; and the listing from its own
        sta     lines
        lda     #<-2
        sta     line_at
        lda     device
        sta     room_open + RQ_DEVICE
        sta     room_read + RQ_DEVICE
        sta     room_close + RQ_DEVICE
        lda     first
        sta     room_close + RQ_NEXT
        lda     first + 1
        sta     room_close + RQ_NEXT + 1
        lda     #<room_open
        sta     first
        lda     #>room_open
        sta     first + 1
        sec
        rts

@open:
        lda     #0                      ; looked at: on with the open
        ldy     #RQ_FILE + 1
        sta     (r0),y
        clc
        rts

        ; The listing is in: read to its end, the disk's name and the
        ; blocks free, two lines at least, or nothing is known.
@answer:
        jsr     keep_count
        bcs     @open

        ; The most a file there may have: 254 bytes a block, less one,
        ; as the drive takes the block after a full one. That is
        ; 256 * free - 2 * free - 1.
@most:
        lda     free
        asl     a
        sta     spare
        lda     free + 1
        rol     a
        sta     spare + 1
        lda     #0
        rol     a
        sta     spare + 2
        clc                             ; (the one less)
        lda     #0
        sbc     spare
        sta     room
        lda     free
        sbc     spare + 1
        sta     room + 1
        lda     free + 1
        sbc     spare + 2
        sta     room + 2
        bcc     @full                   ; no block free

        ; Said: no more than there is. Not said: all there is (Y: which
        ; of the two is kept for it).
        ldy     #0
        lda     need
        ora     need + 1
        ora     need + 2
        bne     @known
        ldy     #room - need
        bne     @keep                   ; always
@known:
        lda     room
        cmp     need
        lda     room + 1
        sbc     need + 1
        lda     room + 2
        sbc     need + 2
        bcc     @full
@keep:
        jsr     slot
        lda     need,y
        sta     w_most,x
        lda     need + 1,y
        sta     w_most + 2,x
        lda     need + 2,y
        sta     w_most + 4,x
        lda     device
        sta     w_dev,x
        ldy     #RQ_FILE
        lda     (r0),y
        sta     w_fb_lo,x
        iny
        lda     (r0),y
        sta     w_fb_hi,x
        jsr     grant
        jmp     @open

@full:
        ldy     #RQ_FILE                ; the file block: its part is next?
        lda     (r0),y
        sta     free
        iny
        lda     (r0),y
        sta     free + 1
        jsr     @refuse
        lda     first
        cmp     free
        bne     @refused
        lda     first + 1
        cmp     free + 1
        bne     @refused
@refuse:
        lda     #IO_FULL
        jsr     finish
@refused:
        sec
        rts

; ------------------------------------------------------------------------
; The listing is in: the device's blocks free are kept, or UNKNOWN: it was
; not read to its end, or lacks the disk's name or the blocks free.
;
; @return C  set when they are not known; else free is them
; ------------------------------------------------------------------------
keep_count:
        lda     #0
        sta     asked
        ldx     device
        lda     room_read + RQ_ERROR
        eor     #IO_END
        bne     @unknown
        lda     lines
        cmp     #2
        bcc     @unknown
        lda     free
        sta     kept_lo - 8,x
        lda     free + 1
        sta     kept_hi - 8,x
        clc
        rts
@unknown:
        lda     #UNKNOWN
        sta     kept_hi - 8,x
        sec
        rts

; ------------------------------------------------------------------------
; Takes what a file written gets off the blocks kept for its device: for
; need bytes at most a 256th of them, a 128th of that and two. All there
; are when its program did not say (need 0).
;
; Changes need.
; ------------------------------------------------------------------------
grant:
        ldx     device
        lda     need
        ora     need + 1
        ora     need + 2
        beq     @all
        lda     need + 1
        asl     a
        lda     need + 2
        rol     a
        clc
        adc     #2
        adc     need + 1                ; (C clear: a file has some
        sta     need + 1                ; 3,200 blocks at most)
        bcc     @take
        inc     need + 2
@take:
        lda     kept_lo - 8,x
        sec
        sbc     need + 1
        sta     kept_lo - 8,x
        lda     kept_hi - 8,x
        sbc     need + 2
        bcs     @set
@all:
        lda     #0
        sta     kept_lo - 8,x
@set:
        sta     kept_hi - 8,x
        rts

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
; @return C  clear when it is a 1541's or a 1571's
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
        eor     dos_text,x
        beq     @same
        cpx     #DOS_71_AT
        bne     @differ
        cmp     #DOS_71
        bne     @differ
@same:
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
        lda     #>READY_TRIES           ; the caller waits anyway
        sta     patient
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
        KEEP_LINES f_ready, f_busy, bi_fix, cmd_at
        KEEP_SCROLL bi_scroll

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

        ; The drive sends the block now: RESTORE would take cycles from the
        ; bytes, and no program is to be ended before the last one.
        jsr     nmi_hold
        plp
        lda     ticks
        sta     waited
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
        jmp     nmi_free                ; RESTORE works again

@silent:                                ; byte_in's: the drive stopped sending
        pla
        pla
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
        jmp     nmi_free                ; RESTORE works again
silent = @silent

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
        bvs     bi_line
        jsr     out_of_patience         ; CLK held: the drive is busy
        bcc     byte_in
        bcs     silent                  ; always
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
        CHECK_LINE bi_scroll
        bcs     bi_later

        READ_PAIRS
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
        lda     #>READY_TRIES           ; waited for
        sta     patient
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
; Gives the block's buffer back, if there is one.
; ------------------------------------------------------------------------
give_buffer:
        lda     f_buf
        ldx     f_buf + 1
        beq     @none
        ldy     #0
        sty     f_buf + 1
        jmp     mem_dispose_block
@none:
        rts

; ------------------------------------------------------------------------
; Gives up the file read fast, if there is one: its drive is told to stop.
; ------------------------------------------------------------------------
fast_drop:
        lda     fast_device
        beq     give_buffer
        lda     f_state
        bne     fast_done               ; the drive is back in its DOS
        jsr     stop_fast
        jmp     fast_done

        .segment "RODATA"

dos_text:
        .byte   "154", '1' | $80

; The drive program (ext/fastdrive.inc, shared with the boot loader).
        .include "fastdrive.inc"
