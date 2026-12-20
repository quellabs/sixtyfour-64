; Reading programs (docs/plan.md, "Applications" and "The kernel on its
; own"): the main program, applications and libraries alike, from the
; drive the caller names, through requests: whatever kind of drive the
; extension that took the device drives. At start they come through the
; boot loader instead (start_load, kxt.s's kxt_load), from the system
; drive (SYSTEM_DRIVE, the drive the system was booted from), which it
; reads fast with its splash screen still on.

        .include "request.inc"
        .include "o65.inc"

        .export load_file, start_load

        .importzp r0, r1
        .import o65_load, o65_want, o65_text, o65_kind, do_io, dos_status

UNIT            = 2             ; the channel they are read through
CHUNK           = 64            ; bytes read at a time
NAME_MAX        = 16

        .segment "DATA"

start_load: jmp     $0000       ; kxt_load while the system starts, or 0

; The requests: open the file, read it, close it.
open_rq:    REQUEST 8, UNIT, IO_OPEN, open_name, 0, 0
read_rq:    REQUEST 8, UNIT, IO_READ, chunk, CHUNK, 0
close_rq:   REQUEST 8, UNIT, IO_CLOSE, 0, 0, 0

        .segment "HIBSS"

open_name:  .res NAME_MAX + 4   ; its name and ",U,R"
chunk:      .res CHUNK          ; file_byte's: what was read
chunk_len:  .res 1
chunk_at:   .res 1
ended:      .res 1              ; 1 once the file's end was read
saved_x:    .res 1
saved_y:    .res 1
saved_r:    .res 8              ; r0 to r3, while a request is waited for
load_owner: .res 1
device:     .res 1              ; the drive read from

        .segment "RODATA"

suffix:     .byte ",U,R"

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads a program from a drive: the main program, an application or a
; library (jump table). At start, while the boot loader reads, it comes
; from the system drive whatever X says.
;
; @param r1  its name, ending in 0
; @param A   the kind it must be
; @param X   the drive (its device number; SYSTEM_DRIVE has the system's)
; @param Y   the owner of its memory
; @return C  set when it could not be read: A then why (an O65_ error, or
;            0 when the drive could not open it), and for O65_WRONG_KIND
;            X its kind; else A/X its text, which starts with its tag
;            (o65_handle and o65_data say where the rest went). Changes
;            r0 to r3.
; ------------------------------------------------------------------------
load_file:
        stx     device
        ldx     start_load + 2          ; at start: through the boot loader
        beq     @requests
        jsr     start_load
        jmp     @text
@requests:
        sta     o65_want
        sty     load_owner
        lda     device
        sta     open_rq + RQ_DEVICE
        sta     read_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        jsr     make_open_name
        jsr     open_file
        bcs     @not_open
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
@not_open:
        lda     #0
        sec
        bcs     @done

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
        ldx     #0
@suffix:
        lda     suffix,x
        sta     open_name,y
        iny
        inx
        cpx     #4
        bcc     @suffix
        sty     open_rq + RQ_LENGTH
        lda     #0
        sta     open_rq + RQ_LENGTH + 1
        rts

; ------------------------------------------------------------------------
; Opens the file named in open_rq, to be read fast where the drive can;
; read the usual way, the drive is asked whether it could open it.
;
; @return C  set when it could not (the file is closed again)
; ------------------------------------------------------------------------
open_file:
        lda     #0
        sta     chunk_len
        sta     chunk_at
        sta     ended
        lda     #UNIT | UNIT_FAST
        sta     open_rq + RQ_UNIT
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_OK
        bne     @failed
        lda     open_rq + RQ_UNIT
        and     #UNIT_FAST
        beq     @status
        clc                             ; read fast: no status to ask
        rts

        ; The drive's status says whether it was found.
@status:
        lda     device
        jsr     dos_status
        bcs     @close
        rts
@close:
        jsr     close_file
@failed:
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
; Gives the file's next byte, for the o65 loader: from the chunk read,
; reading the next CHUNK bytes when it is used up. The loader's r0 to r3
; are kept round the request.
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
        bne     @none
        jsr     read_chunk
        jmp     @next
@have:
        lda     chunk,x
        inc     chunk_at
        ldx     saved_x
        ldy     saved_y
        clc
        rts
@none:
        ldx     saved_x
        ldy     saved_y
        sec
        rts

; ------------------------------------------------------------------------
; Reads the next chunk of the file; at its end, or after an error, ended
; is set.
; ------------------------------------------------------------------------
read_chunk:
        ldx     #7
@save:
        lda     r0,x
        sta     saved_r,x
        dex
        bpl     @save

        lda     #<CHUNK
        sta     read_rq + RQ_LENGTH
        lda     #>CHUNK
        sta     read_rq + RQ_LENGTH + 1
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        cmp     #IO_OK
        beq     @read
        inc     ended                   ; IO_END, or an error
@read:
        lda     read_rq + RQ_ACTUAL
        sta     chunk_len
        lda     #0
        sta     chunk_at

        ldx     #7
@restore:
        lda     saved_r,x
        sta     r0,x
        dex
        bpl     @restore
        rts

