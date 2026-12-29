; Unit test of the agenda (apps/agenda.s, assembled in whole), run under
; sim65 on the real allocator: every day from 1901 to 2099, one after the
; other and back, its weekday against the PC's calendar; which days
; entries are on, once, every week, month and year, and in what order a
; day lists them; files that are read, are not there, are no agenda or
; have a line that is not right; entries added, changed and deleted as the
; dialogs give them, with what is typed wrong refused; what is saved; and
; that an agenda that was not read is not changed.
;
; The desktop's entries do nothing, but for error_box (counted, its text
; kept), message_box (answers t_answer) and dialog_run (t_typed runs, a
; routine that types, and the dialog ends with CM_OK; 0: CM_CANCEL).
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../tests/memtable memory kext zp

        .include "../apps/agenda.s"

        .export _main
        .import _exit
        .import mem_table, mem_init

HEAP            = 4096
T_OWNER         = 20

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table and
        .res    $0800 - MAIN_ROOM ; its shared bytes

        .segment "ZEROPAGE"
t_to:       .res 2

        .segment "RODATA"

.macro LINE string
        .byte   string, KEY_RETURN
.endmacro

t_good:     LINE "64:AGENDA 1"
            LINE "2026-12-29"
            LINE "1978-12-29 --:-- Y Anna"
            LINE "2026-12-29 10:30 - Dentist"
            LINE "2026-12-01 09:00 W Bins"
            LINE "2026-10-31 23:59 M Rent"
            LINE "2024-02-29 --:-- Y Leap"
T_GOOD      = * - t_good
            LINE "2027-01-30 00:00 - Six"       ; put in by the test
T_MORE      = * - t_good

t_no_mark:  LINE "64:CALC64 1"
            LINE "2026-12-29"
T_NO_MARK   = * - t_no_mark
; Its entries out of order, two of them at the same time; then a line that
; is not right, the 13th.
t_order:    LINE "64:AGENDA 1"
            LINE "2027-06-01"
            LINE "2027-06-01 09:30 - L"
            LINE "2027-06-01 08:30 - Early"
            LINE "2027-06-01 08:30 - Q"
            LINE "2027-06-01 08:15 - B"
            LINE "2027-06-01 --:-- - N"
T_ORDER     = * - t_order
            .repeat 5
            LINE "2027-06-01 --:-- - x"
            .endrepeat
            LINE "2027-06-01"
T_LINES     = * - t_order
        .assert T_LINES < 256, error
; A line that is not right after two that are, from t_bad on.
t_head:     LINE "64:AGENDA 1"
            LINE "2026-12-29"
            LINE "2026-12-29 10:30 - Dentist"
T_HEAD      = * - t_head
.macro BAD string
        .local  start, end
start:  .byte   end - start - 1, string, KEY_RETURN
end:
.endmacro
t_bad:      BAD "2026-02-29 10:30 - No such day"
            BAD "2026-13-01 10:30 - No such month"
            BAD "1900-01-01 10:30 - Too early"
            BAD "2100-01-01 10:30 - Too late"
            BAD "2026-00-01 10:30 - Month 0"
            BAD "2026-01-00 10:30 - Day 0"
            BAD "2026-12-29 24:00 - Hour"
            BAD "2026-12-29 10:60 - Minute"
            BAD "2026-12-29 --:-0 - No time"
            BAD "2026-12-29 10:30 X Repeat"
            BAD "2026-12-29 10:30 - "
            BAD "2026-12-29 10:30 - 1234567890123456789012345678901"
            BAD "2026-12-29 10:30 -Dentist"
            BAD "2026/12/29 10:30 - Dentist"
            BAD ""
            BAD "short"
            .byte $FF

        .segment "BSS"

t_check:    .res 1
t_errors:   .res 1
t_said:     .res 2
t_asked:    .res 1
t_answer:   .res 1
t_typed:    .res 2              ; high byte 0: cancelled
t_runs:     .res 1
t_day:      .res 1              ; the weekday to come
t_days:     .res 3
t_file:     .res 512            ; what is to be read
t_length:   .res 2
t_heap:     .res HEAP

        .segment "CODE"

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

; The weekday of a date.
.macro WEEKDAY yy, mm, dd, value
        lda     #yy - 1900
        ldx     #mm
        ldy     #dd
        jsr     weekday
        sta     t_day
        EXPECT  t_day, value
.endmacro

; Reads a file: its text and length.
.macro FILE text, size
        lda     #<text
        ldx     #>text
        ldy     #size
        jsr     t_put_file
        jsr     t_read
.endmacro

.macro CHOOSE yy, mm, dd
        lda     #yy - 1900
        sta     year
        lda     #mm
        sta     month_no
        lda     #dd
        sta     day
        jsr     refresh
.endmacro

; The place in the list has an entry whose text starts with a letter.
.macro LISTED place, letter
        ldx     #place
        jsr     t_letter
        sta     t_day
        EXPECT  t_day, letter
.endmacro

.macro TYPES routine
        lda     #<routine
        sta     t_typed
        lda     #>routine
        sta     t_typed + 1
.endmacro

; Types a text into an input line.
.macro TYPE line, string
        .local  text, size, char, done
        .segment "RODATA"
text:   .byte   string
size    = * - text
        .segment "CODE"
        ldx     #size
        stx     line + IL_LEN
char:   dex
        bmi     done
        lda     text,x
        sta     line + IL_DATA,x
        jmp     char
done:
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
        sta     new_list
        POKE_JMP error_box, t_box
        POKE_JMP message_box, t_message
        POKE_JMP dialog_run, t_dialog
        lda     #T_OWNER
        sta     owner

        ; ---- Dates, by the PC's calendar (0 Monday).
        WEEKDAY 1901, 1, 1, 1
        WEEKDAY 1978, 12, 29, 4
        WEEKDAY 2000, 2, 29, 1
        WEEKDAY 2000, 3, 1, 2
        WEEKDAY 2026, 12, 29, 1
        WEEKDAY 2099, 12, 31, 3

        ; Every day from the first to the last: each a weekday on.
        CHOOSE  1901, 1, 1
        lda     #1
        sta     t_day
        inc     t_check
@day:
        lda     year
        ldx     month_no
        ldy     day
        jsr     weekday
        cmp     t_day
        beq     :+
        jmp     t_fail
:       inc     t_days
        bne     :+
        inc     t_days + 1
        bne     :+
        inc     t_days + 2
:       ldx     t_day
        inx
        cpx     #7
        bcc     :+
        ldx     #0
:       stx     t_day
        lda     day
        pha
        jsr     day_forth
        pla
        cmp     day
        bne     @day
        ; It stays at the last, 2099-12-31; 72,684 days ($011BEC).
        EXPECT  year, 199
        EXPECT  month_no, 12
        EXPECT  day, 31
        EXPECT  t_days, $EC
        EXPECT  t_days + 1, $1B
        EXPECT  t_days + 2, $01
        jsr     week_forth
        jsr     month_forth
        EXPECT  year, 199
        EXPECT  month_no, 12
        EXPECT  day, 31

        ; And back, by weeks: 10,383 of them end on the 1st's weekday.
@back:
        lda     day
        pha
        lda     month_no
        pha
        jsr     week_back
        pla
        eor     month_no
        sta     t_day
        pla
        eor     day
        ora     t_day
        bne     @back
        EXPECT  year, 1
        EXPECT  month_no, 1
        EXPECT  day, 3                  ; a Thursday, as the last day
        jsr     month_back
        EXPECT  year, 1
        EXPECT  day, 3

        ; A month on or back: the same day, or the month's last.
        CHOOSE  2028, 1, 31
        jsr     month_forth
        EXPECT  month_no, 2
        EXPECT  day, 29
        jsr     month_back
        EXPECT  day, 29
        CHOOSE  2027, 3, 31
        jsr     month_back
        EXPECT  day, 28

        ; ---- Nothing is read yet: no change.
        jsr     add_entry
        EXPECT  t_errors, 1
        EXPECT  t_runs, 0
        lda     #1
        sta     window + D_NAMED        ; the window's part
        lda     #0
        sta     t_errors

        ; ---- A file: its day, and the days its entries are on.
        FILE    t_good, T_GOOD
        EXPECT  t_said, 0
        EXPECT  length, T_GOOD
        EXPECT  year, 126
        EXPECT  month_no, 12
        EXPECT  day, 29
        EXPECT  end_day, 31
        EXPECT  first_at, 1
        EXPECT  marks + 1, 1            ; every Tuesday
        EXPECT  marks + 2, 0
        EXPECT  marks + 8, 1
        EXPECT  marks + 22, 1
        EXPECT  marks + 29, 1
        EXPECT  marks + 30, 0
        EXPECT  marks + 31, 1           ; the rent
        EXPECT  count, 3                ; by time, the one without last
        LISTED  0, 'B'
        LISTED  1, 'D'
        LISTED  2, 'A'
        EXPECT  changed, 0
        EXPECT  is_new, 0

        ; Before they begin, and later on.
        CHOOSE  2026, 11, 30            ; no 31st in November
        EXPECT  count, 0
        EXPECT  marks + 24, 0
        CHOOSE  2026, 10, 31
        EXPECT  count, 1
        CHOOSE  2026, 9, 30
        EXPECT  count, 0
        CHOOSE  2027, 2, 28             ; no 29th
        EXPECT  count, 0
        EXPECT  marks + 2, 1
        EXPECT  marks + 23, 1
        CHOOSE  2028, 2, 29             ; a Tuesday too
        EXPECT  count, 2
        LISTED  0, 'B'
        LISTED  1, 'L'
        CHOOSE  2024, 2, 29
        EXPECT  count, 1
        CHOOSE  1978, 12, 29
        EXPECT  count, 1
        CHOOSE  1977, 12, 29
        EXPECT  count, 0
        CHOOSE  2027, 12, 29            ; Anna, but not the dentist
        EXPECT  count, 1
        LISTED  0, 'A'

        ; To another day of the month, without a look at a day that has
        ; none.
        jsr     day_forth
        EXPECT  count, 0
        jsr     day_forth
        EXPECT  count, 1
        LISTED  0, 'R'

        ; ---- Files that are not right: nothing is kept.
        FILE    t_no_mark, T_NO_MARK
        jsr     t_refused
        EXPECT  t_said, <no_agenda_text
        FILE    t_good, 0
        jsr     t_refused
        EXPECT  t_said, <no_agenda_text
        FILE    t_good, HEAD - 2
        jsr     t_refused
        FILE    t_good, HEAD            ; no entries: right
        EXPECT  t_said + 1, 0
        EXPECT  length, HEAD
        EXPECT  count, 0

        lda     #<t_bad
        sta     t_to
        lda     #>t_bad
        sta     t_to + 1
@bad:
        jsr     t_bad_line
        bcs     @no_bad
        jsr     t_refused
        EXPECT  t_said, <wrong_line
        EXPECT  line_digits, '0'
        EXPECT  line_digits + 1, '0'
        EXPECT  line_digits + 2, '4'
        lda     t_check                 ; (one number for all of them)
        sec
        sbc     #7
        sta     t_check
        jmp     @bad
@no_bad:

        ; Without its last RETURN: it gets one.
        FILE    t_good, T_GOOD - 1
        EXPECT  t_said + 1, 0
        EXPECT  length, T_GOOD
        jsr     t_same
        inc     t_check
        lda     t_day
        beq     :+
        jmp     t_fail
:
        ; In the order of the times; at the same time as in the file. A row
        ; of the list has the time, or room for it.
        FILE    t_order, T_ORDER
        EXPECT  count, 5
        LISTED  0, 'B'
        LISTED  1, 'E'
        LISTED  2, 'Q'
        LISTED  3, 'L'
        LISTED  4, 'N'
        ldx     #1
        jsr     t_row
        EXPECT  buf_code, 0
        EXPECT  buf_code + 1, '0' | REVERSED
        EXPECT  buf_code + 3, ':' | REVERSED
        EXPECT  buf_code + 5, '0' | REVERSED
        EXPECT  buf_code + 6, 0
        EXPECT  buf_code + 7, 'E' | REVERSED
        EXPECT  buf_code + 11, 'y' | REVERSED
        EXPECT  buf_code + 12, 0
        ldx     #4
        jsr     t_row
        EXPECT  buf_code + 1, 0
        EXPECT  buf_code + 5, 0
        EXPECT  buf_code + 7, 'N' | REVERSED
        FILE    t_order, T_LINES
        jsr     t_refused
        EXPECT  line_digits, '0'
        EXPECT  line_digits + 1, '1'
        EXPECT  line_digits + 2, '3'

        ; Longer than there is room for, and a drive that fails: nothing
        ; is kept; what the drive did the window says.
        lda     #IO_TOO_LONG
        jsr     t_read_error
        EXPECT  t_said, <no_whole
        EXPECT  block + 1, 0
        lda     #IO_DRIVE
        jsr     t_read_error
        EXPECT  t_said + 1, 0
        EXPECT  block + 1, 0
        EXPECT  file + RQ_ERROR, IO_DRIVE

        ; Not there: a new one, which the window takes as read.
        lda     #IO_NO_FILE
        jsr     t_read_error
        EXPECT  t_said + 1, 0
        EXPECT  file + RQ_ERROR, IO_OK
        EXPECT  is_new, 1
        EXPECT  length, HEAD
        EXPECT  changed, 0
        jsr     hold
        ldy     #0
        lda     (r2),y
        sta     t_day
        EXPECT  t_day, '6'
        ldy     #HEAD_DATE - 1
        lda     (r2),y
        sta     t_day
        EXPECT  t_day, KEY_RETURN
        ldy     #HEAD - 1
        lda     (r2),y
        sta     t_day
        EXPECT  t_day, KEY_RETURN
        jsr     let_go

        ; Read again: a new one without changes, or one that was not
        ; read; the command goes on to the window. Else it is taken.
        jsr     t_again
        EXPECT  event + EVENT_COMMAND, CM_DOCUMENT
        lda     #1
        sta     changed
        jsr     t_again
        EXPECT  event + EVENT_COMMAND, CM_AGAIN
        lda     #0
        sta     changed
        sta     is_new
        jsr     t_again
        EXPECT  event + EVENT_COMMAND, CM_AGAIN
        dec     window + D_NAMED
        jsr     t_again
        EXPECT  event + EVENT_COMMAND, CM_DOCUMENT
        lda     #1
        sta     busy
        jsr     t_again
        EXPECT  event + EVENT_COMMAND, CM_AGAIN
        dec     busy
        inc     window + D_NAMED

        ; Go to: a date that is none is asked for again.
        lda     #0
        sta     t_runs
        sta     t_errors
        sta     t_typed + 1
        CHOOSE  2027, 1, 30
        jsr     go_to                   ; cancelled
        EXPECT  day, 30
        TYPES   t_place
        jsr     go_to
        EXPECT  t_runs, 2
        EXPECT  t_errors, 1
        EXPECT  year, 133
        EXPECT  month_no, 8
        EXPECT  day, 9
        lda     #0
        sta     t_runs
        sta     t_errors

        ; ---- An entry added: what is typed wrong is said, and asked for
        ; again.
        FILE    t_good, T_GOOD
        CHOOSE  2027, 1, 30
        TYPES   t_six
        jsr     add_entry
        EXPECT  t_errors, 5
        EXPECT  t_runs, 6
        jsr     t_locked
        EXPECT  t_day, 0
        EXPECT  changed, 1
        EXPECT  length, T_MORE
        jsr     t_same
        inc     t_check
        lda     t_day
        beq     :+
        jmp     t_fail
:       EXPECT  count, 1
        LISTED  0, 'S'
        EXPECT  hours, 0

        ; Cancelled: nothing.
        lda     #0
        sta     t_typed + 1
        jsr     add_entry
        EXPECT  length, T_MORE

        ; Changed: the dialog has what it was; on another day after it.
        lda     #0
        sta     list + LB_FOCUSED
        TYPES   t_later
        jsr     change_entry
        EXPECT  t_errors, 5
        EXPECT  count, 0
        EXPECT  length, T_MORE + 1
        EXPECT  day, 30
        jsr     day_forth
        EXPECT  count, 2                ; the rent, and by time before it
        LISTED  0, 'S'
        EXPECT  hours, 9
        EXPECT  minutes, 5

        ; Deleted: not at No; at Yes, and the others are as they were.
        lda     #CM_NO
        sta     t_answer
        jsr     remove_entry
        EXPECT  t_asked, 1
        EXPECT  length, T_MORE + 1
        lda     #CM_YES
        sta     t_answer
        jsr     remove_entry
        EXPECT  length, T_GOOD
        EXPECT  count, 1
        lda     #T_GOOD
        sta     t_length
        jsr     t_same
        inc     t_check
        lda     t_day
        beq     :+
        jmp     t_fail
:
        ; One from the middle, which comes back.
        CHOOSE  2026, 12, 8
        EXPECT  count, 1
        jsr     remove_entry
        EXPECT  t_said, <remove_all_ask
        EXPECT  length, T_GOOD - 24
        EXPECT  marks + 1, 0
        EXPECT  marks + 29, 1
        EXPECT  marks + 31, 1

        ; ---- Saved: the text as it is, but for the day to open on, and
        ; not unlocked while it is written.
        CHOOSE  2031, 4, 5
        jsr     write_agenda
        lda     #IO_WRITE
        sta     busy
        jsr     refresh
        EXPECT  pinned, 1
        jsr     t_locked
        EXPECT  t_day, BF_LOCKED
        EXPECT  file + RQ_LENGTH, T_GOOD - 24
        lda     file + RQ_DATA
        sta     t_to
        lda     file + RQ_DATA + 1
        sta     t_to + 1
        ldy     #HEAD_DATE + 3
        lda     (t_to),y
        sta     t_day
        EXPECT  t_day, '1'
        ldy     #HEAD_DATE + 6
        lda     (t_to),y
        sta     t_day
        EXPECT  t_day, '4'
        ldy     #HEAD_DATE + 9
        lda     (t_to),y
        sta     t_day
        EXPECT  t_day, '5'
        jsr     add_entry               ; not meanwhile
        EXPECT  t_runs, 7
        lda     #IO_OK
        sta     file + RQ_ERROR
        jsr     file_done
        lda     #0
        sta     busy
        EXPECT  pinned, 0
        jsr     t_locked
        EXPECT  t_day, 0

        ; ---- The keys: RETURN adds from the month, and from the list when
        ; it is empty, else it changes; DEL deletes from the list alone.
        lda     #0
        sta     t_typed + 1
        sta     t_asked
        sta     list + V_STATE
        sta     list + LB_FOCUSED
        CHOOSE  2026, 12, 29
        jsr     key_return
        EXPECT  changing, 0
        jsr     key_delete
        EXPECT  t_asked, 0
        lda     #SF_FOCUSED
        sta     list + V_STATE
        lda     #CM_NO
        sta     t_answer
        jsr     key_delete
        EXPECT  t_asked, 1
        jsr     key_return
        inc     t_check
        lda     changing
        bne     :+
        jmp     t_fail
:       EXPECT  date_input + IL_DATA, '2'
        EXPECT  date_input + IL_DATA + 9, '9'
        CHOOSE  2026, 12, 30
        jsr     key_return
        EXPECT  changing, 0

        ; A year of the last century, as it is written.
        CHOOSE  1978, 12, 29
        jsr     key_return              ; (Anna, once a year)
        lda     #<t_file
        sta     r3
        lda     #>t_file
        sta     r3 + 1
        jsr     write_date
        EXPECT  t_file, '1'
        EXPECT  t_file + 1, '9'
        EXPECT  t_file + 2, '7'
        EXPECT  t_file + 3, '8'

        ; ---- A full day, and no memory: said, and all stays.
        CHOOSE  2026, 12, 29
        lda     #LIST_MAX
        sta     count
        jsr     add_entry
        EXPECT  t_errors, 6
        EXPECT  t_said, <day_full
        jsr     t_fill
        CHOOSE  2027, 5, 5
        TYPES   t_plain
        jsr     add_entry
        EXPECT  t_errors, 7
        EXPECT  t_said, <no_memory
        EXPECT  length, T_GOOD - 24

        lda     #0
        tax
        jmp     _exit
t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; ---- What is typed, by how often the dialog ran.
t_six:
        lda     t_runs
        cmp     #1
        bne     :+
        TYPE    date_input, "2027-01-32"
        rts
:       cmp     #2
        bne     :+
        TYPE    date_input, "2027-1-30"
        rts
:       cmp     #3
        bne     :+
        TYPE    date_input, "2027-01-30"
        TYPE    text_input, "Six"
        TYPE    time_input, "24:00"
        rts
:       cmp     #4
        bne     :+
        TYPE    time_input, "900"
        rts
:       cmp     #5
        bne     :+
        TYPE    time_input, "0:00"
        lda     #0
        sta     text_input + IL_LEN
        rts
:       TYPE    text_input, "Six"
        rts

t_place:
        lda     t_runs
        cmp     #1
        bne     :+
        TYPE    day_input, "2033-02-29"
        rts
:       TYPE    day_input, "2033-08-09"
        rts

t_later:                                ; it has the entry
        EXPECT  text_input + IL_LEN, 3
        EXPECT  text_input + IL_DATA, 'S'
        EXPECT  time_input + IL_LEN, 5
        EXPECT  date_input + IL_DATA + 9, '0'
        EXPECT  often + CL_VALUE, 0
        TYPE    date_input, "2027-01-31"
        TYPE    time_input, "9:05"
        TYPE    text_input, "Sixt"
        rts

t_plain:
        TYPE    text_input, "123456789012345678901234567890"
        rts

; Row X of the list drawn, reversed, the buffer 0 before it.
t_row:
        ldy     #39
        lda     #0
@cell:
        sta     buf_code,y
        dey
        bpl     @cell
        lda     #1
        sta     buf_at
        txa
        clc
        adc     #<empty
        sta     r0
        lda     #>empty
        adc     #0
        sta     r0 + 1
        lda     #REVERSED
        jmp     draw_entry

; File, Read again.
t_again:
        lda     #CM_AGAIN
        sta     event + EVENT_COMMAND
        jmp     read_again

; t_day: whether the text is locked, BF_LOCKED or 0.
t_locked:
        lda     block                   ; (a handle: its master pointer)
        sta     t_to
        lda     block + 1
        sta     t_to + 1
        ldy     #0
        lda     (t_to),y
        sec
        sbc     #4                      ; the flags, before the data
        pha
        iny
        lda     (t_to),y
        sbc     #0
        sta     t_to + 1
        pla
        sta     t_to
        dey
        lda     (t_to),y
        and     #BF_LOCKED
        sta     t_day
        rts

; ---- The desktop's stand-ins.
t_box:
        inc     t_errors
        sta     t_said
        stx     t_said + 1
        sec
        rts

t_message:
        inc     t_asked
        lda     r1
        sta     t_said
        lda     t_answer
        rts

t_dialog:
        lda     t_typed + 1
        beq     @cancel
        inc     t_runs
        lda     #>(@typed - 1)
        pha
        lda     #<(@typed - 1)
        pha
        jmp     (t_typed)
@typed:
        lda     #CM_OK
        rts
@cancel:
        lda     #CM_CANCEL
        rts

; ---- The kernel's: a file read, in the block the agenda gives.
t_put_file:                             ; A/X its text, Y its length
        sta     t_to
        stx     t_to + 1
        sty     t_length
        ldy     #0
@char:
        lda     (t_to),y
        sta     t_file,y
        iny
        bne     @char
        rts

t_read:
        lda     #IO_OK
t_read_error:
        pha
        jsr     read_agenda
        bcc     :+
        jmp     t_fail
:       lda     #IO_READ
        sta     busy
        jsr     refresh                 ; drawn meanwhile
        lda     file + RQ_DATA
        sta     t_to
        lda     file + RQ_DATA + 1
        sta     t_to + 1
        ldy     t_length
        beq     @all
@char:
        dey
        lda     t_file,y
        sta     (t_to),y
        tya
        bne     @char
@all:
        lda     t_length
        sta     file + RQ_ACTUAL
        lda     #0
        sta     file + RQ_ACTUAL + 1
        pla
        sta     file + RQ_ERROR
        jsr     file_done
        sta     t_said
        stx     t_said + 1
        lda     #0
        sta     busy
        txa
        bne     :+
        sta     t_said
:       rts

; Nothing is kept of the file, and it is said why.
t_refused:
        EXPECT  block + 1, 0
        EXPECT  length, 0
        inc     t_check
        lda     t_said + 1
        bne     :+
        jmp     t_fail
:       rts

; Reads the next of t_bad after t_head; C set after the last.
t_bad_line:
        ldy     #0
        lda     (t_to),y
        cmp     #$FF
        beq     @none
        tax
        ldy     #T_HEAD - 1
@head:
        lda     t_head,y
        sta     t_file,y
        dey
        bpl     @head
        ldy     #0
@char:
        iny
        lda     (t_to),y
        sta     t_file + T_HEAD - 1,y
        dex
        bne     @char
        tya
        pha
        clc
        adc     #T_HEAD
        sta     t_length
        pla
        sec
        adc     t_to
        pha
        lda     t_to + 1
        adc     #0
        pha
        jsr     t_read
        pla
        sta     t_to + 1
        pla
        sta     t_to
        clc
@none:
        rts

; t_day 0 when the agenda is t_good's first bytes, as many as it is long.
t_same:
        lda     #1
        sta     t_day
        jsr     hold
        ldy     #0
@char:
        lda     (r2),y
        cmp     t_good,y
        bne     @done
        iny
        cpy     length
        bne     @char
        lda     #0
        sta     t_day
@done:
        jmp     let_go

t_letter:                               ; A the first of the text at place X
        lda     off_lo,x
        pha
        lda     off_hi,x
        pha
        jsr     hold
        pla
        tax
        pla
        jsr     to_offset
        ldy     #E_TEXT
        lda     (r3),y
        pha
        jsr     let_go
        pla
        rts

; Takes all the memory there is.
t_fill:
        lda     #0
        ldx     #1
        ldy     #T_OWNER
        jsr     mem_new_block
        bcc     t_fill
@small:
        lda     #8
        ldx     #0
        ldy     #T_OWNER
        jsr     mem_new_block
        bcc     @small
        rts
