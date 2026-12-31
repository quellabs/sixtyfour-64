; The serial bus's shared routines for the bus test, with a small file reader
; round them. Assembled twice (build.ps1): with ext/buscode.inc as it is
; now, and with BETA defined and the copy in beta\, which is that of
; 1.0 beta 1. The test calls either through its table.
;
; A file is read in pieces of PIECE bytes, with UNTALK and TALK between
; them, as the running system does.

        .include "hw.inc"
        .include "request.inc"
        .include "bus.inc"

        .import device, cmd_buf, cmd_len

PIECE           = 128
CHANNEL         = 2

        .ifdef BETA
        .export beta_table
beta_table:
        .else
        .export new_table
new_table:
        .endif
        jmp     open
        jmp     next
        jmp     close
        jmp     command

        .segment "BSS"

secondary:  .res 1
byte:       .res 1
eoi:        .res 1
mask:       .res 1
want:       .res 1
count:      .res 2
ended:      .res 1              ; 1 after the last byte
piece:      .res 1              ; bytes left before the next UNTALK
at:         .res 1

        .segment "CODE"

        .include "buscode.inc"

; ------------------------------------------------------------------------
; Opens the file named in cmd_buf (cmd_len characters).
;
; @return C  set when it cannot be
; ------------------------------------------------------------------------
open:
        lda     #CHANNEL
        sta     secondary
        lda     #0
        sta     ended
        lda     #SA_OPEN
        jsr     listen
        bcs     failed
        jsr     send_buffer
        bcs     failed
again:
        lda     #PIECE
        sta     piece
        lda     #SA_DATA
        jsr     talk
        bcs     failed
        rts
failed:
        jsr     release
        sec
        rts

; ------------------------------------------------------------------------
; Gives the next byte of the file.
;
; @return A  the byte; C set when there is none: A is then 0 at the end, 1
;            after an error
; ------------------------------------------------------------------------
next:
        lda     ended
        bne     @end
        lda     piece
        bne     @talking
        jsr     untalk
        jsr     again
        bcs     @error
@talking:
        dec     piece
        lda     #CLK_IN
        jsr     wait_high
        bcs     @error
        jsr     receive_byte
        bcs     @error
        ldx     eoi
        stx     ended
        rts
@error:
        lda     #1
        sta     ended
        sec
        rts
@end:
        lda     #0
        sec
        rts

; ------------------------------------------------------------------------
; Closes the file.
; ------------------------------------------------------------------------
close:
        jsr     untalk
        lda     #SA_CLOSE
        jsr     listen
        bcs     failed
        jmp     unlisten

; ------------------------------------------------------------------------
; Sends cmd_buf (cmd_len bytes) to the command channel.
;
; @return C  set when the drive did not take it
; ------------------------------------------------------------------------
command:
        lda     #15
        sta     secondary
        lda     #SA_DATA
        jsr     listen
        bcs     failed
        ; fall through

; ------------------------------------------------------------------------
; Sends cmd_buf to the listener, the last byte with EOI, then UNLISTEN.
;
; @return C  set when it was not taken
; ------------------------------------------------------------------------
send_buffer:
        ldx     #0
@byte:
        lda     cmd_buf,x
        sta     byte
        inx
        stx     at
        cpx     cmd_len
        lda     #0
        rol
        sta     eoi
        jsr     send_byte
        cmp     #IO_OK
        bne     failed
        ldx     at
        cpx     cmd_len
        bne     @byte
        jsr     unlisten
        clc
        rts
