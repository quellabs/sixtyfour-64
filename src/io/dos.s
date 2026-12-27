; A drive's DOS from programs (jump table): its status read and a command
; sent, which wait, and a file read or written, whole or a part at a
; time, which does not (read_file, write_file). One request and status
; buffer serve all programs, as only one is ever in here at a time, and
; the files as well: one is worked on at a time, and the status is not
; read while one is in flight.

        .include "event.inc"
        .include "view.inc"
        .include "request.inc"
        .include "controls.inc"
        .include "tag.inc"

        .export dos_status, dos_command, status_text
        .export read_file, write_file, file_work, file_drop

        .importzp r0, r1, r2, r3
        .import do_io, begin_io, queue_r0, io_take, io_drop, reply_now, goes
        .import file_queue, file_flying, file_step, file_at, FILE_QUEUE_AT
        .import ext_idle
        .import set_r1                  ; memory.s's
        .export files, file_slot, FP_SIZE, FP_BLOCK, FP_DRIVE ; for the tests

STATUS_UNIT     = 15            ; a drive's command channel
STATUS_MAX      = 40            ; its status: "62, FILE NOT FOUND,00,00"
FILE_UNIT       = UNIT_FILES    ; the first file's channel; the second's is
                                ; the one below it

; The files that are open (files): FILES_MAX of them, each with where it
; stands, its block and its drive. A drive of 0: none is open there. A
; block with a high byte of 0: its program is gone, and it is closed.
FILES_MAX       = 2
FP_AT           = 0             ; 4: where the drive stands in it
FP_BLOCK        = 4             ; 2: its block
FP_DRIVE        = 6             ; 1: its drive
FP_SIZE         = 7
        .assert FILES_MAX = 2 && FP_SIZE = 7 && FILE_UNIT = 14, error, "f_units makes 14 and 13 of 0 and 7"

; What the file in flight waits for (file_step). 0: it is not open yet.
F_PART          = 1             ; its part
F_BACK          = 2             ; that part is back (io_reply adds 1)
F_OPEN          = 3             ; nothing yet: it is open, its part is next
F_PASS          = 4             ; bytes before its part are passed over
F_LAST          = $80           ; its last requests: the close, the status
NAME_MAX        = 16            ; a file's name

; A command to a drive waits its turn among the files, and in flight has a
; place of its own after theirs, which is never open: so many times the
; drive is asked for its status, when it is still busy each time.
COMMAND_PLACE   = FP_SIZE * FILES_MAX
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
command_rq: REQUEST 8, STATUS_UNIT, IO_WRITE, 0, 0, 0

; A file's open, with its name in status_text until the status is read
; into it, and its close: the drive and channel of the file in flight.
open_rq:    REQUEST 8, FILE_UNIT, IO_OPEN, status_text, 0, 0
close_rq:   REQUEST 8, FILE_UNIT, IO_CLOSE, 0, 0, 0

; The bytes before a part are read into the status's text, and left.
pass_rq:    REQUEST 8, FILE_UNIT, IO_READ, status_text, 0, 0

; In the jump table's page, after its entries (jumptab.s keeps them off).
status_text     = FRAME_RATE - STATUS_MAX - 1

        .segment "MAINBSS"

file_slot:  .res 1              ; which of files the one in flight is: 0,
                                ; FP_SIZE
files:      .res FP_SIZE * (FILES_MAX + 1) ; the last: a command's
asks:       .res 1              ; times its status is still asked for

        .segment "RODATA"

no_answer:  .byte "The drive does not answer.", 0
replace:    .byte "@0:"         ; before a name: in place of the file there is

        .segment "HICODE"

; ------------------------------------------------------------------------
; Sends a command to a drive on its command channel (as OPEN 15,8,15,
; "S:NAME" does), then reads its status.
;
; @param A   the drive
; @param r1  the command
; @param Y   its length
; @return r1 C, as dos_status gives them
; ------------------------------------------------------------------------
dos_command:
        sta     command_rq + RQ_DEVICE
        sty     command_rq + RQ_LENGTH
        lda     r1
        sta     command_rq + RQ_DATA
        lda     r1 + 1
        sta     command_rq + RQ_DATA + 1
        lda     #<command_rq
        ldx     #>command_rq
        jsr     do_io
        lda     command_rq + RQ_DEVICE
        ; Falls through to dos_status.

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
        lda     file_flying + 1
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
        bmi     @done
        lda     status_text,x
        cmp     #KEY_RETURN
        beq     @end
@done:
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
        sta     r0
        stx     r0+1
        tya
        ldy     #RQ_COMMAND
        sta     (r0),y
        .assert RQ_ACTUAL = 0 && RQ_DONE = 3, error, "read_file clears the block's first four bytes"
        lda     #0                      ; nothing done yet
        ldy     #RQ_DONE
@clear:
        sta     (r0),y
        dey
        bpl     @clear
queue_file:
        jsr     file_waits
        ; fall through

; ------------------------------------------------------------------------
; The files' work, from the event loop when idle (ext_idle), by what the
; file in flight waits for (file_step): its last requests done, the
; program is told what came of it, and the time after, the next file
; that waits goes (between the two no file is in flight, which is when
; dos_status reads a status of its own); its part back with more of the
; file to come, the program is told and the file stays open, no longer
; in flight; bytes passed over, the next ones are, or the part is begun.
; Changes r0 to r3.
; ------------------------------------------------------------------------
file_work:
        lda     status_rq + RQ_DONE
        beq     file_idle               ; a file's last requests are under way
        ldx     file_flying + 1
        bne     @flying
        jmp     f_none
@flying:
        stx     r0+1
        lda     file_flying
        sta     r0
        lda     file_step
        bmi     f_judge
        cmp     #F_BACK
        beq     f_back
        cmp     #F_PASS
        bne     file_idle               ; its part is under way
        lda     pass_rq + RQ_DONE
        beq     file_idle

        ; Bytes were passed over: on. A file that ends before the part
        ; (IO_END) has nothing of it; that, or what failed, is the
        ; part's own error.
        lda     pass_rq + RQ_ACTUAL
        ldy     #0
        jsr     advance
        lda     pass_rq + RQ_ERROR
        bne     f_ended
        jmp     file_on
f_ended:
        ldy     #RQ_ERROR
        sta     (r0),y
        bne     f_end                   ; always

        ; Its part is back. With nothing wrong, the file not at its end
        ; and more of it wanted, the program is told (f_data) and the
        ; file stays open, no longer in flight: its program's move. Else
        ; it is closed first.
f_back:
        ldy     #RQ_ERROR
        lda     (r0),y
        bne     f_end
        ldy     #FL_MORE
        lda     (r0),y
        beq     f_end
        ldx     file_slot
        cpx     #COMMAND_PLACE          ; (a command has no FL_MORE)
        beq     f_end
        ldy     #RQ_ACTUAL
        lda     (r0),y
        pha
        iny
        lda     (r0),y
        tay
        pla
        jsr     advance                 ; (X: its place in files)
        ldy     #RQ_POSITION            ; the part after it, unless its
@on:                                    ; program names another
        lda     files + FP_AT,x
        sta     (r0),y
        inx
        iny
        cpy     #RQ_POSITION + 4
        bcc     @on
        lda     #0
        sta     file_flying + 1
        beq     f_data                  ; always

file_idle:
        rts

        ; The file is closed and the drive's status read: its last
        ; requests. Its place is free from here.
f_end:
        ldx     file_slot
        lda     #0
        sta     files + FP_DRIVE,x
        lda     #F_LAST
        sta     file_step
        cpx     #COMMAND_PLACE          ; a command: nothing to close
        beq     f_status
        lda     #<close_rq
        ldx     #>close_rq
        jsr     begin_io
f_status:
        lda     #<status_rq
        ldx     #>status_rq
        jsr     begin_io
        jmp     file_work               ; done already, by a RAM disk: told

        ; What came of it. A file not opened, or a drive that gave no
        ; status: that error. A status of 20 or more: IO_NO_FILE for 62,
        ; else IO_DRIVE. Else what its own request says, with IO_OK for
        ; all of it read or written, and IO_TOO_LONG for a file that goes
        ; on after RQ_LENGTH bytes read.
f_judge:
        ldx     file_slot
        cpx     #COMMAND_PLACE
        bne     f_result
        jmp     f_command
f_result:
        lda     #0
        sta     file_flying + 1         ; its reply goes out now
        lda     open_rq + RQ_ERROR
        cmp     #IO_END + 1
        bcs     file_set
        lda     status_rq + RQ_ERROR
        cmp     #IO_END + 1
        bcs     file_set
        lda     status_text
        cmp     #'2'
        bcc     f_data
        ldx     #IO_DRIVE
        eor     #'6'
        bne     f_said
        lda     status_text + 1
        cmp     #'2'
        bne     f_said
        ldx     #IO_NO_FILE
f_said:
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

        ; An open file with no program: its drive and channel, then as
        ; any that ends, with no one to tell.
f_gone:
        stx     file_slot
        jsr     f_units
        jmp     f_end

        ; No file in flight. An open file whose program is gone is
        ; closed. Else the first that waits goes: on with its file when
        ; that is open; begun, in a place that is free; with none free,
        ; to the end of those that wait.
f_none:
        lda     #0
        sta     file_step               ; (not open, unless found so)
        ldy     #$FF                    ; (no place free so far)
        ldx     #FP_SIZE * (FILES_MAX - 1)
@place:
        lda     files + FP_DRIVE,x
        beq     @free
        lda     files + FP_BLOCK + 1,x
        beq     f_gone
        cmp     file_queue + 1          ; the first that waits: its file?
        bne     @next
        lda     files + FP_BLOCK,x
        cmp     file_queue
        bne     @next
        lda     #F_OPEN
        sta     file_step
        txa
        tay
        bpl     @take                   ; always: 0 or FP_SIZE
@free:
        txa
        tay
@next:
        txa
        sec
        sbc     #FP_SIZE
        tax
        bcs     @place
@take:
        tya
        pha
        ldx     #<FILE_QUEUE_AT
        jsr     io_take                 ; (r0: the block)
        pla
        tax                             ; its place, or none (below 0)
        bcc     f_rts                   ; none waits
        ldy     #RQ_UNIT                ; a command goes, whatever is open
        lda     (r0),y
        eor     #UNIT_DOS
        bne     @file
        ldx     #ASKED_MAX
        stx     asks
        ldx     #COMMAND_PLACE
@file:
        txa
        bpl     f_place
        ; fall through

; ------------------------------------------------------------------------
; Puts the block in r0 at the end of the files that wait.
; Changes r1 and r2.
; ------------------------------------------------------------------------
file_waits:
        lda     #<file_queue
        ldx     #>file_queue
        jsr     set_r1
        jmp     queue_r0
f_rts:
        rts

        ; The first that waited goes, in its place in files (X): a new
        ; one takes the place, with its drive, at its start. Then it is
        ; the one in flight, the kernel's requests its drive's and
        ; channel's, and its own request that channel's too.
f_place:
        stx     file_slot
        lda     file_step
        bne     f_work                  ; its file is open: on with it
        ldy     #RQ_DEVICE
        lda     (r0),y
        sta     files + FP_DRIVE,x
        lda     r0
        sta     files + FP_BLOCK,x
        lda     r0+1
        sta     files + FP_BLOCK + 1,x
        lda     #0
        sta     files + FP_AT,x
        sta     files + FP_AT + 1,x
        sta     files + FP_AT + 2,x
        sta     files + FP_AT + 3,x
f_work:
        lda     r0
        sta     file_flying
        lda     r0+1
        sta     file_flying + 1
        lda     #IO_OK                  ; an open file was opened well; a new
        sta     open_rq + RQ_ERROR      ; one's open says how it was
        jsr     f_units
        cpx     #COMMAND_PLACE          ; a command is sent as it is
        bne     @unit
        jmp     f_part
@unit:
        ldy     #RQ_UNIT
        sta     (r0),y
        ; fall through

; ------------------------------------------------------------------------
; On with the file in flight (r0: its block), open or not yet: how far
; its part lies from where the file stands says what is next.
; ------------------------------------------------------------------------
file_on:
        ldx     file_slot
        sec
        ldy     #RQ_POSITION
@far:
        lda     (r0),y
        sbc     files + FP_AT,x
        sta     a:$FFFF & (r1 - RQ_POSITION),y ; (r1 and r2: how far; the
                                ; address wraps into page 0)
        inx
        iny
        tya
        eor     #RQ_POSITION + 4
        bne     @far
        .assert r2 = r1 + 2, error, "file_on's four bytes"
        tax                             ; 0: there, nothing to pass over
        lda     r1+1
        ora     r2
        ora     r2+1
        bne     @most
        lda     r1
        beq     @pass
        cmp     #STATUS_MAX
        bcc     @some
@most:
        lda     #STATUS_MAX             ; so many passed over at a time
@some:
        tax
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
        ; file is closed first (file_work).
@read:
        lda     r2+1                    ; (below 0: before)
        bpl     @pass
        ldx     file_slot
        lda     #0
        sta     files + FP_BLOCK + 1,x
        sta     file_flying + 1
        jmp     queue_file

@pass:
        stx     pass_rq + RQ_LENGTH
        lda     file_step
        bne     @opened

        ; Opened: its name made, "@0:" before it when it is written,
        ; then ",", its type, ",", and R or W. Its block goes with the
        ; open: the extension looks whether a file written has room.
        lda     r0
        sta     open_rq + RQ_FILE
        lda     r0+1
        sta     open_rq + RQ_FILE + 1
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
        ldy     #FL_NAME + 1
        lda     (r0),y
        sta     r1+1
        dey
        lda     (r0),y
        sta     r1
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
        sta     open_rq + RQ_LENGTH
        lda     #<open_rq
        ldx     #>open_rq
        jsr     begin_io
        lda     file_flying
        sta     r0
        lda     file_flying + 1
        sta     r0+1

@opened:
        lda     pass_rq + RQ_LENGTH
        beq     f_part
        lda     #F_PASS                 ; passed over, into the status's text
        sta     file_step
        lda     #<pass_rq
        ldx     #>pass_rq
        jmp     begin_io

        ; The part itself, or a command.
f_part:
        lda     #F_PART
        sta     file_step
        lda     r0
        ldx     r0+1
        jsr     begin_io
        jmp     file_work               ; back already (a RAM disk): on

; ------------------------------------------------------------------------
; A command's status that did not come in time: the drive is still at it,
; and is asked again. One that came goes to the program, where its command
; was; then what came of it, as a file's.
;
; @param r0  the command's request
; ------------------------------------------------------------------------
f_command:
        lda     status_rq + RQ_ERROR
        cmp     #IO_TIMEOUT
        bne     @came
        dec     asks
        beq     @out
        jmp     f_status
@came:
        cmp     #IO_END + 1             ; no drive there: nothing to give
        bcs     @out
        jsr     status_ends
        ldy     #RQ_DATA + 1
        lda     (r0),y
        tax
        dey
        lda     (r0),y
        jsr     set_r1
        ldy     #$FF
@char:
        iny
        lda     status_text,y
        sta     (r1),y
        bne     @char
@out:
        jmp     f_result

; ------------------------------------------------------------------------
; Moves where the file in flight stands on.
;
; @param A  by how much, low byte (Y high byte)
; @return X  its place in files
; ------------------------------------------------------------------------
advance:
        ldx     file_slot
        clc
        adc     files + FP_AT,x
        sta     files + FP_AT,x
        tya
        adc     files + FP_AT + 1,x
        sta     files + FP_AT + 1,x
        bcc     @done
        inc     files + FP_AT + 2,x
        bne     @done
        inc     files + FP_AT + 3,x
@done:
        rts

; ------------------------------------------------------------------------
; Makes the kernel's requests an open file's: its drive, its channel.
;
; @param X  its place in files
; @return A  its channel
; ------------------------------------------------------------------------
f_units:
        lda     files + FP_DRIVE,x
        sta     open_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        sta     status_rq + RQ_DEVICE
        sta     pass_rq + RQ_DEVICE
        txa
        and     #3
        eor     #FILE_UNIT              ; 14, 13
        sta     open_rq + RQ_UNIT
        sta     close_rq + RQ_UNIT
        sta     pass_rq + RQ_UNIT
        rts

; ------------------------------------------------------------------------
; io_end's: the files that are cancelled (goes) leave the queue, and no
; block of theirs is told of again: a file left open by one is closed
; (file_work). The one in flight is left where it is: its own request is
; dropped by its extension as any other.
; Changes r0 to r3.
; ------------------------------------------------------------------------
file_drop:
        lda     #<file_queue
        ldx     #>file_queue
        jsr     set_r1
        jsr     io_drop
        ldx     #COMMAND_PLACE
@place:
        lda     files + FP_BLOCK,x
        sta     r2
        lda     files + FP_BLOCK + 1,x
        beq     @next
        sta     r2+1
        txa
        pha
        jsr     goes
        pla
        tax
        bcs     @next
        lda     #0
        sta     files + FP_BLOCK + 1,x
@next:
        txa
        sec
        sbc     #FP_SIZE
        tax
        bcs     @place
        ldx     file_slot               ; the one in flight, when it went
        lda     files + FP_BLOCK + 1,x
        bne     @done
        sta     file_flying + 1
@done:
        rts
