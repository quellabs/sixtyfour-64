; A drive's DOS from programs (jump table): its status read, which waits
; (dos_command is file.s's), and a file read or written, whole or a part
; at a time, which does not (read_file, write_file). One request and
; status buffer serve all programs, as only one is ever in here at a
; time, and the files as well: one is worked on at a time, and the status
; is not read while one is in flight.

        .include "event.inc"
        .include "view.inc"
        .include "request.inc"
        .include "controls.inc"
        .include "tag.inc"

        .export dos_status, status_text
        .export read_file, write_file, file_work, file_drop

        .importzp r0, r1, r2, r3
        .import do_io, begin_io, start_request, queue_at, drop_at
        .import io_take, reply_now, goes
        .import file_queue, file_flying, file_flying_hi, FILE_QUEUE_AT
        .import ext_idle
        .import set_r1, r1_at_r0        ; memory.s's
        .export file_slot, file_step, place_at, place_lo, place_hi, place_drive ; for the tests, file_step for io.s

STATUS_UNIT     = 15            ; a drive's command channel
STATUS_MAX      = 40            ; its status: "62, FILE NOT FOUND,00,00"

; The files that are open, each in a place, 1 to FILES_MAX; its channel
; is 15 with the place's bits flipped: 14, 13. Place 0 is a command's,
; which waits its turn among the files and is never open: channel 15.
FILES_MAX       = 2
        .assert UNIT_FILES = (UNIT_DOS ^ 1) && UNIT_FILES - 1 = (UNIT_DOS ^ 2), error, "f_units makes 14 and 13 of 1 and 2"

; What the file in flight waits for (file_step). 0: it is not open yet.
F_PART          = 1             ; its part
F_BACK          = 2             ; that part is back (io_reply adds 1)
F_OWN           = 4             ; the kernel's own request: its open, or the
                                ; bytes before its part passed over
F_LAST          = $80           ; its last requests: the close, the status
NAME_MAX        = 16            ; a file's name

; So many times a drive is asked for the status of a command, when it is
; still busy each time.
ASKED_MAX       = 20
        .assert STATUS_UNIT = UNIT_DOS && STATUS_MAX = COMMAND_STATUS, error, "request.inc's"
        .assert 3 + NAME_MAX + 4 <= STATUS_MAX, error, "a whole file's name is made in status_text"

        .segment "DATA"

; The status request, done at first: while it is not, a whole file is in
; flight, of which it is the last request (file_work).
status_rq:
        .word   0
        .byte   0, 1
        .word   0, 0
        .byte   8, STATUS_UNIT, IO_READ
        .dword  0
        .word   STATUS_MAX, status_text
        .assert * - status_rq = RQ_SIZE, error

; The file in flight's open, with its name in status_text until the status
; is read into it; the bytes before its part, read into that text too, and
; left; its close. One after another: done at first, and nothing goes on
; with a file while it is not (file_work).
own_rq:
        .word   0
        .byte   0, 1
        .word   0, 0
        .byte   8, UNIT_FILES, IO_OPEN
        .dword  0
        .word   0, status_text
        .assert * - own_rq = RQ_SIZE, error

; In the jump table's page, after its entries (jumptab.s keeps them off).
status_text     = FRAME_RATE - STATUS_MAX - 1

        .segment "MAINBSS"

asks:       .res 1              ; times a command's status is still asked for

; Each place's drive (0: no file is open there) and block (a high byte of
; 0: its program is gone, and it is closed).
place_drive: .res FILES_MAX + 1
place_lo:   .res FILES_MAX + 1
place_hi:   .res FILES_MAX + 1

; Where the drive stands in each file, 4 bytes, each byte of all files in
; turn: from place 1 on.
place_at    = * - 1
            .res 4 * FILES_MAX
        .assert FILES_MAX = 2, error, "file_on steps by two"

        .segment "RODATA"

no_answer:  .byte "The drive does not answer.", 0
replace:    .byte "@0:"         ; before a name: in place of the file there is

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads a drive's status. Below 20 all is well ("00, OK", "01, FILES
; SCRATCHED"); 20 and above is an error.
;
; @param A   the drive
; @return r1 the status as text, ending in 0 (the RETURNs cut off), or a
;            text saying the drive did not answer
; @return C  set when it is an error, or the drive did not answer
; ------------------------------------------------------------------------
dos_status:
        pha

        ; Not while a file is in flight, or not yet told of: its status
        ; is read with this request, into this text. One open for its
        ; program, and not worked on, is not waited for.
@files:
        lda     status_rq + RQ_DONE
        beq     @wait
        lda     file_flying_hi
        beq     @free
@wait:
        jsr     ext_idle
        bcs     @files                  ; always
@free:
        pla
        sta     status_rq + RQ_DEVICE
        lda     #<status_rq
        ldx     #>status_rq
        jsr     do_io
        cmp     #IO_END + 1
        bcs     @no_answer

        jsr     status_ends
        lda     status_text
        cmp     #'2'                    ; C set from "20" on
        lda     #<status_text
        ldx     #>status_text
@text:
        jmp     set_r1                  ; (keeps C)
@no_answer:
        lda     #<no_answer             ; C set
        ldx     #>no_answer
        bcs     @text

; ------------------------------------------------------------------------
; Ends the status read with a 0, in place of its RETURNs.
; ------------------------------------------------------------------------
status_ends:
        ldx     status_rq + RQ_ACTUAL
@end:
        lda     #0
        sta     status_text,x
        dex
        bmi     none_waits
        lda     status_text,x
        cmp     #KEY_RETURN
        beq     @end
none_waits:                             ; f_none's too
        rts

; ------------------------------------------------------------------------
; Reads a file, or a part of it, into a buffer, or writes one from it
; (jump table, read_file and write_file), and returns at once. The
; program names the file, the part and a buffer in a file block
; (request.inc); the view in its RQ_REPLY is told with CM_IO_DONE when
; the part is done, or could not be: RQ_ERROR says which, and RQ_ACTUAL
; how much was read or written. RQ_DONE is 0 until then; a drive that
; does its work at once (a RAM disk) has it 1 when this returns, and the
; view is told all the same.
;
; The part is the RQ_LENGTH bytes from RQ_POSITION on. The kernel opens
; the file, passes over what lies before the part, reads or writes it,
; closes the file and reads the drive's status, with requests of its own
; and the block itself as the read or write. With FL_MORE not 0 the file
; stays open after a part when there is more of it (a read that did not
; reach the file's end; a part written), and RQ_POSITION is moved on
; past the part: asked for again as it is, the block gives the part
; after it, without the file being opened again. A part elsewhere is
; read all the same: further on, the bytes between are passed over;
; before it, the file is closed and opened again. A file is written from
; its start to its end only: a part written elsewhere is refused
; (IO_BAD_COMMAND).
;
; A block written on UNIT_DOS is no file but a command to the drive
; (a request does: it needs no name): sent in its turn, with no file
; opened or closed; then the drive's status is read, however long the
; drive works (up to ASKED_MAX times the time the bus allows a drive),
; and put where the command was, as text ending in 0 (COMMAND_STATUS + 1
; bytes at most). RQ_ERROR is judged by that status as a file's.
;
; Two files are open at a time (FILES_MAX), each on a channel of its
; own, so that a program reads one and writes another in turns. One is
; worked on at a time: the files asked for, new ones and open ones whose
; program goes on alike, wait in a queue and go in the order they were
; asked for. A new one that finds both places taken goes to the queue's
; end again, until a file is closed. io_cancel takes a file block as it
; takes a request: a file that waits is not begun, one in flight is left
; where it is, and it and one kept open are closed; none is told of.
;
; @param A  the file block, low byte (X high byte)
; Changes r0 to r3.
; ------------------------------------------------------------------------
read_file:
        ldy     #IO_READ
        .byte   $2C                     ; bit: passes over write_file's ldy
write_file:
        ldy     #IO_WRITE
        sty     r1
        jsr     start_request           ; nothing done yet
        lda     r1
        ldy     #RQ_COMMAND
        sta     (r0),y
queue_file:
        jsr     file_waits
        jmp     file_work

; ------------------------------------------------------------------------
; Puts the block in r0 at the end of the files that wait.
; Changes r1 and r2.
; ------------------------------------------------------------------------
file_waits:
        lda     #<file_queue
        jmp     queue_at

        ; An open file with no program: its drive and channel, then as
        ; any that ends, with no one to tell.
f_gone:
        stx     file_slot
        jsr     f_units
        jmp     f_end

; ------------------------------------------------------------------------
; No file in flight. An open file whose program is gone is closed. Else
; the first that waits goes: on with its file when that is open; begun,
; in a place that is free; with none free, to the end of those that wait.
; ------------------------------------------------------------------------
f_none:
        ldy     #0                      ; no place free so far; and not open,
        sty     file_step               ; unless found so
        ldx     #FILES_MAX
@place:
        lda     place_drive,x
        beq     @free
        lda     place_hi,x
        beq     f_gone
        cmp     file_queue + 1          ; the first that waits: its file?
        bne     @next
        lda     place_lo,x
        cmp     file_queue
        bne     @next
        inc     file_step
        bne     @take                   ; always
@free:
        txa
        tay
@next:
        dex
        bne     @place
        tya
        tax
@take:
        stx     file_slot
        ldx     #<FILE_QUEUE_AT
        jsr     io_take                 ; (r0: the block)
        bcc     none_waits
        ldx     #ASKED_MAX
        stx     asks
        ldy     #RQ_UNIT                ; a command goes, whatever is open
        lda     (r0),y
        eor     #UNIT_DOS
        beq     @command
        lda     file_slot
        beq     file_waits              ; no place
@command:
        sta     file_slot
        tax

        ; It is the one in flight, in place X; the kernel's requests are its
        ; drive's and channel's, and its own request that channel's too.
        ldy     #RQ_DEVICE
        lda     (r0),y
        sta     place_drive,x
        lda     r0
        sta     place_lo,x
        sta     file_flying
        lda     r0+1
        sta     place_hi,x
        sta     file_flying_hi
        jsr     f_units
        ldy     #RQ_UNIT
        sta     (r0),y
        lda     file_step
        bne     file_on                 ; its file is open: on with it
        txa
        beq     f_part                  ; a command is sent as it is
        lda     #0
        sta     place_at,x
        sta     place_at + 2,x
        sta     place_at + 4,x
        sta     place_at + 6,x
        ; fall through

; ------------------------------------------------------------------------
; On with the file in flight, open or not yet: how far its part lies from
; where the file stands says what is next.
;
; @param r0  its block
; @param X   its place
; ------------------------------------------------------------------------
file_on:
        sec
        ldy     #RQ_POSITION
@far:
        lda     (r0),y
        sbc     place_at,x
        sta     a:$FFFF & (r1 - RQ_POSITION),y ; (r1 and r2: how far; the
                                ; address wraps into page 0)
        inx
        inx
        iny
        tya
        eor     #RQ_POSITION + 4
        bne     @far
        .assert r2 = r1 + 2, error, "file_on's four bytes"
        lda     r1+1
        ora     r2
        ora     r2+1
        bne     @most
        lda     r1
        beq     @there
        cmp     #STATUS_MAX
        bcc     @some
@most:
        lda     #STATUS_MAX             ; so many passed over at a time
@some:
        sta     own_rq + RQ_LENGTH
        ldx     file_slot
        ldy     #RQ_COMMAND
        lda     (r0),y
        eor     #IO_WRITE
        bne     @read

        ; A part written that does not follow the one before it: the
        ; file ends there, as one that failed, and its program is told
        ; so.
        lda     #IO_BAD_COMMAND
        jmp     f_ended

        ; A part read that lies before where the file stands: the open
        ; file is no longer the block's, which waits as a new one; the
        ; file is closed first (f_none).
@read:
        lda     r2+1                    ; (below 0: before)
        bpl     @pass
        lda     #0
        sta     place_hi,x
        sta     file_flying_hi
        jmp     queue_file

@pass:
        lda     file_step
        beq     f_open
        lda     #IO_READ                ; passed over, into the status's text,
        jmp     own_begin               ; one read each idle time

@there:
        lda     file_step
        beq     f_open

        ; The part itself, or a command.
f_part:
        lda     #F_PART
        sta     file_step
        lda     r0
        ldx     r0+1
        jmp     f_begin

; ------------------------------------------------------------------------
; Moves where a file stands on.
;
; @param A  by how much, low byte (Y high byte)
; @param X  its place, kept
; ------------------------------------------------------------------------
advance:
        clc
        adc     place_at,x
        sta     place_at,x
        tya
        adc     place_at + 2,x
        sta     place_at + 2,x
        bcc     f_rts
        inc     place_at + 4,x
        bne     f_rts
        inc     place_at + 6,x
f_rts:
        rts

; ------------------------------------------------------------------------
; Opens the file in flight: its name made, "@0:" before it when it is written,
; then ",", its type, ",", and R or W. Its block goes with the open: the
; extension looks whether a file written has room.
; ------------------------------------------------------------------------
f_open:
        lda     r0
        sta     own_rq + RQ_FILE
        lda     r0+1
        sta     own_rq + RQ_FILE + 1
        ldy     #RQ_COMMAND
        lda     (r0),y
        ldx     #0
        cmp     #IO_WRITE               ; C set: written
        lda     #'R'
        bcc     @mode
@replace:
        lda     replace,x
        sta     status_text,x
        inx
        cpx     #3
        bcc     @replace
        lda     #'W'
@mode:
        pha
        ldy     #FL_NAME
        jsr     r1_at_r0
        ldy     #0
@char:
        lda     (r1),y
        beq     @type
        sta     status_text,x
        inx
        iny
        cpy     #NAME_MAX
        bcc     @char
@type:
        lda     #','
        sta     status_text,x
        sta     status_text + 2,x
        ldy     #FL_TYPE
        lda     (r0),y
        sta     status_text + 1,x
        pla
        sta     status_text + 3,x
        txa
        clc
        adc     #4
        sta     own_rq + RQ_LENGTH
        lda     #IO_OPEN
        jsr     own_begin
        ; fall through: opened already, by a RAM disk

; ------------------------------------------------------------------------
; The files' work, from the event loop when idle (ext_idle), by what the
; file in flight waits for (file_step): its last requests done, the
; program is told what came of it, and the time after, the next file
; that waits goes (between the two no file is in flight, which is when
; dos_status reads a status of its own); its part back with more of the
; file to come, the program is told and the file stays open, no longer
; in flight; opened, or bytes passed over, it goes on (file_on).
; Changes r0 to r3.
; ------------------------------------------------------------------------
file_work:
        lda     status_rq + RQ_DONE     ; a request of the kernel's under way
        and     own_rq + RQ_DONE        ; (of a file that was cancelled too)
        beq     f_rts
        lda     file_flying
        sta     r0
        lda     file_flying_hi
        bne     @flying
        jmp     f_none
@flying:
        sta     r0+1
@slot:
        ldx     #0                      ; file_slot: the place of the one in flight
        lda     #0                      ; file_step: what it waits for (F_)
        bmi     f_judge
        .assert F_PART = 1 && F_BACK = 2 && F_OWN = 4, error, "file_work's shifts"
        lsr     a
        beq     f_rts                   ; its part is under way
        lsr     a
        beq     f_back

        ; The kernel's own is done. A file that ends before the part
        ; (IO_END) has nothing of it; that, or what failed, is the part's
        ; own error.
        lda     own_rq + RQ_ERROR
        bne     f_ended
        lda     own_rq + RQ_COMMAND
        .assert IO_OPEN = 1 && IO_READ > 1, error, "file_work tells an open by a shift"
        lsr     a
        beq     @on                     ; it was the open
        ldy     #0
        lda     own_rq + RQ_ACTUAL
        jsr     advance
@on:
        jmp     file_on
file_slot       := @slot + 1
file_step       := file_slot + 2
f_ended:
        ldy     #RQ_ERROR
        sta     (r0),y
        bne     f_end                   ; always

        ; Its part is back. With nothing wrong, the file not at its end
        ; and more of it wanted, the program is told (f_data) and the
        ; file stays open, no longer in flight: its program's move. Else
        ; it is closed first.
f_back:
        txa
        beq     f_end                   ; a command: it has no FL_MORE
        ldy     #RQ_ERROR
        lda     (r0),y
        bne     f_end
        ldy     #FL_MORE
        lda     (r0),y
        beq     f_end
        ldy     #RQ_ACTUAL
        lda     (r0),y
        pha
        iny
        lda     (r0),y
        tay
        pla
        jsr     advance
        ldy     #RQ_POSITION            ; the part after it, unless its
@on:                                    ; program names another
        lda     place_at,x
        sta     (r0),y
        inx
        inx
        iny
        cpy     #RQ_POSITION + 4
        bcc     @on
        lda     #0
        sta     file_flying_hi
        beq     f_data                  ; always

        ; The file is closed and the drive's status read: its last
        ; requests. Its place (X) is free from here.
f_end:
        lda     #0
        sta     place_drive,x
        txa
        beq     f_status                ; a command: nothing to close
        lda     #IO_CLOSE
        jsr     own_begin
f_status:
        lda     #F_LAST
        sta     file_step
        lda     #<status_rq
        ldx     #>status_rq
f_begin:
        jsr     begin_io
        jmp     file_work               ; done already, by a RAM disk: on

        ; A command's status that did not come in time: the drive is still
        ; at it, and is asked again. One that came goes to the program,
        ; where its command was; then what came of it, as a file's.
f_judge:
        txa
        bne     f_result
        lda     status_rq + RQ_ERROR
        cmp     #IO_TIMEOUT
        bne     @came
        dec     asks
        bne     f_status
@came:
        cmp     #IO_END + 1             ; no drive there: nothing to give
        bcs     f_result
        jsr     status_ends
        ldy     #RQ_DATA
        jsr     r1_at_r0
        ldy     #$FF
@char:
        iny
        lda     status_text,y
        sta     (r1),y
        bne     @char

        ; What came of it. A drive that gave no status: that error. A
        ; status of 20 or more: IO_NO_FILE for 62, else IO_DRIVE. Else what
        ; its own request says, or its open when that failed, with IO_OK
        ; for all of it read or written, and IO_TOO_LONG for a file that
        ; goes on after RQ_LENGTH bytes read.
f_result:
        lda     #0
        sta     file_flying_hi          ; its reply goes out now
        lda     status_rq + RQ_ERROR
        cmp     #IO_END + 1
        bcs     file_set
        lda     status_text
        cmp     #'2'
        bcc     f_data
        ldx     #IO_DRIVE
        eor     #'6'
        bne     @said
        lda     status_text + 1
        cmp     #'2'
        bne     @said
        ldx     #IO_NO_FILE
@said:
        txa
        bne     file_set                ; always
f_data:
        ldy     #RQ_ERROR
        lda     (r0),y
        cmp     #IO_END + 1
        bcs     file_set                ; it failed on the way
        .assert IO_READ + IO_END = IO_WRITE + IO_OK, error, "file_work tells all read from all written by one sum"
        ldy     #RQ_COMMAND
        adc     (r0),y                  ; (C clear)
        eor     #IO_READ + IO_END
        beq     file_set
        lda     #IO_TOO_LONG
file_set:
        ldy     #RQ_ERROR
        sta     (r0),y
        jmp     reply_now

; ------------------------------------------------------------------------
; Begins the kernel's own request for the file in flight, which waits for
; it.
;
; @param A  its command
; ------------------------------------------------------------------------
own_begin:
        ldy     #F_OWN
        sty     file_step
        sta     own_rq + RQ_COMMAND
        lda     #<own_rq
        ldx     #>own_rq
        jmp     begin_io

; ------------------------------------------------------------------------
; Makes the kernel's requests an open file's: its drive, its channel.
;
; @param X  its place, kept
; @return A  its channel
; ------------------------------------------------------------------------
f_units:
        lda     place_drive,x
        sta     own_rq + RQ_DEVICE
        sta     status_rq + RQ_DEVICE
        txa
        eor     #UNIT_DOS               ; 14, 13; 15 for a command
        sta     own_rq + RQ_UNIT
        rts

; ------------------------------------------------------------------------
; io_end's: the files that are cancelled (goes) leave the queue, and no
; block of theirs is told of again: a file left open by one is closed
; (file_work). The one in flight is left where it is: its own request is
; dropped by its extension as any other, and one of the kernel's for it
; is waited for.
; Changes r0 to r3.
; ------------------------------------------------------------------------
file_drop:
        lda     #<file_queue
        jsr     drop_at
        ldx     #FILES_MAX
@place:
        lda     place_lo,x
        sta     r2
        lda     place_hi,x
        beq     @next
        sta     r2+1
        txa
        pha
        jsr     goes
        pla
        tax
        bcs     @next
        lda     #0
        sta     place_hi,x
@next:
        dex
        bpl     @place
        ldx     file_slot               ; the one in flight, when it went
        lda     place_hi,x
        bne     @done
        sta     file_flying_hi
@done:
        rts
