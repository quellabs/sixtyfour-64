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
; The desktop's jump table is a stand-in, every entry doing nothing but
; error_box (counted), message_box (answers t_answer: No at first),
; target_call (the routine called), draw_view (draws the memo) and
; write_row (checks that the text is locked while it is drawn). fd_run
; chooses t_name; do_io plays a drive with one file of t_size bytes, byte
; n being n + its high byte.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed (98: before the first).
;
; links: ../tests/memtable memory kext zp

        .include "../apps/notepad.s"

        .export _main
        .import _exit
        .import mem_table, mem_init

HEAP            = 6144
T_OWNER         = 20
T_ERROR         = 99            ; do_io's failure
CLIP            = CL_DATA + 1000

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "ZEROPAGE"

t_to:       .res 2

        .segment "RODATA"

t_name:     .byte "LETTER", 0
t_not_found: .byte "62,FILE NOT FOUND,00,00", 0
t_sixteen:  .byte "SIXTEENLETTERSAB", 0

        .segment "BSS"

t_check:    .res 1
t_errors:   .res 1              ; the boxes shown
t_size:     .res 2              ; the file's bytes
t_at:       .res 2              ; the next one read or written
t_left:     .res 2              ; the request's bytes to go
t_broken:   .res 1              ; not 0: reading fails after the first piece
t_wrong:    .res 1              ; the bytes written that were not the file's
t_count:    .res 2
t_block:    .res 2
t_first:    .res 1              ; the first cell drawn last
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

.macro OPEN_FILE length
        lda     #<(length)
        sta     t_size
        lda     #>(length)
        sta     t_size + 1
        lda     #0
        sta     t_errors
        jsr     open_file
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
        POKE_JMP fd_run, t_fd_run
        POKE_JMP bar_set, t_done
        POKE_JMP draw_view, t_draw_view
        POKE_JMP message_box, t_no
        POKE_JMP target_call, t_target
        POKE_JMP write_row, t_row
        POKE_JMP enable_command, t_enable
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
        lda     #0
        sta     t_check
        sta     t_errors
        sta     t_broken
        sta     t_failing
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
        EXPECT  named, 6
        EXPECT  t_errors, 0
        inc     t_check
        jsr     file_right

        ; 22-24: saved: all of it, nothing else.
        lda     #0
        sta     t_wrong
        jsr     save_file
        EXPECT  t_wrong, 0
        EXPECT_WORD t_at, 300

        ; 25-29: a file of just TEXT_SIZE: all of it.
        OPEN_FILE TEXT_SIZE
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE
        EXPECT  named, 6
        EXPECT  t_errors, 0
        inc     t_check
        jsr     file_right

        ; 30-34: a byte longer: its start, a box, no name.
        OPEN_FILE TEXT_SIZE + 1
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE
        EXPECT  named, 0
        EXPECT  t_errors, 1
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
        EXPECT  named, 6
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
        jsr     draw_text
        EXPECT  t_first, 'A'
        lda     #1
        sta     cursor_on
        lda     memo + V_STATE
        ora     #SF_FOCUSED
        sta     memo + V_STATE
        jsr     draw_text
        EXPECT  t_first, 'A' | REVERSED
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
        KEY     KEY_CLEAR, 0
        EXPECT_WORD memo + M_TOP, 0
        MOUSE   1, 18
        jsr     memo_drag_held
        EXPECT_WORD memo + M_CURSOR, 49 ; line 16, column 1
        EXPECT_WORD memo + M_TOP, 3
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
        POKE_JMP widget_find, t_widget
        POKE_JMP select, t_select
        lda     #0
        sta     t_errors
        sta     t_asked
        sta     t_saves
        sta     t_front
        DOCUMENT t_sixteen
        lda     #T_OWNER
        ldx     #0
        jsr     init
        EXPECT  named, 0
        EXPECT_WORD memo + M_LENGTH, 0

        ; Started with one: read, its name the text's, its drive too.
        lda     #T_OWNER
        ldx     #9
        jsr     init
        EXPECT  owner, T_OWNER
        EXPECT  named, 16
        EXPECT  name, 'S'
        EXPECT  name + 15, 'B'
        EXPECT  name + 16, 0
        EXPECT  open_rq + RQ_DEVICE, 9
        EXPECT  read_rq + RQ_DEVICE, 9
        EXPECT_WORD memo + M_LENGTH, 300
        EXPECT  t_errors, 0
        inc     t_check
        jsr     file_right

        ; Told of one, for another application: nothing.
        DOCUMENT t_name
        TELL    T_OWNER + 1, 16
        EXPECT  named, 16
        EXPECT  t_front, 0
        EXPECT  event + EVENT_TYPE, EV_BROADCAST

        ; For it: forward, not asked as nothing changed, and read.
        TELL    T_OWNER, 16
        EXPECT  named, 6
        EXPECT  open_rq + RQ_DEVICE, 16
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
        EXPECT  named, 6
        EXPECT  open_rq + RQ_DEVICE, 16
        EXPECT  memo + M_CHANGED, 1

        ; At Yes it is saved first (all of it), then the document read.
        lda     #0
        sta     t_wrong
        lda     #CM_YES
        sta     t_answer
        TELL    T_OWNER, 8
        EXPECT  t_asked, 2
        EXPECT  t_saves, 1
        EXPECT  t_wrong, 0
        EXPECT  named, 16
        EXPECT  open_rq + RQ_DEVICE, 8
        EXPECT  memo + M_CHANGED, 0

        ; At No it is not saved.
        DOCUMENT t_name
        inc     memo + M_CHANGED
        lda     #CM_NO
        sta     t_answer
        TELL    T_OWNER, 8
        EXPECT  t_saves, 1
        EXPECT  named, 6
        EXPECT  memo + M_CHANGED, 0
        EXPECT  t_errors, 0

        ; A document that is not there: a box, no name, the text stays.
        inc     t_failing
        TELL    T_OWNER, 8
        EXPECT  t_errors, 1
        EXPECT  named, 0
        EXPECT_WORD memo + M_LENGTH, 300
        EXPECT  held, 0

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
        jmp     notepad_handle_event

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

t_enable:
        ldx     #1
        bne     t_enabling              ; always
t_disable:
        ldx     #0
t_enabling:
        sec
        sbc     #CM_CUT
        tay
        txa
        sta     t_enabled,y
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
t_draw_view:
        lda     self
        cmp     #<memo
        bne     t_done
        lda     self + 1
        cmp     #>memo
        bne     t_done
        ldx     block + 1
        beq     t_done                  ; no text: nothing to lock
        jsr     draw_text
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
        ldy     target
        sty     self
        ldy     target + 1
        sty     self + 1
        sta     t_call + 1
        stx     t_call + 2
t_call: jmp     $0000

t_box:
        inc     t_errors
        sec
        rts

t_status:
        lda     #<t_not_found
        sta     r1
        lda     #>t_not_found
        sta     r1 + 1
        lda     t_failing
        cmp     #1
        rts

t_fd_run:
        ldy     #$FF
@char:
        iny
        lda     t_name,y
        sta     chosen,y
        bne     @char
        lda     #8
        sta     r2
        lda     #CM_OK
        rts

; ------------------------------------------------------------------------
; The drive: at most RQ_LENGTH bytes to or from RQ_DATA.
; ------------------------------------------------------------------------
t_do_io:
        sta     r0
        stx     r0 + 1
        ldy     #RQ_COMMAND
        lda     (r0),y
        cmp     #IO_OPEN
        bne     @not_open
        ldx     open_rq + RQ_LENGTH
        lda     command - 1,x
        cmp     #'W'
        bne     :+
        inc     t_saves
:       lda     #0
        sta     t_at
        sta     t_at + 1
@ok:
        lda     #IO_OK
        rts
@not_open:
        cmp     #IO_CLOSE
        beq     @ok
        sta     t_count                 ; the command
        ldy     #RQ_DATA
        lda     (r0),y
        sta     t_to
        iny
        lda     (r0),y
        sta     t_to + 1
        ldy     #RQ_LENGTH
        lda     (r0),y
        sta     t_left
        iny
        lda     (r0),y
        sta     t_left + 1
        ldy     #RQ_ACTUAL
        lda     #0
        sta     (r0),y
        iny
        sta     (r0),y
        lda     t_broken
        beq     @byte
        lda     t_at
        ora     t_at + 1
        beq     @byte
        lda     #T_ERROR
        rts
@byte:
        lda     t_left
        ora     t_left + 1
        beq     @ok
        lda     t_count
        cmp     #IO_WRITE
        beq     @write
        lda     t_at
        cmp     t_size
        lda     t_at + 1
        sbc     t_size + 1
        bcc     @read
        lda     #IO_END
        rts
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
:       ldy     #RQ_ACTUAL
        lda     (r0),y
        clc
        adc     #1
        sta     (r0),y
        iny
        lda     (r0),y
        adc     #0
        sta     (r0),y
        lda     t_left
        bne     :+
        dec     t_left + 1
:       dec     t_left
        jmp     @byte

t_byte:
        lda     t_at
        clc
        adc     t_at + 1
        rts
