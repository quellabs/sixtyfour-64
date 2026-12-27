; The filer: drives' directories in windows, as Windows Explorer. The
; shell starts it with a drive (app_open's argument). One filer holds
; every drive's window, so a running one gets CM_APP_OPEN instead and
; opens or brings forward that drive's window. It ends when its last
; window closes.
;
; Each window lists a drive's directory in a list box, each file with its
; size in the drive's blocks. A double click on
; an application (a USR file), SPACE or File's Open starts it from that
; drive; on a SEQ file it opens the file in the application its first
; line names, or else in NOTEPAD (document.inc). Rename and Delete use
; the drive's DOS commands (R, S), whose errors are shown as the drive
; gives them. Another drive's window is opened from its icon on the
; desktop.
;
; A document's first line, and a file that is copied, are read and
; written by the kernel (read_file, write_file) while the desktop goes
; on: the filer waits for neither, and goes on with them when a window
; of its is told (settle). A file is copied a part at a time, read and
; written in turns through one small block of memory, however long it
; is, to another drive or under another name on its own: a drive's own
; copy command (C) keeps it busy for longer than the bus waits for it.
; The copy says what room it takes, the file's blocks in its directory
; (FL_ROOM), so that a disk without that room refuses it before any of
; it is written.
;
; Copies are asked for one after another and done one at a time: up to
; JOBS of them wait in a list (jobs), which is the filer's, and the copy
; window only shows it: a row for each copy, with its name and how far
; it is, a bar for the one that goes. It opens when the first part of a
; copy is written: one that is refused, as the disk has no room for it,
; only gets a box. The window is on the desktop as
; any other, without a close box, and the copies go on behind other
; windows. Its Cancel gives all of them up; a copy stopped halfway is
; taken off its disk again. One that fails is told in a box, with its
; name, as soon as a window of the filer's has the focus; the others go
; on.
;
; A copy is written under a name of its own (part_name) and gets the name
; asked for when it is whole. So a file it is to replace stays as it was
; until then, whatever happens to the copy: only when the drive says that
; there is a file of that name is it deleted, and the copy then renamed.
; A copy that fails is taken off its disk; what cannot be (the disk is
; out) is there under that name, and the next copy to it takes its place.
;
; DOS commands (Delete, Rename, and a copy's) are not waited for either:
; the kernel sends them and tells the window (UNIT_DOS, request.inc).
;
; The files are listed by name; the View menu lists them by type or as on
; the disk instead, or the largest first, in every window (DIRECTORY's DIR_SORT, which does not
; read the disk again).

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "controls.inc"
        .include "scrollbar.inc"
        .include "listbox.inc"
        .include "charset.inc"
        .include "directory.inc"
        .include "request.inc"
        .include "document.inc"

WINDOWS         = 5             ; drives 8 to 11, and the RAM disk
FIRST_DRIVE     = 8
RAM_WINDOW      = 4             ; the RAM disk's (REU)
RAM_DRIVE       = 16

; Its own commands, in the order of routines.
CM_OPEN         = CM_USER       ; start the focused application
CM_REFRESH      = CM_USER + 1   ; read the directory again
CM_RENAME       = CM_USER + 2
CM_DELETE       = CM_USER + 3
CM_COPY_FILE    = CM_USER + 4
CM_SORT         = CM_USER + 5   ; to CM_SORT + 3: list the files by DIR_BY_
COMMANDS        = 9

; The View menu's orders are DIRECTORY's, DIR_BY_.
SORTS           = 4
SORT_TEXT       = 10            ; the bytes of each one's text

COMMAND_MAX     = 4 + 2 * DIR_NAME_MAX ; R0:new=old
COPY_BLOCK      = 254           ; bytes copied at a time: a disk block's
JOBS            = 4             ; copies asked for at a time: the copy
                                ; window's rows
BAR_CELLS       = 8             ; a copy's bar, as long as the words in
                                ; its place
JOBS_W          = DIR_NAME_MAX + 1 + BAR_CELLS  ; a row: name, bar

; A copy asked for: its name first, which is its row's text.
J_NAME          = 0             ; the copy's name, ending in 0
J_FROM          = DIR_NAME_MAX + 1 ; the file's
J_DRIVE         = J_FROM + DIR_NAME_MAX + 1 ; 1: the file's drive
J_TO            = J_DRIVE + 1   ; 1: the copy's
J_TYPE          = J_TO + 1      ; 1: the type's first letter
J_BLOCKS        = J_TYPE + 1    ; 2: the file's blocks: the copy's room
JOB_SIZE        = J_BLOCKS + 2
        .assert JOBS * JOB_SIZE < 256, error, "the copies are indexed with a byte"

; What a box is to say of a copy that failed, in a block of memory: why, a
; RETURN and the name, ending in 0; then the block of the one before.
FAIL_NEXT       = 21 + DIR_NAME_MAX + 1 ; 2: (high byte 0: none)
FAIL_SIZE       = FAIL_NEXT + 2

; The commands for a copy that is written (tidying), in their order: it
; gets its name; when there is a file of that name, that one is deleted
; and the copy named again. T_OFF: it is given up, and deleted.
T_NAME          = 1
T_OLD           = 2
T_AGAIN         = 3
T_OFF           = 4
MARK_LEN        = .strlen(DOC_MARK)
HEAD            = MARK_LEN + DOC_NAME_MAX + 1 ; a document's bytes that name its
                                ; application, its space too

        .segment "TAG"

        APPLICATION 1, init, quit, "FILER", "DIRECTORY", "LISTBOX", "SCROLLBAR"

        .segment "DATA"

; A drive's window, as each is before it is made (make_window): its list
; box and scroll bar, then which drive window it is (DRIVE_INDEX). Every
; drive's opens at the same place.
pattern:
        WINDOW_OF filer_class, 1, 1, 26, 16, 0, WF_ALL, menu_list, 0
        LIST_BOX 1, 1, 23, 14, 0, GF_GROW_SIZE, draw_size
        SCROLL_BAR 24, 1, 1, 14, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
        .byte   0
DRIVE_SIZE  = * - pattern
.if DRIVE_SIZE > 128
        .error "make_window counts its bytes down with bpl"
.endif
DRIVE_INDEX = DRIVE_SIZE - 1                                    ; which one it is
BAR         = DRIVE_INDEX - SCROLLBAR_SIZE                      ; its bar
LIST        = BAR - LISTBOX_SIZE                                ; its list box

; The dialogs: a new name; a name and the drive to copy to. Both input
; lines lie within a page of name_input (file_to_input).
name_dialog: DIALOG 6, 7, 28, 8, rename_title
name_label: LABEL  2, 2, 5, name_text, name_input
name_input: INPUT_LINE 8, 2, 18, DIR_NAME_MAX
name_ok:    BUTTON 3, 5, 10, ok_text, CM_OK, BF_DEFAULT
name_cancel: BUTTON 15, 5, 10, cancel_text, CM_CANCEL, 0
copy_dialog: DIALOG 6, 5, 28, 13, copy_title
copy_label: LABEL  2, 2, 5, name_text, copy_input
copy_input: INPUT_LINE 8, 2, 18, DIR_NAME_MAX
to_label:   LABEL  2, 4, 9, to_text, to_drive
to_drive:   RADIO_BUTTONS 2, 5, 14, WINDOWS, drive_items
copy_ok:    BUTTON 3, 10, 10, ok_text, CM_OK, BF_DEFAULT
copy_cancel: BUTTON 15, 10, 10, cancel_text, CM_CANCEL, 0

; The copy window, under where the drives' windows open, as a dialog:
; the copies asked for in a list box that only shows them (LIST_BOX's
; record, its table filled in; it takes no events and no row of it is
; focused; no scroll bar, as every row is in sight) and, at the bottom,
; Cancel, for all of them. It has no close box: WF_CLOSE, without which
; a window does not close either (File's Close), is its only when the
; filer closes it (jobs_handle_event).
jobs_window: WINDOW_OF jobs_class, 1, 18, JOBS_W + 14, JOBS + 2, copying_title, WF_MOVE | WF_CLOSE
jobs_list:  VIEW 0, 1, 1, JOBS_W, JOBS, SF_VISIBLE, 0, 0, 0
            .word jobs_table, 0, 0, $FFFF, 0, draw_job
jobs_cancel: BUTTON JOBS_W + 2, JOBS - 1, 10, cancel_text, CM_CANCEL, 0
.if jobs_cancel - jobs_list <> LISTBOX_SIZE
        .error "jobs_list is a list box"
.endif
.if copy_input - name_input + IL_DATA + DIR_NAME_MAX > 255
        .error "file_to_input indexes the input lines from name_input"
.endif

; The files the kernel reads and writes for the filer (read_file,
; write_file): look, a document's first bytes; from, the file of the
; copy that goes, read a part at a time (FL_MORE) into a block of memory,
; and copy, its copy, each part written from there. The two are the first
; of the copies asked for, by the names it has, and tell the copy window.
; look's drive and the window to tell are filled in each time; so are
; the two's drives, type and block, and how long the part written is.
; asked is the user's DOS command, tidy the one for the copy that goes,
; each with its text after it, which the drive's status takes the place
; of. The filer tells the five apart by their addresses' low bytes (told).
look:       FILE_BLOCK 8, DIR_SEQ, doc_name, head, HEAD, 0
from:       FILE_BLOCK 8, 0, jobs + J_FROM, 0, COPY_BLOCK, jobs_window, 1
copy:       FILE_BLOCK 8, 0, part_name, 0, 0, jobs_window
asked:      REQUEST 8, UNIT_DOS, IO_WRITE, asked_text, 0, 0
asked_text: .res COMMAND_STATUS + 1
tidy:       REQUEST 8, UNIT_DOS, IO_WRITE, tidy_text, 0, jobs_window
tidy_text:  .res COMMAND_STATUS + 1
        .assert COMMAND_MAX <= COMMAND_STATUS, error, "a command must fit"
copying     = from + RQ_DATA + 1 ; not 0 while copies are asked for: the
                                ; block of memory they go through
        .assert COPY_BLOCK < 256, error, "a part's length is one byte (told)"
.if tidy_text + COMMAND_STATUS + 1 - look > 255
        .error "told tells the files apart by their low bytes"
.endif

; The windows' titles; without their first space, the drives' names in
; the copy dialog.
title0:     .byte " #8 ", 0
title1:     .byte " #9 ", 0
title2:     .byte " #10 ", 0
title3:     .byte " #11 ", 0
title4:     .byte " REU ", 0

; The View menu's texts, a bullet in front of the order chosen.
.macro SORT_ITEM mark, text
        .assert .strlen(text) + 2 = SORT_TEXT, error, "the View menu's texts are as long"
        .byte   mark, text, 0
.endmacro
sort_texts:
        SORT_ITEM CH_BULLET, " By name"
        SORT_ITEM ' ', " By type"
        SORT_ITEM ' ', " On disk"
        SORT_ITEM ' ', " By size"
order:      .byte DIR_BY_NAME       ; the order chosen

dir_read:   jmp     $0000           ; DIRECTORY's DIR_READ, found at init
dir_sort:   jmp     $0000           ; and its DIR_SORT
new_list:   jmp     $0000           ; LISTBOX's LB_NEW_LIST

        .segment "RODATA"

filer_class:
        .word   view_draw, filer_handle_event, window_set_state
        .word   group_change_bounds, filer_valid, filer_shutdown

jobs_class:
        .word   view_draw, jobs_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown


; The copies asked for, as the copy window's list has them, and where
; each one is.
jobs_table:
        .repeat JOBS, i
        .word   jobs + i * JOB_SIZE
        .endrepeat
job_at:
        .repeat JOBS + 1, i
        .byte   i * JOB_SIZE
        .endrepeat
waiting_text:   .byte "waiting "
stopping_text:  .byte "stopping"
words_end:
.if words_end - stopping_text <> BAR_CELLS || stopping_text - waiting_text <> BAR_CELLS
        .error "the words are as long as the bar"
.endif

; The commands' routines, less 1 (filer_handle_event).
.define ROUTINES start_focused-1, read_list-1, rename_file-1, delete_file-1, copy_file-1, sort_command-1, sort_command-1, sort_command-1, sort_command-1
routines_lo: .lobytes ROUTINES
routines_hi: .hibytes ROUTINES
        .assert CM_SORT - CM_USER + SORTS = COMMANDS, error, "routines follow the commands"

menu_list:  .byte 2
            .word file_menu, view_menu
file_menu:  .word file_title
            .byte 8
            ITEM  CM_OPEN, 'o', open_text
            ITEM  CM_REFRESH, 'l', refresh_text
            SEPARATOR
            ITEM  CM_RENAME, 'r', rename_text
            ITEM  CM_DELETE, 'd', delete_text
            ITEM  CM_COPY_FILE, 'c', copy_text
            SEPARATOR
            ITEM  CM_CLOSE, 'w', close_text
view_menu:  .word view_title
            .byte SORTS
            ITEM  CM_SORT + DIR_BY_NAME, 0, sort_texts
            ITEM  CM_SORT + DIR_BY_TYPE, 0, sort_texts + DIR_BY_TYPE * SORT_TEXT
            ITEM  CM_SORT + DIR_BY_SIZE, 0, sort_texts + DIR_BY_SIZE * SORT_TEXT
            ITEM  CM_SORT + DIR_BY_DISK, 0, sort_texts + DIR_BY_DISK * SORT_TEXT

file_title:     .byte "File", 0
open_text:      .byte "Open", 0
refresh_text:   .byte "Read again", 0
close_text:     .byte "Close", 0
rename_text:    .byte "Rename...", 0
delete_text:    .byte "Delete...", 0
copy_text:      .byte "Copy...", 0
rename_title:   .byte " Rename ", 0
copy_title:     .byte " Copy ", 0
name_text:      .byte "~N~ame", 0
to_text:        .byte "~T~o drive", 0
ok_text:        .byte "O~K~", 0
cancel_text:    .byte "Cancel", 0
drive_items:    .word title0 + 1, title1 + 1, title2 + 1, title3 + 1, title4 + 1
delete_ask:     .byte "Delete this file?", 0
dialog_views:   .word name_dialog, name_label, name_input, name_ok, name_cancel, 0
                .word copy_dialog, copy_label, copy_input, to_label, to_drive
                .word copy_ok, copy_cancel, 0
                .word jobs_window, jobs_list, jobs_cancel, 0, 0
view_title:     .byte "View", 0
not_there:      .byte "The drive does not answer.", 0
copying_title:  .byte " Copying ", 0
not_read:       .byte "The file could not be read.", 0
; Of a copy that failed, its name after it: FAIL_NEXT has room for 21.
no_space:       .byte "No room on the disk:", KEY_RETURN, 0
unread:         .byte "Could not read:", KEY_RETURN, 0
not_written:    .byte "Could not copy:", KEY_RETURN, 0
wake:           .byte EV_BROADCAST, 0, 0, 0 ; an event that says nothing
no_room:        .byte "There is not enough memory.", 0
list_full:      .byte "No more copies can wait.", 0
own_name:       .byte "The copy needs another name.", 0
part_name:      .byte "UNFINISHED COPY", 0 ; a copy's, until it is whole
not_whole:      .byte "Give this file another name first.", 0
wild:           .byte "*?,:="          ; in no copy's name: a drive takes
WILD            = * - wild              ; them for more than a name
mark:           .byte DOC_MARK
notepad_name:   .byte "NOTEPAD", 0
dir_name        = need_1        ; the tag's names
list_name       = need_2
bar_name        = need_3

        .segment "BSS"

owner:      .res 1
windows:    .res 2 * WINDOWS    ; the drives' windows: a block each, made
                                ; when it is opened first; 0 before that
block_lo:   .res WINDOWS        ; each window's directory: a block, or 0
block_hi:   .res WINDOWS
table_lo:   .res WINDOWS        ; and the table of its names
table_hi:   .res WINDOWS
index:      .res 1              ; the window worked on
drive:      .res 1              ; the drive of the file worked on
file:       .res 2              ; its name, in its window's directory
type:       .res 1              ; its type's first letter
command_at: .res 1              ; the request a DOS command is put together
                                ; in, less asked,
command_end: .res 1             ; and with how long it is so far
at:         .res 1              ; where in a list
count:      .res 1              ; characters left to add, or a list's files
looking:    .res 1              ; 1 while a document's first bytes are
                                ; read, 2 until it is opened; 0: none
head:       .res HEAD + 1       ; those bytes, and a 0
jobs:       .res JOBS * JOB_SIZE ; the copies asked for: the first one
                                ; goes, the others wait
copies:     .res 1              ; how many
to:         .res 1              ; the drive a copy asked for goes to
stopping:   .res 1              ; not 0: the one that goes is to stop
cells:      .res 1              ; its bar's cells that are full,
sum:        .res 2              ; and what there is towards the next
.if cells - stopping <> 1 || sum - stopping <> 2
        .error "start_copy clears the four"
.endif
tidying:    .res 1              ; what tidy is under way for (T_)
ordered:    .res 1              ; not 0: asked is under way
relist:     .res WINDOWS + 1    ; not 0: the window's drive changed, and
                                ; is to be listed again (the last: a
                                ; drive with no window)
saying:     .res 2              ; what a box is still to say (settle); high
                                ; byte 0: nothing
opening:    .res 1              ; not 0: the copy window is to open
failures:   .res 2              ; and of the copies that failed: the last
                                ; one's block (FAIL_), high byte 0: none

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the filer: finds its widgets, builds its dialogs and opens the
; drive asked for; if that drive did not answer at start, says so and
; ends.
;
; @param A  its owner
; @param X  the drive (app_open's argument), or 0 for drive 8
; ------------------------------------------------------------------------
init:
        sta     owner
        txa
        beq     @first
        jsr     drive_to_window
@first:
        pha                             ; the window to open
        jsr     find_widgets
        jsr     put_dialogs

        pla
        jsr     open_drive
        bcc     quit
        ldy     owner                   ; no window: nothing to show
        jmp     app_quit

; ------------------------------------------------------------------------
; Ends the filer: the system frees its windows and memory, directory
; blocks included.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Finds what the tag loaded: DIRECTORY's entries, LISTBOX's class and
; LB_NEW_LIST, and SCROLLBAR's class (widget_find gives classes in r1).
; ------------------------------------------------------------------------
find_widgets:
        lda     #<dir_name
        ldx     #>dir_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        LIB_ENTRY dir_read, DIR_READ
        LIB_ENTRY dir_sort, DIR_SORT
        lda     #<list_name
        ldx     #>list_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_ENTRY new_list, LB_NEW_LIST
        lda     r1
        sta     list_class
        sta     jobs_list + V_CLASS     ; the copy window's list too
        lda     r1 + 1
        sta     list_class + 1
        sta     jobs_list + V_CLASS + 1
        lda     #<bar_name
        ldx     #>bar_name
        jsr     widget_find
        lda     r1
        sta     bar_class
        lda     r1 + 1
        sta     bar_class + 1
        rts

        .segment "BSS"
list_class: .res 2              ; LISTBOX's class tables (LISTBOX_CLASS 0)
bar_class:  .res 2              ; SCROLLBAR's, right after (put_part)
        .segment "CODE"

; ------------------------------------------------------------------------
; Makes window index, in a block of its own that it keeps until the filer
; ends: its frame, list box and bar, the list current. Not on the desktop
; yet.
;
; @return self  the window; C  set when there is no memory
; ------------------------------------------------------------------------
make_window:
        lda     #DRIVE_SIZE
        ldx     #0
        ldy     owner
        jsr     mem_new_block
        bcs     @done
        sta     self
        stx     self + 1
        lda     index
        asl     a
        tax
        lda     self
        sta     windows,x
        lda     self + 1
        sta     windows + 1,x
        ldy     #DRIVE_SIZE - 1
@byte:
        lda     pattern,y
        sta     (self),y
        dey
        bpl     @byte
        ldy     #DRIVE_INDEX
        lda     index
        sta     (self),y
        ldy     #W_TITLE                ; its name in the copy dialog, with
        lda     drive_items,x           ; the space before that
        sec
        sbc     #1
        sta     (self),y
        iny
        lda     drive_items + 1,x
        sbc     #0
        sta     (self),y
        lda     #BAR
        jsr     part_to_target
        ldy     #LIST + LB_BAR
        lda     target
        sta     (self),y
        iny
        lda     target + 1
        sta     (self),y
        jsr     window_init
        lda     #LIST
        ldx     #0
        jsr     put_part
        lda     #BAR
        ldx     #bar_class - list_class
        jsr     put_part
        lda     #0
        jsr     select_next
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Gives the view A bytes into self its class and inserts it.
;
; @param X  0 for the list box's class, 2 for the bar's
; ------------------------------------------------------------------------
put_part:
        jsr     part_to_target
        ldy     #V_CLASS
        lda     list_class,x
        sta     (target),y
        iny
        lda     list_class + 1,x
        sta     (target),y
        jmp     insert

; ------------------------------------------------------------------------
; A window's drive, and a drive's window: drive 8 to 11's the drive less
; 8, the RAM disk's RAM_WINDOW; another drive's WINDOWS, whose drive is
; 0 (none).
;
; @param A  the window, or the drive
; @return A  the drive, or the window
; ------------------------------------------------------------------------
window_to_drive:
        cmp     #RAM_WINDOW
        beq     @ram
        bcs     @none
        adc     #FIRST_DRIVE            ; C clear
        rts
@ram:
        lda     #RAM_DRIVE
        rts
@none:
        lda     #0                      ; no drive: drive_known says so
        rts

drive_to_window:
        cmp     #RAM_DRIVE
        beq     @ram
        sec
        sbc     #FIRST_DRIVE
        cmp     #RAM_WINDOW
        bcc     @done
        lda     #WINDOWS
@done:
        rts
@ram:
        lda     #RAM_WINDOW
        rts

; ------------------------------------------------------------------------
; Points self at window A, and tells whether it is
; open; window_to_self does so for window index.
;
; @return Z  clear when it is open
; ------------------------------------------------------------------------
open_to_self:
        sta     index
window_to_self:
        lda     index
        asl     a
        tax
        lda     windows,x
        sta     self
        lda     windows + 1,x
        sta     self + 1
        beq     @done                   ; not made yet
        ldy     #V_OWNER + 1
        lda     (self),y
@done:
        rts

; ------------------------------------------------------------------------
; Points target at self's list box.
; ------------------------------------------------------------------------
list_to_target:
        lda     #LIST
        ; fall through

; ------------------------------------------------------------------------
; Points target at the view A bytes into self. Keeps X.
; ------------------------------------------------------------------------
part_to_target:
        clc
        adc     self
        sta     target
        lda     self + 1
        adc     #0
        sta     target + 1
        rts

; ------------------------------------------------------------------------
; Sets index to the drive window self is. Keeps X.
; ------------------------------------------------------------------------
self_to_index:
        ldy     #DRIVE_INDEX
        lda     (self),y
        sta     index
        rts

; ------------------------------------------------------------------------
; A drive window's events, after the window's own: the File and View
; menus, CM_APP_OPEN, and a file picked in the list, which starts it.
; A command's routine returns to arrow. The files the kernel reads and
; writes for the filer come first (settle): what is shown of them is
; shown in the event's place. Only a command or a file picked makes the
; window the one worked on (index): a window is told of its file
; wherever events are waited for, a dialog of the filer's own included.
; ------------------------------------------------------------------------
filer_handle_event:
        jsr     settle
        bcs     done
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        beq     @broadcast
        cmp     #EV_COMMAND
        bne     done
        lda     event + EVENT_COMMAND
        sec
        sbc     #CM_USER
        cmp     #COMMANDS
        bcs     done
        tax
        jsr     self_to_index           ; (keeps X)
        lda     #>(arrow - 1)
        pha
        lda     #<(arrow - 1)
        pha
        lda     routines_hi,x
        pha
        lda     routines_lo,x
        pha
        jmp     clear_event

@broadcast:
        lda     event + EVENT_COMMAND
        cmp     #CM_APP_OPEN
        beq     app_opened
        cmp     #CM_LIST_ITEM_SELECTED
        bne     done
        jsr     clear_event
        jsr     self_to_index
        ; fall through

; ------------------------------------------------------------------------
; Starts the focused file from window index's drive, if a USR file
; (app_start complains if it is not an application), or opens it, if a SEQ
; file. Keeps self.
; ------------------------------------------------------------------------
start_focused:
        jsr     focused_file
        bcs     done
        lda     type
        cmp     #DIR_SEQ
        bne     @program
        jmp     open_document
@program:
        cmp     #DIR_USR
        bne     done
        PUSH_SELF
        ldy     drive
        lda     file
        ldx     file + 1
        jsr     app_start
        POP_SELF
done:
        rts

; ------------------------------------------------------------------------
; CM_APP_OPEN broadcast: opens or brings forward the drive's window, if
; meant for this filer.
; ------------------------------------------------------------------------
app_opened:
        lda     event + EVENT_INFO
        cmp     owner
        bne     done
        ldx     event + EVENT_INFO + 1  ; clear_event keeps X
        jsr     clear_event
        txa
        jsr     drive_to_window
        jmp     open_drive

; ------------------------------------------------------------------------
; Opens a drive's window and reads its directory, or brings it forward if
; open. Keeps self.
;
; @param A  the window (drive_to_window)
; @return C  set when the drive did not answer at start, or there is no
;            memory for its window (said so)
; ------------------------------------------------------------------------
open_drive:
        sta     index
        jsr     window_to_drive
        jsr     drive_known
        bcs     not_answered
        PUSH_SELF
        jsr     window_to_self
        beq     @open
        jsr     select
        jmp     @back
@open:
        lda     self + 1
        bne     @made
        jsr     make_window
        bcs     @no_room
@made:
        jsr     read_list
        lda     self
        ldx     self + 1
        ldy     owner
        jsr     open_window
@back:
        POP_SELF
        clc
        rts
@no_room:
        POP_SELF
        lda     #<no_room
        ldx     #>no_room
        jmp     error_box

; ------------------------------------------------------------------------
; Says the drive did not answer at start.
;
; @return C  set
; ------------------------------------------------------------------------
not_answered:
        lda     #<not_there
        ldx     #>not_there
        jmp     error_box

; ------------------------------------------------------------------------
; Reads window index's directory (self the window) into its list box,
; freeing the old one first. Keeps self.
; ------------------------------------------------------------------------
read_list:
        jsr     busy
        jsr     give_back
        lda     index
        jsr     window_to_drive
        ldx     owner
        ldy     #DIR_ALL
        jsr     dir_read
        bcc     @read
        lda     #0                      ; none: an empty list
        tax
        tay
        sta     r1
        sta     r1 + 1
@read:
        sty     count
        ldy     index
        sta     block_lo,y
        txa
        sta     block_hi,y
        lda     r1
        sta     table_lo,y
        lda     r1 + 1
        sta     table_hi,y
        jsr     show_list
        ; fall through

; ------------------------------------------------------------------------
; Shows the arrow pointer again; not while a document is looked at, or the
; user's command is under way, which the busy pointer says.
; ------------------------------------------------------------------------
arrow:
        lda     looking
        ora     ordered
        bne     busy
        lda     #POINTER_ARROW
        .byte   $2C                     ; bit abs: skips the lda

; ------------------------------------------------------------------------
; Shows the busy pointer during drive work.
; ------------------------------------------------------------------------
busy:
        lda     #POINTER_BUSY
        jmp     pointer_set

; ------------------------------------------------------------------------
; Opens the focused SEQ file in the application its first bytes name, or
; else in NOTEPAD: the kernel reads those bytes (read_file) while the
; desktop goes on, and the window is told; settle has the rest. One
; document at a time: its name waits in doc_name, where its application
; finds it. Keeps self.
;
; @param file   its name
; @param drive  its drive
; ------------------------------------------------------------------------
open_document:
        lda     looking
        bne     @done
        jsr     file_to_r2
        ldy     #$FF
@name:
        iny
        lda     (r2),y
        sta     doc_name,y
        bne     @name
        lda     drive
        sta     look + RQ_DEVICE
        lda     self
        sta     look + RQ_REPLY
        lda     self + 1
        sta     look + RQ_REPLY + 1
        inc     looking
        lda     #<look
        ldx     #>look
        jsr     read_file
        jmp     busy
@done:
        rts

; ------------------------------------------------------------------------
; Goes on with a file the kernel reads or writes for the filer, when the
; event is the kernel telling the window that asked (CM_IO_DONE, the
; file's block with it): a drive's window of a document's first bytes,
; which are noted as read; the copy window of the copy that goes. A part
; read of it is written to its copy, as the last part when the file
; ended with it; a part written moves its bar on (step) and is followed
; by the next one read.
;
; A copy that is to stop (Cancel, or its file cannot be read on) stops
; here, at its next part. With nothing of it written that is all; else
; its file is closed, by a last part of one byte, and when the kernel
; tells of that, taken off its disk again (T_OFF): closed, so the disk
; needs no validating after. The one byte is for the 1541, which takes
; the next block as soon as one is full and keeps it, in no file, when
; the file is closed there. One that could not be written is taken off
; as well.
;
; After its last part it gets its name (T_NAME and on). Cancel still ends
; it until the file it replaces is to go; from there on it is finished.
; When the drive does not name it although that file is gone, the copy
; stays as it is, being all there is.
;
; Then the file still open, if any, is closed
; (io_cancel; the kernel closed the other), the copy leaves the list,
; and the next one that waits goes. With none left the memory is given
; back; the copy window closes then (jobs_handle_event). What is to be
; shown of the copy, settle shows.
;
; @param self  the view told
; ------------------------------------------------------------------------
told:
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_IO_DONE
        bne     @done
        lda     event + EVENT_INFO      ; which file's
        cmp     #<from
        beq     @read
        cmp     #<copy
        beq     copy_written
        cmp     #<tidy
        beq     @tidied
        cmp     #<asked
        beq     @ordered
        cmp     #<look
        bne     @done
        inc     looking                 ; read: to be opened
@done:
        rts
@tidied:
        jmp     tidied

        ; The user's command is done: its drive is listed again, and what
        ; the drive said of it shown when that is an error.
@ordered:
        dec     ordered
        jsr     arrow
        lda     asked + RQ_DEVICE
        jsr     drive_changed
        ldy     asked + RQ_ERROR
        beq     @done
        lda     #<not_there             ; (no status came)
        ldx     #>not_there
        cpy     #IO_NO_FILE
        bcc     @say
        lda     #<asked_text
        ldx     #>asked_text
@say:
        sta     saying
        stx     saying + 1
        rts

@read:
        ldx     from + RQ_ERROR
        beq     @write                  ; the file's end: the last part
        cpx     #IO_TOO_LONG            ; more of it follows
        beq     @write
        jmp     copy_unread
@write:
        lda     stopping
        bne     copy_stop
        stx     copy + FL_MORE
        lda     from + RQ_ACTUAL
copy_last:
        sta     copy + RQ_LENGTH
        lda     #<copy
        ldx     #>copy
        jmp     write_file

copy_written:
        ldx     copy + RQ_ERROR
        bne     copy_unwritten
        lda     jobs_window + V_OWNER + 1
        bne     @shown                  ; it is accepted: the copy window
        inc     opening                 ; opens (settle)
        jsr     wake_up
@shown:
        lda     copy + FL_MORE
        beq     copy_closed             ; the last part: its file is closed
        jsr     step
        lda     stopping
        bne     copy_stop
        lda     #<from
        ldx     #>from
        jmp     read_file

copy_stop:
        lda     copy + RQ_POSITION      ; how much of it is written
        ora     copy + RQ_POSITION + 1
        ora     copy + RQ_POSITION + 2
        bne     @close
        jmp     no_copy
@close:
        lda     #0                      ; closed, by a last part of one
        sta     copy + FL_MORE          ; byte
        lda     #1
        bne     copy_last               ; always

copy_closed:
        ldy     #T_NAME                 ; whole: it gets its name; stopped:
        lda     stopping                ; off its disk again
        beq     copy_tidy
copy_off:
        ldy     #T_OFF
copy_tidy:
        jmp     tidy_up

        ; Not written: the kernel closed what there is of it.
copy_unwritten:
        lda     #<no_space              ; (refused: nothing of it was)
        ldy     #>no_space
        cpx     #IO_FULL
        beq     copy_failed
copy_not:
        lda     #<not_written
        ldy     #>not_written
copy_failed:
        ldx     #J_NAME
        jsr     fail_copy
        lda     copy + RQ_ERROR         ; refused, as there is no room:
        eor     #IO_FULL                ; nothing is there to be deleted
        ora     copy + RQ_POSITION
        ora     copy + RQ_POSITION + 1
        ora     copy + RQ_POSITION + 2
        bne     copy_off
        jmp     no_copy

        ; Not read: what is written of the copy is closed first.
copy_unread:
        lda     #<unread
        ldy     #>unread
        ldx     #J_FROM
        jsr     fail_copy
        jmp     copy_stop

        ; The copy's command is done.
tidied:
        ldx     tidy + RQ_ERROR
        ldy     tidying
        cpy     #T_OFF
        beq     @is_off
        cpy     #T_OLD
        beq     @next                   ; whatever came of it: named again,
        cpx     #0                      ; which tells
        beq     @named
        lda     tidy_text               ; not named: there is a file of
        eor     #'6'                    ; that name (63)?
        bne     @unnamed
        lda     tidy_text + 1
        eor     #'3'
        bne     @unnamed
        cpx     #IO_DRIVE               ; (a status that came)
        bne     @unnamed
        cpy     #T_AGAIN
        beq     @kept                   ; and it stays (locked)
        lda     stopping
        bne     copy_off                ; Cancel: it does
@next:
        iny
        bne     copy_tidy               ; always

@kept:
        jmp     copy_not

@is_off:
        txa                             ; it could not be: its drive is
        beq     no_copy                 ; listed, with it
        bne     @named                  ; always

@unnamed:
        cpy     #T_NAME
        beq     @kept
        lda     #<not_written           ; the old file is gone: the copy
        ldy     #>not_written           ; stays, under part_name
        ldx     #J_NAME
        jsr     fail_copy
@named:
        lda     #0                      ; finished, Cancel or not
        sta     stopping
no_copy:
        lda     stopping                ; one stopped left its disk as it
        bne     @same                   ; was: not listed again
        lda     jobs + J_TO
        jsr     drive_changed
@same:
        lda     #<from                  ; the one still open, if any, is
        ldx     #>from                  ; closed
        jsr     io_cancel
        lda     #<copy
        ldx     #>copy
        jsr     io_cancel
        jsr     drop_job                ; the ones that wait move up,
        lda     copies
        beq     @none
        jmp     start_copy              ; and the first of them goes
@none:
        lda     from + RQ_DATA
        ldx     from + RQ_DATA + 1
        jsr     mem_dispose_block
        lda     #0
        sta     copying
        rts

; ------------------------------------------------------------------------
; The copy that goes has failed: it is to stop, and a box is to say why
; (settle). That needs an event for the filer's window with the focus, so
; one is put in the queue.
;
; @param A  why: a text ending in RETURN, low byte (Y high byte)
; @param X  the name to say with it: J_NAME or J_FROM
; ------------------------------------------------------------------------
fail_copy:
        pha
        tya
        pha
        txa
        pha
        inc     stopping
        lda     #FAIL_SIZE
        ldx     #0
        ldy     owner
        jsr     mem_new_block
        bcs     fail_said
        sta     r1
        stx     r1 + 1
        pla
        tax
        pla
        sta     r2 + 1
        pla
        sta     r2
        ldy     #0
@why:
        lda     (r2),y
        beq     @name
        sta     (r1),y
        iny
        bne     @why                    ; always
@name:
        lda     jobs,x
        sta     (r1),y
        inx
        iny
        cmp     #0
        bne     @name
        ldy     #FAIL_NEXT
        lda     failures
        sta     (r1),y
        iny
        lda     failures + 1
        sta     (r1),y
        lda     r1
        sta     failures
        lda     r1 + 1
        sta     failures + 1
        ; fall through

; ------------------------------------------------------------------------
; Puts an event in the queue that says nothing, for settle.
; ------------------------------------------------------------------------
wake_up:
        lda     #<wake
        ldx     #>wake
        jmp     queue_put
fail_said:                              ; no memory for it: only why
        pla
        pla
        sta     saying + 1
        pla
        sta     saying
        bcs     wake_up                 ; always

; ------------------------------------------------------------------------
; Notes that a drive's window is to be listed again (settle does it).
;
; @param A  the drive
; ------------------------------------------------------------------------
drive_changed:
        jsr     drive_to_window
        tax
        inc     relist,x
        rts

; ------------------------------------------------------------------------
; Sends the command for the copy that goes: the copy named as was asked
; (R0:name=part_name), or the file of that name deleted (S0:name), or
; the copy (S0:part_name).
;
; @param Y  which: T_
; ------------------------------------------------------------------------
tidy_up:
        sty     tidying
        tya
        ldx     #tidy - asked
        lsr     a
        lda     #'R'
        bcs     @start                  ; T_NAME, T_AGAIN
        lda     #'S'
@start:
        jsr     command_start
        lda     tidying
        cmp     #T_OFF
        beq     @part
        lda     #<(jobs + J_NAME)
        ldx     #>(jobs + J_NAME)
        jsr     add_text
        lda     tidying
        cmp     #T_OLD
        beq     @send
        lda     #'='
        jsr     add_char
@part:
        lda     #<part_name
        ldx     #>part_name
        jsr     add_text
@send:
        lda     jobs + J_TO
        .assert T_NAME & 1 && T_AGAIN & 1 && !(T_OLD & 1) && !(T_OFF & 1), error, "tidy_up's lsr"
        ; fall through

; ------------------------------------------------------------------------
; Has the kernel send the command put together to a drive; its request's
; view is told when the drive has done it.
;
; @param A  the drive
; ------------------------------------------------------------------------
send:
        ldx     command_at
        sta     asked + RQ_DEVICE,x
        lda     command_end
        sec
        sbc     command_at
        sta     asked + RQ_LENGTH,x
        txa
        ldx     #>asked
        clc
        adc     #<asked
        bcc     @page
        inx
@page:
        jmp     write_file

; ------------------------------------------------------------------------
; The first of the copies asked for goes: its files' drives, type and
; room, both from their first byte, its bar empty and nothing asking it
; to stop; its first part is asked for.
; ------------------------------------------------------------------------
start_copy:
        lda     jobs + J_DRIVE
        sta     from + RQ_DEVICE
        lda     jobs + J_TO
        sta     copy + RQ_DEVICE
        lda     jobs + J_TYPE
        sta     from + FL_TYPE
        sta     copy + FL_TYPE
        lda     jobs + J_BLOCKS
        sta     copy + FL_ROOM
        lda     jobs + J_BLOCKS + 1
        sta     copy + FL_ROOM + 1
        lda     #0
        ldx     #3
@start:
        sta     from + RQ_POSITION,x
        sta     copy + RQ_POSITION,x
        sta     stopping,x              ; (and cells, and sum)
        dex
        bpl     @start
        lda     #<from
        ldx     #>from
        jmp     read_file

; ------------------------------------------------------------------------
; A part of the copy is written, one block: its bar goes on. Each block
; adds the bar's cells to a sum, and each time that holds the file's
; blocks (FL_ROOM, from its directory) a cell is full: no multiplying,
; no dividing, any size. The list is drawn again only when a cell
; filled.
; ------------------------------------------------------------------------
step:
        ldx     cells
        lda     sum
        clc
        adc     #BAR_CELLS
        sta     sum
        bcc     @cell
        inc     sum + 1
@cell:
        lda     sum
        cmp     copy + FL_ROOM
        lda     sum + 1
        sbc     copy + FL_ROOM + 1
        bcc     @done
        sta     sum + 1
        lda     sum
        sbc     copy + FL_ROOM          ; (C set)
        sta     sum
        lda     cells                   ; a file longer than its directory
        cmp     #BAR_CELLS              ; says has a full bar
        bcs     @cell
        inc     cells
        bne     @cell                   ; always
@done:
        cpx     cells
        bne     show_jobs
        rts

; ------------------------------------------------------------------------
; Takes the first of the copies asked for, the one that went, out of
; them: the ones that wait move up, and the list is shown again.
; ------------------------------------------------------------------------
drop_job:
        ldy     #0
@move:
        lda     jobs + JOB_SIZE,y
        sta     jobs,y
        iny
        cpy     #(JOBS - 1) * JOB_SIZE
        bcc     @move
        dec     copies
        ; fall through

; ------------------------------------------------------------------------
; Shows the copies asked for in the copy window's list. Keeps self.
; ------------------------------------------------------------------------
show_jobs:
        lda     copies
        sta     jobs_list + LB_COUNT
        lda     #<jobs_list
        ldx     #>jobs_list
        jmp     draw_view_of

; ------------------------------------------------------------------------
; The copy window's events: the files the kernel reads and writes come
; first, as in a drive's window (settle).
;
; With no copy left after that the window closes: it is given WF_CLOSE
; and the command. That is done once: the window's views tell it of the
; focus they lose as it closes, which are events too, and it has
; WF_CLOSE by then. It stays, empty, while a dialog runs in front of it
; as the active window (selected, without the focus), which would have
; it back as the current view afterwards, and closes at its next event.
;
; Cancel gives up every copy asked for: those that wait at once, the one
; that goes at its next part (told), which the list shows meanwhile.
; ------------------------------------------------------------------------
jobs_handle_event:
        jsr     settle
        lda     copies                  ; (keeps C)
        bne     @event
        lda     jobs_window + W_FLAGS
        and     #WF_CLOSE
        bne     @window                 ; it closes already, or is not open
        ldy     #V_STATE
        lda     (self),y
        and     #SF_SELECTED | SF_FOCUSED
        cmp     #SF_SELECTED
        beq     @done
        lda     #WF_MOVE | WF_CLOSE
        sta     jobs_window + W_FLAGS
        lda     #EV_COMMAND             ; the command, for the window that
        sta     event + EVENT_TYPE      ; gets it (no info)
        lda     #CM_CLOSE
        sta     event + EVENT_COMMAND
        lda     #0
        sta     event + EVENT_INFO
        sta     event + EVENT_INFO + 1
@window:
        jmp     window_handle_event
@event:
        bcs     @done
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @window
        lda     event + EVENT_COMMAND
        cmp     #CM_CANCEL
        bne     @window
        jsr     clear_event
        lda     #1
        sta     copies
        sta     stopping
        jmp     show_jobs
@done:
        rts

; ------------------------------------------------------------------------
; Adds how far a copy is to its row (the copy window's LB_DETAIL), in
; the row's last BAR_CELLS cells: the one that goes has its bar, or that
; it is stopping; the others wait.
;
; @param r0  the copy: its name
; @param A   the bits to add to the codes
; ------------------------------------------------------------------------
draw_job:
        sta     z:bits                  ; (draw_size's)
        ldx     #BAR_CELLS - 1
@cell:
        lda     r0
        cmp     #<jobs
        bne     @waits
        lda     stopping
        bne     @stops
        lda     #CH_THUMB               ; full, up to cells
        cpx     cells
        bcc     @put
        lda     #CH_TRACK
        bne     @put                    ; always
@stops:
        lda     stopping_text,x
        bne     @put                    ; always: a letter
@waits:
        lda     waiting_text,x
@put:
        ora     z:bits
        sta     buf_code + JOBS_W - BAR_CELLS,x
        dex
        bpl     @cell
        rts

; ------------------------------------------------------------------------
; With every event a window of the filer's gets: goes on with the files
; the kernel reads and writes for it (told), and shows what is to be
; shown of them. That waits for a window of the filer's with the focus,
; as no dialog is open then: the drives that got a copy listed again, a
; box for what failed, the document looked at opened in its
; application.
;
; @return C  set when a box was shown or a document opened: the event is
;            no longer looked at
; ------------------------------------------------------------------------
settle:
        jsr     told
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @nothing
        ldx     #WINDOWS - 1
@lists:
        lda     relist,x
        beq     @listed
        lda     #0
        sta     relist,x
        txa
        pha
        jsr     refresh_window          ; (keeps self)
        pla
        tax
@listed:
        dex
        bpl     @lists
        lda     opening                 ; the copy window, unless no copy
        beq     @say                    ; is left: this window stays the
        lda     #0                      ; one worked in
        sta     opening
        lda     copies
        beq     @say
        lda     #WF_MOVE                ; no close box, and not closed by
        sta     jobs_window + W_FLAGS   ; File's Close
        lda     #<jobs_window
        ldx     #>jobs_window
        ldy     owner
        jsr     open_window
        jsr     select                  ; in front again
@say:
        ldx     saying + 1
        beq     @failures
        lda     #0
        sta     saying + 1
        lda     saying
        jmp     error_box               ; (C set)
@failures:
        lda     failures + 1
        bne     say_failure
@look:
        lda     looking
        cmp     #2
        bcc     @none                   ; none, or not read yet
        lda     #0
        sta     looking
        jsr     arrow
        lda     look + RQ_ERROR
        beq     @open
        cmp     #IO_TOO_LONG            ; the file goes on after them, as
        bne     @unseen                 ; most do
@open:
        jsr     document_app
        ldy     look + RQ_DEVICE
        jsr     app_open                ; keeps self
        sec
        rts
@unseen:
        lda     #<not_read
        ldx     #>not_read
        jmp     error_box               ; (C set)
@nothing:
        clc
@none:
        rts

; ------------------------------------------------------------------------
; Shows a box for the copy that failed last, and gives its block back. An
; event is put in the queue for the next box, if there are more.
;
; @param A  failures' high byte
; @return C  set
; ------------------------------------------------------------------------
say_failure:
        sta     r1 + 1
        tax
        lda     failures
        sta     r1
        pha
        txa
        pha
        ldy     #FAIL_NEXT
        lda     (r1),y
        sta     failures
        iny
        lda     (r1),y
        sta     failures + 1
        lda     r1
        jsr     error_box
        pla
        tax
        pla
        jsr     mem_dispose_block
        jsr     wake_up
        sec
        rts

; ------------------------------------------------------------------------
; Tells whether a drive's window may close, or the filer end: not while
; copies are asked for (the filer ending would leave the one that goes
; on its disk in part) or a document is looked at (its window is told).
;
; @param A  the command: CM_CLOSE, CM_QUIT, ...
; @return C  set when it may not
; ------------------------------------------------------------------------
filer_valid:
        cmp     #CM_CLOSE
        beq     @ask
        cmp     #CM_QUIT
        bne     @may
@ask:
        ldx     copying
        bne     @not
        ldx     looking
        bne     @not
        ldx     ordered
        bne     @not
@may:
        jmp     group_valid
@not:
        sec
        rts

; ------------------------------------------------------------------------
; Tells which application a document is for.
;
; @param head  its first bytes, look's RQ_ACTUAL of them; changed
; @return A  the application's name, ending in 0, low byte (X high byte)
; ------------------------------------------------------------------------
document_app:
        ldx     look + RQ_ACTUAL        ; at most HEAD
        lda     #0
        sta     head,x
        ldx     #MARK_LEN - 1
@mark:
        lda     head,x
        cmp     mark,x
        bne     @text
        dex
        bpl     @mark
        ldx     #MARK_LEN - 1
@char:
        inx
        lda     head,x
        cmp     #' '
        beq     @end
        bcs     @char                   ; to a RETURN or the 0 at the latest
@text:
        lda     #<notepad_name
        ldx     #>notepad_name
        rts
@end:
        lda     #0
        sta     head,x
        cpx     #MARK_LEN
        beq     @text                   ; no name
        lda     #<(head + MARK_LEN)
        ldx     #>(head + MARK_LEN)
        rts

; ------------------------------------------------------------------------
; Sorts window index's directory (self the window, count its files) and
; shows it in its list box, from its first file. Keeps self.
; ------------------------------------------------------------------------
show_list:
        ldx     index
        lda     table_lo,x
        sta     r1
        lda     table_hi,x
        sta     r1 + 1
        lda     count
        ldy     order
        jsr     dir_sort
        PUSH_SELF
        jsr     list_to_target
        lda     target
        sta     self
        lda     target + 1
        sta     self + 1
        ldx     index
        lda     table_lo,x
        sta     r1
        lda     table_hi,x
        sta     r1 + 1
        lda     count
        ldx     #0
        jsr     new_list
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Adds a file's size to its row (the lists' LB_DETAIL): its blocks, up to
; the column before the row's last; none when that would touch the name,
; nor in a row under 6 cells (a window's smallest list has 9).
;
; @param r0  the file's name, after its 0 its type and its blocks
; @param A   the bits to add to the codes
; ------------------------------------------------------------------------
number      = PROGRAM_ZP        ; 2: what is left of the blocks
bits        = PROGRAM_ZP + 2
digit       = PROGRAM_ZP + 3

draw_size:
        sta     bits
        ldy     #$FF
@end:
        iny
        lda     (r0),y
        bne     @end
        iny
        iny
        lda     (r0),y
        sta     number
        iny
        lda     (r0),y
        sta     number + 1

        ldx     #0                      ; the first digit: past leading 0s
@leading:
        jsr     compare_power
        bcs     @first
        inx
        cpx     #POWERS - 1
        bcc     @leading
@first:
        ldy     #V_W                    ; its column: X's of the last ones
        lda     (self),y
        sec
        sbc     #POWERS + 1
        bcc     @done
        stx     digit
        clc
        adc     digit
        cmp     buf_at
        bcc     @done
        beq     @done
        tay
@digit:
        lda     #'0'
        sta     digit
@count:
        jsr     compare_power
        bcc     @put
        sta     number + 1
        lda     number
        sbc     powers_lo,x             ; C set
        sta     number
        inc     digit
        bne     @count                  ; always
@put:
        lda     digit
        ora     bits
        sta     buf_code,y
        iny
        inx
        cpx     #POWERS
        bcc     @digit
@done:
        rts

; Compares number with power X: C clear when it is less; else A is the
; high byte of what is left without it.
compare_power:
        lda     number
        cmp     powers_lo,x
        lda     number + 1
        sbc     powers_hi,x
        rts

        .segment "RODATA"
.define TENS 10000, 1000, 100, 10, 1
powers_lo:  .lobytes TENS
powers_hi:  .hibytes TENS
POWERS      = * - powers_hi
        .segment "CODE"

; ------------------------------------------------------------------------
; The View menu: chooses an asked, marks it in the menu and lists the
; files of every open window by it. Keeps self.
; ------------------------------------------------------------------------
sort_command:
        lda     #' '
        ldx     order
        jsr     mark_order
        lda     event + EVENT_COMMAND   ; clear_event keeps it
        sec
        sbc     #CM_SORT
        sta     order
        tax
        lda     #CH_BULLET
        jsr     mark_order

        PUSH_SELF
        lda     #WINDOWS - 1
@window:
        jsr     open_to_self
        beq     @next
        jsr     list_to_target
        ldy     #LB_COUNT               ; at most 128
        lda     (target),y
        sta     count
        jsr     show_list
@next:
        ldx     index
        dex
        txa
        bpl     @window
        POP_SELF
        rts

; Puts A in front of order X's text.
mark_order:
        ldy     sort_marks,x
        sta     sort_texts,y
        rts

        .segment "RODATA"
sort_marks: .byte 0, SORT_TEXT, 2 * SORT_TEXT, 3 * SORT_TEXT
        .segment "CODE"

; ------------------------------------------------------------------------
; Frees window index's directory, if any.
; ------------------------------------------------------------------------
give_back:
        ldy     index
        ldx     block_hi,y
        beq     @done
        lda     #0
        sta     block_hi,y
        lda     block_lo,y
        jmp     mem_dispose_block
@done:
        rts

; ------------------------------------------------------------------------
; Finds the focused file for a command of the user's. One at a time: none
; is taken while another is under way, as the busy pointer says.
;
; @return as focused_file's
; ------------------------------------------------------------------------
may_order:
        lda     ordered
        cmp     #1
        bcs     no_file
        ; fall through

; ------------------------------------------------------------------------
; Finds the file focused in window index's list: sets file and r2 (its
; name), type (the letter after the name's end) and drive.
;
; @return C  set when the list is empty
; ------------------------------------------------------------------------
focused_file:
        ldx     index
        lda     block_hi,x
        beq     @none
        txa
        jsr     window_to_drive
        sta     drive
        jsr     list_to_target
        ldy     #LB_COUNT
        lda     (target),y
        beq     @none

        ldy     #LB_FOCUSED
        lda     (target),y
        asl     a
        tay
        ldx     index
        lda     table_lo,x
        sta     r0
        lda     table_hi,x
        sta     r0 + 1
        lda     (r0),y
        sta     file
        sta     r2
        iny
        lda     (r0),y
        sta     file + 1
        sta     r2 + 1

        ldy     #0                      ; the type, after the name's end
@end:
        lda     (r2),y
        beq     @type
        iny
        bne     @end
@type:
        iny
        lda     (r2),y
        sta     type
        clc
        rts
@none:
        sec
no_file:
        rts

; ------------------------------------------------------------------------
; A drive's window closed: frees its directory.
; ------------------------------------------------------------------------
filer_shutdown:
        jsr     self_to_index
        jsr     give_back
        jmp     view_shutdown

; ------------------------------------------------------------------------
; Builds the dialogs from dialog_views (each dialog, its views in tab
; asked, 0; a final 0), each with its first control current.
; ------------------------------------------------------------------------
put_dialogs:
        ldx     #0
@dialog:
        lda     dialog_views + 1,x
        beq     @done
        sta     self + 1
        lda     dialog_views,x
        sta     self
        stx     at
        jsr     window_init
@view:
        inc     at
        inc     at
        ldx     at
        lda     dialog_views + 1,x
        beq     @end
        sta     target + 1
        lda     dialog_views,x
        sta     target
        jsr     insert
        jmp     @view
@end:
        lda     #0
        jsr     select_next
        ldx     at
        inx
        inx
        jmp     @dialog
@done:
        rts

; ------------------------------------------------------------------------
; File, Rename: asks for a new name and renames (R0:new=old).
; ------------------------------------------------------------------------
rename_file:
        jsr     may_order
        bcs     no
        ldx     #0
        jsr     file_to_input
        lda     #<name_dialog
        ldx     #>name_dialog
        jsr     dialog_run
        cmp     #CM_OK
        bne     no
        lda     name_input + IL_LEN
        beq     no
        lda     #'R'
        jsr     order_start
        lda     #<name_input
        ldx     #>name_input
        ; fall through

; ------------------------------------------------------------------------
; Adds "new=old" to the command, new an input line's text and old the
; focused file, and sends it.
;
; @param A  the line, low byte (X high byte)
; ------------------------------------------------------------------------
new_is_old:
        jsr     add_input
        lda     #'='
        jsr     add_char
        jsr     add_file
        jmp     send_command

; ------------------------------------------------------------------------
; File, Delete: confirms, then scratches the file (S0:name).
; ------------------------------------------------------------------------
delete_file:
        jsr     may_order
        bcs     no
        lda     #<delete_ask
        sta     r1
        lda     #>delete_ask
        sta     r1 + 1
        lda     #MB_YES_NO | MB_CONFIRMATION
        jsr     message_box
        cmp     #CM_YES
        bne     no
        lda     #'S'
        jsr     order_start
        jsr     add_file
        jmp     send_command
no:
        rts

; ------------------------------------------------------------------------
; File, Copy: asks for the copy's name and drive, and puts the copy
; among those asked for (copy_across). On its own drive the copy needs a
; name of its own, and none may have a character that means more to a
; drive, or be the one a copy has until it is whole, which a box says; so
; does one, that no more copies can wait.
; ------------------------------------------------------------------------
copy_file:
        jsr     focused_file
        bcs     no
        lda     copies
        cmp     #JOBS
        bcc     @free
        lda     #<list_full
        ldx     #>list_full
        jmp     error_box
@free:
        ldy     #$FF                    ; a copy that was not finished: the
@part:                                  ; next one would be written over it
        iny
        lda     part_name,y
        cmp     (r2),y
        bne     @whole
        tax
        bne     @part
        lda     #<not_whole
        ldx     #>not_whole
        jmp     error_box
@whole:
        ldx     #copy_input - name_input
        jsr     file_to_input
        lda     index
        sta     to_drive + CL_VALUE
        sta     to_drive + CL_SEL
        lda     #<copy_dialog
        ldx     #>copy_dialog
        jsr     dialog_run
        cmp     #CM_OK
        bne     no
        lda     copy_input + IL_LEN
        beq     no
        tay
@typed:
        lda     copy_input + IL_DATA - 1,y
        ldx     #WILD - 1
@wild:
        cmp     wild,x
        beq     @another
        dex
        bpl     @wild
        dey
        bne     @typed
        lda     #<part_name             ; nor what a copy has meanwhile
        sta     r2
        lda     #>part_name
        sta     r2 + 1
        jsr     is_typed
        beq     @another
        lda     to_drive + CL_VALUE
        cmp     index
        bne     copy_across
        jsr     file_to_r2              ; its own drive: the same name?
        jsr     is_typed
        bne     @other
@another:
        lda     #<own_name
        ldx     #>own_name
        jmp     error_box
@other:
        lda     index
        ; fall through

; ------------------------------------------------------------------------
; A copy of the focused file, with the same type, to another drive or on
; its own, while the desktop goes on. It joins the copies asked for
; (jobs): the copy's name from the dialog's line, the file's name, type
; and blocks from its directory, and both drives. The first one goes at
; once (start_copy); the others wait their turn, as one drive does one
; thing at a time. The copy window shows them all, once a part of one is
; written (settle). They go through one
; small block of memory, taken with the first: only without that memory
; nothing is asked for, and a box says so.
;
; @param A  the window of the drive copied to
; ------------------------------------------------------------------------
copy_across:
        jsr     window_to_drive
        sta     to
        jsr     drive_known
        bcc     @there
        jmp     not_answered
@there:
        lda     copying
        bne     @room                   ; a copy goes: its block
        lda     #<COPY_BLOCK
        ldx     #>COPY_BLOCK
        ldy     owner
        jsr     mem_new_block
        bcc     @new
        lda     #<no_room
        ldx     #>no_room
        jmp     error_box
@new:
        sta     from + RQ_DATA
        sta     copy + RQ_DATA
        stx     from + RQ_DATA + 1      ; (copying)
        stx     copy + RQ_DATA + 1
@room:
        ldx     copies                  ; its place: after the others
        lda     job_at,x
        clc
        adc     #<jobs
        sta     r1
        lda     #>jobs
        adc     #0
        sta     r1 + 1
        ldy     copy_input + IL_LEN     ; the copy's name, ending in 0,
        lda     #0
@name:
        sta     (r1),y
        dey
        bmi     @named
        lda     copy_input + IL_DATA,y
        jmp     @name
@named:
        lda     r1                      ; then the file's,
        clc
        adc     #J_FROM
        sta     r1
        bcc     @from
        inc     r1 + 1
@from:
        jsr     file_to_r2
        ldy     #$FF
@char:
        iny
        lda     (r2),y
        sta     (r1),y
        bne     @char
        iny                             ; after it its type, and its
        iny                             ; blocks, which is the room its
        lda     (r2),y                  ; copy takes: one at least
        tax
        iny
        ora     (r2),y
        bne     @blocks
        inx
@blocks:
        lda     (r2),y
        ldy     #J_BLOCKS + 1 - J_FROM
        sta     (r1),y
        txa
        dey
        sta     (r1),y
        lda     type
        dey
        sta     (r1),y
        lda     to
        dey
        sta     (r1),y
        lda     drive
        dey
        sta     (r1),y
        .assert J_TYPE = J_BLOCKS - 1 && J_TO = J_TYPE - 1 && J_DRIVE = J_TO - 1, error, "copy_across fills a copy in from its blocks down"
        inc     copies
        ldx     copies
        dex
        bne     @waits                  ; a copy goes: this one waits
        jsr     start_copy
@waits:
        jmp     show_jobs

; ------------------------------------------------------------------------
; Tells whether a name is the one typed in the copy dialog.
;
; @param r2  the name, ending in 0
; @return Z  set when it is
; ------------------------------------------------------------------------
is_typed:
        ldy     #$FF
@same:
        iny
        cpy     copy_input + IL_LEN
        bcs     @end
        lda     (r2),y
        cmp     copy_input + IL_DATA,y
        beq     @same
        rts
@end:
        lda     (r2),y                  ; the line's end: the name's too?
        rts

; ------------------------------------------------------------------------
; Puts the focused file's name in an input line.
;
; @param X   the line, less name_input
; @param r2  the file's name (focused_file)
; ------------------------------------------------------------------------
file_to_input:
        stx     at
        ldy     #0
@char:
        lda     (r2),y
        beq     @end
        sta     name_input + IL_DATA,x
        inx
        iny
        cpy     #DIR_NAME_MAX
        bcc     @char
@end:
        tya
        ldx     at
        sta     name_input + IL_LEN,x
        sta     name_input + IL_POS,x
        lda     #0
        sta     name_input + IL_FIRST,x
        rts

; ------------------------------------------------------------------------
; Starts a DOS command: its letter, then "0:"; order_start the user's.
;
; @param A  the letter
; @param X  the request it is for, less asked: it is put together in that
;           one's own text
; ------------------------------------------------------------------------
order_start:
        ldx     #0
command_start:
        stx     command_at
        stx     command_end
        jsr     add_char
        lda     #'0'
        jsr     add_char
        lda     #':'
        ; fall through

; ------------------------------------------------------------------------
; Adds a character to the command. Keeps A and Y.
; ------------------------------------------------------------------------
add_char:
        ldx     command_end
        sta     asked_text,x
        inc     command_end
        rts

; ------------------------------------------------------------------------
; Adds the focused file's name to the command.
; ------------------------------------------------------------------------
add_file:
        lda     file
        ldx     file + 1
add_text:                               ; a name at A/X
        sta     r2
        stx     r2 + 1
        ldy     #0
        lda     #$FF                    ; no count: to the name's end
        bne     add_chars

; ------------------------------------------------------------------------
; Points r2 at the focused file's name.
; ------------------------------------------------------------------------
file_to_r2:
        lda     file
        sta     r2
        lda     file + 1
        sta     r2 + 1
        rts

; ------------------------------------------------------------------------
; Adds an input line's text to the command.
;
; @param A  the line, low byte (X high byte)
; ------------------------------------------------------------------------
add_input:
        sta     r2
        stx     r2 + 1
        ldy     #IL_LEN
        lda     (r2),y
        ldy     #IL_DATA
        ; fall through

; ------------------------------------------------------------------------
; Adds characters from r2 + Y to the command, up to a 0.
;
; @param A  the most to add
; ------------------------------------------------------------------------
add_chars:
        sta     count
@char:
        lda     count
        beq     @done
        dec     count
        lda     (r2),y
        beq     @done
        jsr     add_char
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Has the command sent to the file's drive; the window is told when it is
; done (told), and its directory then read again.
; ------------------------------------------------------------------------
send_command:
        inc     ordered
        lda     self
        sta     asked + RQ_REPLY
        lda     self + 1
        sta     asked + RQ_REPLY + 1
        jsr     busy
        lda     drive
        jmp     send

; ------------------------------------------------------------------------
; Rereads a drive's directory, if its window is open. Keeps self.
;
; @param A  the window
; ------------------------------------------------------------------------
refresh_window:
        tax
        PUSH_SELF
        txa
        jsr     open_to_self
        beq     @closed
        jsr     read_list
@closed:
        POP_SELF
        rts
