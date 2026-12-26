; Unit test of CALC64's formulas (apps/calc64.s, assembled in whole),
; run under sim65: cells are put in as typed and the formulas worked out
; again after each (as commit does), then a cell must show the text
; expected, or hold it as typed; formulas that do not read are refused.
; Keys go through edit_key as typed into the input line, and the text
; must come out as expected.
; The records live in bands of handles from the real allocator, in a
; heap of the test's own (the jump table's allocator entries going to it:
; memtable); DECIMAL is linked in, and the desktop's upper and
; pointer_set are stubs.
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

T_ROOM          = 16384         ; the heap the bands are in
T_OWNER         = 20            ; CALC64's owner

; A case: what to do, the cell (a column letter and a row from 1), a
; text. 'p' puts the text in the cell, 's' checks what the cell shows,
; 'h' what it holds as typed, 'x' that the text is refused as a formula,
; 'f' fills the cell's column with 1s, all 255 rows; 'e' types the keys
; of the text (at most 31) into the input line, 'k' checks its text and
; empties it.
.macro PUT col, row, text
        .byte   'p', row - 1, col - 'A', text, 0
.endmacro
.macro SHOWS col, row, text
        .byte   's', row - 1, col - 'A', text, 0
.endmacro
.macro HOLDS col, row, text
        .byte   'h', row - 1, col - 'A', text, 0
.endmacro
.macro REFUSED text
        .byte   'x', 0, 0, text, 0
.endmacro
.macro FILL col
        .byte   'f', 0, col - 'A', 0
.endmacro
.macro TYPE keys
        .byte   'e', 0, 0, keys, 0
.endmacro
.macro TYPED text
        .byte   'k', 0, 0, text, 0
.endmacro

        .segment "ROOM"                 ; the desktop's error_box, upper and pointer_set,
                                        ; at their entries
        .res    error_box - MAIN_ROOM
        jmp     t_error                 ; an error shown: the check fails
        .res    upper - error_box - 3
        jmp     t_upper
        .res    pointer_set - upper - 3
        rts                             ; no pointer here

        .segment "ZEROPAGE"

t_at:   .res 2                          ; the case being run

        .segment "RODATA"

t_cases:
        PUT     'A', 1, "2"
        PUT     'A', 2, "3"
        PUT     'A', 3, "4"
        ; Precedence, left to right, unary minus, numbers.
        PUT     'B', 1, "=A1+A2*A3"
        SHOWS   'B', 1, "14"
        PUT     'B', 2, "=(A1+A2)*A3"
        SHOWS   'B', 2, "20"
        PUT     'B', 3, "=-A1+10"
        SHOWS   'B', 3, "8"
        PUT     'B', 4, "=A1-A2-A3"
        SHOWS   'B', 4, "-5"
        PUT     'B', 5, "=A3/A1/A1"
        SHOWS   'B', 5, "1"
        PUT     'B', 6, "=-(A1*A2)"
        SHOWS   'B', 6, "-6"
        PUT     'B', 7, "=2*-A2"
        SHOWS   'B', 7, "-6"
        PUT     'B', 8, "=A2*1.21"
        SHOWS   'B', 8, "3.63"
        PUT     'B', 9, "=1E3+1"
        SHOWS   'B', 9, "1001"
        PUT     'B', 10, "=1/3"
        SHOWS   'B', 10, "0.33333"
        PUT     'B', 11, "=(((((7)))))"
        SHOWS   'B', 11, "7"
        PUT     'B', 12, "=-0"
        SHOWS   'B', 12, "0"
        ; The functions; corners either way round.
        PUT     'C', 1, "=SUM(A3:A1)"
        SHOWS   'C', 1, "9"
        PUT     'C', 2, "=AVG(A1:A3)"
        SHOWS   'C', 2, "3"
        PUT     'C', 3, "=COUNT(A1:A3)"
        SHOWS   'C', 3, "3"
        PUT     'C', 4, "=MIN(A3:A1)"
        SHOWS   'C', 4, "2"
        PUT     'C', 5, "=MAX(A1:A3)"
        SHOWS   'C', 5, "4"
        PUT     'C', 6, "=SUM(A1:A3)/COUNT(A1:A3)"
        SHOWS   'C', 6, "3"
        PUT     'C', 7, "=MAX(B1:B9)-MIN(B1:B9)"
        SHOWS   'C', 7, "1007"
        PUT     'C', 8, "=SUM(B3:A1)"
        SHOWS   'C', 8, "51"
        PUT     'C', 9, "=MIN(A2)"
        SHOWS   'C', 9, "3"
        ; Text and empty cells.
        PUT     'A', 4, "hello"
        SHOWS   'A', 4, "hello"
        PUT     'D', 1, "=SUM(A1:A5)"
        SHOWS   'D', 1, "9"
        PUT     'D', 2, "=COUNT(A1:A5)"
        SHOWS   'D', 2, "3"
        PUT     'D', 3, "=A4+1"
        SHOWS   'D', 3, "#VALUE"
        PUT     'D', 4, "=A5+1"
        SHOWS   'D', 4, "1"
        PUT     'D', 5, "=AVG(E1:E9)"
        SHOWS   'D', 5, "#DIV/0"
        PUT     'D', 6, "=COUNT(E1:E9)"
        SHOWS   'D', 6, "0"
        PUT     'D', 7, "=MIN(E1:E9)"
        SHOWS   'D', 7, "0"
        PUT     'D', 8, "=MAX(A4:A4)"
        SHOWS   'D', 8, "0"
        PUT     'D', 9, "=A4"
        SHOWS   'D', 9, "#VALUE"
        ; Errors: their own, from cells and ranges, the first one first.
        PUT     'E', 1, "=1/0"
        SHOWS   'E', 1, "#DIV/0"
        PUT     'E', 2, "=E1+1"
        SHOWS   'E', 2, "#DIV/0"
        SHOWS   'D', 6, "#DIV/0"
        PUT     'E', 3, "=D3*2"
        SHOWS   'E', 3, "#VALUE"
        PUT     'F', 1, "=A4+1/0"
        SHOWS   'F', 1, "#VALUE"
        PUT     'F', 2, "=1/0+A4"
        SHOWS   'F', 2, "#DIV/0"
        PUT     'F', 3, "=9E62*10"
        SHOWS   'F', 3, "#OVER"
        ; A number too large to hold reads, and gives #OVER.
        PUT     'F', 5, "=1E70"
        SHOWS   'F', 5, "#OVER"
        PUT     'F', 6, "=1E70*0+1/0"
        SHOWS   'F', 6, "#OVER"
        PUT     'F', 4, "=SUM(F1:F3)"
        SHOWS   'F', 4, "#VALUE"
        ; Cycles, one behind a cycle, a range holding itself; then the
        ; cycle broken.
        PUT     'G', 1, "=G2+1"
        PUT     'G', 2, "=G1+1"
        PUT     'G', 3, "=G1*2"
        SHOWS   'G', 1, "#CYCLE"
        SHOWS   'G', 2, "#CYCLE"
        SHOWS   'G', 3, "#CYCLE"
        PUT     'H', 2, "5"
        PUT     'H', 1, "=SUM(H1:H3)"
        SHOWS   'H', 1, "#CYCLE"
        PUT     'H', 3, "=H3"
        SHOWS   'H', 3, "#CYCLE"
        PUT     'G', 2, "7"
        SHOWS   'G', 1, "8"
        SHOWS   'G', 3, "16"
        ; A chain the wrong way round: one pass each.
        PUT     'I', 1, "=I2*2"
        PUT     'I', 2, "=I3*2"
        PUT     'I', 3, "=I4*2"
        SHOWS   'I', 1, "0"
        PUT     'I', 4, "1.5"
        SHOWS   'I', 1, "12"
        ; A cell changed or emptied: its formulas follow.
        PUT     'A', 3, "10"
        SHOWS   'B', 1, "32"
        SHOWS   'C', 2, "5"
        PUT     'A', 3, ""
        SHOWS   'B', 1, "2"
        SHOWS   'C', 3, "2"
        SHOWS   'C', 2, "2.5"
        ; Kept as text in capitals without spaces; text with an =.
        PUT     'J', 1, "=sum( a1:a2 ) / 5"
        HOLDS   'J', 1, "=SUM(A1:A2)/5"
        SHOWS   'J', 1, "1"
        PUT     'J', 2, "'=A1"
        HOLDS   'J', 2, "'=A1"
        SHOWS   'J', 2, "=A1"
        ; Not formulas.
        REFUSED "="
        REFUSED "=1+"
        REFUSED "=SUM(A1:)"
        REFUSED "=SUM(A1:A2"
        REFUSED "=A0"
        REFUSED "=A256"
        REFUSED "=AA1"
        REFUSED "=(1"
        REFUSED "=1)"
        REFUSED "=((((((1))))))"
        REFUSED "=FOO(A1:A2)"
        REFUSED "=SUMA1"
        REFUSED "=A1:A3"
        REFUSED "=--1"
        REFUSED "=."
        REFUSED "=2A1"
        ; One not read when put in (as from a file) is text.
        PUT     'J', 3, "=1+"
        HOLDS   'J', 3, "'=1+"
        ; More than 255 numbers in a range.
        FILL    'K'
        FILL    'L'
        PUT     'M', 1, "=COUNT(K1:L255)"
        SHOWS   'M', 1, "510"
        PUT     'M', 2, "=SUM(L255:K1)"
        SHOWS   'M', 2, "510"
        PUT     'M', 3, "=AVG(K1:L255)*MAX(K1:L255)"
        SHOWS   'M', 3, "1"
        ; Editing in the middle of the input line.
        TYPE    {"=A1+A3", KEY_LEFT, KEY_LEFT, KEY_DELETE, "-"}
        TYPED   "=A1-A3"
        TYPE    {"abc", KEY_HOME, KEY_INSERT, "x", KEY_CLEAR, "y"}
        TYPED   "xbcy"
        TYPE    {"abcd", KEY_LEFT, KEY_LEFT, KEY_INSERT, KEY_INSERT, KEY_INSERT, KEY_RIGHT, "e"}
        TYPED   "abe"
        TYPE    {KEY_DELETE, KEY_LEFT, "ab", KEY_INSERT, KEY_RIGHT, KEY_HOME, KEY_DELETE, KEY_LEFT, "c"}
        TYPED   "cab"
        TYPE    {"12", KEY_LEFT, KEY_RIGHT, KEY_RIGHT, "3", KEY_HOME, KEY_RIGHT, KEY_DELETE, KEY_DELETE}
        TYPED   "23"
        ; At most EDIT_MAX characters, at the end or in the middle.
        TYPE    "012345678901234567890123456789"
        TYPE    {"!", KEY_HOME, "x", KEY_LEFT, KEY_RIGHT, KEY_INSERT, "y"}
        TYPED   "0y2345678901234567890123456789"
        .byte   0

        .segment "BSS"

t_check:    .res 1                      ; the number of the check running
t_end:      .res 1                      ; t_read's: where the case's 0 is
t_keys:     .res EDIT_MAX + 2           ; the keys a TYPE case types
t_line:     .res EDIT_MAX + 2           ; the input line between them
t_len:      .res 1                      ; its length
t_pos:      .res 1                      ; and its text cursor
t_room:     .res T_ROOM

        .segment "CODE"

; ------------------------------------------------------------------------
; Runs the cases.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #<entries               ; DECIMAL's entries, as init does
        sta     dec_base
        lda     #>entries
        sta     dec_base + 1
        lda     #<(entries + 3 * DEC_TO_TEXT)
        sta     dec_to_text + 1
        lda     #>(entries + 3 * DEC_TO_TEXT)
        sta     dec_to_text + 2

        jsr     mem_table               ; the allocator, its heap t_room
        lda     #<t_room
        sta     r0
        lda     #>t_room
        sta     r0 + 1
        lda     #<(t_room + T_ROOM)
        sta     r1
        lda     #>(t_room + T_ROOM)
        sta     r1 + 1
        jsr     mem_init
        lda     #T_OWNER                ; an empty sheet, as init has it
        sta     owner
        jsr     forget_bands
        lda     #0
        sta     t_check
        sta     t_len
        sta     t_pos

        lda     #<t_cases
        sta     t_at
        lda     #>t_cases
        sta     t_at + 1
@case:
        ldy     #0
        lda     (t_at),y
        beq     @passed
        inc     t_check
        jsr     t_read
        jsr     t_run
        bcs     @failed
        lda     nest                    ; every band left again, unlocked
        bne     @failed
        ldx     #BANDS - 1
@unlocked:
        lda     locks,x
        bne     @failed
        lda     band_hi,x               ; and its handle so
        beq     @no_handle
        sta     r3 + 1
        lda     band_lo,x
        sta     r3
        ldy     #MP_ADDRESS             ; its block's header
        lda     (r3),y
        sec
        sbc     #HEADER
        sta     r2
        iny
        lda     (r3),y
        sbc     #0
        sta     r2 + 1
        ldy     #H_FLAGS
        lda     (r2),y
        and     #BF_LOCKED
        bne     @failed
@no_handle:
        dex
        bpl     @unlocked
        jmp     @case
@passed:
        lda     #0
        jmp     _exit
@failed:
        lda     t_check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Takes a case apart: its cell into want_row and want_col, its text into
; edit and edit_len; t_at moves on to the next.
;
; @return A  what to do
; ------------------------------------------------------------------------
t_read:
        ldy     #1
        lda     (t_at),y
        sta     want_row
        iny
        lda     (t_at),y
        sta     want_col
        ldx     #0
@copy:
        iny
        lda     (t_at),y
        sta     edit,x
        beq     @copied
        inx
        bne     @copy
@copied:
        stx     edit_len
        sty     t_end
        ldy     #0
        lda     (t_at),y
        pha
        lda     t_end
        sec                             ; past the 0
        adc     t_at
        sta     t_at
        bcc     @done
        inc     t_at + 1
@done:
        pla
        rts

; ------------------------------------------------------------------------
; Does a case.
;
; @param A  what to do
; @return C  set when it failed
; ------------------------------------------------------------------------
t_run:
        cmp     #'e'
        bne     @typed
        ldx     #EDIT_MAX + 1           ; the keys out of edit, the line in
@swap:
        lda     edit,x
        sta     t_keys,x
        lda     t_line,x
        sta     edit,x
        dex
        bpl     @swap
        lda     t_len
        sta     edit_len
        lda     t_pos
        sta     edit_pos
        lda     #0
        sta     t_end
@key:
        ldx     t_end
        lda     t_keys,x
        beq     @made
        jsr     edit_key
        inc     t_end
        bne     @key
@made:
        ldx     #EDIT_MAX + 1           ; the line kept for the next
@keep:
        lda     edit,x
        sta     t_line,x
        dex
        bpl     @keep
        lda     edit_len
        sta     t_len
        lda     edit_pos
        sta     t_pos
        lda     #0                      ; and put into text
        sta     text_at
        tax
@char:
        cpx     edit_len
        bcs     @yes                    ; done: C clear there
        lda     edit,x
        jsr     put_char
        inx
        bne     @char
@typed:
        cmp     #'k'
        bne     @is_fill
        lda     #0                      ; the next TYPE starts anew
        sta     t_len
        sta     t_pos
        jmp     t_same
@is_fill:
        cmp     #'f'
        bne     @put
        lda     #0
        sta     want_row
@fill:
        lda     #'1'
        sta     edit
        lda     #0
        sta     edit + 1
        lda     #1
        sta     edit_len
        jsr     enter_text
        inc     want_row
        lda     want_row
        cmp     #ROWS
        bne     @fill
        clc
        rts
@put:
        cmp     #'p'
        bne     @refused
        jsr     enter_text
        jsr     recalc
        clc
        rts
@refused:
        cmp     #'x'
        bne     @look
        jsr     read_formula
        bcs     @yes
        sec
        rts
@yes:
        clc
        rts
@look:
        pha
        lda     want_row                ; its band entered, as CALC64 does
        jsr     enter_band
        lda     #0
        sta     text_at
        jsr     find
        bne     @empty
        pla
        cmp     #'s'
        bne     @holds
        lda     #COL_W - 1
        jsr     cell_text
        jmp     @made_text
@holds:
        jsr     put_contents
@made_text:
        jsr     leave_band
        jmp     t_same
@empty:
        jsr     leave_band
        pla
        ; fall through

; ------------------------------------------------------------------------
; Compares the text made with the text expected (in edit).
;
; @return C  set when they differ
; ------------------------------------------------------------------------
t_same:
        jsr     end_text
        ldx     #$FF
@char:
        inx
        lda     text,x
        cmp     edit,x
        bne     @differ
        cmp     #0
        bne     @char
        clc
        rts
@differ:
        sec
        rts

; ------------------------------------------------------------------------
; The desktop's error_box: no case should show one (the sheet full), so
; the check fails.
; ------------------------------------------------------------------------
t_error:
        lda     t_check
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
