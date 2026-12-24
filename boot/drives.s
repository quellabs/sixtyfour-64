; Asking the drives who they are while the system starts (docs/plan.md,
; "Matching"), for the kernel, which keeps what they answer: sent "UJ", a
; reset (on a 1541 "UI" only sets the bus speed), a drive answers with its
; start-up message. One at a time, and no bus traffic while one restarts:
; a 1541 holds DATA under ATN until its program runs and misses an earlier
; ATN, so resetting all at once hangs the bus.

        .include "boot.inc"

        .export drives_find, drive_ask
        .import bus_answers, bus_message, bus_byte, bus_untalk
        .import bus_reset_drive, device, tick

RETURN          = 13
DRIVE_FIRST     = 8
DRIVE_LAST      = 15
MESSAGE_MAX     = 40
TRIES           = 20            ; for the message after UJ, 0.1 s apart
RESTART         = 30            ; tenths of a second a drive takes to start again
RESTART_TICK    = RESTART / DRIVE_UNITS ; tenths of a second a unit

        .segment "BSS"

present:    .res 1              ; a bit for each drive that answered
boot_drive: .res 1              ; device, kept
tries:      .res 1
tick_in:    .res 1              ; pauses before the next unit
ticking:    .res 1              ; 1 until the drives' units have gone by
message:    .res MESSAGE_MAX + 1
message_len: .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Finds the drives that are there (table).
;
; @return A  a bit for each, device 8 in bit 0
; ------------------------------------------------------------------------
drives_find:
        lda     device
        sta     boot_drive
        lda     #1
        sta     ticking
        lda     #DRIVE_LAST
        sta     device
@drive:
        jsr     bus_answers
        lda     #0
        rol                             ; 1: not there
        eor     #1
        lsr
        rol     present
        dec     device
        lda     device
        cmp     #DRIVE_FIRST
        bcs     @drive
        lda     boot_drive
        sta     device
        lda     present
        rts

; ------------------------------------------------------------------------
; Resets a drive that is there, waits until it is ready and reads its
; start-up message (table). The drives' units of progress go by during the
; first wait.
;
; @param A  the drive
; @return A  the message, ending in 0, low byte (X high byte), Y its
;            length; C set when it gave none
; ------------------------------------------------------------------------
drive_ask:
        sta     device
        jsr     bus_reset_drive
        lda     #RESTART
        sta     tries
        lda     #RESTART_TICK
        sta     tick_in
@wait:
        jsr     pause
        lda     ticking
        beq     @next
        dec     tick_in
        bne     @next
        lda     #RESTART_TICK
        sta     tick_in
        jsr     tick
@next:
        dec     tries
        bne     @wait
        lda     #0
        sta     ticking

        lda     #TRIES
        sta     tries
@try:
        jsr     bus_answers
        bcs     @again
        jsr     read_message
        bcc     @end
@again:
        jsr     pause
        dec     tries
        bne     @try
        sec
@end:
        lda     boot_drive
        sta     device
        lda     #<message
        ldx     #>message
        ldy     message_len
        rts

; ------------------------------------------------------------------------
; Reads the device's status line from its command channel into message, ending in 0.
;
; @return C  set when it does not answer
; ------------------------------------------------------------------------
read_message:
        jsr     bus_message
        bcs     @done
        lda     #0
        sta     message_len
@byte:
        jsr     bus_byte
        bcs     @end
        cmp     #RETURN
        beq     @byte                   ; the last, with EOI
        ldx     message_len
        cpx     #MESSAGE_MAX
        bcs     @byte
        sta     message,x
        inc     message_len
        bne     @byte                   ; always
@end:
        pha                             ; 1 after an error
        jsr     bus_untalk
        pla
        lsr
        bcs     @done
        lda     #0
        ldx     message_len
        sta     message,x
        cmp     message_len             ; C set when there is nothing
@done:
        rts

; ------------------------------------------------------------------------
; Waits about a tenth of a second.
; ------------------------------------------------------------------------
pause:
        ldy     #80
@outer:
        ldx     #0
@inner:
        dex
        bne     @inner
        dey
        bne     @outer
        rts
