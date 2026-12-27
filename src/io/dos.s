; A drive's DOS from programs (jump table): its status read and a command
; sent, which wait, and a whole file read or written, which does not
; (read_file, write_file). One request and status buffer serve all programs, as only
; one is ever in here at a time, and a whole file as well: the status is
; not read while one is in flight.

        .include "event.inc"
        .include "view.inc"
        .include "request.inc"
        .include "controls.inc"
        .include "tag.inc"

        .export dos_status, dos_command, status_text
        .export read_file, write_file, file_work, file_drop

        .importzp r0, r1, r2, r3
        .import do_io, begin_io, io_queue, io_take, io_drop, reply_r0, goes
        .import file_queue, file_flying, FILE_QUEUE_AT
        .import ext_idle
        .import set_r1                  ; memory.s's

STATUS_UNIT     = 15            ; a drive's command channel
STATUS_MAX      = 40            ; its status: "62, FILE NOT FOUND,00,00"
FILE_UNIT       = 14            ; a whole file's channel
NAME_MAX        = 16            ; a file's name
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

; A whole file's open, with its name in status_text until the status is
; read into it, and its close.
open_rq:    REQUEST 8, FILE_UNIT, IO_OPEN, status_text, 0, 0
close_rq:   REQUEST 8, FILE_UNIT, IO_CLOSE, 0, 0, 0

; In the jump table's page, after its entries (jumptab.s keeps them off).
status_text     = FRAME_RATE - STATUS_MAX - 1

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

        ; Not while a whole file is in flight, or not yet told of: its
        ; status is read with this request, into this text.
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

        ldx     status_rq + RQ_ACTUAL           ; RETURNs become 0
@end:
        lda     #0
        sta     status_text,x
        dex
        bmi     @check
        lda     status_text,x
        cmp     #KEY_RETURN
        beq     @end
@check:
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
; Reads a whole file into a buffer, or writes one from it (jump table,
; read_file and write_file), and returns at once. The
; program names the file and a buffer in a file block (request.inc); the
; view in its RQ_REPLY is told with CM_IO_DONE when the file is done, or
; could not be: RQ_ERROR says which, and RQ_ACTUAL how much was read or
; written. RQ_DONE is 0 until then; a drive that does its work at once (a
; RAM disk) has it 1 when this returns, and the view is told all the same.
;
; The kernel opens the file, reads or writes it, closes it and reads the
; drive's status: four requests, handed to the drive's extension at once,
; so that no other program's come between them. One file is in flight at
; a time; the others wait in a queue, in the order they were asked for.
; io_cancel takes a file block as it takes a request: a file that waits
; is not begun, one in flight is left where it is and closed; neither is
; told of.
;
; @param A  the file block, low byte (X high byte)
; Changes r0 to r3.
; ------------------------------------------------------------------------
read_file:
        ldy     #IO_READ
        .byte   $2C                     ; bit: passes over write_file's ldy
write_file:
        ldy     #IO_WRITE
        sty     r3                      ; (io_queue keeps it)
        ldy     #<file_queue
        sty     r1
        ldy     #>file_queue
        sty     r1+1
        jsr     io_queue                ; (r0: the block)
        ldy     #RQ_DONE
        lda     #0
        sta     (r0),y
        ldy     #RQ_COMMAND
        lda     r3
        sta     (r0),y
        ; fall through

; ------------------------------------------------------------------------
; The whole files' work, from the event loop when idle (ext_idle): once
; the file in flight is done, the program is told what came of it; the
; time after, the next one that waits is begun. Between the two no file
; is in flight, which is when dos_status reads a status of its own.
; Changes r0 to r3.
; ------------------------------------------------------------------------
file_work:
        lda     status_rq + RQ_DONE
        beq     @idle                   ; in flight
        lda     file_flying + 1
        beq     @next                   ; none: or it was cancelled

        ; What came of it. A file not opened, or a drive that gave no
        ; status: that error. A status of 20 or more: IO_NO_FILE for 62,
        ; else IO_DRIVE. Else what its own request says, with IO_OK for
        ; all of it read or written, and IO_TOO_LONG for a file that goes
        ; on after RQ_LENGTH bytes read.
        sta     r0+1
        lda     file_flying
        sta     r0
        lda     #0
        sta     file_flying + 1         ; its reply goes out now
        lda     open_rq + RQ_ERROR
        cmp     #IO_END + 1
        bcs     @set
        lda     status_rq + RQ_ERROR
        cmp     #IO_END + 1
        bcs     @set
        lda     status_text
        cmp     #'2'
        bcc     @data
        ldx     #IO_DRIVE
        eor     #'6'
        bne     @said
        lda     status_text + 1
        cmp     #'2'
        bne     @said
        ldx     #IO_NO_FILE
@said:
        txa
        bne     @set                    ; always
@data:
        ldy     #RQ_ERROR
        lda     (r0),y
        cmp     #IO_END + 1
        bcs     @set                    ; it failed on the way
        .assert IO_READ + IO_END = IO_WRITE + IO_OK, error, "file_work tells all read from all written by one sum"
        ldy     #RQ_COMMAND
        adc     (r0),y                  ; (C clear)
        eor     #IO_READ + IO_END
        beq     @set
        lda     #IO_TOO_LONG
@set:
        ldy     #RQ_ERROR
        sta     (r0),y
        jmp     reply_r0

        ; The next one: its device and channel, and its name made:
        ; "@0:" before it when it is written, then ",", its type, ",",
        ; and R or W.
@next:
        ldx     #<FILE_QUEUE_AT
        jsr     io_take                 ; (r0: the block)
        bcs     @begin
@idle:
        rts
@begin:
        sta     file_flying
        stx     file_flying + 1
        ldy     #RQ_DEVICE
        lda     (r0),y
        sta     open_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        sta     status_rq + RQ_DEVICE
        .assert RQ_UNIT = RQ_DEVICE + 1 && RQ_COMMAND = RQ_UNIT + 1, error
        iny
        lda     #FILE_UNIT
        sta     (r0),y
        iny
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
        ldx     file_flying + 1
        jsr     begin_io
        lda     #<close_rq
        ldx     #>close_rq
        jsr     begin_io
        lda     #<status_rq
        ldx     #>status_rq
        jsr     begin_io
        jmp     file_work               ; done already, by a RAM disk: told

; ------------------------------------------------------------------------
; io_end's: the whole files that are cancelled (goes) leave the queue.
; The one in flight is no longer told of: its own request is dropped by
; its extension as any other, and the file is closed all the same.
; Changes r0 to r3.
; ------------------------------------------------------------------------
file_drop:
        lda     #<file_queue
        ldx     #>file_queue
        jsr     set_r1
        jsr     io_drop
        lda     file_flying
        sta     r2
        lda     file_flying + 1
        beq     @done
        sta     r2+1
        jsr     goes
        bcs     @done
        lda     #0
        sta     file_flying + 1
@done:
        rts
