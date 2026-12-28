; Unit test of CALC64 reading and writing its file a part at a time
; (apps/calc64.s, assembled in whole), run under sim65 on the real
; allocator: a sheet read in parts, its lines cut anywhere; the same
; sheet written in parts of whole lines, which must give the file read;
; what the window does and does not while its file is busy; a save before
; the window closes; parts that fail; a file that is not there, is no
; sheet, is empty, ends without a RETURN or has a line too long; a part
; written that is full to the byte; RUN/STOP; a box that waits for the
; window's focus; the File menu's commands, with the file dialog.
;
; The desktop's jump table is a stand-in, every entry doing nothing but
; error_box (counted), message_box (answers t_answer), send_message (the
; command kept, and given to the window by t_run), command_enabled (never),
; enable_command and disable_command (counted) and lib_find (DECIMAL's
; entries for both libraries; the file dialog is t_dialog, which gives
; t_dialog_name on drive 9, or is cancelled). read_file
; and write_file play the kernel: a part of the file t_src (T_PART bytes
; at most) is read from where the block's place says, or written after
; what was written before, the place moved on past a part that has more
; after it; part t_fail_at fails with t_error. io_cancel is counted. The
; window is told of each part by t_run (CM_IO_DONE).
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../libraries/decimal ../tests/memtable memory kext zp document

        .include "../apps/calc64.s"
        .include "calc64_bands.inc"
        .include "docwindow_env.inc"

        .export _main
        .import _exit
        .import entries
        .import mem_table, mem_init

HEAP            = 6144
T_OWNER         = 20
T_PART          = 100           ; the bytes a part read has at most
T_ROWS          = 4             ; the file's rows of numbers: one band,
T_COLS          = 26            ; of more than 256 bytes
T_OUT           = 1024          ; room for what is written

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "ZEROPAGE"

t_from:     .res 2
t_to:       .res 2

        .segment "RODATA"

; The file: its first line, T_ROWS rows of numbers, a formula and a text.
; Its lines are in the records' order, as CALC64 writes them.
t_file:     .byte "64:CALC64 1", KEY_RETURN
            .repeat T_ROWS, row
            .repeat T_COLS, col
            .byte   .sprintf("%c%d %d", 'A' + col, row + 1, 10 * (row + 1) + col), KEY_RETURN
            .endrepeat
            .endrepeat
            .byte   .sprintf("A%d =A1+B1", T_ROWS + 1), KEY_RETURN
            .byte   .sprintf("B%d COSTS", T_ROWS + 1), KEY_RETURN
T_FILE      = * - t_file
            .assert T_FILE > 2 * 255 && T_FILE <= 3 * 255 - 2 * 10, error, "the file is written in three parts"

; No sheet: a text, longer than a part.
t_other:    .repeat 12, line
            .byte   .sprintf("A%d 5", line + 1), KEY_RETURN
            .endrepeat
            .res    80, 'X'
T_OTHER     = * - t_other
            .assert T_OTHER > T_PART, error

; A sheet whose last line has no RETURN, and what is written of it.
t_tail:     .byte "64:CALC64 1", KEY_RETURN, "A1 5"
T_TAIL      = * - t_tail
t_tail_out: .byte "64:CALC64 1", KEY_RETURN, "A1 5", KEY_RETURN
T_TAIL_OUT  = * - t_tail_out
t_name:     .byte "SHEET", 0
T_NAME      = * - t_name
t_dialog_name: .byte "NEW", 0
T_DIALOG_NAME = * - t_dialog_name

; A sheet with a line longer than a line may be, and what is written of
; it: the line cut to what is read of a cell's text (one more than may be
; typed, for a ' before it).
t_long:     .byte "64:CALC64 1", KEY_RETURN, "A1 "
            .res  60, 'X'
            .byte KEY_RETURN, "B1 7", KEY_RETURN
T_LONG      = * - t_long
t_long_out: .byte "64:CALC64 1", KEY_RETURN, "A1 "
            .res  EDIT_MAX + 1, 'X'
            .byte KEY_RETURN, "B1 7", KEY_RETURN
T_LONG_OUT  = * - t_long_out

; A sheet whose first 40 lines make 256 bytes with the first line: a part
; holds 255 at most, so the 40th is in the second.
t_exact:    .byte "64:CALC64 1", KEY_RETURN
            .byte "A1 1000", KEY_RETURN, "B1 1000", KEY_RETURN
            .repeat 24, col
            .byte   .sprintf("%c1 %d", 'C' + col, 10 + col), KEY_RETURN
            .endrepeat
            .repeat 14, col
            .byte   .sprintf("%c2 %d", 'A' + col, 50 + col), KEY_RETURN
            .endrepeat
            .assert * - t_exact = 256, error, "t_exact's first 40 lines"
            .byte "O2 99", KEY_RETURN
T_EXACT     = * - t_exact

        .segment "BSS"

t_check:    .res 1
t_errors:   .res 1              ; the boxes shown,
t_said:     .res 2              ; and what the last one said
t_asked:    .res 1              ; times message_box asked
t_answer:   .res 1              ; and what it answers
t_parts:    .res 1              ; the parts read or written
t_fail_at:  .res 1              ; the part that fails (from 1), or 0
t_error:    .res 1              ; and its error
t_slow:     .res 1              ; not 0: a part is not done at the call
t_bad:      .res 1              ; parts written elsewhere, empty or too long
t_cancels:  .res 1              ; times the file was let go
t_sent:     .res 1              ; the command sent to the window, or 0
t_sends:    .res 1              ; how many were
t_command:  .res 1              ; the last one given to it
t_dialogs:  .res 1              ; times the file dialog was run
t_enabled:  .res 1              ; commands enabled,
t_disabled: .res 1              ; and disabled; the last of them
t_dialog_no: .res 1             ; not 0: the file dialog is cancelled
t_changed:  .res 1
t_carry:    .res 1              ; what a call's C was
t_src:      .res 2              ; the file read, or looked for,
t_len:      .res 2              ; and its length
t_out_len:  .res 2              ; the bytes written
t_last      = t_out_len + 1
t_title:    .res 2              ; what the file dialog was given: its title,
t_listed:   .res 1              ; the files to list,
t_first_drive: .res 1           ; the drive,
t_first:    .res 1              ; and the name's first two characters
t_second:   .res 1
t_question: .res 3              ; message_box's text, and its buttons
t_lock:     .res 1              ; t_locked's
t_events:   .res 1              ; events the window's own class got
t_out:      .res T_OUT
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

; Fails if it does.
.macro DIFFER address, value
        inc     t_check
        lda     address
        cmp     #value
        bne     :+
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

; The file the drive has, or the one that what was written is to be.
.macro SOURCE data, length
        lda     #<data
        sta     t_src
        lda     #>data
        sta     t_src + 1
        lda     #<(length)
        sta     t_len
        lda     #>(length)
        sta     t_len + 1
.endmacro

; Fails unless what was written is the file SOURCE named.
.macro WRITTEN
        inc     t_check
        jsr     t_written
        beq     :+
        jmp     t_fail
:
.endmacro

; An event for the window.
.macro WINDOW_GETS type, command
        lda     #type
        ldx     #command
        jsr     t_window
.endmacro

; Asks whether the window may take a command; t_carry is the answer.
.macro VALID command
        lda     #command
        jsr     window_valid
        lda     #0
        rol
        sta     t_carry
.endmacro

; The sheet read whole from t_file again, named.
.macro WHOLE_SHEET
        SOURCE  t_file, T_FILE
        jsr     t_named
        jsr     t_reset
        jsr     read_named
        jsr     t_run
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
        DOCUMENT_ENTRY
        POKE_JMP error_box, t_box
        POKE_JMP read_file, t_read_file
        POKE_JMP write_file, t_write_file
        POKE_JMP io_cancel, t_cancel
        POKE_JMP send_message, t_send
        POKE_JMP window_handle_event, t_window_class
        POKE_JMP message_box, t_message
        POKE_JMP clear_event, t_clear
        POKE_JMP lib_find, t_lib_find
        POKE_JMP command_enabled, t_is_enabled
        POKE_JMP enable_command, t_enable
        POKE_JMP disable_command, t_disable
        lda     #0
        ldx     #t_last - t_check
@zero:
        sta     t_check,x
        dex
        bpl     @zero

        lda     #T_OWNER                ; no document
        ldx     #0
        jsr     init
        lda     #SF_FOCUSED             ; the window has the focus (its
        sta     window + V_STATE        ; boxes show), but is not selected:
        lda     #$FF                    ; its commands are its own set's
        sta     commands + FILE_BYTE

        ; Told of a file when none was begun: nothing, and the event
        ; stays.
        WINDOW_GETS EV_BROADCAST, CM_IO_DONE
        EXPECT  event + EVENT_TYPE, EV_BROADCAST
        EXPECT  t_parts, 0

        ; The file read, its first part not done at the call: the title
        ; says so, and the File menu's commands are disabled.
        SOURCE  t_file, T_FILE
        jsr     t_named
        inc     t_slow
        jsr     read_named
        dec     t_slow
        EXPECT  busy, IO_READ
        EXPECT  t_parts, 1
        EXPECT  file + FL_MORE, 1
        EXPECT  window + W_TITLE, <reading_title
        EXPECT  window + W_TITLE + 1, >reading_title
        EXPECT  commands + FILE_BYTE, $FF ^ FILE_BITS

        ; The window told of each part: all of them read, the lines cut
        ; anywhere; the sheet is the file's, named, not changed.
        jsr     t_run
        EXPECT  busy, 0
        EXPECT  t_parts, (T_FILE + T_PART - 1) / T_PART
        EXPECT  why + 1, 0
        EXPECT  first_line, 0
        EXPECT  changed, 0
        EXPECT  t_errors, 0
        EXPECT  t_cancels, 0
        EXPECT  t_bad, 0
        EXPECT  name, 'S'
        EXPECT  title, ' '
        EXPECT  title + 1, 'S'
        EXPECT  window + W_TITLE, <title
        EXPECT  window + W_TITLE + 1, >title
        EXPECT  commands + FILE_BYTE, $FF
        EXPECT  nest, 0

        ; Written: the first part, of whole lines, more to come.
        jsr     t_reset
        inc     changed
        inc     t_slow
        jsr     save_file
        dec     t_slow
        EXPECT  busy, IO_WRITE
        EXPECT  t_parts, 1
        EXPECT  file + FL_MORE, 1
        EXPECT  file + FL_ROOM, 3       ; its parts were counted first: what
        EXPECT  file + FL_ROOM + 1, 0   ; it takes at most, in pages
        EXPECT  changed, 1
        EXPECT  window + W_TITLE, <saving_title
        EXPECT  window + W_TITLE + 1, >saving_title
        EXPECT  commands + FILE_BYTE, $FF ^ FILE_BITS
        EXPECT  nest, 0                 ; no band stays entered between parts
        jsr     t_locked                ; or locked
        sta     t_lock
        EXPECT  t_lock, 0

        ; The rest: three parts, each where the one before ended, the
        ; last without more to come; what was written is the file read.
        jsr     t_run
        EXPECT  busy, 0
        EXPECT  t_parts, 3
        EXPECT  file + FL_MORE, 0
        EXPECT  changed, 0
        EXPECT  t_bad, 0
        EXPECT  t_errors, 0
        EXPECT  window + W_TITLE, <title
        EXPECT  commands + FILE_BYTE, $FF
        EXPECT  nest, 0
        jsr     t_locked
        sta     t_lock
        EXPECT  t_lock, 0
        EXPECT  t_dialogs, 0            ; it has a name: none asked for
        SOURCE  t_file, T_FILE
        WRITTEN

        ; While the file is busy: a command of the File menu does
        ; nothing, and stays; the window may not close, and is not asked
        ; about it; the sheet takes no key, and the input line no click.
        lda     #IO_WRITE
        sta     busy
        inc     changed
        WINDOW_GETS EV_COMMAND, CM_NEW
        EXPECT  name, 'S'
        EXPECT  changed, 1
        EXPECT  event + EVENT_TYPE, EV_COMMAND
        VALID   CM_CLOSE
        EXPECT  t_carry, 1
        EXPECT  t_asked, 0
        EXPECT  then, 0
        lda     #EV_KEY_DOWN
        ldx     #KEY_DOWN
        jsr     t_event
        jsr     sheet_handle_event
        EXPECT  cur_row, 0
        EXPECT  event + EVENT_TYPE, EV_KEY_DOWN
        lda     #EV_MOUSE_DOWN
        ldx     #0
        jsr     t_event
        jsr     input_event
        EXPECT  editing, 0
        EXPECT  event + EVENT_TYPE, EV_MOUSE_DOWN

        ; RUN/STOP does not stop a file that is written.
        WINDOW_GETS EV_KEY_DOWN, KEY_STOP
        EXPECT  busy, IO_WRITE
        EXPECT  t_cancels, 0
        EXPECT  name, 'S'

        ; Not busy: another event with a command's number is none, and the
        ; window's own class gets every event.
        lda     #0
        sta     busy
        sta     t_events
        WINDOW_GETS EV_MOUSE_DOWN, CM_NEW
        EXPECT  t_events, 1
        EXPECT  t_asked, 0
        EXPECT  event + EVENT_TYPE, EV_MOUSE_DOWN

        ; Not busy, the sheet takes the key.
        lda     #EV_KEY_DOWN
        ldx     #KEY_DOWN
        jsr     t_event
        jsr     sheet_handle_event
        EXPECT  cur_row, 1
        EXPECT  event + EVENT_TYPE, EV_NOTHING

        ; The window closed with changes, and Yes: the save is begun, the
        ; answer no for now; once all is written the window gets the
        ; command again, and may then close without being asked.
        jsr     t_reset
        lda     #CM_YES
        sta     t_answer
        VALID   CM_CLOSE
        EXPECT  t_carry, 1
        EXPECT  t_asked, 1
        EXPECT  busy, IO_WRITE
        EXPECT  then, CM_CLOSE
        EXPECT  t_sends, 0
        jsr     t_run
        EXPECT  t_sends, 1
        EXPECT  t_command, CM_CLOSE
        EXPECT  then, 0
        EXPECT  changed, 0
        VALID   CM_CLOSE
        EXPECT  t_carry, 0
        EXPECT  t_asked, 1
        WRITTEN

        ; CALC64 ended with changes: the command is Quit Calc64's.
        jsr     t_reset
        inc     changed
        VALID   CM_QUIT
        EXPECT  t_carry, 1
        EXPECT  then, CM_DOC_QUIT
        jsr     t_run
        EXPECT  t_command, CM_DOC_QUIT
        EXPECT  changed, 0

        ; Another command may be: no question.
        inc     changed
        VALID   CM_OK
        EXPECT  t_carry, 0
        EXPECT  t_asked, 2

        ; No: it may close, nothing written. Cancel: it may not, nothing
        ; written, and no command waits.
        jsr     t_reset
        lda     #CM_NO
        sta     t_answer
        VALID   CM_CLOSE
        EXPECT  t_carry, 0
        EXPECT  busy, 0
        EXPECT  t_parts, 0
        lda     #CM_CANCEL
        sta     t_answer
        VALID   CM_CLOSE
        EXPECT  t_carry, 1
        EXPECT  busy, 0
        EXPECT  t_parts, 0
        EXPECT  then, 0

        ; A part that could not be written: a box, the sheet still
        ; changed and named, and what was to follow the save does not.
        jsr     t_reset
        lda     #CM_YES
        sta     t_answer
        lda     #2
        sta     t_fail_at
        lda     #IO_DRIVE
        sta     t_error
        VALID   CM_CLOSE
        EXPECT  then, CM_CLOSE
        jsr     t_run
        EXPECT  busy, 0
        EXPECT  t_parts, 2
        EXPECT  t_errors, 1
        EXPECT  changed, 1
        EXPECT  then, 0
        EXPECT  t_sends, 0
        EXPECT  name, 'S'
        EXPECT  window + W_TITLE, <title
        EXPECT  t_cancels, 0
        EXPECT  t_said, <not_written
        EXPECT  t_said + 1, >not_written

        ; A disk without room for it: refused at its first part, and the
        ; box says that.
        jsr     t_reset
        lda     #1
        sta     t_fail_at
        lda     #IO_FULL
        sta     t_error
        jsr     save_file
        jsr     t_run
        EXPECT  busy, 0
        EXPECT  t_parts, 1
        EXPECT  t_errors, 1
        EXPECT  t_said, <disk_full
        EXPECT  t_said + 1, >disk_full
        EXPECT  changed, 1
        EXPECT  file + FL_ROOM, 3
        EXPECT  file + FL_ROOM + 1, 0

        ; File, New, with changes and Yes: saved first, then the sheet is
        ; empty and has no name.
        jsr     t_reset
        WINDOW_GETS EV_COMMAND, CM_NEW
        EXPECT  busy, IO_WRITE
        EXPECT  then, CM_NEW
        EXPECT  name, 'S'
        jsr     t_run
        EXPECT  t_command, CM_NEW
        EXPECT  named, 0
        EXPECT  band_hi, 0
        EXPECT  changed, 0
        WRITTEN

        ; A part that could not be read, after two that were: a box; the
        ; cells that came stay, without the file's name.
        SOURCE  t_file, T_FILE
        jsr     t_named
        jsr     t_reset
        lda     #3
        sta     t_fail_at
        lda     #IO_TIMEOUT
        sta     t_error
        jsr     read_named
        jsr     t_run
        EXPECT  busy, 0
        EXPECT  t_parts, 3
        EXPECT  t_errors, 1
        EXPECT  t_said, <not_read
        EXPECT  t_said + 1, >not_read
        EXPECT  named, 0
        EXPECT  title + 1, 'U'
        EXPECT  changed, 0
        EXPECT  t_cancels, 0
        DIFFER  band_hi, 0
        EXPECT  window + W_TITLE, <title

        ; A file that is not there: a box, and the sheet there stays
        ; (written, it is still the whole file), without a name, and as
        ; changed as it was. The length asked for is a part's again,
        ; whatever the last part written had.
        WHOLE_SHEET
        EXPECT  t_errors, 0
        EXPECT  t_bad, 0
        jsr     t_reset
        lda     #1
        sta     t_fail_at
        lda     #IO_NO_FILE
        sta     t_error
        inc     changed
        jsr     read_named
        jsr     t_run
        EXPECT  t_errors, 1
        EXPECT  t_said, <not_found
        EXPECT  t_said + 1, >not_found
        EXPECT  first_line, 1
        EXPECT  named, 0
        EXPECT  t_parts, 1
        EXPECT  changed, 1
        jsr     t_named
        jsr     t_reset
        jsr     save_file
        jsr     t_run
        WRITTEN

        ; No sheet, and longer than a part: let go after its first part,
        ; a box, the sheet there stays.
        SOURCE  t_other, T_OTHER
        jsr     t_reset
        jsr     read_named
        jsr     t_run
        EXPECT  t_parts, 1
        EXPECT  t_cancels, 1
        EXPECT  t_errors, 1
        EXPECT  why, <not_sheet
        EXPECT  why + 1, >not_sheet
        EXPECT  named, 0
        EXPECT  busy, 0
        jsr     t_named
        jsr     t_reset
        jsr     save_file
        jsr     t_run
        SOURCE  t_file, T_FILE
        WRITTEN

        ; A last line without its RETURN is a line: read, and written with
        ; one.
        SOURCE  t_tail, T_TAIL
        jsr     t_named
        jsr     t_reset
        jsr     read_named
        jsr     t_run
        EXPECT  t_errors, 0
        EXPECT  why + 1, 0
        EXPECT  name, 'S'
        jsr     t_reset
        jsr     save_file
        jsr     t_run
        EXPECT  t_parts, 1
        EXPECT  file + FL_MORE, 0
        SOURCE  t_tail_out, T_TAIL_OUT
        WRITTEN

        ; An empty file is no sheet either: nothing of the part before,
        ; a sheet's start, is read again.
        SOURCE  t_file, 0
        jsr     t_reset
        jsr     read_named
        jsr     t_run
        EXPECT  t_parts, 1
        EXPECT  t_errors, 1
        EXPECT  why, <not_sheet
        EXPECT  why + 1, >not_sheet
        EXPECT  first_line, 1
        EXPECT  named, 0
        DIFFER  band_hi, 0

        ; A line longer than one may be is cut: nothing past the line's
        ; room is written over, and the lines after it are read.
        SOURCE  t_long, T_LONG
        jsr     t_named
        jsr     t_reset
        jsr     read_named
        jsr     t_run
        EXPECT  t_errors, 0
        EXPECT  why + 1, 0
        EXPECT  dec_base, <entries
        EXPECT  dec_base + 1, >entries
        jsr     t_reset
        jsr     save_file
        jsr     t_run
        SOURCE  t_long_out, T_LONG_OUT
        WRITTEN

        ; A part holds 255 bytes at most: a line that would make it 256
        ; is in the part after.
        SOURCE  t_exact, T_EXACT
        jsr     t_reset
        jsr     read_named
        jsr     t_run
        EXPECT  t_errors, 0
        jsr     t_reset
        jsr     save_file
        jsr     t_run
        EXPECT  t_parts, 2
        EXPECT  t_bad, 0
        EXPECT  t_out_len, <T_EXACT
        WRITTEN

        ; RUN/STOP while the file is read: let go, nothing of it or of
        ; the sheet before kept, no name, nothing said; the window is not
        ; busy any more, and has its title back.
        SOURCE  t_file, T_FILE
        jsr     t_reset
        inc     t_slow
        jsr     read_named
        dec     t_slow
        WINDOW_GETS EV_BROADCAST, CM_IO_DONE
        EXPECT  busy, IO_READ
        DIFFER  band_hi, 0
        WINDOW_GETS EV_KEY_DOWN, KEY_STOP
        EXPECT  busy, 0
        EXPECT  t_cancels, 1
        EXPECT  event + EVENT_TYPE, EV_NOTHING
        EXPECT  named, 0
        EXPECT  band_hi, 0
        EXPECT  t_errors, 0
        EXPECT  saying + 1, 0
        EXPECT  window + W_TITLE, <title
        EXPECT  window + W_TITLE + 1, >title
        EXPECT  t_parts, 2

        ; Another key does not stop it. Its first part done at the call
        ; (a RAM disk), the title and the commands stay as they are.
        jsr     t_reset
        jsr     read_named
        EXPECT  busy, IO_READ
        EXPECT  window + W_TITLE, <title
        EXPECT  commands + FILE_BYTE, $FF
        WINDOW_GETS EV_KEY_DOWN, KEY_RETURN
        EXPECT  busy, IO_READ
        EXPECT  t_cancels, 0
        jsr     t_run
        EXPECT  t_errors, 0

        ; Without the focus a box waits, and the window's own commands
        ; are enabled again all the same. The box is shown at the first
        ; event the window gets once it has the focus, in that event's
        ; place: the event is not looked at. The window selected, its
        ; commands are enabled as any are.
        lda     #0
        sta     window + V_STATE
        jsr     t_reset
        lda     #1
        sta     t_fail_at
        lda     #IO_NO_FILE
        sta     t_error
        inc     t_slow
        jsr     read_named
        dec     t_slow
        EXPECT  commands + FILE_BYTE, $FF ^ FILE_BITS
        jsr     t_run
        EXPECT  busy, 0
        EXPECT  t_errors, 0
        EXPECT  commands + FILE_BYTE, $FF
        DIFFER  saying + 1, 0
        WINDOW_GETS EV_KEY_DOWN, KEY_RETURN
        EXPECT  t_errors, 0
        jsr     t_named
        lda     #SF_FOCUSED | SF_SELECTED
        sta     window + V_STATE
        lda     #0
        sta     t_enabled
        WINDOW_GETS EV_COMMAND, CM_NEW
        EXPECT  t_errors, 1
        EXPECT  saying + 1, 0
        EXPECT  t_enabled, FILE_COMMANDS
        EXPECT  event + EVENT_TYPE, EV_COMMAND
        EXPECT  name, 'S'
        WINDOW_GETS EV_KEY_DOWN, KEY_RETURN
        EXPECT  t_errors, 1

        ; Selected, the commands in force are disabled while the file is
        ; busy: the File menu's five.
        SOURCE  t_file, T_FILE
        jsr     t_reset
        lda     #0
        sta     t_disabled
        inc     t_slow
        jsr     read_named
        dec     t_slow
        EXPECT  t_disabled, FILE_COMMANDS
        EXPECT  t_command, CM_NEW
        jsr     t_run
        EXPECT  t_errors, 0
        lda     #SF_FOCUSED
        sta     window + V_STATE

        ; File, Save as asks for a name though the sheet has one: the
        ; name and the drive chosen are the file's, and the title's.
        jsr     t_reset
        inc     t_slow
        WINDOW_GETS EV_COMMAND, CM_SAVE_AS
        dec     t_slow
        EXPECT  t_dialogs, 1
        EXPECT  t_title, <save_as_title ; it starts from the name and the
        EXPECT  t_title + 1, >save_as_title ; drive the sheet has
        EXPECT  t_listed, FD_SEQ
        EXPECT  t_first_drive, 8
        EXPECT  t_first, 'S'
        EXPECT  t_second, 'H'
        EXPECT  busy, IO_WRITE
        EXPECT  name, 'N'
        EXPECT  name + 3, 0
        EXPECT  file + RQ_DEVICE, 9
        EXPECT  title + 1, 'N'
        EXPECT  event + EVENT_TYPE, EV_NOTHING
        jsr     t_run
        SOURCE  t_file, T_FILE
        WRITTEN

        ; Cancelled, nothing is written, and name and drive stay.
        jsr     t_named
        lda     #8
        sta     file + RQ_DEVICE
        jsr     t_reset
        inc     t_dialog_no
        WINDOW_GETS EV_COMMAND, CM_SAVE_AS
        EXPECT  t_dialogs, 1
        EXPECT  busy, 0
        EXPECT  t_parts, 0
        EXPECT  name, 'S'
        EXPECT  file + RQ_DEVICE, 8

        ; A sheet without a name, closed with changes, and Yes: asked for
        ; a name; cancelled, nothing is saved and no command waits.
        lda     #0
        sta     named
        inc     changed
        lda     #CM_YES
        sta     t_answer
        jsr     t_reset
        VALID   CM_CLOSE
        EXPECT  t_question, <save_question
        EXPECT  t_question + 1, >save_question
        EXPECT  t_question + 2, MB_YES_NO_CANCEL | MB_CONFIRMATION
        EXPECT  t_first, 0              ; no name to start from
        EXPECT  t_carry, 1
        EXPECT  t_dialogs, 1
        EXPECT  busy, 0
        EXPECT  then, 0
        EXPECT  changed, 1

        ; Given a name, it is saved, and the command waits.
        dec     t_dialog_no
        jsr     t_reset
        VALID   CM_CLOSE
        EXPECT  t_carry, 1
        EXPECT  busy, IO_WRITE
        EXPECT  then, CM_CLOSE
        EXPECT  name, 'N'
        jsr     t_run
        EXPECT  t_command, CM_CLOSE
        EXPECT  changed, 0

        ; File, Open: the file chosen is read; cancelled, none is.
        SOURCE  t_tail, T_TAIL
        jsr     t_named
        jsr     t_reset
        WINDOW_GETS EV_COMMAND, CM_OPEN
        EXPECT  t_title, <open_title
        EXPECT  t_title + 1, >open_title
        EXPECT  t_dialogs, 1
        EXPECT  busy, IO_READ
        EXPECT  name, 'N'
        jsr     t_run
        EXPECT  t_errors, 0
        EXPECT  title + 1, 'N'
        jsr     t_reset
        inc     t_dialog_no
        WINDOW_GETS EV_COMMAND, CM_OPEN
        EXPECT  t_dialogs, 1
        EXPECT  busy, 0
        EXPECT  t_parts, 0

        lda     #0
        tax
        jmp     _exit
t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; Names the sheet SHEET.
t_named:
        ldx     #T_NAME - 1
@char:
        lda     t_name,x
        sta     name,x
        dex
        bpl     @char
        stx     named                   ; (not 0)
        rts

; Before a file: nothing read or written yet, no part fails, nothing
; counted.
t_reset:
        lda     #0
        ldx     #t_dialogs - t_errors
@zero:
        cpx     #t_answer - t_errors
        beq     @next
        cpx     #t_asked - t_errors
        beq     @next
        sta     t_errors,x
@next:
        dex
        bpl     @zero
        sta     t_out_len
        sta     t_out_len + 1
        rts

; @return Z  set when what was written is the file t_src, t_len bytes
t_written:
        lda     t_out_len
        cmp     t_len
        bne     @done
        lda     t_out_len + 1
        cmp     t_len + 1
        bne     @done
        lda     t_src
        sta     t_from
        lda     t_src + 1
        sta     t_from + 1
        lda     #<t_out
        sta     t_to
        lda     #>t_out
        sta     t_to + 1
        ldx     t_len + 1
        ldy     #0
@byte:
        cpx     #0
        bne     @same
        cpy     t_len
        beq     @done
@same:
        lda     (t_from),y
        cmp     (t_to),y
        bne     @done
        iny
        bne     @byte
        inc     t_from + 1
        inc     t_to + 1
        dex
        jmp     @byte
@done:
        rts

; An event: its type in A, its command or key in X.
t_event:
        sta     event + EVENT_TYPE
        stx     event + EVENT_COMMAND
        stx     event + EVENT_CODE
        lda     #0
        sta     event + EVENT_MODS
        rts

; Gives the window an event.
t_window:
        jsr     t_event
        jmp     window_event

; The event loop's part: the window is told of its file while one is read
; or written, and gets the command sent to it.
t_run:
        lda     busy
        beq     @sent
        WINDOW_GETS EV_BROADCAST, CM_IO_DONE
        jmp     t_run
@sent:
        ldx     t_sent
        beq     @done
        stx     t_command
        lda     #0
        sta     t_sent
        lda     #EV_COMMAND
        jsr     t_window
        jmp     t_run
@done:
        rts

; send_message: a command for the window.
t_send:
        stx     t_sent
        inc     t_sends
        clc
        rts

; window_handle_event
t_window_class:
        inc     t_events
        rts

; io_cancel: the window's file is let go.
t_cancel:
        inc     t_cancels
        rts

t_box:
        inc     t_errors
        sta     t_said
        stx     t_said + 1
        sec
        rts

t_message:
        sta     t_question + 2
        lda     r1
        sta     t_question
        lda     r1 + 1
        sta     t_question + 1
        inc     t_asked
        lda     t_answer
        rts

t_clear:
        lda     #EV_NOTHING
        sta     event + EVENT_TYPE
        rts

t_lib_find:
        sta     t_from
        stx     t_from + 1
        ldy     #0
        lda     (t_from),y
        cmp     #'F'                    ; FILEDLG
        beq     @dialog
        lda     #<entries
        ldx     #>entries
        clc
        rts
@dialog:
        lda     #<t_dialog
        ldx     #>t_dialog
        clc
        rts

; The file dialog: t_dialog_name on drive 9, or cancelled.
t_dialog:
        inc     t_dialogs
        sta     t_title
        stx     t_title + 1
        sty     t_listed
        lda     r2
        sta     t_first_drive
        ldy     #0
        lda     (r1),y
        sta     t_first
        iny
        lda     (r1),y
        sta     t_second
        lda     t_dialog_no
        bne     @no
        ldy     #T_DIALOG_NAME - 1
@char:
        lda     t_dialog_name,y
        sta     (r1),y
        dey
        bpl     @char
        lda     #9
        sta     r2
        lda     #CM_OK
        rts
@no:
        lda     #CM_CANCEL
        rts

; command_enabled: none is.
t_is_enabled:
        clc
        rts

t_enable:
        inc     t_enabled
        rts

t_disable:
        sta     t_command
        inc     t_disabled
        rts

; read_file: the kernel reads the file's part from where the block's place
; says, T_PART bytes at most: IO_TOO_LONG while the file goes on after it,
; and the place moved on; IO_OK with its last.
t_read_file:
        inc     t_parts
        lda     #'#'                    ; between two parts the sheet may be
        ldx     #TEXT_MAX - 1           ; drawn, which takes text: a line
@drawn:                                 ; that goes on in the next part is
        sta     text,x                  ; not kept there
        dex
        bpl     @drawn
        lda     file + RQ_LENGTH        ; a part's length asked for
        bne     @bad
        lda     file + RQ_LENGTH + 1
        cmp     #>IO_SIZE
        beq     @asked
@bad:
        inc     t_bad
@asked:
        lda     t_parts
        cmp     t_fail_at
        bne     @serve
        lda     #0
        sta     file + RQ_ACTUAL
        sta     file + RQ_ACTUAL + 1
        lda     t_error
        jmp     t_replied
@serve:
        clc
        lda     t_src
        adc     file + RQ_POSITION
        sta     t_from
        lda     t_src + 1
        adc     file + RQ_POSITION + 1
        sta     t_from + 1
        ldy     #IO_OK
        sec
        lda     t_len
        sbc     file + RQ_POSITION
        tax
        lda     t_len + 1
        sbc     file + RQ_POSITION + 1
        bne     @part
        cpx     #T_PART + 1
        bcc     @rest
@part:
        ldx     #T_PART
        ldy     #IO_TOO_LONG
@rest:
        stx     file + RQ_ACTUAL
        lda     #0
        sta     file + RQ_ACTUAL + 1
        sty     t_carry
        tay
@byte:
        cpy     file + RQ_ACTUAL
        beq     @copied
        lda     (t_from),y
        sta     io_buf,y
        iny
        bne     @byte
@copied:
        lda     t_carry
        beq     t_replied
        clc
        lda     file + RQ_POSITION
        adc     file + RQ_ACTUAL
        sta     file + RQ_POSITION
        bcc     :+
        inc     file + RQ_POSITION + 1
:       lda     t_carry
t_replied:
        sta     file + RQ_ERROR
        ldx     #1
        lda     t_slow
        beq     :+
        dex
:       stx     file + RQ_DONE
        rts

; write_file: the kernel writes the part after what was written before: a
; part elsewhere, an empty one or one longer than 255 bytes is counted
; (t_bad). With more to come the place is moved on.
t_write_file:
        inc     t_parts
        lda     file + RQ_POSITION
        cmp     t_out_len
        bne     @bad
        lda     file + RQ_POSITION + 1
        cmp     t_out_len + 1
        bne     @bad
        lda     file + RQ_LENGTH + 1
        bne     @bad
        lda     file + RQ_LENGTH
        bne     @fine
@bad:
        inc     t_bad
@fine:
        lda     t_parts
        cmp     t_fail_at
        bne     @write
        lda     t_error
        jmp     t_replied
@write:
        clc
        lda     #<t_out
        adc     t_out_len
        sta     t_to
        lda     #>t_out
        adc     t_out_len + 1
        sta     t_to + 1
        ldy     #0
@byte:
        cpy     file + RQ_LENGTH
        beq     @written
        lda     io_buf,y
        sta     (t_to),y
        iny
        bne     @byte
@written:
        tya
        sta     file + RQ_ACTUAL
        clc
        adc     t_out_len
        sta     t_out_len
        bcc     :+
        inc     t_out_len + 1
:       lda     file + FL_MORE
        beq     @last
        lda     t_out_len
        sta     file + RQ_POSITION
        lda     t_out_len + 1
        sta     file + RQ_POSITION + 1
@last:
        lda     #IO_OK
        jmp     t_replied
