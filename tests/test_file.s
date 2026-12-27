; Test of whole files (read_file and write_file, src/io/dos.s) under sim65, with the real
; requests (src/io/io.s), idle chain (src/io/ext.s) and allocator. The
; drives' extension is a stub that keeps its requests in a queue; the test
; serves them one at a time, each with the result it is to have, and sees
; what the kernel made of them: which requests a file is, in which order,
; what the program is told, and when; that files wait their turn; that
; do_io and dos_status neither begin one nor are disturbed by one; and
; that a file cancelled, or of an owner that ends, is not told of.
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
        .import file_queue, file_flying
        .importzp r0, r1

TEST_HEAP       = $8000
TEST_END        = TEST_HEAP + 2048
OWNER           = 5             ; the program that ends
ANOTHER         = 6             ; one that has no files

; What a request is, as the log keeps it: its unit in the high half, its
; command in the low.
AN_OPEN         = 14 * 16 + IO_OPEN
A_READ          = 14 * 16 + IO_READ
A_WRITE         = 14 * 16 + IO_WRITE
A_CLOSE         = 14 * 16 + IO_CLOSE
A_STATUS        = 15 * 16 + IO_READ
ANOTHERS        = 2 * 16 + IO_READ      ; the request named other

        .segment "ZEROPAGE"

rq:         .res 2              ; the request served
p:          .res 2
status_now: .res 2              ; the text the drive's status has

        .segment "BSS"

check:      .res 1
drive:      .res 4              ; the drives' queue
give:       .res 1              ; serve: the error
gave:       .res 1              ; and how much was done
auto:       .res 1              ; not 0: the drive serves one each idle time
at_once:    .res 1              ; not 0: it serves each as it comes
logged:     .res 1              ; how many were served
log_what:   .res 16             ; what each was
log_lo:     .res 16             ; and which
log_hi:     .res 16
name_len:   .res 1              ; the last open's name
name_seen:  .res 40
open_device: .res 1             ; and its device
view:       .res 2              ; a view to tell: any address
buffer:     .res 4
app:        .res 2              ; the ending program's two file blocks
app2:       .res 2
count:      .res 1

        .segment "DATA"

; device, command, type, name, data, length, reply
; f2 is written, the others are read (BEGIN).
f1:     FILE_BLOCK 8, 'S', name1, buffer, 100, view
f2:     FILE_BLOCK 9, 'P', name2, buffer, 60, view
f3:     FILE_BLOCK 8, 'U', name3, buffer, 10, 0         ; tells no one
f4:     FILE_BLOCK 11, 'S', name1, buffer, 10, view     ; no such drive
other:  REQUEST 8, 2, IO_READ, buffer, 4, 0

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
; open's error, the data's error and how much, and the status request's
; error.
.macro FLY block, opened, data, actual, status
        BEGIN   block
        SERVE   opened
        SERVE   data, actual
        SERVE   IO_OK
        SERVE   status
        jsr     ext_idle
        REPLY_IS block
.endmacro

; A whole file that was begun, with nothing wrong.
.macro LAND
        SERVE   IO_OK
        SERVE   IO_END, 3
        SERVE   IO_OK
        SERVE   IO_OK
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
        sta     logged
        sta     drive + 1
        ldx     #5
@clear:
        sta     file_queue,x            ; and file_flying
        dex
        bpl     @clear
        .assert file_flying = file_queue + 4, error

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

        lda     #0
        tax
        jmp     _exit

fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; One file read: four requests, at the drive at once; the program hears
; of it when all four are done, and the idle time comes.
; ------------------------------------------------------------------------
a_file:
        ; 1 to 4: nothing waits, and the idle time begins nothing.
        jsr     ext_idle
        AT_DRIVE 0
        NO_REPLY
        EXPECT  file_flying + 1, 0
        EXPECT  f1 + RQ_DONE, 0

        ; 5 to 7: begun: the four are there, and the block not done.
        lda     #$FF
        sta     f1 + RQ_DONE
        sta     f1 + RQ_ERROR
        BEGIN   f1
        AT_DRIVE 4
        EXPECT  f1 + RQ_DONE, 0
        EXPECT  f1 + RQ_ERROR, 0

        ; 8 to 21: the open with the name, type and R, on the file's
        ; drive and the files' unit; the block itself, on that unit; the
        ; close; and the status, read into the kernel's text.
        SERVE   IO_OK
        SERVED  0, AN_OPEN
        EXPECT  open_device, 8
        NAMED   want1, WANT1
        SERVE   IO_END, 50
        SERVED  1, A_READ, f1
        EXPECT  f1 + RQ_DEVICE, 8
        SERVE   IO_OK
        SERVED  2, A_CLOSE
        EXPECT  f1 + RQ_DONE, 0         ; its own reply is not one
        NO_REPLY
        SERVE   IO_OK
        SERVED  3, A_STATUS
        EXPECT  status_text, '0'
        EXPECT  status_text + 4, 'O'

        ; 22 to 25: all four done: not told before the idle time.
        AT_DRIVE 0
        EXPECT  f1 + RQ_DONE, 0
        NO_REPLY
        EXPECT  file_flying, <f1

        ; 26 to 33: told: done, all of it read, and how much; once.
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
; What the program is told: the open's error first, then the status
; request's, then the status, then the data's.
; ------------------------------------------------------------------------
results:
        ; 34 to 36: a file that goes on after the buffer.
        FLY     f1, IO_OK, IO_OK, 100, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_TOO_LONG
        EXPECT  f1 + RQ_ACTUAL, 100

        ; 37 to 41: a status below 20 is no error.
        STATUS  s_scratch
        FLY     f1, IO_OK, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_OK
        STATUS  s_below
        FLY     f1, IO_OK, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_OK
        EXPECT  status_text, '1'        ; and it is there to be read

        ; 42 to 52: 20 and more is one, whatever the data said: 62 is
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

        ; 53 to 56: the open's error, before the status.
        STATUS  s_missing
        FLY     f1, IO_NO_DEVICE, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_NO_DEVICE
        FLY     f1, IO_TIMEOUT, IO_END, 9, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_TIMEOUT

        ; 57 to 60: the status request's, before its text and the data.
        FLY     f1, IO_OK, IO_END, 9, IO_NO_DEVICE
        EXPECT  f1 + RQ_ERROR, IO_NO_DEVICE
        STATUS  s_ok
        FLY     f1, IO_OK, IO_END, 9, IO_TIMEOUT
        EXPECT  f1 + RQ_ERROR, IO_TIMEOUT

        ; 61 to 64: the data's.
        FLY     f1, IO_OK, IO_NO_DEVICE, 0, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_NO_DEVICE
        FLY     f1, IO_OK, IO_TIMEOUT, 7, IO_OK
        EXPECT  f1 + RQ_ERROR, IO_TIMEOUT

        ; 65 to 71: a drive no extension has: said, and told, at once.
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
        ; 72 to 80: written, on drive 9.
        FORGET
        BEGIN   f2
        SERVE   IO_OK
        EXPECT  open_device, 9
        NAMED   want2, WANT2
        SERVE   IO_OK, 60
        SERVED  1, A_WRITE, f2
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f2 + RQ_ERROR, IO_OK
        EXPECT  f2 + RQ_ACTUAL, 60
        REPLY_IS f2

        ; 81 to 86: a name cut at 16 characters, and no one told.
        BEGIN   f3
        SERVE   IO_OK
        EXPECT  open_device, 8
        NAMED   want3, WANT3
        SERVE   IO_END, 10
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f3 + RQ_DONE, 1
        EXPECT  f3 + RQ_ERROR, IO_OK
        NO_REPLY

        ; 87 to 101: the call says whether a block is read or written, not what the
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
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f3 + RQ_ERROR, IO_OK
        FORGET
        BEGIN   f3
        EXPECT  f3 + RQ_COMMAND, IO_READ
        SERVE   IO_OK
        NAMED   want3, WANT3
        SERVE   IO_END, 10
        SERVED  1, A_READ, f3
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f3 + RQ_ERROR, IO_OK
        rts

; ------------------------------------------------------------------------
; Files wait their turn, in the order they were asked for. The next is
; begun the idle time after the last was told, so that the drive's status
; is still there when the program hears of its file.
; ------------------------------------------------------------------------
in_turn:
        ; 102 to 107: three asked for: the first one's four are there.
        FORGET
        BEGIN   f1
        BEGIN   f2
        BEGIN   f3
        AT_DRIVE 4
        EXPECT  f2 + RQ_DONE, 0
        EXPECT  f3 + RQ_DONE, 0
        STATUS  s_missing
        SERVE   IO_OK
        SERVE   IO_TIMEOUT
        SERVED  1, A_READ, f1
        SERVE   IO_OK
        SERVE   IO_OK

        ; 108 to 113: told; the next not begun, and the status there.
        jsr     ext_idle
        EXPECT  f1 + RQ_ERROR, IO_NO_FILE
        AT_DRIVE 0
        EXPECT  status_text, '6'
        EXPECT  status_text + 1, '2'
        EXPECT  status_text + 4, 'F'
        REPLY_IS f1

        ; 114 to 123: the second, on its drive: the open, close and status
        ; too.
        STATUS  s_ok
        FORGET
        jsr     ext_idle
        AT_DRIVE 4
        jsr     devices_9
        SERVE   IO_OK
        NAMED   want2, WANT2
        SERVE   IO_OK, 60
        SERVED  1, A_WRITE, f2
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        EXPECT  f2 + RQ_ERROR, IO_OK
        REPLY_IS f2
        AT_DRIVE 0

        ; 124 to 129: and the third.
        FORGET
        jsr     ext_idle
        AT_DRIVE 4
        SERVE   IO_OK
        SERVE   IO_END, 10
        SERVED  1, A_READ, f3
        SERVE   IO_OK
        SERVE   IO_OK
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
        ; 130 to 146: begun, done and told of in one call, one after the other.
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

        ; 147 to 153: behind a file in flight on a drive that takes its time.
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
; do_io waits for its request behind a file's, and neither tells of the
; file nor begins the next. dos_status waits until the file in flight is
; told of, as it reads with the file's request into the file's text, and
; begins none either.
; ------------------------------------------------------------------------
waited:
        ; 154 to 162: do_io behind f1: five served; f1 is not told, f2
        ; not begun.
        FORGET
        BEGIN   f1
        BEGIN   f2
        inc     auto
        lda     #<other
        ldx     #>other
        jsr     do_io
        dec     auto
        EXPECT  logged, 5
        SERVED  3, A_STATUS
        SERVED  4, ANOTHERS, other
        EXPECT  other + RQ_DONE, 1
        EXPECT  f1 + RQ_DONE, 0
        AT_DRIVE 0
        NO_REPLY

        ; 163 to 166: the idle time tells, the next begins f2.
        jsr     ext_idle
        EXPECT  f1 + RQ_DONE, 1
        EXPECT  f1 + RQ_ERROR, IO_TOO_LONG ; (the drive served it with IO_OK)
        REPLY_IS f1
        jsr     ext_idle
        AT_DRIVE 4

        ; 167 to 175: dos_status with f2 in flight and f3 waiting: f2's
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

        ; 176 to 181: with the file in flight cancelled, the status is
        ; still not read before the file's own status request is done.
        jsr     ext_idle                ; f3
        AT_DRIVE 4
        CANCEL  f3
        AT_DRIVE 3
        FORGET
        inc     auto
        lda     #8
        jsr     dos_status
        dec     auto
        EXPECT  logged, 4
        SERVED  2, A_STATUS
        SERVED  3, A_STATUS
        NO_REPLY

        ; 182, 183: dos_status with no file: just the status.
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
        ; 184 to 188: one that waits, between two others.
        lda     #0
        sta     f3 + RQ_DONE
        BEGIN   f1
        BEGIN   f2
        BEGIN   f3
        CANCEL  f2
        AT_DRIVE 4                      ; f1 flies on
        LAND
        jsr     ext_idle
        REPLY_IS f1
        FORGET
        jsr     ext_idle
        AT_DRIVE 4
        SERVE   IO_OK
        NAMED   want3, WANT3            ; f3 is the next

        ; 189 to 196: f3 in flight: its own request leaves the drive, the
        ; close and the status stay; it is not told of.
        CANCEL  f3
        AT_DRIVE 2
        EXPECT  file_flying + 1, 0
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

        ; 197 to 200: until the close and status are done no other is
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
        AT_DRIVE 4
        EXPECT  file_flying, <f1

        ; 201 to 204: done, not yet told of: forgotten.
        LAND
        CANCEL  f1
        EXPECT  file_flying + 1, 0
        jsr     ext_idle
        EXPECT  f1 + RQ_DONE, 0
        NO_REPLY
        AT_DRIVE 0

        ; 205, 206: told of, the reply not yet taken: it goes.
        BEGIN   f1
        LAND
        jsr     ext_idle
        EXPECT  f1 + RQ_DONE, 1
        CANCEL  f1
        NO_REPLY

        ; 207 to 209: a request cancelled that is no file changes
        ; nothing.
        BEGIN   f1
        BEGIN   f2
        CANCEL  other
        AT_DRIVE 4
        EXPECT  file_flying, <f1
        LAND
        jsr     ext_idle
        jsr     ext_idle
        AT_DRIVE 4                      ; f2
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

        ; 210 to 212: the program's first in flight, its second, f3 and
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
        AT_DRIVE 4
        EXPECT  file_flying + 1, >TEST_HEAP
        EXPECT  file_queue + 1, >TEST_HEAP

        ; 213 to 224: its own end: its block leaves the drive, and when
        ; the close and status are done f2 is the next.
        ldx     #0
        ldy     #OWNER
        jsr     io_cancel
        AT_DRIVE 3
        EXPECT  file_flying + 1, 0
        EXPECT  file_queue, <f2
        EXPECT  file_queue + 1, >f2
        SERVE   IO_OK
        SERVE   IO_OK
        SERVE   IO_OK
        FORGET
        jsr     ext_idle
        AT_DRIVE 4
        SERVE   IO_OK
        SERVE   IO_OK, 60
        SERVED  1, A_WRITE, f2
        SERVE   IO_OK
        SERVE   IO_OK
        jsr     ext_idle
        REPLY_IS f2
        EXPECT  f3 + RQ_DONE, 0
        jsr     ext_idle
        AT_DRIVE 0
        NO_REPLY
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
        lda     rq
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
        inc     logged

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
        ldy     #RQ_ERROR
        lda     give
        sta     (rq),y
        lda     rq
        ldx     rq + 1
        jmp     io_reply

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
