; A drive's DOS from programs (jump table): its status read, a command
; sent, and an error shown. Every program that reads or writes files
; needs these, so the system has them once, with one request and one
; status buffer for all (programs run one at a time, and none is in here
; when another is).

        .include "event.inc"
        .include "view.inc"
        .include "request.inc"
        .include "controls.inc"

        .export dos_status, dos_command, error_box, status_text

        .importzp r1
        .import do_io, message_box

STATUS_UNIT     = 15            ; a drive's command channel
STATUS_MAX      = 40            ; its status: "62, FILE NOT FOUND,00,00"

        .segment "DATA"

status_rq:  REQUEST 8, STATUS_UNIT, IO_READ, status_text, STATUS_MAX, 0
command_rq: REQUEST 8, STATUS_UNIT, IO_WRITE, 0, 0, 0

        .segment "HIBSS"

status_text: .res STATUS_MAX + 1

        .segment "RODATA"

no_answer:  .byte "The drive does not answer.", 0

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
        sta     status_rq + RQ_DEVICE
        lda     #<status_rq
        ldx     #>status_rq
        jsr     do_io
        cmp     #IO_END + 1
        bcs     @no_answer

        ; Ended in 0 instead of RETURN.
        ldx     status_rq + RQ_ACTUAL
@end:
        lda     #0
        sta     status_text,x
        dex
        bmi     @check
        lda     status_text,x
        cmp     #KEY_RETURN
        beq     @end
@check:
        lda     #<status_text
        sta     r1
        lda     #>status_text
        sta     r1 + 1
        lda     status_text
        cmp     #'2'                    ; C set from "20" on
        rts
@no_answer:
        lda     #<no_answer
        sta     r1
        lda     #>no_answer
        sta     r1 + 1
        sec
        rts

; ------------------------------------------------------------------------
; Shows a text in a message box with OK, as an error.
;
; @param A  the text, low byte (X high byte)
; @return C  set, so a routine can end with it on failure
; ------------------------------------------------------------------------
error_box:
        sta     r1
        stx     r1 + 1
        lda     #MB_OK | MB_ERROR
        jsr     message_box
        sec
        rts
