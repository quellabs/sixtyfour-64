; Unit test of the filer (apps/filer.s, assembled in whole), run under
; sim65. Its size column: draw_size puts a file's blocks into the draw buffer, up
; to the column before the row's last, and leaves the row alone when they
; would touch the name. Opening a SEQ file: its first bytes are asked of
; the kernel (read_file), and once the window is told they are there and
; a window of the filer's has the focus, which application they name,
; and what app_open and doc_name then get; app_open is not called when
; the file cannot be read. Copying a file to another drive: a part read
; into a block of memory and written from it under the copy's name, in
; turns to the file's end, each when the window is told of the one
; before; what the window shows meanwhile and after, and what happens
; without the memory or when a drive fails. read_file and write_file play
; the kernel: what they are asked is checked, and their answer is there
; at once; the filer goes on only when the window is told (TELL).
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/filer.s"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

ROW             = 24            ; the cells looked at

        .segment "BSS"

t_check:    .res 1
t_view:     .res LISTBOX_SIZE
t_file:     .res 8              ; "AB", 0, its type, its blocks
t_opened:   .res 1              ; times app_open was called
t_errors:   .res 1              ; and error_box,
t_text:     .res 2              ; with what it said last
t_result:   .res 1              ; what a document read comes to, or a part
                                ; of a copy that fails
t_read_fails: .res 1            ; the part of a copy whose read fails, from
                                ; 1 on; 0: none
t_write_fails: .res 1           ; and the one whose write does
t_at:       .res 2              ; where the file copied stands,
t_put:      .res 2              ; and its copy (right after it: t_stands)
t_length:   .res 2              ; the file's bytes
t_actual:   .res 1              ; how many the part read last had
t_cancels:  .res 1              ; times io_cancel was called
t_reads:    .res 1              ; times read_file was called,
t_writes:   .res 1              ; and write_file
t_pointer:  .res 1              ; the pointer set last
t_valids:   .res 1              ; times group_valid was asked
t_carry:    .res 1              ; what a call's C was
t_news:     .res 1              ; times mem_new_block was called,
t_no_room:  .res 1              ; not 0: it has none
t_frees:    .res 1              ; times mem_dispose_block was called
t_draws:    .res 1              ; times a view was drawn again
t_dialogs:  .res 1              ; times a dialog was run
t_lists:    .res 1              ; times a directory was read
t_unknown:  .res 1              ; not 0: the drive did not answer at start
t_win:      .res DRIVE_SIZE     ; a window of the filer's, as far as looked at
t_block:    .res 16             ; the copy's memory (its address counts)

        .segment "RODATA"

; Each case: the blocks, the row's width, buf_at, the bits, the row then.
.macro CASE blocks, width, name_end, look, row
        .word   blocks
        .byte   width, name_end, look, row
        .assert .strlen(row) = ROW, error, "a row is as long as ROW"
.endmacro
t_cases:
        CASE    0, 23, 3, 0, ".....................0.."
        CASE    7, 23, 3, 0, ".....................7.."
        CASE    10, 23, 17, 0, "....................10.."
        CASE    664, 23, 17, 0, "...................664.."
        CASE    3160, 23, 17, 0, "..................3160.."
        CASE    3160, 23, 18, 0, "........................"
        CASE    12345, 23, 17, 0, "........................"
        CASE    65535, 23, 3, 0, ".................65535.."
        CASE    100, 23, 3, 128, "...................100.."
        CASE    256, 10, 3, 0, "......256..............."
        CASE    256, 10, 6, 0, "........................"
        CASE    1, 5, 1, 0, "........................" ; under 6 cells: none
        CASE    20000, 7, 0, 0, ".20000.................."
t_cases_end:
T_CASE          = 5 + ROW

; Each first line: the file's start, with its length, and who opens it.
.macro FIRST start, application
        .byte   .strlen(start) + 1, start, KEY_RETURN
        .byte   application, 0
.endmacro
t_firsts:
        FIRST   "64:CALC64 1", "CALC64"
        FIRST   "64:CALC64 12, and more than is read", "CALC64"
        FIRST   "64:A 1", "A"
        FIRST   "64:SIXTEENLETTERSAB 1", "SIXTEENLETTERSAB"
        FIRST   "64:SEVENTEENLETTERSA 1", "NOTEPAD"
        FIRST   "64:CALC64", "NOTEPAD"          ; no space
        FIRST   "64: 1", "NOTEPAD"              ; no name
        FIRST   "64S", "NOTEPAD"
        FIRST   "64", "NOTEPAD"
        FIRST   "CALC64 1", "NOTEPAD"
        FIRST   "DEAR ALL", "NOTEPAD"
        FIRST   "", "NOTEPAD"
        .byte   0, "NOTEPAD", 0                 ; an empty file
        .byte   9, "64:CALC64", "NOTEPAD", 0    ; it ends there
t_firsts_end:
t_doc:      .byte "LETTER FROM HOME", 0
t_copy:     .byte "COPY", 0
T_COPY      = * - t_copy - 1
T_DRIVE     = 9
T_TO        = 10                ; the drive copied to: window 2's
T_LENGTH    = 700               ; the file's bytes: three parts

        .segment "CODE"

_main:
        lda     #<t_view
        sta     self
        lda     #>t_view
        sta     self + 1
        lda     #<t_cases
        sta     r1
        lda     #>t_cases
        sta     r1 + 1
        ldx     #3
@name:
        lda     t_name,x
        sta     t_file,x
        dex
        bpl     @name
        lda     #0
        sta     t_check

@case:
        inc     t_check
        lda     #'.'
        ldx     #ROW - 1
@clear:
        sta     buf_code,x
        dex
        bpl     @clear
        ldy     #0
        lda     (r1),y
        sta     t_file + 4
        iny
        lda     (r1),y
        sta     t_file + 5
        iny
        lda     (r1),y
        sta     t_view + V_W
        iny
        lda     (r1),y
        sta     buf_at
        lda     #<t_file
        sta     r0
        lda     #>t_file
        sta     r0 + 1
        iny
        lda     (r1),y
        jsr     draw_size

        ldy     #4                      ; a code that is not '.' has the bits
        lda     (r1),y
        sta     r2
        ldx     #0
@cell:
        iny
        lda     (r1),y
        cmp     #'.'
        beq     @compare
        ora     r2
@compare:
        cmp     buf_code,x
        bne     @fail
        inx
        cpx     #ROW
        bcc     @cell

        lda     r1
        clc
        adc     #T_CASE
        sta     r1
        bcc     :+
        inc     r1 + 1
:       cmp     #<t_cases_end
        bne     @case
        lda     r1 + 1
        cmp     #>t_cases_end
        bne     @case
        jmp     t_documents
@fail:
        lda     t_check
        ldx     #0
        jmp     _exit

t_name:     .byte "AB", 0, 'U'

.macro POKE_JMP entry, to
        lda     #$4C
        sta     entry
        lda     #<to
        sta     entry + 1
        lda     #>to
        sta     entry + 2
.endmacro

; Fails unless the byte at address holds value.
.macro EXPECT address, value
        inc     t_check
        lda     address
        cmp     #value
        beq     :+
        jmp     t_failed
:
.endmacro

; A routine called, and its C kept.
.macro CALL routine
        jsr     routine
        lda     #0
        rol
        sta     t_carry
.endmacro

; Asks whether a window may take a command.
.macro VALID command
        lda     #command
        CALL    filer_valid
.endmacro

; The window is told that a file's part is done (CM_IO_DONE, the file's
; block with it); the event after it is another.
.macro TELL block
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_IO_DONE
        sta     event + EVENT_COMMAND
        lda     #<block
        sta     event + EVENT_INFO
        lda     #>block
        sta     event + EVENT_INFO + 1
        CALL    settle
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
.endmacro

; File's Copy, the dialog left with a name typed in its line (0: the line
; as it is, with the file's name), and no memory for a copy.
.macro COPY_AS name
        jsr     t_again
        inc     t_no_room
        lda     #<name
        sta     t_typed
        lda     #>name
        sta     t_typed + 1
        jsr     copy_file
.endmacro

; An event that tells of no file.
.macro OTHER
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
        CALL    settle
.endmacro

; ------------------------------------------------------------------------
; Opens a document of each of t_firsts (r1 the one, kept in vector): its
; first bytes asked for, and once the window, with the focus, is told,
; opened.
; ------------------------------------------------------------------------
t_documents:
        POKE_JMP read_file, t_read_file
        POKE_JMP write_file, t_write_file
        POKE_JMP io_cancel, t_cancel
        POKE_JMP mem_new_block, t_new_block
        POKE_JMP mem_dispose_block, t_dispose
        POKE_JMP drive_known, t_known
        POKE_JMP app_open, t_app_open
        POKE_JMP error_box, t_error
        POKE_JMP pointer_set, t_set_pointer
        POKE_JMP draw_view_of, t_draw
        POKE_JMP group_valid, t_valid
        POKE_JMP dialog_run, t_dialog
        POKE_JMP window_handle_event, t_rts
        POKE_JMP clear_event, t_rts
        lda     #<t_rts                 ; DIRECTORY and LISTBOX: no files
        sta     dir_sort + 1
        sta     new_list + 1
        lda     #>t_rts
        sta     dir_sort + 2
        sta     new_list + 2
        lda     #<t_dir_read
        sta     dir_read + 1
        lda     #>t_dir_read
        sta     dir_read + 2
        lda     #0
        ldx     #t_block - t_opened - 1
@zero:
        sta     t_opened,x
        dex
        bpl     @zero
        lda     #<t_win                 ; a window with the focus
        sta     self
        lda     #>t_win
        sta     self + 1
        lda     #SF_FOCUSED
        sta     t_win + V_STATE
        lda     #1
        sta     t_win + DRIVE_INDEX
        lda     #<t_doc
        sta     file
        lda     #>t_doc
        sta     file + 1
        lda     #T_DRIVE
        sta     drive
        lda     #DIR_SEQ
        sta     type
        lda     #<t_firsts
        sta     vector
        lda     #>t_firsts
        sta     vector + 1
@first:
        inc     t_check
        lda     #0
        sta     t_opened
        jsr     open_document
        lda     t_opened                ; not before the window is told
        bne     @failed
        lda     looking
        cmp     #1
        bne     @failed
        TELL    look
        lda     t_carry
        beq     @failed                 ; the event is not looked at
        lda     t_opened
        cmp     #1
        bne     @failed
        lda     looking
        bne     @failed
        ldy     #0                      ; past the start and the name
        lda     (vector),y
        tay
@end:
        iny
        lda     (vector),y
        bne     @end
        tya
        sec
        adc     vector
        sta     vector
        bcc     :+
        inc     vector + 1
:       cmp     #<t_firsts_end
        beq     :+
        jmp     @first
:       lda     vector + 1
        cmp     #>t_firsts_end
        beq     :+
        jmp     @first
:       lda     t_errors
        beq     t_unread
@failed:
        jmp     t_failed

        ; The file cannot be read: said, nothing opened, no longer looked
        ; at, and the arrow again.
t_unread:
        lda     #<t_firsts
        sta     vector
        lda     #>t_firsts
        sta     vector + 1
        lda     #IO_NO_FILE
        sta     t_result
        jsr     open_document
        EXPECT  t_pointer, POINTER_BUSY
        TELL    look
        EXPECT  t_carry, 1
        EXPECT  t_opened, 1
        EXPECT  t_errors, 1
        EXPECT  t_text, <not_read
        EXPECT  t_text + 1, >not_read
        EXPECT  looking, 0
        EXPECT  t_pointer, POINTER_ARROW

        ; Told without the focus, nothing is opened: a dialog may be
        ; open. With it, at the next event, whichever that is.
        lda     #0
        sta     t_result
        sta     t_opened
        sta     t_win + V_STATE
        jsr     open_document
        TELL    look
        EXPECT  t_carry, 0
        EXPECT  t_opened, 0
        EXPECT  looking, 2
        OTHER
        EXPECT  t_opened, 0
        EXPECT  looking, 2
        lda     #SF_FOCUSED
        sta     t_win + V_STATE
        OTHER
        EXPECT  t_carry, 1
        EXPECT  t_opened, 1
        EXPECT  looking, 0

        ; Not told yet, though the kernel has the bytes and has marked
        ; the file done (its telling waits behind other events): nothing
        ; is opened; the pointer stays busy after a command; no other
        ; document is looked at; no window may close, nor the filer end.
        lda     #0
        sta     t_opened
        sta     t_reads
        jsr     open_document
        EXPECT  t_reads, 1
        EXPECT  look + RQ_DONE, 1
        OTHER
        EXPECT  t_carry, 0
        EXPECT  t_opened, 0
        EXPECT  looking, 1
        jsr     arrow
        EXPECT  t_pointer, POINTER_BUSY
        jsr     open_document
        EXPECT  t_reads, 1
        VALID   CM_CLOSE
        EXPECT  t_carry, 1
        VALID   CM_QUIT
        EXPECT  t_carry, 1
        EXPECT  t_valids, 0
        VALID   CM_OK                   ; another command is the group's
        EXPECT  t_carry, 0
        EXPECT  t_valids, 1

        ; An event that only looks like the telling: a command of that
        ; number, another broadcast, another file's telling.
        lda     #<look
        sta     event + EVENT_INFO
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     #CM_IO_DONE
        sta     event + EVENT_COMMAND
        CALL    settle
        EXPECT  looking, 1
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_IO_DONE + 1
        sta     event + EVENT_COMMAND
        CALL    settle
        EXPECT  looking, 1
        lda     #CM_IO_DONE
        sta     event + EVENT_COMMAND
        lda     #<(look + 1)
        sta     event + EVENT_INFO
        CALL    settle
        EXPECT  looking, 1
        EXPECT  t_opened, 0

        ; Told: it is opened, the arrow shows, and the window may close.
        ; The event does not make the window the one worked on.
        lda     #3
        sta     index
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_IO_DONE
        sta     event + EVENT_COMMAND
        lda     #<look
        sta     event + EVENT_INFO
        jsr     filer_handle_event
        EXPECT  t_opened, 1
        EXPECT  looking, 0
        EXPECT  t_pointer, POINTER_ARROW
        EXPECT  index, 3
        VALID   CM_CLOSE
        EXPECT  t_carry, 0
        EXPECT  t_valids, 2

        ; Nor does a telling with nothing to go on with (of no file of
        ; the filer's): no document is taken as looked at.
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_IO_DONE
        sta     event + EVENT_COMMAND
        lda     #<(copy + 1)
        sta     event + EVENT_INFO
        jsr     filer_handle_event
        EXPECT  index, 3
        EXPECT  t_opened, 1
        EXPECT  looking, 0

        ; A box that waited is shown in the event's place: the event is
        ; not looked at (a file picked would make the window the one
        ; worked on).
        lda     #<not_read
        sta     saying
        lda     #>not_read
        sta     saying + 1
        lda     #0
        sta     t_errors
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_LIST_ITEM_SELECTED
        sta     event + EVENT_COMMAND
        jsr     filer_handle_event
        EXPECT  t_errors, 1
        EXPECT  index, 3

        ; A file picked in the list does: the window's own number.
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_LIST_ITEM_SELECTED
        sta     event + EVENT_COMMAND
        jsr     filer_handle_event
        EXPECT  index, 1
        jmp     t_copies

; ------------------------------------------------------------------------
; Copies a file to another drive.
; ------------------------------------------------------------------------
t_copies:
        ; The file is the one focused in window 0 (drive 8), copied in
        ; that window to window 2's drive under the name the dialog holds.
        lda     #<window0
        sta     self
        lda     #>window0
        sta     self + 1
        jsr     t_again
        sta     window0 + V_STATE       ; (A 0)
        lda     #FIRST_DRIVE
        sta     drive
        lda     #<t_entry
        sta     file
        lda     #>t_entry
        sta     file + 1
        ldx     #T_COPY
        stx     copy_input + IL_LEN
@name:
        lda     t_copy,x
        sta     copy_input + IL_DATA,x
        dex
        bpl     @name
        lda     #2
        sta     to_drive + CL_VALUE

        ; Begun: a block of memory for its parts; the kernel asked to
        ; read the first one there, from the file's start, with more to
        ; follow; the window's title says so. The window is the one
        ; worked on, whichever self is.
        lda     #<t_win
        sta     self
        lda     #>t_win
        sta     self + 1
        lda     #2
        jsr     copy_across
        lda     #<window0
        sta     self
        lda     #>window0
        sta     self + 1
        EXPECT  t_news, 1
        EXPECT  t_reads, 1
        EXPECT  copying, >t_block
        EXPECT  window0 + W_TITLE, <copying_title
        EXPECT  window0 + W_TITLE + 1, >copying_title
        EXPECT  t_draws, 1
        EXPECT  t_errors, 0

        ; Meanwhile, the window not told (the kernel has marked the part
        ; done: its telling waits behind other events): nothing goes on;
        ; no window closes; no other file is copied, which a box says,
        ; the dialog not run.
        EXPECT  from + RQ_DONE, 1
        OTHER
        EXPECT  t_carry, 0
        EXPECT  t_writes, 0
        EXPECT  t_reads, 1
        VALID   CM_CLOSE
        EXPECT  t_carry, 1
        lda     #$FF                    ; a list with a file focused
        sta     block_hi
        lda     #<t_table
        sta     table_lo
        lda     #>t_table
        sta     table_hi
        lda     #1
        sta     window0 + LIST + LB_COUNT
        lda     #0
        sta     window0 + LIST + LB_FOCUSED
        jsr     copy_file
        EXPECT  t_dialogs, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <one_copy
        EXPECT  t_text + 1, >one_copy
        EXPECT  copy_input + IL_LEN, T_COPY
        lda     #0
        sta     block_hi

        ; Told of the part read: the kernel is asked to write it, to the
        ; other drive, under the copy's name, with more to follow; no
        ; focus needed. Nothing more until the window is told of that.
        TELL    from
        EXPECT  t_carry, 0
        EXPECT  t_writes, 1
        EXPECT  t_reads, 1
        EXPECT  t_frees, 0
        EXPECT  window0 + W_TITLE, <copying_title
        OTHER
        EXPECT  t_writes, 1
        EXPECT  t_reads, 1

        ; Told of the part written: the next one read, where the file
        ; stands; and so on in turns. The third part is the file's last:
        ; written as the last.
        TELL    copy
        EXPECT  t_reads, 2
        EXPECT  t_writes, 1
        EXPECT  t_at, <(2 * COPY_BLOCK)
        TELL    from
        EXPECT  t_writes, 2
        EXPECT  t_put, <(2 * COPY_BLOCK)
        EXPECT  t_put + 1, >(2 * COPY_BLOCK)
        TELL    copy
        EXPECT  t_reads, 3
        EXPECT  from + RQ_ERROR, IO_OK
        EXPECT  t_actual, T_LENGTH - 2 * COPY_BLOCK
        TELL    from
        EXPECT  t_writes, 3
        EXPECT  copy + FL_MORE, 0
        EXPECT  t_frees, 0
        EXPECT  t_cancels, 0
        EXPECT  copying, >t_block

        ; Told of the last part written: nothing more read; both files
        ; given to io_cancel (none is open, which the filer need not
        ; know), the memory given back and the title the window's own;
        ; without the focus nothing else. With it the copy's drive is
        ; listed again (its window open), and nothing said.
        lda     #1
        sta     window2 + V_OWNER + 1
        TELL    copy
        EXPECT  t_carry, 0
        EXPECT  t_reads, 3
        EXPECT  t_writes, 3
        EXPECT  copying, 0
        EXPECT  t_frees, 1
        EXPECT  t_cancels, 2
        EXPECT  window0 + W_TITLE, <title0
        EXPECT  window0 + W_TITLE + 1, >title0
        EXPECT  t_draws, 2
        EXPECT  t_lists, 0
        EXPECT  relist, 1
        EXPECT  saying + 1, 0
        VALID   CM_CLOSE
        EXPECT  t_carry, 0
        lda     #SF_FOCUSED
        sta     window0 + V_STATE
        OTHER
        EXPECT  t_carry, 0
        EXPECT  t_lists, 1
        EXPECT  relist, 0
        EXPECT  t_errors, 1
        EXPECT  self, <window0          ; (kept)
        EXPECT  self + 1, >window0
        OTHER
        EXPECT  t_lists, 1

        ; The second part could not be written: no more is read; the
        ; file read, still open, goes to io_cancel; listed again all the
        ; same (what there is of it is there), and said.
        jsr     t_again
        lda     #2
        sta     t_write_fails
        lda     #IO_DRIVE
        sta     t_result
        lda     #2
        jsr     copy_across
        TELL    from
        TELL    copy
        TELL    from                    ; written, which fails
        EXPECT  t_writes, 2
        EXPECT  copying, >t_block
        TELL    copy
        EXPECT  t_carry, 1
        EXPECT  t_reads, 2
        EXPECT  copying, 0
        EXPECT  t_frees, 1
        EXPECT  t_cancels, 2
        EXPECT  t_lists, 1
        EXPECT  t_errors, 1
        EXPECT  t_text, <not_written
        EXPECT  t_text + 1, >not_written
        EXPECT  saying + 1, 0
        EXPECT  window0 + W_TITLE, <title0
        OTHER                           ; said once
        EXPECT  t_errors, 1

        ; The first part could not be read: nothing written, the memory
        ; given back, said.
        jsr     t_again
        lda     #1
        sta     t_read_fails
        lda     #IO_NO_FILE
        sta     t_result
        lda     #2
        jsr     copy_across
        TELL    from
        EXPECT  t_carry, 1
        EXPECT  t_writes, 0
        EXPECT  copying, 0
        EXPECT  t_frees, 1
        EXPECT  t_cancels, 2
        EXPECT  t_errors, 1
        EXPECT  t_text, <not_read
        EXPECT  t_text + 1, >not_read
        EXPECT  window0 + W_TITLE, <title0

        ; A later part could not be read: no more is written; the copy,
        ; still open, goes to io_cancel; said.
        jsr     t_again
        lda     #3
        sta     t_read_fails
        lda     #IO_TIMEOUT
        sta     t_result
        lda     #2
        jsr     copy_across
        TELL    from
        TELL    copy
        TELL    from
        TELL    copy                    ; the third read, which fails
        EXPECT  t_reads, 3
        EXPECT  t_cancels, 0
        TELL    from
        EXPECT  t_writes, 2
        EXPECT  copying, 0
        EXPECT  t_frees, 1
        EXPECT  t_cancels, 2
        EXPECT  t_text, <not_read

        ; A file of one part exactly: read, its end with it; written as
        ; the last; done.
        jsr     t_again
        lda     #<COPY_BLOCK
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        TELL    from
        EXPECT  t_writes, 1
        EXPECT  copy + FL_MORE, 0
        TELL    copy
        EXPECT  t_reads, 1
        EXPECT  copying, 0
        EXPECT  t_errors, 0

        ; One byte more: a part with more to follow, then the byte.
        jsr     t_again
        lda     #<(COPY_BLOCK + 1)
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        TELL    from
        EXPECT  t_writes, 1
        TELL    copy
        EXPECT  t_reads, 2
        EXPECT  t_actual, 1
        TELL    from
        EXPECT  t_writes, 2
        EXPECT  copy + RQ_LENGTH, 1
        TELL    copy
        EXPECT  t_reads, 2
        EXPECT  copying, 0

        ; An empty file: nothing read, and that written as the last.
        jsr     t_again
        lda     #0
        sta     t_length
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        EXPECT  t_news, 1
        EXPECT  t_reads, 1
        TELL    from
        EXPECT  t_writes, 1
        EXPECT  copy + RQ_LENGTH, 0
        TELL    copy
        EXPECT  copying, 0
        EXPECT  t_errors, 0

        ; No memory for the block: said, nothing read, no copy under
        ; way.
        jsr     t_again
        inc     t_no_room
        lda     #2
        jsr     copy_across
        EXPECT  t_news, 1
        EXPECT  t_reads, 0
        EXPECT  copying, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <no_room
        EXPECT  t_text + 1, >no_room
        EXPECT  window0 + W_TITLE, <title0
        dec     t_no_room

        ; A file of 256 blocks and more is copied as any.
        jsr     t_again
        inc     t_entry + T_ENTRY_BLOCKS + 1
        lda     #2
        jsr     copy_across
        EXPECT  t_news, 1
        EXPECT  t_reads, 1
        EXPECT  t_errors, 0
        dec     t_entry + T_ENTRY_BLOCKS + 1
        lda     #IO_TIMEOUT             ; (and ended)
        sta     from + RQ_ERROR
        TELL    from
        EXPECT  copying, 0

        ; A drive that did not answer at start: said, nothing begun.
        jsr     t_again
        inc     t_unknown
        lda     #2
        jsr     copy_across
        EXPECT  t_news, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <not_there
        EXPECT  copying, 0

        ; With no copy under way, File's Copy runs its dialog.
        jsr     t_again
        lda     #$FF
        sta     block_hi
        jsr     copy_file
        EXPECT  t_dialogs, 1
        EXPECT  t_errors, 0
        EXPECT  t_news, 0

        ; The dialog left with OK, the drive the file's own. Under the
        ; file's own name there is no copy: said, nothing begun.
        lda     #CM_OK
        sta     t_answer
        COPY_AS 0
        EXPECT  t_dialogs, 1
        EXPECT  t_news, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <own_name
        EXPECT  t_text + 1, >own_name
        EXPECT  copying, 0

        ; Under another name it is copied as to another drive (as far as
        ; the memory asked for, of which there is none here): the start
        ; of the file's name, a name that differs in its last character
        ; only, or in its first.
        COPY_AS t_part
        EXPECT  t_news, 1
        EXPECT  t_text, <no_room
        COPY_AS t_last
        EXPECT  t_news, 1
        EXPECT  t_text, <no_room
        COPY_AS t_begin
        EXPECT  t_news, 1
        EXPECT  t_text, <no_room

        ; A name the file's is the start of is another too; the short
        ; file's own is not.
        lda     #<t_table2
        sta     table_lo
        lda     #>t_table2
        sta     table_hi
        COPY_AS t_part
        EXPECT  t_news, 1
        EXPECT  t_text, <no_room
        COPY_AS t_let
        EXPECT  t_news, 0
        EXPECT  t_text, <own_name
        lda     #<t_table
        sta     table_lo
        lda     #>t_table
        sta     table_hi

        ; No name: nothing, and nothing said.
        COPY_AS t_none
        EXPECT  t_news, 0
        EXPECT  t_errors, 0

        ; To another drive the file's own name will do.
        lda     #2
        sta     t_pick
        COPY_AS 0
        EXPECT  t_news, 1
        EXPECT  t_text, <no_room
        lda     #$FF
        sta     t_pick

        ; A file of one part copied on its own drive as COPY, from the
        ; dialog to the end: read from that drive and written to it, and
        ; its window, the one the copy was asked for in, listed again.
        jsr     t_again
        lda     #100
        sta     t_length
        lda     #0
        sta     t_length + 1
        sta     window0 + V_STATE
        lda     #FIRST_DRIVE
        sta     t_to
        lda     #<t_copy
        sta     t_typed
        lda     #>t_copy
        sta     t_typed + 1
        lda     #1
        sta     window0 + V_OWNER + 1
        jsr     copy_file
        EXPECT  t_errors, 0
        EXPECT  t_news, 1
        EXPECT  t_reads, 1
        EXPECT  from + RQ_DEVICE, FIRST_DRIVE
        EXPECT  copy + RQ_DEVICE, FIRST_DRIVE
        EXPECT  copying, >t_block
        EXPECT  window0 + W_TITLE, <copying_title
        TELL    from
        EXPECT  t_writes, 1
        EXPECT  copy + FL_MORE, 0
        TELL    copy
        EXPECT  copying, 0
        EXPECT  t_cancels, 2
        EXPECT  t_frees, 1
        EXPECT  t_lists, 0
        EXPECT  saying + 1, 0
        lda     #0                      ; (no list of its to give back first)
        sta     block_hi
        lda     #SF_FOCUSED
        sta     window0 + V_STATE
        OTHER
        EXPECT  t_lists, 1
        EXPECT  relist, 0

        lda     #0
        tax
        jmp     _exit
t_failed:
        lda     t_check
        ldx     #0
        jmp     _exit

; Before a copy: nothing counted, no part fails, the file T_LENGTH bytes
; long; the window worked on is window 0, as a command there makes it,
; nothing waits to be shown, and the drives and places the blocks hold
; are not this copy's.
;
; @return A  0
t_again:
        lda     #0
        sta     index
        sta     relist
        sta     saying + 1
        ldx     #t_win - t_errors - 1
@zero:
        sta     t_errors,x
        dex
        bpl     @zero
        lda     #<T_LENGTH
        sta     t_length
        lda     #>T_LENGTH
        sta     t_length + 1
        ldx     #3
        lda     #$A5
        sta     from + RQ_DEVICE
        sta     copy + RQ_DEVICE
@places:
        sta     from + RQ_POSITION,x
        sta     copy + RQ_POSITION,x
        dex
        bpl     @places
        lda     #0
        rts

        .segment "DATA"

; The focused file's entry in its directory, and the table that has it.
t_entry:    .byte "LETTER FROM HOME", 0, DIR_SEQ
T_ENTRY_BLOCKS = * - t_entry
            .word 3
t_table:    .word t_entry

; A file with a short name, and its table.
t_short:    .byte "LET", 0, DIR_SEQ
            .word 3
t_table2:   .word t_short

; What the user does in the copy dialog (t_dialog), and the drive the copy
; is to go to.
t_answer:   .byte CM_CANCEL
t_pick:     .byte $FF
t_typed:    .word 0
t_to:       .byte T_TO

; Names typed there: the start of the file's, the file's but for its last
; character and but for its first, the short file's, and none.
t_part:     .byte "LETTER", 0
t_last:     .byte "LETTER FROM HOMF", 0
t_begin:    .byte "METTER FROM HOME", 0
t_let:      .byte "LET", 0
t_none:     .byte 0

        .segment "CODE"

t_error:
        sta     t_text
        stx     t_text + 1
        inc     t_errors
        sec
t_rts:
        rts

t_set_pointer:
        sta     t_pointer
        rts

t_draw:
        inc     t_draws
        rts

; dialog_run: counted. The user leaves it with t_answer, having typed
; t_typed in the name's line (its high byte 0: the line as it is) and
; picked window t_pick (below 0: the one it had).
t_dialog:
        inc     t_dialogs
        lda     t_typed + 1
        beq     @pick
        sta     r0 + 1
        lda     t_typed
        sta     r0
        ldy     #0
@char:
        lda     (r0),y
        beq     @typed
        sta     copy_input + IL_DATA,y
        iny
        bne     @char
@typed:
        sty     copy_input + IL_LEN
@pick:
        lda     t_pick
        bmi     @answer
        sta     to_drive + CL_VALUE
@answer:
        lda     t_answer
        rts

; group_valid: it may.
t_valid:
        inc     t_valids
        clc
        rts

; drive_known: every drive, unless t_unknown.
t_known:
        lda     t_unknown
        cmp     #1
        rts

; DIRECTORY's DIR_READ: counted; the drive is the copy's; no files.
t_dir_read:
        cmp     t_to
        bne     t_wrong
        inc     t_lists
        sec
        rts

; mem_new_block: COPY_BLOCK bytes asked for, for the filer; t_block, or
; none.
t_new_block:
        inc     t_news
        cmp     #<COPY_BLOCK
        bne     t_wrong
        cpx     #>COPY_BLOCK
        bne     t_wrong
        cpy     owner
        bne     t_wrong
        lda     #<t_block
        ldx     #>t_block
        ldy     t_no_room
        cpy     #1
        rts

; mem_dispose_block: of t_block.
t_dispose:
        cmp     #<t_block
        bne     t_wrong
        cpx     #>t_block
        bne     t_wrong
        inc     t_frees
        rts
t_wrong:
        jmp     t_failed

; io_cancel: of the file read, then of its copy.
t_cancel:
        ldy     t_cancels
        bne     @copy
        cmp     #<from
        bne     t_wrong
        cpx     #>from
        bne     t_wrong
        inc     t_cancels
        rts
@copy:
        cpy     #1
        bne     t_wrong
        cmp     #<copy
        bne     t_wrong
        cpx     #>copy
        bne     t_wrong
        inc     t_cancels
        rts

; app_open: the application vector has, the drive, and the file's name in
; doc_name.
t_app_open:
        sta     r0
        stx     r0 + 1
        cpy     #T_DRIVE
        bne     t_wrong
        ldy     #0
        lda     (vector),y
        sec
        adc     vector
        sta     r1
        lda     vector + 1
        adc     #0
        sta     r1 + 1
@char:
        lda     (r0),y
        cmp     (r1),y
        bne     t_wrong
        iny
        tax
        bne     @char
        ldx     #$FF
@name:
        inx
        lda     doc_name,x
        cmp     t_doc,x
        bne     t_wrong5
        tay
        bne     @name
        inc     t_opened
        rts
t_wrong5:
        jmp     t_failed

; read_file: the kernel reads a file, and has its answer at once. The
; document looked at: its drive, name and type, HEAD bytes into head, all
; of the file, the window told; it gets vector's start, as far as it is
; asked for, and goes on after that when it is longer. The file copied:
; t_read_copy.
t_read_file:
        inc     t_reads
        cmp     #<look
        beq     @look
        jmp     t_read_copy
@look:
        cpx     #>look
        bne     t_wrong5
        lda     look + RQ_DEVICE
        cmp     #T_DRIVE
        bne     t_wrong5
        lda     look + FL_TYPE
        cmp     #DIR_SEQ
        bne     t_wrong5
        lda     look + FL_MORE
        bne     t_wrong5
        lda     look + RQ_REPLY
        cmp     self
        bne     t_wrong5
        lda     look + RQ_REPLY + 1
        cmp     self + 1
        bne     t_wrong5
        lda     look + RQ_LENGTH
        cmp     #HEAD
        bne     t_wrong5
        lda     look + RQ_LENGTH + 1
        bne     t_wrong5
        lda     look + RQ_DATA
        cmp     #<head
        bne     t_wrong3
        lda     look + RQ_DATA + 1
        cmp     #>head
        bne     t_wrong3
        lda     look + FL_NAME
        cmp     #<doc_name
        bne     t_wrong3
        lda     look + FL_NAME + 1
        cmp     #>doc_name
        bne     t_wrong3
        ldx     #$FF
@name:
        inx
        lda     doc_name,x
        cmp     t_doc,x
        bne     t_wrong3
        tay
        bne     @name

        lda     #' '                    ; what was there must not count
        ldx     #HEAD
@old:
        sta     head,x
        dex
        bpl     @old
        ldx     #IO_OK
        ldy     #0
        lda     (vector),y
        cmp     #HEAD + 1
        bcc     @all
        ldx     #IO_TOO_LONG
        lda     #HEAD
@all:
        sta     look + RQ_ACTUAL
        sty     look + RQ_ACTUAL + 1
        tay
        beq     @read
@byte:
        lda     (vector),y
        sta     head - 1,y
        dey
        bne     @byte
@read:
        lda     t_result
        beq     @came
        tax
        sty     look + RQ_ACTUAL        ; (Y 0)
@came:
        stx     look + RQ_ERROR
        lda     #1
        sta     look + RQ_DONE
        rts
t_wrong3:
        jmp     t_failed

; The file copied: from the focused file's drive, by its name (at its
; first part: the name is the copy's after it) and type, COPY_BLOCK bytes
; into t_block, more to follow, window 0 told, from where the file
; stands. It gets COPY_BLOCK bytes with more to come (IO_TOO_LONG), and
; its place moved on; or the rest of t_length, at the file's end
; (IO_OK). Read number t_read_fails fails with t_result.
t_read_copy:
        cmp     #<from
        bne     t_wrong3
        cpx     #>from
        bne     t_wrong3
        lda     from + RQ_DEVICE
        cmp     #FIRST_DRIVE
        bne     t_wrong3
        lda     from + RQ_LENGTH
        cmp     #<COPY_BLOCK
        bne     t_wrong3
        lda     from + RQ_LENGTH + 1
        bne     t_wrong3
        lda     from + FL_MORE
        beq     t_wrong3
        lda     #<t_entry
        sta     r0
        lda     #>t_entry
        sta     r0 + 1
        ldx     #0
        lda     t_at
        ora     t_at + 1
        bne     @later
        jsr     t_named
@later:
        jsr     t_asked
        ldy     #0
        jsr     t_stands

        lda     #0
        sta     from + RQ_ACTUAL
        sta     from + RQ_ACTUAL + 1
        lda     t_reads
        cmp     t_read_fails
        bne     @works
        lda     t_result
        bne     @came                   ; always
@works:
        sec                             ; what is left of it
        lda     t_length
        sbc     t_at
        tax
        lda     t_length + 1
        sbc     t_at + 1
        bne     @more
        cpx     #COPY_BLOCK + 1
        bcs     @more
        stx     from + RQ_ACTUAL        ; the rest: the file's end
        lda     #IO_OK
        beq     @came                   ; always
@more:
        lda     #COPY_BLOCK
        sta     from + RQ_ACTUAL
        ldx     #0
        ldy     #0
        jsr     t_move
        lda     #IO_TOO_LONG
@came:
        sta     from + RQ_ERROR
        lda     from + RQ_ACTUAL
        sta     t_actual
        lda     #1
        sta     from + RQ_DONE
        rts
t_wrong2:
        jmp     t_failed

; write_file: the kernel writes a part of the copy, and has its answer at
; once: to the copy's drive (t_to), under the copy's name, the bytes that were
; read, from t_block, where the copy stands; more to follow exactly when
; the file read goes on. Its place is moved on then. Write number
; t_write_fails fails with t_result.
t_write_file:
        inc     t_writes
        cmp     #<copy
        bne     t_wrong2
        cpx     #>copy
        bne     t_wrong2
        lda     copy + RQ_DEVICE
        cmp     t_to
        bne     t_wrong2
        lda     copy + RQ_LENGTH
        cmp     t_actual
        bne     t_wrong2
        lda     copy + RQ_LENGTH + 1
        bne     t_wrong2
        ldx     #0                      ; more is to follow: 1
        lda     from + RQ_ERROR
        cmp     #IO_TOO_LONG
        bne     :+
        inx
:       stx     r2
        ldx     #0
        lda     copy + FL_MORE
        beq     :+
        inx
:       cpx     r2
        bne     t_wrong2
        lda     #<t_copy
        sta     r0
        lda     #>t_copy
        sta     r0 + 1
        ldx     #copy - from
        jsr     t_named
        jsr     t_asked
        ldy     #t_put - t_at
        jsr     t_stands

        lda     #0
        sta     copy + RQ_ACTUAL
        sta     copy + RQ_ACTUAL + 1
        lda     t_writes
        cmp     t_write_fails
        bne     @works
        lda     t_result
        bne     @came                   ; always
@works:
        lda     copy + RQ_LENGTH
        sta     copy + RQ_ACTUAL
        ldy     copy + FL_MORE
        beq     @ok
        ldx     #copy - from
        ldy     #t_put - t_at
        jsr     t_move
@ok:
        lda     #IO_OK
@came:
        sta     copy + RQ_ERROR
        lda     #1
        sta     copy + RQ_DONE
        rts

; A block's name (X: 0 the file read's, copy - from the copy's): the one
; at r0. Keeps X.
t_named:
        lda     from + FL_NAME,x
        sta     r1
        lda     from + FL_NAME + 1,x
        sta     r1 + 1
        ldy     #$FF
@name:
        iny
        lda     (r1),y
        cmp     (r0),y
        bne     t_wrong4
        cmp     #0
        bne     @name
        rts

; What both are asked of a block (X as t_named's): the file's type,
; t_block, window 0 told. Keeps X.
t_asked:
        lda     from + FL_TYPE,x
        cmp     #DIR_SEQ
        bne     t_wrong4
        lda     from + RQ_DATA,x
        cmp     #<t_block
        bne     t_wrong4
        lda     from + RQ_DATA + 1,x
        cmp     #>t_block
        bne     t_wrong4
        lda     from + RQ_REPLY,x
        cmp     #<window0
        bne     t_wrong4
        lda     from + RQ_REPLY + 1,x
        cmp     #>window0
        bne     t_wrong4
        rts
t_wrong4:
        jmp     t_failed

; A block's place in its file (X as t_named's) is where the file stands
; (Y: 0 the file read, t_put - t_at its copy).
t_stands:
        lda     from + RQ_POSITION,x
        cmp     t_at,y
        bne     t_wrong4
        lda     from + RQ_POSITION + 1,x
        cmp     t_at + 1,y
        bne     t_wrong4
        lda     from + RQ_POSITION + 2,x
        ora     from + RQ_POSITION + 3,x
        bne     t_wrong4
        rts

; Moves a file on by A bytes, and its block's place with it, as the kernel
; does (X and Y as t_stands's).
t_move:
        clc
        adc     t_at,y
        sta     t_at,y
        sta     from + RQ_POSITION,x
        lda     t_at + 1,y
        adc     #0
        sta     t_at + 1,y
        sta     from + RQ_POSITION + 1,x
        rts
