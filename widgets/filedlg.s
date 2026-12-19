; The file dialog widget, FILEDLG (docs/plan.md, "Widgets", "Step 7f"), as
; Turbo Vision's TFileDialog: what it is and how it is used is in
; sdk/filedlg.inc. It needs LISTBOX (and through it SCROLLBAR).
;
; The dialog is put together the first time it runs, and kept while the
; widget is in memory. Each run reads drive 8's directory ("$", as LOAD
; gives it: a line of BASIC a file) into a block of its own, ends each
; name where its closing quote was (its type's first letter after that),
; and lists the names of the type asked for, but for the system's own
; (EXTENSIONS); the block is given back when the dialog closes. FD_READ
; does the reading for others.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "request.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "scrollbar.inc"
        .include "listbox.inc"
        .include "filedlg.inc"

DEVICE          = 8
LISTING_SIZE    = 2048          ; the most of the directory read
FILES_MAX       = 128           ; the most files listed
BLOCK_SIZE      = LISTING_SIZE + 2 * FILES_MAX
at_zp           = r3            ; at, for (at_zp),y

        .segment "TAG"

        WIDGET  1, 0, entries, "FILEDLG", "LISTBOX"

        .segment "CODE"

entries:
        jmp     run
        jmp     read

        .segment "RODATA"

fd_class:
        .word   view_draw, fd_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown

list_name:      .byte "LISTBOX", 0
bar_name:       .byte "SCROLLBAR", 0
name_text:      .byte "~N~ame", 0
files_text:     .byte "~F~iles", 0
ok_text:        .byte "O~K~", 0
cancel_text:    .byte "Cancel", 0
dollar:         .byte "$"

; The system's own files, never listed: they are not for the user to
; open or write (the driver manager writes EXTENSIONS, step 7g).
hidden:         .byte "EXTENSIONS", 0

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

; The requests: open the directory, read it, close it.
open_rq:    REQUEST DEVICE, 0, IO_OPEN, dollar, 1, 0
read_rq:    REQUEST DEVICE, 0, IO_READ, 0, LISTING_SIZE, 0
close_rq:   REQUEST DEVICE, 0, IO_CLOSE, 0, 0, 0

new_list:   jmp     $0000               ; LISTBOX's LB_NEW_LIST, found each run

        .segment "BSS"

ready:      .res 1              ; 1 once the dialog is put together
name:       .res 2              ; the caller's name
filter:     .res 1              ; FD_, the files listed
block:      .res 2              ; the directory, then the table of names
table:      .res 2              ; where the table starts in it
count:      .res 1              ; how many names
at:         .res 2              ; parse's: where in the listing
ends:       .res 2              ; and its end
result:     .res 1
owner:      .res 1              ; whose the block is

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
        lda     #DEVICE
        ldx     #OWNER_SYSTEM
        jsr     read_directory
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
; says.
; ------------------------------------------------------------------------
read:
        sty     filter
        ldy     #0
        sty     count
        sty     block + 1
        jsr     read_directory
        lda     block + 1
        beq     @none
        lda     table
        sta     r1
        lda     table + 1
        sta     r1 + 1
        ldy     count
        lda     block
        ldx     block + 1
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Reads a drive's directory into a block; nothing listed when there is no
; room (block stays 0) or the drive does not answer.
;
; @param A  the drive
; @param X  the block's owner
; ------------------------------------------------------------------------
read_directory:
        sta     open_rq + RQ_DEVICE
        sta     read_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        stx     owner
        lda     #<BLOCK_SIZE
        ldx     #>BLOCK_SIZE
        ldy     owner
        jsr     mem_new_block
        bcs     @done
        sta     block
        stx     block + 1
        sta     read_rq + RQ_DATA
        stx     read_rq + RQ_DATA + 1
        jsr     table_at

        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_OK
        bne     @done
        lda     #<LISTING_SIZE
        sta     read_rq + RQ_LENGTH
        lda     #>LISTING_SIZE
        sta     read_rq + RQ_LENGTH + 1
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        pha
        lda     #<close_rq
        ldx     #>close_rq
        jsr     do_io
        pla
        cmp     #IO_END + 1
        bcs     @done
        jmp     parse
@done:
        rts

; ------------------------------------------------------------------------
; Goes through the listing read: past its load address and its first line
; (the disk's name), a file a line, its name in quotes and its type after
; it. Each name of the type asked for is ended where its closing quote
; was and put in the table.
; ------------------------------------------------------------------------
parse:
        lda     block
        clc
        adc     read_rq + RQ_ACTUAL
        sta     ends
        lda     block + 1
        adc     read_rq + RQ_ACTUAL + 1
        sta     ends + 1
        lda     block
        clc
        adc     #2
        sta     at
        lda     block + 1
        adc     #0
        sta     at + 1
        jsr     next_line               ; the disk's name, all of it
        bcs     @done
@header:
        jsr     find_char
        bcc     @header
@line:
        jsr     next_line
        bcs     @done
        jsr     file_name
        jmp     @line
@done:
        rts

; ------------------------------------------------------------------------
; Points table after the listing's room in the block.
; ------------------------------------------------------------------------
table_at:
        lda     block
        clc
        adc     #<LISTING_SIZE
        sta     table
        lda     block + 1
        adc     #>LISTING_SIZE
        sta     table + 1
        rts

; ------------------------------------------------------------------------
; Moves at to the next line's text, past the line it is at (its link and
; number, then its text up to its 0).
;
; @return C  set at the listing's end
; ------------------------------------------------------------------------
next_line:
        jsr     at_end
        bcs     @done
        ldy     #1
        lda     (at_zp),y               ; the link's high byte: 0 at the end
        beq     @end
        lda     #4
        jsr     move_at
        clc
@done:
        rts
@end:
        sec
        rts

; ------------------------------------------------------------------------
; Takes the name of the line at at, up to its 0, which at is left past.
; ------------------------------------------------------------------------
file_name:
        ; The opening quote, or none: the last line, BLOCKS FREE.
        jsr     find_char
        bcs     @done
        cmp     #'"'
        bne     file_name
        lda     at
        sta     r1
        lda     at + 1
        sta     r1 + 1

        ; The closing quote becomes the name's end.
@name:
        jsr     find_char
        bcs     @done
        cmp     #'"'
        bne     @name
        lda     #0
        jsr     put_before_at

        ; The type: its first letter after the spaces (and a splat's *),
        ; kept after the name's end.
@type:
        jsr     find_char
        bcs     @done
        cmp     #' ' + 1
        bcc     @type
        cmp     #'*'
        beq     @type
        ldy     #1
        sta     (r0),y                  ; r0: the name's end, put_before_at's
        jsr     wanted
        bne     @skip
        jsr     add_name
@skip:
        jsr     find_char
        bcc     @skip
@done:
        rts

; ------------------------------------------------------------------------
; Gives the character at at and moves past it.
;
; @return A  it; C set at the line's 0 (or the listing's end)
; ------------------------------------------------------------------------
find_char:
        jsr     at_end
        bcs     @done
        ldy     #0
        lda     (at_zp),y
        pha
        lda     #1
        jsr     move_at
        pla
        beq     @zero
        clc
        rts
@zero:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether a file's type is one listed.
;
; @param A  its type's first letter
; @return Z  set when it is
; ------------------------------------------------------------------------
wanted:
        ldx     filter
        beq     @all
        cmp     filter
        rts
@all:
        lda     #0
        rts

; ------------------------------------------------------------------------
; Puts the name at r1 in the table, if there is room and it is not one of
; the system's own.
; ------------------------------------------------------------------------
add_name:
        ldy     #0
@char:
        lda     (r1),y
        cmp     hidden,y
        bne     @shown
        iny
        cmp     #0
        bne     @char
        rts
@shown:
        lda     count
        cmp     #FILES_MAX
        bcs     @full
        asl     a
        tay
        lda     table
        sta     r0
        lda     table + 1
        sta     r0 + 1
        lda     r1
        sta     (r0),y
        iny
        lda     r1 + 1
        sta     (r0),y
        inc     count
@full:
        rts

; ------------------------------------------------------------------------
; Writes A at the byte just before at, and points r0 at it.
; ------------------------------------------------------------------------
put_before_at:
        pha
        lda     at
        sec
        sbc     #1
        sta     r0
        lda     at + 1
        sbc     #0
        sta     r0 + 1
        pla
        ldy     #0
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Moves at on by A bytes; at_zp follows it.
; ------------------------------------------------------------------------
move_at:
        clc
        adc     at
        sta     at
        bcc     at_to_zp
        inc     at + 1
        ; fall through

; ------------------------------------------------------------------------
; Copies at into at_zp, for (at_zp),y.
; ------------------------------------------------------------------------
at_to_zp:
        lda     at
        sta     at_zp
        lda     at + 1
        sta     at_zp + 1
        rts

; ------------------------------------------------------------------------
; Tells whether at is at the listing's end. Points at_zp at it.
;
; @return C  set when it is
; ------------------------------------------------------------------------
at_end:
        jsr     at_to_zp
        lda     at
        cmp     ends
        lda     at + 1
        sbc     ends + 1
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
        PUSH_SELF
        lda     #<name_input
        sta     self
        lda     #>name_input
        sta     self + 1
        jsr     draw_view
        POP_SELF
        rts
