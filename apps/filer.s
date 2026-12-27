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

COMMAND_MAX     = 40
COPY_BLOCK      = 254           ; bytes copied at a time: a disk block's
MARK_LEN        = .strlen(DOC_MARK)
HEAD            = MARK_LEN + DOC_NAME_MAX + 1 ; a document's bytes that name its
                                ; application, its space too

        .segment "TAG"

        APPLICATION 1, init, quit, "FILER", "DIRECTORY", "LISTBOX", "SCROLLBAR"

; A drive's window: its list box and scroll bar, then which drive window
; it is (DRIVE_INDEX). Every drive's opens at the same place.
.macro DRIVE_WINDOW number
        WINDOW_OF filer_class, 1, 1, 26, 16, .ident(.sprintf("title%d", number)), WF_ALL, menu_list, 0
        LIST_BOX 1, 1, 23, 14, .ident(.sprintf("bar%d", number)), GF_GROW_SIZE, draw_size
.ident(.sprintf("bar%d", number)):
        SCROLL_BAR 24, 1, 1, 14, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
        .byte   number
.endmacro

        .segment "DATA"

window0:    DRIVE_WINDOW 0
window1:    DRIVE_WINDOW 1
window2:    DRIVE_WINDOW 2
window3:    DRIVE_WINDOW 3
window4:    DRIVE_WINDOW 4
DRIVE_SIZE  = window1 - window0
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
.if copy_input - name_input + IL_DATA + DIR_NAME_MAX > 255
        .error "file_to_input indexes the input lines from name_input"
.endif

; The files the kernel reads and writes for the filer (read_file,
; write_file): look, a document's first bytes; from, a file copied to
; another drive, read a part at a time (FL_MORE) into a block of memory,
; and copy, its copy, each part written from there. Each one's drive and
; the window to tell are filled in each time; so are the two's type and
; block, and how long the part written is. The filer tells the three
; apart by their addresses' low bytes (told).
look:       FILE_BLOCK 8, DIR_SEQ, doc_name, head, HEAD, 0
from:       FILE_BLOCK 8, 0, copy_name, 0, COPY_BLOCK, 0, 1
copy:       FILE_BLOCK 8, 0, copy_name, 0, 0, 0
copying     = from + RQ_DATA + 1 ; not 0 while a file is copied to another
                                ; drive: the block of memory it goes through
        .assert COPY_BLOCK < 256, error, "a part's length is one byte (told)"
.if copy - look > 255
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

windows:    .word window0, window1, window2, window3, window4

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
                .word copy_ok, copy_cancel, 0, 0
view_title:     .byte "View", 0
not_there:      .byte "That drive did not answer", KEY_RETURN
                .byte "when the system started.", 0
copying_title:  .byte " Copying...", 0
not_read:       .byte "The file could not be read.", 0
not_written:    .byte "The file could not be written.", 0
no_room:        .byte "There is not enough memory.", 0
one_copy:       .byte "A file is being copied.", 0
own_name:       .byte "The copy needs another name.", 0
mark:           .byte DOC_MARK
notepad_name:   .byte "NOTEPAD", 0
dir_name        = need_1        ; the tag's names
list_name       = need_2
bar_name        = need_3

        .segment "BSS"

owner:      .res 1
block_lo:   .res WINDOWS        ; each window's directory: a block, or 0
block_hi:   .res WINDOWS
table_lo:   .res WINDOWS        ; and the table of its names
table_hi:   .res WINDOWS
index:      .res 1              ; the window worked on
drive:      .res 1              ; the drive of the file worked on
file:       .res 2              ; its name, in its window's directory
type:       .res 1              ; its type's first letter
command:    .res COMMAND_MAX    ; a DOS command, or a name to open
command_len: .res 1
at:         .res 1              ; where in a list
count:      .res 1              ; characters left to add, or a list's files
looking:    .res 1              ; 1 while a document's first bytes are
                                ; read, 2 until it is opened; 0: none
head:       .res HEAD + 1       ; those bytes, and a 0
copy_name:  .res DIR_NAME_MAX + 1 ; the name of the file read, then of
                                ; its copy
old_title:  .res 2              ; the title of the window it is copied in
relist:     .res 1              ; not 0: the copy's drive is to be listed
                                ; again
saying:     .res 2              ; what a box is still to say (settle); high
                                ; byte 0: nothing

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the filer: finds its widgets, builds its windows and opens the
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
@window:                                ; index starts at 0 (BSS)
        jsr     put_together
        inc     index
        lda     index
        cmp     #WINDOWS
        bcc     @window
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
        lda     r1 + 1
        sta     list_class + 1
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
; Builds window index: its frame, list box and bar, the list current.
; Not on the desktop yet.
; ------------------------------------------------------------------------
put_together:
        jsr     window_to_self
        jsr     window_init
        lda     #LIST
        ldx     #0
        jsr     put_part
        lda     #BAR
        ldx     #bar_class - list_class
        jsr     put_part
        lda     #0
        jmp     select_next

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
        ldy     #V_OWNER + 1
        lda     (self),y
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
; @return C  set when the drive did not answer at start (said so)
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
        jsr     read_list
        lda     self
        ldx     self + 1
        ldy     owner
        jsr     open_window
@back:
        POP_SELF
        clc
        rts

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
; Shows the arrow pointer again; not while a document is looked at, which
; the busy pointer says until it is opened.
; ------------------------------------------------------------------------
arrow:
        lda     looking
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
; file's block with it). A document's first bytes are noted as read. A
; part read of a file that is copied is written to its copy, under
; the name the copy dialog still holds (no other copy is begun
; meanwhile), as the last part when the file ended with it; a part
; written is followed by the next one read. After the last part, or when
; one failed, the file still open is closed (io_cancel; the kernel closed
; the other), the memory is given back and the window has its title
; again; what is to be shown of it, settle shows.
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
        beq     @written
        cmp     #<look
        bne     @done
        inc     looking                 ; read: to be opened
@done:
        rts

@read:
        ldx     from + RQ_ERROR
        beq     @write                  ; the file's end: the last part
        cpx     #IO_TOO_LONG            ; more of it follows
        bne     @unread
@write:
        stx     copy + FL_MORE
        lda     #0
        ldx     copy_input + IL_LEN     ; the copy's name, ending in 0
@name:
        sta     copy_name,x
        dex
        bmi     @named
        lda     copy_input + IL_DATA,x
        jmp     @name
@named:
        lda     from + RQ_ACTUAL
        sta     copy + RQ_LENGTH
        lda     #<copy
        ldx     #>copy
        jmp     write_file

@written:
        ldx     copy + RQ_ERROR
        bne     @unwritten
        lda     copy + FL_MORE
        beq     @end                    ; the last part (X 0: nothing to say)
        lda     #<from
        ldx     #>from
        jmp     read_file
@unwritten:
        lda     #<not_written
        ldx     #>not_written
        bne     @end                    ; always: not in page 0
@unread:
        lda     #<not_read
        ldx     #>not_read
@end:
        sta     saying
        stx     saying + 1
        inc     relist
        lda     #<from                  ; the one still open, if any, is
        ldx     #>from                  ; closed
        jsr     io_cancel
        lda     #<copy
        ldx     #>copy
        jsr     io_cancel
        lda     from + RQ_DATA
        ldx     from + RQ_DATA + 1
        jsr     mem_dispose_block
        lda     #0
        sta     copying
        lda     old_title
        ldx     old_title + 1
        ; fall through

; ------------------------------------------------------------------------
; Gives the window a file is copied in a title, and draws it again.
;
; @param self  the window: the one the command was given in, which is the
;              one told
; @param A     the title, low byte (X high byte)
; ------------------------------------------------------------------------
copy_window_title:
        ldy     #W_TITLE
        sta     (self),y
        iny
        txa
        sta     (self),y
        lda     self
        ldx     self + 1
        jmp     draw_view_of

; ------------------------------------------------------------------------
; With every event a window of the filer's gets: goes on with the files
; the kernel reads and writes for it (told), and shows what is to be
; shown of them. That waits for a window of the filer's with the focus,
; as no dialog is open then: the copy's drive listed again, a box that
; says what failed, the document looked at opened in its application.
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
        lda     relist
        beq     @box
        lda     #0
        sta     relist
        lda     to_drive + CL_VALUE
        jsr     refresh_window          ; (keeps self)
@box:
        ldx     saying + 1
        beq     @look
        lda     #0
        sta     saying + 1
        lda     saying
        jmp     error_box               ; (C set)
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
; Tells whether a drive's window may close, or the filer end: not while a
; file is copied or a document looked at, as a window is told of each.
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
; The View menu: chooses an order, marks it in the menu and lists the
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
; order, 0; a final 0), each with its first control current.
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
        jsr     focused_file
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
        jsr     command_start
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
        jsr     focused_file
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
        jsr     command_start
        jsr     add_file
        jmp     send_command
no:
        rts

; ------------------------------------------------------------------------
; File, Copy: asks for the copy's name and drive, and has the file read
; and written (copy_across). On its own drive the copy needs a name of
; its own, which a box says. While a file is copied none is copied: the
; dialog holds that copy's name and drive.
; ------------------------------------------------------------------------
copy_file:
        jsr     focused_file
        bcs     no
        lda     copying
        beq     @free
        lda     #<one_copy
        ldx     #>one_copy
        jmp     error_box
@free:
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
        lda     to_drive + CL_VALUE
        cmp     index
        bne     copy_across
        jsr     file_to_r2              ; its own drive: the same name?
        ldy     #$FF
@same:
        iny
        cpy     copy_input + IL_LEN
        bcs     @end
        lda     (r2),y
        cmp     copy_input + IL_DATA,y
        beq     @same
        bne     @other                  ; always
@end:
        lda     (r2),y                  ; the line's end: the name's too?
        bne     @other
        lda     #<own_name
        ldx     #>own_name
        jmp     error_box
@other:
        lda     index
        ; fall through

; ------------------------------------------------------------------------
; Copies the file with the same type, to another drive or on its own,
; while the desktop goes on: the kernel reads its first part into a block
; of memory (read_file), and each time the window is told settle has the
; part written (write_file) or the next one read, both files open on
; their drives until the last part. Only without the memory for that block
; nothing is copied, and a box says so. Until the copy is done the
; window's title says so, no window of the filer's closes, and no other
; file is copied.
;
; @param A  the window of the drive copied to
; ------------------------------------------------------------------------
copy_across:
        jsr     window_to_drive
        sta     copy + RQ_DEVICE
        jsr     drive_known
        bcc     @there
        jmp     not_answered
@there:
        lda     #<COPY_BLOCK
        ldx     #>COPY_BLOCK
        ldy     owner
        jsr     mem_new_block
        bcc     @room
        lda     #<no_room
        ldx     #>no_room
        jmp     error_box
@room:
        sta     from + RQ_DATA
        sta     copy + RQ_DATA
        stx     from + RQ_DATA + 1      ; (copying)
        stx     copy + RQ_DATA + 1
        jsr     file_to_r2
        ldy     #$FF
@name:
        iny
        lda     (r2),y
        sta     copy_name,y
        bne     @name
        ldx     #3                      ; both from their first byte (A 0)
@start:
        sta     from + RQ_POSITION,x
        sta     copy + RQ_POSITION,x
        dex
        bpl     @start
        lda     drive
        sta     from + RQ_DEVICE
        lda     type
        sta     from + FL_TYPE
        sta     copy + FL_TYPE
        jsr     window_to_self          ; the window the command was given in
        lda     self
        sta     from + RQ_REPLY
        sta     copy + RQ_REPLY
        lda     self + 1
        sta     from + RQ_REPLY + 1
        sta     copy + RQ_REPLY + 1
        ldy     #W_TITLE
        lda     (self),y
        sta     old_title
        iny
        lda     (self),y
        sta     old_title + 1
        lda     #<from
        ldx     #>from
        jsr     read_file
        lda     #<copying_title
        ldx     #>copying_title
        jmp     copy_window_title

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
; Starts a DOS command: its letter, then "0:".
;
; @param A  the letter
; ------------------------------------------------------------------------
command_start:
        jsr     command_clear
        jsr     add_char
        lda     #'0'
        jsr     add_char
        lda     #':'
        ; fall through

; ------------------------------------------------------------------------
; Adds a character to the command. Keeps A and Y.
; ------------------------------------------------------------------------
add_char:
        ldx     command_len
        cpx     #COMMAND_MAX
        bcs     @full
        sta     command,x
        inc     command_len
@full:
        rts

; ------------------------------------------------------------------------
; Empties the command. Keeps A.
; ------------------------------------------------------------------------
command_clear:
        ldx     #0
        stx     command_len
        rts

; ------------------------------------------------------------------------
; Adds the focused file's name to the command.
; ------------------------------------------------------------------------
add_file:
        jsr     file_to_r2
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
; Sends the command to the file's drive, shows any error and rereads its
; window's directory.
; ------------------------------------------------------------------------
send_command:
        jsr     busy
        lda     #<command
        sta     r1
        lda     #>command
        sta     r1 + 1
        ldy     command_len
        lda     drive
        jsr     dos_command
        jsr     show_error
        lda     index
        ; fall through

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

; ------------------------------------------------------------------------
; Shows the status from dos_status or dos_command, if an error.
;
; @param r1  the status
; @param C   set when it is an error
; @return C  as it was
; ------------------------------------------------------------------------
show_error:
        bcc     @done
        lda     r1
        ldx     r1 + 1
        jmp     error_box
@done:
        rts
