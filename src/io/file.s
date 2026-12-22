; Reading programs (the main program, applications, libraries) from the
; drive the caller names, through requests, whatever kind of drive it
; is. At start they come through the boot loader instead (start_load),
; from the system drive.

        .include "request.inc"
        .include "o65.inc"

        .export load_file, start_load

        .importzp r0, r1
        .importzp o65_want, o65_text, o65_kind
        .import o65_load, do_io, dos_status

UNIT            = 2             ; the channel they are read through
CHUNK           = 64            ; bytes read at a time
NAME_MAX        = 16

        .segment "DATA"

start_load: jmp     $0000       ; kxt_load while the system starts, or 0

open_rq:    REQUEST 8, UNIT, IO_OPEN, open_name, 0, 0
read_rq:    REQUEST 8, UNIT, IO_READ, chunk, CHUNK, 0
close_rq:   REQUEST 8, UNIT, IO_CLOSE, 0, 0, 0

        .segment "HIBSS"

open_name:  .res NAME_MAX + 4   ; its name and ",U,R"
chunk:      .res CHUNK

        .segment "KERNELZP": zeropage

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
        jsr     make_open_name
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
; Opens the file named in open_rq, fast where the drive can; otherwise
; the drive's status says whether it opened.
;
; @return C  set when it could not (the file is closed again), A then 0
; ------------------------------------------------------------------------
open_file:
        ldx     #2
        lda     #0
@clear:
        sta     chunk_len,x             ; chunk_len, chunk_at, ended
        dex
        bpl     @clear
        lda     #UNIT | UNIT_FAST
        sta     open_rq + RQ_UNIT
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

