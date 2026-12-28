; Unit test of NOTEPAD's text (apps/notepad.s with memo.inc, whole), run
; under sim65 on the real allocator, with a heap of HEAP bytes: typing
; makes the text's handle grow, and is refused with a box, the text kept,
; when there is no memory; a file is read whatever its length, up to
; TEXT_SIZE; one that is longer, does not fit or cannot be read leaves
; the text without a name; Save writes what was read. Selecting with C=
; and by dragging, cutting, copying and pasting, with a clipboard of CLIP
; bytes, and which of the Edit menu's commands are enabled. A document
; opened from FILER: at the start (init) and told (CM_APP_OPEN), the text
; changed, for each answer; one that is not there; another's owner.
;
; A file read or written by the kernel (read_file, write_file): the file block, the
; text held; until the window is told the title says so, the text takes
; no key, paste or press, the File menu's commands are disabled (in the
; set in force or the window's own) and do nothing, and the window does
; not close; then all is as before. A save that fails; a file read with
; little memory. The save before closing, quitting or opening another
; file is begun and not waited for: what was asked for is done when the
; window hears that the text is saved, and not when it could not be. A
; box that says what went wrong, and what follows a save, wait while the
; window has no focus, and the commands are enabled again when it has.
; RUN/STOP cancels a file's reading.
;
; The desktop's jump table is a stand-in, every entry doing nothing but
; error_box (counted), message_box (answers t_answer: No at first),
; target_call (the routine called), draw_view (draws the memo) and
; write_row (checks that the text is locked while it is drawn). the file dialog
; chooses t_name, or is cancelled (t_no_name); read_file and write_file play the
; kernel and a drive with one file of t_size bytes, byte n being n + its
; high byte, that does a file at once; t_reply tells the window that it
; is done (CM_IO_DONE). send_message gives the window its command at
; once, and app_quit is counted.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed (98: before the first). The checks of reading and
; writing in the background are numbered by the group.
;
; links: ../tests/memtable memory kext zp document

        .include "../apps/notepad.s"
        .include "docwindow_env.inc"

        .export _main
        .import _exit
        .import mem_table, mem_init

HEAP            = 6144
T_OWNER         = 20
CLIP            = CL_DATA + 1000

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "ZEROPAGE"

t_to:       .res 2

        .segment "RODATA"

t_name:     .byte "LETTER", 0
t_sixteen:  .byte "SIXTEENLETTERSAB", 0

        .segment "BSS"

t_check:    .res 1
t_errors:   .res 1              ; the boxes shown
t_said:     .res 2              ; what the last one said
t_size:     .res 2              ; the file's bytes
t_at:       .res 2              ; the next one read or written
t_left:     .res 2              ; the request's bytes to go
t_broken:   .res 1              ; not 0: reading fails after 256 bytes
t_wrong:    .res 1              ; the bytes written that were not the file's
t_count:    .res 2
t_block:    .res 2
t_first:    .res 1              ; the first cell drawn last
t_cell:     .res 2              ; where the memo's draw last said its cursor
                                ; is (cursor_at): the column, the row
t_enabled:  .res 3              ; Cut, Copy and Paste: 1 when enabled
t_clip:     .res CLIP           ; the clipboard
t_new:      .res 1              ; not 0 between clip_new and clip_done
t_open:     .res 1              ; not 0 between clip_open and clip_close
t_full:     .res 1              ; not 0: the clipboard has no room
t_event:    .res 1              ; t_get_event's next
t_answer:   .res 1              ; message_box's
t_saves:    .res 1              ; times the file was written
t_asked:    .res 1              ; times it was asked
t_front:    .res 1              ; times the window came forward
t_failing:  .res 1              ; 1: there is no file; 2: all goes well, but
                                ; the status after it is an error; 3: the
                                ; disk has no room
t_slow:     .res 1              ; not 0: the file is done only at t_reply
t_begun:    .res 1              ; the files begun
t_drive:    .res 1              ; the last one's drive
t_sent:     .res 1              ; the commands sent to the window
t_sent_command: .res 1          ; the last one
t_quits:    .res 1              ; times Notepad was to quit
t_no_name:  .res 1              ; not 0: the file dialog is cancelled
t_file:     .res 5              ; the File menu's commands: 1 when enabled
t_cancelled: .res 1             ; how often the reading was cancelled
t_heap:     .res HEAP

        .segment "CODE"

; Fails unless the byte at address holds value.
.macro EXPECT address, value
        inc     t_check
        ALSO    address, value
.endmacro

; The same under the number of the check before (a byte holds the number).
.macro ALSO address, value
        lda     address
        cmp     #value
        beq     :+
        jmp     t_fail
:
.endmacro

.macro ALSO_WORD address, value
        ALSO    address, <(value)
        ALSO    address + 1, >(value)
.endmacro

.macro EXPECT_WORD address, value
        EXPECT  address, <(value)
        EXPECT  address + 1, >(value)
.endmacro

; Has the memo take a key, with modifiers.
.macro KEY code, mods
        lda     #code
        ldx     #mods
        jsr     t_key
.endmacro

.macro COMMAND command
        lda     #command
        jsr     t_command
.endmacro

; The mouse in the memo at a column and a row, for a press or the drag.
.macro MOUSE column, line
        lda     #<(column)
        sta     rel_x
        lda     #<(line)
        sta     rel_y
.endmacro

; Which of Cut, Copy and Paste are enabled.
.macro ENABLED cut, copied, pasted
        EXPECT  t_enabled, cut
        EXPECT  t_enabled + 1, copied
        EXPECT  t_enabled + 2, pasted
.endmacro

; The text is what the string says.
.macro EXPECT_TEXT string
        .local  bytes, over
        inc     t_check
        lda     #<bytes
        ldx     #>bytes
        ldy     #.strlen(string)
        jsr     t_same
        jmp     over
bytes:  .byte   string
over:
.endmacro

; Types a string into the memo.
.macro TYPE string
        .local  bytes, over
        lda     #<bytes
        ldx     #>bytes
        ldy     #.strlen(string)
        jsr     t_type
        jmp     over
bytes:  .byte   string
over:
.endmacro

; File, Open: the file's requests go to the drive.
.macro BEGIN_OPEN length
        lda     #<(length)
        sta     t_size
        lda     #>(length)
        sta     t_size + 1
        lda     #0
        sta     t_errors
        jsr     open_file
.endmacro

; And the window is told that they are done.
.macro OPEN_FILE length
        BEGIN_OPEN length
        jsr     t_reply
.endmacro

; The window may not close, or may, for a command.
.macro REFUSED command
        inc     t_check
        lda     #command
        jsr     window_valid
        bcs     :+
        jmp     t_fail
:
.endmacro

.macro ALLOWED command
        inc     t_check
        lda     #command
        jsr     window_valid
        bcc     :+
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
; The window in use: the desktop's current view, with no dialog over it.
IN_USE          = SF_SELECTED | SF_FOCUSED

.macro TELL whom, drive
        lda     #whom
        ldy     #drive
        jsr     t_tell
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
        ldy     #OVER_INIT - init - 1   ; init's code, for t_start: its
@keep:                                  ; variables take its place
        lda     init,y
        sta     t_init,y
        dey
        bpl     @keep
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
        POKE_JMP app_quit, t_quit
        POKE_JMP lib_find, t_widget
        POKE_JMP bar_set, t_done
        POKE_JMP draw_view, t_draw_view
        POKE_JMP cursor_at, t_at_cell
        POKE_JMP message_box, t_no
        POKE_JMP target_call, t_target
        POKE_JMP write_row, t_row
        POKE_JMP enable_command, t_enable
        POKE_JMP command_enabled, t_is_enabled
        POKE_JMP disable_command, t_disable
        POKE_JMP clear_event, t_clear
        POKE_JMP get_event, t_get_event
        POKE_JMP queue_peek, t_empty
        POKE_JMP clip_new, t_clip_new
        POKE_JMP clip_done, t_clip_done
        POKE_JMP clip_open, t_clip_open
        POKE_JMP clip_close, t_clip_close
        lda     #<memo
        sta     self
        lda     #>memo
        sta     self + 1
        lda     #T_OWNER
        sta     owner
        sta     window + W_OWNER
        lda     window + V_STATE        ; the window is the one in use
        ora     #IN_USE
        sta     window + V_STATE
        lda     #1                      ; and its commands are enabled
        ldx     #FILE_COMMANDS - 1
@enabled:
        sta     t_file,x
        dex
        bpl     @enabled
        lda     #0
        sta     t_check
        sta     t_errors
        sta     t_broken
        sta     t_failing
        sta     t_slow
        sta     t_begun
        sta     t_sent
        sta     t_quits
        sta     t_no_name
        lda     #CM_NO
        sta     t_answer

        ; 1-6: 600 characters typed: the text three pages, all there.
        lda     #<600
        ldx     #>600
        jsr     type
        EXPECT_WORD memo + M_LENGTH, 600
        EXPECT_WORD memo + M_SIZE, 768
        EXPECT  t_errors, 0
        inc     t_check
        jsr     text_right

        ; 7-12: no memory left: once the pages are full, a box for a
        ; character, and the text stays.
        jsr     fill_heap
        lda     #<169
        ldx     #>169
        jsr     type
        EXPECT_WORD memo + M_LENGTH, 768
        EXPECT_WORD memo + M_SIZE, 768
        EXPECT  t_errors, 1
        inc     t_check
        jsr     text_right

        ; 13-15: memory again: typing goes on.
        lda     t_block
        ldx     t_block + 1
        jsr     mem_dispose_block
        lda     #1
        ldx     #0
        jsr     type
        EXPECT_WORD memo + M_LENGTH, 769
        inc     t_check
        jsr     text_right

        ; 16-21: a short file takes the long text's place, and its name.
        OPEN_FILE 300
        EXPECT_WORD memo + M_LENGTH, 300
        EXPECT  memo + M_SIZE + 1, 2
        EXPECT  named, D_NAME + 6
        EXPECT  t_errors, 0
        inc     t_check
        jsr     file_right

        ; 22-24: saved: all of it, nothing else. Done at once, the title
        ; stays as it is.
        lda     #0
        sta     t_wrong
        jsr     save_file
        ALSO_WORD window + W_TITLE, title
        ALSO    busy, IO_WRITE
        jsr     t_reply
        EXPECT  t_wrong, 0
        EXPECT_WORD t_at, 300

        ; 25-29: a file of just TEXT_SIZE: all of it.
        OPEN_FILE TEXT_SIZE
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE
        EXPECT  named, D_NAME + 6
        EXPECT  t_errors, 0
        inc     t_check
        jsr     file_right

        ; 30-34: a byte longer: its start, a box that says so, no name.
        OPEN_FILE TEXT_SIZE + 1
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE
        EXPECT  named, 0
        EXPECT  t_errors, 1
        ALSO_WORD t_said, too_long
        inc     t_check
        jsr     file_right

        ; 35-38: reading fails on the way: a box, no name.
        inc     t_broken
        OPEN_FILE 1000
        EXPECT_WORD memo + M_LENGTH, 256
        EXPECT  named, 0
        EXPECT  t_errors, 1
        dec     t_broken

        ; 39-41: no memory at all: nothing read, a box, no name.
        jsr     drop_text
        jsr     fill_heap
        OPEN_FILE 300
        EXPECT  t_errors, 1
        EXPECT  named, 0
        EXPECT  memo + M_LENGTH, 0
        lda     t_block
        ldx     t_block + 1
        jsr     mem_dispose_block

        ; 42-44: an empty file is no failure.
        OPEN_FILE 0
        EXPECT  t_errors, 0
        EXPECT  named, D_NAME + 6
        EXPECT  held, 0
        ; 45-47: a shifted letter shows as its capital, reversed only by the
        ; cursor on it, and stays as it is in the text.
        OPEN_FILE 300
        jsr     hold
        lda     memo + M_TEXT
        sta     t_to
        lda     memo + M_TEXT + 1
        sta     t_to + 1
        ldy     #0
        lda     #'A' | REVERSED
        sta     (t_to),y
        jsr     let_go
        lda     #0
        sta     cursor_on
        jsr     draw_memo
        EXPECT  t_first, 'A'
        lda     #1
        sta     cursor_on
        lda     memo + V_STATE
        ora     #SF_FOCUSED
        sta     memo + V_STATE
        lda     #$FF
        sta     t_cell
        sta     t_cell + 1
        jsr     draw_memo
        EXPECT  t_first, 'A' | REVERSED
        ALSO_WORD t_cell, 0             ; the draw tells where the cursor is
        ldy     #0
        lda     (t_to),y
        sta     t_first
        EXPECT  t_first, 'A' | REVERSED

        ; Selecting with C= and the cursor keys; copied; the text stays.
        lda     #0
        sta     clip_type
        sta     cursor_on
        lda     #16
        sta     memo + V_H
        lda     #33
        sta     memo + V_W
        jsr     drop_text
        jsr     memo_reset
        ENABLED 0, 0, 0
        TYPE    "ONE TWO"
        EXPECT_TEXT "ONE TWO"
        KEY     KEY_LEFT, MOD_CBM
        KEY     KEY_LEFT, MOD_CBM
        KEY     KEY_LEFT, MOD_CBM
        EXPECT_WORD memo + M_CURSOR, 4
        EXPECT_WORD memo + M_ANCHOR, 7
        ENABLED 1, 1, 0
        COMMAND CM_COPY
        EXPECT  t_clip + CL_LENGTH, 3
        EXPECT  t_clip + CL_DATA, 'T'
        EXPECT  t_clip + CL_DATA + 2, 'O'
        EXPECT_TEXT "ONE TWO"
        ENABLED 1, 1, 1

        ; A cursor key alone ends the selection; the paste goes in there.
        KEY     KEY_HOME, 0
        ENABLED 0, 0, 1
        EXPECT  t_first, 'O'
        COMMAND CM_PASTE
        EXPECT_TEXT "TWOONE TWO"
        EXPECT_WORD memo + M_CURSOR, 3
        EXPECT  t_open, 0

        ; Cut, from the start; what is selected is drawn reversed.
        KEY     KEY_LEFT, MOD_CBM
        KEY     KEY_LEFT, MOD_CBM
        KEY     KEY_LEFT, MOD_CBM
        EXPECT  t_first, 'T' | REVERSED
        COMMAND CM_CUT
        EXPECT_TEXT "ONE TWO"
        EXPECT_WORD memo + M_CURSOR, 0
        ENABLED 0, 0, 1

        ; Typing, DEL and a paste take the selection's place.
        KEY     KEY_RIGHT, MOD_CBM
        KEY     KEY_RIGHT, MOD_CBM
        KEY     'x', 0
        EXPECT_TEXT "xE TWO"
        EXPECT_WORD memo + M_CURSOR, 1
        EXPECT_WORD memo + M_ANCHOR, 1
        KEY     KEY_RIGHT, MOD_CBM
        KEY     KEY_DELETE, 0
        EXPECT_TEXT "x TWO"
        KEY     KEY_DELETE, 0
        EXPECT_TEXT " TWO"
        KEY     KEY_DELETE, 0           ; nothing before it
        EXPECT_TEXT " TWO"
        KEY     KEY_DOWN, MOD_CBM       ; the last line: nothing
        ENABLED 0, 0, 1
        KEY     KEY_RIGHT, MOD_CBM
        COMMAND CM_PASTE
        EXPECT_TEXT "TWOTWO"

        ; Any other key with C= is not the memo's.
        KEY     'a', MOD_CBM
        EXPECT_TEXT "TWOTWO"
        EXPECT  event + EVENT_TYPE, EV_KEY_DOWN
        KEY     KEY_HOME, MOD_CBM
        EXPECT  event + EVENT_TYPE, EV_KEY_DOWN
        EXPECT_WORD memo + M_CURSOR, 3
        EXPECT_WORD memo + M_ANCHOR, 3
        KEY     KEY_CLEAR, MOD_CBM
        EXPECT  event + EVENT_TYPE, EV_KEY_DOWN
        EXPECT_WORD memo + M_CURSOR, 3
        EXPECT_WORD memo + M_ANCHOR, 3

        ; By dragging: a press at column 1, to column 4; then above the
        ; text and left of it, to its start; a press ends it.
        MOUSE   1, 0
        lda     #EV_MOUSE_MOVE
        jsr     t_press
        EXPECT_WORD memo + M_ANCHOR, 1
        EXPECT_WORD memo + M_CURSOR, 4
        MOUSE   -5, -3
        jsr     memo_drag_held
        EXPECT_WORD memo + M_CURSOR, 0
        EXPECT_WORD memo + M_ANCHOR, 1
        MOUSE   30, 20                  ; below: the end
        jsr     memo_drag_held
        EXPECT_WORD memo + M_CURSOR, 6
        EXPECT  held, 0
        lda     #EV_MOUSE_UP
        jsr     t_press
        ENABLED 0, 0, 1

        ; Over many lines the drag scrolls, a line a time, down and up.
        jsr     drop_text
        jsr     memo_reset
        lda     #20
        sta     t_count
t_lines:
        TYPE    "ab"
        KEY     KEY_RETURN, 0
        dec     t_count
        bne     t_lines
        ; The cursor is after the last line, in the last row shown, and
        ; the draw has told so; shown from the top, it is not in sight.
        ALSO_WORD memo + M_TOP, 15
        ALSO_WORD t_cell, 15 << 8
        lda     #0
        sta     memo + M_TOP
        jsr     draw_memo
        ALSO_WORD t_cell, OUT_OF_SIGHT << 8
        lda     #15
        sta     memo + M_TOP
        jsr     draw_memo
        ALSO_WORD t_cell, 15 << 8
        KEY     KEY_CLEAR, 0
        EXPECT_WORD memo + M_TOP, 0
        MOUSE   1, 18
        jsr     memo_drag_held
        EXPECT_WORD memo + M_CURSOR, 49 ; line 16, column 1
        EXPECT_WORD memo + M_TOP, 3
        ALSO_WORD t_cell, OUT_OF_SIGHT << 8 ; text is selected: no cursor
        jsr     memo_drag_held
        EXPECT_WORD memo + M_TOP, 6
        MOUSE   1, -1
        jsr     memo_drag_held
        EXPECT_WORD memo + M_TOP, 3
        EXPECT_WORD memo + M_CURSOR, 4

        ; Left of a line scrolled sideways: a column a time.
        jsr     drop_text
        jsr     memo_reset
        TYPE    "0123456789012345678901234567890123456789"
        EXPECT  memo + M_LEFT, 8
        ALSO_WORD t_cell, 32            ; column 40, less those scrolled away
        MOUSE   -4, 0
        jsr     memo_drag_held
        EXPECT_WORD memo + M_CURSOR, 7
        EXPECT  memo + M_LEFT, 7

        ; A TAB pasted is kept, and shown as a blank.
        jsr     drop_text
        jsr     memo_reset
        lda     #1
        sta     t_clip + CL_LENGTH
        lda     #0
        sta     t_clip + CL_LENGTH + 1
        lda     #TAB
        sta     t_clip + CL_DATA
        COMMAND CM_PASTE
        EXPECT  t_first, ' '
        EXPECT_WORD memo + M_LENGTH, 1
        KEY     KEY_LEFT, MOD_CBM
        lda     #0
        sta     t_clip + CL_DATA
        COMMAND CM_CUT
        EXPECT  t_clip + CL_DATA, TAB

        ; 600 bytes, over pages, moved up and down again: a file with a
        ; byte in front, and all of it copied and pasted behind.
        OPEN_FILE 600
        jsr     memo_reset
        KEY     'x', 0
        KEY     KEY_DELETE, 0
        inc     t_check
        jsr     file_right
        lda     #<600
        sta     memo + M_CURSOR
        lda     #>600
        sta     memo + M_CURSOR + 1
        COMMAND CM_COPY
        EXPECT_WORD t_clip + CL_LENGTH, 600
        KEY     KEY_LEFT, 0
        KEY     KEY_RIGHT, 0
        COMMAND CM_PASTE
        EXPECT_WORD memo + M_LENGTH, 1200
        EXPECT  memo + M_SIZE + 1, 5
        jsr     t_twice

        ; No room in the clipboard: a box, and Cut leaves the text.
        inc     t_full
        lda     #0
        sta     t_errors
        KEY     KEY_LEFT, MOD_CBM
        COMMAND CM_CUT
        EXPECT  t_errors, 1
        EXPECT_WORD memo + M_LENGTH, 1200
        dec     t_full

        ; Too long to paste: refused whole, the selection kept.
        OPEN_FILE TEXT_SIZE - 598
        KEY     KEY_RIGHT, MOD_CBM
        COMMAND CM_PASTE
        EXPECT  t_errors, 1
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE - 598
        EXPECT_WORD memo + M_CURSOR, 1
        EXPECT_WORD memo + M_ANCHOR, 0
        EXPECT  t_open, 0
        KEY     KEY_RIGHT, MOD_CBM      ; one more replaced: it just fits
        COMMAND CM_PASTE
        EXPECT  t_errors, 1
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE

        ; Full: a character is refused, but replaces what is selected.
        KEY     'x', 0
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE
        KEY     KEY_LEFT, MOD_CBM
        KEY     KEY_LEFT, MOD_CBM
        KEY     'x', 0
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE - 1

        ; No memory to grow for a paste: a box, the text as it was.
        OPEN_FILE 300
        jsr     fill_heap
        COMMAND CM_PASTE
        EXPECT  t_errors, 1
        EXPECT  t_open, 0
        EXPECT_WORD memo + M_LENGTH, 300
        inc     t_check
        jsr     file_right

        ; Without the focus the three are disabled; with it as they were.
        ldx     #0
        lda     #SF_FOCUSED
        jsr     memo_set_state
        ENABLED 0, 0, 0
        ldx     #1
        lda     #SF_FOCUSED
        jsr     memo_set_state
        ENABLED 0, 0, 1
        EXPECT  held, 0

        ; Started without a document: nothing read, no name.
        lda     t_block
        ldx     t_block + 1
        jsr     mem_dispose_block
        jsr     drop_text
        jsr     no_name
        POKE_JMP select, t_select
        lda     #0
        sta     t_errors
        sta     t_asked
        sta     t_saves
        sta     t_front
        DOCUMENT t_sixteen
        lda     #T_OWNER
        ldx     #0
        jsr     t_start
        EXPECT  named, 0
        EXPECT_WORD memo + M_LENGTH, 0

        ; Started with one: read, its name the text's, its drive too.
        lda     #T_OWNER
        ldx     #9
        jsr     t_start
        jsr     t_reply
        EXPECT  owner, T_OWNER
        EXPECT  named, D_NAME + 16
        EXPECT  name, 'S'
        EXPECT  name + 15, 'B'
        EXPECT  name + 16, 0
        EXPECT  file + RQ_DEVICE, 9
        EXPECT  file + FL_TYPE, 'S'
        EXPECT  file + RQ_REPLY, <window
        ALSO    file + RQ_REPLY + 1, >window
        ALSO_WORD file + FL_NAME, name
        EXPECT_WORD memo + M_LENGTH, 300
        EXPECT  t_errors, 0
        inc     t_check
        jsr     file_right

        ; Told of one, for another application: nothing.
        DOCUMENT t_name
        TELL    T_OWNER + 1, 16
        EXPECT  named, D_NAME + 16
        EXPECT  t_front, 0
        EXPECT  event + EVENT_TYPE, EV_BROADCAST

        ; For it: forward, not asked as nothing changed, and read.
        TELL    T_OWNER, 16
        jsr     t_reply
        EXPECT  named, D_NAME + 6
        EXPECT  file + RQ_DEVICE, 16
        EXPECT  t_front, 1
        EXPECT  t_asked, 0
        EXPECT  event + EVENT_TYPE, EV_NOTHING

        ; The text changed: at Cancel it stays, name and drive too.
        DOCUMENT t_sixteen
        inc     memo + M_CHANGED
        lda     #CM_CANCEL
        sta     t_answer
        TELL    T_OWNER, 8
        EXPECT  t_asked, 1
        EXPECT  named, D_NAME + 6
        EXPECT  file + RQ_DEVICE, 16
        EXPECT  memo + M_CHANGED, 1
        ALSO    then, 0
        ALSO    busy, 0

        ; At Yes it is saved first (all of it, to its own drive), and not
        ; waited for; when the window hears that it is saved it gets the
        ; command that reads the document kept, from the document's drive.
        lda     #0
        sta     t_wrong
        lda     #CM_YES
        sta     t_answer
        TELL    T_OWNER, 8
        EXPECT  t_asked, 2
        ALSO    busy, IO_WRITE
        ALSO    then, CM_DOCUMENT
        ALSO    t_drive, 16
        ALSO    named, D_NAME + 6
        DOCUMENT t_name                 ; doc_name is another's by then
        jsr     t_reply
        EXPECT  t_saves, 1
        ALSO    t_sent, 1
        ALSO    t_sent_command, CM_DOCUMENT
        ALSO    then, 0
        ALSO    busy, IO_READ
        ALSO    t_drive, 8
        jsr     t_reply
        EXPECT  t_wrong, 0
        EXPECT  named, D_NAME + 16
        EXPECT  file + RQ_DEVICE, 8
        EXPECT  memo + M_CHANGED, 0
        ALSO    busy, 0
        ALSO    t_sent, 1

        ; The same with a text that has no name yet: the file dialog
        ; gives it one (t_name, on drive 8), and the document read after
        ; is still the one that was to be opened.
        jsr     no_name
        inc     memo + M_CHANGED
        DOCUMENT t_sixteen
        TELL    T_OWNER, 9
        ALSO    busy, IO_WRITE
        ALSO    named, D_NAME + 6
        ALSO    t_drive, 8
        jsr     t_reply
        ALSO    busy, IO_READ
        ALSO    t_drive, 9
        jsr     t_reply
        ALSO    named, D_NAME + 16
        ALSO    name, 'S'
        ALSO    file + RQ_DEVICE, 9
        ALSO    t_saves, 2
        ALSO    t_sent, 2
        ALSO    memo + M_CHANGED, 0
        lda     #8
        sta     file + RQ_DEVICE
        dec     t_saves
        dec     t_sent
        DOCUMENT t_sixteen

        ; At No it is not saved.
        DOCUMENT t_name
        inc     memo + M_CHANGED
        lda     #CM_NO
        sta     t_answer
        TELL    T_OWNER, 8
        jsr     t_reply
        EXPECT  t_saves, 1
        EXPECT  named, D_NAME + 6
        EXPECT  memo + M_CHANGED, 0
        EXPECT  t_errors, 0

        ; A document that is not there: a box that says so, no name, and
        ; no text: the one before made way for it.
        inc     t_failing
        TELL    T_OWNER, 8
        jsr     t_reply
        EXPECT  t_errors, 1
        ALSO_WORD t_said, not_found
        EXPECT  named, 0
        EXPECT_WORD memo + M_LENGTH, 0
        EXPECT  held, 0
        dec     t_failing

        ; From here a check's number is a group's: ALSO adds to it.
        ;
        ; A drive that takes its time, a file being read: the text is
        ; empty meanwhile, its handle as large as a text gets and held;
        ; the title says so, and the File menu's commands are disabled in
        ; the window's own set, as it is not selected.
        lda     #<memo
        sta     self
        lda     #>memo
        sta     self + 1
        lda     window + V_STATE
        and     #<~IN_USE
        sta     window + V_STATE
        inc     t_slow
        lda     #$FF
        sta     commands + FILE_BYTE
        BEGIN_OPEN 300
        EXPECT  busy, IO_READ
        ALSO_WORD window + W_TITLE, reading_title
        ALSO_WORD memo + M_LENGTH, 0
        ALSO    memo + M_SIZE + 1, >TEXT_SIZE
        ALSO    held, 1
        jsr     t_locked
        ALSO    commands + FILE_BYTE, <~FILE_BITS

        ; Nothing changes the text: a key, a paste, a press. None is taken.
        KEY     'x', 0
        EXPECT  event + EVENT_TYPE, EV_KEY_DOWN
        ALSO_WORD memo + M_LENGTH, 0
        COMMAND CM_PASTE
        ALSO_WORD memo + M_LENGTH, 0
        ALSO    t_open, 0
        lda     #EV_MOUSE_UP
        jsr     t_press
        ALSO    event + EVENT_TYPE, EV_MOUSE_DOWN

        ; The window does not close and the system does not quit, unasked;
        ; the File menu's commands do nothing; a document only brings the
        ; window forward.
        lda     t_asked
        sta     t_count
        REFUSED CM_CLOSE
        REFUSED CM_QUIT
        ALLOWED CM_OK
        lda     t_asked                 ; no one was asked
        cmp     t_count
        beq     :+
        jmp     t_fail
:
        lda     #0
        sta     t_saves
        sta     t_front
        sta     t_begun
        lda     #CM_SAVE
        jsr     t_file_command
        lda     #CM_OPEN
        jsr     t_file_command
        EXPECT  t_saves, 0
        ALSO    t_begun, 0
        DOCUMENT t_sixteen
        TELL    T_OWNER, 9
        EXPECT  t_front, 1
        ALSO    named, D_NAME + 6
        ALSO    file + RQ_DEVICE, 8
        ALSO    busy, IO_READ
        ALSO    t_begun, 0
        ALSO    then, 0

        ; Done: the text is the file, its handle what it needs and let go;
        ; the title and the commands are back.
        jsr     t_reply
        EXPECT  busy, 0
        ALSO_WORD window + W_TITLE, title
        ALSO_WORD memo + M_LENGTH, 300
        ALSO    memo + M_SIZE + 1, 2
        ALSO    named, D_NAME + 6
        ALSO    commands + FILE_BYTE, $FF
        ALSO    t_errors, 0
        inc     t_check
        jsr     file_right

        ; Being written: the same, the text shown as it is and changed
        ; until it is written.
        inc     memo + M_CHANGED
        lda     #0
        sta     t_wrong
        jsr     save_file
        EXPECT  busy, IO_WRITE
        ALSO_WORD window + W_TITLE, saving_title
        ALSO    held, 1
        ALSO    commands + FILE_BYTE, <~FILE_BITS
        KEY     'x', 0
        ALSO_WORD memo + M_LENGTH, 300
        REFUSED CM_CLOSE
        ALSO    memo + M_CHANGED, 1
        jsr     t_reply
        EXPECT  busy, 0
        ALSO    memo + M_CHANGED, 0
        ALSO    t_wrong, 0
        ALSO_WORD t_at, 300
        ALSO    held, 0
        ALSO_WORD window + W_TITLE, title
        ALSO    commands + FILE_BYTE, $FF
        ALLOWED CM_CLOSE

        ; A reply with nothing begun is not the window's: not taken.
        jsr     t_reply
        EXPECT  event + EVENT_TYPE, EV_BROADCAST
        ALSO    t_errors, 0

        ; The window selected: the set in force is its own, and the five
        ; commands are disabled and enabled there.
        lda     window + V_STATE
        ora     #IN_USE
        sta     window + V_STATE
        lda     #1
        ldx     #FILE_COMMANDS - 1
@on:
        sta     t_file,x
        dex
        bpl     @on
        jsr     save_file
        EXPECT  t_file, 0
        ALSO    t_file + 1, 0
        ALSO    t_file + 2, 0
        ALSO    t_file + 4, 0
        ALSO    commands + FILE_BYTE, $FF
        TELL    T_OWNER + 1, 8          ; an event meanwhile: still off
        ALSO    t_file, 0
        jsr     t_reply
        EXPECT  t_file, 1
        ALSO    t_file + 1, 1
        ALSO    t_file + 2, 1
        ALSO    t_file + 4, 1
        dec     t_slow

        ; A file that cannot be written: a box, the text still changed,
        ; its name kept.
        inc     memo + M_CHANGED
        inc     t_failing
        jsr     t_save
        EXPECT  t_errors, 1
        ALSO_WORD t_said, not_written
        ALSO    memo + M_CHANGED, 1
        ALSO    named, D_NAME + 6
        ALSO    held, 0

        ; Closing, and Yes: the save is begun and not waited for, so the
        ; window stays for now. As it fails a box says so, and the window
        ; is not told to close after all.
        lda     #0
        sta     t_sent
        lda     #CM_YES
        sta     t_answer
        REFUSED CM_CLOSE
        ALSO    busy, IO_WRITE
        ALSO    then, CM_CLOSE
        ALSO    t_errors, 1
        REFUSED CM_CLOSE                ; nor while it is written: unasked
        ALSO    then, CM_CLOSE
        jsr     t_reply
        EXPECT  t_errors, 2
        ALSO    busy, 0
        ALSO    held, 0
        ALSO    then, 0
        ALSO    t_sent, 0
        ALSO    memo + M_CHANGED, 1

        ; Once it works the window gets CM_CLOSE when the text is saved,
        ; and then it may close.
        dec     t_failing
        lda     #0
        sta     t_wrong
        REFUSED CM_CLOSE
        jsr     t_reply
        EXPECT  t_sent, 1
        ALSO    t_sent_command, CM_CLOSE
        ALSO    then, 0
        ALSO    memo + M_CHANGED, 0
        ALSO    t_wrong, 0
        ALSO    busy, 0
        ALSO    t_errors, 2
        ALLOWED CM_CLOSE
        ALSO    t_sent, 1

        ; Quitting, and Yes: the same, and then Notepad is quit.
        inc     memo + M_CHANGED
        REFUSED CM_QUIT
        ALSO    then, CM_DOC_QUIT
        ALSO    t_quits, 0
        jsr     t_reply
        EXPECT  t_sent, 2
        ALSO    t_sent_command, CM_DOC_QUIT
        ALSO    t_quits, 1
        ALSO    memo + M_CHANGED, 0
        ALLOWED CM_QUIT

        ; File, Open, and Yes: the text is saved, then the name is asked
        ; for and that file read.
        inc     memo + M_CHANGED
        lda     #<300
        sta     t_size
        lda     #0
        sta     t_saves
        sta     t_begun
        lda     #CM_OPEN
        jsr     t_file_command
        EXPECT  busy, IO_WRITE
        ALSO    then, CM_OPEN
        ALSO    t_begun, 1
        jsr     t_reply
        EXPECT  t_sent, 3
        ALSO    t_sent_command, CM_OPEN
        ALSO    busy, IO_READ
        ALSO    t_begun, 2
        ALSO    t_saves, 1
        jsr     t_reply
        EXPECT  busy, 0
        ALSO_WORD memo + M_LENGTH, 300
        ALSO    memo + M_CHANGED, 0
        ALSO    then, 0

        ; A text with no name, and the file dialog cancelled: nothing is
        ; saved, and nothing follows a later save.
        jsr     no_name
        inc     memo + M_CHANGED
        inc     t_no_name
        REFUSED CM_CLOSE
        ALSO    busy, 0
        ALSO    then, 0
        ALSO    t_begun, 2
        dec     t_no_name
        jsr     t_save                  ; named by the dialog
        EXPECT  t_sent, 3
        ALSO    named, D_NAME + 6
        ALSO    memo + M_CHANGED, 0

        ; Cancel: nothing begun, the window stays; No: it may close, the
        ; text as it is.
        inc     memo + M_CHANGED
        lda     #CM_CANCEL
        sta     t_answer
        REFUSED CM_CLOSE
        ALSO    busy, 0
        ALSO    then, 0
        lda     #CM_NO
        sta     t_answer
        ALLOWED CM_CLOSE
        ALSO    busy, 0
        ALSO    then, 0
        ALSO    t_begun, 3
        ALSO    memo + M_CHANGED, 1
        dec     memo + M_CHANGED

        ; A disk without room for it: the box says that.
        lda     #3
        sta     t_failing
        lda     #0
        sta     t_errors
        inc     memo + M_CHANGED
        jsr     t_save
        EXPECT  t_errors, 1
        ALSO_WORD t_said, disk_full
        ALSO    memo + M_CHANGED, 1
        dec     memo + M_CHANGED

        ; Every request went well, but the drive's status after them is an
        ; error: not written.
        lda     #2
        sta     t_failing
        lda     #0
        sta     t_errors
        inc     memo + M_CHANGED
        jsr     t_save
        EXPECT  t_errors, 1
        ALSO_WORD t_said, not_written
        ALSO    memo + M_CHANGED, 1

        ; Nor read: what came is there, without a name.
        OPEN_FILE 300
        EXPECT  t_errors, 1
        ALSO_WORD t_said, not_read
        ALSO    named, 0
        ALSO_WORD memo + M_LENGTH, 300

        ; No file of that name: the box says that.
        lda     #1
        sta     t_failing
        OPEN_FILE 300
        EXPECT  t_errors, 1
        ALSO_WORD t_said, not_found
        ALSO_WORD memo + M_LENGTH, 0
        ALSO    memo + M_SIZE + 1, 1

        ; Told while another window is the one in use: the box waits until
        ; the window is selected and gets an event, whose place it takes;
        ; it is shown once.
        lda     window + V_STATE
        and     #<~IN_USE
        sta     window + V_STATE
        OPEN_FILE 300
        EXPECT  t_errors, 0
        ALSO    named, 0
        ALSO    busy, 0
        TELL    T_OWNER + 1, 8
        ALSO    t_errors, 0
        lda     window + V_STATE
        ora     #IN_USE
        sta     window + V_STATE
        DOCUMENT t_name
        lda     #0
        sta     t_begun
        TELL    T_OWNER, 8              ; not opened: the box came first
        EXPECT  t_errors, 1
        ALSO_WORD t_said, not_found
        ALSO    named, 0
        ALSO    t_begun, 0
        TELL    T_OWNER + 1, 8
        ALSO    t_errors, 1

        ; Another file begun before the box could be shown takes its place:
        ; the reply gets through, and nothing is said of the file before.
        lda     window + V_STATE
        and     #<~IN_USE
        sta     window + V_STATE
        OPEN_FILE 300
        EXPECT  t_errors, 0
        ALSO    named, 0
        dec     t_failing
        inc     t_slow
        DOCUMENT t_name
        TELL    T_OWNER, 8
        lda     window + V_STATE
        ora     #IN_USE
        sta     window + V_STATE
        ALSO    busy, IO_READ
        jsr     t_reply
        EXPECT  busy, 0
        ALSO_WORD memo + M_LENGTH, 300
        ALSO    named, D_NAME + 6
        dec     t_slow
        TELL    T_OWNER + 1, 8
        ALSO    t_errors, 0
        inc     t_failing

        ; Told under a dialog of the system's, where the window is selected
        ; but has no focus: no box there, and the commands enabled there
        ; are put back as they were when the dialog ends. With the focus
        ; again, the next event enables them and shows the box.
        lda     window + V_STATE
        ora     #IN_USE
        sta     window + V_STATE
        inc     t_failing               ; 2: written, but the status says no
        inc     t_slow
        jsr     save_file
        EXPECT  busy, IO_WRITE
        ALSO    t_file, 0
        lda     window + V_STATE
        and     #<~SF_FOCUSED
        sta     window + V_STATE
        jsr     t_reply
        EXPECT  busy, 0
        ALSO    t_errors, 0
        lda     #0                      ; the dialog ends
        ldx     #FILE_COMMANDS - 1
@back:
        sta     t_file,x
        dex
        bpl     @back
        TELL    T_OWNER + 1, 8          ; no focus yet: nothing
        ALSO    t_errors, 0
        ALSO    t_file, 0
        lda     window + V_STATE
        ora     #SF_FOCUSED
        sta     window + V_STATE
        TELL    T_OWNER + 1, 8
        EXPECT  t_errors, 1
        ALSO_WORD t_said, not_written
        ALSO    t_file, 1
        ALSO    t_file + 4, 1
        dec     t_failing
        dec     t_slow
        lda     #0
        sta     t_errors

        ; What follows a save waits for the focus as a box does: told
        ; that the text is saved while another window is the one in use,
        ; the window gets its command with the next event once it is in
        ; use again, in that event's place.
        dec     t_failing
        lda     #0
        sta     t_sent
        inc     memo + M_CHANGED
        lda     #CM_YES
        sta     t_answer
        REFUSED CM_CLOSE
        lda     window + V_STATE
        and     #<~IN_USE
        sta     window + V_STATE
        jsr     t_reply
        EXPECT  t_sent, 0
        ALSO    then, CM_CLOSE
        ALSO    busy, 0
        ALSO    memo + M_CHANGED, 0
        TELL    T_OWNER + 1, 8
        ALSO    t_sent, 0
        lda     window + V_STATE
        ora     #IN_USE
        sta     window + V_STATE
        lda     #0
        sta     t_front
        DOCUMENT t_name
        TELL    T_OWNER, 8              ; not opened: the command came first
        EXPECT  t_sent, 1
        ALSO    t_sent_command, CM_CLOSE
        ALSO    then, 0
        ALSO    t_front, 0
        ALSO    busy, 0
        TELL    T_OWNER + 1, 8
        ALSO    t_sent, 1
        lda     #CM_NO
        sta     t_answer

        ; RUN/STOP while a file is read cancels the file, and the key is
        ; taken: at once nothing of the file is kept, the text has no
        ; name and no memory, the title and the commands are back, and no
        ; box comes. The window is not told of that file any more. While
        ; a file is written, and with none, the key does nothing.
        inc     t_slow
        BEGIN_OPEN 300
        EXPECT  busy, IO_READ
        ALSO    t_file, 0
        jsr     t_stop
        ALSO    t_cancelled, 1
        ALSO    event + EVENT_TYPE, EV_NOTHING
        ALSO    busy, 0
        ALSO_WORD memo + M_LENGTH, 0
        ALSO    memo + M_SIZE + 1, 0
        ALSO    block + 1, 0
        ALSO    named, 0
        ALSO    t_errors, 0
        ALSO_WORD window + W_TITLE, title
        ALSO    held, 0
        ALSO    t_file, 1
        jsr     t_reply
        EXPECT  event + EVENT_TYPE, EV_BROADCAST
        ALSO    busy, 0
        TYPE    "ab"                    ; and the text is typed in as ever
        ALSO_WORD memo + M_LENGTH, 2
        ALSO    memo + M_SIZE + 1, 1
        jsr     save_file
        EXPECT  busy, IO_WRITE
        jsr     t_stop
        ALSO    t_cancelled, 1
        ALSO    event + EVENT_TYPE, EV_KEY_DOWN
        jsr     t_reply
        ALSO    busy, 0
        ALSO    named, D_NAME + 6
        jsr     t_stop
        ALSO    t_cancelled, 1
        dec     t_slow

        ; New (in no menu of Notepad's yet, but a document window's all the
        ; same): asked first; then no text, no name, no memory held.
        inc     memo + M_CHANGED
        lda     #CM_CANCEL
        sta     t_answer
        lda     #CM_NEW
        jsr     t_file_command
        EXPECT  named, D_NAME + 6
        ALSO_WORD memo + M_LENGTH, 2
        lda     #CM_NO
        sta     t_answer
        lda     #CM_NEW
        jsr     t_file_command
        EXPECT  named, 0
        ALSO    name, 'U'
        ALSO_WORD memo + M_LENGTH, 0
        ALSO    memo + M_CHANGED, 0
        ALSO    block + 1, 0
        ALSO    held, 0
        ALSO    busy, 0

        ; Memory for three pages only: a longer file's start, a box, no
        ; name.
        jsr     drop_text
        jsr     mem_largest
        sec
        sbc     #<1000
        tay
        txa
        sbc     #>1000
        tax
        tya
        ldy     #T_OWNER + 1
        jsr     mem_new_block
        bcc     :+
        jmp     t_fail
:       sta     t_block
        stx     t_block + 1
        OPEN_FILE 2000
        EXPECT  t_errors, 1
        ALSO_WORD t_said, not_all
        ALSO    named, 0
        ALSO_WORD memo + M_LENGTH, 768
        ALSO    memo + M_SIZE + 1, 3
        inc     t_check
        jsr     file_right
        lda     t_block
        ldx     t_block + 1
        jsr     mem_dispose_block

        lda     #0
        tax
        jmp     _exit

t_document:
        sta     t_to
        stx     t_to + 1
        ldy     #16
@char:
        lda     (t_to),y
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
        jmp     window_event

t_select:
        inc     t_front
        rts

; widget_find: FILEDLG or SCROLLBAR by its name's first letter, with the
; one entry used; a class anywhere.
t_widget:
        sta     r0
        stx     r0 + 1
        ldy     #0
        lda     (r0),y
        cmp     #'S'
        beq     @bar
        lda     #<t_dialog
        ldx     #>t_dialog
        rts
@bar:
        lda     #<t_bar
        ldx     #>t_bar
        rts
t_dialog:   jmp t_fd_run
t_bar:      jmp t_done
        .assert FD_RUN = 0 && SB_SET = 0, error, "t_widget's entries"

; ------------------------------------------------------------------------
; The checks' helpers for the selection.
; ------------------------------------------------------------------------
t_empty:
        sec
        rts

t_key:
        sta     event + EVENT_CODE
        stx     event + EVENT_MODS
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
        jmp     text_event

t_command:
        sta     event + EVENT_COMMAND
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        jmp     text_event

; A press where MOUSE put the mouse; then the event in A: a move is to
; column 4 of the first line.
t_press:
        sta     t_event
        lda     #EV_MOUSE_DOWN
        sta     event + EVENT_TYPE
        jmp     text_event

t_get_event:
        lda     t_event
        sta     event + EVENT_TYPE
        lda     #4
        sta     rel_x
        lda     #EV_MOUSE_UP            ; then the button is let go
        sta     t_event
        rts

memo_drag_held:
        jsr     hold
        jsr     memo_drag
        jmp     let_go

t_type:
        sta     t_block
        stx     t_block + 1
        sty     t_left
        lda     t_block
        sta     @from + 1
        lda     t_block + 1
        sta     @from + 2
        lda     #0
        sta     t_left + 1
@char:
        ldy     t_left + 1
@from:
        lda     $FFFF,y
        ldx     #0
        jsr     t_key
        inc     t_left + 1
        dec     t_left
        bne     @char
        rts

t_same:
        sta     @with + 1
        stx     @with + 2
        sty     t_left
        cpy     memo + M_LENGTH
        bne     @no
        lda     memo + M_LENGTH + 1
        bne     @no
        jsr     hold
        lda     memo + M_TEXT
        sta     t_to
        lda     memo + M_TEXT + 1
        sta     t_to + 1
        ldy     #0
@byte:
        lda     (t_to),y
@with:
        cmp     $FFFF,y
        bne     @no
        iny
        cpy     t_left
        bne     @byte
        jmp     let_go
@no:
        jmp     t_fail

; Fails unless the text is the file's 600 bytes twice.
t_twice:
        inc     t_check
        jsr     hold
        lda     memo + M_TEXT
        sta     t_to
        lda     memo + M_TEXT + 1
        sta     t_to + 1
        ldx     #2
@time:
        lda     #0
        sta     t_at
        sta     t_at + 1
@byte:
        jsr     t_byte
        ldy     #0
        cmp     (t_to),y
        beq     :+
        jmp     t_fail
:       inc     t_to
        bne     :+
        inc     t_to + 1
:       inc     t_at
        bne     :+
        inc     t_at + 1
:       lda     t_at
        cmp     #<600
        bne     @byte
        lda     t_at + 1
        cmp     #>600
        bne     @byte
        dex
        bne     @time
        jmp     let_go

; RUN/STOP, to the window.
t_stop:
        lda     #KEY_STOP
        sta     event + EVENT_CODE
        lda     #0
        sta     event + EVENT_MODS
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
        jmp     window_event

; io_cancel: only the window's file may be cancelled. It is taken back
; before it was done, a part of the file read.
t_cancel:
        cmp     #<file
        bne     @wrong
        cpx     #>file
        bne     @wrong
        inc     t_cancelled
        lda     #100
        sta     file + RQ_ACTUAL
        rts
@wrong:
        jmp     t_fail

; command_enabled, of the File menu's commands only.
t_is_enabled:
        sec
        sbc     #CM_NEW
        tay
        lda     t_file,y
        cmp     #1                      ; C set when it is
        rts

t_enable:
        ldx     #1
        bne     t_enabling              ; always
t_disable:
        ldx     #0
t_enabling:
        cmp     #CM_NEW
        bcs     @file
        sec
        sbc     #CM_CUT
        tay
        txa
        sta     t_enabled,y
        rts
@file:
        sbc     #CM_NEW                 ; C set
        tay
        txa
        sta     t_file,y
        rts

t_clear:
        lda     #EV_NOTHING
        sta     event + EVENT_TYPE
        rts

; The clipboard, never both open and new; the text may not be locked then,
; as the allocator could not move it.
t_clip_new:
        ldy     t_full
        bne     @no
        ldy     held
        bne     @fail
        sta     t_clip + CL_LENGTH
        stx     t_clip + CL_LENGTH + 1
        inc     t_new
        lda     #<t_clip
        ldx     #>t_clip
        clc
        rts
@no:
        sec
        rts
@fail:
        jmp     t_fail

t_clip_done:
        dec     t_new
        bne     t_clip_wrong
        lda     #CLIP_TEXT
        sta     clip_type
        rts

t_clip_open:
        lda     t_new
        ora     t_open
        bne     t_clip_wrong
        inc     t_open
        lda     #<t_clip
        ldx     #>t_clip
        clc
        rts

t_clip_close:
        dec     t_open
        bne     t_clip_wrong
        rts
t_clip_wrong:
        jmp     t_fail

t_fail:
        lda     t_check
        bne     :+
        lda     #98                     ; while typing, before the first
:       ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Types A/X (low, high) characters: 'A' plus the length's low 4 bits.
; ------------------------------------------------------------------------
type:
        sta     t_count
        stx     t_count + 1
@key:
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
        lda     #0
        sta     event + EVENT_MODS
        lda     memo + M_LENGTH
        and     #$0F
        ora     #'A'
        sta     event + EVENT_CODE
        jsr     text_event
        lda     t_count
        bne     :+
        dec     t_count + 1
:       dec     t_count
        lda     t_count
        ora     t_count + 1
        bne     @key
        rts

; ------------------------------------------------------------------------
; Takes all of the heap's largest room, in t_block.
; ------------------------------------------------------------------------
fill_heap:
        jsr     mem_largest
        ldy     #T_OWNER + 1
        jsr     mem_new_block
        bcs     @no
        sta     t_block
        stx     t_block + 1
        rts
@no:
        jmp     t_fail

; ------------------------------------------------------------------------
; Fails unless the text is as type (text_right) or the file (file_right)
; has it, and unlocked after.
; ------------------------------------------------------------------------
text_right:
        lda     #0
        beq     right
file_right:
        lda     #1
right:
        sta     t_wrong
        jsr     hold
        jsr     t_locked
        lda     memo + M_TEXT
        sta     t_to
        lda     memo + M_TEXT + 1
        sta     t_to + 1
        lda     #0
        sta     t_count
        sta     t_count + 1
@byte:
        lda     t_count
        ldx     t_wrong
        bne     @file
        and     #$0F
        ora     #'A'
        bne     @compare
@file:
        clc
        adc     t_count + 1
@compare:
        ldy     #0
        cmp     (t_to),y
        bne     @no
        inc     t_to
        bne     :+
        inc     t_to + 1
:       inc     t_count
        bne     :+
        inc     t_count + 1
:       lda     t_count
        cmp     memo + M_LENGTH
        bne     @byte
        lda     t_count + 1
        cmp     memo + M_LENGTH + 1
        bne     @byte
        jsr     let_go
        lda     held
        bne     @no
        jsr     t_flags
        and     #BF_LOCKED
        bne     @no
        rts
@no:
        jmp     t_fail

; ------------------------------------------------------------------------
; @return A  the text's block's flags
; ------------------------------------------------------------------------
t_flags:
        lda     block
        sta     r0
        lda     block + 1
        sta     r0 + 1
        ldy     #0
        lda     (r0),y
        sec
        sbc     #HEADER
        sta     r1
        iny
        lda     (r0),y
        sbc     #0
        sta     r1 + 1
        ldy     #H_FLAGS
        lda     (r1),y
        rts

; Keeps the first row's first cell; the text must be locked.
t_row:
        txa
        bne     t_locked
        lda     buf_code
        sta     t_first
t_locked:
        jsr     t_flags
        and     #BF_LOCKED
        beq     :+
        rts
:       jmp     t_fail

; ------------------------------------------------------------------------
; Draws self when it is the memo; inside an event, that unlocks nothing.
; ------------------------------------------------------------------------
t_at_cell:
        stx     t_cell
        sta     t_cell + 1
        rts

t_draw_view:
        lda     self
        cmp     #<memo
        bne     t_done
        lda     self + 1
        cmp     #>memo
        bne     t_done
        ldx     block + 1
        beq     t_done                  ; no text: nothing to lock
        jsr     draw_memo
        lda     held
        bne     t_locked
t_done:
        rts

t_no:
        inc     t_asked
        lda     t_answer
        rts

; Only the memo is ever the target.
t_target:
        sta     t_call + 1
        stx     t_call + 2
        lda     self
        pha
        lda     self + 1
        pha
        lda     target
        sta     self
        lda     target + 1
        sta     self + 1
t_call: jsr     $0000
        jmp     self_back

t_box:
        sta     t_said
        stx     t_said + 1
        inc     t_errors
        sec
        rts

t_fd_run:
        lda     t_no_name
        beq     :+
        lda     #CM_CANCEL
        rts
:       ldy     #$FF
@char:
        iny
        lda     t_name,y
        sta     (r1),y
        bne     @char
        lda     #8
        sta     r2
        lda     #CM_OK
        rts

; ------------------------------------------------------------------------
; read_file and write_file: the kernel reads or writes the whole file, at
; once, and notes in the block which it was asked: one file
; of t_size bytes, at most RQ_LENGTH bytes to or from RQ_DATA. A read is
; IO_OK when the file ends in them, IO_TOO_LONG when it goes on; with
; t_broken it fails after 256 bytes. With t_failing 1 there is no file,
; and nothing is read or written; with 2 all goes well but the drive's
; status after it is an error. A slow drive (t_slow) leaves the block not
; done: t_reply ends that. Only the window's file block may come, with
; the text held.
; ------------------------------------------------------------------------
t_read_file:
        ldy     #IO_READ
        bne     t_whole_file            ; always
t_write_file:
        ldy     #IO_WRITE
t_whole_file:
        sty     file + RQ_COMMAND
        cmp     #<file
        bne     @fail
        cpx     #>file
        bne     @fail
        lda     held
        bne     :+
@fail:
        jmp     t_fail
:       inc     t_begun
        lda     file + RQ_DEVICE
        sta     t_drive
        lda     #0
        sta     t_at
        sta     t_at + 1
        lda     file + RQ_DATA
        sta     t_to
        lda     file + RQ_DATA + 1
        sta     t_to + 1
        lda     file + RQ_LENGTH
        sta     t_left
        lda     file + RQ_LENGTH + 1
        sta     t_left + 1
        lda     file + RQ_COMMAND
        cmp     #IO_WRITE
        bne     :+
        inc     t_saves
:       lda     #IO_NO_FILE
        ldx     t_failing
        cpx     #1
        beq     @refused
        lda     #IO_FULL                ; refused: nothing of it is written
        cpx     #3
        bne     @byte
@refused:
        jmp     @done

@byte:
        lda     file + RQ_COMMAND
        cmp     #IO_WRITE
        beq     @more
        lda     t_at                    ; read: the file ends here
        cmp     t_size
        lda     t_at + 1
        sbc     t_size + 1
        bcs     @ok
@more:
        lda     t_left
        ora     t_left + 1
        bne     @one
        lda     file + RQ_COMMAND       ; all written; or the buffer is full
        cmp     #IO_WRITE
        beq     @ok
        lda     #IO_TOO_LONG
        bne     @said                   ; always
@one:
        lda     file + RQ_COMMAND
        cmp     #IO_WRITE
        beq     @write
        lda     t_broken
        beq     @read
        lda     t_at + 1
        beq     @read
        lda     #IO_TIMEOUT
        bne     @done                   ; always
@read:
        jsr     t_byte
        ldy     #0
        sta     (t_to),y
        jmp     @next
@write:
        jsr     t_byte
        ldy     #0
        cmp     (t_to),y
        beq     @next
        inc     t_wrong
@next:
        inc     t_to
        bne     :+
        inc     t_to + 1
:       inc     t_at
        bne     :+
        inc     t_at + 1
:       lda     t_left
        bne     :+
        dec     t_left + 1
:       dec     t_left
        jmp     @byte

@ok:
        lda     #IO_OK
@said:
        ldx     t_failing
        cpx     #2
        bne     @done
        lda     #IO_DRIVE
@done:
        sta     file + RQ_ERROR
        lda     t_at
        sta     file + RQ_ACTUAL
        lda     t_at + 1
        sta     file + RQ_ACTUAL + 1
        ldx     #1
        lda     t_slow
        beq     :+
        dex
:       stx     file + RQ_DONE
        rts

; ------------------------------------------------------------------------
; The window is told that its file is done, as the desktop tells it:
; CM_IO_DONE with self the window.
; ------------------------------------------------------------------------
t_reply:
        lda     self
        pha
        lda     self + 1
        pha
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        lda     #1
        sta     file + RQ_DONE
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_IO_DONE
        sta     event + EVENT_COMMAND
        lda     #<file
        sta     event + EVENT_INFO
        lda     #>file
        sta     event + EVENT_INFO + 1
        jsr     window_event
        pla
        sta     self + 1
        pla
        sta     self
        rts

; File, Save, and the reply.
t_save:
        jsr     save_file
        jmp     t_reply

; A command of the File menu, to the window.
t_file_command:
        sta     event + EVENT_COMMAND
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        jmp     window_event

; ------------------------------------------------------------------------
; send_message: only a command for the window, with the window as its
; info, may be sent. The window gets it at once, event kept, as the
; desktop does it.
; ------------------------------------------------------------------------
t_send:
        cmp     #EV_COMMAND
        bne     @fail
        ldy     r1
        cpy     #<window
        bne     @fail
        ldy     r1 + 1
        cpy     #>window
        beq     :+
@fail:
        jmp     t_fail
:       inc     t_sent
        stx     t_sent_command
        ldy     #3
@keep:
        lda     event,y
        pha
        dey
        bpl     @keep
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        stx     event + EVENT_COMMAND
        lda     r1
        sta     event + EVENT_INFO
        lda     r1 + 1
        sta     event + EVENT_INFO + 1
        jsr     window_event
        ldy     #0
@back:
        pla
        sta     event,y
        iny
        cpy     #4
        bcc     @back
        .assert EVENT_SIZE = 4, error
        sec
        rts

; app_quit: counted.
t_quit:
        cpy     #T_OWNER
        beq     :+
        jmp     t_fail
:
        inc     t_quits
        rts

t_byte:
        lda     t_at
        clc
        adc     t_at + 1
        rts

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts Notepad (init) as when it was just loaded: init's code, which its
; variables take, is put back first.
; ------------------------------------------------------------------------
t_start:
        pha
        ldy     #OVER_INIT - init - 1
@back:
        lda     t_init,y
        sta     init,y
        dey
        bpl     @back
        pla
        jmp     init

        .segment "BSS"

t_init:     .res OVER_INIT - init
