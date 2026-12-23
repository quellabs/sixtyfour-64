; The extension manager: chooses which extensions the system loads at
; start. It finds the extensions on the system drive (USR files whose tag,
; read from the first header option O65_TAG, is an extension's) and lists
; them with a check box each, checked when the file EXTENSIONS names them.
; One that needs a kind of KEXT (the RAM disk, expansion memory) is grey
; and cannot be toggled while none of that kind is checked, whether or not
; one runs now. It keeps its check meanwhile, also in the file.
; Save rewrites EXTENSIONS; changes take effect at the next start. A click
; on a box, SPACE or a double click toggles it.
;
; The list is written as EXTENSIONS.TMP first, then the old one is
; scratched and the new one renamed: a list cut short would leave a system
; that cannot start. Nor is a list saved without a storage extension, as
; the system could not then read its disk (one that needs a KEXT does not
; count). Those that need one are listed last, so it is loaded before.

        .include "sixtyfour.inc"
        .include "hw.inc"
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
FOUND_MAX       = 16            ; extensions shown
NAME_MAX        = 16            ; a file name's characters
NAME_SIZE       = NAME_MAX + 1
MARK_AT         = 1             ; the check mark's place in a line: "[x] "
TEXT_AT         = 4             ; and the name's
GREY_AT         = TEXT_AT + NAME_SIZE ; after it: 0 when it can be toggled
TEXT_SIZE       = GREY_AT + 1
BOX_W           = 3             ; the box's columns, at the row's start
LIST_X          = 2
LIST_W          = 23            ; the list's columns; the bar follows
LIST_H          = 8

UNIT            = 2             ; the channel files go through
COMMAND_MAX     = 40
LIST_MAX        = EXTENSIONS_MAX * NAME_SIZE ; at most that many checked

; A file's first bytes, as build.ps1 writes them: the o65 header (26
; bytes), then option O65_TAG: length, type and the tag's first part.
HEAD_SIZE       = 26 + 2 + TAG_HEAD
OPTION_AT       = 26
O65_TAG         = $11
TAG_AT          = 28

        .segment "TAG"

        APPLICATION 1, init, quit, "EXTMANAGER", "DIRECTORY", "LISTBOX", "SCROLLBAR"

        .segment "DATA"

window:     WINDOW_OF ext_class, 5, 2, 30, 19, title, 0, WF_MOVE | WF_CLOSE, 0, 0
head:       STATIC_TEXT 2, 2, 26, 1, head_text
list:       LIST_BOX LIST_X, 4, LIST_W, LIST_H, bar, 0, draw_line
bar:        SCROLL_BAR LIST_X + LIST_W, 4, 1, LIST_H, 0
note:       STATIC_TEXT 2, 13, 26, 2, note_text
save:       BUTTON 3, 16, 10, save_text, CM_OK, BF_DEFAULT
cancel:     BUTTON 16, 16, 10, cancel_text, CM_CANCEL, 0

; Drives, and lengths and where to read, are filled in at run time.
open_rq:    REQUEST 8, UNIT, IO_OPEN, command, 0, 0
read_rq:    REQUEST 8, UNIT, IO_READ, 0, 0, 0
write_rq:   REQUEST 8, UNIT, IO_WRITE, list_text, 0, 0
close_rq:   REQUEST 8, UNIT, IO_CLOSE, 0, 0, 0

new_list:   jmp     $0000           ; LISTBOX's LB_NEW_LIST, found at init
dir_read:   jmp     $0000           ; DIRECTORY's DIR_READ, found when read
dir_sort:   jmp     $0000           ; and its DIR_SORT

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
box:        .byte "[ ] "            ; a line's start (set_mark)

        .segment "BSS"

owner:      .res 1
count:      .res 1              ; the extensions found (the lines)
file:       .res 1              ; the one looked at
kinds:      .res FOUND_MAX      ; each extension's KIND_
needs:      .res FOUND_MAX      ; the kind of KEXT it needs, or 0
checked:    .res FOUND_MAX      ; 1 when its box is checked
texts:      .res FOUND_MAX * TEXT_SIZE ; the lines: "[x] ", a name, grey
items:      .res FOUND_MAX * 2  ; the list's table of them
file_head:  .res HEAD_SIZE      ; a file's first bytes
block:      .res 2              ; DIRECTORY's block, while its files are
                                ; looked at
table:      .res 2              ; its table
found:      .res 1              ; the USR files in it
box_click:  .res 1              ; 1 while a press on a box is handled
click_row:  .res 1              ; its row in the list
list_text:  .res LIST_MAX + 1   ; the list, as read or as written
list_len:   .res 1
at:         .res 1              ; where in the list or a name
item:       .res 1              ; the check box worked on
last:       .res 1              ; make_list's: 1 for those that need a KEXT
command:    .res COMMAND_MAX    ; a DOS command, or a name to open
command_len: .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the extension manager: finds the extensions, checks those the
; list names, and opens the window.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        lda     SYSTEM_DRIVE
        sta     open_rq + RQ_DEVICE
        sta     read_rq + RQ_DEVICE
        sta     write_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        jsr     find_widgets
        jsr     busy                    ; count starts at 0 (BSS)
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
; Ends it: the system frees its window and memory.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Finds what the tag loaded: LISTBOX's class and LB_NEW_LIST, and
; SCROLLBAR's class, put in the list and its bar.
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
; Builds the window: its frame, then its views in tab order, the list
; current.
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
; The window's events. A press on a box toggles it once the list has
; focused that line; so do SPACE and a double click on a line
; (CM_LIST_ITEM_SELECTED), except a double click on a box, whose second
; press counts as a click of its own. Save writes the list and ends;
; Cancel ends without writing; the close box closes the window, which
; also ends it. (A button's command has the button as its info, so a
; window takes CM_CLOSE only from its close box or a menu.)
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
        cmp     #CM_CANCEL
        beq     @end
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
@end:
        jsr     clear_event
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
; Puts a line at the very start of its row, where the list box leaves a
; blank, and makes it grey when it cannot be toggled (the list's
; LB_DETAIL).
;
; @param r0  the line's text
; @param A   the bits to add to the codes
; ------------------------------------------------------------------------
draw_line:
        sta     PROGRAM_ZP
        ldy     #0
@char:
        lda     (r0),y
        beq     @end
        ora     PROGRAM_ZP
        sta     buf_code,y
        iny
        bne     @char
@end:
        lda     #' '                    ; over the last one as it was
        ora     PROGRAM_ZP
        sta     buf_code,y
        ldy     #GREY_AT
        lda     (r0),y
        beq     @done
        lda     #COLOR_GREY
        ldy     #LIST_W - 1
@colour:
        sta     buf_color,y
        dey
        bpl     @colour
@done:
        rts

; ------------------------------------------------------------------------
; Sets box_click and click_row if the mouse was pressed on a box.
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
        cmp     #BOX_W
        bcs     @no
        lda     rel_y
        sta     click_row
        lda     #1
        sta     box_click
@no:
        rts

; ------------------------------------------------------------------------
; After a press on a box: toggles its line, if there is one (the list has
; focused it).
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
; Toggles the focused line's box, unless it is grey, and redraws the
; list: those that need this one's kind turn grey or back.
; ------------------------------------------------------------------------
toggle_focused:
        ldx     list + LB_FOCUSED
        cpx     count
        bcs     @done
        jsr     is_met
        bcs     @done
        ldx     list + LB_FOCUSED
        lda     checked,x
        eor     #1
        sta     checked,x
        jsr     make_texts
        PUSH_SELF
        jsr     list_to_self
        jsr     draw_view
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Makes each line, "[x] name" and whether it is grey, and the list's
; table of them. The names are in place already.
; ------------------------------------------------------------------------
make_texts:
        ldx     count
@item:
        dex
        bmi     @done
        stx     item
        jsr     set_mark
        lda     item
        asl     a
        tax
        lda     r0
        sta     items,x
        lda     r0 + 1
        sta     items + 1,x
        ldx     item
        jsr     is_met
        lda     #0
        rol     a
        ldy     #GREY_AT
        sta     (r0),y
        ldx     item
        bpl     @item                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether extension X can be loaded with those checked: it needs no
; KEXT, or one of the kind it needs is checked.
;
; @param X  the extension
; @return C  clear when it can. Changes X and Y; keeps r0.
; ------------------------------------------------------------------------
is_met:
        lda     needs,x
        beq     @yes
        ldx     count
@item:
        dex
        bmi     @no
        cmp     kinds,x
        bne     @item
        ldy     checked,x
        beq     @item
@yes:
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Puts line X's start in its text: "[x] ", or "[ ] " when not checked.
;
; @param X  the line
; @return r0  its text
; ------------------------------------------------------------------------
set_mark:
        lda     checked,x
        pha
        txa
        jsr     text_place
        sta     r0
        sty     r0 + 1
        ldy     #TEXT_AT - 1
@char:
        lda     box,y
        sta     (r0),y
        dey
        bpl     @char
        pla
        beq     @done
        lda     #CH_CHECK
        ldy     #MARK_AT
        sta     (r0),y
@done:
        rts

; ------------------------------------------------------------------------
; Gives name A's place, in its line's text: after the "[x] ".
;
; @param A  the name's number
; @return A  its low byte (Y the high byte)
; ------------------------------------------------------------------------
name_place:
        jsr     text_place
        clc
        adc     #TEXT_AT
        bcc     @done
        iny
@done:
        rts

; ------------------------------------------------------------------------
; Gives line A's text: texts + A * TEXT_SIZE.
;
; @param A  the line
; @return A  its low byte (Y the high byte)
; ------------------------------------------------------------------------
text_place:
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
; Looks at each USR file on the system drive, in the order of their
; names, for the extensions: count and the lines' names.
; ------------------------------------------------------------------------
find_extensions:
        lda     #<dir_name
        ldx     #>dir_name
        jsr     lib_find
        sta     r2
        stx     r2 + 1
        LIB_ENTRY dir_read, DIR_READ
        LIB_ENTRY dir_sort, DIR_SORT
        lda     SYSTEM_DRIVE
        ldx     owner
        ldy     #DIR_USR
        jsr     dir_read
        bcs     @done
        sta     block
        stx     block + 1
        sty     found
        lda     r1
        sta     table
        lda     r1 + 1
        sta     table + 1
        tya
        ldy     #DIR_BY_NAME
        jsr     dir_sort
@file:                                  ; file and count start at 0 (BSS)
        lda     file
        cmp     found
        bcs     @given
        lda     count
        cmp     #FOUND_MAX
        bcs     @given
        jsr     look_at_file
        inc     file
        bne     @file                   ; always: at most 128
@given:
        lda     block
        ldx     block + 1
        jmp     mem_dispose_block
@done:
        rts

; ------------------------------------------------------------------------
; Copies the name of file to line count, cut to NAME_MAX.
;
; @return r1  the name there
; ------------------------------------------------------------------------
copy_name:
        lda     table
        sta     r0
        lda     table + 1
        sta     r0 + 1
        lda     file
        asl     a
        tay
        lda     (r0),y
        sta     r2
        iny
        lda     (r0),y
        sta     r2 + 1
        lda     count
        jsr     name_place
        sta     r1
        sty     r1 + 1
        ldy     #0
@char:
        lda     (r2),y
        cpy     #NAME_MAX
        bcc     @keep
        lda     #0
@keep:
        sta     (r1),y
        iny
        cmp     #0
        bne     @char
        rts

; ------------------------------------------------------------------------
; Looks at file: if an extension, it becomes a line of the list.
; ------------------------------------------------------------------------
look_at_file:
        jsr     copy_name
        lda     #0                      ; the command emptied
        sta     command_len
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

        ; An extension's kind is non-zero and below an application's.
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
        ldx     count                   ; (checked is 0: BSS)
        sta     kinds,x
        lda     file_head + TAG_AT + TAG_NEEDS
        sta     needs,x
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
; Reads EXTENSIONS and checks the extensions it names; none if it cannot
; be read.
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

        ; Each line ends in RETURN or at the list's end.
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
; Checks the extension named by the line at at, if any, and moves at past
; the line.
; ------------------------------------------------------------------------
check_line:
        lda     #<list_text
        clc
        adc     at
        sta     r1
        lda     #>list_text
        adc     #0
        sta     r1 + 1

        ; End the line with a 0.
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

        ldx     count
@item:
        dex
        bmi     @done
        stx     item
        jsr     item_matches
        ldx     item
        bcs     @item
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
; Writes the checked extensions' names as EXTENSIONS.TMP, then puts it in
; the old list's place.
;
; @return C  set when not written (the reason shown)
; ------------------------------------------------------------------------
write_list:
        jsr     storage_checked
        bcs     @no_storage
        jsr     count_checked
        bcs     @too_many
        jsr     make_list

        ; Scratch any copy left by a failed write.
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

        ; Then the new list in the old one's place. The scratch's result
        ; is not looked at: 62 (no list yet) is fine, and after any other
        ; error (already shown) the rename fails, keeping the old list.
        lda     #<list_scratch
        ldx     #>list_scratch
        ldy     #LIST_SCRATCH
        jsr     send_command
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
; Tells whether a storage extension is checked that needs no KEXT.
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
        lda     needs,x
        bne     @item
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Tells whether more extensions are checked than the system loads.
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
; Makes the list: each checked extension's name and a RETURN, those that
; need a KEXT last.
; ------------------------------------------------------------------------
make_list:
        lda     #0
        sta     list_len
        sta     last
@round:
        lda     #0
        sta     item
@item:
        ldx     item
        cpx     count
        bcs     @listed
        lda     checked,x
        beq     @next
        lda     needs,x                 ; C set when it needs one
        cmp     #1
        lda     #0
        rol     a
        cmp     last
        bne     @next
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
        bne     @item                   ; always
@listed:
        inc     last
        lda     last
        cmp     #2
        bcc     @round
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
; Copies a text into the command.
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
        sty     read_rq + RQ_LENGTH     ; its high byte stays 0
        lda     #0
        sta     read_rq + RQ_ACTUAL
        lda     #<read_rq
        ldx     #>read_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Writes the list to the unit.
; ------------------------------------------------------------------------
write_unit:
        lda     list_len
        sta     write_rq + RQ_LENGTH    ; its high byte stays 0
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
; Sends a DOS command to the system drive and checks its status.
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
; Reads the drive's status and shows it if an error (20 and up), except
; 62, FILE NOT FOUND.
;
; @return C  set when it was an error, 62 included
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
