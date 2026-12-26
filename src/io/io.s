; Requests (docs/plan.md, "Requests"): begin_io hands one to the extension
; that took its device, do_io waits for one, io_reply says one is done.
; Replies (requests with RQ_REPLY set) wait in a list until the main
; program takes them, so a reply is heard of between events, never in
; the middle of an extension's work.

        .include "request.inc"
        .include "tag.inc"
        .include "nmi.inc"

        .export begin_io, do_io, io_reply, io_queue, io_take_reply, drive_known
        .export io_end, io_end_from, io_drop
        .export nmi_later, nmi_asked, nmi_held, nmi_again
        .export io_lo, io_hi            ; ext.s's, filled at the start

        .import ext_idle
        .import set_r1, mem_owner_of    ; memory.s's
        .importzp r0, r1, r2

DRIVE_FIRST     = 8
DRIVES          = 9             ; 8 to 15, and 16: the RAM disk

; The replies' queue, as io_queue takes one: empty when first's high byte
; is 0, as it is made when the main program that made the requests ends
; (MAINBSS, cleared then: mainprog.s).
        .segment "MAINBSS"

first:      .res 2              ; the oldest
last:       .res 2              ; and the newest
        .assert last = first + 2, error, "a queue is its first, then its last"

        .segment "BSS"

; Each drive's extension's begin_io, as its address less 1 (for an RTS),
; from the start's end on (ext_start_all); a high byte of 0: no extension
; took the drive.
io_lo:      .res DRIVES
io_hi:      .res DRIVES

queue:      .res 2              ; io_drop's: the queue
at:         .res 2              ; and the request looked at
nmi_asked:  .res 1              ; not 0: MAIN_NMI is to be called (nmi.inc)
nmi_held:   .res 1              ; not 0: but not yet, nor may the NMI come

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
        sta     r0
        stx     r0+1
        lda     #0
        ldy     #RQ_ERROR
        sta     (r0),y
        ldy     #RQ_DONE
        sta     (r0),y
        ldy     #RQ_ACTUAL
        sta     (r0),y
        iny
        sta     (r0),y

        ldy     #RQ_DEVICE
        lda     (r0),y
        jsr     drive_known             ; X the drive
        bcs     @no_device
        lda     io_hi,x                 ; its extension's begin_io, less 1,
        pha                             ; on the stack: the rts goes there
        lda     io_lo,x
        pha
        lda     r0
        ldx     r0+1
        rts

@no_device:
        lda     #IO_NO_DEVICE                   ; r0 is still the request
        ldy     #RQ_ERROR
        sta     (r0),y
        bne     reply_r0                        ; always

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
reply_r0:
        lda     #1
        ldy     #RQ_DONE
        sta     (r0),y
        ldy     #RQ_REPLY
        lda     (r0),y
        iny
        ora     (r0),y
        beq     queue_done

        lda     #<first
        ldx     #>first
        jsr     set_r1                  ; (keeps the flags)
        .assert >first <> 0, error, "io_reply's bne needs first off page 0"
        bne     queue_r0                ; always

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
        lda     (r1),y
        sta     r2
        iny
        lda     (r1),y
        sta     r2+1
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
; Takes the oldest reply waiting off the list, if any (jump table), for
; the main program to give to whoever made the request.
;
; @return C  set when there was one: A/X the request
; ------------------------------------------------------------------------
io_take_reply:
        lda     first + 1
        clc
        beq     @done
        sta     r0+1
        lda     first
        sta     r0
        ldy     #RQ_NEXT
        lda     (r0),y
        sta     first
        iny
        lda     (r0),y
        sta     first + 1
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
        sta     @request + 1
        stx     @request + 2
        jsr     begin_io
@wait:
        ldy     #RQ_DONE
        jsr     @request
        bne     @done
        jsr     ext_idle
        bcs     @wait                   ; always: ext_idle ends with C set
@done:
        ldy     #RQ_ERROR
        jsr     @request
        ldx     #0                      ; no longer waited for (request_ended)
        stx     @request + 2
        ldx     nmi_asked
        bne     @asked
        cmp     #IO_OK
        rts

        ; MAIN_NMI put off: called as if the NMI came just after the caller's
        ; jsr (whose address on the stack is one less).
@asked:
        tsx
        inc     $0101,x
        bne     @status
        inc     $0102,x
@status:
        cmp     #IO_OK
        php
        sei
        jmp     nmi_again
@request:
        lda     $FFFF,y                 ; the request, written above
        rts

waited_for  = @request + 1              ; the request do_io waits for

; ------------------------------------------------------------------------
; Puts MAIN_NMI off (jump table): it may jump here in place of its rti,
; its registers back. It is called again, with C set, when the next
; interrupt ends, and when do_io returns, as a program that only reads or
; writes is hardly ever interrupted in its own code.
; ------------------------------------------------------------------------
nmi_later:
        pha
        lda     #NMI_LATER
        sta     nmi_asked
        pla
        rti

; ------------------------------------------------------------------------
; Calls MAIN_NMI as nmi_asked says, C set when it put that off itself: the
; stack as an NMI leaves it, interrupts off.
; ------------------------------------------------------------------------
nmi_again:
        pha
        lda     nmi_asked
        asl                             ; NMI_LATER into C
        lda     #0
        sta     nmi_asked
        pla
        jmp     MAIN_NMI

; ------------------------------------------------------------------------
; Forgets the requests of a program that ends (jump table), before its
; memory goes: the replies waiting, and what the storage extensions hold.
;
; The one do_io waited for goes too, whoever made it (the kernel, reading
; a file for the program): a program ended by force leaves do_io, as the
; stack is started again. One that ends otherwise has none.
;
; io_end_from does so for the owners from Y to A.
;
; @param Y  the owner
; Changes r0 to r3.
; ------------------------------------------------------------------------
io_end:
        tya
io_end_from:
        sty     first_owner
        sta     last_owner
        lda     #<first
        ldx     #>first
        jsr     set_r1
        jsr     io_drop

        ; Each drive's extension's begin_io, with no request (X 0).
        ldx     #DRIVES - 1
@drive:
        lda     io_hi,x
        beq     @next
        txa
        pha
        jsr     @tell
        pla
        tax
@next:
        dex
        bpl     @drive
        rts
@tell:
        lda     io_hi,x                 ; its address less 1: the rts goes there
        pha
        lda     io_lo,x
        pha
        ldx     #0
        rts

; ------------------------------------------------------------------------
; Takes the requests that io_end is about out of a queue (jump table, for
; extensions: only when begin_io is called with X 0).
;
; @param r1  the queue, as io_queue's
; Changes r0 to r2.
; ------------------------------------------------------------------------
io_drop:
        lda     r1
        sta     queue
        lda     r1+1
        sta     queue + 1

        ; The queue made empty; those that stay are put in it again.
        ldy     #1
        lda     (r1),y
        tax
        lda     #0
        sta     (r1),y
        dey
        lda     (r1),y
@request:
        sta     at
        stx     at + 1
        txa
        beq     @done
        jsr     request_ended           ; C clear: it goes
        lda     at
        sta     r0
        lda     at + 1
        sta     r0+1
        ldy     #RQ_NEXT                ; the one after it, before io_queue
        lda     (r0),y                  ; clears that
        pha
        iny
        lda     (r0),y
        pha
        bcc     @next
        lda     queue
        ldx     queue + 1
        jsr     set_r1
        jsr     queue_r0
@next:
        pla
        tax
        pla
        jmp     @request
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the request at is one io_end is about: do_io waited for
; it, or it or the view it replies to is in the memory of one of the
; owners.
;
; @return C  clear when it is. Changes r0 and r1.
; ------------------------------------------------------------------------
request_ended:
        lda     at
        ldx     at + 1
        cpx     waited_for + 1
        bne     @owner
        cmp     waited_for
        clc
        beq     owner_done
@owner:
        jsr     owner_ended
        bcc     owner_done
        lda     at
        sta     r0
        lda     at + 1
        sta     r0+1
        ldy     #RQ_REPLY + 1
        lda     (r0),y
        tax
        dey
        lda     (r0),y
        ; fall through

; ------------------------------------------------------------------------
; Tells whether an address is in the memory of one of the owners.
;
; @param A  the address, low byte (X high byte)
; @return C  clear when it is
; ------------------------------------------------------------------------
owner_ended:
        jsr     mem_owner_of
        bcs     owner_done
first_owner = * + 1
        cmp     #0                      ; the first owner, written by io_end
        bcc     not_ended
        clc                             ; A less the last less 1: C clear when
last_owner  = * + 1
        sbc     #0                      ; at most the last, written there too
        rts
not_ended:
        sec
owner_done:
        rts
