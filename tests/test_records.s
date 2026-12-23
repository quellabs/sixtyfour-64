; Unit test of the records library, RECORDS (libraries/records.s,
; assembled in whole), run under sim65. The drive is a stand-in for do_io,
; dos_status and dos_command with room for two files, SETTINGS and
; SETTINGS.TMP, which can be told to fail from its nth step on, as when
; the C64 is switched off during a save.
;
; Checks finding, putting (new, in place of one, longer and shorter, with
; no room), dropping, reading (good, missing, of another kind, cut short,
; a record past the end, none but the .TMP) and saving: read back the
; same, and after each step it can be cut off at a good file is left.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../tests/memtable memory kext zp

        .include "../libraries/records.s"

        .export _main
        .import _exit
        .import mem_table

        .segment "RODATA"

t_name:     .byte "SETTINGS", 0
t_good:     .byte "64S", 1, 4, "AB", 0, "C", 2, 1, 25, 9, 0, 1, 1, "Z", 0
T_GOOD      = * - t_good
t_other:    .byte "64X", 0                      ; another kind
T_OTHER     = * - t_other
t_past:     .byte "64S", 1, 40, "AB", 0         ; its data past the end
T_PAST      = * - t_past
t_text:     .byte "FAILED", 0
t_long:     .repeat 250, i
            .byte i + 1
            .endrepeat

        .segment "ZEROPAGE"

t_p:        .res 2

        .segment "BSS"

t_check:    .res 1
t_buffer:   .res REC_BUFFER
t_files:    .res 512            ; what SETTINGS and SETTINGS.TMP hold
t_there:    .res 2              ; 1 when there is such a file
t_size:     .res 2
t_open:     .res 1              ; the file open: 0 or 1
t_bad:      .res 1              ; 1 when the last thing failed
t_steps:    .res 1              ; steps until all fail; $FF: never
t_rounds:   .res 1
t_at:       .res 1

        .segment "CODE"

; Fails unless A is the value.
.macro EXPECT value
        inc     t_check
        cmp     #value
        beq     :+
        jmp     t_fail
:
.endmacro
.macro EXPECT_CC
        lda     #0
        rol     a
        EXPECT  0
.endmacro
.macro EXPECT_CS
        lda     #0
        rol     a
        EXPECT  1
.endmacro

; Puts bytes on the drive as a file (0 SETTINGS, 1 SETTINGS.TMP).
.macro FILE n, from, size
        ldx     #0
:       lda     from,x
        sta     t_files + 256 * n,x
        inx
        cpx     #size
        bne     :-
        stx     t_size + n
        lda     #1
        sta     t_there + n
.endmacro

_main:
        jsr     mem_table
        lda     #<t_do_io
        sta     do_io + 1
        lda     #>t_do_io
        sta     do_io + 2
        lda     #<t_status
        sta     dos_status + 1
        lda     #>t_status
        sta     dos_status + 2
        lda     #<t_command
        sta     dos_command + 1
        lda     #>t_command
        sta     dos_command + 2
        lda     #0
        sta     t_check
        jsr     t_empty

        ; 1-3: nothing there: an empty file of the kind.
        jsr     t_read
        EXPECT_CS
        lda     t_buffer + REC_KIND
        EXPECT  'S'
        lda     t_buffer + REC_FIRST
        EXPECT  0

        ; 4-14: a good one: its records by tag, the second with tag 1 too,
        ; one with no data, none with tag 7.
        FILE    0, t_good, T_GOOD
        jsr     t_read
        EXPECT_CC
        lda     #1
        ldy     #REC_FIRST
        jsr     entries + 3 * REC_FIND
        php
        EXPECT  4
        plp
        EXPECT_CC
        tya
        EXPECT  3
        txa
        EXPECT  9
        txa
        tay
        lda     #1
        jsr     entries + 3 * REC_FIND
        EXPECT  1
        lda     t_buffer + REC_DATA,y
        EXPECT  'Z'
        lda     #9
        ldy     #REC_FIRST
        jsr     entries + 3 * REC_FIND
        EXPECT  0
        lda     #7
        ldy     #REC_FIRST
        jsr     entries + 3 * REC_FIND
        EXPECT_CS
        tya
        EXPECT  0
        lda     t_buffer
        EXPECT  '6'

        ; 15-20: record 2 replaced by a longer one: at the end, the rest
        ; closed up.
        lda     #2
        ldy     #REC_FIRST
        jsr     entries + 3 * REC_FIND
        lda     #2
        ldx     #3
        jsr     t_put
        EXPECT_CC
        lda     t_buffer + 9            ; where it was: record 9
        EXPECT  9
        lda     #2
        ldy     #REC_FIRST
        jsr     entries + 3 * REC_FIND
        EXPECT  3
        tya
        EXPECT  14
        lda     t_buffer + 14 + REC_DATA + 2
        EXPECT  3
        lda     t_buffer + 19
        EXPECT  0

        ; 21-24: no room: 254 bytes hold 19 + 2 + 232 and the end's 0;
        ; one more is refused, and nothing changed.
        lda     #5
        ldx     #233
        ldy     #0
        jsr     t_put
        EXPECT_CS
        lda     t_buffer + 19
        EXPECT  0
        lda     #5
        ldx     #232
        ldy     #0
        jsr     t_put
        EXPECT_CC
        lda     t_buffer + 253
        EXPECT  0

        ; 25-28: saved and read back at its full size.
        jsr     t_save
        EXPECT_CC
        lda     t_size
        EXPECT  254
        lda     t_there + 1             ; no .TMP left
        EXPECT  0
        jsr     t_read
        EXPECT_CC

        ; 29-30: the long one dropped.
        lda     #5
        ldy     #REC_FIRST
        jsr     entries + 3 * REC_FIND
        jsr     entries + 3 * REC_DROP
        lda     t_buffer + 19
        EXPECT  0
        lda     t_buffer + 14
        EXPECT  2

        ; 31-34: another kind, a record past the end, a file cut short, all
        ; refused; then with a good .TMP that one is read.
        FILE    0, t_other, T_OTHER
        jsr     t_read
        EXPECT_CS
        FILE    0, t_past, T_PAST
        jsr     t_read
        EXPECT_CS
        FILE    0, t_good, T_GOOD - 1
        jsr     t_read
        EXPECT_CS
        FILE    1, t_good, T_GOOD
        jsr     t_read
        EXPECT_CC

        ; 35-: a save cut off at each of its steps: SETTINGS as it was or
        ; the new one, read whichever file it is in; the last not cut.
        lda     #0
        sta     t_rounds
@round:
        jsr     t_empty
        FILE    0, t_good, T_GOOD
        jsr     t_read
        lda     #8
        ldx     #5
        ldy     #0
        jsr     t_put
        lda     t_rounds
        sta     t_steps
        jsr     t_save
        lda     t_steps                 ; steps left: all were done
        pha
        lda     #$FF
        sta     t_steps
        jsr     t_read
        EXPECT_CC
        lda     #9                      ; in the old and the new alike
        ldy     #REC_FIRST
        jsr     entries + 3 * REC_FIND
        EXPECT_CC
        inc     t_rounds
        pla
        beq     @round
        lda     #8                      ; not cut off: the new one
        ldy     #REC_FIRST
        jsr     entries + 3 * REC_FIND
        EXPECT  5
        lda     t_rounds                ; it was cut off at some steps
        cmp     #7
        bcs     @done
        jmp     t_fail
@done:
        lda     #0
        tax
        jmp     _exit

t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; The drive with no files, and nothing failing.
t_empty:
        lda     #0
        sta     t_there
        sta     t_there + 1
        sta     t_bad
        lda     #$FF
        sta     t_steps
        rts

t_point:
        lda     #<t_name
        sta     r1
        lda     #>t_name
        sta     r1 + 1
        lda     #<t_buffer
        sta     r2
        lda     #>t_buffer
        sta     r2 + 1
        lda     #8
        rts
t_read:
        jsr     t_point
        ldx     #'S'
        jsr     entries + 3 * REC_READ
        php
        jsr     t_point
        plp
        rts
t_save:
        jsr     t_point
        jsr     entries + 3 * REC_SAVE
        php
        jsr     t_point
        plp
        rts
t_put:
        pha
        lda     #<t_long
        sta     r1
        lda     #>t_long
        sta     r1 + 1
        pla
        jmp     entries + 3 * REC_PUT

; One step of the drive's: C set, and t_bad 1, once no more are left.
t_step:
        lda     t_steps
        beq     @fail
        cmp     #$FF
        beq     @fine
        dec     t_steps
@fine:
        lda     #0
        sta     t_bad
        clc
        rts
@fail:
        lda     #1
        sta     t_bad
        sec
        rts

; Which file command names from X on: Y 1 for the .TMP, else 0; X past
; the name.
t_which:
        ldy     #0
@char:
        cpx     command_len
        bcs     @done
        lda     command,x
        cmp     #','
        beq     @done
        cmp     #'='
        beq     @done
        cmp     #'.'
        bne     @on
        iny
@on:
        inx
        bne     @char
@done:
        rts

t_status:
        lda     #<t_text
        sta     r1
        lda     #>t_text
        sta     r1 + 1
        lda     t_bad
        cmp     #1
        rts

t_command:
        jsr     t_step
        bcs     t_status
        ldx     #3
        jsr     t_which
        lda     command
        cmp     #'S'
        bne     @rename
        lda     #0
        sta     t_there,y
        beq     t_status
@rename:                                ; only SETTINGS=SETTINGS.TMP
        lda     t_there
        ora     t_there + 1
        beq     @refused
        lda     t_there
        bne     @refused
        ldx     #0
@byte:
        lda     t_files + 256,x
        sta     t_files,x
        inx
        bne     @byte
        lda     t_size + 1
        sta     t_size
        stx     t_there + 1
        inx
        stx     t_there
        bne     t_status
@refused:
        inc     t_bad
        bne     t_status

t_do_io:
        sta     t_p
        stx     t_p + 1
        ldy     #RQ_COMMAND
        lda     (t_p),y
        cmp     #IO_CLOSE
        beq     @ok
        pha
        jsr     t_step
        pla
        bcs     @no
        cmp     #IO_OPEN
        beq     @open
        cmp     #IO_READ
        beq     @read

        ; Writing: half of it first, in case it is cut off.
        ldy     t_open
        lda     data_rq + RQ_LENGTH
        lsr     a
        jsr     @write
        jsr     t_step
        bcs     @no
        lda     data_rq + RQ_LENGTH
        jsr     @write
@ok:
        lda     #IO_OK
        rts
@no:
        lda     #IO_TIMEOUT
        rts

@open:
        ldx     #0
        jsr     t_which
        sty     t_open
        lda     command + 3,x           ; "R" or "W"
        cmp     #'W'
        beq     @new
        lda     t_there,y
        bne     @ok
        inc     t_bad
        bne     @ok
@new:
        lda     #1
        sta     t_there,y
        lda     #0
        sta     t_size,y
        beq     @ok

@read:
        jsr     @pointers
        ldy     t_open
        lda     t_size,y
        sta     data_rq + RQ_ACTUAL
        sta     t_at
        ldy     #0
@in:
        cpy     t_at
        beq     @end
        lda     (r3),y
        sta     (r2),y
        iny
        bne     @in
@end:
        lda     #IO_END
        rts

@write:                                 ; the first A bytes
        sta     t_at
        jsr     @pointers
        ldx     t_open
        lda     t_at
        sta     t_size,x
        ldy     #0
@out:
        cpy     t_at
        beq     @written
        lda     (r2),y
        sta     (r3),y
        iny
        bne     @out
@written:
        rts

@pointers:                              ; r2 the buffer, r3 the file
        lda     data_rq + RQ_DATA
        sta     r2
        lda     data_rq + RQ_DATA + 1
        sta     r2 + 1
        lda     #<t_files
        sta     r3
        lda     #>t_files
        clc
        adc     t_open
        sta     r3 + 1
        rts
