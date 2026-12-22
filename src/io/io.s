; Requests (docs/plan.md, "Requests"): begin_io hands one to the extension
; that took its device, do_io waits for one, io_reply says one is done.
; Replies (requests with RQ_REPLY set) wait in a list until the main
; program takes them, so a reply is heard of between events, never in
; the middle of an extension's work.

        .include "request.inc"
        .include "tag.inc"

        .export begin_io, do_io, io_reply, io_queue, io_take_reply, io_forget, drive_known

        .import device_ext, ext_tag, ext_idle, place_forget
        .importzp r0, r1, r2

DRIVE_FIRST     = 8
COMMANDS        = 15            ; the unit of a drive's commands
DRIVES          = 9             ; 8 to 15, and 16: the RAM disk

        .segment "BSS"

waiting:    .res 2
first:      .res 2              ; the replies' queue: the oldest
last:       .res 2              ; and the newest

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
        sta     r0
        stx     r0+1
        pha                             ; the request on the stack
        txa
        pha
        lda     #0
        ldy     #RQ_ERROR
        sta     (r0),y
        ldy     #RQ_DONE
        sta     (r0),y
        ldy     #RQ_ACTUAL
        sta     (r0),y
        iny
        sta     (r0),y

        ; What writes to a drive: IO_WRITE, or an IO_OPEN whose name is a
        ; command.
        ldy     #RQ_COMMAND
        lda     (r0),y
        cmp     #IO_WRITE
        beq     @writes
        cmp     #IO_OPEN
        bne     @reads
        ldy     #RQ_UNIT
        lda     (r0),y
        cmp     #COMMANDS
        bne     @reads
@writes:
        ldy     #RQ_DEVICE
        lda     (r0),y
        jsr     place_forget
@reads:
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
        ldy     #TAG_BEGIN_IO           ; r0 its begin_io
        lda     (r0),y
        pha
        iny
        lda     (r0),y
        sta     r0+1
        pla
        sta     r0
        pla
        tax
        pla
        jmp     (r0)

@no_device:
        pla
        pla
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
        sta     r1
        lda     #>first
        sta     r1+1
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
queue_done:
        rts

; ------------------------------------------------------------------------
; Forgets the replies waiting, when the main program that made them ends:
; the list is empty when first's high byte is 0.
; ------------------------------------------------------------------------
io_forget:
        lda     #0
        sta     first + 1
        rts

; ------------------------------------------------------------------------
; Takes the oldest reply waiting off the list, if any (jump table), for
; the main program to give to whoever made the request.
;
; @return C  set when there was one: A/X the request
; ------------------------------------------------------------------------
io_take_reply:
        lda     first + 1
        bne     @one
        clc
        rts

@one:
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
        bcs     @wait                   ; always: ext_idle ends with C set
@done:
        ldy     #RQ_ERROR
        lda     (r0),y
        rts
