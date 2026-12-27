; The records library, RECORDS: small files of settings, read into the
; caller's buffer, their records found, put and dropped there, and written
; back so that a write cut short never loses the old file. Usage and the
; file are in sdk/records.inc.
;
; Like every library, it keeps no caller state between calls.

        .include "sixtyfour.inc"
        .include "request.inc"
        .include "records.inc"

UNIT            = 2             ; the channel files go through
COMMAND_MAX     = 40            ; "R0:" name "=" name ".TMP"
        .assert 3 + 2 * REC_NAME_MAX + 5 <= COMMAND_MAX, error, "a rename must fit"

        .segment "TAG"

        LIBRARY 1, entries, "RECORDS"

        .segment "CODE"

entries:
        jmp     read
        jmp     find
        jmp     put
        jmp     drop
        jmp     save

        .segment "RODATA"

; Pieces of the names and commands, each ending in 0 (add_text).
texts:
text_tmp    = * - texts
        .byte   ".TMP", 0
text_read   = * - texts
        .byte   ",S,R", 0
text_write  = * - texts
        .byte   ",S,W", 0
text_scratch = * - texts
        .byte   "S0:", 0
text_rename = * - texts
        .byte   "R0:", 0
text_from   = * - texts
        .byte   "=", 0

magic:  .byte   "64"

        .segment "DATA"

; Drives, lengths and the buffer are filled in each time.
open_rq:    REQUEST 8, UNIT, IO_OPEN, command, 0, 0
data_rq:    REQUEST 8, UNIT, 0, 0, 0, 0
close_rq:   REQUEST 8, UNIT, IO_CLOSE, 0, 0, 0

        .segment "BSS"

drive:      .res 1
kind:       .res 1
name:       .res 2              ; the file's name (r1)
buffer:     .res 2              ; r2: requests may change it
command:    .res COMMAND_MAX    ; a name to open, or a DOS command
command_len: .res 1
tag:        .res 1
length:     .res 1
place:      .res 1
end:        .res 1              ; where the end's 0 is
to:         .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; REC_READ: reads a file, or when it is not good what a save cut short
; left of it as <name>.TMP: that is only there without the file when it
; was written whole.
; ------------------------------------------------------------------------
read:
        stx     kind
        jsr     take
        jsr     start_command
        jsr     read_records
        bcc     @done
        jsr     start_command
        ldx     #text_tmp
        jsr     add_text
        jsr     read_records
        bcc     @done

        ; Neither: a file with no records.
        ldy     #REC_FIRST
        lda     #0
        sta     (r2),y
        dey
        lda     kind
        sta     (r2),y
@magic:
        dey
        lda     magic,y
        sta     (r2),y
        tya
        bne     @magic
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Reads the file named in command into the buffer and checks it: its
; magic, its kind, and its records and the end's 0 within what was read.
;
; @return C  set when it is not good; r2 the buffer
; ------------------------------------------------------------------------
read_records:
        ldx     #text_read
        jsr     add_text
        jsr     open
        bcs     @bad
        lda     #IO_READ
        ldy     #REC_BUFFER - 1
        jsr     transfer
        cmp     #IO_END + 1
        php
        jsr     close
        plp
        bcs     @bad
        jsr     buffer_to_r2

        ldy     #REC_KIND
        lda     (r2),y
        cmp     kind
        bne     @bad
@magic:
        dey
        lda     (r2),y
        cmp     magic,y
        bne     @bad
        tya
        bne     @magic

        ldy     #REC_FIRST
@record:
        cpy     data_rq + RQ_ACTUAL
        bcs     @bad
        lda     (r2),y
        beq     @end
        jsr     next
        bcs     @bad
        tay
        bcc     @record                 ; always
@end:
        cpy     #REC_MAX                ; C clear: at most a block
        rts
@bad:
        jsr     buffer_to_r2
        sec
        rts

; ------------------------------------------------------------------------
; REC_FIND: finds the next record with a tag.
; ------------------------------------------------------------------------
find:
        sta     tag
@record:
        lda     (r2),y
        beq     @none
        cmp     tag
        beq     @found
        jsr     next
        tay
        bne     @record                 ; always
@found:
        jsr     next
        tax
        iny
        lda     (r2),y
        dey
        clc
        rts
@none:
        ldy     #0
        sec
        rts

; ------------------------------------------------------------------------
; Gives the place after a record.
;
; @param Y  its place
; @return A  the place after it; C set when that is past the buffer. Keeps
;            X and Y.
; ------------------------------------------------------------------------
next:
        iny
        tya
        sec                             ; past the length too
        adc     (r2),y
        dey
        rts

; ------------------------------------------------------------------------
; Finds the end's 0.
;
; @return Y  its place (also in end). Keeps X.
; ------------------------------------------------------------------------
find_end:
        ldy     #REC_FIRST
@record:
        lda     (r2),y
        beq     @end
        jsr     next
        tay
        bne     @record                 ; always
@end:
        sty     end
        rts

; ------------------------------------------------------------------------
; REC_PUT: puts a record at the end, in place of one or as a new one.
; ------------------------------------------------------------------------
put:
        sta     tag
        stx     length
        sty     place

        ; Room? The end's place once the old one is gone, then the new one
        ; in; the 0 goes there.
        jsr     find_end
        ldx     #0                      ; the old one's bytes
        ldy     place
        beq     @old
        jsr     next
        sec
        sbc     place
        tax
@old:
        stx     to
        lda     end
        sec
        sbc     to
        clc
        adc     length
        bcs     @no
        adc     #REC_DATA
        bcs     @no
        cmp     #REC_MAX
        bcs     @no

        ldy     place
        beq     @add
        jsr     drop
@add:
        jsr     find_end
        lda     tag
        sta     (r2),y
        iny
        lda     length
        sta     (r2),y
        iny
        sty     to
        ldy     #0
@byte:
        cpy     length
        beq     @end
        lda     (r1),y
        sty     place
        ldy     to
        sta     (r2),y
        inc     to
        ldy     place
        iny
        bne     @byte                   ; always
@end:
        ldy     to
        lda     #0
        sta     (r2),y
        clc
@no:
        rts

; ------------------------------------------------------------------------
; REC_DROP: takes a record out, what is after it moved down.
; ------------------------------------------------------------------------
drop:
        sty     to
        jsr     next
        pha
        jsr     find_end
        pla
        tay
@byte:
        lda     (r2),y
        sty     place
        ldy     to
        sta     (r2),y
        inc     to
        ldy     place
        iny
        cpy     end
        bcc     @byte
        beq     @byte                   ; the end's 0 too
        rts

; ------------------------------------------------------------------------
; REC_SAVE: writes the buffer as <name>.TMP, any left by a failed save
; scratched first, and closes it; then scratches the old file and renames
; the new one. The scratches' results are not looked at: no such file is
; fine, and after any other error the next step fails.
; ------------------------------------------------------------------------
save:
        jsr     take
        jsr     find_end
        jsr     scratch
        ldx     #text_tmp
        jsr     add_text
        jsr     send

        jsr     start_command
        ldx     #text_tmp
        jsr     add_text
        ldx     #text_write
        jsr     add_text
        jsr     open
        bcs     @failed
        lda     #IO_WRITE
        ldy     end
        iny                             ; the 0 too
        jsr     transfer
        cmp     #IO_END + 1
        php
        jsr     close
        lda     drive
        jsr     dos_status              ; r1 the text
        bcs     @unwritten
        plp                             ; the write itself
        bcs     @failed

        jsr     scratch
        jsr     send
        lda     #0
        sta     command_len
        ldx     #text_rename
        jsr     add_text
        jsr     add_name
        ldx     #text_from
        jsr     add_text
        jsr     add_name
        ldx     #text_tmp
        jsr     add_text
        jmp     send
@unwritten:
        plp
        sec
@failed:
        rts

; ------------------------------------------------------------------------
; Keeps what READ and SAVE were given.
;
; @param A  the drive; r1 the name, r2 the buffer
; ------------------------------------------------------------------------
take:
        sta     drive
        sta     open_rq + RQ_DEVICE
        sta     data_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        lda     r1
        sta     name
        lda     r1 + 1
        sta     name + 1
        lda     r2
        sta     buffer
        sta     data_rq + RQ_DATA
        lda     r2 + 1
        sta     buffer + 1
        sta     data_rq + RQ_DATA + 1
        rts

buffer_to_r2:
        lda     buffer
        sta     r2
        lda     buffer + 1
        sta     r2 + 1
        rts

; ------------------------------------------------------------------------
; Starts the command that scratches the file: "S0:" and its name.
; ------------------------------------------------------------------------
scratch:
        lda     #0
        sta     command_len
        ldx     #text_scratch
        jsr     add_text
        jmp     add_name

; ------------------------------------------------------------------------
; Starts a name to open: the file's.
; ------------------------------------------------------------------------
start_command:
        lda     #0
        sta     command_len
        ; fall through

; ------------------------------------------------------------------------
; Adds the file's name to the command, cut to REC_NAME_MAX.
; ------------------------------------------------------------------------
add_name:
        lda     name
        sta     r1
        lda     name + 1
        sta     r1 + 1
        ldy     #0
        ldx     command_len
@char:
        lda     (r1),y
        beq     @end
        sta     command,x
        inx
        iny
        cpy     #REC_NAME_MAX
        bcc     @char
@end:
        stx     command_len
        rts

; ------------------------------------------------------------------------
; Adds one of the texts to the command.
;
; @param X  which: text_
; ------------------------------------------------------------------------
add_text:
        ldy     command_len
@char:
        lda     texts,x
        beq     @end
        sta     command,y
        inx
        iny
        bne     @char                   ; always
@end:
        sty     command_len
        rts

; ------------------------------------------------------------------------
; Opens the file named in command.
;
; @return C  set when it could not (it is closed again): r1 why
; ------------------------------------------------------------------------
open:
        lda     command_len
        sta     open_rq + RQ_LENGTH
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        lda     drive
        jsr     dos_status              ; also says when it does not answer
        bcs     close                   ; keeps C and r1
        rts

; ------------------------------------------------------------------------
; Reads into the buffer or writes from it.
;
; @param A  IO_READ or IO_WRITE
; @param Y  how many bytes
; @return A  the request's error
; ------------------------------------------------------------------------
transfer:
        sta     data_rq + RQ_COMMAND
        sty     data_rq + RQ_LENGTH     ; its high byte stays 0
        lda     #0
        sta     data_rq + RQ_ACTUAL
        lda     #<data_rq
        ldx     #>data_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Closes the file. Keeps C and r1.
; ------------------------------------------------------------------------
close:
        php
        lda     r1
        pha
        lda     r1 + 1
        pha
        lda     #<close_rq
        ldx     #>close_rq
        jsr     do_io
        pla
        sta     r1 + 1
        pla
        sta     r1
        plp
        rts

; ------------------------------------------------------------------------
; Sends the command to the drive.
;
; @return C  set when it was an error: r1 why
; ------------------------------------------------------------------------
send:
        lda     #<command
        sta     r1
        lda     #>command
        sta     r1 + 1
        lda     drive
        ldy     command_len
        jmp     dos_command
