; Unit test of the filer (apps/filer.s, assembled in whole), run under
; sim65. Its size column: draw_size puts a file's blocks into the draw buffer, up
; to the column before the row's last, and leaves the row alone when they
; would touch the name. Opening a SEQ file: which application its first
; bytes name, and what app_open and doc_name then get; app_open is not
; called when the file cannot be opened or read. do_io plays the drive.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/filer.s"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

ROW             = 24            ; the cells looked at

        .segment "BSS"

t_check:    .res 1
t_view:     .res LISTBOX_SIZE
t_file:     .res 8              ; "AB", 0, its type, its blocks
t_opened:   .res 1              ; times app_open was called
t_errors:   .res 1              ; and error_box
t_open:     .res 1              ; not 0 while the file is open
t_status:   .res 1              ; not 0: the drive reports an error
t_result:   .res 1              ; what a read gives when not 0

        .segment "RODATA"

; Each case: the blocks, the row's width, buf_at, the bits, the row then.
.macro CASE blocks, width, name_end, look, row
        .word   blocks
        .byte   width, name_end, look, row
        .assert .strlen(row) = ROW, error, "a row is as long as ROW"
.endmacro
t_cases:
        CASE    0, 23, 3, 0, ".....................0.."
        CASE    7, 23, 3, 0, ".....................7.."
        CASE    10, 23, 17, 0, "....................10.."
        CASE    664, 23, 17, 0, "...................664.."
        CASE    3160, 23, 17, 0, "..................3160.."
        CASE    3160, 23, 18, 0, "........................"
        CASE    12345, 23, 17, 0, "........................"
        CASE    65535, 23, 3, 0, ".................65535.."
        CASE    100, 23, 3, 128, "...................100.."
        CASE    256, 10, 3, 0, "......256..............."
        CASE    256, 10, 6, 0, "........................"
        CASE    1, 5, 1, 0, "........................" ; under 6 cells: none
        CASE    20000, 7, 0, 0, ".20000.................."
t_cases_end:
T_CASE          = 5 + ROW

; Each first line: the file's start, with its length, and who opens it.
.macro FIRST start, application
        .byte   .strlen(start) + 1, start, KEY_RETURN
        .byte   application, 0
.endmacro
t_firsts:
        FIRST   "64:CALC64 1", "CALC64"
        FIRST   "64:CALC64 12, and more than is read", "CALC64"
        FIRST   "64:A 1", "A"
        FIRST   "64:SIXTEENLETTERSAB 1", "SIXTEENLETTERSAB"
        FIRST   "64:SEVENTEENLETTERSA 1", "NOTEPAD"
        FIRST   "64:CALC64", "NOTEPAD"          ; no space
        FIRST   "64: 1", "NOTEPAD"              ; no name
        FIRST   "64S", "NOTEPAD"
        FIRST   "64", "NOTEPAD"
        FIRST   "CALC64 1", "NOTEPAD"
        FIRST   "DEAR ALL", "NOTEPAD"
        FIRST   "", "NOTEPAD"
        .byte   0, "NOTEPAD", 0                 ; an empty file
        .byte   9, "64:CALC64", "NOTEPAD", 0    ; it ends there
t_firsts_end:
t_doc:      .byte "LETTER FROM HOME", 0
t_command:  .byte "LETTER FROM HOME,S,R"
T_COMMAND   = * - t_command
T_DRIVE     = 9

        .segment "CODE"

_main:
        lda     #<t_view
        sta     self
        lda     #>t_view
        sta     self + 1
        lda     #<t_cases
        sta     r1
        lda     #>t_cases
        sta     r1 + 1
        ldx     #3
@name:
        lda     t_name,x
        sta     t_file,x
        dex
        bpl     @name
        lda     #0
        sta     t_check

@case:
        inc     t_check
        lda     #'.'
        ldx     #ROW - 1
@clear:
        sta     buf_code,x
        dex
        bpl     @clear
        ldy     #0
        lda     (r1),y
        sta     t_file + 4
        iny
        lda     (r1),y
        sta     t_file + 5
        iny
        lda     (r1),y
        sta     t_view + V_W
        iny
        lda     (r1),y
        sta     buf_at
        lda     #<t_file
        sta     r0
        lda     #>t_file
        sta     r0 + 1
        iny
        lda     (r1),y
        jsr     draw_size

        ldy     #4                      ; a code that is not '.' has the bits
        lda     (r1),y
        sta     r2
        ldx     #0
@cell:
        iny
        lda     (r1),y
        cmp     #'.'
        beq     @compare
        ora     r2
@compare:
        cmp     buf_code,x
        bne     @fail
        inx
        cpx     #ROW
        bcc     @cell

        lda     r1
        clc
        adc     #T_CASE
        sta     r1
        bcc     :+
        inc     r1 + 1
:       cmp     #<t_cases_end
        bne     @case
        lda     r1 + 1
        cmp     #>t_cases_end
        bne     @case
        jmp     t_documents
@fail:
        lda     t_check
        ldx     #0
        jmp     _exit

t_name:     .byte "AB", 0, 'U'

.macro POKE_JMP entry, to
        lda     #$4C
        sta     entry
        lda     #<to
        sta     entry + 1
        lda     #>to
        sta     entry + 2
.endmacro

; ------------------------------------------------------------------------
; Opens a document of each of t_firsts (r1 the one, kept in vector).
; ------------------------------------------------------------------------
t_documents:
        POKE_JMP do_io, t_do_io
        POKE_JMP dos_status, t_dos_status
        POKE_JMP app_open, t_app_open
        POKE_JMP error_box, t_error
        POKE_JMP pointer_set, t_rts
        lda     #<t_doc
        sta     file
        lda     #>t_doc
        sta     file + 1
        lda     #T_DRIVE
        sta     drive
        lda     #DIR_SEQ
        sta     type
        lda     #<t_firsts
        sta     vector
        lda     #>t_firsts
        sta     vector + 1
        lda     #0
        sta     t_errors
        sta     t_open
        sta     t_status
        sta     t_result
@first:
        inc     t_check
        lda     #0
        sta     t_opened
        jsr     open_document
        lda     t_opened
        cmp     #1
        bne     t_failed
        ldy     #0                      ; past the start and the name
        lda     (vector),y
        tay
@end:
        iny
        lda     (vector),y
        bne     @end
        tya
        sec
        adc     vector
        sta     vector
        bcc     :+
        inc     vector + 1
:       cmp     #<t_firsts_end
        bne     @first
        lda     vector + 1
        cmp     #>t_firsts_end
        bne     @first
        lda     t_errors
        bne     t_failed

        ; The drive reports an error at the opening: shown, nothing opened.
        inc     t_check
        lda     #0
        sta     t_opened
        inc     t_status
        jsr     open_document
        lda     t_opened
        bne     t_failed
        lda     t_errors
        cmp     #1
        bne     t_failed

        ; And at the reading.
        inc     t_check
        lda     #<t_firsts
        sta     vector
        lda     #>t_firsts
        sta     vector + 1
        dec     t_status
        lda     #IO_END + 1
        sta     t_result
        lda     #0
        sta     t_open
        jsr     open_document
        lda     t_opened
        bne     t_failed
        lda     t_errors
        cmp     #2
        bne     t_failed
        lda     t_open
        bne     t_failed
        tax
        jmp     _exit
t_failed:
        lda     t_check
        ldx     #0
        jmp     _exit

t_error:
        inc     t_errors
t_rts:
        rts

; A status is an error when asked for, or once a read failed.
t_dos_status:
        lda     t_status
        cmp     #1
        rts

; app_open: the application vector has, the drive, the file's name, and the
; file closed again.
t_app_open:
        sta     r0
        stx     r0 + 1
        cpy     #T_DRIVE
        bne     t_failed
        ldy     t_open
        bne     t_failed
        lda     (vector),y              ; Y 0
        sec
        adc     vector
        sta     r1
        lda     vector + 1
        adc     #0
        sta     r1 + 1
@char:
        lda     (r0),y
        cmp     (r1),y
        bne     t_failed
        iny
        tax
        bne     @char
        ldx     #$FF
@name:
        inx
        lda     doc_name,x
        cmp     t_doc,x
        bne     t_failed
        tay
        bne     @name
        inc     t_opened
        rts

; The drive: the file open is vector's start.
t_do_io:
        sta     r0
        stx     r0 + 1
        ldy     #RQ_DEVICE
        lda     (r0),y
        cmp     #T_DRIVE
        bne     t_wrong
        ldy     #RQ_COMMAND
        lda     (r0),y
        cmp     #IO_CLOSE
        beq     @close
        cmp     #IO_OPEN
        bne     @read
        ldx     #T_COMMAND - 1
@name:
        lda     command,x
        cmp     t_command,x
        bne     t_wrong
        dex
        bpl     @name
        lda     command_len
        cmp     #T_COMMAND
        bne     t_wrong
        inc     t_open
        lda     #IO_OK
        rts
@close:
        dec     t_open
        lda     #IO_OK
        rts
@read:
        lda     t_open
        beq     t_wrong
        lda     t_result
        beq     @bytes
        inc     t_status                ; the status tells of it
        rts
@bytes:
        lda     #' '                    ; what was there must not count
        ldx     #COMMAND_MAX - 1
@old:
        sta     command,x
        dex
        bpl     @old
        ldy     #0
        lda     (vector),y
        cmp     look_rq + RQ_LENGTH
        bcc     @all
        lda     look_rq + RQ_LENGTH
@all:
        sta     look_rq + RQ_ACTUAL
        tay
        beq     @end
@byte:
        lda     (vector),y
        sta     command - 1,y
        dey
        bne     @byte
@end:
        lda     #IO_END
        rts
t_wrong:
        jmp     t_failed
