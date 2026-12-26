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
; line names, or else in NOTEPAD (document.inc). Rename, Delete and Copy
; use the drive's DOS commands (R, S, C); a copy to another drive is read and written a block at a time. DOS
; errors are shown as the drive gives them. Another drive's window is
; opened from its icon on the desktop.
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

UNIT_FROM       = 2             ; channels for reading and writing files
UNIT_TO         = 3
COMMAND_MAX     = 40
MARK_LEN        = 3             ; DOC_MARK's
HEAD            = MARK_LEN + DOC_NAME_MAX + 1 ; a document's bytes that name its
                                ; application, its space too
        .assert HEAD < COMMAND_MAX, error, "the command holds them and a 0"
COPY_BLOCK      = 254           ; bytes copied at a time

        .segment "TAG"

        APPLICATION 1, init, quit, "FILER", "DIRECTORY", "LISTBOX", "SCROLLBAR"

; A drive's window: its list box and scroll bar. Its number is the
; window's (W_NUMBER) less 1. Every drive's opens at the same place.
.macro DRIVE_WINDOW number
        WINDOW_OF filer_class, 1, 1, 26, 16, .ident(.sprintf("title%d", number)), number + 1, WF_ALL, menu_list, 0
        LIST_BOX 1, 1, 23, 14, .ident(.sprintf("bar%d", number)), GF_GROW_SIZE, draw_size
.ident(.sprintf("bar%d", number)):
        SCROLL_BAR 24, 1, 1, 14, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
.endmacro

        .segment "DATA"

window0:    DRIVE_WINDOW 0
window1:    DRIVE_WINDOW 1
window2:    DRIVE_WINDOW 2
window3:    DRIVE_WINDOW 3
window4:    DRIVE_WINDOW 4
DRIVE_SIZE  = window1 - window0
LIST        = DRIVE_SIZE - LISTBOX_SIZE - SCROLLBAR_SIZE        ; its list box
BAR         = DRIVE_SIZE - SCROLLBAR_SIZE                       ; its bar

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

; Drives are filled in each time; open_rq's unit and length too.
open_rq:    REQUEST 8, 0, IO_OPEN, command, 0, 0
read_rq:    REQUEST 8, UNIT_FROM, IO_READ, 0, COPY_BLOCK, 0
write_rq:   REQUEST 8, UNIT_TO, IO_WRITE, 0, 0, 0
close_rq:   REQUEST 8, 0, IO_CLOSE, 0, 0, 0
look_rq:    REQUEST 8, UNIT_FROM, IO_READ, command, HEAD, 0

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
        .word   group_change_bounds, group_valid, filer_shutdown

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
mark:           .byte DOC_MARK
        .assert * - mark = MARK_LEN, error, "MARK_LEN is DOC_MARK's length"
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
to:         .res 1              ; the drive it is copied to
file:       .res 2              ; its name, in its window's directory
type:       .res 1              ; its type's first letter
command:    .res COMMAND_MAX    ; a DOS command, or a name to open
command_len: .res 1
at:         .res 1              ; where in a list
result:     .res 1              ; copy_block's
count:      .res 1              ; characters left to add, or a list's files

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
; Sets index to the drive window self is (its number less 1).
; ------------------------------------------------------------------------
self_to_index:
        ldy     #W_NUMBER
        lda     (self),y
        tax
        dex
        stx     index
        rts

; ------------------------------------------------------------------------
; A drive window's events, after the window's own: the File and View
; menus, CM_APP_OPEN, and a file picked in the list, which starts it.
; A command's routine returns to arrow.
; ------------------------------------------------------------------------
filer_handle_event:
        jsr     window_handle_event
        jsr     self_to_index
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
; Shows the arrow pointer again.
; ------------------------------------------------------------------------
arrow:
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
; else in NOTEPAD; the drive's error is shown when it cannot be read.
; Keeps self.
;
; @param file   its name
; @param drive  its drive
; ------------------------------------------------------------------------
open_document:
        jsr     busy
        jsr     command_clear
        jsr     add_file
        lda     #'R'
        jsr     add_type
        lda     drive
        sta     look_rq + RQ_DEVICE
        ldx     #UNIT_FROM
        jsr     open_unit
        bcs     arrow
        lda     #<look_rq
        ldx     #>look_rq
        jsr     do_io
        pha
        lda     drive
        ldx     #UNIT_FROM
        jsr     close_unit
        pla
        cmp     #IO_END + 1
        lda     drive
        bcs     @failed

        ldy     #$FF
        lda     file
        sta     r2
        lda     file + 1
        sta     r2 + 1
@name:
        iny
        lda     (r2),y
        sta     doc_name,y
        bne     @name
        jsr     document_app
        ldy     drive
        jsr     app_open                ; keeps self
        jmp     arrow
@failed:
        jsr     check_status
        jmp     arrow

; ------------------------------------------------------------------------
; Tells which application a document is for.
;
; @param command  its first bytes, look_rq's RQ_ACTUAL of them; changed
; @return A  the application's name, ending in 0, low byte (X high byte)
; ------------------------------------------------------------------------
document_app:
        ldx     look_rq + RQ_ACTUAL     ; at most HEAD
        lda     #0
        sta     command,x
        ldx     #MARK_LEN - 1
@mark:
        lda     command,x
        cmp     mark,x
        bne     @text
        dex
        bpl     @mark
        ldx     #MARK_LEN - 1
@char:
        inx
        lda     command,x
        cmp     #' '
        beq     @end
        bcs     @char                   ; to a RETURN or the 0 at the latest
@text:
        lda     #<notepad_name
        ldx     #>notepad_name
        rts
@end:
        lda     #0
        sta     command,x
        cpx     #MARK_LEN
        beq     @text                   ; no name
        lda     #<(command + MARK_LEN)
        ldx     #>(command + MARK_LEN)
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
; File, Copy: asks for the copy's name and drive. On the same drive the
; DOS copies it (C0:new=old); to another it is read and written.
; ------------------------------------------------------------------------
copy_file:
        jsr     focused_file
        bcs     no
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
        lda     #'C'
        jsr     command_start
        lda     #<copy_input
        ldx     #>copy_input
        jmp     new_is_old

; ------------------------------------------------------------------------
; Copies the file to another drive with the same type, a block at a time.
;
; @param A  the window of the drive copied to
; ------------------------------------------------------------------------
copy_across:
        jsr     window_to_drive
        sta     to
        sta     write_rq + RQ_DEVICE
        jsr     drive_known
        bcc     @there
        jmp     not_answered
@there:
        jsr     busy
        lda     #<COPY_BLOCK
        ldx     #>COPY_BLOCK
        ldy     owner
        jsr     mem_new_block
        bcs     no
        sta     read_rq + RQ_DATA
        sta     write_rq + RQ_DATA
        stx     read_rq + RQ_DATA + 1
        stx     write_rq + RQ_DATA + 1
        lda     drive
        sta     read_rq + RQ_DEVICE

        jsr     command_clear
        jsr     add_file
        lda     #'R'
        jsr     add_type
        lda     drive
        ldx     #UNIT_FROM
        jsr     open_unit
        bcs     @free
        jsr     command_clear
        lda     #<copy_input
        ldx     #>copy_input
        jsr     add_input
        lda     #'W'
        jsr     add_type
        lda     to
        ldx     #UNIT_TO
        jsr     open_unit
        bcs     @close_from

@block:                                 ; to the end or the first failure
        jsr     copy_block
        bcc     @block
        lda     to
        ldx     #UNIT_TO
        jsr     close_unit
@close_from:
        lda     drive
        ldx     #UNIT_FROM
        jsr     close_unit
        lda     to
        jsr     check_status
        lda     to_drive + CL_VALUE
        jsr     refresh_window
@free:
        lda     read_rq + RQ_DATA
        ldx     read_rq + RQ_DATA + 1
        jmp     mem_dispose_block

; ------------------------------------------------------------------------
; Reads a block of the file and writes it to the copy. The requests'
; drives, units and block are set; do_io keeps RQ_LENGTH.
;
; @return C  set at the end or on failure
; ------------------------------------------------------------------------
copy_block:
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        sta     result
        cmp     #IO_END + 1
        bcs     @stop

        lda     read_rq + RQ_ACTUAL     ; at most COPY_BLOCK
        beq     @last
        sta     write_rq + RQ_LENGTH
        lda     #<write_rq
        ldx     #>write_rq
        jsr     do_io
        cmp     #IO_OK
        bne     @stop
@last:
        lda     result
        cmp     #IO_END                 ; C set at the end
        rts
@stop:
        sec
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
        lda     file
        sta     r2
        lda     file + 1
        sta     r2 + 1
        ldy     #0
        lda     #$FF                    ; no count: to the name's end
        bne     add_chars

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
; Adds ",t,m" to the name: the file's type and a mode.
;
; @param A  the mode: 'R' or 'W'
; ------------------------------------------------------------------------
add_type:
        pha
        lda     #','
        jsr     add_char
        lda     type
        jsr     add_char
        lda     #','
        jsr     add_char
        pla
        jmp     add_char

; ------------------------------------------------------------------------
; Opens a unit of a drive with the name in the command.
;
; @param A  the drive
; @param X  the unit
; @return C  set when it failed (the drive's error shown)
; ------------------------------------------------------------------------
open_unit:
        sta     open_rq + RQ_DEVICE
        stx     open_rq + RQ_UNIT
        lda     command_len
        sta     open_rq + RQ_LENGTH
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        lda     open_rq + RQ_DEVICE
        jmp     check_status

; ------------------------------------------------------------------------
; Closes a unit of a drive.
;
; @param A  the drive
; @param X  the unit
; ------------------------------------------------------------------------
close_unit:
        sta     close_rq + RQ_DEVICE
        stx     close_rq + RQ_UNIT
        lda     #<close_rq
        ldx     #>close_rq
        jmp     do_io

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
; Reads a drive's status and shows it if an error (20 and up).
;
; @param A  the drive
; @return C  set when it was an error
; ------------------------------------------------------------------------
check_status:
        jsr     dos_status
        ; fall through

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
