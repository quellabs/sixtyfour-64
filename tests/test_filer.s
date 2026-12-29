; Unit test of the filer (apps/filer.s, assembled in whole), run under
; sim65. Its size column: draw_size puts a file's blocks into the draw buffer, up
; to the column before the row's last, and leaves the row alone when they
; would touch the name. Opening a SEQ file: its first bytes are asked of
; the kernel (read_file), and once the window is told they are there and
; a window of the filer's has the focus, which application they name,
; and what app_open and doc_name then get; app_open is not called when
; the file cannot be read. Copying files: each asked for joins a list,
; the first one goes and the others wait their turn; a part read into a
; block of memory and written from it under the copy's name, in turns to
; the file's end, each when the copy window is told of the one before;
; the bar, the rows, a copy cancelled while it waits, one stopped while
; it goes (closed and taken off its disk again), the window closed by
; hand, and what happens without the memory or when a drive fails.
; read_file and write_file play the kernel: what they are asked is
; checked, and their answer is there at once; the filer goes on only
; when the window is told (TELL).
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
t_wakes:    .res 1              ; events that say nothing put in the queue
t_fail_at:  .res 1              ; blocks of t_fails taken,
t_unfails:  .res 1              ; and given back
t_meanwhile: .res 1             ; not 0: a copy fails during the next box
t_opens:    .res 1              ; times the copy window was opened,
t_selects:  .res 1              ; a window selected,
t_closes:   .res 1              ; the copy window closed,
t_commands: .res 1              ; and a command sent to a drive
t_clears:   .res 1              ; times an event was cleared
t_listed:   .res 1              ; the drives whose directories were read,
                                ; added up
t_stop:     .res 1              ; not 0: the part written next is the
                                ; copy's last, of nothing
t_win:      .res DRIVE_SIZE     ; a window of the filer's, as far as looked at
t_block:    .res 16             ; the copy's memory (its address counts)
window0:    .res DRIVE_SIZE     ; the filer's windows, as if opened before
t_items     = window0 + LIST + LB_ITEMS ; its list's table
window1:    .res DRIVE_SIZE
window2:    .res DRIVE_SIZE
t_currents: .res 1              ; times its list was made the current one
t_fails:    .res 3 * FAIL_SIZE  ; blocks for what is to be said
t_said:     .res 80             ; what the last box said
t_unfailed: .res 2              ; the last of those blocks given back
t_made:     .res DRIVE_SIZE + 1 ; a window made
t_sent:     .res COMMAND_STATUS + 1 ; the command sent last, ending in 0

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
        TOLD    block
        CALL    settle
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
.endmacro

; The copy window is told that a part of the copy that goes is done; its
; events' routine has the rest (C then: a box was shown and copies are
; left).
.macro JOB block
        TOLD    block
        CALL    jobs_handle_event
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
.endmacro

; The copy window gets another event.
.macro JOB_OTHER
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
        CALL    jobs_handle_event
.endmacro

; The event that tells of a file's part.
.macro TOLD block
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_IO_DONE
        sta     event + EVENT_COMMAND
        lda     #<block
        sta     event + EVENT_INFO
        lda     #>block
        sta     event + EVENT_INFO + 1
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
        lda     #<window0
        sta     windows
        lda     #>window0
        sta     windows + 1
        lda     #<window1
        sta     windows + 2
        lda     #>window1
        sta     windows + 3
        lda     #<window2
        sta     windows + 4
        lda     #>window2
        sta     windows + 5
        POKE_JMP write_file, t_write_file
        POKE_JMP io_cancel, t_cancel
        POKE_JMP mem_new_block, t_new_block
        POKE_JMP mem_dispose_block, t_dispose
        POKE_JMP drive_known, t_known
        POKE_JMP app_open, t_app_open
        POKE_JMP error_box, t_error
        POKE_JMP queue_put, t_wake
        POKE_JMP pointer_set, t_set_pointer
        POKE_JMP draw_view_of, t_draw
        POKE_JMP group_valid, t_valid
        POKE_JMP dialog_run, t_dialog
        POKE_JMP window_handle_event, t_rts
        POKE_JMP clear_event, t_clear
        POKE_JMP target_call, t_target_call
        POKE_JMP select, t_select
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
; Copies: asked for one after another, done one at a time, shown in the
; copy window.
; ------------------------------------------------------------------------

; The copy window gets Cancel.
; A window of the filer's gets the focus and an event: a box, with why
; and the name; its block is given back. The last one waiting.
.macro BOX why, name
        .local  this
        EXPECT  failures + 1, >t_fails  ; (one waits)
        jsr     t_boxed
        lda     #<this
        ldx     #>this
        jsr     t_compare
        EXPECT  failures + 1, 0
        .pushseg
        .segment "RODATA"
this:   .byte   why, KEY_RETURN, name, 0
        .popseg
.endmacro
.macro CANCEL
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     #CM_CANCEL
        sta     event + EVENT_COMMAND
        jsr     jobs_handle_event
.endmacro

; Self is a view.
.macro SELF view
        lda     #<view
        sta     self
        lda     #>view
        sta     self + 1
.endmacro

; Fails unless the command sent last was this.
.macro SENT text
        .local  this, char, same
        inc     t_check
        ldx     #$FF
char:
        inx
        lda     t_sent,x
        cmp     this,x
        beq     same
        jmp     t_failed
same:
        tay
        bne     char
        .pushseg
        .segment "RODATA"
this:   .byte   text, 0
        .popseg
.endmacro

; The copy's command (told of by JOB tidy) came to this error, the drive's
; status this text.
.macro SAYS error, text
        .local  this, char
        lda     #error
        sta     tidy + RQ_ERROR
        ldx     #.strlen(text)
char:
        lda     this,x
        sta     tidy_text,x
        dex
        bpl     char
        .pushseg
        .segment "RODATA"
this:   .byte   text, 0
        .popseg
.endmacro

; File's Copy, the dialog left with OK, a name typed and window 2 picked.
.macro ASK name
        lda     #<name
        sta     t_typed
        lda     #>name
        sta     t_typed + 1
        SELF    window0
        jsr     copy_file
        SELF    jobs_window
.endmacro

t_copies:
        POKE_JMP open_window, t_open
        POKE_JMP window_handle_event, t_window

        ; The file is the one focused in window 0 (drive 8), the dialog
        ; holds the copy's name, COPY, and window 2's drive.
        SELF    window0
        jsr     t_again
        sta     window0 + V_STATE       ; (A 0)
        lda     #FIRST_DRIVE
        sta     drive
        lda     #DIR_SEQ
        sta     type
        lda     #<t_entry
        sta     file
        lda     #>t_entry
        sta     file + 1
        jsr     t_name_copy
        lda     #2
        sta     to_drive + CL_VALUE

        ; Asked for, with none going: a block of memory for its parts;
        ; it is the first of the copies, with both names, both drives,
        ; the type and the blocks; its first part asked for (the
        ; stand-in looks at what is asked); the list shows one.
        lda     #$55                    ; (what a copy before it left)
        sta     from + RQ_POSITION
        sta     from + RQ_POSITION + 1
        sta     copy + RQ_POSITION
        sta     copy + RQ_POSITION + 2
        sta     cells
        sta     sum
        lda     #2
        jsr     copy_across
        EXPECT  t_news, 1
        EXPECT  t_reads, 1
        EXPECT  copy + RQ_POSITION, 0   ; from its start (the stand-in
        EXPECT  copy + RQ_POSITION + 2, 0 ; looks at where it is read)
        EXPECT  cells, 0
        EXPECT  sum, 0
        EXPECT  copying, >t_block
        EXPECT  copies, 1
        EXPECT  t_opens, 0
        EXPECT  t_selects, 0
        EXPECT  jobs_list + LB_COUNT, 1
        EXPECT  t_draws, 1
        EXPECT  t_errors, 0
        EXPECT  jobs + J_NAME, 'C'
        EXPECT  jobs + J_NAME + T_COPY, 0
        EXPECT  jobs + J_FROM, 'L'
        EXPECT  jobs + J_FROM + 15, 'E'
        EXPECT  jobs + J_FROM + 16, 0
        EXPECT  jobs + J_DRIVE, FIRST_DRIVE
        EXPECT  jobs + J_TO, T_TO
        EXPECT  jobs + J_TYPE, DIR_SEQ
        EXPECT  jobs + J_BLOCKS, 3
        EXPECT  jobs + J_BLOCKS + 1, 0
        EXPECT  copy + FL_ROOM, 3
        EXPECT  copy + FL_ROOM + 1, 0
        EXPECT  from + RQ_DEVICE, FIRST_DRIVE
        EXPECT  copy + RQ_DEVICE, T_TO
        EXPECT  stopping, 0

        ; Meanwhile, no window told (the kernel has marked the part
        ; done: its telling waits behind other events): nothing goes on,
        ; and no drive's window closes.
        EXPECT  from + RQ_DONE, 1
        OTHER
        EXPECT  t_carry, 0
        EXPECT  t_writes, 0
        EXPECT  t_reads, 1
        VALID   CM_CLOSE
        EXPECT  t_carry, 1

        ; More copies asked for while it goes (File's Copy, its dialog):
        ; each waits after the others, with its own name; no memory
        ; taken, nothing read, the window not opened again.
        lda     #$FF                    ; a list with a file focused
        sta     block_hi
        lda     #<t_table
        sta     t_items
        lda     #>t_table
        sta     t_items + 1
        lda     #1
        sta     window0 + LIST + LB_COUNT
        lda     #0
        sta     window0 + LIST + LB_FOCUSED
        lda     #CM_OK
        sta     t_answer
        lda     #2
        sta     t_pick
        ASK     t_part
        EXPECT  t_dialogs, 1
        EXPECT  copies, 2
        EXPECT  t_news, 1
        EXPECT  t_reads, 1
        EXPECT  t_opens, 0
        EXPECT  t_selects, 0
        EXPECT  t_errors, 0
        EXPECT  jobs_list + LB_COUNT, 2
        EXPECT  jobs + JOB_SIZE + J_NAME, 'L'
        EXPECT  jobs + JOB_SIZE + J_NAME + 5, 'R'
        EXPECT  jobs + JOB_SIZE + J_NAME + 6, 0
        EXPECT  jobs + JOB_SIZE + J_FROM + 15, 'E'
        EXPECT  jobs + JOB_SIZE + J_DRIVE, FIRST_DRIVE
        EXPECT  jobs + JOB_SIZE + J_TO, T_TO
        EXPECT  jobs + JOB_SIZE + J_BLOCKS, 3
        EXPECT  jobs + J_NAME, 'C'      ; (the first as it was)
        EXPECT  jobs + J_BLOCKS, 3
        ASK     t_last
        EXPECT  copies, 3
        ASK     t_begin
        EXPECT  copies, 4
        EXPECT  jobs_list + LB_COUNT, 4
        EXPECT  jobs + 2 * JOB_SIZE + J_NAME + 15, 'F'
        EXPECT  jobs + 3 * JOB_SIZE + J_NAME, 'M'
        EXPECT  jobs + 3 * JOB_SIZE + J_NAME + 16, 0
        EXPECT  jobs + 3 * JOB_SIZE + J_BLOCKS, 3
        EXPECT  t_dialogs, 3
        EXPECT  t_reads, 1

        ; No more can wait: a box says so, the dialog not run.
        ASK     t_let
        EXPECT  t_dialogs, 3
        EXPECT  copies, 4
        EXPECT  t_errors, 1
        EXPECT  t_text, <list_full
        EXPECT  t_text + 1, >list_full
        lda     #0
        sta     t_errors
        sta     block_hi

        ; Told of the part read: the kernel is asked to write it, to the
        ; other drive, under the copy's name, with more to follow; no
        ; focus needed. Nothing more until the window is told of that.
        lda     #0
        sta     t_draws
        JOB     from
        EXPECT  t_carry, 0
        EXPECT  t_writes, 1
        EXPECT  t_reads, 1
        EXPECT  t_frees, 0
        EXPECT  t_draws, 0
        OTHER
        EXPECT  t_writes, 1
        EXPECT  t_reads, 1

        ; Told of the part written: its bar goes on, 8 cells for 3
        ; blocks, and the list is drawn again; the next part is read,
        ; where the file stands; and so on in turns. The third part is
        ; the file's last: written as the last.
        JOB     copy
        EXPECT  t_reads, 2
        EXPECT  t_writes, 1
        EXPECT  t_at, <(2 * COPY_BLOCK)
        EXPECT  cells, 2
        EXPECT  sum, 2
        EXPECT  t_draws, 1
        JOB     from
        EXPECT  t_writes, 2
        EXPECT  t_put, <(2 * COPY_BLOCK)
        EXPECT  t_put + 1, >(2 * COPY_BLOCK)
        JOB     copy
        EXPECT  t_reads, 3
        EXPECT  cells, 5
        EXPECT  sum, 1
        EXPECT  t_draws, 2
        EXPECT  from + RQ_ERROR, IO_OK
        EXPECT  t_actual, T_LENGTH - 2 * COPY_BLOCK
        JOB     from
        EXPECT  t_writes, 3
        EXPECT  copy + FL_MORE, 0
        EXPECT  t_frees, 0
        EXPECT  t_cancels, 0
        EXPECT  copies, 4

        ; Told of the last part written: both files given to io_cancel
        ; (none is open, which the filer need not know); its drive's
        ; window is to list it again; it leaves the list, the others
        ; move up; the next one goes, from its file's start, with an
        ; empty bar. The memory stays, and the window. Nothing taken off
        ; a disk.
        JOB     copy
        JOB     tidy
        EXPECT  t_carry, 0
        EXPECT  t_cancels, 2
        EXPECT  copies, 3
        EXPECT  jobs_list + LB_COUNT, 3
        EXPECT  jobs + J_NAME + 5, 'R'
        EXPECT  jobs + J_NAME + 6, 0
        EXPECT  jobs + JOB_SIZE + J_NAME + 15, 'F'
        EXPECT  jobs + 2 * JOB_SIZE + J_NAME, 'M'
        EXPECT  jobs + 2 * JOB_SIZE + J_NAME + 16, 0
        EXPECT  jobs + 2 * JOB_SIZE + J_TO, T_TO
        EXPECT  t_reads, 4
        EXPECT  t_writes, 3
        EXPECT  cells, 0
        EXPECT  sum, 0
        EXPECT  stopping, 0
        EXPECT  relist + 2, 1
        EXPECT  relist, 0
        EXPECT  saying + 1, 0
        EXPECT  copying, >t_block
        EXPECT  t_frees, 0
        EXPECT  t_closes, 0
        EXPECT  t_commands, 1
        EXPECT  t_news, 1

        ; Cancel, a part of the copy that goes written: the ones that
        ; wait are given up at once, and the one that goes is to stop,
        ; which the list shows; again changes nothing. At its next
        ; part, read here, nothing more is read or copied: its file is
        ; closed, by a last part of one byte.
        JOB     from
        EXPECT  t_writes, 4
        JOB     copy
        EXPECT  t_reads, 5
        EXPECT  cells, 2
        lda     #0
        sta     t_draws
        sta     t_clears
        sta     relist + 2
        CANCEL
        EXPECT  t_clears, 1             ; (the command is taken)
        EXPECT  stopping, 1
        EXPECT  copies, 1
        EXPECT  jobs_list + LB_COUNT, 1
        EXPECT  t_cancels, 2
        EXPECT  t_draws, 1
        EXPECT  t_writes, 4
        EXPECT  t_closes, 0
        CANCEL
        EXPECT  stopping, 1
        EXPECT  copies, 1
        inc     t_stop
        JOB     from
        EXPECT  t_writes, 5
        EXPECT  t_reads, 5
        EXPECT  copy + RQ_LENGTH, 1
        EXPECT  copy + FL_MORE, 0
        EXPECT  copies, 1
        EXPECT  t_commands, 1
        EXPECT  t_cancels, 2
        EXPECT  t_closes, 0

        ; Told that it is closed: taken off its disk again (S0: and its
        ; name, to its drive), that drive not listed again; then as any
        ; copy that ended: with none left the memory is given back and
        ; the window closes.
        JOB     copy
        JOB     tidy
        dec     t_stop
        EXPECT  t_commands, 2
        EXPECT  t_cancels, 4
        EXPECT  copies, 0
        EXPECT  copying, 0
        EXPECT  relist + 2, 0
        EXPECT  saying + 1, 0
        EXPECT  t_reads, 5
        EXPECT  t_frees, 1
        EXPECT  t_closes, 1
        EXPECT  jobs_window + V_OWNER + 1, 0
        VALID   CM_CLOSE                ; a drive's window may close
        EXPECT  t_carry, 0

        ; Cancel, a copy going and one waiting, nothing of the one that
        ; goes written yet: the one that waits is given up at once, the
        ; one that goes is to stop. When it is told of its first part
        ; that is all: nothing closed by a part, nothing taken off the
        ; disk. With no copy left the memory is given back and the
        ; window closes. It has WF_CLOSE, without which a window does
        ; not close, only then.
        jsr     t_again
        jsr     t_name_copy
        lda     #2
        jsr     copy_across
        lda     #$FF
        sta     block_hi
        ASK     t_let
        lda     #0
        sta     block_hi
        EXPECT  copies, 2
        EXPECT  jobs_window + W_FLAGS, WF_MOVE
        CANCEL
        EXPECT  copies, 1
        EXPECT  stopping, 1
        EXPECT  jobs_list + LB_COUNT, 1
        EXPECT  t_closes, 0
        EXPECT  jobs_window + W_FLAGS, WF_MOVE
        JOB     from
        EXPECT  t_writes, 0
        EXPECT  t_commands, 0
        EXPECT  t_cancels, 2
        EXPECT  copies, 0
        EXPECT  copying, 0
        EXPECT  t_frees, 1
        EXPECT  t_closes, 1
        EXPECT  t_valids, 1
        EXPECT  jobs_window + V_OWNER + 1, 0
        EXPECT  jobs_window + W_FLAGS, WF_MOVE | WF_CLOSE
        EXPECT  relist + 2, 0
        EXPECT  t_reads, 1
        EXPECT  t_errors, 0
        VALID   CM_CLOSE
        EXPECT  t_carry, 0

        ; A copy stopped at a part written (not read): closed by a last
        ; part of one byte as well, and taken off its disk.
        jsr     t_again
        jsr     t_name_copy
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        JOB     from
        CANCEL
        inc     t_stop
        JOB     copy
        EXPECT  t_writes, 2
        EXPECT  t_reads, 1
        EXPECT  copy + RQ_LENGTH, 1
        EXPECT  t_commands, 0
        JOB     copy
        JOB     tidy
        dec     t_stop
        EXPECT  t_commands, 1
        EXPECT  copies, 0
        EXPECT  copying, 0
        EXPECT  t_closes, 1
        EXPECT  relist + 2, 0

        ; One stopped during its last part is whole on its disk when
        ; told of: taken off it all the same.
        jsr     t_again
        lda     #100
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        JOB     from
        EXPECT  t_writes, 1
        EXPECT  copy + FL_MORE, 0
        CANCEL
        JOB     copy
        JOB     tidy
        EXPECT  t_writes, 1
        EXPECT  t_commands, 1
        EXPECT  copies, 0
        EXPECT  relist + 2, 0

        ; The window stays, empty, when a dialog runs in front of it as
        ; the active window (selected, without the focus): the copy
        ; ended, the memory given back, nothing closed, whatever event
        ; it gets. A copy asked for then finds it open. With the focus
        ; it closes.
        jsr     t_again
        lda     #100
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        lda     #SF_VISIBLE | SF_SELECTED
        sta     jobs_window + V_STATE
        JOB     from
        JOB     copy
        JOB     tidy
        EXPECT  copies, 0
        EXPECT  copying, 0
        EXPECT  t_frees, 1
        EXPECT  t_closes, 0
        EXPECT  jobs_window + V_OWNER + 1, 1
        JOB_OTHER
        EXPECT  t_closes, 0
        EXPECT  t_frees, 1
        lda     #0                      ; (the next file from its start)
        sta     t_cancels
        lda     #2
        jsr     copy_across
        EXPECT  t_opens, 0
        EXPECT  t_news, 2
        EXPECT  copies, 1
        EXPECT  t_reads, 2
        lda     #SF_VISIBLE | SF_SELECTED | SF_FOCUSED
        sta     jobs_window + V_STATE
        JOB     from
        JOB     copy
        JOB     tidy
        EXPECT  copies, 0
        EXPECT  t_closes, 1
        EXPECT  jobs_window + V_OWNER + 1, 0
        EXPECT  t_frees, 2

        ; One that stayed closes at its next event with the focus, or
        ; when it is no longer the active window.
        jsr     t_again
        lda     #100
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        lda     #SF_VISIBLE | SF_SELECTED
        sta     jobs_window + V_STATE
        JOB     from
        JOB     copy
        JOB     tidy
        EXPECT  t_closes, 0
        lda     #SF_VISIBLE | SF_SELECTED | SF_FOCUSED
        sta     jobs_window + V_STATE
        JOB_OTHER
        EXPECT  t_closes, 1
        EXPECT  jobs_window + V_OWNER + 1, 0
        EXPECT  t_frees, 1
        jsr     t_again
        lda     #100
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        lda     #SF_VISIBLE | SF_SELECTED
        sta     jobs_window + V_STATE
        JOB     from
        JOB     copy
        JOB     tidy
        EXPECT  t_closes, 0
        lda     #SF_VISIBLE
        sta     jobs_window + V_STATE
        JOB_OTHER
        EXPECT  t_closes, 1
        EXPECT  jobs_window + V_OWNER + 1, 0

        ; The second part could not be written: no more is read; the
        ; file read, still open, goes to io_cancel; the copy's drive is
        ; to be listed again all the same (what there is of it is
        ; there), and it is to be said; the window closes. A window of
        ; the filer's with the focus then lists and says, once.
        jsr     t_again
        lda     #2
        sta     t_write_fails
        lda     #IO_DRIVE
        sta     t_result
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        JOB     from
        JOB     copy
        JOB     from                    ; written, which fails
        EXPECT  t_writes, 2
        EXPECT  copying, >t_block
        JOB     copy
        JOB     tidy
        EXPECT  t_carry, 0
        EXPECT  t_reads, 2
        EXPECT  copying, 0
        EXPECT  copies, 0
        EXPECT  t_frees, 1
        EXPECT  t_cancels, 2
        EXPECT  t_closes, 1
        EXPECT  t_commands, 1
        EXPECT  relist + 2, 0
        EXPECT  failures + 1, >t_fails
        EXPECT  t_wakes, 1              ; (for a window with the focus)
        EXPECT  t_errors, 0
        lda     #1
        sta     window2 + V_OWNER + 1
        SELF    window0
        lda     #SF_FOCUSED
        sta     window0 + V_STATE
        OTHER
        EXPECT  t_carry, 1
        EXPECT  t_lists, 0
        EXPECT  t_listed, 0
        EXPECT  relist + 2, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <t_fails
        EXPECT  t_unfails, 1
        EXPECT  t_wakes, 2              ; (for the next box, if any)
        EXPECT  failures + 1, 0
        EXPECT  self, <window0          ; (kept)
        EXPECT  self + 1, >window0
        OTHER                           ; listed and said once
        EXPECT  t_errors, 1
        EXPECT  t_lists, 0
        lda     #0
        sta     window0 + V_STATE

        ; The copy window with the focus lists and says at once, and
        ; closes after that.
        jsr     t_again
        lda     #1
        sta     t_read_fails
        lda     #IO_NO_FILE
        sta     t_result
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        lda     #SF_VISIBLE | SF_SELECTED | SF_FOCUSED
        sta     jobs_window + V_STATE
        JOB     from
        EXPECT  t_writes, 0
        EXPECT  copying, 0
        EXPECT  t_frees, 1
        EXPECT  t_cancels, 2
        EXPECT  t_closes, 1
        EXPECT  t_lists, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <t_fails
        EXPECT  t_unfails, 1
        lda     #0
        sta     window2 + V_OWNER + 1

        ; A later part could not be read: no more is written; the copy,
        ; still open, goes to io_cancel; said.
        jsr     t_again
        lda     #3
        sta     t_read_fails
        lda     #IO_TIMEOUT
        sta     t_result
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        JOB     from
        JOB     copy
        JOB     from
        JOB     copy                    ; the third read, which fails
        EXPECT  t_reads, 3
        EXPECT  t_cancels, 0
        inc     t_stop
        JOB     from
        JOB     copy
        dec     t_stop
        JOB     tidy
        EXPECT  t_writes, 3
        EXPECT  copying, 0
        EXPECT  t_frees, 1
        EXPECT  t_cancels, 2
        BOX     "Could not read:", "LETTER FROM HOME"

        ; A copy that could not be read, and after it one that goes
        ; well, to another drive: what is to be said of the first still
        ; waits, and both drives are listed again (their windows open).
        jsr     t_again
        lda     #1
        sta     t_read_fails
        lda     #IO_NO_FILE
        sta     t_result
        lda     #100
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        lda     #FIRST_DRIVE + 1
        sta     t_to
        lda     #1
        jsr     copy_across
        SELF    jobs_window
        EXPECT  copies, 2
        EXPECT  jobs + JOB_SIZE + J_TO, FIRST_DRIVE + 1
        JOB     from                    ; the first one's read, which fails
        EXPECT  copies, 1
        EXPECT  t_reads, 2
        EXPECT  failures + 1, >t_fails
        EXPECT  copy + RQ_DEVICE, FIRST_DRIVE + 1
        JOB     from
        JOB     copy
        JOB     tidy
        EXPECT  copies, 0
        EXPECT  copying, 0
        EXPECT  failures + 1, >t_fails
        EXPECT  relist + 2, 0
        EXPECT  relist + 1, 1
        lda     #1
        sta     window2 + V_OWNER + 1
        sta     window1 + V_OWNER + 1
        SELF    window0
        lda     #SF_FOCUSED
        sta     window0 + V_STATE
        OTHER
        EXPECT  t_lists, 1
        EXPECT  t_listed, FIRST_DRIVE + 1
        EXPECT  t_errors, 1
        EXPECT  relist + 2, 0
        EXPECT  relist + 1, 0
        lda     #0
        sta     window0 + V_STATE
        sta     window2 + V_OWNER + 1
        sta     window1 + V_OWNER + 1

        ; A file of one part exactly: read, its end with it; written as
        ; the last; done.
        jsr     t_again
        lda     #<COPY_BLOCK
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        JOB     from
        EXPECT  t_writes, 1
        EXPECT  copy + FL_MORE, 0
        JOB     copy
        JOB     tidy
        EXPECT  t_reads, 1
        EXPECT  copying, 0
        EXPECT  saying + 1, 0

        ; One byte more: a part with more to follow, then the byte.
        jsr     t_again
        lda     #<(COPY_BLOCK + 1)
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        JOB     from
        EXPECT  t_writes, 1
        JOB     copy
        EXPECT  t_reads, 2
        EXPECT  t_actual, 1
        JOB     from
        EXPECT  t_writes, 2
        EXPECT  copy + RQ_LENGTH, 1
        JOB     copy
        JOB     tidy
        EXPECT  t_reads, 2
        EXPECT  copying, 0

        ; An empty file: nothing read, and that written as the last.
        jsr     t_again
        lda     #0
        sta     t_length
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        EXPECT  t_news, 1
        EXPECT  t_reads, 1
        JOB     from
        EXPECT  t_writes, 1
        EXPECT  copy + RQ_LENGTH, 0
        JOB     copy
        JOB     tidy
        EXPECT  copying, 0
        EXPECT  saying + 1, 0
        EXPECT  t_commands, 1

        ; No memory for the block: said, nothing read, no copy asked
        ; for, no window opened.
        jsr     t_again
        inc     t_no_room
        lda     #2
        jsr     copy_across
        EXPECT  t_news, 1
        EXPECT  t_reads, 0
        EXPECT  copying, 0
        EXPECT  copies, 0
        EXPECT  t_opens, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <no_room
        EXPECT  t_text + 1, >no_room
        dec     t_no_room

        ; A file of 256 blocks and more is copied as any; its bar goes
        ; on a cell for every 37 parts or so, and the list is not drawn
        ; for the others.
        jsr     t_again
        lda     #$23
        sta     t_entry + T_ENTRY_BLOCKS
        inc     t_entry + T_ENTRY_BLOCKS + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        EXPECT  t_news, 1
        EXPECT  t_reads, 1
        EXPECT  t_errors, 0
        EXPECT  copy + FL_ROOM, $23
        EXPECT  copy + FL_ROOM + 1, $01
        lda     #3
        sta     t_entry + T_ENTRY_BLOCKS
        dec     t_entry + T_ENTRY_BLOCKS + 1
        lda     #0
        sta     t_draws
        JOB     from
        JOB     copy
        EXPECT  cells, 0
        EXPECT  sum, BAR_CELLS
        EXPECT  t_draws, 0
        lda     #<($0123 - BAR_CELLS)   ; (as after 36 parts)
        sta     sum
        lda     #>($0123 - BAR_CELLS)
        sta     sum + 1
        jsr     step
        EXPECT  cells, 1
        EXPECT  sum, 0
        EXPECT  sum + 1, 0
        EXPECT  t_draws, 1
        lda     #$FC                    ; (a sum that goes over a page)
        sta     sum
        jsr     step
        EXPECT  cells, 1
        EXPECT  sum, 4
        EXPECT  sum + 1, 1
        EXPECT  t_draws, 1
        lda     #IO_TIMEOUT             ; (and ended)
        sta     from + RQ_ERROR
        inc     t_stop
        JOB     from
        JOB     copy
        dec     t_stop
        JOB     tidy
        EXPECT  copying, 0

        ; A file longer than its directory says has a full bar, and no
        ; more.
        lda     #1
        sta     jobs_window + V_OWNER + 1 ; (open)
        sta     copy + FL_ROOM
        lda     #0
        sta     copy + FL_ROOM + 1
        sta     cells
        sta     sum
        sta     sum + 1
        sta     t_draws
        jsr     step
        EXPECT  cells, BAR_CELLS
        EXPECT  sum, 0
        EXPECT  t_draws, 1
        jsr     step
        EXPECT  cells, BAR_CELLS
        EXPECT  sum, 0
        EXPECT  t_draws, 1

        ; A row's last cells: the copy that goes has its bar, full up to
        ; cells, with the row's bits; stopping, it says so; one that
        ; waits says that. The cells before are left.
        lda     #'.'
        ldx     #JOBS_W - 1
@dots:
        sta     buf_code,x
        dex
        bpl     @dots
        lda     #3
        sta     cells
        lda     #0
        sta     stopping
        lda     #<jobs
        sta     r0
        lda     #>jobs
        sta     r0 + 1
        lda     #REVERSED
        jsr     draw_job
        EXPECT  buf_code + JOBS_W - BAR_CELLS - 1, '.'
        EXPECT  buf_code + JOBS_W - BAR_CELLS, CH_THUMB | REVERSED
        EXPECT  buf_code + JOBS_W - BAR_CELLS + 2, CH_THUMB | REVERSED
        EXPECT  buf_code + JOBS_W - BAR_CELLS + 3, CH_TRACK | REVERSED
        EXPECT  buf_code + JOBS_W - 1, CH_TRACK | REVERSED
        lda     #0
        sta     cells
        jsr     draw_job
        EXPECT  buf_code + JOBS_W - BAR_CELLS, CH_TRACK
        lda     #BAR_CELLS
        sta     cells
        lda     #0
        jsr     draw_job
        EXPECT  buf_code + JOBS_W - 1, CH_THUMB
        inc     stopping
        lda     #0
        jsr     draw_job
        EXPECT  buf_code + JOBS_W - BAR_CELLS, 's'
        EXPECT  buf_code + JOBS_W - 1, 'g'
        lda     #<(jobs + JOB_SIZE)
        sta     r0
        lda     #>(jobs + JOB_SIZE)
        sta     r0 + 1
        lda     #REVERSED
        jsr     draw_job
        EXPECT  buf_code + JOBS_W - BAR_CELLS, 'w' | REVERSED
        EXPECT  buf_code + JOBS_W - 2, 'g' | REVERSED
        EXPECT  buf_code + JOBS_W - 1, ' ' | REVERSED
        EXPECT  buf_code + JOBS_W - BAR_CELLS - 1, '.'
        lda     #0
        sta     stopping

        ; A drive that did not answer at start: said, nothing begun.
        jsr     t_again
        inc     t_unknown
        lda     #2
        jsr     copy_across
        EXPECT  t_news, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <not_there
        EXPECT  copying, 0
        EXPECT  copies, 0

        ; File's Copy runs its dialog; left with Cancel, nothing.
        jsr     t_again
        SELF    window0
        lda     #$FF
        sta     block_hi
        lda     #CM_CANCEL
        sta     t_answer
        lda     #$FF
        sta     t_pick
        lda     #$55
        sta     to_drive + CL_SEL
        jsr     copy_file
        EXPECT  t_dialogs, 1
        EXPECT  t_errors, 0
        EXPECT  t_news, 0
        EXPECT  copies, 0
        inc     t_check                 ; the dialog's drive, shown picked:
        lda     to_drive + CL_SEL       ; the file's own
        cmp     index
        beq     :+
        jmp     t_failed
:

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
        sta     t_items
        lda     #>t_table2
        sta     t_items + 1
        COPY_AS t_part
        EXPECT  t_news, 1
        EXPECT  t_text, <no_room
        COPY_AS t_let
        EXPECT  t_news, 0
        EXPECT  t_text, <own_name
        lda     #<t_table
        sta     t_items
        lda     #>t_table
        sta     t_items + 1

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
        ; its window listed again.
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
        EXPECT  copies, 1
        SELF    jobs_window
        JOB     from
        EXPECT  t_writes, 1
        EXPECT  copy + FL_MORE, 0
        JOB     copy
        JOB     tidy
        EXPECT  copying, 0
        EXPECT  t_cancels, 2
        EXPECT  t_frees, 1
        EXPECT  t_lists, 0
        EXPECT  saying + 1, 0
        EXPECT  relist, 1
        lda     #0                      ; (no list of its to give back first)
        sta     block_hi
        SELF    window0
        lda     #SF_FOCUSED
        sta     window0 + V_STATE
        OTHER
        EXPECT  t_lists, 1
        EXPECT  t_listed, FIRST_DRIVE
        EXPECT  relist, 0

        ; The room the copy says it takes: the file's blocks in its
        ; directory. A disk that has not that room refuses the first
        ; part's write: it is to be said, nothing more is read, and both
        ; blocks go to io_cancel; nothing is taken off the disk.
        jsr     t_again
        lda     #0
        sta     window0 + V_STATE
        sta     window0 + V_OWNER + 1
        lda     #2
        sta     to_drive + CL_VALUE
        lda     #<t_entry
        sta     file
        lda     #>t_entry
        sta     file + 1
        lda     #1
        sta     t_write_fails
        lda     #IO_FULL
        sta     t_result
        lda     #$A5
        sta     copy + FL_ROOM
        sta     copy + FL_ROOM + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        EXPECT  copy + FL_ROOM, 3
        EXPECT  copy + FL_ROOM + 1, 0
        JOB     from
        EXPECT  t_writes, 1
        JOB     copy                    ; refused: nothing to delete
        EXPECT  t_reads, 1
        EXPECT  copying, 0
        EXPECT  t_cancels, 2
        EXPECT  t_frees, 1
        EXPECT  t_commands, 0
        EXPECT  copies, 0
        EXPECT  relist + 2, 0
        BOX     "No room on the disk:", "COPY"

        ; A file of no block takes one; one of a page of blocks, as
        ; many.
        jsr     t_again
        lda     #<t_empty
        sta     file
        lda     #>t_empty
        sta     file + 1
        lda     #2
        jsr     copy_across
        EXPECT  copy + FL_ROOM, 1
        EXPECT  copy + FL_ROOM + 1, 0
        EXPECT  jobs + J_BLOCKS, 1
        jsr     t_again
        lda     #<t_page
        sta     file
        lda     #>t_page
        sta     file + 1
        lda     #2
        jsr     copy_across
        EXPECT  copy + FL_ROOM, 0
        EXPECT  copy + FL_ROOM + 1, 1

        jmp     t_endings

; ------------------------------------------------------------------------
; How a copy ends: it is written under a name of its own (t_write_file
; sees to that) and named when it is whole; a file of that name is
; deleted only then. And the user's own commands, not waited for.
; ------------------------------------------------------------------------

; A copy of one part written to T_TO, as COPY: its last command is next.
.macro WRITTEN
        jsr     t_whole
.endmacro

; Fails unless the copy that went is gone from the list, the memory given
; back.
.macro ENDED
        EXPECT  copies, 0
        EXPECT  copying, 0
        EXPECT  t_frees, 1
        EXPECT  t_closes, 1
.endmacro

t_whole:
        jsr     t_again
        jsr     t_name_copy
        lda     #<t_entry
        sta     file
        lda     #>t_entry
        sta     file + 1
        lda     #100
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        JOB     from
        JOB     copy
        rts

t_endings:
        ; Written: named, and the copy still in the list until the drive
        ; has done that.
        WRITTEN
        EXPECT  t_commands, 1
        SENT    "R0:COPY=UNFINISHED COPY"
        EXPECT  copies, 1
        EXPECT  t_frees, 0
        JOB     tidy
        ENDED
        EXPECT  t_commands, 1
        EXPECT  relist + 2, 1
        EXPECT  saying + 1, 0

        ; There is a file of that name: deleted, the copy named again.
        WRITTEN
        SAYS    IO_DRIVE, "63,FILE EXISTS,00,00"
        JOB     tidy
        EXPECT  t_commands, 2
        SENT    "S0:COPY"
        EXPECT  copies, 1
        SAYS    IO_OK, "01, FILES SCRATCHED,01,00"
        JOB     tidy
        EXPECT  t_commands, 3
        SENT    "R0:COPY=UNFINISHED COPY"
        SAYS    IO_OK, "00, OK,00,00"
        JOB     tidy
        ENDED
        EXPECT  t_commands, 3
        EXPECT  relist + 2, 1
        EXPECT  saying + 1, 0

        ; It is there still (locked): it stays, the copy goes; said.
        WRITTEN
        SAYS    IO_DRIVE, "63,FILE EXISTS,00,00"
        JOB     tidy
        JOB     tidy
        SAYS    IO_DRIVE, "63,FILE EXISTS,00,00"
        JOB     tidy
        EXPECT  t_commands, 4
        SENT    "S0:UNFINISHED COPY"
        EXPECT  copies, 1
        SAYS    IO_OK, "01, FILES SCRATCHED,01,00"
        JOB     tidy
        ENDED
        EXPECT  t_commands, 4
        EXPECT  relist + 2, 0
        BOX     "Could not copy:", "COPY"

        ; The old file gone, the copy not named, whatever for: it is all
        ; there is, and stays; said, and its drive listed. An error the
        ; drive says, and none that came (the text is the one before's).
        WRITTEN
        SAYS    IO_DRIVE, "63,FILE EXISTS,00,00"
        JOB     tidy
        JOB     tidy
        SAYS    IO_DRIVE, "26,WRITE PROTECT ON,18,00"
        JOB     tidy
        ENDED
        EXPECT  t_commands, 3
        EXPECT  relist + 2, 1
        BOX     "Could not copy:", "COPY"
        WRITTEN
        SAYS    IO_DRIVE, "63,FILE EXISTS,00,00"
        JOB     tidy
        JOB     tidy
        SAYS    IO_TIMEOUT, "63,FILE EXISTS,00,00"
        JOB     tidy
        ENDED
        EXPECT  t_commands, 3
        EXPECT  relist + 2, 1
        BOX     "Could not copy:", "COPY"

        ; Deleting the old one failed: the naming tells.
        WRITTEN
        SAYS    IO_DRIVE, "63,FILE EXISTS,00,00"
        JOB     tidy
        SAYS    IO_TIMEOUT, ""
        JOB     tidy
        SENT    "R0:COPY=UNFINISHED COPY"
        JOB     tidy
        ENDED

        ; Not named at once for another reason, or with no answer:
        ; nothing deleted but the copy. When that fails too, its drive is
        ; listed, with what is left there.
        WRITTEN
        SAYS    IO_DRIVE, "60,WRITE FILE OPEN,00,00"
        JOB     tidy
        EXPECT  t_commands, 2
        SENT    "S0:UNFINISHED COPY"
        JOB     tidy
        ENDED
        EXPECT  relist + 2, 0
        BOX     "Could not copy:", "COPY"
        WRITTEN
        SAYS    IO_DRIVE, "33,SYNTAX ERROR,00,00"
        JOB     tidy
        SENT    "S0:UNFINISHED COPY"
        JOB     tidy
        ENDED
        WRITTEN
        SAYS    IO_NO_DEVICE, "63,FILE EXISTS,00,00"
        JOB     tidy
        SENT    "S0:UNFINISHED COPY"
        SAYS    IO_NO_DEVICE, ""
        JOB     tidy
        ENDED
        EXPECT  relist + 2, 1
        BOX     "Could not copy:", "COPY"

        ; Cancel while it is named: with a file of that name there the
        ; copy goes, the file untouched, nothing said.
        WRITTEN
        CANCEL
        SAYS    IO_DRIVE, "63,FILE EXISTS,00,00"
        JOB     tidy
        EXPECT  t_commands, 2
        SENT    "S0:UNFINISHED COPY"
        JOB     tidy
        ENDED
        EXPECT  relist + 2, 0
        EXPECT  saying + 1, 0

        ; Named already, or the old one being deleted: finished.
        WRITTEN
        CANCEL
        JOB     tidy
        ENDED
        EXPECT  t_commands, 1
        EXPECT  relist + 2, 1
        WRITTEN
        SAYS    IO_DRIVE, "63,FILE EXISTS,00,00"
        JOB     tidy
        CANCEL
        JOB     tidy
        SENT    "R0:COPY=UNFINISHED COPY"
        JOB     tidy
        ENDED
        EXPECT  t_commands, 3
        EXPECT  relist + 2, 1

        ; One not written on: taken off, the file it was to replace not
        ; named to the drive at all.
        jsr     t_again
        jsr     t_name_copy
        lda     #2
        sta     t_write_fails
        lda     #IO_TIMEOUT
        sta     t_result
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        JOB     from
        JOB     copy
        JOB     from
        JOB     copy
        EXPECT  t_commands, 1
        SENT    "S0:UNFINISHED COPY"
        JOB     tidy
        ENDED
        BOX     "Could not copy:", "COPY"

        ; No room after all, with a part of it written: that is deleted.
        ; At any of the place's three bytes.
        lda     #2
t_place:
        pha
        jsr     t_whole
        ldx     #0
        stx     copy + RQ_POSITION
        stx     copy + RQ_POSITION + 1
        stx     copy + RQ_POSITION + 2
        pla
        pha
        tax
        lda     #1
        sta     copy + RQ_POSITION,x
        lda     #IO_FULL
        sta     copy + RQ_ERROR
        tax
        jsr     copy_unwritten
        EXPECT  t_commands, 2
        SENT    "S0:UNFINISHED COPY"
        pla
        sec
        sbc     #1
        bmi     t_placed
        jmp     t_place
t_placed:

        ; The copy window is not open for a copy until a part of it is
        ; written, and then at the next event of a window with the focus.
        jsr     t_again
        jsr     t_name_copy
        lda     #0
        sta     jobs_window + V_OWNER + 1
        lda     #WF_MOVE | WF_CLOSE     ; (as it closed before)
        sta     jobs_window + W_FLAGS
        lda     #<T_LENGTH
        sta     t_length
        lda     #>T_LENGTH
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        jsr     t_boxed
        SELF    jobs_window
        JOB     from
        jsr     t_boxed
        EXPECT  t_opens, 0
        EXPECT  t_wakes, 0
        SELF    jobs_window
        JOB     copy
        EXPECT  t_wakes, 1
        EXPECT  t_opens, 0
        OTHER                           ; (it has not the focus)
        EXPECT  t_opens, 0
        inc     copies                  ; (another waits)
        jsr     t_boxed
        dec     copies
        EXPECT  t_opens, 1
        EXPECT  t_selects, 1
        EXPECT  jobs_window + W_FLAGS, WF_MOVE
        EXPECT  jobs_window + V_OWNER + 1, 1
        jsr     t_boxed
        EXPECT  t_opens, 1
        SELF    jobs_window
        JOB     from
        JOB     copy
        EXPECT  t_wakes, 1

        ; One that is done before that, or refused: the window is not
        ; opened, nor closed.
        jsr     t_again
        lda     #0
        sta     jobs_window + V_OWNER + 1
        lda     #WF_MOVE | WF_CLOSE
        sta     jobs_window + W_FLAGS
        lda     #100
        sta     t_length
        lda     #0
        sta     t_length + 1
        lda     #2
        jsr     copy_across
        SELF    jobs_window
        JOB     from
        JOB     copy
        JOB     tidy
        EXPECT  copies, 0
        EXPECT  t_closes, 0
        jsr     t_boxed
        EXPECT  t_opens, 0
        EXPECT  opening, 0

        ; Two that fail before a box can say so, and a third while the
        ; first box is open: a box each, an event asked for after each.
        jsr     t_again
        jsr     t_name_copy
        lda     #2
        jsr     copy_across
        lda     #<unread
        ldy     #>unread
        ldx     #J_FROM
        ldy     #$A5
        sty     t_fails + FAIL_SIZE
        ldy     #>unread
        jsr     fail_copy
        EXPECT  t_fails + FAIL_SIZE, $A5 ; (not past its block)
        EXPECT  t_wakes, 1
        EXPECT  stopping, 1
        lda     #<not_written
        ldy     #>not_written
        ldx     #J_NAME
        jsr     fail_copy
        EXPECT  t_wakes, 2
        inc     t_meanwhile
        jsr     t_boxed
        EXPECT  t_errors, 1
        EXPECT  t_text, <(t_fails + FAIL_SIZE)
        EXPECT  t_unfails, 1
        EXPECT  t_unfailed, <(t_fails + FAIL_SIZE)
        EXPECT  t_wakes, 4              ; (the third's, and for the next)
        jsr     t_boxed
        EXPECT  t_text, <(t_fails + 2 * FAIL_SIZE)
        EXPECT  t_unfailed, <(t_fails + 2 * FAIL_SIZE)
        EXPECT  t_wakes, 5
        BOX     "Could not read:", "LETTER FROM HOME"
        EXPECT  t_errors, 3
        EXPECT  t_unfails, 3
        EXPECT  t_unfailed, <t_fails
        EXPECT  t_unfailed + 1, >t_fails
        EXPECT  t_wakes, 6
        jsr     t_boxed
        EXPECT  t_errors, 3

        ; No memory for the name: only why is said.
        jsr     t_again
        inc     t_no_room
        lda     #<unread
        ldy     #>unread
        ldx     #J_FROM
        jsr     fail_copy
        EXPECT  stopping, 1
        EXPECT  t_wakes, 1
        EXPECT  failures + 1, 0
        jsr     t_boxed
        EXPECT  t_text, <unread
        EXPECT  t_text + 1, >unread
        EXPECT  t_unfails, 0

        ; The one waiting goes when the first is named, not before.
        jsr     t_whole
        lda     #2
        jsr     copy_across
        EXPECT  copies, 2
        EXPECT  t_reads, 1
        JOB     tidy
        EXPECT  copies, 1
        EXPECT  t_reads, 2
        EXPECT  t_frees, 0
        JOB     from
        JOB     copy
        JOB     tidy
        ENDED

        ; Names a drive takes for more than one, and the one copies have
        ; meanwhile, are refused; so is a file of that name to be copied.
        lda     #<t_table
        sta     t_items
        lda     #>t_table
        sta     t_items + 1
        lda     #2
        sta     t_pick
        lda     #CM_OK
        sta     t_answer
.macro REFUSED name
        COPY_AS name
        EXPECT  t_dialogs, 1
        EXPECT  t_news, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <own_name
.endmacro
        lda     #$FF
        sta     block_hi
        SELF    window0
        REFUSED t_star
        REFUSED t_mark
        REFUSED t_comma
        REFUSED t_colon
        REFUSED t_equals
        REFUSED part_name
        COPY_AS t_nearly
        EXPECT  t_news, 1
        EXPECT  t_text, <no_room
        lda     #<t_table3
        sta     t_items
        lda     #>t_table3
        sta     t_items + 1
        COPY_AS t_copy
        EXPECT  t_dialogs, 0
        EXPECT  t_news, 0
        EXPECT  t_errors, 1
        EXPECT  t_text, <not_whole
        EXPECT  t_text + 1, >not_whole
        lda     #<t_table4              ; one that starts as that name is
        sta     t_items                ; copied as any
        lda     #>t_table4
        sta     t_items + 1
        COPY_AS t_copy
        EXPECT  t_dialogs, 1
        EXPECT  t_news, 1
        lda     #<t_table
        sta     t_items
        lda     #>t_table
        sta     t_items + 1

        ; A program picked is started, from the window's drive; the filer
        ; is not, but one whose name only starts or ends as its own is.
        POKE_JMP app_start, t_app_start
.macro PICKED name, count
        lda     #<name
        sta     t_items
        lda     #>name
        sta     t_items + 1
        jsr     start_focused
        EXPECT  t_starts, count
.endmacro
        PICKED  t_self, 0
        PICKED  t_longer, 1
        EXPECT  t_started, <t_longer_name
        EXPECT  t_started + 1, >t_longer_name
        EXPECT  t_started + 2, FIRST_DRIVE
        PICKED  t_shorter, 2
        PICKED  t_other, 3
        lda     #<t_table
        sta     t_items
        lda     #>t_table
        sta     t_items + 1

        ; Delete: sent, the pointer busy, nothing read or said yet; no
        ; other command taken and no window closed until it is done; the
        ; drive listed then, once a window has the focus.
        POKE_JMP message_box, t_yes
        jsr     t_again
        sta     window0 + V_STATE
        SELF    window0
        lda     #$FF
        sta     block_hi
        jsr     delete_file
        EXPECT  t_commands, 1
        SENT    "S0:LETTER FROM HOME"
        EXPECT  t_pointer, POINTER_BUSY
        EXPECT  t_lists, 0
        jsr     delete_file
        EXPECT  t_commands, 1
        jsr     arrow
        EXPECT  t_pointer, POINTER_BUSY
        VALID   CM_CLOSE
        EXPECT  t_carry, 1
        VALID   CM_QUIT
        EXPECT  t_carry, 1
        TELL    asked
        EXPECT  t_pointer, POINTER_ARROW
        EXPECT  relist, 1
        EXPECT  saying + 1, 0
        EXPECT  t_errors, 0
        VALID   CM_CLOSE
        EXPECT  t_carry, 0

        ; Rename, which the drive refuses: what it says is shown. With
        ; no answer: that.
        lda     #3
        sta     name_input + IL_LEN
        lda     #'N'
        sta     name_input + IL_DATA
        lda     #'E'
        sta     name_input + IL_DATA + 1
        lda     #'W'
        sta     name_input + IL_DATA + 2
        lda     #0
        sta     t_typed + 1
        lda     #$FF
        sta     t_pick
        jsr     rename_file
        EXPECT  t_commands, 2
        SENT    "R0:LETTER FROM HOME=LETTER FROM HOME"

        ; Its dialog has no drive to choose, not by a letter either; a
        ; copy's has. Left without a name, or not with OK: nothing.
        EXPECT  name_dialog + V_H, 8
        EXPECT  name_dialog + W_FRAME + V_H, 8
        EXPECT  name_dialog + W_TITLE, <rename_title
        EXPECT  name_dialog + W_TITLE + 1, >rename_title
        EXPECT  to_drive + V_STATE, SF_DISABLED
        EXPECT  to_label + V_STATE, SF_DISABLED
        EXPECT  name_ok + V_Y, 5
        EXPECT  name_cancel + V_Y, 5
        lda     #COPY_SHAPE
        jsr     ask_name
        beq     t_bad_name
        EXPECT  name_dialog + V_H, 13
        EXPECT  name_dialog + W_FRAME + V_H, 13
        EXPECT  name_dialog + W_TITLE, <copy_title
        EXPECT  to_drive + V_STATE, SF_VISIBLE
        EXPECT  to_label + V_STATE, SF_VISIBLE
        EXPECT  name_cancel + V_Y, 10
        lda     #CM_CANCEL
        sta     t_answer
        lda     #RENAME_SHAPE
        jsr     ask_name
        bne     t_bad_name
        lda     #CM_OK
        sta     t_answer
        lda     #<t_none
        sta     t_typed
        lda     #>t_none
        sta     t_typed + 1
        lda     #RENAME_SHAPE
        jsr     ask_name
        beq     t_no_name
t_bad_name:
        jmp     t_failed
t_no_name:
        lda     #0
        sta     t_typed + 1
        lda     #IO_DRIVE
        sta     asked + RQ_ERROR
        TELL    asked
        EXPECT  saying, <asked_text
        EXPECT  saying + 1, >asked_text
        jsr     delete_file
        lda     #IO_NO_FILE
        sta     asked + RQ_ERROR
        TELL    asked
        EXPECT  saying, <asked_text
        jsr     delete_file
        lda     #IO_TIMEOUT
        sta     asked + RQ_ERROR
        TELL    asked
        EXPECT  saying, <not_there
        EXPECT  saying + 1, >not_there
        lda     #0
        sta     block_hi
        lda     #1
        sta     window0 + V_OWNER + 1
        lda     #SF_FOCUSED
        sta     window0 + V_STATE
        OTHER
        EXPECT  t_lists, 1
        EXPECT  t_errors, 1
        EXPECT  t_text, <not_there

        ; A drive's window opened first: made in a block of the filer's,
        ; with its own title, bar and number, and opened; opened again:
        ; the same one, only selected. Self is kept.
        jsr     t_again
        POKE_JMP mem_new_block, t_new_window
        POKE_JMP open_window, t_open_drive
        POKE_JMP window_init, t_rts
        POKE_JMP insert, t_rts
        POKE_JMP select_next, t_made_current
        lda     #$A5
        ldx     #DRIVE_SIZE
@fill:
        sta     t_made,x
        dex
        bpl     @fill
        SELF    window0
        lda     #18                     ; not what Y happens to have
        sta     owner
        lda     #3
        CALL    open_drive
        EXPECT  t_carry, 0
        EXPECT  t_news, 1
        EXPECT  t_opens, 1
        EXPECT  t_lists, 1
        EXPECT  t_listed, FIRST_DRIVE + 3
        EXPECT  windows + 6, <t_made
        EXPECT  windows + 7, >t_made
        EXPECT  t_made + DRIVE_INDEX, 3
        EXPECT  t_made + W_TITLE, <title3
        EXPECT  t_made + W_TITLE + 1, >title3
        EXPECT  t_made + LIST + LB_BAR, <(t_made + BAR)
        EXPECT  t_made + LIST + LB_BAR + 1, >(t_made + BAR)
        EXPECT  t_made, <filer_class
        EXPECT  t_made + W_FLAGS, WF_ALL
        EXPECT  t_made + BAR + SB_PAGE, 1
        EXPECT  t_currents, 1
        EXPECT  t_made + DRIVE_SIZE, $A5
        EXPECT  self, <window0
        EXPECT  self + 1, >window0
        lda     #1
        sta     t_made + V_OWNER + 1
        lda     #3
        CALL    open_drive
        EXPECT  t_news, 1
        EXPECT  t_opens, 1
        EXPECT  t_selects, 1

        ; Closed and opened again: not made again.
        lda     #0
        sta     t_made + V_OWNER + 1
        lda     #3
        CALL    open_drive
        EXPECT  t_news, 1
        EXPECT  t_opens, 2

        ; No memory for one: said, nothing opened, none kept.
        lda     #1
        sta     t_no_room
        lda     #4
        CALL    open_drive
        EXPECT  t_carry, 1
        EXPECT  t_errors, 1
        EXPECT  t_text, <no_room
        EXPECT  t_text + 1, >no_room
        EXPECT  t_opens, 2
        EXPECT  windows + 9, 0
        EXPECT  self, <window0

        lda     #0
        tax
        jmp     _exit

; mem_new_block: a drive's window's, for the filer: t_made, or none.
t_new_window:
        inc     t_news
        cmp     #DRIVE_SIZE
        bne     t_wrong7
        cpx     #0
        bne     t_wrong7
        cpy     owner
        bne     t_wrong7
        lda     t_no_room
        cmp     #1
        lda     #<t_made
        ldx     #>t_made
        ldy     #0
        rts

; select_next: the list of the window made, the first part put in it; C
; is not kept.
t_made_current:
        cmp     #0
        bne     t_wrong7
        inc     t_currents
        sec
        rts

; open_window: t_made, counted.
t_open_drive:
        cmp     #<t_made
        bne     t_wrong7
        cpx     #>t_made
        bne     t_wrong7
        inc     t_opens
        rts
t_wrong7:
        jmp     t_failed

; message_box: Yes.
t_yes:
        lda     #CM_YES
        rts

; Puts COPY in the dialog's line.
t_name_copy:
        ldx     #T_COPY
        stx     name_input + IL_LEN
@name:
        lda     t_copy,x
        sta     name_input + IL_DATA,x
        dex
        bpl     @name
        rts

t_failed:
        lda     t_check
        bne     @number
        lda     #$FF                    ; (the count lost: a failure all the
@number:                                ; same, never 0)
        ldx     #0
        jmp     _exit

; Before a copy: nothing counted, no part fails, the file T_LENGTH bytes
; long; the window worked on is window 0, as a command there makes it,
; nothing waits to be shown, no copy is asked for, the copy window is
; open, the copy goes to T_TO as COPY, and the drives and places the
; blocks hold are not this copy's.
;
; @return A  0
t_again:
        lda     #T_TO
        sta     t_to
        lda     #1
        sta     jobs_window + V_OWNER + 1
        lda     #WF_MOVE
        sta     jobs_window + W_FLAGS
        lda     #0
        sta     index
        sta     saying + 1
        sta     failures + 1
        sta     copies
        sta     copying
        sta     stopping
        sta     opening
        sta     jobs_window + V_STATE
        sta     jobs_list + LB_COUNT
        ldx     #WINDOWS
@lists:
        sta     relist,x
        dex
        bpl     @lists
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

; The file with no block, with many, and with a page of them.
t_empty:    .byte "LETTER FROM HOME", 0, DIR_SEQ
            .word 0
t_many:     .byte "LETTER FROM HOME", 0, DIR_SEQ
            .word $0123
t_page:     .byte "LETTER FROM HOME", 0, DIR_SEQ
            .word $0100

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
t_star:     .byte "A*", 0
t_mark:     .byte "?A", 0
t_comma:    .byte "A,B", 0
t_colon:    .byte "1:A", 0
t_equals:   .byte "A=B", 0
t_nearly:   .byte "UNFINISHED COP", 0

; A copy left unfinished, and its table.
t_left:     .byte "UNFINISHED COPY", 0, DIR_SEQ
            .word 3
t_table3:   .word t_left
t_almost:   .byte "UNFINISHED COP", 0, DIR_SEQ
            .word 3
t_table4:   .word t_almost

; Programs: the filer, and others of nearly that name.
t_self:     .word * + 2
            .byte "FILER", 0, DIR_USR
t_longer:   .word t_longer_name
t_longer_name:
            .byte "FILER2", 0, DIR_USR
t_shorter:  .word * + 2
            .byte "FILE", 0, DIR_USR
t_other:    .word * + 2
            .byte "TILER", 0, DIR_USR
t_starts:   .byte 0             ; times app_start was called,
t_started:  .res 3              ; and with what: A, X, Y

        .segment "CODE"

t_app_start:
        sta     t_started
        stx     t_started + 1
        sty     t_started + 2
        inc     t_starts
        rts

t_error:
        sta     t_text
        stx     t_text + 1
        sta     r1
        stx     r1 + 1
        ldy     #$FF                    ; the text kept
@char:
        iny
        lda     (r1),y
        sta     t_said,y
        bne     @char
        inc     t_errors
        lda     t_meanwhile             ; a copy fails meanwhile
        beq     @done
        dec     t_meanwhile
        lda     #<unread
        ldy     #>unread
        ldx     #J_FROM
        jsr     fail_copy
@done:
        ldx     #$EE
        ldy     #$EE
        sec
t_rts:
        rts

; queue_put: the event that says nothing, counted.
t_wake:
        cmp     #<wake
        bne     t_not_wake
        cpx     #>wake
        bne     t_not_wake
        inc     t_wakes
        lda     wake
        cmp     #EV_BROADCAST
        bne     t_not_wake
        lda     wake + 1
        cmp     #CM_IO_DONE
        beq     t_not_wake
        clc
        rts
t_not_wake:
        jmp     t_failed

; An event for window 0, with the focus.
t_boxed:
        lda     #0                      ; (r1 is nobody's)
        sta     r1
        sta     r1 + 1
        SELF    window0
        lda     #SF_FOCUSED
        sta     window0 + V_STATE
        OTHER
        lda     #0
        sta     window0 + V_STATE
        rts

; Fails unless the box said A/X.
t_compare:
        sta     r1
        stx     r1 + 1
        ldy     #$FF
@char:
        iny
        lda     (r1),y
        cmp     t_said,y
        bne     t_not_wake
        cmp     #0
        bne     @char
        rts

t_fail_lo:  .lobytes t_fails, t_fails + FAIL_SIZE, t_fails + 2 * FAIL_SIZE
t_fail_hi:  .hibytes t_fails, t_fails + FAIL_SIZE, t_fails + 2 * FAIL_SIZE

; clear_event: counted.
t_clear:
        inc     t_clears
        rts

t_set_pointer:
        sta     t_pointer
        rts

t_draw:
        inc     t_draws
        rts

; dialog_run: counted. The user leaves it with t_answer, having typed
; t_typed in the name's line (its high byte 0: the line as it is) and
; picked window t_pick (below 0: the one it had). It keeps none of the
; registers: r2 comes back pointing at something else.
t_dialog:
        inc     t_dialogs
        lda     #<t_dialogs
        sta     r2
        lda     #>t_dialogs
        sta     r2 + 1
        lda     t_typed + 1
        beq     @pick
        sta     r0 + 1
        lda     t_typed
        sta     r0
        ldy     #0
@char:
        lda     (r0),y
        beq     @typed
        sta     name_input + IL_DATA,y
        iny
        bne     @char
@typed:
        sty     name_input + IL_LEN
@pick:
        lda     t_pick
        bmi     @answer
        sta     to_drive + CL_VALUE
@answer:
        lda     t_answer
        ldy     #0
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

; DIRECTORY's DIR_READ: counted, the drive added to t_listed; no files.
t_dir_read:
        clc
        adc     t_listed
        sta     t_listed
        inc     t_lists
        sec
        rts

; mem_new_block: COPY_BLOCK bytes asked for, for the filer; t_block, or
; none.
t_new_block:
        cmp     #FAIL_SIZE              ; for what is to be said of a copy
        beq     @fail                   ; that failed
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
@fail:
        cpx     #0
        bne     t_wrong
        cpy     owner
        bne     t_wrong
        lda     t_no_room
        cmp     #1
        bcs     @spoiled
        ldy     t_fail_at               ; one after another
        inc     t_fail_at
        lda     t_fail_lo,y
        ldx     t_fail_hi,y
@spoiled:
        ldy     #$EE
        pha
        lda     #$EE                    ; (r2 is not kept)
        sta     r2
        sta     r2 + 1
        pla
        rts

; mem_dispose_block: of t_block, or of what was to be said of a copy.
t_dispose:
        cmp     #<t_block
        beq     @block
        sta     t_unfailed
        stx     t_unfailed + 1
        inc     t_unfails
        rts
@block:
        cpx     #>t_block
        bne     t_wrong
        inc     t_frees
        rts
t_wrong:
        jmp     t_failed

; io_cancel: of the file read, then of its copy, for each copy that
; ends. The next one's files stand at their start.
t_cancel:
        tay
        lda     t_cancels
        lsr     a
        tya
        bcs     @copy
        cmp     #<from
        bne     t_wrong
        cpx     #>from
        bne     t_wrong
        inc     t_cancels
        rts
@copy:
        cmp     #<copy
        bne     t_wrong
        cpx     #>copy
        bne     t_wrong
        inc     t_cancels
        lda     #0
        sta     t_at
        sta     t_at + 1
        sta     t_put
        sta     t_put + 1
        rts

; open_window: the copy window, for the filer; counted, and open.
t_open:
        cmp     #<jobs_window
        bne     t_wrong
        cpx     #>jobs_window
        bne     t_wrong
        cpy     owner
        bne     t_wrong
        inc     t_opens
        lda     #1
        sta     jobs_window + V_OWNER + 1
        rts

; select: counted; of the dialog's line, not.
t_select:
        lda     self
        cmp     #<name_input
        bne     @count
        lda     self + 1
        cmp     #>name_input
        beq     @done
@count:
        inc     t_selects
@done:
        rts


; window_handle_event: CM_CLOSE with no info closes the copy window, which
; self is, when it has WF_CLOSE and may (group_valid): counted, and not
; open. As it closes, its views tell it of the focus they lose: an event
; of its own in the middle of that, which must not close it again.
; Other events are left.
t_window:
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @left
        lda     event + EVENT_COMMAND
        cmp     #CM_CLOSE
        bne     @left
        lda     event + EVENT_INFO
        ora     event + EVENT_INFO + 1
        bne     t_wrong
        lda     self
        cmp     #<jobs_window
        bne     t_wrong
        lda     self + 1
        cmp     #>jobs_window
        bne     t_wrong
        lda     jobs_window + W_FLAGS
        and     #WF_CLOSE
        beq     @left
        lda     #CM_CLOSE
        jsr     group_valid
        bcs     @left
        inc     t_closes
        lda     t_closes                ; (twice would not end)
        cmp     #9
        bcs     t_wrong6a
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_RELEASED_FOCUS
        sta     event + EVENT_COMMAND
        jsr     jobs_handle_event
        lda     #0
        sta     jobs_window + V_OWNER + 1
        sta     event + EVENT_TYPE
@left:
        clc
        rts

; The kernel sends a DOS command for the filer (write_file, UNIT_DOS), and
; has its answer at once, a good one: the user's (asked) to the drive of
; window 0, the window told, or the copy's (tidy) to the copy's drive, the
; copy window told; counted, and kept (t_sent).
t_dos_asked:
        cpx     #>asked
        bne     t_wrong6a
        ldx     #0
        lda     asked + RQ_DEVICE
        cmp     #FIRST_DRIVE
        bne     t_wrong6
        lda     asked + RQ_REPLY
        cmp     #<window0
        bne     t_wrong6
        lda     asked + RQ_REPLY + 1
        cmp     #>window0
        beq     t_sends
t_wrong6a:
        jmp     t_failed
t_dos_tidy:
        cpx     #>tidy
        bne     t_wrong6a
        ldx     #tidy - asked
        lda     tidy + RQ_DEVICE
        cmp     t_to
        bne     t_wrong6a
        lda     tidy + RQ_REPLY
        cmp     #<jobs_window
        bne     t_wrong6a
        lda     tidy + RQ_REPLY + 1
        cmp     #>jobs_window
        bne     t_wrong6a
t_sends:
        lda     asked + RQ_UNIT,x
        cmp     #UNIT_DOS
        bne     t_wrong6
        lda     asked + RQ_COMMAND,x
        cmp     #IO_WRITE
        bne     t_wrong6
        lda     asked + RQ_DATA,x
        sta     r1
        lda     asked + RQ_DATA + 1,x
        sta     r1 + 1
        lda     asked + RQ_LENGTH,x
        cmp     #COMMAND_MAX + 1
        bcs     t_wrong6
        tay
        lda     #0
        sta     asked + RQ_ERROR,x
@char:
        sta     t_sent,y
        dey
        bmi     @sent
        lda     (r1),y
        jmp     @char
@sent:
        inc     t_commands
        rts
t_wrong6:
        jmp     t_failed

; app_open: the application vector has, the drive, and the file's name in
; doc_name.
t_app_open:
        sta     r0
        stx     r0 + 1
        cpy     #T_DRIVE
        bne     t_wrong5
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
        bne     t_wrong5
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

; The file copied: from the focused file's drive, by its name and type,
; COPY_BLOCK bytes into t_block, more to follow, the copy window told,
; from where the file stands. It gets COPY_BLOCK bytes with more to come (IO_TOO_LONG), and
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
        jsr     t_named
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
; once: to the copy's drive (t_to), under part_name, the bytes that were
; read, from t_block, where the copy stands; more to follow exactly when
; the file read goes on. Its place is moved on then. A copy that is to
; stop (t_stop) gets a last part of one byte instead. Write number
; t_write_fails fails with t_result.
t_write_file:
        cmp     #<asked
        bne     :+
        jmp     t_dos_asked
:       cmp     #<tidy
        bne     :+
        jmp     t_dos_tidy
:       inc     t_writes
        cmp     #<copy
        bne     t_wrong2
        cpx     #>copy
        bne     t_wrong2
        lda     copy + RQ_DEVICE
        cmp     t_to
        bne     t_wrong2
        lda     t_stop                  ; a last part of one byte
        beq     @part
        lda     copy + RQ_LENGTH
        eor     #1
        ora     copy + RQ_LENGTH + 1
        ora     copy + FL_MORE
        bne     t_wrong2
        beq     @name                   ; always
@part:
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
@name:
        lda     #<part_name             ; under the name it has meanwhile
        sta     r0
        lda     #>part_name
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
; t_block, the copy window told. Keeps X.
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
        cmp     #<jobs_window
        bne     t_wrong4
        lda     from + RQ_REPLY + 1,x
        cmp     #>jobs_window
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

; target_call: A/X called with self target; self is kept, target is as it
; was, and C comes back.
t_target_call:
        sta     @call + 1
        stx     @call + 2
        lda     self
        pha
        lda     self + 1
        pha
        lda     target
        sta     self
        lda     target + 1
        sta     self + 1
        bne     @call                   ; (one, not none)
        jmp     t_failed
@call:
        jsr     $0000
        lda     self
        sta     target
        lda     self + 1
        sta     target + 1
        pla
        sta     self + 1
        pla
        sta     self
        rts
