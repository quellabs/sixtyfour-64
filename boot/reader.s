; Reading while the system starts (docs/plan.md, 10i): files from any drive,
; for the loader and, through its table, for the kernel, before IEC.KXT is
; loaded: fast from a drive that takes the fast reader's program
; (boot/fast.s), otherwise over the standard serial bus. The C64's KERNAL
; is not used from here on: the bus's routines are IEC.KXT's too
; (ext/buscode.inc).
;
; The fast reader sends the drive a file's name, and stops it part way,
; with four routines called through JMPs of its own (bus_calls), to the
; KERNAL's in the first stage; reader_init points them here.

        .include "hw.inc"
        .include "request.inc"
        .include "bus.inc"

        .export reader_init, read_open, read_byte, read_close, is_fast
        .export bus_answers, bus_message, bus_byte, bus_untalk
        .export bus_reset_drive

        .import fast_open, fast_byte, fast_close, bus_calls, device

STATUS          = $90           ; where the fast reader looks: bit 7, no device
CHANNEL         = 2             ; the channel files are read through
CHANNEL_LIST    = 0             ; the directory's, as LOAD"$" gives it
SA_COMMANDS     = SA_DATA + 15  ; a drive's command channel

E_MORE          = 0             ; ended: E_END and E_ERROR less 1 are read_byte's
E_END           = 1
E_ERROR         = 2

        .segment "BSS"

is_fast:    .res 1              ; not 0: the file is read fast
secondary:  .res 1              ; the channel: listen and talk add it (15 with
                                ; any is 15)
byte:       .res 1
eoi:        .res 1
mask:       .res 1
want:       .res 1
count:      .res 2
ended:      .res 1              ; E_
held:       .res 1              ; 1: held_byte waits (take_send)
held_byte:  .res 1
kept_x:     .res 1
kept_y:     .res 1

        .segment "CODE"

        .include "buscode.inc"

; ------------------------------------------------------------------------
; Points the fast reader's four JMPs at the routines here; first of all.
; ------------------------------------------------------------------------
reader_init:
        lda     #0
        sta     held
        sta     secondary
        ldy     #TAKEN_SIZE - 1
@byte:
        lda     taken,y
        sta     bus_calls,y
        dey
        bpl     @byte
        rts

taken:  jmp     take_listen
        jmp     take_second
        jmp     take_send
        jmp     take_unlisten
TAKEN_SIZE = * - taken

; ------------------------------------------------------------------------
; Opens a file for reading, whatever its type, or "$": fast that gives the
; directory's blocks, otherwise the listing LOAD"$" gives (table).
;
; @param A  its name, ending in 0, low byte (X high byte)
; @return C  set when it cannot be read. One that is not there may show
;            only at its first byte
; ------------------------------------------------------------------------
read_open:
        sta     name_at + 1
        stx     name_at + 2
        ldy     #1
        sty     is_fast
        jsr     fast_open
        bcc     @done
        lsr                             ; 1: the drive could not read it
        bcs     @done
        dec     is_fast
        tay                             ; 0
        sty     ended                   ; E_MORE
        ldx     #CHANNEL
        jsr     name_at
        cmp     #'$'
        bne     @channel
        ldx     #CHANNEL_LIST
@channel:
        stx     secondary
        lda     #SA_OPEN
        jsr     call
        bcs     @done
        ldy     #0
@char:
        jsr     name_at
        beq     @named
        jsr     take_send
        iny
        bne     @char                   ; always
@named:
        jsr     take_unlisten
        lda     #SA_DATA
        jmp     start_talk
@done:
        rts

name_at:
        lda     $FFFF,y                 ; (the name, written above)
        rts

; ------------------------------------------------------------------------
; Gives the next byte of the open file (table).
;
; @return A  the byte; C set when there is none: A is then 0 at the end, 1
;            after an error. Keeps X and Y.
; ------------------------------------------------------------------------
read_byte:
        lda     is_fast
        beq     @bus
        jmp     fast_byte
@bus:
        stx     kept_x
        sty     kept_y
        jsr     bus_byte
        ldx     kept_x
        ldy     kept_y
        rts

; ------------------------------------------------------------------------
; Closes the file, read to its end or not (table).
; ------------------------------------------------------------------------
read_close:
        lda     is_fast
        beq     @bus
        jmp     fast_close
@bus:
        jsr     untalk
        lda     #SA_CLOSE
        jsr     call
        bcs     @done
        jmp     unlisten
@done:
        rts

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
