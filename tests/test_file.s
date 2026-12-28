; Test of whole files (read_file and write_file, src/io/dos.s) under sim65, with the real
; requests (src/io/io.s), idle chain (src/io/ext.s) and allocator. The
; drives' extension is a stub that keeps its requests in a queue; the test
; serves them one at a time, each with the result it is to have, and sees
; what the kernel made of them: which requests a file is, in which order,
; what the program is told, and when; that files wait their turn; that
; do_io and dos_status neither begin one nor are disturbed by one; that a
; file cancelled, or of an owner that ends, is not told of; a file in
; parts: kept open between them, the bytes before a part passed over;
; and two files open at a time, each on its channel, worked on in the
; order their parts are asked for; and a file's block with its open, for
; the extension to see what a file written takes, and what the program
; is told when the extension refuses it; and commands to a drive, sent as
; files wait their turn, without one opened or closed.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: io dos ext frame o65 decrunch memory kext zp

        .include "memory.inc"
        .include "request.inc"

        .export _main
        .import _exit
        .import mem_init, mem_new_block
        .import read_file, write_file, begin_io, do_io, io_queue, io_drop, io_reply
        .import io_take_reply, io_cancel, dos_status, status_text
        .import ext_idle, idle_chain, io_lo, io_hi
        .import file_queue, file_flying, file_slot
        .import place_at, place_lo, place_hi, place_drive
        .importzp r0, r1

TEST_HEAP       = $8000
TEST_END        = TEST_HEAP + 2048
LOG_MAX         = 16            ; requests served that the log keeps
OWNER           = 5             ; the program that ends
ANOTHER         = 6             ; one that has no files

; What a request is, as the log keeps it: its unit in the high half, its
; command in the low.
AN_OPEN         = 14 * 16 + IO_OPEN
A_READ          = 14 * 16 + IO_READ
A_WRITE         = 14 * 16 + IO_WRITE
A_CLOSE         = 14 * 16 + IO_CLOSE
A_STATUS        = 15 * 16 + IO_READ
A_COMMAND       = 15 * 16 + IO_WRITE
ANOTHERS        = 2 * 16 + IO_READ      ; the request named other
; The same of the second file open at a time: the channel below.
OPEN_2          = 13 * 16 + IO_OPEN
READ_2          = 13 * 16 + IO_READ
WRITE_2         = 13 * 16 + IO_WRITE
CLOSE_2         = 13 * 16 + IO_CLOSE

; Where the first of the open files stands, and the second, a byte of
; each in turn; their blocks and drives.
FIRST           = 1
SECOND          = 2

        .segment "ZEROPAGE"

rq:         .res 2              ; the request served
p:          .res 2
status_now: .res 2              ; the text the drive's status has

        .segment "BSS"

check:      .res 1
drive:      .res 4              ; the drives' queue
give:       .res 1              ; serve: the error
gave:       .res 1              ; and how much was done
gave_hi:    .res 1              ; its high byte, for the next one served
auto:       .res 1              ; not 0: the drive serves one each idle time
at_once:    .res 1              ; not 0: it serves each as it comes
full:       .res 1              ; not 0: and then all that was asked for
idles:      .res 2              ; idle times counted
logged:     .res 1              ; how many were served
log_what:   .res LOG_MAX        ; what each was
log_lo:     .res LOG_MAX        ; and which
log_hi:     .res LOG_MAX
log_len:    .res LOG_MAX        ; how much it asked for, the low byte
log_data:   .res LOG_MAX        ; and where to, the low byte
log_dev:    .res LOG_MAX        ; and its drive
name_len:   .res 1              ; the last open's name
name_seen:  .res 40
open_device: .res 1             ; and its device,
file_seen:  .res 2              ; and the file block it came with
view:       .res 2              ; a view to tell: any address
buffer:     .res 4
app:        .res 2              ; the ending program's two file blocks
app2:       .res 2
twin:       .res 2              ; a block in another page than f6, its
                                ; address ending as f6's
room:       .res 512 + FL_SIZE  ; where it is
count:      .res 1
said:       .res COMMAND_STATUS + 2 ; a command, then its status

        .segment "DATA"

; device, command, type, name, data, length, reply
; f2 is written, the others are read (BEGIN).
f1:     FILE_BLOCK 8, 'S', name1, buffer, 100, view
f2:     FILE_BLOCK 9, 'P', name2, buffer, 60, view
f3:     FILE_BLOCK 8, 'U', name3, buffer, 10, 0         ; tells no one
f4:     FILE_BLOCK 11, 'S', name1, buffer, 10, view     ; no such drive
f5:     FILE_BLOCK 8, 'S', name1, buffer, 100, view     ; read in parts
f6:     FILE_BLOCK 9, 'P', name2, buffer, 60, view      ; written in parts
other:  REQUEST 8, 2, IO_READ, buffer, 4, 0
c1:     REQUEST 8, UNIT_DOS, IO_WRITE, said, 5, view
c2:     REQUEST 11, UNIT_DOS, IO_WRITE, said, 5, view   ; no such drive

        .segment "RODATA"

name1:      .byte "ABC", 0
name2:      .byte "SIXTEEN CHARS 16", 0
name3:      .byte "SEVENTEEN CHARS 17", 0
want1:      .byte "ABC,S,R"
WANT1       = * - want1
want2:      .byte "@0:SIXTEEN CHARS 16,P,W"
WANT2       = * - want2
want3:      .byte "SEVENTEEN CHARS ,U,R"
WANT3       = * - want3
want3w:     .byte "@0:SEVENTEEN CHARS ,U,W"
WANT3W      = * - want3w

s_ok:       .byte "00, OK,00,00", 13, 0
s_scratch:  .byte "01, FILES SCRATCHED,01,00", 13, 0
s_below:    .byte "19, NOT AN ERROR,00,00", 13, 0
s_read:     .byte "20,READ ERROR,18,00", 13, 0
s_protect:  .byte "26,WRITE PROTECT ON,18,00", 13, 0
s_missing:  .byte "62, FILE NOT FOUND,00,00", 13, 0
s_illegal:  .byte "66,ILLEGAL TRACK OR SECTOR,40,00", 13, 0
s_full:     .byte "72,DISK FULL,00,00", 13, 0

        .segment "CODE"

; Fails unless the byte at an address is the value.
.macro EXPECT address, value
        inc     check
        lda     address
        cmp     #<(value)
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless the request served as the n-th was this, and when a block
; is named that one.
.macro SERVED n, what, block
        EXPECT  log_what + n, what
    .ifnblank block
        EXPECT  log_lo + n, <(block)
        EXPECT  log_hi + n, >(block)
    .endif
.endmacro

; Fails unless the oldest reply waiting is this request's.
.macro REPLY_IS block
        inc     check
        jsr     io_take_reply
        bcs     :+
        jmp     fail
:       cmp     #<(block)
        beq     :+
        jmp     fail
:       cpx     #>(block)
        beq     :+
        jmp     fail
:
.endmacro

; Fails when a reply waits.
.macro NO_REPLY
        inc     check
        jsr     io_take_reply
        bcc     :+
        jmp     fail
:
.endmacro

; Fails unless so many requests are at the drive.
.macro AT_DRIVE many
        jsr     count_drive
        EXPECT  count, many
.endmacro

; Fails unless the last open's name was this.
.macro NAMED text, length
        EXPECT  name_len, length
        lda     #<text
        ldx     #>text
        jsr     name_is
.endmacro

; Begins a whole file: f2 is written, any other block read.
.macro BEGIN block
        lda     #<block
        ldx     #>block
    .if .xmatch ({block}, {f2})
        jsr     write_file
    .else
        jsr     read_file
    .endif
.endmacro

; Reads or writes a part of a file.
.macro READ block
        lda     #<block
        ldx     #>block
        jsr     read_file
.endmacro

.macro WRITE block
        lda     #<block
        ldx     #>block
        jsr     write_file
.endmacro

; Where in the file a block's part starts (below 65,536).
.macro AT block, position
        lda     #<(position)
        sta     block + RQ_POSITION
        lda     #>(position)
        sta     block + RQ_POSITION + 1
.endmacro

; Fails unless the request served as the n-th passed bytes over: a read
; of the files' unit, of so many bytes, into the status's text.
.macro PASSED n, length
        EXPECT  log_what + n, A_READ
        EXPECT  log_len + n, length
        EXPECT  log_data + n, <status_text
.endmacro

; A part asked for that fails, the file's open served and the block's
; own or the passing over's request given the error; closed, and told,
; which is a check.
.macro FAILS block, error
        READ    block
        SERVE   IO_OK
        SERVE   error
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        REPLY_IS block
.endmacro

; A file whose part is back: the idle time that begins its close and its
; status, and both served.
.macro SHUT
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
.endmacro

.macro CANCEL block
        lda     #<block
        ldx     #>block
        jsr     io_cancel
.endmacro

; Serves the drive's oldest request: its error, and how much was done.
.macro SERVE error, actual
        lda     #error
    .ifblank actual
        ldy     #0
    .else
        ldy     #actual
    .endif
        jsr     serve
.endmacro

.macro STATUS text
        lda     #<text
        sta     status_now
        lda     #>text
        sta     status_now + 1
.endmacro

; A whole file from its begin to the program told, which is a check: the
; open's error, the data's error and how much (nothing is asked for when
; the open failed), the idle time that begins
; the close and the status, and the status request's error.
.macro FLY block, opened, data, actual, status
        BEGIN   block
        SERVE   opened
    .if opened = IO_OK
        SERVE   data, actual
        jsr     ext_idle
    .endif
        SERVE   IO_OK
        SERVE   status
        jsr     ext_idle
        REPLY_IS block
.endmacro

; A whole file that was begun, with nothing wrong.
.macro LAND
        SERVE   IO_OK
        SERVE   IO_END, 3
        SHUT
.endmacro

.macro FORGET
        lda     #0
        sta     logged
.endmacro

_main:
        cld
        lda     #0
        sta     check
        sta     auto
        sta     at_once
        sta     full
        sta     gave_hi
        sta     logged
        sta     drive + 1
        ldx     #6
@clear:
        sta     file_queue,x            ; and file_flying, file_step
        dex
        bpl     @clear
        .assert file_flying = file_queue + 4, error
        sta     file_slot
        sta     place_drive + FIRST
        sta     place_drive + SECOND

        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0 + 1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1 + 1
        jsr     mem_init

        ; Drives 8 and 9, and their idle routine. Drive 11 is no one's.
        ldx     #1
@drives:
        lda     #<(take_request - 1)
        sta     io_lo,x
        lda     #>(take_request - 1)
        sta     io_hi,x
        dex
        bpl     @drives
        lda     #0
        sta     io_hi + 3
        lda     #<(drive_idle - 1)
        sta     idle_chain
        lda     #>(drive_idle - 1)
        sta     idle_chain + 1
        lda     #0
        sta     idle_chain + 3
        STATUS  s_ok

        jsr     a_file
        jsr     results
        jsr     names
        jsr     in_turn
        jsr     served_at_once
        jsr     waited
        jsr     cancelled
        jsr     owner_ends
        jsr     parts_read
        jsr     parts_written
        jsr     passes_over
        jsr     kept_cancelled
        jsr     kept_status
        jsr     parts_at_once
        jsr     two_open
        jsr     two_end
        jsr     open_says
        jsr     commands

        lda     #0
        tax
        jmp     _exit

fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; One file read: four requests, the open, then the block, the close and
; the status once that is back; the program hears of it when
; all four are done, and the idle time comes.
; ------------------------------------------------------------------------
a_file:
        ; 1 to 4: nothing waits, and the idle time begins nothing.
        jsr     ext_idle
        AT_DRIVE 0
        NO_REPLY
        EXPECT  file_flying + 1, 0
        EXPECT  f1 + RQ_DONE, 0

        ; 5 to 7: begun: the open is there, and the block not done.
        lda     #$FF
        sta     f1 + RQ_DONE
        sta     f1 + RQ_ERROR
        BEGIN   f1
        AT_DRIVE 1
        EXPECT  f1 + RQ_DONE, 0
        EXPECT  f1 + RQ_ERROR, 0

        ; 8 to 18: the open with the name, type and R, on the file's
        ; drive and the files' unit; the block itself, on that unit.
        SERVE   IO_OK
        SERVED  0, AN_OPEN
        EXPECT  open_device, 8
        NAMED   want1, WANT1
        SERVE   IO_END, 50
        SERVED  1, A_READ, f1
        EXPECT  f1 + RQ_DEVICE, 8
        EXPECT  f1 + RQ_DONE, 0         ; its own reply is not one
        NO_REPLY
        AT_DRIVE 0

        ; 19 to 25: the block is back: the idle time begins the close and the
        ; status, read into the kernel's text.
        jsr     ext_idle
        AT_DRIVE 2
        EXPECT  f1 + RQ_DONE, 0
        NO_REPLY
        SERVE   IO_OK
        SERVED  2, A_CLOSE
        SERVE   IO_OK
        SERVED  3, A_STATUS
        EXPECT  status_text, '0'
        EXPECT  status_text + 4, 'O'

        ; 26 to 29: all four done: not told before the idle time.
        AT_DRIVE 0
        EXPECT  f1 + RQ_DONE, 0
        NO_REPLY
        EXPECT  file_flying, <f1

        ; 30 to 37: told: done, all of it read, and how much; once.
        jsr     ext_idle
        EXPECT  f1 + RQ_DONE, 1
        EXPECT  f1 + RQ_ERROR, IO_OK
        EXPECT  f1 + RQ_ACTUAL, 50
        EXPECT  file_flying + 1, 0
        REPLY_IS f1
        NO_REPLY
        jsr     ext_idle
        AT_DRIVE 0
        NO_REPLY
        rts

; ------------------------------------------------------------------------
; What the program is told: the status request's error first, then the
; status, then the open's or the data's.
; ------------------------------------------------------------------------
results:
        ; 38 to 40: A file that goes on after the buffer.
        FLY     f1, IO_OK, IO_OK, 100, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_TOO_LONG
        EXPECT  f1 + RQ_ACTUAL, 100

        ; 41 to 45: A status below 20 is no error.
        STATUS  s_scratch
        FLY     f1, IO_OK, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_OK
        STATUS  s_below
        FLY     f1, IO_OK, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_OK
        EXPECT  status_text, '1'        ; and it is there to be read

        ; 46 to 56: 20 and more is one, whatever the data said: 62 is
        ; IO_NO_FILE, the others IO_DRIVE.
        STATUS  s_read
        FLY     f1, IO_OK, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_DRIVE
        STATUS  s_protect
        FLY     f1, IO_OK, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_DRIVE
        STATUS  s_missing
        FLY     f1, IO_OK, IO_TIMEOUT, 0, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_NO_FILE
        STATUS  s_illegal
        FLY     f1, IO_OK, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_DRIVE
        STATUS  s_full
        FLY     f1, IO_OK, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_DRIVE
        EXPECT  f1 + RQ_DONE, 1

        ; 57 to 60: the open's error, when the status has none.
        STATUS  s_ok
        FLY     f1, IO_TIMEOUT, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_TIMEOUT
        STATUS  s_missing
        FLY     f1, IO_TIMEOUT, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_NO_FILE

        ; 61 to 64: the status request's, before its text and the data.
        FLY     f1, IO_OK, IO_END, 9, IO_NO_DEVICE
        EXPECT  f1 + RQ_ERROR, IO_NO_DEVICE
        STATUS  s_ok
        FLY     f1, IO_OK, IO_END, 9, IO_TIMEOUT
        EXPECT  f1 + RQ_ERROR, IO_TIMEOUT

        ; 65 to 68: the data's.
        FLY     f1, IO_OK, IO_NO_DEVICE, 0, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_NO_DEVICE
        FLY     f1, IO_OK, IO_TIMEOUT, 7, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_TIMEOUT

        ; 69 to 75: A drive no extension has: said, and told, at once.
        lda     #0
        sta     f4 + RQ_ERROR
        BEGIN   f4
        AT_DRIVE 0
        EXPECT  f4 + RQ_DONE, 1
        EXPECT  f4 + RQ_ERROR, IO_NO_DEVICE
        EXPECT  file_flying + 1, 0
        REPLY_IS f4
        NO_REPLY
        jsr     ext_idle
        NO_REPLY
        rts

; ------------------------------------------------------------------------
; A file written: "@0:" before the name, its type, W; all of it written
; is IO_OK. A name of 16 characters, and a longer one cut there. A block
; with no view to tell is done, and no reply waits.
; ------------------------------------------------------------------------
names:
        ; 76 to 84: written, on drive 9.
        FORGET
        BEGIN   f2
        SERVE   IO_OK
        EXPECT  open_device, 9
        NAMED   want2, WANT2
        SERVE   IO_OK, 60
        SERVED  1, A_WRITE, f2
        SHUT
        jsr     ext_idle
        EXPECT  f2 + RQ_ERROR, IO_OK
        EXPECT  f2 + RQ_ACTUAL, 60
        REPLY_IS f2

        ; 85 to 90: A name cut at 16 characters, and no one told.
        BEGIN   f3
        SERVE   IO_OK
        EXPECT  open_device, 8
        NAMED   want3, WANT3
        SERVE   IO_END, 10
        SHUT
        jsr     ext_idle
        EXPECT  f3 + RQ_DONE, 1
        EXPECT  f3 + RQ_ERROR, IO_OK
        NO_REPLY

        ; 91 to 105: the call says whether a block is read or written, not what the
        ; block held: the one just read, written, and then read again.
        FORGET
        EXPECT  f3 + RQ_COMMAND, IO_READ
        lda     #<f3
        ldx     #>f3
        jsr     write_file
        EXPECT  f3 + RQ_COMMAND, IO_WRITE
        SERVE   IO_OK
        NAMED   want3w, WANT3W
        SERVE   IO_OK, 10
        SERVED  1, A_WRITE, f3
        SHUT
        jsr     ext_idle
        EXPECT  f3 + RQ_ERROR, IO_OK
        FORGET
        BEGIN   f3
        EXPECT  f3 + RQ_COMMAND, IO_READ
        SERVE   IO_OK
        NAMED   want3, WANT3
        SERVE   IO_END, 10
        SERVED  1, A_READ, f3
        SHUT
        jsr     ext_idle
        EXPECT  f3 + RQ_ERROR, IO_OK
        rts

; ------------------------------------------------------------------------
; Files wait their turn, in the order they were asked for. The next is
; begun the idle time after the last was told, so that the drive's status
; is still there when the program hears of its file.
; ------------------------------------------------------------------------
in_turn:
        ; 106 to 111: three asked for: the first one's four are there.
        FORGET
        BEGIN   f1
        BEGIN   f2
        BEGIN   f3
        AT_DRIVE 1
        EXPECT  f2 + RQ_DONE, 0
        EXPECT  f3 + RQ_DONE, 0
        STATUS  s_missing
        SERVE   IO_OK
        SERVE   IO_TIMEOUT
        SERVED  1, A_READ, f1
        SHUT

        ; 112 to 117: told; the next not begun, and the status there.
        jsr     ext_idle
        EXPECT  f1 + RQ_ERROR, IO_NO_FILE
        AT_DRIVE 0
        EXPECT  status_text, '6'
        EXPECT  status_text + 1, '2'
        EXPECT  status_text + 4, 'F'
        REPLY_IS f1

        ; 118 to 129: the second, on its drive: the open, close and status
        ; too.
        STATUS  s_ok
        FORGET
        jsr     ext_idle
        AT_DRIVE 1
        jsr     devices_9
        SERVE   IO_OK
        NAMED   want2, WANT2
        SERVE   IO_OK, 60
        SERVED  1, A_WRITE, f2
        jsr     ext_idle
        AT_DRIVE 2
        jsr     devices_9
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f2 + RQ_ERROR, IO_OK
        REPLY_IS f2
        AT_DRIVE 0

        ; 130 to 135: and the third.
        FORGET
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK
        SERVE   IO_END, 10
        SERVED  1, A_READ, f3
        SHUT
        jsr     ext_idle
        EXPECT  f3 + RQ_DONE, 1
        jsr     ext_idle
        AT_DRIVE 0
        rts

; ------------------------------------------------------------------------
; A drive that does each request as it comes (a RAM disk): the file is
; done, and told of, when read_file returns; the next one asked for is
; begun at once, and one asked for behind a file in flight waits as ever.
; ------------------------------------------------------------------------
served_at_once:
        ; 136 to 152: begun, done and told of in one call, one after the other.
        FORGET
        inc     at_once
        BEGIN   f1
        EXPECT  logged, 4
        SERVED  1, A_READ, f1
        SERVED  3, A_STATUS
        EXPECT  f1 + RQ_DONE, 1
        EXPECT  f1 + RQ_ERROR, IO_TOO_LONG ; (the drive served it with IO_OK)
        EXPECT  file_flying + 1, 0
        BEGIN   f2
        EXPECT  logged, 8
        SERVED  5, A_WRITE, f2
        EXPECT  f2 + RQ_DONE, 1
        EXPECT  f2 + RQ_ERROR, IO_OK
        REPLY_IS f1
        REPLY_IS f2
        NO_REPLY
        dec     at_once

        ; 153 to 159: behind a file in flight on a drive that takes its time.
        FORGET
        BEGIN   f1
        inc     at_once
        BEGIN   f2
        EXPECT  f2 + RQ_DONE, 0
        EXPECT  logged, 0
        dec     at_once
        LAND
        jsr     ext_idle
        REPLY_IS f1
        inc     at_once
        jsr     ext_idle                ; f2: begun, and done
        dec     at_once
        EXPECT  f2 + RQ_DONE, 1
        REPLY_IS f2
        jsr     ext_idle
        AT_DRIVE 0
        NO_REPLY
        rts

; Fails unless every request at the drive is for drive 9.
devices_9:
        inc     check
        lda     drive
        sta     rq
        lda     drive + 1
@request:
        sta     rq + 1
        ldy     #RQ_DEVICE
        lda     (rq),y
        cmp     #9
        bne     @fail
        ldy     #RQ_NEXT
        lda     (rq),y
        tax
        iny
        lda     (rq),y
        stx     rq
        bne     @request
        rts
@fail:
        jmp     fail

; ------------------------------------------------------------------------
; do_io waits for its request behind a file's, and neither closes the
; file, tells of it nor begins the next. dos_status waits until the file
; in flight is told of, as it reads with the file's request into the
; file's text, and begins none either.
; ------------------------------------------------------------------------
waited:
        ; 160 to 170: do_io behind f1's open: that and its own served; f1's
        ; part and f2 are not begun.
        FORGET
        BEGIN   f1
        BEGIN   f2
        inc     auto
        lda     #<other
        ldx     #>other
        jsr     do_io
        dec     auto
        EXPECT  logged, 2
        SERVED  0, AN_OPEN
        SERVED  1, ANOTHERS, other
        EXPECT  other + RQ_DONE, 1
        EXPECT  f1 + RQ_DONE, 0
        AT_DRIVE 0
        NO_REPLY

        ; 171 to 176: the idle time begins f1's part, the next closes it, the
        ; one after tells of it, and then f2 is begun.
        jsr     ext_idle
        SERVE   IO_OK
        SERVED  2, A_READ, f1
        jsr     ext_idle
        AT_DRIVE 2
        EXPECT  f1 + RQ_DONE, 0
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f1 + RQ_DONE, 1
        EXPECT  f1 + RQ_ERROR, IO_TOO_LONG ; (the drive served it with IO_OK)
        REPLY_IS f1
        jsr     ext_idle
        AT_DRIVE 1

        ; 177 to 185: dos_status with f2 in flight and f3 waiting: f2's
        ; four, then the status again; f2 told, f3 not begun.
        BEGIN   f3
        FORGET
        inc     auto
        lda     #8
        jsr     dos_status
        dec     auto
        inc     check
        bcc     :+
        jmp     fail
:       EXPECT  logged, 5
        SERVED  1, A_WRITE, f2
        SERVED  4, A_STATUS
        EXPECT  f2 + RQ_DONE, 1
        REPLY_IS f2
        EXPECT  f3 + RQ_DONE, 0
        AT_DRIVE 0

        ; 186 to 197: the file in flight cancelled, its file still open:
        ; the status is read behind the open. Once its close and status
        ; are under way, not before the file's own status request is
        ; done.
        jsr     ext_idle                ; f3
        AT_DRIVE 1
        CANCEL  f3
        AT_DRIVE 1
        FORGET
        inc     auto
        lda     #8
        jsr     dos_status
        dec     auto
        EXPECT  logged, 2
        SERVED  0, AN_OPEN
        SERVED  1, A_STATUS
        NO_REPLY
        jsr     ext_idle
        AT_DRIVE 2
        inc     auto
        lda     #8
        jsr     dos_status
        dec     auto
        EXPECT  logged, 5
        SERVED  2, A_CLOSE
        SERVED  3, A_STATUS
        SERVED  4, A_STATUS
        NO_REPLY

        ; 198, 199: dos_status with no file: just the status.
        FORGET
        inc     auto
        lda     #8
        jsr     dos_status
        dec     auto
        EXPECT  logged, 1
        jsr     ext_idle
        AT_DRIVE 0
        rts

; ------------------------------------------------------------------------
; A file cancelled (io_cancel with its block) is not told of: one that
; waits is not begun, one in flight leaves the drive and its file is
; closed all the same, one that is done but not told of is forgotten, and
; one told of loses its reply. The others go on in their order.
; ------------------------------------------------------------------------
cancelled:
        ; 200 to 204: one that waits, between two others.
        lda     #0
        sta     f3 + RQ_DONE
        BEGIN   f1
        BEGIN   f2
        BEGIN   f3
        CANCEL  f2
        AT_DRIVE 1                      ; f1 flies on
        LAND
        jsr     ext_idle
        REPLY_IS f1
        FORGET
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK
        NAMED   want3, WANT3            ; f3 is the next

        ; 205 to 213: F3 in flight: its own request leaves the drive, the
        ; close and the status stay; it is not told of.
        CANCEL  f3
        AT_DRIVE 0
        EXPECT  file_flying + 1, 0
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  1, A_CLOSE
        SERVE   IO_OK
        SERVED  2, A_STATUS
        jsr     ext_idle
        jsr     ext_idle
        EXPECT  f3 + RQ_DONE, 0
        EXPECT  f2 + RQ_DONE, 0
        NO_REPLY
        AT_DRIVE 0

        ; 214 to 217: until the close and status are done no other is
        ; begun.
        BEGIN   f3
        SERVE   IO_OK
        CANCEL  f3
        BEGIN   f1
        AT_DRIVE 2
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle                ; f1
        AT_DRIVE 1
        EXPECT  file_flying, <f1

        ; 218 to 221: done, not yet told of: forgotten.
        LAND
        CANCEL  f1
        EXPECT  file_flying + 1, 0
        jsr     ext_idle
        EXPECT  f1 + RQ_DONE, 0
        NO_REPLY
        AT_DRIVE 0

        ; 222, 223: told of, the reply not yet taken: it goes.
        BEGIN   f1
        LAND
        jsr     ext_idle
        EXPECT  f1 + RQ_DONE, 1
        CANCEL  f1
        NO_REPLY

        ; 224 to 226: A request cancelled that is no file changes
        ; nothing.
        BEGIN   f1
        BEGIN   f2
        CANCEL  other
        AT_DRIVE 1
        EXPECT  file_flying, <f1
        LAND
        jsr     ext_idle
        jsr     ext_idle
        AT_DRIVE 1                      ; f2
        LAND
        jsr     ext_idle
        jsr     io_take_reply
        jsr     io_take_reply
        rts

; ------------------------------------------------------------------------
; An owner that ends (io_cancel with no request): the files whose block,
; or whose view to tell, is in its memory are gone, in flight or waiting;
; another's go on.
; ------------------------------------------------------------------------
owner_ends:
        lda     #FL_SIZE * 2
        ldx     #0
        ldy     #OWNER
        jsr     mem_new_block
        sta     app
        sta     p
        stx     app + 1
        stx     p + 1
        clc
        adc     #FL_SIZE
        sta     app2
        txa
        adc     #0
        sta     app2 + 1
        ldy     #FL_SIZE * 2 - 1
@copy:
        lda     f1,y                    ; f1, and f2
        sta     (p),y
        dey
        bpl     @copy
        .assert f2 = f1 + FL_SIZE, error
        lda     app                     ; f3: its view is the program's
        sta     f3 + RQ_REPLY
        lda     app + 1
        sta     f3 + RQ_REPLY + 1
        lda     #0
        sta     f3 + RQ_DONE

        ; 227 to 229: the program's first in flight, its second, f3 and
        ; f2 waiting. Another owner's end changes nothing.
        lda     app
        ldx     app + 1
        jsr     read_file
        lda     app2
        ldx     app2 + 1
        jsr     write_file
        BEGIN   f3
        BEGIN   f2
        ldx     #0
        ldy     #ANOTHER
        jsr     io_cancel
        AT_DRIVE 1
        EXPECT  file_flying + 1, >TEST_HEAP
        EXPECT  file_queue + 1, >TEST_HEAP

        ; 230 to 242: its own end: its block leaves the drive, and when
        ; the close and status are done f2 is the next.
        ldx     #0
        ldy     #OWNER
        jsr     io_cancel
        AT_DRIVE 1
        EXPECT  file_flying + 1, 0
        EXPECT  file_queue, <f2
        EXPECT  file_queue + 1, >f2
        SERVE   IO_OK
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVE   IO_OK
        FORGET
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK
        SERVE   IO_OK, 60
        SERVED  1, A_WRITE, f2
        SHUT
        jsr     ext_idle
        REPLY_IS f2
        EXPECT  f3 + RQ_DONE, 0
        jsr     ext_idle
        AT_DRIVE 0
        NO_REPLY
        rts

; ------------------------------------------------------------------------
; A file read in parts (FL_MORE): it is opened for the first; each part is
; told of once its own request is back and the idle time comes; and the
; file stays open, the others waiting, until a part reaches its end. Then
; it is closed, its status read, and the program told.
; ------------------------------------------------------------------------
parts_read:
        ; 243 to 253: the first part: the open and the block, nothing else; what
        ; the block held of an earlier file is gone.
        FORGET
        STATUS  s_ok
        lda     #1
        sta     f5 + FL_MORE
        lda     #$FF
        sta     f5 + RQ_ACTUAL
        READ    f5
        AT_DRIVE 1
        EXPECT  f5 + RQ_ACTUAL, 0
        SERVE   IO_OK
        SERVED  0, AN_OPEN
        NAMED   want1, WANT1
        SERVE   IO_OK, 100
        SERVED  1, A_READ, f5
        EXPECT  f5 + RQ_DONE, 0
        NO_REPLY
        AT_DRIVE 0

        ; 254 to 265: told at the idle time: the file goes on. It is not closed:
        ; no longer in flight, it has its place among the open files,
        ; where the kernel knows its block, its drive and where it
        ; stands.
        jsr     ext_idle
        EXPECT  f5 + RQ_DONE, 1
        EXPECT  f5 + RQ_ERROR, IO_TOO_LONG
        EXPECT  f5 + RQ_ACTUAL, 100
        REPLY_IS f5
        NO_REPLY
        AT_DRIVE 0
        EXPECT  file_flying + 1, 0
        EXPECT  place_lo + FIRST, <f5
        EXPECT  place_hi + FIRST, >f5
        EXPECT  place_drive + FIRST, 8
        EXPECT  place_at + FIRST, 100
        EXPECT  f5 + RQ_UNIT, 14

        ; 266 to 274: the block's place is moved on past the part: asked for again
        ; as it is, it gives the part after it. A part of 300 bytes
        ; moves it on by as many.
        EXPECT  f5 + RQ_POSITION, 100
        EXPECT  f5 + RQ_POSITION + 1, 0
        READ    f5
        lda     #>300
        sta     gave_hi
        SERVE   IO_OK, <300
        jsr     ext_idle
        EXPECT  f5 + RQ_ACTUAL + 1, >300
        EXPECT  place_at + FIRST, <400
        EXPECT  place_at + FIRST + 2, >400
        EXPECT  f5 + RQ_POSITION, <400
        EXPECT  f5 + RQ_POSITION + 1, >400
        REPLY_IS f5
        READ    f5
        SERVE   IO_OK, 0
        jsr     ext_idle
        REPLY_IS f5
        lda     #100
        sta     place_at + FIRST
        lda     #0
        sta     place_at + FIRST + 2

        ; 275 to 292: another file is begun while it is open: in the second place,
        ; on the channel below, where its close goes too; the first one's
        ; place is as it was.
        FORGET
        BEGIN   f1
        AT_DRIVE 1
        SERVE   IO_OK
        SERVED  0, OPEN_2
        SERVE   IO_END, 3
        SERVED  1, READ_2, f1
        EXPECT  f1 + RQ_UNIT, 13
        EXPECT  place_lo + SECOND, <f1
        EXPECT  place_drive + SECOND, 8
        EXPECT  file_flying, <f1
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  2, CLOSE_2
        SERVE   IO_OK
        SERVED  3, A_STATUS
        jsr     ext_idle
        EXPECT  f1 + RQ_ERROR, IO_OK
        REPLY_IS f1
        EXPECT  place_drive + SECOND, 0
        EXPECT  place_drive + FIRST, 8
        EXPECT  place_lo + FIRST, <f5
        EXPECT  place_at + FIRST, 100

        ; 293 to 301: the part after it: the block alone.
        FORGET
        AT      f5, 100
        READ    f5
        EXPECT  f5 + RQ_DONE, 0
        AT_DRIVE 1
        SERVE   IO_OK, 100
        SERVED  0, A_READ, f5
        jsr     ext_idle
        EXPECT  f5 + RQ_ERROR, IO_TOO_LONG
        REPLY_IS f5
        EXPECT  place_at + FIRST, 200
        AT_DRIVE 0

        ; 302 to 314: the last: the file's end. Not told yet: closed, and its
        ; status read, first. The block's place stays at the last part.
        FORGET
        EXPECT  f5 + RQ_POSITION, 200
        READ    f5
        SERVE   IO_END, 30
        EXPECT  f5 + RQ_DONE, 0
        jsr     ext_idle
        AT_DRIVE 2
        EXPECT  f5 + RQ_DONE, 0
        NO_REPLY
        SERVE   IO_OK
        SERVED  1, A_CLOSE
        SERVE   IO_OK
        SERVED  2, A_STATUS
        jsr     ext_idle
        EXPECT  f5 + RQ_DONE, 1
        EXPECT  f5 + RQ_ERROR, IO_OK
        EXPECT  f5 + RQ_ACTUAL, 30
        EXPECT  f5 + RQ_POSITION, 200
        EXPECT  file_flying + 1, 0
        REPLY_IS f5

        ; 315, 316: its place is free, and nothing more comes.
        EXPECT  place_drive + FIRST, 0
        jsr     ext_idle
        AT_DRIVE 0

        ; 317 to 325: A part that fails: closed, and the status says what it
        ; was: 20 and more IO_DRIVE, 62 IO_NO_FILE, else the part's own error.
        AT      f5, 0
        STATUS  s_read
        FAILS   f5, IO_TIMEOUT
        EXPECT  f5 + RQ_ERROR, IO_DRIVE
        EXPECT  file_flying + 1, 0
        STATUS  s_missing
        FAILS   f5, IO_NO_DEVICE
        EXPECT  f5 + RQ_ERROR, IO_NO_FILE
        STATUS  s_ok
        FAILS   f5, IO_TIMEOUT
        EXPECT  f5 + RQ_ERROR, IO_TIMEOUT
        jsr     ext_idle
        AT_DRIVE 0
        NO_REPLY
        rts

; ------------------------------------------------------------------------
; A file written in parts: each part written is told of with IO_OK and
; the file kept open; the part without FL_MORE takes the close and the
; status with it. A part that does not follow the one before it is
; refused, and so is a new file not written from its start.
; ------------------------------------------------------------------------
parts_written:
        ; 326 to 340: the first: the open, with "@0:" and W, and the block.
        FORGET
        lda     #1
        sta     f6 + FL_MORE
        WRITE   f6
        AT_DRIVE 1
        SERVE   IO_OK
        EXPECT  open_device, 9
        NAMED   want2, WANT2
        SERVE   IO_OK, 60
        SERVED  1, A_WRITE, f6
        jsr     ext_idle
        EXPECT  f6 + RQ_DONE, 1
        EXPECT  f6 + RQ_ERROR, IO_OK
        EXPECT  f6 + RQ_ACTUAL, 60
        REPLY_IS f6
        AT_DRIVE 0
        EXPECT  file_flying + 1, 0
        EXPECT  place_lo + FIRST, <f6
        EXPECT  place_drive + FIRST, 9

        ; 341 to 348: the next: the block alone, its place moved on.
        FORGET
        EXPECT  f6 + RQ_POSITION, 60
        WRITE   f6
        AT_DRIVE 1
        SERVE   IO_OK, 60
        SERVED  0, A_WRITE, f6
        jsr     ext_idle
        EXPECT  f6 + RQ_ERROR, IO_OK
        REPLY_IS f6
        EXPECT  place_at + FIRST, 120

        ; 349 to 355: the last, without FL_MORE: the block, the close and the
        ; status at once; a disk that is full at the close is said.
        FORGET
        EXPECT  f6 + RQ_POSITION, 120
        lda     #0
        sta     f6 + FL_MORE
        WRITE   f6
        AT_DRIVE 1
        SERVE   IO_OK, 60
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  1, A_CLOSE
        STATUS  s_full
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f6 + RQ_ERROR, IO_DRIVE
        EXPECT  file_flying + 1, 0
        REPLY_IS f6
        STATUS  s_ok

        ; 356 to 369: A part elsewhere, further on: refused, nothing written. The
        ; file ends there: closed, its status read, and its program told
        ; then.
        lda     #1
        sta     f6 + FL_MORE
        AT      f6, 0
        WRITE   f6
        SERVE   IO_OK
        SERVE   IO_OK, 60
        jsr     ext_idle
        REPLY_IS f6
        FORGET
        AT      f6, 61
        lda     #$FF
        sta     f6 + RQ_ACTUAL
        WRITE   f6
        EXPECT  f6 + RQ_DONE, 0
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  0, A_CLOSE
        SERVE   IO_OK
        SERVED  1, A_STATUS
        NO_REPLY
        jsr     ext_idle
        EXPECT  f6 + RQ_DONE, 1
        EXPECT  f6 + RQ_ERROR, IO_BAD_COMMAND
        EXPECT  f6 + RQ_ACTUAL, 0
        EXPECT  file_flying + 1, 0
        EXPECT  place_drive + FIRST, 0
        REPLY_IS f6
        jsr     ext_idle
        NO_REPLY
        AT_DRIVE 0

        ; 370 to 375: and before where the file stands: its start again.
        AT      f6, 0
        WRITE   f6
        SERVE   IO_OK
        SERVE   IO_OK, 60
        jsr     ext_idle
        REPLY_IS f6
        AT      f6, 0
        WRITE   f6
        AT_DRIVE 2
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f6 + RQ_ERROR, IO_BAD_COMMAND
        EXPECT  file_flying + 1, 0
        REPLY_IS f6
        jsr     ext_idle
        AT_DRIVE 0

        ; 376 to 386: A new file not written from its start: refused, and not
        ; opened (an open would take the place of the file there): its
        ; channel is closed and the status read, as for any file that
        ; ends, and its program told then.
        FORGET
        AT      f6, 5
        WRITE   f6
        EXPECT  f6 + RQ_DONE, 0
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  0, A_CLOSE
        SERVE   IO_OK
        SERVED  1, A_STATUS
        jsr     ext_idle
        EXPECT  f6 + RQ_DONE, 1
        EXPECT  f6 + RQ_ERROR, IO_BAD_COMMAND
        EXPECT  file_flying + 1, 0
        EXPECT  place_drive + FIRST, 0
        REPLY_IS f6
        jsr     ext_idle
        AT_DRIVE 0
        EXPECT  logged, 2

        ; 387 to 389: all four bytes of the place count.
        AT      f6, 0
        lda     #1
        sta     f6 + RQ_POSITION + 3
        WRITE   f6
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f6 + RQ_ERROR, IO_BAD_COMMAND
        AT_DRIVE 0
        REPLY_IS f6
        lda     #0
        sta     f6 + RQ_POSITION + 3
        sta     f6 + FL_MORE
        rts

; ------------------------------------------------------------------------
; A part read that is not where the file stands: the bytes before it are
; passed over, read into the status's text 40 at a time, one read each
; idle time; a part before where a file kept open stands has the file
; closed and opened again.
; ------------------------------------------------------------------------
passes_over:
        ; 390 to 413: A new file read from byte 100 on: opened; 40, 40 and 20
        ; passed over; then the part with the close and the status.
        FORGET
        lda     #0
        sta     f5 + FL_MORE
        AT      f5, 100
        READ    f5
        AT_DRIVE 1
        SERVE   IO_OK
        SERVED  0, AN_OPEN
        jsr     ext_idle
        AT_DRIVE 1
        EXPECT  place_at + FIRST, 0
        SERVE   IO_OK, 40
        PASSED  1, 40
        EXPECT  f5 + RQ_DONE, 0
        AT_DRIVE 0
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK, 40
        PASSED  2, 40
        jsr     ext_idle
        SERVE   IO_OK, 20
        PASSED  3, 20
        NO_REPLY
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_END, 50
        SERVED  4, A_READ, f5
        SHUT
        jsr     ext_idle
        EXPECT  f5 + RQ_ERROR, IO_OK
        EXPECT  f5 + RQ_ACTUAL, 50
        REPLY_IS f5

        ; 414 to 421: A drive that gives fewer than asked for: what is left is
        ; asked for again.
        FORGET
        AT      f5, 50
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 25
        PASSED  1, 40
        jsr     ext_idle
        SERVE   IO_OK, 25
        PASSED  2, 25
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_END, 3
        SHUT
        jsr     ext_idle
        REPLY_IS f5

        ; 422 to 426: on another drive: the bytes are passed over there.
        lda     #9
        sta     f5 + RQ_DEVICE
        AT      f5, 10
        READ    f5
        AT_DRIVE 1
        jsr     devices_9
        SERVE   IO_OK
        SERVE   IO_OK, 10
        jsr     ext_idle
        AT_DRIVE 1
        jsr     devices_9
        SERVE   IO_END, 3
        SHUT
        jsr     ext_idle
        REPLY_IS f5
        lda     #8
        sta     f5 + RQ_DEVICE

        ; 427 to 432: the file ends before the part: nothing of it is read,
        ; which is no error; closed, and told.
        FORGET
        AT      f5, 100
        READ    f5
        SERVE   IO_OK
        SERVE   IO_END, 30
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  2, A_CLOSE
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f5 + RQ_ERROR, IO_OK
        EXPECT  f5 + RQ_ACTUAL, 0
        EXPECT  f5 + RQ_DONE, 1
        REPLY_IS f5

        ; 433 to 437: passing over fails: a file that is not there, and a drive
        ; that stops answering.
        STATUS  s_missing
        FAILS   f5, IO_NO_DEVICE
        EXPECT  f5 + RQ_ERROR, IO_NO_FILE
        STATUS  s_ok
        FAILS   f5, IO_TIMEOUT
        EXPECT  f5 + RQ_ERROR, IO_TIMEOUT
        EXPECT  f5 + RQ_ACTUAL, 0

        ; 438 to 452: further on in a file kept open: passed over, with no open.
        lda     #1
        sta     f5 + FL_MORE
        AT      f5, 0
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 100
        jsr     ext_idle
        REPLY_IS f5
        FORGET
        AT      f5, 150
        READ    f5
        AT_DRIVE 1
        SERVE   IO_OK, 40
        PASSED  0, 40
        jsr     ext_idle
        SERVE   IO_OK, 10
        PASSED  1, 10
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK, 100
        SERVED  2, A_READ, f5
        jsr     ext_idle
        EXPECT  f5 + RQ_ERROR, IO_TOO_LONG
        REPLY_IS f5
        EXPECT  place_at + FIRST, 250

        ; 453 to 471: before where it stands: closed and its status read; then
        ; begun as a new file: opened, 30 passed over, the part.
        FORGET
        AT      f5, 30
        READ    f5
        EXPECT  f5 + RQ_DONE, 0
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  0, A_CLOSE
        SERVE   IO_OK
        SERVED  1, A_STATUS
        NO_REPLY
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK
        SERVED  2, AN_OPEN
        NAMED   want1, WANT1
        SERVE   IO_OK, 30
        PASSED  3, 30
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_END, 9
        SERVED  4, A_READ, f5
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f5 + RQ_ERROR, IO_OK
        EXPECT  f5 + RQ_ACTUAL, 9
        REPLY_IS f5

        ; 472 to 480: far into a file, on a drive that serves each request as it
        ; comes: 65,541 bytes are 1,638 times 40 and 21, one read each
        ; idle time, and the part itself at the last.
        lda     #$05
        sta     f5 + RQ_POSITION
        lda     #0
        sta     f5 + RQ_POSITION + 1
        sta     idles
        sta     idles + 1
        lda     #1
        sta     f5 + RQ_POSITION + 2
        inc     at_once
        inc     full
        READ    f5
@idle:
        FORGET
        jsr     ext_idle
        inc     idles
        bne     :+
        inc     idles + 1
:       lda     f5 + RQ_DONE
        bne     @there
        lda     idles + 1
        cmp     #8
        bcc     @idle
@there:
        EXPECT  idles, <1639
        EXPECT  idles + 1, >1639
        EXPECT  f5 + RQ_ERROR, IO_TOO_LONG
        EXPECT  f5 + RQ_ACTUAL, 100
        EXPECT  place_at + FIRST, $69
        EXPECT  place_at + FIRST + 2, 0
        EXPECT  place_at + FIRST + 4, 1
        EXPECT  place_at + FIRST + 6, 0
        REPLY_IS f5

        ; 481 to 486: and on from there: the block alone.
        FORGET
        lda     #$69
        sta     f5 + RQ_POSITION
        READ    f5
        EXPECT  logged, 1
        SERVED  0, A_READ, f5
        EXPECT  f5 + RQ_DONE, 1
        REPLY_IS f5

        ; 487 to 497: where the file stands is four bytes: a part that ends at byte
        ; 16,777,216 (the place set by hand, as the file is not that
        ; long).
        lda     #$9C
        sta     place_at + FIRST
        sta     f5 + RQ_POSITION
        lda     #$FF
        sta     place_at + FIRST + 2
        sta     place_at + FIRST + 4
        sta     f5 + RQ_POSITION + 1
        sta     f5 + RQ_POSITION + 2
        FORGET
        READ    f5
        EXPECT  logged, 1
        EXPECT  place_at + FIRST, 0
        EXPECT  place_at + FIRST + 2, 0
        EXPECT  place_at + FIRST + 4, 0
        EXPECT  place_at + FIRST + 6, 1
        EXPECT  f5 + RQ_POSITION, 0
        EXPECT  f5 + RQ_POSITION + 1, 0
        EXPECT  f5 + RQ_POSITION + 2, 0
        EXPECT  f5 + RQ_POSITION + 3, 1
        REPLY_IS f5
        dec     at_once
        dec     full
        lda     #0
        sta     f5 + RQ_POSITION + 1
        sta     f5 + RQ_POSITION + 2
        sta     f5 + RQ_POSITION + 3
        CANCEL  f5
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        AT_DRIVE 0
        rts

; ------------------------------------------------------------------------
; A file kept open that is cancelled, or whose owner ends, is closed at
; the idle time and not told of; so is one whose part is under way, or
; whose bytes are passed over. The other files wait for the close.
; ------------------------------------------------------------------------
kept_cancelled:
        ; 498 to 506: kept open and told, the reply not yet taken: it goes;
        ; nothing is at the drive until the idle time, or the next file's call.
        AT      f5, 0
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 100
        jsr     ext_idle
        CANCEL  f5
        NO_REPLY
        EXPECT  place_hi + FIRST, 0
        EXPECT  place_drive + FIRST, 8
        AT_DRIVE 0
        FORGET
        BEGIN   f1
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  0, A_CLOSE
        SERVE   IO_OK
        SERVED  1, A_STATUS
        jsr     ext_idle
        AT_DRIVE 1
        LAND
        jsr     ext_idle
        REPLY_IS f1

        ; 507 to 513: its open under way, which stays; the close and the status
        ; once it is done.
        AT      f5, 0
        READ    f5
        AT_DRIVE 1
        CANCEL  f5
        AT_DRIVE 1
        jsr     ext_idle
        AT_DRIVE 1
        FORGET
        SERVE   IO_OK
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  1, A_CLOSE
        SERVE   IO_OK
        jsr     ext_idle
        jsr     ext_idle
        NO_REPLY
        AT_DRIVE 0
        EXPECT  f5 + RQ_DONE, 0

        ; 514 to 522: while bytes are passed over: that read is the kernel's and
        ; stays; the close and the status follow it.
        AT      f5, 100
        READ    f5
        SERVE   IO_OK
        CANCEL  f5
        AT_DRIVE 1
        jsr     ext_idle
        AT_DRIVE 1
        FORGET
        SERVE   IO_OK, 40
        PASSED  0, 40
        jsr     ext_idle
        SERVE   IO_OK
        SERVED  1, A_CLOSE
        SERVE   IO_OK
        jsr     ext_idle
        jsr     ext_idle
        NO_REPLY
        AT_DRIVE 0
        EXPECT  f5 + RQ_DONE, 0

        ; 523 to 528: the next file after it starts as any other: nothing is
        ; left of the passing over.
        AT      f5, 0
        FORGET
        READ    f5
        AT_DRIVE 1
        SERVE   IO_OK
        SERVE   IO_OK, 100
        SERVED  1, A_READ, f5
        jsr     ext_idle
        EXPECT  f5 + RQ_ERROR, IO_TOO_LONG
        REPLY_IS f5

        ; 529 to 536: its owner ends (the view to tell is in the owner's
        ; memory): closed, as one cancelled.
        lda     app
        sta     f5 + RQ_REPLY
        lda     app + 1
        sta     f5 + RQ_REPLY + 1
        ldx     #0
        ldy     #ANOTHER
        jsr     io_cancel
        EXPECT  place_hi + FIRST, >f5
        ldx     #0
        ldy     #OWNER
        jsr     io_cancel
        EXPECT  place_hi + FIRST, 0
        EXPECT  place_drive + FIRST, 8
        AT_DRIVE 0
        FORGET
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  0, A_CLOSE
        SERVE   IO_OK
        jsr     ext_idle
        NO_REPLY
        AT_DRIVE 0
        lda     #<view
        sta     f5 + RQ_REPLY
        lda     #>view
        sta     f5 + RQ_REPLY + 1
        rts

; ------------------------------------------------------------------------
; dos_status does not wait for a file kept open, which is its program's
; to go on with: it reads the status, and the file stays as it is. With
; the file's part under way it waits for that part.
; ------------------------------------------------------------------------
kept_status:
        ; 537 to 543: kept open, and its reply taken: the status alone is read,
        ; and the file is where it was.
        AT      f5, 0
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 100
        jsr     ext_idle
        REPLY_IS f5
        FORGET
        inc     auto
        lda     #8
        jsr     dos_status
        dec     auto
        inc     check
        bcc     :+
        jmp     fail
:       EXPECT  logged, 1
        SERVED  0, A_STATUS
        EXPECT  place_lo + FIRST, <f5
        EXPECT  place_hi + FIRST, >f5
        EXPECT  place_drive + FIRST, 8
        EXPECT  place_at + FIRST, 100

        ; 544 to 553: the part after it under way: the block, then the status;
        ; the program is told of the part.
        AT      f5, 100
        READ    f5
        FORGET
        inc     auto
        inc     full
        lda     #8
        jsr     dos_status
        dec     auto
        dec     full
        EXPECT  logged, 2
        SERVED  0, A_READ, f5
        SERVED  1, A_STATUS
        EXPECT  f5 + RQ_DONE, 1
        EXPECT  f5 + RQ_ERROR, IO_TOO_LONG
        EXPECT  place_at + FIRST, 200
        REPLY_IS f5
        CANCEL  f5
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        AT_DRIVE 0
        rts

; ------------------------------------------------------------------------
; Parts on a drive that does each request as it comes (a RAM disk): each
; part is done, and told of, when the call returns; the one without
; FL_MORE closes the file in the same call.
; ------------------------------------------------------------------------
parts_at_once:
        ; 554 to 573: two parts with FL_MORE, each told of on return; then the
        ; last, its close and status with it.
        FORGET
        inc     at_once
        inc     full
        AT      f5, 0
        READ    f5
        EXPECT  logged, 2
        EXPECT  f5 + RQ_DONE, 1
        EXPECT  f5 + RQ_ERROR, IO_TOO_LONG
        EXPECT  place_lo + FIRST, <f5
        REPLY_IS f5
        AT      f5, 100
        READ    f5
        EXPECT  logged, 3
        EXPECT  f5 + RQ_DONE, 1
        REPLY_IS f5
        lda     #0
        sta     f5 + FL_MORE
        AT      f5, 200
        READ    f5
        EXPECT  logged, 6
        SERVED  3, A_READ, f5
        SERVED  4, A_CLOSE
        SERVED  5, A_STATUS
        EXPECT  f5 + RQ_DONE, 1
        EXPECT  f5 + RQ_ERROR, IO_TOO_LONG
        EXPECT  file_flying + 1, 0
        REPLY_IS f5
        NO_REPLY
        dec     at_once
        dec     full
        AT      f5, 0
        jsr     ext_idle
        AT_DRIVE 0
        rts

; ------------------------------------------------------------------------
; Two files open at a time: one read and one written in turns, each on
; its drive and its channel, and each standing where its own parts left
; it. A part asked for while the other file's is under way waits for
; that. A third file finds no place: it goes behind those that wait,
; the open files' parts pass it, and it is begun when a file is closed,
; in the place that one left. A file's end goes to its own drive and
; channel.
; ------------------------------------------------------------------------
two_open:
        ; 574 to 595: a part of f5 read, on drive 8: the first place, channel 14.
        ; Then a part of f6 written, on drive 9: the second place,
        ; channel 13, with an open of its own; f5's place is as it was.
        lda     #1
        sta     f5 + FL_MORE
        sta     f6 + FL_MORE
        AT      f5, 0
        AT      f6, 0
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 100
        jsr     ext_idle
        REPLY_IS f5
        FORGET
        WRITE   f6
        AT_DRIVE 1
        SERVE   IO_OK
        SERVED  0, OPEN_2
        EXPECT  open_device, 8          ; (only the first channel's open is kept)
        EXPECT  log_dev, 9
        SERVE   IO_OK, 60
        SERVED  1, WRITE_2, f6
        EXPECT  log_dev + 1, 9
        EXPECT  f6 + RQ_UNIT, 13
        jsr     ext_idle
        EXPECT  f6 + RQ_ERROR, IO_OK
        REPLY_IS f6
        EXPECT  file_flying + 1, 0
        EXPECT  place_lo + FIRST, <f5
        EXPECT  place_hi + FIRST, >f5
        EXPECT  place_drive + FIRST, 8
        EXPECT  place_at + FIRST, 100
        EXPECT  place_lo + SECOND, <f6
        EXPECT  place_hi + SECOND, >f6
        EXPECT  place_drive + SECOND, 9
        EXPECT  place_at + SECOND, 60
        AT_DRIVE 0

        ; 596 to 611: in turns: each part is its block alone, on its own drive and
        ; channel, and moves on where its own file stands.
        FORGET
        READ    f5
        AT_DRIVE 1
        SERVE   IO_OK, 100
        SERVED  0, A_READ, f5
        EXPECT  log_dev, 8
        jsr     ext_idle
        REPLY_IS f5
        WRITE   f6
        AT_DRIVE 1
        SERVE   IO_OK, 60
        SERVED  1, WRITE_2, f6
        EXPECT  log_dev + 1, 9
        jsr     ext_idle
        REPLY_IS f6
        EXPECT  place_at + FIRST, 200
        EXPECT  place_at + SECOND, 120
        EXPECT  f5 + RQ_POSITION, 200
        EXPECT  f6 + RQ_POSITION, 120

        ; 612 to 626: a part asked for while the other file's is under way waits:
        ; that one is told first, and the idle time after it is begun.
        FORGET
        READ    f5
        WRITE   f6
        AT_DRIVE 1
        SERVE   IO_OK, 100
        SERVED  0, A_READ, f5
        EXPECT  f6 + RQ_DONE, 0
        jsr     ext_idle
        REPLY_IS f5
        NO_REPLY
        AT_DRIVE 0
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK, 60
        SERVED  1, WRITE_2, f6
        jsr     ext_idle
        REPLY_IS f6
        EXPECT  place_at + FIRST + 2, >300
        EXPECT  place_at + SECOND, 180

        ; 627 to 636: the other way round: f6's part first, then f5's.
        FORGET
        WRITE   f6
        READ    f5
        AT_DRIVE 1
        SERVE   IO_OK, 60
        SERVED  0, WRITE_2, f6
        jsr     ext_idle
        REPLY_IS f6
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK, 100
        SERVED  1, A_READ, f5
        jsr     ext_idle
        REPLY_IS f5

        ; 637 to 641: a third file finds both places taken: it waits, each idle
        ; time behind those that wait, and nothing goes to the drive.
        ; (It is read from byte 50 on.)
        FORGET
        AT      f1, 50
        BEGIN   f1
        AT_DRIVE 0
        jsr     ext_idle
        jsr     ext_idle
        AT_DRIVE 0
        EXPECT  f1 + RQ_DONE, 0
        EXPECT  file_queue, <f1
        EXPECT  file_flying + 1, 0

        ; 642 to 648: an open file's part passes it: asked for after it, and begun
        ; before it.
        READ    f5
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK, 100
        SERVED  0, A_READ, f5
        jsr     ext_idle
        REPLY_IS f5
        EXPECT  f1 + RQ_DONE, 0
        jsr     ext_idle
        AT_DRIVE 0

        ; 649 to 662: f6's last part: written, then its close and its status, on
        ; its drive and its channel. Told, its place is free.
        FORGET
        lda     #0
        sta     f6 + FL_MORE
        WRITE   f6
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK, 60
        SERVED  0, WRITE_2, f6
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  1, CLOSE_2
        EXPECT  log_dev + 1, 9
        SERVE   IO_OK
        SERVED  2, A_STATUS
        EXPECT  log_dev + 2, 9
        EXPECT  f1 + RQ_DONE, 0
        jsr     ext_idle
        EXPECT  f6 + RQ_ERROR, IO_OK
        REPLY_IS f6
        EXPECT  place_drive + SECOND, 0
        EXPECT  place_drive + FIRST, 8

        ; 663 to 684: the file that waited is begun in the place f6 left: the
        ; second, on channel 13, on its own drive. The bytes before its
        ; part are passed over on that channel, and move on where that
        ; file stands, not f5.
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK
        SERVED  3, OPEN_2
        EXPECT  log_dev + 3, 8
        EXPECT  place_lo + SECOND, <f1
        EXPECT  place_drive + SECOND, 8
        EXPECT  place_at + SECOND, 0
        SERVE   IO_OK, 40
        EXPECT  log_what + 4, READ_2
        EXPECT  log_len + 4, 40
        EXPECT  log_data + 4, <status_text
        EXPECT  log_dev + 4, 8
        jsr     ext_idle
        AT_DRIVE 1
        SERVE   IO_OK, 10
        EXPECT  log_what + 5, READ_2
        EXPECT  log_len + 5, 10
        jsr     ext_idle
        EXPECT  place_at + SECOND, 50
        EXPECT  place_at + FIRST, <500
        EXPECT  place_at + FIRST + 2, >500
        SERVE   IO_END, 3
        SERVED  6, READ_2, f1
        jsr     ext_idle
        SERVE   IO_OK
        SERVED  7, CLOSE_2
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f1 + RQ_ERROR, IO_OK
        REPLY_IS f1
        AT      f1, 0

        ; 685 to 700: f5, still open, goes on where it stood, and ends: its close
        ; and status on drive 8, channel 14.
        FORGET
        lda     #0
        sta     f5 + FL_MORE
        EXPECT  f5 + RQ_POSITION, <500
        EXPECT  f5 + RQ_POSITION + 1, >500
        READ    f5
        AT_DRIVE 1
        SERVE   IO_END, 7
        SERVED  0, A_READ, f5
        jsr     ext_idle
        SERVE   IO_OK
        SERVED  1, A_CLOSE
        EXPECT  log_dev + 1, 8
        SERVE   IO_OK
        SERVED  2, A_STATUS
        EXPECT  log_dev + 2, 8
        jsr     ext_idle
        EXPECT  f5 + RQ_ERROR, IO_OK
        EXPECT  f5 + RQ_ACTUAL, 7
        REPLY_IS f5
        EXPECT  place_drive + FIRST, 0
        jsr     ext_idle
        AT_DRIVE 0
        NO_REPLY

        ; 701 to 708: with the first place free and the second taken, a new file
        ; takes the first; with the second free, that one.
        lda     #1
        sta     f5 + FL_MORE
        sta     f6 + FL_MORE
        AT      f5, 0
        AT      f6, 0
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 100
        jsr     ext_idle
        REPLY_IS f5
        WRITE   f6
        SERVE   IO_OK
        SERVE   IO_OK, 60
        jsr     ext_idle
        REPLY_IS f6
        CANCEL  f5
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  place_drive + FIRST, 0
        EXPECT  place_drive + SECOND, 9
        FORGET
        BEGIN   f1
        SERVE   IO_OK
        SERVED  0, AN_OPEN
        SERVE   IO_END, 3
        SHUT
        jsr     ext_idle
        REPLY_IS f1
        EXPECT  place_drive + SECOND, 9
        EXPECT  place_lo + SECOND, <f6
        rts

; ------------------------------------------------------------------------
; Two files open, and what ends one of them: an open that fails is that
; file's alone; a status asked of another drive leaves an open file's
; end to its own drive; one cancelled while the other's part is under
; way is closed after that part, and the other goes on; an owner's end
; closes both of its files, one after the other. Bytes passed over in
; the second place move that file on, not the first.
; ------------------------------------------------------------------------
two_end:
        ; 709 to 715: f6 is open in the second place (two_open). A block in another
        ; page whose address ends as f6's is a new file all the same: it
        ; is opened, in the first place. (What an earlier file left
        ; there of where it stood does not count.)
        lda     #<f6
        sta     twin
        sta     p
        lda     #>room
        clc
        adc     #1
        sta     twin + 1
        sta     p + 1
        ldy     #FL_SIZE - 1
@twin:
        lda     f1,y
        sta     (p),y
        dey
        bpl     @twin
        lda     #1
        sta     place_at + FIRST + 4
        FORGET
        STATUS  s_ok
        lda     twin
        ldx     twin + 1
        jsr     read_file
        AT_DRIVE 1
        SERVE   IO_OK
        SERVED  0, AN_OPEN
        SERVE   IO_END, 3
        EXPECT  log_what + 1, A_READ
        EXPECT  log_hi + 1, >room + 1
        EXPECT  place_at + FIRST + 4, 0
        SHUT
        jsr     ext_idle
        inc     check
        jsr     io_take_reply
        bcs     :+
        jmp     fail
:       inc     check
        cpx     twin + 1
        beq     :+
        jmp     fail
:       EXPECT  place_lo + SECOND, <f6
        EXPECT  place_drive + SECOND, 9

        ; 716 to 721: A file begun in the first place whose open fails: told so.
        ; f6's end after it is f6's own: all written.
        FORGET
        BEGIN   f1
        SERVE   IO_TIMEOUT
        SERVED  0, AN_OPEN
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f1 + RQ_ERROR, IO_TIMEOUT
        REPLY_IS f1
        lda     #0
        sta     f6 + FL_MORE
        WRITE   f6
        SERVE   IO_OK, 60
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f6 + RQ_ERROR, IO_OK
        REPLY_IS f6
        EXPECT  place_drive + SECOND, 0

        ; 722 to 731: f5 open on drive 8; the status of drive 9 asked: read there,
        ; the file not waited for. f5's end reads drive 8's.
        lda     #1
        sta     f5 + FL_MORE
        AT      f5, 0
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 100
        jsr     ext_idle
        REPLY_IS f5
        FORGET
        inc     auto
        lda     #9
        jsr     dos_status
        dec     auto
        EXPECT  logged, 1
        SERVED  0, A_STATUS
        EXPECT  log_dev, 9
        EXPECT  status_text + 11, '0'   ; its RETURN is its end
        EXPECT  status_text + 12, 0
        lda     #0
        sta     f5 + FL_MORE
        READ    f5
        SERVE   IO_END, 30
        jsr     ext_idle
        SERVE   IO_OK
        SERVED  2, A_CLOSE
        EXPECT  log_dev + 2, 8
        SERVE   IO_OK
        SERVED  3, A_STATUS
        EXPECT  log_dev + 3, 8
        jsr     ext_idle
        EXPECT  f5 + RQ_ERROR, IO_OK
        REPLY_IS f5

        ; 732 to 756: both open; f5 cancelled while f6's part is under way: that
        ; part is not disturbed and is told of; then f5's file is
        ; closed, on its drive and channel, with no one told; and f6
        ; goes on.
        lda     #1
        sta     f5 + FL_MORE
        sta     f6 + FL_MORE
        AT      f5, 0
        AT      f6, 0
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 100
        jsr     ext_idle
        REPLY_IS f5
        WRITE   f6
        SERVE   IO_OK
        SERVE   IO_OK, 60
        jsr     ext_idle
        REPLY_IS f6
        FORGET
        WRITE   f6
        CANCEL  f5
        AT_DRIVE 1
        EXPECT  file_flying, <f6
        EXPECT  place_hi + FIRST, 0
        EXPECT  place_hi + SECOND, >f6
        SERVE   IO_OK, 60
        SERVED  0, WRITE_2, f6
        jsr     ext_idle
        REPLY_IS f6
        AT_DRIVE 0
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  1, A_CLOSE
        EXPECT  log_dev + 1, 8
        SERVE   IO_OK
        SERVED  2, A_STATUS
        EXPECT  log_dev + 2, 8
        jsr     ext_idle
        NO_REPLY
        EXPECT  place_drive + FIRST, 0
        EXPECT  place_drive + SECOND, 9
        WRITE   f6
        AT_DRIVE 1
        SERVE   IO_OK, 60
        SERVED  3, WRITE_2, f6
        jsr     ext_idle
        REPLY_IS f6
        EXPECT  place_at + SECOND, 180

        ; 757 to 770: bytes passed over in the first place, for a file read from
        ; byte 50 on: that file is moved on, f6 stays where it stood.
        FORGET
        AT      f5, 50
        READ    f5
        SERVE   IO_OK
        SERVED  0, AN_OPEN
        SERVE   IO_OK, 40
        PASSED  1, 40
        jsr     ext_idle
        SERVE   IO_OK, 10
        PASSED  2, 10
        EXPECT  log_dev + 2, 8
        jsr     ext_idle
        SERVE   IO_OK, 100
        SERVED  3, A_READ, f5
        jsr     ext_idle
        REPLY_IS f5
        EXPECT  place_at + FIRST, 150
        EXPECT  place_at + SECOND, 180

        ; 771 to 777: the cancelled one of two leaves the queue too: f5's next part
        ; asked for behind f6's, and cancelled before its turn.
        FORGET
        WRITE   f6
        READ    f5
        CANCEL  f5
        EXPECT  file_queue + 1, 0
        SERVE   IO_OK, 60
        jsr     ext_idle
        REPLY_IS f6
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  1, A_CLOSE
        SERVE   IO_OK
        jsr     ext_idle
        NO_REPLY
        AT_DRIVE 0
        EXPECT  f5 + RQ_DONE, 0

        ; 778 to 796: both open and both their owner's (their view is in its
        ; memory): at its end no one is told, and both are closed, one
        ; after the other, each on its drive and channel.
        AT      f5, 0
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 100
        jsr     ext_idle
        REPLY_IS f5
        lda     app
        sta     f5 + RQ_REPLY
        sta     f6 + RQ_REPLY
        lda     app + 1
        sta     f5 + RQ_REPLY + 1
        sta     f6 + RQ_REPLY + 1
        ldx     #0
        ldy     #ANOTHER
        jsr     io_cancel
        EXPECT  place_hi + FIRST, >f5
        EXPECT  place_hi + SECOND, >f6
        ldx     #0
        ldy     #OWNER
        jsr     io_cancel
        EXPECT  place_hi + FIRST, 0
        EXPECT  place_hi + SECOND, 0
        AT_DRIVE 0
        FORGET
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  0, CLOSE_2
        EXPECT  log_dev, 9
        SERVE   IO_OK
        EXPECT  log_dev + 1, 9
        jsr     ext_idle
        AT_DRIVE 2
        SERVE   IO_OK
        SERVED  2, A_CLOSE
        EXPECT  log_dev + 2, 8
        SERVE   IO_OK
        EXPECT  log_dev + 3, 8
        jsr     ext_idle
        NO_REPLY
        AT_DRIVE 0
        EXPECT  place_drive + FIRST, 0
        EXPECT  place_drive + SECOND, 0
        jsr     ext_idle
        AT_DRIVE 0
        lda     #<view
        sta     f5 + RQ_REPLY
        sta     f6 + RQ_REPLY
        lda     #>view
        sta     f5 + RQ_REPLY + 1
        sta     f6 + RQ_REPLY + 1
        lda     #0
        sta     f5 + FL_MORE
        sta     f6 + FL_MORE
        AT      f5, 0
        AT      f6, 0
        rts

; ------------------------------------------------------------------------
; The drives' begin_io: a request is kept; none (X 0): those cancelled
; leave.
; ------------------------------------------------------------------------
take_request:
        ldy     #<drive
        sty     r1
        ldy     #>drive
        sty     r1 + 1
        cpx     #0
        beq     @drop
        jsr     io_queue
        lda     at_once
        beq     @done
        lda     #IO_OK
        tay
        jmp     serve
@done:
        rts
@drop:
        jmp     io_drop

; The drives' idle routine: serves one, when auto is set.
drive_idle:
        lda     auto
        beq     @done
        lda     drive + 1
        beq     @done
        lda     #IO_OK
        tay
        jmp     serve
@done:
        rts

; ------------------------------------------------------------------------
; Serves the drive's oldest request, and notes it in the log. An open's
; name and device are kept; a status read gets the text at status_now.
;
; @param A  the error it gets
; @param Y  how much was done
; ------------------------------------------------------------------------
serve:
        sta     give
        sty     gave
        lda     drive + 1
        bne     :+
        inc     check                   ; none there
        jmp     fail
:       sta     rq + 1
        lda     drive
        sta     rq
        ldy     #RQ_NEXT
        lda     (rq),y
        sta     drive
        iny
        lda     (rq),y
        sta     drive + 1

        ldx     logged
        cpx     #LOG_MAX                ; past the log's end: its last place
        bcc     :+                      ; again, and nothing after the log
        ldx     #LOG_MAX - 1
:       lda     rq
        sta     log_lo,x
        lda     rq + 1
        sta     log_hi,x
        ldy     #RQ_UNIT
        lda     (rq),y
        asl     a
        asl     a
        asl     a
        asl     a
        iny
        ora     (rq),y
        sta     log_what,x
        ldy     #RQ_LENGTH
        lda     (rq),y
        sta     log_len,x
        ldy     #RQ_DATA
        lda     (rq),y
        sta     log_data,x
        ldy     #RQ_DEVICE
        lda     (rq),y
        sta     log_dev,x
        lda     full                    ; all that was asked for
        beq     :+
        lda     log_len,x
        sta     gave
:       inc     logged

        ldy     #RQ_DATA
        lda     (rq),y
        sta     p
        iny
        lda     (rq),y
        sta     p + 1
        lda     log_what,x
        cmp     #AN_OPEN
        bne     @status
        ldy     #RQ_DEVICE
        lda     (rq),y
        sta     open_device
        ldy     #RQ_FILE
        lda     (rq),y
        sta     file_seen
        iny
        lda     (rq),y
        sta     file_seen + 1
        ldy     #RQ_LENGTH
        lda     (rq),y
        sta     name_len
        ldy     #0
@name:
        cpy     name_len
        bcs     @reply
        lda     (p),y
        sta     name_seen,y
        iny
        bne     @name

@status:
        cmp     #A_STATUS
        bne     @reply
        ldy     #0
@text:
        lda     (status_now),y
        beq     @texted
        sta     (p),y
        iny
        bne     @text
@texted:
        sty     gave

@reply:
        ldy     #RQ_ACTUAL
        lda     gave
        sta     (rq),y
        iny
        lda     gave_hi
        sta     (rq),y
        lda     #0
        sta     gave_hi
        ldy     #RQ_ERROR
        lda     give
        sta     (rq),y
        lda     rq
        ldx     rq + 1
        jsr     io_reply

        ; A file opened: the idle time in which the kernel goes on with its
        ; part, unless the drive serves by itself.
        lda     at_once
        ora     auto
        bne     @done
        ldy     #RQ_COMMAND
        lda     (rq),y
        cmp     #IO_OPEN
        bne     @done
        jmp     ext_idle
@done:
        rts

; ------------------------------------------------------------------------
; A file's open comes with its block (RQ_FILE), read or written, so that
; the drive's extension sees what a file written takes. An open it
; refuses for want of room is what the program is told.
; ------------------------------------------------------------------------
open_says:
        ; 797 to 801: read: its block with the open.
        STATUS  s_ok
        FORGET
        AT      f1, 0
        BEGIN   f1
        SERVE   IO_OK
        SERVED  0, AN_OPEN
        EXPECT  file_seen, <f1
        EXPECT  file_seen + 1, >f1
        SERVE   IO_END, 50
        SHUT
        jsr     ext_idle
        REPLY_IS f1

        ; 802 to 805: written: its own.
        FORGET
        AT      f2, 0
        BEGIN   f2
        SERVE   IO_OK
        EXPECT  file_seen, <f2
        EXPECT  file_seen + 1, >f2
        SERVE   IO_OK, 60
        SHUT
        jsr     ext_idle
        EXPECT  f2 + RQ_ERROR, IO_OK
        REPLY_IS f2

        ; 806 to 810: refused: closed, and told so.
        FORGET
        BEGIN   f2
        SERVE   IO_FULL
        SHUT
        jsr     ext_idle
        EXPECT  f2 + RQ_ERROR, IO_FULL
        EXPECT  f2 + RQ_ACTUAL, 0
        REPLY_IS f2
        AT_DRIVE 0
        NO_REPLY

        ; 811 to 818: a file in parts, a part of it refused on the way:
        ; the file is closed, where the part before left it, and its
        ; program is told so.
        FORGET
        lda     #1
        sta     f6 + FL_MORE
        AT      f6, 0
        WRITE   f6
        SERVE   IO_OK
        SERVE   IO_OK, 60
        jsr     ext_idle
        REPLY_IS f6
        WRITE   f6
        AT_DRIVE 1
        SERVE   IO_FULL
        SERVED  2, A_WRITE, f6
        SHUT
        SERVED  3, A_CLOSE
        jsr     ext_idle
        EXPECT  f6 + RQ_ERROR, IO_FULL
        EXPECT  f6 + RQ_POSITION, 60
        REPLY_IS f6
        AT_DRIVE 0
        EXPECT  place_drive + FIRST, 0
        lda     #0
        sta     f6 + FL_MORE
        AT      f6, 0
        rts

; ------------------------------------------------------------------------
; Commands: sent on the command channel, nothing opened or closed, the
; status read and given to the program in the command's place, asked for
; again while the drive is busy; in their turn, but not kept waiting by
; open files; and cancelled.
; ------------------------------------------------------------------------
.macro SAID text, length
        ldx     #length
:       lda     text,x
        cmp     #13
        bne     :+
        lda     #0
:       cmp     said,x
        beq     :+
        lda     check
        jmp     fail
:       dex
        bpl     :---
        inc     check
.endmacro

commands:
        ; 819 on: sent, its status after it, the program told; the text
        ; without its RETURN.
        FORGET
        STATUS  s_scratch
        WRITE   c1
        AT_DRIVE 1
        EXPECT  c1 + RQ_DONE, 0
        SERVE   IO_OK, 5
        SERVED  0, A_COMMAND, c1
        EXPECT  log_len, 5
        jsr     ext_idle
        AT_DRIVE 1
        NO_REPLY
        SERVE   IO_END
        SERVED  1, A_STATUS
        EXPECT  log_dev + 1, 8
        jsr     ext_idle
        EXPECT  c1 + RQ_ERROR, IO_OK
        EXPECT  c1 + RQ_UNIT, UNIT_DOS
        SAID    s_scratch, 25
        REPLY_IS c1
        EXPECT  place_drive + FIRST, 0
        EXPECT  place_drive + SECOND, 0
        jsr     ext_idle
        AT_DRIVE 0

        ; What the drive says is the error, and the text comes with it.
        STATUS  s_full
        WRITE   c1
        SERVE   IO_OK, 5
        jsr     ext_idle
        SERVE   IO_END
        jsr     ext_idle
        EXPECT  c1 + RQ_ERROR, IO_DRIVE
        SAID    s_full, 18
        REPLY_IS c1
        STATUS  s_missing
        WRITE   c1
        SERVE   IO_OK, 5
        jsr     ext_idle
        SERVE   IO_END
        jsr     ext_idle
        EXPECT  c1 + RQ_ERROR, IO_NO_FILE
        REPLY_IS c1

        ; A drive that is still at it: asked again, the program told of
        ; nothing meanwhile; the status that comes then counts.
        FORGET
        STATUS  s_ok
        lda     #'x'
        sta     said
        WRITE   c1
        SERVE   IO_OK, 5
        jsr     ext_idle
        SERVE   IO_TIMEOUT
        jsr     ext_idle
        AT_DRIVE 1
        NO_REPLY
        EXPECT  said, 'x'
        SERVE   IO_TIMEOUT
        jsr     ext_idle
        SERVE   IO_END
        SERVED  3, A_STATUS
        jsr     ext_idle
        EXPECT  c1 + RQ_ERROR, IO_OK
        REPLY_IS c1

        ; But not for ever: 20 times, and nothing is given.
        lda     #'x'
        sta     said
        WRITE   c1
        SERVE   IO_OK, 5
        lda     #20
        sta     twin
@busy:
        jsr     ext_idle
        NO_REPLY
        dec     check                   ; (one check, however many)
        SERVE   IO_TIMEOUT
        dec     twin
        bne     @busy
        inc     check
        jsr     ext_idle
        AT_DRIVE 0
        EXPECT  c1 + RQ_ERROR, IO_TIMEOUT
        EXPECT  said, 'x'
        REPLY_IS c1

        ; A command that was not taken is said to have failed, whatever
        ; the status after it; no drive: that.
        WRITE   c1
        SERVE   IO_TIMEOUT
        jsr     ext_idle
        SERVE   IO_END
        jsr     ext_idle
        EXPECT  c1 + RQ_ERROR, IO_TIMEOUT
        REPLY_IS c1
        lda     #'x'
        sta     said
        WRITE   c2
        AT_DRIVE 0
        EXPECT  c2 + RQ_ERROR, IO_NO_DEVICE
        EXPECT  said, 'x'
        REPLY_IS c2

        ; A drive that does its work at once (a RAM disk).
        inc     at_once
        STATUS  s_ok
        WRITE   c1
        EXPECT  c1 + RQ_DONE, 1
        EXPECT  c1 + RQ_ERROR, IO_OK
        dec     at_once
        REPLY_IS c1

        ; With both places taken by open files a command goes all the
        ; same, and leaves them as they are.
        lda     #1
        sta     f5 + FL_MORE
        sta     f6 + FL_MORE
        AT      f5, 0
        AT      f6, 0
        READ    f5
        SERVE   IO_OK
        SERVE   IO_OK, 100
        jsr     ext_idle
        REPLY_IS f5
        WRITE   f6
        SERVE   IO_OK
        SERVE   IO_OK, 60
        jsr     ext_idle
        REPLY_IS f6
        FORGET
        WRITE   c1
        AT_DRIVE 1
        SERVE   IO_OK, 5
        SERVED  0, A_COMMAND, c1
        jsr     ext_idle
        SERVE   IO_END
        SERVED  1, A_STATUS
        jsr     ext_idle
        REPLY_IS c1
        EXPECT  place_drive + FIRST, 8
        EXPECT  place_drive + SECOND, 9
        EXPECT  place_at + FIRST, 100
        EXPECT  place_at + SECOND, 60

        ; In its turn: behind a part under way, and the part asked for
        ; after it behind the command.
        FORGET
        READ    f5
        WRITE   c1
        WRITE   f6
        AT_DRIVE 1
        SERVE   IO_OK, 100
        SERVED  0, A_READ, f5
        jsr     ext_idle
        REPLY_IS f5
        jsr     ext_idle
        SERVE   IO_OK, 5
        SERVED  1, A_COMMAND, c1
        AT_DRIVE 0
        jsr     ext_idle
        SERVE   IO_END
        jsr     ext_idle
        REPLY_IS c1
        jsr     ext_idle
        SERVE   IO_OK, 60
        SERVED  3, WRITE_2, f6
        jsr     ext_idle
        REPLY_IS f6

        ; Cancelled at the drive, and while its status is read: no one
        ; is told, the open files stay, and the next command goes.
        FORGET
        WRITE   c1
        CANCEL  c1
        AT_DRIVE 0
        EXPECT  file_flying + 1, 0
        WRITE   c1
        SERVE   IO_OK, 5
        jsr     ext_idle
        CANCEL  c1
        EXPECT  file_flying + 1, 0
        lda     #'x'
        sta     said
        SERVE   IO_END
        jsr     ext_idle
        NO_REPLY
        EXPECT  said, 'x'
        WRITE   c1
        SERVE   IO_OK, 5
        SERVED  2, A_COMMAND, c1
        jsr     ext_idle
        SERVE   IO_END
        jsr     ext_idle
        REPLY_IS c1
        EXPECT  place_drive + FIRST, 8
        EXPECT  place_drive + SECOND, 9
        CANCEL  f5
        CANCEL  f6
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        NO_REPLY
        EXPECT  place_drive + FIRST, 0
        EXPECT  place_drive + SECOND, 0
        rts

; Counts the requests at the drive, into count.
count_drive:
        ldx     #0
        lda     drive
        sta     rq
        lda     drive + 1
@request:
        beq     @done
        sta     rq + 1
        inx
        ldy     #RQ_NEXT
        lda     (rq),y
        pha
        iny
        lda     (rq),y
        tay
        pla
        sta     rq
        tya
        jmp     @request
@done:
        stx     count
        rts

; Fails unless the last open's name is the text at A/X, name_len long.
name_is:
        sta     p
        stx     p + 1
        inc     check
        ldy     name_len
@char:
        dey
        bmi     @same
        lda     (p),y
        cmp     name_seen,y
        beq     @char
        jmp     fail
@same:
        rts
