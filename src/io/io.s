; Requests (docs/plan.md, "Requests"): begin_io hands one to the extension
; that took its device, do_io waits for one, io_reply says one is done.
; Replies (requests with RQ_REPLY set) wait in a list until the main
; program takes them, so a reply is heard of between events, never in
; the middle of an extension's work. Whole files (read_file) are dos.s's;
; their queue is here, beside the replies'.

        .include "request.inc"
        .include "tag.inc"
        .include "nmi.inc"

        .export begin_io, do_io, io_reply, io_queue, io_take_reply, drive_known
        .export io_cancel, io_end, io_drop
        .export nmi_later, nmi_asked, nmi_again
        .export io_lo, io_hi            ; ext.s's, filled at the start
        .export io_take, reply_now, goes, start_request ; dos.s's, for files
        .export queue_at, drop_at
        .export file_queue, file_flying, file_flying_hi, FILE_QUEUE_AT

        .import ext_work                ; ext.s's
        .import file_drop, file_step    ; dos.s's
        .import set_r1, owned, owner_to_end ; memory.s's
        .importzp r0, r1, r2, r3

DRIVE_FIRST     = 8
DRIVES          = 9             ; 8 to 15, and 16: the RAM disk

; The replies' queue, as io_queue takes one: empty when first's high byte
; is 0, as it is made when the main program that made the requests ends
; (MAINBSS, cleared then: mainprog.s).
        .segment "MAINBSS"

first:      .res 2              ; the oldest
last:       .res 2              ; and the newest
        .assert last = first + 2, error, "a queue is its first, then its last"

; The files that wait their turn (dos.s), a queue as the replies'. The
; one in flight is file_flying: its own request replies to no one, as the
; kernel tells of it (io_reply).
file_queue:  .res 4
FILE_QUEUE_AT   = file_queue - first    ; io_take's X for it
        .assert >file_queue = >first, lderror, "queue_at and drop_at: both queues in one page"

        .segment "BSS"

; Each drive's extension's begin_io, as its address less 1 (for an RTS),
; from the start's end on (ext_start_all); a high byte of 0: no extension
; took the drive.
io_lo:      .res DRIVES
io_hi:      .res DRIVES

                                ; not while the NMI is held off (irq.s)

        .segment "HICODE"

; ------------------------------------------------------------------------
; Tells whether a drive answered at start and an extension took it (jump
; table): the shell's windows are for those.
;
; @param A  the device
; @return C  clear when it did; X then the drive's place in io_lo and io_hi
; ------------------------------------------------------------------------
drive_known:
        sec
        sbc     #DRIVE_FIRST
        cmp     #DRIVES
        bcs     @done
        tax
        lda     #0
        cmp     io_hi,x                 ; none: C set
@done:
        rts

; ------------------------------------------------------------------------
; Hands a request to the extension that took its device (jump table). It
; returns at once; the extension replies when the work is done.
;
; @param A  the request, low byte (X high byte)
; Changes r0 to r3.
; ------------------------------------------------------------------------
begin_io:
        jsr     start_request
        ldy     #RQ_DEVICE
        lda     (r0),y
        jsr     drive_known             ; X the drive
        bcs     no_device
        ; fall through

; ------------------------------------------------------------------------
; Goes to the begin_io of a drive's extension with r0 in A and X: the
; request, or with a high byte of 0 none (io_end).
;
; @param X  the drive's place in io_lo and io_hi
; ------------------------------------------------------------------------
to_extension:
        lda     io_hi,x                 ; its address less 1, on the stack: the
        pha                             ; rts goes there
        lda     io_lo,x
        pha
        lda     r0
        ldx     r0+1
        rts

; ------------------------------------------------------------------------
; Points r0 at a request, or a file's block (dos.s), and has it say that
; nothing of it is done yet.
;
; @param A  the request, low byte (X high byte, kept)
; ------------------------------------------------------------------------
start_request:
        sta     r0
        stx     r0+1
        .assert RQ_ACTUAL = 0 && RQ_ERROR = 2 && RQ_DONE = 3, error, "start_request clears the request's first four bytes"
        lda     #0
        ldy     #RQ_DONE
@clear:
        sta     (r0),y
        dey
        bpl     @clear
        rts

no_device:
        lda     #IO_NO_DEVICE                   ; r0 is still the request
        ldy     #RQ_ERROR
        sta     (r0),y
        lda     r0
        ldx     r0+1
        ; fall through

; ------------------------------------------------------------------------
; Marks a request done (jump table, for extensions): RQ_DONE becomes 1,
; and when it names where the reply goes it waits for io_take_reply.
;
; @param A  the request, low byte (X high byte)
; Changes r0 to r2.
; ------------------------------------------------------------------------
io_reply:
        sta     r0
        stx     r0+1
@low:
        cmp     #0                      ; file_flying: a file's own request,
        bne     reply_now               ; its part is back, which the kernel
                                        ; tells of (file_work)
        cpx     #0                      ; file_flying_hi: 0: none
        bne     reply_now
file_flying     := @low + 1
file_flying_hi  := file_flying + 4
        inc     file_step
        rts
reply_now:
        lda     #1
        ldy     #RQ_DONE
        sta     (r0),y
        .assert RQ_REPLY = RQ_DONE + 1, error, "io_reply reads RQ_REPLY after RQ_DONE"
        iny
        lda     (r0),y
        iny
        ora     (r0),y
        beq     queue_done

        lda     #<first
        ; fall through

; ------------------------------------------------------------------------
; Puts the request r0 at the end of a queue of those here.
;
; @param A  the queue, low byte
; @return Z  clear. Changes r1 and r2.
; ------------------------------------------------------------------------
queue_at:
        ldx     #>first
        jsr     set_r1
        bne     queue_r0                ; always: >first is not 0

; ------------------------------------------------------------------------
; Puts a request at the end of a queue (jump table, for extensions): 4
; bytes, the first request's address then the last's, 0 when empty.
; Requests are linked through RQ_NEXT.
;
; @param A   the request, low byte (X high byte)
; @param r1  the queue
; Changes r0 and r2.
; ------------------------------------------------------------------------
io_queue:
        sta     r0
        stx     r0+1
queue_r0:
        lda     #0
        ldy     #RQ_NEXT
        sta     (r0),y
        iny
        sta     (r0),y

        ldy     #1
        lda     (r1),y
        beq     @first
        ldy     #2
        jsr     r2_at_r1
        ldy     #RQ_NEXT
        lda     r0
        sta     (r2),y
        iny
        lda     r0+1
        sta     (r2),y
        bne     @last                   ; always: not in page 0
@first:
        ldy     #0                      ; the first, and the last
        jsr     @put
@last:
        ldy     #2
@put:
        lda     r0
        sta     (r1),y
        iny
        lda     r0+1
        sta     (r1),y
queue_done:
        rts

; ------------------------------------------------------------------------
; Points r2 at what a queue holds: its first request, or its last.
;
; @param r1  the queue
; @param Y   0: the first; 2: the last
; @return Z  set when its high byte is 0; Y one more
; ------------------------------------------------------------------------
r2_at_r1:
        lda     (r1),y
        sta     r2
        iny
        lda     (r1),y
        sta     r2+1
        rts

; ------------------------------------------------------------------------
; Takes the oldest reply waiting off the list, if any (jump table), for
; the main program to give to whoever made the request.
;
; @return C  set when there was one: A/X the request
; ------------------------------------------------------------------------
io_take_reply:
        ldx     #0
        ; fall through

; ------------------------------------------------------------------------
; Takes the oldest request off a queue of those here.
;
; @param X  0: the replies'; FILE_QUEUE_AT: the whole files'
; @return C  set when there was one: A/X the request, and r0
; ------------------------------------------------------------------------
io_take:
        lda     first + 1,x
        clc
        beq     @done
        sta     r0+1
        lda     first,x
        sta     r0
        ldy     #RQ_NEXT
        lda     (r0),y
        sta     first,x
        iny
        lda     (r0),y
        sta     first + 1,x
        lda     r0
        ldx     r0+1
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Hands a request to its extension and waits until it is done (jump
; table), doing the extensions' work meanwhile.
;
; @param A  the request, low byte (X high byte)
; @return A  its RQ_ERROR; Z set when it is IO_OK
; Changes r0 to r3.
; ------------------------------------------------------------------------
        .assert IO_OK = 0, error, "do_io's Z is IO_OK"
do_io:
        sta     waited_for
        stx     waited_for + 1
        jsr     begin_io
@wait:
        ldy     #RQ_DONE
        jsr     @request
        bne     @done
        jsr     ext_work                ; (no whole file is begun meanwhile)
        bcs     @wait                   ; always: ext_work ends with C set
@request:
        lda     $FFFF,y                 ; the request, written above
        rts
@done:
        .assert RQ_ERROR = RQ_DONE - 1, error, "do_io reads RQ_ERROR before RQ_DONE"
        dey
        jsr     @request
        ldx     #0                      ; no longer waited for (io_drop)
        stx     waited_for + 1
        .assert * = nmi_asked - 1, error, "nmi_asked moved"
        ldx     #0                      ; nmi_asked: not 0: MAIN_NMI is to be
        bne     @asked                  ; called (nmi.inc); not while the NMI
                                        ; is held off (irq.s)
        tay                             ; Z by it
        rts

        ; MAIN_NMI put off: called as if the NMI came just after the caller's
        ; jsr (whose address on the stack is one less).
@asked:
        tsx
        inc     $0101,x
        bne     @status
        inc     $0102,x
@status:
        tay
        php
        sei
        ; fall through

waited_for      = @request + 1          ; the request do_io waits for
nmi_asked       := waited_for + 13

; ------------------------------------------------------------------------
; Calls MAIN_NMI as nmi_asked says, C set for the keys and clear when it
; put that off itself: the stack as an NMI leaves it, interrupts off.
; nmi_asked is 0 after it, with no variable but itself: an NMI may come
; anywhere here (nmi.inc).
; ------------------------------------------------------------------------
        .assert NMI_KEYS = 3 && NMI_LATER = 1, error, "nmi_again's shifts"
nmi_again:
        lsr     nmi_asked
        lsr     nmi_asked               ; NMI_KEYS' other bit into C
        jmp     MAIN_NMI

; ------------------------------------------------------------------------
; Puts MAIN_NMI off (jump table): it may jump here in place of its rti,
; its registers back. It is called again, with C clear, when the next
; interrupt ends, and when do_io returns, as a program that only reads or
; writes is hardly ever interrupted in its own code.
; ------------------------------------------------------------------------
nmi_later:
        inc     nmi_asked               ; NMI_LATER
        rti

; ------------------------------------------------------------------------
; Cancels a request (jump table), wherever it is: waiting for its turn,
; worked on (its extension lets the device go), or done and waiting to be
; told of. It is the program's again and no reply comes for it: its
; RQ_DONE is still 0, unless it was done already. With no request all of
; an owner's are cancelled.
;
; io_end is owner_end's: the requests of the owners that end (owned,
; memory.s), before their memory goes.
;
; The replies waiting are gone through, the whole files (file_drop), and
; what the storage extensions hold: io_drop tells which go. With an
; owner's, the one do_io waited for goes too, whoever made it (the kernel, reading a file for the program):
; a program ended by force leaves do_io, as the stack is started again.
; One that ends otherwise has none. A single request is cancelled as that
; one, with an owner no block has. None is waited for after.
;
; Not from a frame hook, nor from an extension's work.
;
; @param A  the request, low byte (X high byte); X 0: none, and
; @param Y  the owner whose requests go
; Changes r0 to r3.
; ------------------------------------------------------------------------
NO_OWNER        = $FF

io_cancel:
        cpx     #0
        beq     @owner
        sta     waited_for
        stx     waited_for + 1
        ldy     #NO_OWNER
@owner:
        jsr     owner_to_end
        ; fall through
io_end:
        lda     #<first
        jsr     drop_at
        jsr     file_drop

        ; Each drive's extension's begin_io, with no request (X 0).
        ldx     #DRIVES - 1
@drive:
        lda     io_hi,x
        beq     @next
        txa
        pha
        lda     #0
        sta     r0+1
        jsr     to_extension
        pla
        tax
@next:
        dex
        bpl     @drive
        inx                             ; 0
        stx     waited_for + 1
        rts

; ------------------------------------------------------------------------
; As io_drop, for a queue of those here.
;
; @param A  the queue, low byte
; ------------------------------------------------------------------------
drop_at:
        ldx     #>first
        jsr     set_r1
        ; fall through

; ------------------------------------------------------------------------
; Takes the requests that are cancelled out of a queue (jump table, for
; extensions: only when begin_io is called with X 0): goes tells which.
;
; @param r1  the queue, as io_queue's
; Changes r0 to r3.
; ------------------------------------------------------------------------
io_drop:
        lda     r1                      ; the queue, in r3 from here
        sta     r3
        lda     r1+1
        sta     r3+1

        ; The queue made empty; those that stay are put in it again.
        ldy     #0
        jsr     r2_at_r1                ; the request looked at
        beq     @done
        lda     #0
        sta     (r1),y

        ; The one after it waits on the stack: io_queue clears it, and r2.
@request:
        ldy     #RQ_NEXT + 1
        lda     (r2),y
        pha
        dey
        lda     (r2),y
        pha
        jsr     goes
        bcc     @next
        lda     r3
        ldx     r3+1
        jsr     set_r1
        lda     r2
        ldx     r2+1
        jsr     io_queue
@next:
        pla
        sta     r2
        pla
        sta     r2+1
        bne     @request
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether a request is cancelled: the one do_io waited for, which
; io_cancel's one request is too, or one that is, or whose view to reply
; to is, in the memory of an owner that ends.
;
; @param r2  the request
; @return C  clear when it is
; Keeps r2 and r3.
; ------------------------------------------------------------------------
goes:
        ldy     #RQ_REPLY + 1
        lda     (r2),y
        tax
        dey
        lda     (r2),y
        jsr     owned                   ; its view's owner ends
        bcc     @done
        lda     r2
        ldx     r2+1
        cpx     waited_for + 1
        bne     @owner
        cmp     waited_for
        beq     @gone
@owner:
        jmp     owned
@gone:
        clc
@done:
        rts
