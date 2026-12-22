; The file dialog widget, FILEDLG, as Turbo Vision's TFileDialog; usage is
; in sdk/filedlg.inc. It needs DIRECTORY and LISTBOX (and through it
; SCROLLBAR).
;
; The dialog is put together on its first run and kept while the widget
; is in memory. Each run reads the chosen drive's directory with
; DIRECTORY and lists the names of the type asked for, by name; the block is given
; back when another drive is chosen and when the dialog closes. The
; drives are radio buttons (#8 to #11, and the REU's RAM disk, as the
; filer's Copy dialog); one that did not answer at start (drive_known) lists
; nothing, its label saying so. A change of drive is seen after each
; event the dialog handles, as the radio buttons tell no one. FD_READ
; just passes on to DIRECTORY's DIR_READ, for older programs.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "request.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "scrollbar.inc"
        .include "listbox.inc"
        .include "directory.inc"
        .include "filedlg.inc"

FIRST_DRIVE     = 8             ; the first radio button's drive
RAM_DRIVE       = 16            ; the last one's (the RAM disk)
RAM_ITEM        = 4
DRIVE_ITEMS     = 5

        .segment "TAG"

        WIDGET  4, 0, entries, "FILEDLG", "DIRECTORY", "LISTBOX"

        .segment "CODE"

entries:
        jmp     run
        jmp     read

        .segment "RODATA"

fd_class:
        .word   view_draw, fd_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown

dir_name        = need_1        ; the tag's
list_name       = need_2
bar_name:       .byte "SCROLLBAR", 0
name_text:      .byte "~N~ame", 0
files_text:     .byte "~F~iles", 0
absent_text:    .byte "~F~iles: not there", 0
no_room_text:   .byte "~F~iles: no room", 0
drive_text:     .byte "~D~rive", 0
item8:          .byte "#8", 0
item9:          .byte "#9", 0
item10:         .byte "#10", 0
item11:         .byte "#11", 0
item_ram:       .byte "REU", 0
drive_items:    .word item8, item9, item10, item11, item_ram
ok_text:        .byte "O~K~", 0
cancel_text:    .byte "Cancel", 0

        .segment "DATA"

dialog:     WINDOW_OF fd_class, 2, 2, 36, 20, 0, 0, WF_MOVE | WF_CLOSE
name_label: LABEL  2, 2, 5, name_text, name_input
name_input: INPUT_LINE 8, 2, 18, FD_NAME_MAX
files_label: LABEL 2, 4, 18, files_text, files
files:      LIST_BOX 2, 5, 22, 11, bar
bar:        SCROLL_BAR 24, 5, 1, 11
drive_label: LABEL 26, 4, 6, drive_text, drives
drives:     RADIO_BUTTONS 26, 5, 8, DRIVE_ITEMS, drive_items
ok_button:  BUTTON 7, 17, 10, ok_text, CM_OK, BF_DEFAULT
cancel_button: BUTTON 19, 17, 10, cancel_text, CM_CANCEL, 0

; The views in insertion order, which is the tab order.
views:      .word name_label, name_input, files_label, files, bar
            .word drive_label, drives, ok_button, cancel_button
VIEWS = (* - views) / 2

new_list:   jmp     $0000               ; LISTBOX's LB_NEW_LIST, found each run
dir_read:   jmp     $0000               ; DIRECTORY's DIR_READ, found each time
dir_sort:   jmp     $0000               ; and its DIR_SORT

        .segment "BSS"

ready:      .res 1              ; 1 once the dialog is put together
name:       .res 2              ; the caller's name
filter:     .res 1              ; FD_, the files listed
block:      .res 2              ; the directory, then the table of names
table:      .res 2              ; where the table starts in it
count:      .res 1              ; how many names
result:     .res 1
drive:      .res 1              ; the drive listed

        .segment "CODE"

; ------------------------------------------------------------------------
; FD_RUN: runs the dialog, as sdk/filedlg.inc says. Keeps self.
; ------------------------------------------------------------------------
run:
        sty     filter
        sta     dialog + W_TITLE
        stx     dialog + W_TITLE + 1
        lda     r1
        sta     name
        lda     r1 + 1
        sta     name + 1
        lda     r2                      ; the drive to show first
        jsr     drive_to_item
        sta     drives + CL_VALUE
        sta     drives + CL_SEL
        jsr     item_to_drive
        sta     drive
        lda     #0
        sta     count
        sta     block + 1
        PUSH_SELF
        jsr     put_together
        bcs     @cancel
        jsr     name_to_line
        jsr     read_files
        jsr     show_files

        lda     #<dialog
        ldx     #>dialog
        jsr     dialog_run
        sta     result
        jsr     give_back
        lda     result
        cmp     #CM_OK
        bne     @cancel
        jsr     line_to_name
        bcs     @cancel
        POP_SELF
        lda     drive
        sta     r2
        lda     #CM_OK
        rts
@cancel:
        POP_SELF
        lda     #CM_CANCEL
        rts

; ------------------------------------------------------------------------
; A drive's radio button: 8 to 11 the first four, 16 the RAM disk's;
; any other drive (0 among them) drive 8's.
;
; @param A  the drive
; @return A  the item
; ------------------------------------------------------------------------
drive_to_item:
        cmp     #RAM_DRIVE
        beq     @ram
        sec
        sbc     #FIRST_DRIVE
        cmp     #RAM_ITEM
        bcc     @done
        lda     #0
@done:
        rts
@ram:
        lda     #RAM_ITEM
        rts

; ------------------------------------------------------------------------
; A radio button's drive.
;
; @param A  the item
; @return A  the drive
; ------------------------------------------------------------------------
item_to_drive:
        cmp     #RAM_ITEM
        beq     @ram
        clc
        adc     #FIRST_DRIVE
        rts
@ram:
        lda     #RAM_DRIVE
        rts

; ------------------------------------------------------------------------
; Puts the dialog together. The list's and bar's classes are fetched each
; time, as their widgets may have been reloaded elsewhere while this one
; sat unused; the views are inserted only the first time.
;
; @return C  set when the list box is not there
; ------------------------------------------------------------------------
put_together:
        lda     #<bar_name
        ldx     #>bar_name
        jsr     widget_find
        bcs     @done
        WIDGET_CLASS bar + V_CLASS, SCROLLBAR_CLASS
        lda     #<list_name
        ldx     #>list_name
        jsr     widget_find
        bcs     @done
        sta     r2
        stx     r2 + 1
        WIDGET_CLASS files + V_CLASS, LISTBOX_CLASS
        WIDGET_ENTRY new_list, LB_NEW_LIST
        lda     ready
        bne     @ready

        lda     #<dialog
        sta     self
        lda     #>dialog
        sta     self + 1
        jsr     window_init
        ldx     #0
@view:
        lda     views,x
        sta     target
        lda     views + 1,x
        sta     target + 1
        txa
        pha
        jsr     insert
        pla
        tax
        inx
        inx
        cpx     #VIEWS * 2
        bcc     @view
        lda     #0
        jsr     select_next
        inc     ready
@ready:
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Puts the caller's name into the name's line.
; ------------------------------------------------------------------------
name_to_line:
        lda     name
        sta     r0
        lda     name + 1
        sta     r0 + 1
        ldy     #0
@char:
        lda     (r0),y
        beq     @end
        sta     name_input + IL_DATA,y
        iny
        cpy     #FD_NAME_MAX
        bcc     @char
@end:
        sty     name_input + IL_LEN
        sty     name_input + IL_POS
        lda     #0
        sta     name_input + IL_FIRST
        rts

; ------------------------------------------------------------------------
; Copies the name's line to the caller's name, ending in 0.
;
; @return C  set when it is empty
; ------------------------------------------------------------------------
line_to_name:
        lda     name
        sta     r0
        lda     name + 1
        sta     r0 + 1
        ldy     #0
@char:
        cpy     name_input + IL_LEN
        beq     @end
        lda     name_input + IL_DATA,y
        sta     (r0),y
        iny
        bne     @char
@end:
        lda     #0
        sta     (r0),y
        cpy     #1
        bcs     @have
        sec
        rts
@have:
        clc
        rts

; ------------------------------------------------------------------------
; FD_READ: DIRECTORY's DIR_READ, for older programs (sdk/filedlg.inc).
; ------------------------------------------------------------------------
read:
        pha
        txa
        pha
        tya
        pha
        jsr     find_directory
        pla
        tay
        pla
        tax
        pla
        jmp     dir_read

; ------------------------------------------------------------------------
; Points dir_read and dir_sort at DIRECTORY's entries, found each time as
; the library may have been reloaded while this widget sat unused.
; ------------------------------------------------------------------------
find_directory:
        lda     #<dir_name
        ldx     #>dir_name
        jsr     lib_find
        sta     r2
        stx     r2 + 1
        LIB_ENTRY dir_read, DIR_READ
        LIB_ENTRY dir_sort, DIR_SORT
        rts

; ------------------------------------------------------------------------
; Reads the drive's directory into a system block, with the busy
; pointer; no names when there is no room, or when the drive did not
; answer at start (its label then says which).
; ------------------------------------------------------------------------
read_files:
        lda     #<files_text
        ldx     #>files_text
        jsr     set_label
        lda     drive
        jsr     drive_known
        bcc     @there
        lda     #<absent_text
        ldx     #>absent_text
        jmp     set_label
@there:
        jsr     find_directory
        lda     #POINTER_BUSY
        jsr     pointer_set
        lda     drive
        ldx     #OWNER_SYSTEM
        ldy     filter
        jsr     dir_read
        bcc     @read
        lda     #<no_room_text
        ldx     #>no_room_text
        jsr     set_label
        jmp     @none
@read:
        sta     block
        stx     block + 1
        sty     count
        lda     r1
        sta     table
        lda     r1 + 1
        sta     table + 1
        lda     count                   ; r1 the table still
        ldy     #DIR_BY_NAME
        jsr     dir_sort
@none:
        lda     #POINTER_ARROW
        jmp     pointer_set

; ------------------------------------------------------------------------
; Gives the list's label a text.
;
; @param A  the text, low byte (X high byte)
; ------------------------------------------------------------------------
set_label:
        sta     files_label + LB_TEXT
        stx     files_label + LB_TEXT + 1
        rts

; ------------------------------------------------------------------------
; Gives the list box the names found.
; ------------------------------------------------------------------------
show_files:
        lda     table
        sta     r1
        lda     table + 1
        sta     r1 + 1
        lda     #<files
        sta     self
        lda     #>files
        sta     self + 1
        lda     count
        ldx     #0
        jmp     new_list

; ------------------------------------------------------------------------
; Empties the list and gives the directory's block back.
; ------------------------------------------------------------------------
give_back:
        lda     #0
        sta     files + LB_COUNT
        sta     files + LB_COUNT + 1
        sta     count
        lda     block + 1
        beq     @done
        tax
        lda     block
        jsr     mem_dispose_block
        lda     #0
        sta     block + 1
@done:
        rts

; ------------------------------------------------------------------------
; The dialog's events. A file focused in the list puts its name in the
; line; one picked ends the dialog as OK does.
; ------------------------------------------------------------------------
fd_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        bne     @dialog
        lda     event + EVENT_INFO
        cmp     #<files
        bne     @dialog
        lda     event + EVENT_INFO + 1
        cmp     #>files
        bne     @dialog
        lda     event + EVENT_COMMAND
        cmp     #CM_LIST_ITEM_FOCUSED
        beq     @focused
        cmp     #CM_LIST_ITEM_SELECTED
        bne     @dialog
        jsr     clear_event
        lda     #CM_OK
        jmp     end_modal
@focused:
        jsr     clear_event
        jmp     focused_to_line
@dialog:
        jsr     dialog_handle           ; the system's
        ; fall through

; ------------------------------------------------------------------------
; Lists the drive chosen, when another than the one listed: its
; directory read, the list and its label drawn again. Keeps self.
; ------------------------------------------------------------------------
drive_changed:
        lda     drives + CL_VALUE
        jsr     item_to_drive
        cmp     drive
        beq     @same
        sta     drive
        PUSH_SELF
        jsr     give_back
        jsr     read_files
        jsr     show_files              ; drawn
        lda     #<files_label
        ldx     #>files_label
        jsr     draw_view_of
        POP_SELF
@same:
        rts

dialog_handle:
        jmp     (dialog_class + CLASS_HANDLE_EVENT)

; ------------------------------------------------------------------------
; Puts the focused file's name in the name's line and draws it.
; ------------------------------------------------------------------------
focused_to_line:
        lda     files + LB_FOCUSED
        asl     a
        tay
        lda     table
        sta     r0
        lda     table + 1
        sta     r0 + 1
        lda     (r0),y
        tax
        iny
        lda     (r0),y
        sta     r0 + 1
        stx     r0
        lda     r0
        sta     r1
        lda     r0 + 1
        sta     r1 + 1
        lda     name + 1                ; name_to_line reads from name
        pha
        lda     name
        pha
        lda     r1
        sta     name
        lda     r1 + 1
        sta     name + 1
        jsr     name_to_line
        pla
        sta     name
        pla
        sta     name + 1
        lda     #<name_input
        ldx     #>name_input
        jmp     draw_view_of
