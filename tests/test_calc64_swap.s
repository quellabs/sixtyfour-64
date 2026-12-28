; Unit test of CALC64's bands going out to expansion memory and back
; (apps/calc64.s, assembled in whole), under sim65: the real allocator
; on a heap of HEAP bytes, the REU KEXT (ext/reu.s, as reu_named) on a
; stand-in for the REU as test_swap's, plain memory at FAKE.
;
; A sheet several times the heap, as BIG (the sheet tried in VICE) in
; small, is read from a file (read_sheet, the file a part at a time
; from a stand-in for read_file): ROWS_IN rows, each A to Y its row's number
; and Z their SUM; under them a SUM and a COUNT of all of them. Worked
; out by recalc, they must be right (every cell kept, through its band
; going out and coming back), some band must be out, and no band left
; entered or locked. Editing a cell whose band is out, and putting it
; back, keeps it; so does putting it back with nothing typed, even with
; the line empty; with its text deleted it is cleared. A cell changed
; changes its row's SUM and the SUM of all. A longer text without memory
; for it is refused: the cell and the text typed stay, and it goes in once
; there is memory.
;
; Built with STOP defined (1 after reading, with which the formulas are
; worked out; 2 after working them out once more; 3 after a change), it
; ends there: sim65 -c then gives the cycles so far.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../libraries/decimal ../tests/memtable ../tests/reu_named memory kext zp

        .include "../apps/calc64.s"
        .include "calc64_bands.inc"
        .include "xmem.inc"

        .export _main
        .import _exit
        .import entries
        .import mem_table, mem_init, kext_take
        .import reu_entries, reu_units, reu_init_table, reu_dma_jmp

.ifndef STOP
STOP            = 0             ; not stopping: the whole test
.endif
HEAP            = 4096          ; the heap the bands are in
T_OWNER         = 20            ; CALC64's owner
ROWS_IN         = 30            ; the rows in the file
FAKE            = $7000         ; the stand-in's memory, FAKE_UNITS units
FAKE_UNITS      = 4
REU_C64         = $DF02         ; the REU's registers, as reu.s has them
REU_REU         = $DF04
REU_LENGTH      = $DF07
REU_CONTROL     = $DF0A

        .segment "ROOM"                 ; the desktop's error_box and upper
                                        ; at their entries; the others do
                                        ; nothing (no pointer, no drawing)
        .res    error_box - MAIN_ROOM, $60
        jmp     t_error                 ; an error shown: the check fails
        .res    upper - error_box - 3, $60
        jmp     t_upper
        .res    MAIN_ROOM + $0100 - upper - 3, $60

        .segment "ZEROPAGE"

from:   .res 2                          ; the stand-in's pointers
to:     .res 2
wanted: .res 2                          ; t_shows's text

        .segment "RODATA"

; The file: its first line, ROWS_IN rows of cells, the SUM and COUNT.
t_file:
        .byte   "64:CALC64 1", KEY_RETURN
        .repeat ROWS_IN, row
        .repeat COLUMNS - 1, col
        .byte   .sprintf("%c%d %d", 'A' + col, row + 1, row + 1), KEY_RETURN
        .endrepeat
        .byte   .sprintf("Z%d =SUM(A%d:Y%d)", row + 1, row + 1, row + 1), KEY_RETURN
        .endrepeat
        .byte   .sprintf("A%d =SUM(A1:Z%d)", ROWS_IN + 1, ROWS_IN), KEY_RETURN
        .byte   .sprintf("B%d =COUNT(A1:Z%d)", ROWS_IN + 1, ROWS_IN), KEY_RETURN
t_file_end:
BLOCK           = 254           ; a sector's bytes, as a drive gives them
sum_wanted:     .byte "23250", 0        ; 50 times 1 + ... + 30
sum_less:       .byte "23248", 0        ; A1 cleared: and Z1 1 less
sum_changed:    .byte "23448", 0        ; A19 119: and Z19 100 more
row_changed:    .byte "575", 0          ; Z19: 24 times 19, and 119
count_wanted:   .byte "780", 0          ; 26 times 30
sum_text:       .byte "23210", 0        ; A19 a text: and Z19 119 less
long_text:      .byte "A LONGER TEXT, AS LONG AS CAN"
LONG            = * - long_text
padded_text:    .byte "=19+0+0+0+0+0+0+0+0+0+0+0+0+0", 0
PADDED          = * - padded_text

        .segment "BSS"

t_check:    .res 1                      ; the number of the check running
t_refuse:   .res 1                      ; not 0: an error is to be shown
left:       .res 2                      ; the stand-in's bytes to go
t_file_at:  .res 2                      ; t_read_file's: the next byte of file
stash:      .res 1                      ; not 0: the C64 to the REU
t_heap:     .res HEAP

        .assert * <= FAKE, error, "the test runs into the stand-in"

        .segment "CODE"

_main:
        lda     #<entries               ; DECIMAL's entries, as init does
        sta     dec_base
        lda     #>entries
        sta     dec_base + 1

        jsr     mem_table               ; the allocator, its heap t_heap
        lda     #<t_heap
        sta     r0
        lda     #>t_heap
        sta     r0 + 1
        lda     #<(t_heap + HEAP)
        sta     r1
        lda     #>(t_heap + HEAP)
        sta     r1 + 1
        jsr     mem_init

        lda     #$20                    ; JSR
        sta     reu_dma_jmp
        lda     #<fake_dma              ; the KEXT, on the stand-in
        sta     reu_dma_jmp + 1
        lda     #>fake_dma
        sta     reu_dma_jmp + 2
        lda     #FAKE_UNITS
        sta     reu_units
        lda     #0
        sta     reu_units + 1
        jsr     reu_init_table
        lda     #<reu_entries
        ldx     #>reu_entries
        ldy     #KIND_MEMORY
        jsr     kext_take

        lda     #T_OWNER                ; an empty sheet, as init has it
        sta     owner
        jsr     empty_sheet
        lda     #0
        sta     t_check
        sta     t_refuse

        ; 1: the file read, the window told of each part: no failure.
        lda     #$4C                    ; read_file the stand-in
        sta     read_file
        lda     #<t_read_file
        sta     read_file + 1
        lda     #>t_read_file
        sta     read_file + 2
        lda     #<t_file
        sta     t_file_at
        lda     #>t_file
        sta     t_file_at + 1
        inc     t_check
        lda     #<io_buf
        sta     file + RQ_DATA
        lda     #>io_buf
        sta     file + RQ_DATA + 1
        jsr     read_sheet
@part:
        lda     #<file
        ldx     #>file
        jsr     read_file
        jsr     got
        bcs     @part
        lda     why + 1
        beq     :+
        jmp     t_fail
:
.if STOP = 1
        jmp     t_pass
.endif
        jsr     recalc
.if STOP = 2
        jmp     t_pass
.endif

        ; 2-3: the SUM and the COUNT of them all, in the row after.
        inc     t_check
        lda     #0
        sta     want_col
        lda     #<sum_wanted
        ldx     #>sum_wanted
        jsr     t_shows
        bcc     :+
        jmp     t_fail
:
        inc     t_check
        inc     want_col
        lda     #<count_wanted
        ldx     #>count_wanted
        jsr     t_shows
        bcc     :+
        jmp     t_fail
:

        ; 4: some band out: its master pointer's high byte MP_OUT.
        inc     t_check
        ldx     #BANDS - 1
@band:
        lda     band_hi,x
        beq     @next
        sta     r3 + 1
        lda     band_lo,x
        sta     r3
        ldy     #MP_ADDRESS + 1
        lda     (r3),y
        cmp     #MP_OUT
        beq     @out
@next:
        dex
        bpl     @band
        bpl     :+
        jmp     t_fail
:
@out:

        ; 5: none entered, none locked.
        inc     t_check
        lda     nest
        beq     :+
        jmp     t_fail
:
        jsr     t_locked
        beq     :+
        jmp     t_fail
:

        ; 6-7: A1 (its band out) edited as a click on the input line
        ; starts it, then put back as a click on a cell does: it holds what
        ; it held, the sum the same.
        inc     t_check
        lda     #0
        sta     cur_row
        sta     cur_col
        jsr     key_edit
        lda     edit_len
        cmp     #1
        beq     :+
        jmp     t_fail
:       lda     edit
        cmp     #'1'
        beq     :+
        jmp     t_fail
:       inc     t_check
        jsr     commit
        jsr     sum_same

        ; 8: nothing typed, nothing put in: the line empty all the same,
        ; A1 stays.
        inc     t_check
        jsr     key_edit
        lda     #0
        sta     edit_len
        jsr     commit
        lda     editing
        beq     :+
        jmp     t_fail
:       jsr     sum_same

        ; 9: its 1 deleted (DEL), then put in: A1 cleared, the sum 1 less.
        inc     t_check
        jsr     key_edit
        lda     #KEY_DELETE
        jsr     edit_key
        jsr     commit
        lda     #0
        sta     want_col
        lda     #<sum_less
        ldx     #>sum_less
        jsr     t_shows
        bcc     :+
        jmp     t_fail
:
        ; 10-11: A19 made 119 (typed, then put in as RETURN does): Z19 and
        ; the SUM of all change with it.
        inc     t_check
        lda     #18
        sta     cur_row
        lda     #0
        sta     cur_col
        jsr     type_char_1
        lda     #'1'
        jsr     edit_key
        lda     #'9'
        jsr     edit_key
        jsr     commit
.if STOP = 3
        jmp     t_pass
.endif
        lda     #18
        sta     want_row
        lda     #COLUMNS - 1
        sta     want_col
        lda     #<row_changed
        ldx     #>row_changed
        jsr     t_shows_row
        bcc     :+
        jmp     t_fail
:       inc     t_check
        lda     #0
        sta     want_col
        lda     #<sum_changed
        ldx     #>sum_changed
        jsr     t_shows
        bcc     :+
        jmp     t_fail
:
        ; 12-13: a longer text in A19, its band full and no block growing:
        ; an error shown, the text still being typed, the sum the same.
        ; The band is filled first: B19 and C19 formulas as long as can be.
        inc     t_check
        lda     #1
        jsr     t_padded
        lda     #2
        jsr     t_padded
        ldx     #18 / BAND_ROWS
        ldy     len_lo,x
        dey
        tya
        and     #GROW - 1
        cmp     #GROW - (LONG - 3)      ; "119" is there now: no room for
        bcs     :+                      ; the rest
        jmp     t_fail
:
        lda     mem_set_size + 1
        pha
        lda     mem_set_size + 2
        pha
        lda     #<t_no_memory
        sta     mem_set_size + 1
        lda     #>t_no_memory
        sta     mem_set_size + 2
        ldx     #LONG - 1
@long:
        lda     long_text,x
        sta     edit,x
        dex
        bpl     @long
        lda     #LONG
        sta     edit_len
        lda     #1
        sta     editing
        sta     edited
        sta     t_refuse
        lda     #0
        sta     changed
        jsr     commit
        pla
        sta     mem_set_size + 2
        pla
        sta     mem_set_size + 1
        lda     t_refuse                ; shown, once
        ora     changed
        bne     @lost
        lda     editing
        beq     @lost
        lda     edit_len
        cmp     #LONG
        beq     :+
@lost:
        jmp     t_fail
:       inc     t_check
        jsr     recalc                  ; from the cells as they are
        lda     #0
        sta     want_col
        lda     #<sum_changed
        ldx     #>sum_changed
        jsr     t_shows
        bcc     :+
        jmp     t_fail
:
        ; 14: with memory it goes in.
        inc     t_check
        jsr     commit
        lda     editing
        bne     @lost
        lda     #0
        sta     want_col
        lda     #<sum_text
        ldx     #>sum_text
        jsr     t_shows
        bcc     t_pass
        jmp     t_fail

; mem_set_size's stand-in: no memory.
t_no_memory:
        sec
        rts

; Puts a formula of 30 characters that is 19 into row 19, column A.
t_padded:
        sta     want_col
        lda     #18
        sta     want_row
        ldx     #PADDED - 1
        stx     edit_len
@char:
        lda     padded_text,x
        sta     edit,x
        dex
        bpl     @char
        jsr     enter_text
        jmp     recalc

t_pass:
        lda     #0
        tax
        jmp     _exit
t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; The stand-in for read_file, for the sheet's file block: the file's next
; BLOCK bytes (or what is left) into its data, with IO_TOO_LONG while
; the file goes on and IO_OK with the last.
;
; @param A  the file block, low byte (X high byte)
; ------------------------------------------------------------------------
t_read_file:
        sta     r0
        stx     r0 + 1
        ldy     #RQ_DATA
        lda     (r0),y
        sta     to
        iny
        lda     (r0),y
        sta     to + 1
        lda     t_file_at
        sta     from
        lda     t_file_at + 1
        sta     from + 1
        lda     #<t_file_end              ; what is left, at most BLOCK
        sec
        sbc     t_file_at
        tax
        lda     #>t_file_end
        sbc     t_file_at + 1
        bne     @block
        cpx     #BLOCK
        bcc     @rest
@block:
        ldx     #BLOCK
@rest:
        txa
        ldy     #RQ_ACTUAL
        sta     (r0),y
        iny
        lda     #0
        sta     (r0),y
        txa
        clc
        adc     t_file_at
        sta     t_file_at
        bcc     :+
        inc     t_file_at + 1
:       ldy     #0
@copy:
        cpy     #0                      ; X bytes
        beq     :+
:       txa
        beq     @copied
        lda     (from),y
        sta     (to),y
        iny
        dex
        jmp     :-
@copied:
        ldx     #IO_TOO_LONG
        lda     t_file_at
        cmp     #<t_file_end
        bne     @more
        lda     t_file_at + 1
        cmp     #>t_file_end
        bne     @more
        ldx     #IO_OK
@more:
        txa
        ldy     #RQ_ERROR
        sta     (r0),y
        iny
        lda     #1
        sta     (r0),y
        .assert RQ_DONE = RQ_ERROR + 1, error
        rts

; ------------------------------------------------------------------------
; Starts typing anew with a 1, as a key typed on the sheet does.
; ------------------------------------------------------------------------
type_char_1:
        lda     #'1'
        jmp     type_char

; ------------------------------------------------------------------------
; Fails the check unless the SUM still shows sum_wanted.
; ------------------------------------------------------------------------
sum_same:
        lda     #0
        sta     want_col
        lda     #<sum_wanted
        ldx     #>sum_wanted
        jsr     t_shows
        bcc     :+
        jmp     t_fail
:       rts

; ------------------------------------------------------------------------
; Tells whether the cell want_row (ROWS_IN; t_shows_row: as it is),
; want_col shows a text.
;
; @param A  the text, low byte (X high byte), ending in 0
; @return C  set when it does not
; ------------------------------------------------------------------------
t_shows:
        ldy     #ROWS_IN
        sty     want_row
t_shows_row:
        sta     wanted
        stx     wanted + 1
        lda     want_row
        jsr     enter_band
        lda     #0
        sta     text_at
        jsr     find
        bne     @none
        lda     #COL_W - 1
        jsr     cell_text
        jsr     end_text
        jsr     leave_band
        ldy     #$FF
@char:
        iny
        lda     text,y
        cmp     (wanted),y
        bne     @differ
        cmp     #0
        bne     @char
        clc
        rts
@none:
        jsr     leave_band
@differ:
        sec
        rts

; ------------------------------------------------------------------------
; The desktop's error_box (the sheet full): the check fails.
; ------------------------------------------------------------------------
t_error:
        lda     t_refuse
        beq     :+
        dec     t_refuse
        rts
:       lda     t_check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; The desktop's upper: A in capitals if a letter. Keeps X and Y.
; ------------------------------------------------------------------------
t_upper:
        cmp     #'a'
        bcc     @done
        cmp     #'z' + 1
        bcs     @done
        and     #$DF
@done:
        rts

; ------------------------------------------------------------------------
; The stand-in for the REU's DMA, as test_swap's: REU_LENGTH bytes
; between REU_C64 and FAKE + REU_REU.
;
; @param A  the command: bit 0 clear the C64 to the REU
; ------------------------------------------------------------------------
fake_dma:
        and     #1
        eor     #1
        sta     stash
        lda     REU_REU + 2
        beq     :+
        lda     #99                     ; past the stand-in
        ldx     #0
        jmp     _exit
:       lda     REU_LENGTH
        sta     left
        lda     REU_LENGTH + 1
        sta     left + 1
        ldy     #0
@byte:
        lda     REU_C64
        sta     from
        lda     REU_C64 + 1
        sta     from + 1
        lda     REU_REU
        sta     to
        lda     REU_REU + 1
        clc
        adc     #>FAKE
        sta     to + 1
        lda     stash
        beq     @fetch
        lda     (from),y
        sta     (to),y
        jmp     @moved
@fetch:
        lda     (to),y
        sta     (from),y
@moved:
        bit     REU_CONTROL
        bmi     @reu                    ; the C64 address stays
        inc     REU_C64
        bne     @reu
        inc     REU_C64 + 1
@reu:
        inc     REU_REU
        bne     @count
        inc     REU_REU + 1
@count:
        lda     left
        bne     :+
        dec     left + 1
:       dec     left
        lda     left
        ora     left + 1
        bne     @byte
        lda     #1
        sta     REU_LENGTH
        lda     #0
        sta     REU_LENGTH + 1
        rts
