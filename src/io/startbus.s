; The serial bus while the system starts (docs/plan.md, 10h): files and the
; drives' messages read by the kernel itself, before IEC.KXT is loaded and
; without the C64's KERNAL, which is banked out for good once the kernel
; runs. In BOOT, the heap's after the start: from then on the bus is
; IEC.KXT's, whose routines these are (ext/buscode.inc).
;
; The boot loader's fast reader sends the drive a file's name, and stops
; it part way, with four routines called through JMPs of its own (BOOT_BUS,
; boot.inc), to the KERNAL's at first; bus_take points them here.

        .include "hw.inc"
        .include "request.inc"
        .include "boot.inc"
        .include "bus.inc"

        .export bus_take, bus_answers, bus_open, bus_message, bus_byte
        .export bus_close, bus_untalk, bus_reset_drive
        .export device

        .importzp r0

STATUS          = $90           ; where the fast reader looks: bit 7, no device
CHANNEL         = 2             ; the channel files are read through
SA_COMMANDS     = SA_DATA + 15  ; a drive's command channel

E_MORE          = 0             ; ended: E_END and E_ERROR less 1 are bus_byte's
E_END           = 1
E_ERROR         = 2

        .segment "BOOT"

device:     .res 1              ; the drive all but take_listen call
secondary:  .byte 0             ; listen and talk get the whole address in A
byte:       .res 1
eoi:        .res 1
mask:       .res 1
want:       .res 1
count:      .res 2
ended:      .res 1              ; E_
char_at:    .res 1              ; bus_open's
held:       .byte 0             ; 1: held_byte waits (take_send)
held_byte:  .res 1
kept_x:     .res 1
kept_y:     .res 1

        .include "buscode.inc"

; ------------------------------------------------------------------------
; Points the fast reader's four JMPs at the routines here.
; ------------------------------------------------------------------------
bus_take:
        lda     BOOT_BUS
        sta     r0
        lda     BOOT_BUS + 1
        sta     r0 + 1
        ldy     #TAKEN_SIZE - 1
@byte:
        lda     taken,y
        sta     (r0),y
        dey
        bpl     @byte
        rts

taken:  jmp     take_listen
        jmp     take_second
        jmp     take_send
        jmp     take_unlisten
TAKEN_SIZE = * - taken

; ------------------------------------------------------------------------
; Tells whether the device is there.
;
; @return C  set when it is not
; ------------------------------------------------------------------------
bus_answers:
        lda     #SA_COMMANDS
        jsr     call
        bcs     done
        jsr     unlisten
        clc
done:
        rts

; ------------------------------------------------------------------------
; Resets the device with "UJ". It restarts at once: nothing is waited for.
; ------------------------------------------------------------------------
bus_reset_drive:
        lda     #SA_COMMANDS
        jsr     call
        bcs     done
        lda     #'U'
        jsr     send
        lda     #'J'
        jsr     send_last
        jmp     unlisten

; ------------------------------------------------------------------------
; Opens a USR file for reading (bus_byte). One that is not there shows as
; an error at its first byte.
;
; @param A  its name, ending in 0, low byte (X high byte)
; @return C  set when the device does not answer
; ------------------------------------------------------------------------
bus_open:
        sta     @char + 1
        stx     @char + 2
        lda     #SA_OPEN + CHANNEL
        jsr     call
        bcs     talking
        ldy     #0
@next:
        sty     char_at
@char:
        lda     $FFFF,y                 ; (the name, written above)
        beq     @type
        jsr     send
        bcs     let_go
        ldy     char_at
        iny
        bne     @next                   ; always
@type:
        lda     #','
        jsr     send
        bcs     let_go
        lda     #'U'
        jsr     send_last
        bcs     let_go
        jsr     unlisten
        lda     #SA_DATA + CHANNEL
        bne     start_talk              ; always

; ------------------------------------------------------------------------
; Has the device send its status line (bus_byte), ended by bus_untalk.
;
; @return C  set when it does not answer
; ------------------------------------------------------------------------
bus_message:
        lda     #SA_COMMANDS
start_talk:
        ldx     #E_MORE
        stx     ended
        jsr     talk
        bcc     talking
let_go:
        jsr     release
        sec
talking:
        rts

; ------------------------------------------------------------------------
; Waits for the next byte from the device talking.
;
; @return A  the byte; C set when there is none: A is then 0 at the end, 1
;            after an error, as BOOT_BYTE's. Changes X and Y.
; ------------------------------------------------------------------------
bus_byte:
        lda     ended
        bne     @none
        lda     #CLK_IN
        tax
        jsr     wait_line               ; let go: it has one
        bcs     @error
        jsr     receive_byte
        bcs     @error
        ldx     eoi
        stx     ended                   ; E_END after the last
        rts
@error:
        lda     #E_ERROR
        sta     ended
@none:
        sec
        sbc     #1                      ; C stays set
        rts

; ------------------------------------------------------------------------
; Closes the file, read to its end or not.
; ------------------------------------------------------------------------
bus_close:
        jsr     untalk
        lda     #SA_CLOSE + CHANNEL
        jsr     call
        bcs     talking
        jmp     unlisten

bus_untalk = untalk

; ------------------------------------------------------------------------
; Makes the device listener; on success it holds DATA.
;
; @param A  the secondary address
; @return C  set when it is not there: the lines are let go
; ------------------------------------------------------------------------
call:
        jsr     listen
        bcs     let_go
        jsr     listens
        bcs     let_go
        rts

; ------------------------------------------------------------------------
; Tells whether a device listens, a millisecond after ATN was let go:
; under ATN every device answers, whoever is called.
;
; @return C  set when none does
; ------------------------------------------------------------------------
listens:
        lda     #ONE_MS
        jsr     start_timer
@wait:
        jsr     expired
        beq     @wait
        jmp     bus

; ------------------------------------------------------------------------
; Sends a byte to the listener, send_last with EOI. Changes X and Y.
;
; @param A  the byte
; @return C  set when it was not taken
; ------------------------------------------------------------------------
send_last:
        ldx     #1
        bne     send_x                  ; always
send:
        ldx     #0
send_x:
        stx     eoi
        sta     byte
        jsr     send_byte
        cmp     #IO_OK + 1
        rts

; ------------------------------------------------------------------------
; The fast reader's calls, as the KERNAL's LISTEN, SECOND, CIOUT and UNLSN:
; a byte is held until the next, so that the last goes with EOI, and
; take_send keeps X and Y; bit 7 of STATUS tells that no one listens.
;
; @param A  the device, the secondary address, the byte
; ------------------------------------------------------------------------
take_listen:
        ora     #LISTEN
        jsr     under_atn
        jmp     tell
take_second:
        jsr     under_atn
        bcs     tell
        jsr     atn_off
        jsr     listens
tell:
        lda     #0
        ror
        sta     STATUS
        rts

take_send:
        stx     kept_x
        sty     kept_y
        pha
        lda     held
        beq     @hold
        lda     held_byte
        jsr     send
@hold:
        pla
        sta     held_byte
        lda     #1
        sta     held
        ldx     kept_x
        ldy     kept_y
        rts

take_unlisten:
        lda     held
        beq     @end
        dec     held
        lda     held_byte
        jsr     send_last
@end:
        jmp     unlisten
