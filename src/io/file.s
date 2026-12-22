; Reading programs (the main program, applications, libraries) from the
; drive the caller names, through requests, whatever kind of drive it
; is. At start they come through the boot loader instead (start_load),
; from the system drive.

        .include "request.inc"
        .include "o65.inc"

        .export load_file, start_load

        .importzp r0, r1
        .import o65_load, o65_want, o65_text, o65_kind, do_io, dos_status
        .import place_find, place_keep, place_drop

UNIT            = 2             ; the channel they are read through
CHUNK           = 64            ; bytes read at a time
NAME_MAX        = 16

        .segment "DATA"

start_load: jmp     $0000       ; kxt_load while the system starts, or 0

open_rq:    REQUEST 8, UNIT, IO_OPEN, open_name, 0, 0
read_rq:    REQUEST 8, UNIT, IO_READ, chunk, CHUNK, 0
close_rq:   REQUEST 8, UNIT | UNIT_PLACE, IO_CLOSE, 0, 0, 0

        .segment "HIBSS"

open_name:  .res NAME_MAX + 4   ; its name and ",U,R"
chunk:      .res CHUNK
chunk_len:  .res 1              ; these three in this order (open_file)
chunk_at:   .res 1
ended:      .res 1              ; 1 once the file's end was read
saved_x:    .res 1
saved_y:    .res 1
load_owner: .res 1

        .segment "RODATA"

suffix:     .byte ",U,R"

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads a program from a drive (jump table). At start, while the boot
; loader reads, it comes from the system drive whatever X says.
;
; @param r1  its name, ending in 0
; @param A   the kind it must be
; @param X   the drive's device number
; @param Y   the owner of its memory
; @return C  set when it could not be read: A then why (an O65_ error, or
;            0 when the drive could not open it), and for O65_WRONG_KIND
;            X its kind; else A/X its text, which starts with its tag.
;            Changes r0 to r3.
; ------------------------------------------------------------------------
load_file:
        stx     open_rq + RQ_DEVICE     ; the drive read from
        ldx     start_load + 2
        beq     @requests
        jsr     start_load
        jmp     @text
@requests:
        sta     o65_want
        sty     load_owner
        lda     open_rq + RQ_DEVICE
        sta     read_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        jsr     make_open_name          ; keeps r1

        ; From where it was read before, if that is known; if it is not
        ; there any more, or not right, by its name.
        lda     #<open_rq
        sta     r0
        lda     #>open_rq
        sta     r0 + 1
        lda     open_rq + RQ_DEVICE
        jsr     place_find
        bcs     @named
        lda     open_rq + RQ_LENGTH
        pha
        lda     #0
        sta     open_rq + RQ_SKIP       ; where the name's length is
        lda     #UNIT | UNIT_FAST | UNIT_PLACE
        jsr     read_file
        tay
        pla
        sta     open_rq + RQ_LENGTH
        tya
        bcc     @done
        cmp     #O65_NO_ROOM            ; C set when it is
        beq     @done
        jsr     place_drop
@named:
        lda     #UNIT | UNIT_FAST
        jsr     read_file
        bcs     @done
        lda     #<close_rq
        sta     r0
        lda     #>close_rq
        sta     r0 + 1
        jsr     place_keep
        clc
@done:
        ldx     #WANT_ANY               ; keeps A and C
        stx     o65_want
@text:
        bcs     @failed
        lda     o65_text
        ldx     o65_text + 1
        rts
@failed:
        ldx     o65_kind
        rts

; ------------------------------------------------------------------------
; Opens the file, loads it and closes it, asking for its place.
;
; @param A  the unit to open: UNIT and its flags
; @return C  set when it could not be read: A then an O65_ error, or 0 when
;            it could not be opened. close_rq's RQ_PLACE is its place, or 0.
; ------------------------------------------------------------------------
read_file:
        jsr     open_file
        bcs     @done                   ; A 0
        lda     #<file_byte
        ldx     #>file_byte
        ldy     load_owner
        jsr     o65_load
        php
        pha
        jsr     close_file
        pla
        plp
@done:
        rts

; ------------------------------------------------------------------------
; Makes the name to open: the name and ",U,R".
;
; @param r1  the name, ending in 0
; ------------------------------------------------------------------------
make_open_name:
        ldy     #0
@char:
        lda     (r1),y
        beq     @end
        sta     open_name,y
        iny
        cpy     #NAME_MAX
        bcc     @char
@end:
        ldx     #<-4                    ; -4 to -1: the suffix's 4
@suffix:
        lda     suffix + 4 - $100,x
        sta     open_name,y
        iny
        inx
        bne     @suffix
        sty     open_rq + RQ_LENGTH     ; its high byte stays 0
        rts

; ------------------------------------------------------------------------
; Opens the file in open_rq, fast where the drive can; otherwise the
; drive's status says whether it opened.
;
; @param A  the unit, and its flags
; @return C  set when it could not (the file is closed again), A then 0
; ------------------------------------------------------------------------
open_file:
        sta     open_rq + RQ_UNIT
        ldx     #2
        lda     #0
@clear:
        sta     chunk_len,x             ; chunk_len, chunk_at, ended
        dex
        bpl     @clear
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io                   ; Z set: IO_OK
        bne     @failed
        clc
        .assert UNIT_FAST = $40, error, "open_file reads UNIT_FAST as V"
        bit     open_rq + RQ_UNIT
        bvs     @done                   ; read fast: no status to ask
        lda     open_rq + RQ_DEVICE
        jsr     dos_status
        bcs     @close
@done:
        rts
@close:
        jsr     close_file
@failed:
        lda     #0
        sec
        rts

; ------------------------------------------------------------------------
; Closes the file.
; ------------------------------------------------------------------------
close_file:
        lda     #<close_rq
        ldx     #>close_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Gives the file's next byte, for the o65 loader, reading the next chunk
; when needed. The loader's r0 to r3 are kept round the request.
;
; @return A  the byte; C set when there is none. Keeps X and Y.
; ------------------------------------------------------------------------
file_byte:
        stx     saved_x
        sty     saved_y
@next:
        ldx     chunk_at
        cpx     chunk_len
        bcc     @have
        lda     ended
        bne     @out                    ; C set: none

        ; The next chunk; ended set at the file's end or on an error.
        ; r0 to r3 wait on the stack meanwhile.
        ldx     #0
@save:
        lda     r0,x
        pha
        inx
        cpx     #8
        bne     @save

        lda     #<read_rq               ; its RQ_LENGTH stays CHUNK
        ldx     #>read_rq
        jsr     do_io                   ; Z set: IO_OK
        beq     @read
        inc     ended                   ; IO_END, or an error
@read:
        lda     read_rq + RQ_ACTUAL
        sta     chunk_len
        lda     #0
        sta     chunk_at

        ldx     #7
@restore:
        pla
        sta     r0,x
        dex
        bpl     @restore
        bmi     @next                   ; always
@have:
        lda     chunk,x
        inc     chunk_at
        clc
@out:
        ldx     saved_x
        ldy     saved_y
        rts

