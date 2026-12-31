; The bus test: a program of its own, for a real C64 and drive, that shows
; which way of reading the serial bus gets bytes wrong there. It reads
; TESTDATA, whose bytes it can work out itself, three times each with the
; C64's KERNAL, the system's bus routines as they were in 1.0 beta 1, and
; as they are now; writes to the drive's memory with either (read back by
; the KERNAL); and reads TESTDATA with the fast loader's program at
; FIRST_PAIR 10 to 17, which shows how much room its timing has. The pointer's
; sprite is on for the system's routines, as in the desktop.
;
; The fast loader is that of 1.0 beta 1 (beta\), so the test stays the same
; when the system's changes: what it measures is the bus.
;
; Each number shown is how many bytes were wrong or did not come.

        .include "hw.inc"
        .include "bus.inc"
        .include "beta/fast1541.inc"

        .export device, cmd_buf, cmd_len
        .import beta_table, new_table

ROUNDS          = 3
DATA_BLOCKS     = 32
DATA_SIZE       = DATA_BLOCKS * 254
SENDS           = 32            ; times CHUNK bytes
FAST_FIRST      = 10            ; the FIRST_PAIRs tried
FAST_COUNT      = 8
SEED            = $ACE1         ; TESTDATA's (build.ps1 has the same)
TAPS            = $B4

T_OPEN          = 0             ; a table's entries (busmod.s)
T_NEXT          = 3
T_CLOSE         = 6
T_COMMAND       = 9

; The KERNAL.
STATUS          = $90
LAST_DEVICE     = $BA
PAL_FLAG        = $02A6
SECOND          = $FF93
TKSA            = $FF96
ACPTR           = $FFA5
CIOUT           = $FFA8
UNTLK           = $FFAB
UNLSN           = $FFAE
LISTN           = $FFB1
TALK_           = $FFB4
SETLFS          = $FFBA
SETNAM          = $FFBD
OPEN            = $FFC0
CLOSE           = $FFC3
CHKIN           = $FFC6
CLRCHN          = $FFCC
CHRIN           = $FFCF
CHROUT          = $FFD2

RETURN          = 13
CLEAR           = 147

        .segment "ZEROPAGE"
ptr:        .res 2
text:       .res 2

        .segment "BSS"
device:     .res 1
cmd_buf:    .res 6 + CHUNK
cmd_len:    .res 1
table:      .res 2              ; the routines under test
random:     .res 2
wrong:      .res 2              ; bytes wrong so far
place:      .res 2              ; bytes read so far
got:        .res 1
round:      .res 1
sends:      .res 1
at:         .res 1
is_fast:    .res 1              ; 1: the drive runs a 1541's DOS
noted:      .res 1              ; 1: this table's first wrong byte is noted
note_place: .res 2
note_got:   .res 1
note_want:  .res 1
number:     .res 2
shown:      .res 1
f_ready:    .res 1
f_busy:     .res 1
fix_value:  .res 1
timeout:    .res 2
block:      .res 1
pair:       .res 1

        .segment "LOADADDR"
        .word   $0801
        .segment "STARTUP"
        .word   @next_line
        .word   10
        .byte   $9E, "2061", 0
@next_line:
        .word   0
        jmp     start

; READ_PAIRS (beta/fast1541.inc) with a first delay of its own.
.macro TRY_PAIRS first
        stx     CIA2_PRA
        DELAY   first
        lda     CIA2_PRA
        .repeat 3
        lsr
        lsr
        nop
        nop
        eor     CIA2_PRA
        .endrepeat
        sty     CIA2_PRA
.endmacro

.macro PRINT label
        lda     #<label
        ldy     #>label
        jsr     print
.endmacro

        .segment "CODE"

start:
        ldx     LAST_DEVICE
        cpx     #8
        bcs     @device
        ldx     #8
@device:
        stx     device
        PRINT   t_title
        lda     device
        sta     number
        lda     #0
        sta     number + 1
        jsr     print_number
        jsr     ask_drive
        PRINT   t_other
        lda     is_fast
        beq     @standard
        PRINT   t_1541
@standard:
        lda     PAL_FLAG
        bne     @pal
        PRINT   t_ntsc
        jmp     @reads
@pal:
        PRINT   t_pal

@reads:
        PRINT   t_read
        PRINT   t_kernal
        lda     #ROUNDS
        sta     round
@kernal:
        jsr     read_kernal
        jsr     print_wrong
        dec     round
        bne     @kernal

        PRINT   t_beta
        lda     #<beta_table
        ldx     #>beta_table
        jsr     read_rounds
        PRINT   t_new
        lda     #<new_table
        ldx     #>new_table
        jsr     read_rounds

        PRINT   t_send
        PRINT   t_beta
        lda     #<beta_table
        ldx     #>beta_table
        jsr     send_test
        PRINT   t_new
        lda     #<new_table
        ldx     #>new_table
        jsr     send_test

        lda     is_fast
        beq     @done
        PRINT   t_fast
        jsr     upload
        lda     #0
        sta     pair
@pair:
        jsr     read_fast
        jsr     print_wrong
        inc     pair
        lda     pair
        cmp     #FAST_COUNT
        bne     @pair
@done:
        PRINT   t_done
        rts

; ------------------------------------------------------------------------
; Reads TESTDATA ROUNDS times with the routines of a table, and shows
; the first byte that came wrong.
;
; @param A  the table, low byte (X high byte)
; ------------------------------------------------------------------------
read_rounds:
        sta     table
        stx     table + 1
        lda     #0
        sta     noted
        lda     #ROUNDS
        sta     round
@round:
        jsr     sprite_on
        jsr     read_table
        lda     #0
        sta     VIC_SPR_ENABLE
        jsr     print_wrong
        dec     round
        bne     @round
        lda     noted
        beq     @done
        PRINT   t_first
        lda     note_place
        sta     number
        lda     note_place + 1
        sta     number + 1
        jsr     print_number
        PRINT   t_was
        lda     note_got
        jsr     print_hex
        PRINT   t_not
        lda     note_want
        jsr     print_hex
@done:
        rts

; ------------------------------------------------------------------------
; Calls a routine of the table under test.
;
; @param X  T_, which
; ------------------------------------------------------------------------
call:
        txa
        clc
        adc     table
        sta     @jump + 1
        lda     table + 1
        adc     #0
        sta     @jump + 2
@jump:
        jmp     $FFFF

; ------------------------------------------------------------------------
; Reads TESTDATA with the table under test, or with the KERNAL.
;
; @return wrong
; ------------------------------------------------------------------------
read_table:
        jsr     begin
        ldx     #NAME_LEN
        stx     cmd_len
@name:
        lda     name - 1,x
        sta     cmd_buf - 1,x
        dex
        bne     @name
        ldx     #T_OPEN
        jsr     call
        bcs     @end
@byte:
        ldx     #T_NEXT
        jsr     call
        bcs     @end
        jsr     check
        bcc     @byte
@end:
        ldx     #T_CLOSE
        jsr     call
        jmp     finish

read_kernal:
        jsr     begin
        lda     #NAME_LEN
        ldx     #<name
        ldy     #>name
        jsr     SETNAM
        lda     #2
        ldx     device
        ldy     #2
        jsr     SETLFS
        jsr     OPEN
        bcs     @end
        ldx     #2
        jsr     CHKIN
        bcs     @end
@byte:
        jsr     CHRIN
        ldx     STATUS
        stx     at
        cpx     #0
        beq     @good
        cpx     #$40                    ; the last byte
        bne     @end
@good:
        jsr     check
        bcs     @end
        lda     at
        beq     @byte
@end:
        jsr     CLRCHN
        lda     #2
        jsr     CLOSE
        jmp     finish

; ------------------------------------------------------------------------
; Starts counting: nothing read, nothing wrong.
; ------------------------------------------------------------------------
begin:
        lda     #0
        sta     wrong
        sta     wrong + 1
        sta     place
        sta     place + 1
        lda     #<SEED
        sta     random
        lda     #>SEED
        sta     random + 1
        rts

; ------------------------------------------------------------------------
; Gives TESTDATA's next byte (a shift register of 16 bits). Keeps X, Y.
; ------------------------------------------------------------------------
next_random:
        lsr     random + 1
        ror     random
        bcc     @done
        lda     random + 1
        eor     #TAPS
        sta     random + 1
@done:
        lda     random
        rts

; ------------------------------------------------------------------------
; Compares a byte read with the one it should be.
;
; @param A  the byte
; @return C  set when the file has gone on too long
; ------------------------------------------------------------------------
check:
        sta     got
        jsr     next_random
        cmp     got
        beq     @right
        inc     wrong
        bne     @note
        inc     wrong + 1
@note:
        ldx     noted
        bne     @right
        inc     noted
        sta     note_want
        lda     got
        sta     note_got
        lda     place
        sta     note_place
        lda     place + 1
        sta     note_place + 1
@right:
        inc     place
        bne     @length
        inc     place + 1
@length:
        lda     place
        cmp     #<(DATA_SIZE + 1)
        lda     place + 1
        sbc     #>(DATA_SIZE + 1)
        rts

; ------------------------------------------------------------------------
; Adds the bytes that did not come to those that were wrong.
; ------------------------------------------------------------------------
finish:
        lda     place
        cmp     #<DATA_SIZE
        lda     place + 1
        sbc     #>DATA_SIZE
        bcs     @done                   ; all came (one too many is wrong)
        lda     wrong
        clc
        adc     #<DATA_SIZE
        sta     wrong
        lda     wrong + 1
        adc     #>DATA_SIZE
        sta     wrong + 1
        lda     wrong
        sec
        sbc     place
        sta     wrong
        lda     wrong + 1
        sbc     place + 1
        sta     wrong + 1
@done:
        rts

; ------------------------------------------------------------------------
; Puts a sprite among the text, as the desktop's pointer is.
; ------------------------------------------------------------------------
sprite_on:
        lda     #150
        sta     VIC_SPR0_X
        sta     VIC_SPR0_Y
        lda     #1
        sta     VIC_SPR_ENABLE
        rts

; ------------------------------------------------------------------------
; Writes CHUNK bytes to the drive's memory SENDS times with the table
; under test, reads them back with the KERNAL and shows how many differ.
;
; @param A  the table, low byte (X high byte)
; ------------------------------------------------------------------------
send_test:
        sta     table
        stx     table + 1
        jsr     begin
        lda     #SENDS
        sta     sends
@send:
        ldx     #0
@fill:
        jsr     next_random
        sta     cmd_buf + 6,x
        inx
        cpx     #CHUNK
        bne     @fill
        lda     #'W'
        jsr     memory_head
        lda     #6 + CHUNK
        sta     cmd_len
        jsr     sprite_on
        ldx     #T_COMMAND
        jsr     call
        lda     #0
        sta     VIC_SPR_ENABLE
        lda     #'R'
        jsr     memory_head
        lda     #6
        jsr     kernal_command
        lda     device
        jsr     TALK_
        lda     #SA_DATA + 15
        jsr     TKSA
        ldx     #0
@byte:
        jsr     ACPTR
        cmp     cmd_buf + 6,x
        beq     @same
        inc     wrong
        bne     @same
        inc     wrong + 1
@same:
        inx
        cpx     #CHUNK
        bne     @byte
        jsr     UNTLK
        dec     sends
        bne     @send
        jmp     print_wrong

; ------------------------------------------------------------------------
; Starts a memory command for CHUNK bytes at D_CODE in cmd_buf.
;
; @param A  its letter
; ------------------------------------------------------------------------
memory_head:
        sta     cmd_buf + 2
        lda     #'M'
        sta     cmd_buf
        lda     #'-'
        sta     cmd_buf + 1
        lda     #<D_CODE
        sta     cmd_buf + 3
        lda     #>D_CODE
        sta     cmd_buf + 4
        lda     #CHUNK
        sta     cmd_buf + 5
        rts

; ------------------------------------------------------------------------
; Sends cmd_buf to the command channel with the KERNAL.
;
; @param A  its length
; ------------------------------------------------------------------------
kernal_command:
        sta     cmd_len
        lda     #0
        sta     STATUS
        lda     device
        jsr     LISTN
        lda     #SA_DATA + 15
        jsr     SECOND
        ldx     #0
@byte:
        lda     cmd_buf,x
        jsr     CIOUT
        inx
        cpx     cmd_len
        bne     @byte
        jmp     UNLSN

; ------------------------------------------------------------------------
; Finds out whether the drive runs a 1541's DOS (is_fast), as boot/fast.s.
; ------------------------------------------------------------------------
ask_drive:
        lda     #'R'
        jsr     memory_head
        lda     #<DOS_TEXT
        sta     cmd_buf + 3
        lda     #>DOS_TEXT
        sta     cmd_buf + 4
        lda     #DOS_TEXT_SIZE
        sta     cmd_buf + 5
        lda     #6
        jsr     kernal_command
        lda     device
        jsr     TALK_
        lda     #SA_DATA + 15
        jsr     TKSA
        lda     #1
        sta     is_fast
        ldx     #0
@byte:
        jsr     ACPTR
        eor     dos_text,x
        beq     @same
        cpx     #DOS_71_AT
        bne     @other
        cmp     #DOS_71
        beq     @same
@other:
        lda     #0
        sta     is_fast
@same:
        inx
        cpx     #DOS_TEXT_SIZE
        bne     @byte
        jmp     UNTLK

; ------------------------------------------------------------------------
; Writes the fast loader's drive program into the drive, with the KERNAL.
; ------------------------------------------------------------------------
upload:
        ldx     #0                      ; its file's name, padded
@name:
        lda     #NAME_PAD
        cpx     #NAME_LEN
        bcs     @put
        lda     name,x
@put:
        sta     drive_image + d_name - D_CODE,x
        inx
        cpx     #NAME_SIZE
        bne     @name
        lda     #<drive_image
        sta     ptr
        lda     #>drive_image
        sta     ptr + 1
        lda     #'W'
        jsr     memory_head
@chunk:
        ldy     #CHUNK - 1
@copy:
        lda     (ptr),y
        sta     cmd_buf + 6,y
        dey
        bpl     @copy
        lda     #6 + CHUNK
        jsr     kernal_command
        lda     ptr
        clc
        adc     #CHUNK
        sta     ptr
        bcc     @place
        inc     ptr + 1
@place:
        lda     cmd_buf + 3
        clc
        adc     #CHUNK
        sta     cmd_buf + 3
        bcc     @more
        inc     cmd_buf + 4
@more:
        lda     cmd_buf + 3
        cmp     #<(D_CODE + DRIVE_SIZE)
        lda     cmd_buf + 4
        sbc     #>(D_CODE + DRIVE_SIZE)
        bcc     @chunk
        rts

; ------------------------------------------------------------------------
; Reads TESTDATA with the fast loader's program, its first pair read at
; FAST_FIRST + pair. A block's count is looked at but not gone by: with a
; wrong one the two sides would lose each other.
;
; @return wrong
; ------------------------------------------------------------------------
read_fast:
        jsr     begin
        lda     pair
        asl
        tax
        lda     readers,x
        sta     read_pairs + 1
        lda     readers + 1,x
        sta     read_pairs + 2

        lda     #'E'
        jsr     memory_head
        lda     #5
        jsr     kernal_command
        KEEP_LINES f_ready, f_busy, fix_value - 1, at
        sta     CIA2_PRA
        KEEP_SCROLL scroll
        jsr     clear_timeout
@hello:
        LINES_LOW
        asl
        bpl     @started
        jsr     tick
        bcc     @hello
        bcs     @lost
@started:
        lda     #DATA_BLOCKS
        sta     block
@block:
        jsr     ask_block
        bcs     @lost
        cmp     #254
        beq     @count_right
        inc     wrong
@count_right:
        lda     #254
        sta     at
@byte:
        jsr     fast_byte
        bcs     @lost
        jsr     check
        dec     at
        bne     @byte
        cli
        dec     block
        bne     @block
        jsr     ask_block               ; the end: a count of 0
@lost:
        lda     f_ready
        sta     CIA2_PRA
        cli
        jmp     finish

; ------------------------------------------------------------------------
; Tells the drive to go on, and reads a block's count. Interrupts are off
; from here on.
;
; @return A  it; C set when the drive does not answer
; ------------------------------------------------------------------------
ask_block:
        jsr     clear_timeout
@asked:
        LINES_HIGH
        asl
        bmi     @ready
        jsr     tick
        bcc     @asked
        rts
@ready:
        sei
        lda     f_ready
        sta     CIA2_PRA
        jsr     clear_timeout
@heard:
        LINES_LOW
        asl
        bpl     @held
        jsr     tick
        bcc     @heard
        rts
@held:
        lda     f_busy
        sta     CIA2_PRA
        ; fall through

; ------------------------------------------------------------------------
; Reads a byte from the drive program.
;
; @return A  it; C set when none came
; ------------------------------------------------------------------------
fast_byte:
        jsr     clear_timeout
@wait:
        LINES_HIGH
        asl
        bmi     fast_line
        jsr     tick
        bcc     @wait
        rts
fast_line:
        CHECK_LINE scroll
        bcs     fast_line
        ldx     f_ready
        ldy     f_busy
read_pairs:
        jsr     $FFFF
        eor     fix_value
        clc
        rts

        ; A reader for each FIRST_PAIR.
r_10:    TRY_PAIRS 10
        rts
r_11:    TRY_PAIRS 11
        rts
r_12:    TRY_PAIRS 12
        rts
r_13:    TRY_PAIRS 13
        rts
r_14:    TRY_PAIRS 14
        rts
r_15:    TRY_PAIRS 15
        rts
r_16:    TRY_PAIRS 16
        rts
r_17:    TRY_PAIRS 17
        rts
        .assert FAST_FIRST = 10 && FAST_COUNT = 8, error, "readers has 10 to 17"

clear_timeout:
        lda     #0
        sta     timeout
        sta     timeout + 1
        rts

; ------------------------------------------------------------------------
; Counts a look that saw nothing.
;
; @return C  set after 65536 (some 3 seconds)
; ------------------------------------------------------------------------
tick:
        inc     timeout
        bne     @more
        inc     timeout + 1
        bne     @more
        sec
        rts
@more:
        clc
        rts

; ------------------------------------------------------------------------
; Shows a text (its address in A and Y), wrong, number, or A as two
; digits.
; ------------------------------------------------------------------------
print:
        sta     text
        sty     text + 1
        ldy     #0
@char:
        lda     (text),y
        beq     @done
        jsr     CHROUT
        iny
        bne     @char
@done:
        rts

print_wrong:
        lda     #' '
        jsr     CHROUT
        lda     wrong
        sta     number
        lda     wrong + 1
        sta     number + 1
        ; fall through

print_number:
        ldx     #0
        stx     shown
@digit:
        ldy     #'0'
@take:
        lda     number
        cmp     tens_low,x
        lda     number + 1
        sbc     tens_high,x
        bcc     @show
        sta     number + 1              ; (the low byte's borrow is in it)
        lda     number
        sec
        sbc     tens_low,x
        sta     number
        iny
        bne     @take                   ; always
@show:
        tya
        cpx     #4
        beq     @put                    ; the last is always shown
        cmp     #'0'
        bne     @put
        ldy     shown
        beq     @next
@put:
        inc     shown
        jsr     CHROUT
@next:
        inx
        cpx     #5
        bne     @digit
        rts

print_hex:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr     @digit
        pla
        and     #%00001111
@digit:
        tax
        lda     hex,x
        jmp     CHROUT

        .segment "RODATA"

readers:
        .word   r_10, r_11, r_12, r_13, r_14, r_15, r_16, r_17

tens_low:   .byte <10000, <1000, <100, <10, <1
tens_high:  .byte >10000, >1000, >100, >10, >1
hex:        .byte "0123456789ABCDEF"
dos_text:   .byte "154", '1' | $80
name:       .byte "TESTDATA"
NAME_LEN = * - name
t_title:    .byte CLEAR, "SIXTYFOUR/64 BUS TEST 1", RETURN
            .byte "WRONG BYTES; 0 IS GOOD. TAKES MINUTES.", RETURN, RETURN
            .byte "DRIVE ", 0
t_other:    .byte ", ", 0
t_1541:     .byte "1541 DOS, ", 0
t_pal:      .byte "PAL", RETURN, 0
t_ntsc:     .byte "NTSC", RETURN, 0
t_read:     .byte RETURN, "READING ", .sprintf("%d", DATA_SIZE), " BYTES, 3 TIMES", 0
t_kernal:   .byte RETURN, " KERNAL:", 0
t_beta:     .byte RETURN, " BETA 1:", 0
t_new:      .byte RETURN, " FIXED: ", 0
t_first:    .byte RETURN, "  FIRST: BYTE ", 0
t_was:      .byte " WAS ", 0
t_not:      .byte ", NOT ", 0
t_send:     .byte RETURN, RETURN, "SENDING ", .sprintf("%d", SENDS * CHUNK), " BYTES", 0
t_fast:     .byte RETURN, RETURN, "FAST, FROM TIMING 10 TO 17", RETURN, " ", 0
t_done:     .byte RETURN, RETURN, "DONE. PLEASE SEND A PHOTO OF THIS.", RETURN, 0

        .segment "CODE"
        .include "beta/fastdrive.inc"
