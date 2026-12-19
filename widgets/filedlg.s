; The file dialog widget, FILEDLG (docs/plan.md, "Widgets", "Step 7f"), as
; Turbo Vision's TFileDialog: what it is and how it is used is in
; sdk/filedlg.inc. It needs DIRECTORY and LISTBOX (and through it
; SCROLLBAR).
;
; The dialog is put together the first time it runs, and kept while the
; widget is in memory. Each run reads drive 8's directory with the
; DIRECTORY library and lists the names of the type asked for; the block
; is given back when the dialog closes. FD_READ, the reading for others,
; is DIRECTORY's now, kept here for programs built before.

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

DEVICE          = 8

        .segment "TAG"

        WIDGET  2, 0, entries, "FILEDLG", "DIRECTORY", "LISTBOX"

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
ok_text:        .byte "O~K~", 0
cancel_text:    .byte "Cancel", 0

        .segment "DATA"

dialog:     WINDOW_OF fd_class, 6, 2, 28, 20, 0, 0, WF_MOVE | WF_CLOSE
name_label: LABEL  2, 2, 5, name_text, name_input
name_input: INPUT_LINE 8, 2, 18, FD_NAME_MAX
files_label: LABEL 2, 4, 6, files_text, files
files:      LIST_BOX 2, 5, 22, 11, bar
bar:        SCROLL_BAR 24, 5, 1, 11
ok_button:  BUTTON 3, 17, 10, ok_text, CM_OK, BF_DEFAULT
cancel_button: BUTTON 15, 17, 10, cancel_text, CM_CANCEL, 0

; The views in the order they are put in: the tab order.
views:      .word name_label, name_input, files_label, files, bar
            .word ok_button, cancel_button
VIEWS = (* - views) / 2

new_list:   jmp     $0000               ; LISTBOX's LB_NEW_LIST, found each run
dir_read:   jmp     $0000               ; DIRECTORY's DIR_READ, found each time

        .segment "BSS"

ready:      .res 1              ; 1 once the dialog is put together
name:       .res 2              ; the caller's name
filter:     .res 1              ; FD_, the files listed
block:      .res 2              ; the directory, then the table of names
table:      .res 2              ; where the table starts in it
count:      .res 1              ; how many names
result:     .res 1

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
        lda     #CM_OK
        rts
@cancel:
        POP_SELF
        lda     #CM_CANCEL
        rts

; ------------------------------------------------------------------------
; Puts the dialog together: the list's and the bar's classes from their
; widgets each time (they may have been read again elsewhere while this
; widget waited unused in memory); its views put in the first time, the
; name's line current.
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
; FD_READ: reads a drive's directory for a program, as sdk/filedlg.inc
; says: DIRECTORY's DIR_READ, kept for programs built before it.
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
; Points dir_read at DIRECTORY's DIR_READ, found each time: the library
; may have been read again elsewhere while this widget waited unused.
; ------------------------------------------------------------------------
find_directory:
        lda     #<dir_name
        ldx     #>dir_name
        jsr     lib_find
        sta     r2
        stx     r2 + 1
        LIB_ENTRY dir_read, DIR_READ
        rts

; ------------------------------------------------------------------------
; Reads drive 8's directory for the dialog: the names of the type asked
; for, in a block of the system's; none when there is no room. The
; pointer is the hourglass meanwhile.
; ------------------------------------------------------------------------
read_files:
        jsr     find_directory
        lda     #POINTER_BUSY
        jsr     pointer_set
        lda     #DEVICE
        ldx     #OWNER_SYSTEM
        ldy     filter
        jsr     dir_read
        bcs     @none
        sta     block
        stx     block + 1
        sty     count
        lda     r1
        sta     table
        lda     r1 + 1
        sta     table + 1
@none:
        lda     #POINTER_ARROW
        jmp     pointer_set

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
; Gives the directory's block back, and empties the list.
; ------------------------------------------------------------------------
give_back:
        lda     #0
        sta     files + LB_COUNT
        sta     files + LB_COUNT + 1
        lda     block + 1
        beq     @done
        tax
        lda     block
        jsr     mem_dispose_block
@done:
        rts

; ------------------------------------------------------------------------
; The dialog's events: the list's, then the dialog's own. A file focused
; in the list puts its name in the line; one picked ends the dialog as OK
; does.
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
        jmp     (dialog_class + CLASS_HANDLE_EVENT)     ; the system's

; ------------------------------------------------------------------------
; Puts the focused file's name in the name's line, and draws the line.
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
