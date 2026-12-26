; Unit test of CALC64 opening a document from FILER (apps/calc64.s,
; assembled in whole), run under sim65 on the real allocator: at its start
; (init) and told by CM_APP_OPEN, the sheet changed, for each answer; a
; file that is not a sheet, and one that is not there; another's owner.
;
; The desktop's jump table is a stand-in, every entry doing nothing but
; error_box (counted), message_box (answers t_answer), select (counted)
; and lib_find (DECIMAL's entries for both libraries; no file dialog is
; opened here). do_io plays a drive whose file is t_sheet, or t_text when
; t_other is set.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../libraries/decimal ../tests/memtable memory kext zp

        .include "../apps/calc64.s"

        .export _main
        .import _exit
        .import entries
        .import mem_table, mem_init

HEAP            = 4096
T_OWNER         = 20

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "ZEROPAGE"

t_from:     .res 2
t_to:       .res 2

        .segment "RODATA"

t_sheet:    .byte "64:CALC64 1", KEY_RETURN
            .byte "A1 5", KEY_RETURN
            .byte "B1 =A1+2", KEY_RETURN
T_SHEET     = * - t_sheet
t_text:     .byte "CALC64 1", KEY_RETURN
            .byte "A1 5", KEY_RETURN
T_TEXT      = * - t_text
t_long:     .byte "SIXTEENLETTERSAB", 0
t_short:    .byte "COSTS", 0, "..........."
t_not_found: .byte "62,FILE NOT FOUND,00,00", 0

        .segment "BSS"

t_check:    .res 1
t_errors:   .res 1              ; the boxes shown
t_asked:    .res 1              ; times message_box asked
t_answer:   .res 1              ; and what it answers
t_front:    .res 1              ; times the window came forward
t_saves:    .res 1              ; times the file was opened to write
t_other:    .res 1              ; not 0: the file is no sheet
t_failing:  .res 1              ; not 0: the drive's status is an error
t_heap:     .res HEAP

        .segment "CODE"

; Fails unless the byte at address holds value.
.macro EXPECT address, value
        inc     t_check
        lda     address
        cmp     #value
        beq     :+
        jmp     t_fail
:
.endmacro

.macro POKE_JMP entry, to
        lda     #$4C
        sta     entry
        lda     #<to
        sta     entry + 1
        lda     #>to
        sta     entry + 2
.endmacro

; A document's name in doc_name.
.macro DOCUMENT string
        lda     #<string
        ldx     #>string
        jsr     t_document
.endmacro

; CM_APP_OPEN for an owner, with a drive.
.macro TELL whom, drive
        lda     #whom
        ldy     #drive
        jsr     t_tell
.endmacro

; The sheet read is t_sheet: two cells, both in the first band, and B1 7.
.macro SHEET_READ
        inc     t_check
        jsr     t_read
        beq     :+
        jmp     t_fail
:
.endmacro

_main:
        jsr     mem_table
        lda     #<t_heap
        sta     r0
        lda     #>t_heap
        sta     r0 + 1
        lda     #<(t_heap + HEAP)
        sta     r1
        lda     #>(t_heap + HEAP)
        sta     r1 + 1
        jsr     mem_init
        ldx     #0
        lda     #$60                    ; rts everywhere
@room:
        sta     MAIN_ROOM,x
        inx
        bne     @room
        POKE_JMP error_box, t_box
        POKE_JMP dos_status, t_status
        POKE_JMP do_io, t_do_io
        POKE_JMP message_box, t_message
        POKE_JMP clear_event, t_clear
        POKE_JMP select, t_select
        POKE_JMP lib_find, t_lib_find
        lda     #0
        ldx     #t_failing - t_check
@zero:
        sta     t_check,x
        dex
        bpl     @zero

        ; Started without a document: nothing read, no name.
        DOCUMENT t_long
        lda     #T_OWNER
        ldx     #0
        jsr     init
        EXPECT  name, 0
        EXPECT  len_lo, 0

        ; Started with one.
        lda     #T_OWNER
        ldx     #9
        jsr     init
        EXPECT  owner, T_OWNER
        EXPECT  name, 'S'
        EXPECT  name + 15, 'B'
        EXPECT  name + 16, 0
        EXPECT  title + 1, 'S'
        EXPECT  open_rq + RQ_DEVICE, 9
        EXPECT  read_rq + RQ_DEVICE, 9
        EXPECT  t_errors, 0
        EXPECT  changed, 0
        SHEET_READ

        ; Told of one, for another application: nothing.
        DOCUMENT t_short
        TELL    T_OWNER + 1, 16
        EXPECT  name, 'S'
        EXPECT  t_front, 0
        EXPECT  event + EVENT_TYPE, EV_BROADCAST

        ; For it: forward, not asked as nothing changed, and read.
        TELL    T_OWNER, 16
        EXPECT  name, 'C'
        EXPECT  name + 5, 0
        EXPECT  open_rq + RQ_DEVICE, 16
        EXPECT  t_front, 1
        EXPECT  t_asked, 0
        EXPECT  event + EVENT_TYPE, EV_NOTHING
        SHEET_READ

        ; The sheet changed: at Cancel it stays, name and drive too.
        DOCUMENT t_long
        inc     changed
        lda     #CM_CANCEL
        sta     t_answer
        TELL    T_OWNER, 8
        EXPECT  t_asked, 1
        EXPECT  name, 'C'
        EXPECT  open_rq + RQ_DEVICE, 16
        EXPECT  changed, 1
        EXPECT  t_saves, 0

        ; At Yes it is saved first, then the document read.
        lda     #CM_YES
        sta     t_answer
        TELL    T_OWNER, 8
        EXPECT  t_saves, 1
        EXPECT  name, 'S'
        EXPECT  open_rq + RQ_DEVICE, 8
        EXPECT  changed, 0
        SHEET_READ

        ; At No it is not saved.
        DOCUMENT t_short
        inc     changed
        lda     #CM_NO
        sta     t_answer
        TELL    T_OWNER, 8
        EXPECT  t_saves, 1
        EXPECT  name, 'C'
        EXPECT  changed, 0
        EXPECT  t_errors, 0

        ; One that is not there: a box, the sheet stays without a name.
        inc     t_failing
        TELL    T_OWNER, 8
        EXPECT  t_errors, 1
        EXPECT  name, 0
        SHEET_READ

        ; One without the mark is no sheet: a box, no name, no cells.
        dec     t_failing
        inc     t_other
        TELL    T_OWNER, 8
        EXPECT  t_errors, 2
        EXPECT  name, 0
        EXPECT  len_lo, 0

        lda     #0
        tax
        jmp     _exit
t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; @return Z  set when the sheet is t_sheet
t_read:
        lda     #0
        jsr     enter_band
        jsr     at_first
        ldy     #REC_COL                ; A1 first, a number
        lda     #0
        jsr     t_same
        bne     @done
        ldy     #REC_KIND
        lda     #KIND_NUMBER
        jsr     t_same
        bne     @done
        jsr     next_at                 ; then B1, a formula come out well
        ldy     #REC_COL
        lda     #1
        jsr     t_same
        bne     @done
        ldy     #REC_KIND
        lda     #KIND_FORMULA
        jsr     t_same
        bne     @done
        ldy     #F_STATUS
        lda     #0
        jsr     t_same
        bne     @done
        jsr     next_at
        jsr     at_end
@done:
        php
        jsr     leave_band
        plp
        rts

; @return Z  set when byte Y of the record at is A
t_same:
        ldx     at
        stx     t_from
        ldx     at + 1
        stx     t_from + 1
        cmp     (t_from),y
        rts

t_document:
        sta     t_from
        stx     t_from + 1
        ldy     #16
@char:
        lda     (t_from),y
        sta     doc_name,y
        dey
        bpl     @char
        rts

t_tell:
        sta     event + EVENT_INFO
        sty     event + EVENT_INFO + 1
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_APP_OPEN
        sta     event + EVENT_COMMAND
        jmp     calc_handle_event

t_box:
        inc     t_errors
        sec
        rts

t_message:
        inc     t_asked
        lda     t_answer
        rts

t_clear:
        lda     #EV_NOTHING
        sta     event + EVENT_TYPE
        rts

t_select:
        inc     t_front
        rts

t_lib_find:
        lda     #<entries
        ldx     #>entries
        clc
        rts

t_status:
        lda     #<t_not_found
        sta     r1
        lda     #>t_not_found
        sta     r1 + 1
        lda     t_failing
        cmp     #1
        rts

; The drive: the whole file at once into the data read; what is written is
; not looked at.
t_do_io:
        sta     r0
        stx     r0 + 1
        ldy     #RQ_COMMAND
        lda     (r0),y
        cmp     #IO_READ
        beq     @read
        cmp     #IO_OPEN
        bne     @ok
        ldx     open_rq + RQ_LENGTH
        lda     command - 1,x
        cmp     #'W'
        bne     @ok
        inc     t_saves
@ok:
        lda     #IO_OK
        rts
@read:
        ldx     #T_SHEET
        ldy     t_other
        beq     @length
        ldx     #T_TEXT
@length:
        stx     read_rq + RQ_ACTUAL
        ldx     #0
        stx     read_rq + RQ_ACTUAL + 1
@byte:
        lda     t_sheet,x
        ldy     t_other
        beq     @put
        lda     t_text,x
@put:
        sta     io_buf,x
        inx
        cpx     read_rq + RQ_ACTUAL
        bne     @byte
        lda     #IO_END
        rts
