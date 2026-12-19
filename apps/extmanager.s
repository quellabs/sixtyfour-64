; The extension manager (docs/plan.md, "Step 7g"): which extensions the
; system loads at start. Started from the shell's Special menu. It finds
; the extensions on the system drive (the USR files whose tag is an extension's:
; read from each file's first header option, O65_TAG, as the system
; does), shows them in a list, a check box on each line, checked when the
; list EXTENSIONS names them, and Save writes the list again. The changes
; take effect at the next start, when the system reads the list.
;
; A click on a line's box, SPACE or a double click checks or clears it.
; The directory is read with the DIRECTORY library: no file dialog needed.
;
; The list is written as EXTENSIONS.TMP first, and only then put in the
; old one's place (scratched, then the new one renamed): a list cut short
; would leave a system that cannot start. Nor is a list saved without a
; storage extension: without one the system cannot read its disk.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "charset.inc"
        .include "scrollbar.inc"
        .include "listbox.inc"
        .include "request.inc"
        .include "directory.inc"

EXTENSIONS_MAX  = 8             ; as many as the system loads (BOOT_KXT_MAX)
FOUND_MAX       = 16            ; USR files looked at, extensions shown
NAME_MAX        = 16            ; a file name's characters
NAME_SIZE       = NAME_MAX + 1
MARK_AT         = 1             ; the check mark's place in a line: "[x] "
TEXT_AT         = 4             ; and the name's
TEXT_SIZE       = TEXT_AT + NAME_SIZE
LIST_W          = 22            ; the list's columns, its bar after them
LIST_H          = 8

UNIT            = 2             ; the channel files go through
COMMAND_MAX     = 40
LIST_MAX        = EXTENSIONS_MAX * NAME_SIZE ; at most that many checked

; A file's first bytes, as build.ps1 writes them: the o65 header (26
; bytes), then the option O65_TAG: its length, its type, the tag's
; common part (tag.inc).
HEAD_SIZE       = 26 + 2 + TAG_COMMON
OPTION_AT       = 26
O65_TAG         = $11
TAG_AT          = 28

        .segment "TAG"

        APPLICATION 1, init, quit, "EXTMANAGER", "DIRECTORY", "LISTBOX", "SCROLLBAR"

        .segment "DATA"

window:     WINDOW_OF ext_class, 5, 2, 30, 19, title, 0, WF_MOVE | WF_CLOSE, 0, 0
head:       STATIC_TEXT 2, 2, 26, 1, head_text
list:       LIST_BOX 3, 4, LIST_W, LIST_H, bar, 0
bar:        SCROLL_BAR 3 + LIST_W, 4, 1, LIST_H, 0
note:       STATIC_TEXT 2, 13, 26, 2, note_text
save:       BUTTON 3, 16, 10, save_text, CM_OK, BF_DEFAULT
cancel:     BUTTON 16, 16, 10, cancel_text, CM_CLOSE, 0

; The requests; their unit, name and length are filled in each time.
open_rq:    REQUEST 8, UNIT, IO_OPEN, command, 0, 0
read_rq:    REQUEST 8, UNIT, IO_READ, 0, 0, 0
write_rq:   REQUEST 8, UNIT, IO_WRITE, 0, 0, 0
close_rq:   REQUEST 8, UNIT, IO_CLOSE, 0, 0, 0

new_list:   jmp     $0000           ; LISTBOX's LB_NEW_LIST, found at init
dir_read:   jmp     $0000           ; DIRECTORY's DIR_READ, found when read

        .segment "RODATA"

ext_class:
        .word   view_draw, ext_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown

views:      .word head, list, bar, note, save, cancel, 0

title:      .byte " Extensions ", 0
head_text:  .byte "Loaded at start:", 0
note_text:  .byte "Changes take effect at", KEY_RETURN
            .byte "the next start.", 0
save_text:  .byte "~S~ave", 0
cancel_text: .byte "Cancel", 0
saved_text: .byte "Saved. The changes take", KEY_RETURN
            .byte "effect at the next start.", 0
no_storage: .byte "Without a storage extension", KEY_RETURN
            .byte "the system cannot read its disk.", 0
dir_name    = need_1           ; the tag's names
list_name   = need_2
bar_name    = need_3
too_many:   .byte "At most 8 extensions are", KEY_RETURN
            .byte "loaded at start.", 0
list_read:  .byte "EXTENSIONS,S,R"
LIST_READ   = * - list_read
tmp_write:  .byte "EXTENSIONS.TMP,S,W"
TMP_WRITE   = * - tmp_write
tmp_scratch: .byte "S0:EXTENSIONS.TMP"
TMP_SCRATCH = * - tmp_scratch
list_scratch: .byte "S0:EXTENSIONS"
LIST_SCRATCH = * - list_scratch
tmp_rename: .byte "R0:EXTENSIONS=EXTENSIONS.TMP"
TMP_RENAME  = * - tmp_rename
usr_read:   .byte ",U,R"

        .segment "BSS"

owner:      .res 1
count:      .res 1              ; the extensions found (the lines)
files:      .res 1              ; the USR files found
file:       .res 1              ; the one looked at
names:      .res FOUND_MAX * NAME_SIZE ; the USR files', then the extensions'
kinds:      .res FOUND_MAX      ; each extension's KIND_
checked:    .res FOUND_MAX      ; 1 when its box is checked
texts:      .res FOUND_MAX * TEXT_SIZE ; the lines: "[x] " and the name
items:      .res FOUND_MAX * 2  ; the list's table of them
file_head:  .res HEAD_SIZE      ; a file's first bytes
block:      .res 2              ; DIRECTORY's block, while names are copied
found:      .res 1              ; the USR files in it
box_click:  .res 1              ; 1 while a press on a box is handled
click_row:  .res 1              ; its row in the list
list_text:  .res LIST_MAX + 1   ; the list, as read or as written
list_len:   .res 1
at:         .res 1              ; where in the list or a name
item:       .res 1              ; the check box worked on
command:    .res COMMAND_MAX    ; a DOS command, or a name to open
command_len: .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the extension manager: the extensions found and checked as the
; list says, its window put together and opened, the list shown.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner

        ; The extensions are the system drive's.
        lda     SYSTEM_DRIVE
        sta     open_rq + RQ_DEVICE
        sta     read_rq + RQ_DEVICE
        sta     write_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        jsr     find_widgets
        jsr     busy                    ; the directory, the tags, the list
        lda     #0
        sta     count
        sta     files
        jsr     read_directory
        jsr     find_extensions
        jsr     read_list
        jsr     make_texts

        jsr     put_together
        lda     #<window
        ldx     #>window
        ldy     owner
        jsr     open_window
        jsr     list_to_self
        lda     #<items
        sta     r1
        lda     #>items
        sta     r1 + 1
        lda     count
        ldx     #0
        jsr     new_list
        jmp     arrow

; ------------------------------------------------------------------------
; The pointer as the hourglass, while the drive is read or written.
; ------------------------------------------------------------------------
busy:
        lda     #POINTER_BUSY
        jmp     pointer_set

; ------------------------------------------------------------------------
; The pointer as the arrow again, once the drive's work is done.
; ------------------------------------------------------------------------
arrow:
        lda     #POINTER_ARROW
        jmp     pointer_set

; ------------------------------------------------------------------------
; Ends it: the system takes its window off and gives its memory back.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Finds the widgets the system read for its tag: LISTBOX's class and
; LB_NEW_LIST, SCROLLBAR's class, put in the list and its bar.
; ------------------------------------------------------------------------
find_widgets:
        lda     #<list_name
        ldx     #>list_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_ENTRY new_list, LB_NEW_LIST
        lda     r1
        sta     list + V_CLASS
        lda     r1 + 1
        sta     list + V_CLASS + 1
        lda     #<bar_name
        ldx     #>bar_name
        jsr     widget_find
        lda     r1
        sta     bar + V_CLASS
        lda     r1 + 1
        sta     bar + V_CLASS + 1
        rts

; ------------------------------------------------------------------------
; Puts the window together: its frame, then its views in tab order, the
; first that can be selected (the list) current.
; ------------------------------------------------------------------------
put_together:
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        ldx     #0
@view:
        lda     views + 1,x
        beq     @done
        sta     target + 1
        lda     views,x
        sta     target
        stx     at
        jsr     insert
        ldx     at
        inx
        inx
        bne     @view
@done:
        lda     #0
        jmp     select_next

; ------------------------------------------------------------------------
; Makes the list self.
; ------------------------------------------------------------------------
list_to_self:
        lda     #<list
        sta     self
        lda     #>list
        sta     self + 1
        rts

; ------------------------------------------------------------------------
; The window's events. A press on a line's box checks or clears it, once
; the list has moved its focus there; so do SPACE and a double click on a
; line (CM_LIST_ITEM_SELECTED), but not the second press of a double
; click on the box, which counts as a click of its own. Save writes the
; list and ends it; Cancel (and the close box) closes the window, which
; ends it too.
; ------------------------------------------------------------------------
ext_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     @other
        jsr     on_box
        jsr     window_handle_event
        lda     box_click
        beq     @done
        lda     #0
        sta     box_click
        jmp     clicked_line

@other:
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        beq     @broadcast
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_OK
        bne     @done
        jsr     clear_event
        jsr     busy
        jsr     write_list
        php
        jsr     arrow
        plp
        bcs     @done
        lda     #<saved_text
        sta     r1
        lda     #>saved_text
        sta     r1 + 1
        lda     #MB_OK | MB_INFORMATION
        jsr     message_box
        ldy     owner
        jmp     app_quit

@broadcast:
        lda     event + EVENT_COMMAND
        cmp     #CM_LIST_ITEM_SELECTED
        bne     @done
        lda     box_click
        bne     @done                   ; a press on a box does it
        jsr     clear_event
        jmp     toggle_focused
@done:
        rts

; ------------------------------------------------------------------------
; Notes whether the mouse was pressed on a line's box: box_click set,
; click_row its row in the list.
; ------------------------------------------------------------------------
on_box:
        PUSH_SELF
        jsr     list_to_self
        jsr     mouse_rel
        POP_SELF
        lda     rel_y
        cmp     #LIST_H
        bcs     @no
        lda     rel_x
        cmp     #TEXT_AT                ; the box: " [x]", from column 0
        bcs     @no
        lda     rel_y
        sta     click_row
        lda     #1
        sta     box_click
@no:
        rts

; ------------------------------------------------------------------------
; After a press on a box: the line it is on checked or cleared, if there
; is one there (the list then focused it).
; ------------------------------------------------------------------------
clicked_line:
        lda     list + LB_TOP
        clc
        adc     click_row
        cmp     list + LB_FOCUSED
        bne     @done
        cmp     count
        bcc     toggle_focused
@done:
        rts

; ------------------------------------------------------------------------
; Checks the focused line's box, or clears it, and draws the list again.
; ------------------------------------------------------------------------
toggle_focused:
        ldx     list + LB_FOCUSED
        cpx     count
        bcs     @done
        lda     checked,x
        eor     #1
        sta     checked,x
        jsr     set_mark
        PUSH_SELF
        jsr     list_to_self
        jsr     draw_view
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Makes the lines: each extension's box and name, and the list's table
; of them.
; ------------------------------------------------------------------------
make_texts:
        lda     #0
        sta     item
@item:
        ldx     item
        cpx     count
        bcs     @done
        jsr     text_place
        sta     r0
        sty     r0 + 1
        lda     item
        asl     a
        tax
        lda     r0
        sta     items,x
        lda     r0 + 1
        sta     items + 1,x

        ; "[", the mark, "] ", the name.
        ldy     #0
        lda     #'['
        sta     (r0),y
        ldy     #2
        lda     #']'
        sta     (r0),y
        iny
        lda     #' '
        sta     (r0),y
        lda     item
        jsr     name_place
        sta     r1
        sty     r1 + 1
        ldy     #0
@char:
        lda     (r1),y
        sty     at
        pha
        tya
        clc
        adc     #TEXT_AT
        tay
        pla
        sta     (r0),y
        ldy     at
        iny
        cmp     #0
        bne     @char
        ldx     item
        jsr     set_mark
        inc     item
        bne     @item
@done:
        rts

; ------------------------------------------------------------------------
; Puts line X's mark in its text: the check mark, or a space.
;
; @param X  the line
; ------------------------------------------------------------------------
set_mark:
        lda     checked,x
        pha
        jsr     text_place
        sta     r0
        sty     r0 + 1
        pla
        beq     @clear
        lda     #CH_CHECK
        bne     @put
@clear:
        lda     #' '
@put:
        ldy     #MARK_AT
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Where line X's text is: texts + X * TEXT_SIZE.
;
; @param X  the line
; @return A  its low byte (Y the high byte)
; ------------------------------------------------------------------------
text_place:
        txa
        ldx     #TEXT_SIZE
        jsr     mul8
        clc
        adc     #<texts
        pha
        txa
        adc     #>texts
        tay
        pla
        rts

; ------------------------------------------------------------------------
; Where name A goes: names + A * NAME_SIZE.
;
; @param A  the name's number
; @return A  its low byte (Y the high byte)
; ------------------------------------------------------------------------
name_place:
        ldx     #NAME_SIZE
        jsr     mul8
        clc
        adc     #<names
        pha
        txa
        adc     #>names
        tay
        pla
        rts

; ------------------------------------------------------------------------
set_unit:
        sta     open_rq + RQ_UNIT
        sta     read_rq + RQ_UNIT
        sta     close_rq + RQ_UNIT
        rts

; ------------------------------------------------------------------------
; Reads the system drive's directory with DIRECTORY: the names of the USR files go
; into names, up to FOUND_MAX; the directory's block is given back.
; ------------------------------------------------------------------------
read_directory:
        lda     #0
        sta     files
        lda     #<dir_name
        ldx     #>dir_name
        jsr     lib_find
        sta     r2
        stx     r2 + 1
        LIB_ENTRY dir_read, DIR_READ
        lda     SYSTEM_DRIVE
        ldx     owner
        ldy     #DIR_USR
        jsr     dir_read
        bcs     @done
        sta     block
        stx     block + 1
        sty     found
@name:
        lda     files
        cmp     found
        bcs     @given
        cmp     #FOUND_MAX
        bcs     @given
        jsr     copy_found
        inc     files
        bne     @name
@given:
        lda     block
        ldx     block + 1
        jmp     mem_dispose_block
@done:
        rts

; ------------------------------------------------------------------------
; Copies name files of DIRECTORY's table (r1) into names, cut to NAME_MAX.
; ------------------------------------------------------------------------
copy_found:
        asl     a
        tay
        lda     (r1),y
        sta     r2
        iny
        lda     (r1),y
        sta     r2 + 1
        lda     files
        jsr     name_place
        sta     r0
        sty     r0 + 1
        ldy     #0
@char:
        lda     (r2),y
        cpy     #NAME_MAX
        bcc     @keep
        lda     #0
@keep:
        sta     (r0),y
        iny
        cmp     #0
        bne     @char
        rts

; ------------------------------------------------------------------------
; Finds the extensions among the USR files: each one's name moved to
; names count, its kind into kinds.
; ------------------------------------------------------------------------
find_extensions:
        lda     #0
        sta     file
@file:
        lda     file
        cmp     files
        bcs     @done
        jsr     look_at_file
        inc     file
        bne     @file
@done:
        rts

; ------------------------------------------------------------------------
; Looks at file: if it is an extension, it becomes a line of the list.
; ------------------------------------------------------------------------
look_at_file:
        lda     file
        jsr     name_place
        sta     r1
        sty     r1 + 1
        jsr     command_clear
        jsr     add_name
        ldx     #0
@usr:
        lda     usr_read,x
        jsr     add_char
        inx
        cpx     #4
        bcc     @usr
        jsr     read_head
        bcc     @done

        ; Its tag's kind: an extension's is below an application's.
        lda     file_head + OPTION_AT + 1
        cmp     #O65_TAG
        bne     @done
        lda     file_head + TAG_AT + TAG_MAGIC
        cmp     #$36
        bne     @done
        lda     file_head + TAG_AT + TAG_KIND
        beq     @done
        cmp     #KIND_APPLICATION
        bcs     @done
        ldx     count
        sta     kinds,x
        lda     #0
        sta     checked,x

        ; Its name, to the extensions' (count is not past file).
        lda     file
        jsr     name_place
        sta     r1
        sty     r1 + 1
        lda     count
        jsr     name_place
        sta     r0
        sty     r0 + 1
        ldy     #0
@char:
        lda     (r1),y
        sta     (r0),y
        beq     @copied
        iny
        bne     @char
@copied:
        inc     count
@done:
        rts

; ------------------------------------------------------------------------
; Reads the first bytes of the file the command names into file_head.
;
; @return C  set when it was read whole
; ------------------------------------------------------------------------
read_head:
        jsr     open_unit
        bcs     @close
        lda     #<file_head
        ldx     #>file_head
        ldy     #HEAD_SIZE
        jsr     read_unit
        jsr     close_unit
        lda     read_rq + RQ_ACTUAL
        cmp     #HEAD_SIZE
        rts
@close:
        jsr     close_unit
        clc
        rts

; ------------------------------------------------------------------------
; Reads the list, EXTENSIONS, and checks the extensions it names.
; A list that cannot be read checks none.
; ------------------------------------------------------------------------
read_list:
        lda     #<list_read
        ldx     #>list_read
        ldy     #LIST_READ
        jsr     command_copy
        jsr     open_unit
        bcs     @close
        lda     #<list_text
        ldx     #>list_text
        ldy     #LIST_MAX
        jsr     read_unit
        lda     read_rq + RQ_ACTUAL
        sta     list_len
        jsr     close_unit

        ; Each line, ended in RETURN (or by the list's end).
        lda     #0
        sta     at
@line:
        lda     at
        cmp     list_len
        bcs     @done
        jsr     check_line
        jmp     @line
@close:
        jmp     close_unit
@done:
        rts

; ------------------------------------------------------------------------
; Checks the extension named by the line at at, if there is one, and
; moves at past the line.
; ------------------------------------------------------------------------
check_line:
        lda     #<list_text
        clc
        adc     at
        sta     r1
        lda     #>list_text
        adc     #0
        sta     r1 + 1

        ; The line's end made a 0.
        ldx     at
@end:
        cpx     list_len
        bcs     @ended
        lda     list_text,x
        cmp     #KEY_RETURN
        beq     @ended
        inx
        bne     @end
@ended:
        lda     #0
        sta     list_text,x
        inx
        stx     at

        ; The box of that name, if any.
        lda     #0
        sta     item
@item:
        lda     item
        cmp     count
        bcs     @done
        jsr     item_matches
        bcc     @check
        inc     item
        bne     @item
@check:
        ldx     item
        lda     #1
        sta     checked,x
@done:
        rts

; ------------------------------------------------------------------------
; Compares the name r1 points at with extension item's.
;
; @return C  clear when they are the same
; ------------------------------------------------------------------------
item_matches:
        lda     item
        jsr     name_place
        sta     r0
        sty     r0 + 1
        ldy     #0
@char:
        lda     (r0),y
        cmp     (r1),y
        bne     @differ
        cmp     #0
        beq     @same
        iny
        bne     @char
@same:
        clc
        rts
@differ:
        sec
        rts


; ------------------------------------------------------------------------
; Writes the list again, the checked extensions' names: first as
; EXTENSIONS.TMP, then in the old list's place.
;
; @return C  set when it was not written (and said why)
; ------------------------------------------------------------------------
write_list:
        jsr     storage_checked
        bcs     @no_storage
        jsr     count_checked
        bcs     @too_many
        jsr     make_list

        ; A copy left over from a write that failed goes first.
        lda     #<tmp_scratch
        ldx     #>tmp_scratch
        ldy     #TMP_SCRATCH
        jsr     send_command
        lda     #<tmp_write
        ldx     #>tmp_write
        ldy     #TMP_WRITE
        jsr     command_copy
        jsr     open_unit
        bcs     @close
        jsr     write_unit
        jsr     close_unit
        jsr     check_status
        bcs     @failed

        ; Then the new list in the old one's place.
        lda     #<list_scratch
        ldx     #>list_scratch
        ldy     #LIST_SCRATCH
        jsr     send_command
        bcs     @failed
        lda     #<tmp_rename
        ldx     #>tmp_rename
        ldy     #TMP_RENAME
        jmp     send_command

@no_storage:
        lda     #<no_storage
        ldx     #>no_storage
        jmp     error_box
@too_many:
        lda     #<too_many
        ldx     #>too_many
        jmp     error_box
@close:
        jsr     close_unit
@failed:
        sec
        rts

; ------------------------------------------------------------------------
; Whether a storage extension is checked.
;
; @return C  clear when one is
; ------------------------------------------------------------------------
storage_checked:
        ldx     count
@item:
        dex
        bmi     @none
        lda     kinds,x
        cmp     #KIND_STORAGE
        bne     @item
        lda     checked,x
        beq     @item
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Whether more extensions are checked than the system loads.
;
; @return C  set when there are
; ------------------------------------------------------------------------
count_checked:
        lda     #0
        ldx     count
@item:
        dex
        bmi     @counted
        clc
        adc     checked,x
        bcc     @item
@counted:
        cmp     #EXTENSIONS_MAX + 1
        rts

; ------------------------------------------------------------------------
; Makes the list: each checked extension's name, ending in RETURN.
; ------------------------------------------------------------------------
make_list:
        lda     #0
        sta     list_len
        sta     item
@item:
        lda     item
        cmp     count
        bcs     @done
        tax
        lda     checked,x
        beq     @next
        txa
        jsr     name_place
        sta     r0
        sty     r0 + 1
        ldy     #0
        ldx     list_len
@char:
        lda     (r0),y
        beq     @end
        sta     list_text,x
        inx
        iny
        bne     @char
@end:
        lda     #KEY_RETURN
        sta     list_text,x
        inx
        stx     list_len
@next:
        inc     item
        bne     @item
@done:
        rts

; ------------------------------------------------------------------------
; Empties the command.
; ------------------------------------------------------------------------
command_clear:
        lda     #0
        sta     command_len
        rts

; ------------------------------------------------------------------------
; Adds a character to the command. Keeps X and Y.
; ------------------------------------------------------------------------
add_char:
        sty     at
        ldy     command_len
        cpy     #COMMAND_MAX
        bcs     @full
        sta     command,y
        inc     command_len
@full:
        ldy     at
        rts

; ------------------------------------------------------------------------
; Adds the name r1 points at to the command.
; ------------------------------------------------------------------------
add_name:
        ldy     #0
@char:
        lda     (r1),y
        beq     @done
        jsr     add_char
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Makes a text the command.
;
; @param A  the text, low byte (X high byte)
; @param Y  its length
; ------------------------------------------------------------------------
command_copy:
        sta     r0
        stx     r0 + 1
        sty     command_len
        dey
@char:
        lda     (r0),y
        sta     command,y
        dey
        bpl     @char
        rts

; ------------------------------------------------------------------------
; Opens the unit with the name in the command.
;
; @return C  set when it failed (the drive's error shown)
; ------------------------------------------------------------------------
open_unit:
        lda     #<command
        sta     open_rq + RQ_DATA
        lda     #>command
        sta     open_rq + RQ_DATA + 1
        lda     command_len
        sta     open_rq + RQ_LENGTH
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_END + 1
        bcc     check_status
        rts

; ------------------------------------------------------------------------
; Reads from the unit.
;
; @param A  where to, low byte (X high byte)
; @param Y  how many bytes
; ------------------------------------------------------------------------
read_unit:
        sta     read_rq + RQ_DATA
        stx     read_rq + RQ_DATA + 1
        sty     read_rq + RQ_LENGTH
        lda     #0
        sta     read_rq + RQ_LENGTH + 1
        sta     read_rq + RQ_ACTUAL
        lda     #<read_rq
        ldx     #>read_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Writes the list to the unit.
; ------------------------------------------------------------------------
write_unit:
        lda     #UNIT
        sta     write_rq + RQ_UNIT
        lda     #<list_text
        sta     write_rq + RQ_DATA
        lda     #>list_text
        sta     write_rq + RQ_DATA + 1
        lda     list_len
        sta     write_rq + RQ_LENGTH
        lda     #0
        sta     write_rq + RQ_LENGTH + 1
        lda     #<write_rq
        ldx     #>write_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Closes the unit.
; ------------------------------------------------------------------------
close_unit:
        lda     #<close_rq
        ldx     #>close_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Sends a DOS command to the drive, and checks its answer.
;
; @param A  the command, low byte (X high byte)
; @param Y  its length
; @return C  set when it was an error (shown)
; ------------------------------------------------------------------------
send_command:
        sta     r1
        stx     r1 + 1
        lda     SYSTEM_DRIVE
        jsr     dos_command
        jmp     status_seen

; ------------------------------------------------------------------------
; Reads the drive's status; when it is an error (20 and up, other than
; 62, a file not found), shows it as the drive gives it.
;
; @return C  set when it was an error
; ------------------------------------------------------------------------
check_status:
        lda     SYSTEM_DRIVE
        jsr     dos_status
status_seen:
        bcc     @done
        ldy     #0
        lda     (r1),y
        cmp     #'6'
        bne     @error
        iny
        lda     (r1),y
        cmp     #'2'
        beq     @done                   ; C set (equal): not found
@error:
        lda     r1
        ldx     r1 + 1
        jmp     error_box
@done:
        rts
