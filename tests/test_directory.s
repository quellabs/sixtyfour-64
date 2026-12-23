; Unit test of the directory library, DIRECTORY (libraries/directory.s,
; assembled in whole), run under sim65. The drive is a stand-in for
; do_io giving a listing as LOAD "$" would, 7 bytes a read, so that lines
; and names come across pieces; the names gather in a handle of the real
; allocator (memtable), on a heap of the test's own.
;
; Checks the names, types and sizes kept, the filter, the system's own files
; left out, a splat file, a name too long cut at 16 characters, the
; block just as large as the names and their table, nothing left behind
; once it is given back, 130 files cut at 128 (the handle grown many
; times), and a drive that does not answer listing nothing.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../tests/memtable memory kext zp

        .include "../libraries/directory.s"

        .export _main
        .import _exit
        .import mem_table, mem_init

T_ROOM          = 8192          ; the heap
T_OWNER         = 20
T_CHUNK         = 7             ; the bytes a read gives at most

; A file's line in a listing: its link (not 0), its pages, its text.
.macro FILE_LINE text, size
        .byte   1, 1
        .ifblank size
        .word   1
        .else
        .word   size
        .endif
        .byte   text, 0
.endmacro

        .segment "RODATA"

; A listing as a 1541 gives it: the load address, the disk's name line,
; the files, BLOCKS FREE, and the link of 0.
small:
        .byte   $01, $08
        .byte   1, 1, 0, 0, $12, $22, "TEST DISK       ", $22, " 64 2A", 0
        FILE_LINE {"  ", $22, "BIG", $22, "              SEQ  "}, 664
        FILE_LINE {"  ", $22, "CALC64", $22, "           USR  "}, 0
        FILE_LINE {"  ", $22, "SETTINGS", $22, "         SEQ  "}
        FILE_LINE {"  ", $22, "SETTINGS.TMP", $22, "     SEQ  "}
        FILE_LINE {"  ", $22, "OPEN", $22, "             *SEQ "}
        FILE_LINE {"  ", $22, "ABCDEFGHIJKLMNOPQRS", $22, " PRG  "}, $1234
        .byte   1, 1, $10, $02, "BLOCKS FREE.", 0
        .byte   0, 0
small_end:

; 130 files, F0 to F129, all SEQ.
many:
        .byte   $01, $08
        .byte   1, 1, 0, 0, $12, $22, "MANY", $22, " 64 2A", 0
        .repeat 130, n
        FILE_LINE {"  ", $22, .sprintf("F%d", n), $22, " SEQ"}
        .endrepeat
        .byte   0, 0
many_end:

big_text:   .byte "BIG", 0
calc_text:  .byte "CALC64", 0
open_text:  .byte "OPEN", 0
long_text:  .byte "ABCDEFGHIJKLMNOP", 0
f127_text:  .byte "F127", 0         ; the last kept

        .segment "ZEROPAGE"

t_want:     .res 2              ; t_name_is's text

        .segment "BSS"

t_check:    .res 1
t_feed:     .res 2              ; the listing's next byte
t_left:     .res 2              ; its bytes still to give
t_answers:  .res 1              ; not 0: the drive answers
t_block:    .res 2
t_table:    .res 2
t_count:    .res 1
t_room:     .res T_ROOM

        .segment "CODE"

; Fails unless A is the value.
.macro EXPECT value
        inc     t_check
        cmp     #value
        beq     :+
        jmp     t_fail
:
.endmacro

; Reads the listing (from, to) with the filter.
.macro READ_LIST from, to, which
        lda     #<from
        sta     t_feed
        lda     #>from
        sta     t_feed + 1
        lda     #<(to - from)
        sta     t_left
        lda     #>(to - from)
        sta     t_left + 1
        ldy     #which
        jsr     t_read
.endmacro

; Fails unless name n of the table is the text.
.macro NAME_IS n, text
        lda     #<text
        sta     t_want
        lda     #>text
        sta     t_want + 1
        lda     #n
        jsr     t_name_is
.endmacro

; Fails unless name n's blocks are the size.
.macro SIZE_IS n, size
        lda     #n
        jsr     t_type_of               ; r0 the name, Y its type's place
        iny
        lda     (r0),y
        EXPECT  <(size)
        iny
        lda     (r0),y
        EXPECT  >(size)
.endmacro

; Fails unless name n's type is the letter.
.macro TYPE_IS n, letter
        lda     #n
        jsr     t_type_of
        EXPECT  letter
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
; ------------------------------------------------------------------------
_main:
        jsr     mem_table
        lda     #<t_do_io               ; do_io the stand-in
        sta     do_io + 1
        lda     #>t_do_io
        sta     do_io + 2
        lda     #<t_room
        sta     r0
        lda     #>t_room
        sta     r0 + 1
        lda     #<(t_room + T_ROOM)
        sta     r1
        lda     #>(t_room + T_ROOM)
        sta     r1 + 1
        jsr     mem_init
        lda     #0
        sta     t_check
        lda     #1
        sta     t_answers

        ; 1-17: all: BIG, CALC64, OPEN (a splat file), the long name cut;
        ; not SETTINGS nor SETTINGS.TMP; each with its type and blocks.
        READ_LIST small, small_end, DIR_ALL
        bcc     :+
        jmp     t_fail
:       lda     t_count
        EXPECT  4
        NAME_IS 0, big_text
        NAME_IS 1, calc_text
        NAME_IS 2, open_text
        NAME_IS 3, long_text
        TYPE_IS 0, 'S'
        TYPE_IS 1, 'U'
        TYPE_IS 2, 'S'
        TYPE_IS 3, 'P'
        SIZE_IS 0, 664
        SIZE_IS 1, 0
        SIZE_IS 2, 1
        SIZE_IS 3, $1234

        ; 18: the table right after the names, each with its 0, type and
        ; blocks: 7 + 10 + 8 + 20 bytes.
        lda     t_table
        sec
        sbc     t_block
        EXPECT  7 + 10 + 8 + 20
        jsr     t_give_back

        ; 19-21: SEQ only: BIG and OPEN.
        READ_LIST small, small_end, DIR_SEQ
        lda     t_count
        EXPECT  2
        NAME_IS 0, big_text
        NAME_IS 1, open_text
        jsr     t_give_back

        ; 22: nothing left behind: the whole heap but its master pointers'
        ; groups free again (a block of nearly all of it fits).
        lda     #<(T_ROOM - 512)
        ldx     #>(T_ROOM - 512)
        ldy     #T_OWNER
        jsr     mem_new_block
        sta     t_block
        stx     t_block + 1
        lda     #0
        rol     a                       ; C: 1 when no room
        EXPECT  0
        jsr     t_give_back

        ; 23-24: 130 files: 128 kept, the last F127.
        READ_LIST many, many_end, DIR_ALL
        lda     t_count
        EXPECT  128
        NAME_IS 127, f127_text
        jsr     t_give_back

        ; 25-26: a drive that does not answer: a block, no names.
        lda     #0
        sta     t_answers
        READ_LIST small, small_end, DIR_ALL
        lda     #0
        rol     a
        EXPECT  0
        lda     t_count
        EXPECT  0
        jsr     t_give_back

        lda     #0
        tax
        jmp     _exit

t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; DIR_READ on drive 8 with the filter Y; keeps what it gives.
;
; @return C  as DIR_READ
; ------------------------------------------------------------------------
t_read:
        lda     #8
        ldx     #T_OWNER
        jsr     entries                 ; DIR_READ
        php
        sta     t_block
        stx     t_block + 1
        sty     t_count
        lda     r1
        sta     t_table
        lda     r1 + 1
        sta     t_table + 1
        plp
        rts

; Gives the block read back.
t_give_back:
        lda     t_block
        ldx     t_block + 1
        jmp     mem_dispose_block

; ------------------------------------------------------------------------
; Points r0 at name A of the table.
; ------------------------------------------------------------------------
t_name_at:
        asl     a
        tay
        lda     t_table
        sta     r0
        lda     t_table + 1
        sta     r0 + 1
        lda     (r0),y
        tax
        iny
        lda     (r0),y
        sta     r0 + 1
        stx     r0
        rts

; Fails unless name A is t_want.
t_name_is:
        jsr     t_name_at
        inc     t_check
        ldy     #$FF
@char:
        iny
        lda     (r0),y
        cmp     (t_want),y
        beq     @same
        jmp     t_fail
@same:
        cmp     #0
        bne     @char
        rts

; A: the type of name A (the byte after its 0).
t_type_of:
        jsr     t_name_at
        ldy     #$FF
@end:
        iny
        lda     (r0),y
        bne     @end
        iny
        lda     (r0),y
        rts

; ------------------------------------------------------------------------
; The drive: do_io's stand-in. IO_OPEN answers when t_answers is not 0;
; IO_READ gives the listing up to T_CHUNK bytes (and RQ_LENGTH) at a
; time, IO_END with the last; IO_CLOSE does nothing.
;
; @param A  the request, low byte (X high byte)
; @return A  its RQ_ERROR
; ------------------------------------------------------------------------
t_do_io:
        sta     r2
        stx     r2 + 1
        ldy     #RQ_COMMAND
        lda     (r2),y
        cmp     #IO_READ
        beq     @read
        cmp     #IO_OPEN
        bne     @ok
        lda     t_answers
        bne     @ok
        lda     #IO_NO_DEVICE
        rts
@ok:
        lda     #IO_OK
        rts

@read:
        ldy     #RQ_LENGTH              ; how many: the least of RQ_LENGTH,
        lda     (r2),y                  ; T_CHUNK and what is left
        cmp     #T_CHUNK
        bcc     :+
        lda     #T_CHUNK
:       ldx     t_left + 1
        bne     :+
        cmp     t_left
        bcc     :+
        lda     t_left
:       sta     t_n
        ldy     #RQ_ACTUAL
        sta     (r2),y
        iny
        lda     #0
        sta     (r2),y
        ldy     #RQ_DATA
        lda     (r2),y
        sta     r3
        iny
        lda     (r2),y
        sta     r3 + 1
        lda     t_feed
        sta     r1
        lda     t_feed + 1
        sta     r1 + 1
        ldy     #0
@copy:
        cpy     t_n
        beq     @copied
        lda     (r1),y
        sta     (r3),y
        iny
        bne     @copy
@copied:
        tya
        clc
        adc     t_feed
        sta     t_feed
        bcc     :+
        inc     t_feed + 1
:       lda     t_left
        sec
        sbc     t_n
        sta     t_left
        bcs     :+
        dec     t_left + 1
:       ora     t_left + 1
        bne     @ok
        lda     #IO_END
        rts

        .segment "BSS"
t_n:        .res 1
        .segment "CODE"
