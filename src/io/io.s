; Requests (docs/plan.md, "Requests"): begin_io hands a request to the
; extension that took its device, do_io waits for one, io_reply is how an
; extension says one is done. Replies (a request that names where it is
; to go, RQ_REPLY) wait in a list until the main program takes them
; (io_take_reply; the desktop's get_event delivers them to their views),
; so a reply is heard of between events, never in the middle of an
; extension's work.

        .include "request.inc"
        .include "tag.inc"

        .export begin_io, do_io, io_reply, io_queue, io_take_reply, io_forget, drive_known

        .import device_ext, ext_tag, ext_idle
        .importzp r0, r1, r2

DRIVE_FIRST     = 8
DRIVES          = 8

        .segment "BSS"

request:    .res 2              ; begin_io's
waiting:    .res 2              ; do_io's
first:      .res 2              ; the replies to deliver, a queue: the oldest
last:       .res 2              ; and the newest (io_queue)

        .segment "DATA"

; Calls the extension's begin_io written into it.
call_begin: jmp     $0000

        .segment "HICODE"

; ------------------------------------------------------------------------
; Tells whether a drive answered at start and an extension took it (jump
; table): the shell's windows are for those.
;
; @param A  the device
; @return C  clear when it did; A then its extension's number
; ------------------------------------------------------------------------
drive_known:
        sec
        sbc     #DRIVE_FIRST
        cmp     #DRIVES
        bcs     @done
        tax
        lda     device_ext,x
        cmp     #$FF                    ; none: C set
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
        sta     request
        stx     request + 1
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

        ; The extension of its device, if one took it.
        ldy     #RQ_DEVICE
        lda     (r0),y
        jsr     drive_known             ; A its extension
        bcs     @no_device
        asl
        tax
        lda     ext_tag,x
        sta     r0
        lda     ext_tag + 1,x
        sta     r0+1
        ldy     #TAG_BEGIN_IO
        lda     (r0),y
        sta     call_begin + 1
        iny
        lda     (r0),y
        sta     call_begin + 2
        lda     request
        ldx     request + 1
        jmp     call_begin

@no_device:
        lda     #IO_NO_DEVICE                   ; r0 is still the request
        ldy     #RQ_ERROR
        sta     (r0),y
        lda     request
        ldx     request + 1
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
        lda     #1
        ldy     #RQ_DONE
        sta     (r0),y
        ldy     #RQ_REPLY
        lda     (r0),y
        iny
        ora     (r0),y
        beq     @done

        ; At the end of the replies' queue.
        lda     #<first
        sta     r1
        lda     #>first
        sta     r1+1
        jmp     queue_r0
@done:
        rts

; ------------------------------------------------------------------------
; Puts a request at the end of a queue (jump table, for extensions): a
; queue is 4 bytes, the address of its first request, then of its last;
; both 0 when it is empty. Requests are linked through RQ_NEXT.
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

        ; Behind the last, or the first when there is none.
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
        ldy     #2                      ; then it is the last
        bne     @put
@first:
        ldy     #0                      ; the first, and the last
        jsr     @put
        ldy     #2
@put:
        lda     r0
        sta     (r1),y
        iny
        lda     r0+1
        sta     (r1),y
        rts

; ------------------------------------------------------------------------
; Forgets the replies waiting: when the main program is ended (system.s),
; whose they were.
; ------------------------------------------------------------------------
io_forget:
        lda     #0
        sta     first
        sta     first + 1
        rts

; ------------------------------------------------------------------------
; Takes the oldest reply waiting off the list, if there is one (jump
; table): the main program gives it to whoever made the request (the
; desktop: its view, RQ_REPLY, gets CM_IO_DONE).
;
; @return C  set when there was one: A/X the request
; ------------------------------------------------------------------------
io_take_reply:
        lda     first + 1
        bne     @one
        clc
        rts

@one:
        lda     first
        sta     r0
        lda     first + 1
        sta     r0+1
        ldy     #RQ_NEXT
        lda     (r0),y
        sta     first
        iny
        lda     (r0),y
        sta     first + 1
        lda     r0
        ldx     r0+1
        sec
        rts

; ------------------------------------------------------------------------
; Hands a request to its extension and waits until it is done (jump
; table), doing the extensions' work meanwhile. The pointer keeps moving;
; events wait in the queue.
;
; @param A  the request, low byte (X high byte)
; @return A  its RQ_ERROR
; Changes r0 to r3.
; ------------------------------------------------------------------------
do_io:
        sta     waiting
        stx     waiting + 1
        jsr     begin_io
@wait:
        lda     waiting
        sta     r0
        lda     waiting + 1
        sta     r0+1
        ldy     #RQ_DONE
        lda     (r0),y
        bne     @done
        jsr     ext_idle
        jmp     @wait
@done:
        ldy     #RQ_ERROR
        lda     (r0),y
        rts
