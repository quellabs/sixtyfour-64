; Reading programs (the main program, applications, libraries) from the
; drive the caller names, through requests, whatever kind of drive it
; is. At start they come through the boot loader instead (start_load,
; a JMP to kxt_load while the main program is read then), from the
; system drive.

        .include "request.inc"
        .include "o65.inc"

        .export load_file, start_load, load_done

        .importzp r0, r1
        .importzp o65_want, o65_text, o65_kind
        .import o65_load, do_io, dos_status

UNIT            = 2             ; the channel they are read through
CHUNK           = 64            ; bytes read at a time
NAME_MAX        = 16

        .segment "DATA"

; The one request that opens (chunk then its name), reads and closes.
file_rq:    REQUEST 8, UNIT, IO_OPEN, chunk, 0, 0

        .segment "HIBSS"

chunk:      .res CHUNK          ; what was read; first the name and ",U,R"
        .assert NAME_MAX + 4 <= CHUNK, error, "the name must fit in chunk"

        .segment "KERNELZP": zeropage

chunk_at:   .res 1              ; the next byte's place in chunk
saved_x:    .res 1
saved_y:    .res 1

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
        stx     file_rq + RQ_DEVICE     ; the drive read from
start_load:                             ; jmp kxt_load while the system starts
        bit     start_load              ; (mainprog.s writes it), else nothing
        sta     o65_want
        sty     load_owner
        jsr     open_file
        bcs     @done                   ; A 0
        lda     #<file_byte
        ldx     #>file_byte
@load_owner:
        ldy     #0                      ; load_owner, written above
        jsr     o65_load
        php
        pha
        jsr     close_file
        pla
        plp
@done:
        ldx     #WANT_ANY               ; keeps A and C
        stx     o65_want

load_owner  = @load_owner + 1           ; its memory's owner, written above

load_done:                              ; kxt_load's end too
        bcs     @failed
        lda     o65_text
        ldx     o65_text + 1
        rts
@failed:
        ldx     o65_kind
        rts

; ------------------------------------------------------------------------
; Opens a file, its name with ",U,R" put in chunk, fast where the drive
; can; otherwise the drive's status says whether it opened.
;
; @param r1  the name, ending in 0
; @return C  set when it could not (the file is closed again), A then 0
; ------------------------------------------------------------------------
open_file:
        ldy     #0
@char:
        lda     (r1),y
        beq     @end
        sta     chunk,y
        iny
        cpy     #NAME_MAX
        bcc     @char
@end:
        ldx     #<-4                    ; -4 to -1: the suffix's 4
@suffix:
        lda     suffix + 4 - $100,x
        sta     chunk,y
        iny
        inx
        bne     @suffix
        sty     file_rq + RQ_LENGTH     ; its high byte stays 0
        stx     chunk_at                ; 0
        lda     #IO_OPEN
        ldx     #UNIT | UNIT_FAST
        jsr     request                 ; Z set: IO_OK
        bne     @failed
        sta     file_rq + RQ_ACTUAL     ; nothing in chunk yet (A IO_OK, 0)
        lda     #CHUNK                  ; from now on it reads
        sta     file_rq + RQ_LENGTH
        clc
        .assert UNIT_FAST = $40, error, "open_file reads UNIT_FAST as V"
        bit     file_rq + RQ_UNIT
        bvs     @done                   ; read fast: no status to ask
        lda     file_rq + RQ_DEVICE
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
        lda     #IO_CLOSE
unit_request:
        ldx     #UNIT
        ; fall through

; ------------------------------------------------------------------------
; Has file_rq done.
;
; @param A  the command (X the unit)
; @return A  as do_io: its error, Z set when it is IO_OK
; ------------------------------------------------------------------------
request:
        sta     file_rq + RQ_COMMAND
        stx     file_rq + RQ_UNIT
        lda     #<file_rq
        ldx     #>file_rq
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
        cpx     file_rq + RQ_ACTUAL     ; the bytes in chunk
        bcc     @have
        lda     file_rq + RQ_ERROR      ; IO_END, or an error, with the last
        bne     @out                    ; ones: C set, none

        ; The next chunk; r0 to r3 wait on the stack meanwhile.
        tax
@save:
        lda     r0,x
        pha
        inx
        cpx     #8
        bne     @save

        lda     #IO_READ
        jsr     unit_request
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
