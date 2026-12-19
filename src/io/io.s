; Requests (docs/plan.md, "Requests"): begin_io hands a request to the
; extension that took its device, do_io waits for one, io_reply is how an
; extension says one is done. Replies to views wait in a list until
; get_event delivers them (io_deliver), so a view hears of its request
; between events, never in the middle of an extension's work.

        .include "request.inc"
        .include "tag.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"

        .export begin_io, do_io, io_reply, io_deliver, drive_known

        .import device_ext, ext_tag, ext_idle, message, msg_info
        .importzp r0, r1, self

DRIVE_FIRST     = 8
DRIVES          = 8

        .segment "BSS"

request:    .res 2              ; begin_io's
waiting:    .res 2              ; do_io's
first:      .res 2              ; the replies to deliver: the oldest
last:       .res 2              ; and the newest

        .segment "DATA"

; Calls the extension's begin_io written into it.
call_begin: jmp     $0000

        .segment "HICODE"

; ------------------------------------------------------------------------
; Tells whether a drive answered at start and an extension took it (jump
; table): the shell's windows are for those.
;
; @param A  the device
; @return C  clear when it did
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
        sec
        sbc     #DRIVE_FIRST
        cmp     #DRIVES
        bcs     @no_device
        tax
        lda     device_ext,x
        bmi     @no_device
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
        lda     request
        sta     r0
        lda     request + 1
        sta     r0+1
        lda     #IO_NO_DEVICE
        ldy     #RQ_ERROR
        sta     (r0),y
        lda     request
        ldx     request + 1
        ; fall through

; ------------------------------------------------------------------------
; Marks a request done (jump table, for extensions): RQ_DONE becomes 1,
; and when it names a view the reply waits for io_deliver.
;
; @param A  the request, low byte (X high byte)
; Changes r0 and r1.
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

        ; At the end of the list.
        lda     #0
        ldy     #RQ_NEXT
        sta     (r0),y
        iny
        sta     (r0),y
        lda     first + 1
        bne     @after_last
        lda     r0
        sta     first
        lda     r0+1
        sta     first + 1
        bne     @last
@after_last:
        lda     last
        sta     r1
        lda     last + 1
        sta     r1+1
        ldy     #RQ_NEXT
        lda     r0
        sta     (r1),y
        iny
        lda     r0+1
        sta     (r1),y
@last:
        lda     r0
        sta     last
        lda     r0+1
        sta     last + 1
@done:
        rts

; ------------------------------------------------------------------------
; Delivers the oldest reply waiting, if there is one: its view gets
; CM_IO_DONE as a broadcast, with the request as the info. Called by
; get_event when there is no event. Keeps self.
;
; @return C  set when there was one
; ------------------------------------------------------------------------
io_deliver:
        lda     first + 1
        bne     @one
        clc
        rts

@one:
        ; Off the list.
        lda     first
        sta     r0
        sta     msg_info
        lda     first + 1
        sta     r0+1
        sta     msg_info + 1
        ldy     #RQ_NEXT
        lda     (r0),y
        sta     first
        iny
        lda     (r0),y
        sta     first + 1

        ; To its view.
        PUSH_SELF
        ldy     #RQ_REPLY
        lda     (r0),y
        sta     self
        iny
        lda     (r0),y
        sta     self+1
        lda     #EV_BROADCAST
        ldx     #CM_IO_DONE
        jsr     message
        POP_SELF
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
