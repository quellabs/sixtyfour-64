; The filer (docs/plan.md, "Applications", "Step 7g"): drives' directories
; in windows, as Windows Explorer. The shell starts it with a drive's
; icon (app_open, the drive the argument); one filer holds every drive's
; window, so a running one is told (CM_APP_OPEN) and opens or brings
; forward that drive's window. It ends when its last window closes.
;
; A window a drive, the drive's directory in a list box (LISTBOX, read
; with FILEDLG's FD_READ); a double click on an application (a USR file),
; SPACE, or File's Open starts it. File's Rename, Delete and Copy work on
; the focused file: through the drive's DOS commands (R, S, C), or,
; copying to another drive, reading it and writing it a block at a time;
; a DOS error is shown as the drive gives it. The Drives menu opens the
; other drives' windows, those that answered at start. Applications are
; read from drive 8 (app.s), so only drive 8's window starts them.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "controls.inc"
        .include "scrollbar.inc"
        .include "listbox.inc"
        .include "filedlg.inc"
        .include "request.inc"

WINDOWS         = 4             ; drives 8 to 11
FIRST_DRIVE     = 8
APP_DRIVE       = 8             ; where applications are started from

; Its own commands.
CM_OPEN         = CM_USER       ; start the focused application
CM_REFRESH      = CM_USER + 1   ; read the directory again
CM_DRIVE        = CM_USER + 2   ; to CM_DRIVE + 3: open drive 8 to 11's window
CM_RENAME       = CM_USER + 6
CM_DELETE       = CM_USER + 7
CM_COPY         = CM_USER + 8

UNIT_FROM       = 2             ; the channels files are read and written through
UNIT_TO         = 3
UNIT_COMMANDS   = 15            ; a drive's command channel
COMMAND_MAX     = 40
STATUS_MAX      = 40
COPY_BLOCK      = 254           ; bytes copied at a time

        .segment "TAG"

        APPLICATION 1, init, quit, "FILER", "FILEDLG", "LISTBOX", "SCROLLBAR"

; A drive's window: its list box and scroll bar.
.macro DRIVE_WINDOW number
        WINDOW_OF filer_class, 1 + 3 * number, 1 + number, 20, 16, .ident(.sprintf("title%d", number)), number + 1, WF_ALL, menu_list, 0
        LIST_BOX 1, 1, 17, 14, .ident(.sprintf("bar%d", number)), GF_GROW_SIZE
.ident(.sprintf("bar%d", number)):
        SCROLL_BAR 18, 1, 1, 14, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
.endmacro

        .segment "DATA"

window0:    DRIVE_WINDOW 0
window1:    DRIVE_WINDOW 1
window2:    DRIVE_WINDOW 2
window3:    DRIVE_WINDOW 3
DRIVE_SIZE  = window1 - window0
LIST        = DRIVE_SIZE - LISTBOX_SIZE - SCROLLBAR_SIZE        ; its list box
BAR         = DRIVE_SIZE - SCROLLBAR_SIZE                       ; its bar

; The dialogs: a new name; a name and the drive to copy to.
name_dialog: DIALOG 6, 7, 28, 8, 0
name_label: LABEL  2, 2, 5, name_text, name_input
name_input: INPUT_LINE 8, 2, 18, FD_NAME_MAX
name_ok:    BUTTON 3, 5, 10, ok_text, CM_OK, BF_DEFAULT
name_cancel: BUTTON 15, 5, 10, cancel_text, CM_CANCEL, 0
copy_dialog: DIALOG 6, 5, 28, 13, copy_title
copy_label: LABEL  2, 2, 5, name_text, copy_input
copy_input: INPUT_LINE 8, 2, 18, FD_NAME_MAX
to_label:   LABEL  2, 4, 9, to_text, to_drive
to_drive:   RADIO_BUTTONS 2, 5, 14, 4, drive_items
copy_ok:    BUTTON 3, 10, 10, ok_text, CM_OK, BF_DEFAULT
copy_cancel: BUTTON 15, 10, 10, cancel_text, CM_CANCEL, 0

; The requests; their drive and unit are filled in each time.
open_rq:    REQUEST 8, 0, IO_OPEN, command, 0, 0
read_rq:    REQUEST 8, UNIT_FROM, IO_READ, 0, COPY_BLOCK, 0
write_rq:   REQUEST 8, 0, IO_WRITE, 0, 0, 0
close_rq:   REQUEST 8, 0, IO_CLOSE, 0, 0, 0
status_rq:  REQUEST 8, UNIT_COMMANDS, IO_READ, status, STATUS_MAX, 0

title0:     .byte " Drive 8 ", 0
title1:     .byte " Drive 9 ", 0
title2:     .byte " Drive 10 ", 0
title3:     .byte " Drive 11 ", 0

fd_read:    jmp     $0000           ; FILEDLG's FD_READ, found at init
new_list:   jmp     $0000           ; LISTBOX's LB_NEW_LIST

        .segment "RODATA"

filer_class:
        .word   view_draw, filer_handle_event, window_set_state
        .word   group_change_bounds, group_valid, filer_shutdown

windows:    .word window0, window1, window2, window3

menu_list:  .byte 2
            .word file_menu, drives_menu
file_menu:  .word file_title
            .byte 8
            ITEM  CM_OPEN, 'o', open_text
            ITEM  CM_REFRESH, 'l', refresh_text
            SEPARATOR
            ITEM  CM_RENAME, 'r', rename_text
            ITEM  CM_DELETE, 'd', delete_text
            ITEM  CM_COPY, 'c', copy_text
            SEPARATOR
            ITEM  CM_CLOSE, 'w', close_text
drives_menu: .word drives_title
            .byte 4
            ITEM  CM_DRIVE, 0, drive8_text
            ITEM  CM_DRIVE + 1, 0, drive9_text
            ITEM  CM_DRIVE + 2, 0, drive10_text
            ITEM  CM_DRIVE + 3, 0, drive11_text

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
drive_items:    .word drive8_text, drive9_text, drive10_text, drive11_text
delete_ask:     .byte "Delete this file?", 0
dialog_views:   .word name_dialog, name_label, name_input, name_ok, name_cancel, 0
                .word copy_dialog, copy_label, copy_input, to_label, to_drive
                .word copy_ok, copy_cancel, 0, 0
drives_title:   .byte "Drives", 0
drive8_text:    .byte "Drive 8", 0
drive9_text:    .byte "Drive 9", 0
drive10_text:   .byte "Drive 10", 0
drive11_text:   .byte "Drive 11", 0
not_there:      .byte "That drive did not answer", KEY_RETURN
                .byte "when the system started.", 0
fd_name:        .byte "FILEDLG", 0
list_name:      .byte "LISTBOX", 0
bar_name:       .byte "SCROLLBAR", 0

        .segment "BSS"

owner:      .res 1
first:      .res 1              ; the window init opens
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
status:     .res STATUS_MAX + 1 ; the drive's answer
buffer:     .res 2              ; the copy's block
at:         .res 1              ; where in a table or a name
result:     .res 1              ; copy_block's
count:      .res 1              ; read_list's

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the filer: the widgets' classes and entries in its views and
; JMPs, its windows put together, and the drive asked for opened; when
; that drive did not answer at start, it says so and ends.
;
; @param A  its owner
; @param X  the drive (app_open's argument), or 0 for drive 8
; ------------------------------------------------------------------------
init:
        sta     owner
        txa
        bne     @drive
        lda     #FIRST_DRIVE
@drive:
        sec
        sbc     #FIRST_DRIVE
        sta     first
        jsr     find_widgets
        ldx     #0
@window:
        stx     index
        lda     #0
        sta     block_hi,x
        jsr     put_together
        ldx     index
        inx
        cpx     #WINDOWS
        bcc     @window
        jsr     put_dialogs

        lda     first
        jsr     open_drive
        bcc     @done
        ldy     owner                   ; no window: nothing to show
        jmp     app_quit
@done:
        rts

; ------------------------------------------------------------------------
; Ends the filer: the system takes its windows off and gives its memory
; back, the directories' blocks with it.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Finds the widgets the system read for its tag: FILEDLG's FD_READ,
; LISTBOX's class and LB_NEW_LIST, SCROLLBAR's class (r2 its classes).
; ------------------------------------------------------------------------
find_widgets:
        lda     #<fd_name
        ldx     #>fd_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_ENTRY fd_read, FD_READ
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
bar_class:  .res 2              ; SCROLLBAR's
        .segment "CODE"

; ------------------------------------------------------------------------
; Puts window index together: its frame, its list box and bar with their
; classes, the list current. Not on the desktop yet.
; ------------------------------------------------------------------------
put_together:
        jsr     window_to_self
        jsr     window_init
        jsr     list_to_target
        ldy     #V_CLASS
        lda     list_class
        sta     (target),y
        iny
        lda     list_class + 1
        sta     (target),y
        jsr     insert
        jsr     bar_to_target
        ldy     #V_CLASS
        lda     bar_class
        sta     (target),y
        iny
        lda     bar_class + 1
        sta     (target),y
        jsr     insert
        lda     #0
        jmp     select_next

; ------------------------------------------------------------------------
; Points self at window index.
; ------------------------------------------------------------------------
window_to_self:
        lda     index
        asl     a
        tax
        lda     windows,x
        sta     self
        lda     windows + 1,x
        sta     self + 1
        rts

; ------------------------------------------------------------------------
; Points target at self's list box (self a drive's window).
; ------------------------------------------------------------------------
list_to_target:
        lda     #LIST
        bne     part_to_target

; ------------------------------------------------------------------------
; Points target at self's scroll bar.
; ------------------------------------------------------------------------
bar_to_target:
        lda     #BAR
        ; fall through

; ------------------------------------------------------------------------
; Points target at the view A bytes into self.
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
; Finds which drive's window self is.
;
; @return  index set; C set when it is none of them
; ------------------------------------------------------------------------
self_to_index:
        ldx     #0
@window:
        txa
        asl     a
        tay
        lda     windows,y
        cmp     self
        bne     @next
        lda     windows + 1,y
        cmp     self + 1
        beq     @found
@next:
        inx
        cpx     #WINDOWS
        bcc     @window
        rts
@found:
        stx     index
        clc
        rts

; ------------------------------------------------------------------------
; Drives' commands: a drive's window opened (or brought forward).
;
; @return C  clear when the command was one of them (taken)
; ------------------------------------------------------------------------
drive_command:
        lda     event + EVENT_COMMAND
        sec
        sbc     #CM_DRIVE
        cmp     #WINDOWS
        bcs     @done
        pha
        jsr     clear_event
        pla
        jsr     open_drive
        clc
        rts
@done:
        sec
        rts

; ------------------------------------------------------------------------
; The shell asked for a drive (CM_APP_OPEN, broadcast): its window opened
; or brought forward, if the broadcast is for this filer.
; ------------------------------------------------------------------------
app_opened:
        lda     event + EVENT_INFO
        cmp     owner
        bne     @done
        lda     event + EVENT_INFO + 1
        pha
        jsr     clear_event
        pla
        sec
        sbc     #FIRST_DRIVE
        jmp     open_drive
@done:
        rts

; ------------------------------------------------------------------------
; Opens a drive's window, with its directory read; or brings it forward
; when it is open. Keeps self.
;
; @param A  the window: the drive less 8
; @return C  set when the drive did not answer at start (said so)
; ------------------------------------------------------------------------
open_drive:
        sta     index
        clc
        adc     #FIRST_DRIVE
        jsr     drive_known
        bcs     @not_there
        PUSH_SELF
        jsr     window_to_self
        ldy     #V_OWNER + 1
        lda     (self),y
        beq     @open
        jsr     select
        POP_SELF
        clc
        rts

@open:
        jsr     read_list
        lda     self
        ldx     self + 1
        ldy     owner
        jsr     open_window
        POP_SELF
        clc
        rts

@not_there:
        lda     #<not_there
        sta     r1
        lda     #>not_there
        sta     r1 + 1
        lda     #MB_OK | MB_ERROR
        jsr     message_box
        sec
        rts

; ------------------------------------------------------------------------
; Reads the directory of window index's drive (self the window) and gives
; it to its list box, the old one given back first. Keeps self.
; ------------------------------------------------------------------------
read_list:
        jsr     give_back
        lda     index
        clc
        adc     #FIRST_DRIVE
        ldx     owner
        ldy     #FD_ALL
        jsr     fd_read
        sty     count
        bcs     @empty
        ldy     index
        sta     block_lo,y
        txa
        sta     block_hi,y
        lda     r1
        sta     table_lo,y
        lda     r1 + 1
        sta     table_hi,y
        jmp     @list
@empty:
        lda     #0
        sta     count
        sta     r1
        sta     r1 + 1

        ; The list box shows them from the first, drawn.
@list:
        PUSH_SELF
        jsr     list_to_target
        lda     target
        sta     self
        lda     target + 1
        sta     self + 1
        lda     count
        ldx     #0
        jsr     new_list
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Gives window index's directory back, if it has one.
; ------------------------------------------------------------------------
give_back:
        ldx     index
        lda     block_hi,x
        beq     @done
        pha
        lda     #0
        sta     block_hi,x
        lda     block_lo,x
        tay
        pla
        tax
        tya
        jmp     mem_dispose_block
@done:
        rts

; ------------------------------------------------------------------------
; A drive's window's events: the window's own first; then Drives opens
; a drive's window, the shell's CM_APP_OPEN one, a file picked in the list
; (a double click, SPACE) or File's Open starts it, and Read again reads
; the directory again.
; ------------------------------------------------------------------------
filer_handle_event:
        jsr     window_handle_event
        jsr     self_to_index
        bcs     @done
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        beq     @broadcast
        cmp     #EV_COMMAND
        bne     @done
        jsr     drive_command
        bcc     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_OPEN
        beq     @start
        cmp     #CM_RENAME
        beq     @rename
        cmp     #CM_DELETE
        beq     @delete
        cmp     #CM_COPY
        beq     @copy
        cmp     #CM_REFRESH
        bne     @done
        jsr     clear_event
        jmp     read_list
@rename:
        jsr     clear_event
        jmp     rename_file
@delete:
        jsr     clear_event
        jmp     delete_file
@copy:
        jsr     clear_event
        jmp     copy_file
@broadcast:
        lda     event + EVENT_COMMAND
        cmp     #CM_APP_OPEN
        bne     @selected
        jmp     app_opened
@selected:
        cmp     #CM_LIST_ITEM_SELECTED
        bne     @done
@start:
        jsr     clear_event
        jmp     start_focused
@done:
        rts

; ------------------------------------------------------------------------
; Starts the file focused in window index's list, if it is a USR file on
; the drive applications are read from (app_start says so if it is not
; an application). Keeps self.
; ------------------------------------------------------------------------
start_focused:
        lda     index
        cmp     #APP_DRIVE - FIRST_DRIVE
        bne     @done
        jsr     focused_file
        bcs     @done
        lda     type
        cmp     #FD_USR
        bne     @done
        PUSH_SELF
        lda     file
        ldx     file + 1
        jsr     app_start
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Finds the file focused in window index's list: its name (file), its
; type's first letter (type, after the name's end) and its drive.
;
; @return C  set when the list is empty
; ------------------------------------------------------------------------
focused_file:
        ldx     index
        lda     block_hi,x
        beq     @none
        txa
        clc
        adc     #FIRST_DRIVE
        sta     drive
        jsr     list_to_target
        ldy     #LB_COUNT
        lda     (target),y
        beq     @none

        ; Its name, from the table.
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

        ; Its type, after the name's end.
        ldy     #0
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
; A drive's window was closed: its directory is given back.
; ------------------------------------------------------------------------
filer_shutdown:
        jsr     self_to_index
        bcs     @done
        jsr     give_back
@done:
        jmp     view_shutdown

; ------------------------------------------------------------------------
; Puts the dialogs together (dialog_views: each dialog, its views in tab
; order, 0; a 0 after the last), each with its first control current.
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
; File, Rename: asks for the focused file's new name, and has the drive
; rename it (R0:new=old).
; ------------------------------------------------------------------------
rename_file:
        jsr     focused_file
        bcs     done
        lda     #<rename_title
        sta     name_dialog + W_TITLE
        lda     #>rename_title
        sta     name_dialog + W_TITLE + 1
        lda     #<name_input
        ldx     #>name_input
        jsr     file_to_input
        lda     #<name_dialog
        ldx     #>name_dialog
        jsr     ask
        bcs     done
        lda     name_input + IL_LEN
        beq     done

        lda     #'R'
        jsr     command_start
        lda     #<name_input
        ldx     #>name_input
        jsr     add_input
        lda     #'='
        jsr     add_char
        jsr     add_file
        lda     drive
        jmp     send_command

; ------------------------------------------------------------------------
; File, Delete: asks first, then has the drive scratch the focused file
; (S0:name).
; ------------------------------------------------------------------------
delete_file:
        jsr     focused_file
        bcs     done
        lda     #<delete_ask
        sta     r1
        lda     #>delete_ask
        sta     r1 + 1
        lda     #MB_YES_NO | MB_CONFIRMATION
        jsr     message_box
        cmp     #CM_YES
        bne     done
        lda     #'S'
        jsr     command_start
        jsr     add_file
        lda     drive
        jmp     send_command
done:
        rts

; ------------------------------------------------------------------------
; File, Copy: asks for the copy's name and drive; on the same drive the
; drive copies it (C0:new=old), to another it is read and written.
; ------------------------------------------------------------------------
copy_file:
        jsr     focused_file
        bcs     done
        lda     #<copy_input
        ldx     #>copy_input
        jsr     file_to_input
        lda     index
        sta     to_drive + CL_VALUE
        sta     to_drive + CL_SEL
        lda     #<copy_dialog
        ldx     #>copy_dialog
        jsr     ask
        bcs     done
        lda     copy_input + IL_LEN
        beq     done
        lda     to_drive + CL_VALUE
        clc
        adc     #FIRST_DRIVE
        sta     to
        cmp     drive
        bne     copy_across

        lda     #'C'
        jsr     command_start
        lda     #<copy_input
        ldx     #>copy_input
        jsr     add_input
        lda     #'='
        jsr     add_char
        jsr     add_file
        lda     drive
        jmp     send_command

; ------------------------------------------------------------------------
; Copies the file to another drive: opened there for writing with the
; same type, then a block read, a block written, to its end.
; ------------------------------------------------------------------------
copy_across:
        lda     to
        jsr     drive_known
        bcc     @there
        lda     #<not_there
        ldx     #>not_there
        jmp     say
@there:
        lda     #<COPY_BLOCK
        ldx     #>COPY_BLOCK
        ldy     owner
        jsr     mem_new_block
        bcs     done
        sta     buffer
        stx     buffer + 1

        ; The file, and its copy.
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

        ; A block at a time, to the end or the first failure.
@block:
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
        lda     to
        jsr     refresh_drive
@free:
        lda     buffer
        ldx     buffer + 1
        jmp     mem_dispose_block

; ------------------------------------------------------------------------
; Reads a block of the file and writes it to the copy.
;
; @return C  set at the end, or when either failed
; ------------------------------------------------------------------------
copy_block:
        lda     drive
        sta     read_rq + RQ_DEVICE
        lda     buffer
        sta     read_rq + RQ_DATA
        sta     write_rq + RQ_DATA
        lda     buffer + 1
        sta     read_rq + RQ_DATA + 1
        sta     write_rq + RQ_DATA + 1
        lda     #COPY_BLOCK
        sta     read_rq + RQ_LENGTH
        lda     #0
        sta     read_rq + RQ_LENGTH + 1
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        sta     result
        cmp     #IO_END + 1
        bcs     @stop

        ; What was read, written.
        lda     read_rq + RQ_ACTUAL
        ora     read_rq + RQ_ACTUAL + 1
        beq     @last
        lda     to
        sta     write_rq + RQ_DEVICE
        lda     #UNIT_TO
        sta     write_rq + RQ_UNIT
        lda     read_rq + RQ_ACTUAL
        sta     write_rq + RQ_LENGTH
        lda     read_rq + RQ_ACTUAL + 1
        sta     write_rq + RQ_LENGTH + 1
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
; Runs a dialog asking for a name.
;
; @param A  the dialog, low byte (X high byte)
; @return C  set when it was cancelled
; ------------------------------------------------------------------------
ask:
        jsr     dialog_run
        cmp     #CM_OK
        bne     @no
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Puts the focused file's name in an input line.
;
; @param A  the line, low byte (X high byte)
; ------------------------------------------------------------------------
file_to_input:
        sta     r0
        stx     r0 + 1
        lda     file
        sta     r2
        lda     file + 1
        sta     r2 + 1
        ldy     #0
@char:
        lda     (r2),y
        beq     @end
        pha
        tya
        clc
        adc     #IL_DATA
        tay
        pla
        sta     (r0),y
        tya
        sec
        sbc     #IL_DATA - 1
        tay
        cpy     #FD_NAME_MAX
        bcc     @char
@end:
        tya
        ldy     #IL_LEN
        sta     (r0),y
        ldy     #IL_POS
        sta     (r0),y
        lda     #0
        ldy     #IL_FIRST
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Starts a DOS command: its letter, then "0:".
;
; @param A  the letter
; ------------------------------------------------------------------------
command_start:
        pha
        jsr     command_clear
        pla
        jsr     add_char
        lda     #'0'
        jsr     add_char
        lda     #':'
        ; fall through

; ------------------------------------------------------------------------
; Adds a character to the command.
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
; Empties the command.
; ------------------------------------------------------------------------
command_clear:
        lda     #0
        sta     command_len
        rts

; ------------------------------------------------------------------------
; Adds the focused file's name to the command.
; ------------------------------------------------------------------------
add_file:
        ldy     #0
@char:
        lda     file
        sta     r2
        lda     file + 1
        sta     r2 + 1
        lda     (r2),y
        beq     @done
        sty     at
        jsr     add_char
        ldy     at
        iny
        bne     @char
@done:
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
        sta     count
        ldy     #IL_DATA
@char:
        lda     count
        beq     @done
        dec     count
        lda     (r2),y
        sty     at
        jsr     add_char
        ldy     at
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Adds ",t,m" to a name to open: the file's type and a mode.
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
; Sends the command to a drive, says what went wrong if anything did, and
; reads its window's directory again.
;
; @param A  the drive
; ------------------------------------------------------------------------
send_command:
        pha
        sta     write_rq + RQ_DEVICE
        lda     #UNIT_COMMANDS
        sta     write_rq + RQ_UNIT
        lda     #<command
        sta     write_rq + RQ_DATA
        lda     #>command
        sta     write_rq + RQ_DATA + 1
        lda     command_len
        sta     write_rq + RQ_LENGTH
        lda     #0
        sta     write_rq + RQ_LENGTH + 1
        lda     #<write_rq
        ldx     #>write_rq
        jsr     do_io
        pla
        pha
        jsr     check_status
        pla
        ; fall through

; ------------------------------------------------------------------------
; Reads a drive's directory again, if its window is open. Keeps self.
;
; @param A  the drive
; ------------------------------------------------------------------------
refresh_drive:
        sec
        sbc     #FIRST_DRIVE
        cmp     #WINDOWS
        bcs     @done
        sta     index
        PUSH_SELF
        jsr     window_to_self
        ldy     #V_OWNER + 1
        lda     (self),y
        beq     @closed
        jsr     read_list
@closed:
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Reads a drive's status; when it is an error (20 and up), shows it as
; the drive gives it.
;
; @param A  the drive
; @return C  set when it was an error
; ------------------------------------------------------------------------
check_status:
        sta     status_rq + RQ_DEVICE
        lda     #<status_rq
        ldx     #>status_rq
        jsr     do_io
        cmp     #IO_END + 1
        bcs     @no_answer

        ; Ended in 0 instead of RETURN.
        ldx     status_rq + RQ_ACTUAL
@end:
        lda     #0
        sta     status,x
        dex
        bmi     @check
        lda     status,x
        cmp     #KEY_RETURN
        beq     @end
@check:
        lda     status
        cmp     #'2'
        bcs     @error
        rts
@error:
        lda     #<status
        ldx     #>status
        jmp     say
@no_answer:
        lda     #<not_there
        ldx     #>not_there
        ; fall through

; ------------------------------------------------------------------------
; Shows an error in a message box.
;
; @param A  the text, low byte (X high byte)
; @return C  set
; ------------------------------------------------------------------------
say:
        sta     r1
        stx     r1 + 1
        lda     #MB_OK | MB_ERROR
        jsr     message_box
        sec
        rts
