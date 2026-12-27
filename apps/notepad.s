; Notepad: the example application. One window with a memo (its text
; editor, memo.inc), and two menus. File: Open, Save and Save as read or
; write a SEQ file, asking for its name and drive in the file dialog
; (FILEDLG); Quit Notepad ends it. Edit: Cut, Copy and Paste, with the
; desktop's clipboard. Before the window closes or the system quits, it
; offers to save changes. A document FILER opens (document.inc) is read as
; File's Open reads one.
;
; A file is read or written by the kernel (read_file, write_file): Notepad names the
; file and the text's memory in a file block, and the window is told when
; all of it is done (CM_IO_DONE), so the other applications go on
; meanwhile, and Notepad waits for nothing. Until then the title says
; what goes on, the text takes no changes, the File menu's commands are
; disabled and the window does not close; RUN/STOP stops a file that is
; being read. A save it offers before it closes or opens another file is
; begun as any, and what was asked for is done when the window hears that
; the text is saved (then). A box that says what went wrong, and what
; follows a save, wait until the window has the focus.
;
; quit has nothing to do: the system removes the window and frees its
; memory. The file's name is kept in the window's title.
;
; The text is in a handle that grows by GROW as it fills, so it takes
; only the memory it needs, and may move between events; it is locked
; while the memo draws or takes an event, and while a file is read into
; it or written from it. A file is read into a handle as large as the
; free memory allows, as it cannot grow meanwhile; what the text does
; not need is given back once it is read. The handle is not marked
; swappable: a text waiting in expansion memory with no room to come back
; would be lost.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "request.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "controls.inc"
        .include "filedlg.inc"
        .include "scrollbar.inc"
        .include "clipboard.inc"
        .include "document.inc"

TEXT_SIZE       = 3072          ; the most the memo holds, a multiple of GROW
GROW            = 256           ; the text's handle grows by this
NAME_MAX        = 16            ; a file name's characters
DEVICE          = 8             ; the drive at first; then the file's

; Its own commands.
CM_OPEN         = CM_USER
CM_SAVE         = CM_USER + 1
CM_SAVE_AS      = CM_USER + 2
CM_NOTEPAD_QUIT = CM_USER + 3
CM_DOCUMENT     = CM_USER + 4   ; not in a menu: the document kept is read

; Where those four are in a command set (file_commands).
FILE_BYTE       = CM_OPEN / 8
FILE_BITS       = %00001111 << (CM_OPEN & 7)
        .assert (CM_OPEN & 7) <= 4, error, "the File menu's commands in one byte of a set"
        .assert (CM_OPEN & 3) = 0, error, "file_commands adds the command with ORA"

        .include "memo.inc"

        .segment "TAG"

        APPLICATION 1, init, quit, "NOTEPAD", "FILEDLG", "SCROLLBAR"

        .segment "DATA"

window:     WINDOW_OF notepad_class, 2, 3, 36, 18, title, WF_ALL, file_list, commands
memo:       VIEW   text_class, 1, 1, 33, 16, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_COMMAND | EV_BROADCAST, GF_GROW_SIZE
            .word  0, 0, 0, 0, 0, 0 ; no text yet
            .byte  0, 0
            .word  scroll
scroll:     SCROLL_BAR 34, 1, 1, 16, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
bar_name    = need_2           ; the tag's names

fd_run:     jmp     $0000           ; FILEDLG's FD_RUN and SCROLLBAR's SB_SET,
bar_set:    jmp     $0000           ; found at init

; The file read or written: the kernel does all of it, and tells the
; window (read_file, write_file). Its drive is the last one a file was chosen on; the
; text's place and length, and whether to read or write, are set at start.
file:       FILE_BLOCK DEVICE, 'S', name, 0, 0, window

; The window's title: the file's name (named its length), or Untitled.
title:      .byte " Untitled", 0
            .res  NAME_MAX - 7
name        = title + 1         ; the name, ending in 0

block:      .word 0             ; the text's handle; high byte 0: none yet
held:       .byte 0             ; how many times hold has locked it
busy:       .byte 0             ; IO_READ or IO_WRITE while a file is read or
                                ; written
then:       .byte 0             ; the command the window gets once the text
                                ; is saved (ask); 0: none
saying:     .word 0             ; what a box is still to say (settle); high
                                ; byte 0: nothing

        .segment "RODATA"

notepad_class:
        .word   view_draw, notepad_handle_event, window_set_state
        .word   group_change_bounds, notepad_valid, view_shutdown
text_class:
        .word   draw_text, text_event, memo_set_state
        .word   view_change_bounds, view_valid, view_shutdown

file_list:  .byte 2
            .word file_menu, edit_menu
file_menu:  .word file_title
            .byte 5
            ITEM  CM_OPEN, 'o', open_text
            ITEM  CM_SAVE, 's', save_text
            ITEM  CM_SAVE_AS, 0, save_as_text
            SEPARATOR
            ITEM  CM_NOTEPAD_QUIT, 0, quit_text
edit_menu:  .word edit_title
            .byte COMMANDS_EDIT
            ITEM  CM_CUT, 'x', cut_text
            ITEM  CM_COPY, 'c', copy_text
            ITEM  CM_PASTE, 'v', paste_text
COMMANDS_EDIT = 3
        .assert CM_COPY = CM_CUT + 1 && CM_PASTE = CM_CUT + 2, error, "memo_set_state's order"

file_title:     .byte "File", 0
open_text:      .byte "Open...", 0
save_text:      .byte "Save", 0
save_as_text:   .byte "Save as...", 0
quit_text:      .byte "Quit Notepad", 0
edit_title:     .byte "Edit", 0
cut_text:       .byte "Cut", 0
copy_text:      .byte "Copy", 0
paste_text:     .byte "Paste", 0
open_title:     .byte " Open ", 0
save_as_title:  .byte " Save as ", 0
reading_title:  .byte " Reading...", 0
saving_title:   .byte " Saving...", 0
dialog_name     = need_1
save_question:  .byte "Save the changes?", 0
untitled:       .byte "Untitled", 0
no_memory:      .byte "There is not enough memory.", 0
not_all:        .byte "There is not enough memory", KEY_RETURN
                .byte "for the whole text.", 0
too_long:       .byte "The text is too long: only", KEY_RETURN
                .byte "its start was read.", 0
no_fit:         .byte "The text is too long to paste.", 0
not_read:       .byte "The file could not be read.", 0
not_found:      .byte "There is no file of that name.", 0
not_written:    .byte "The file could not be written.", 0
disk_full:      .byte "There is no room on the disk.", 0

        .segment "BSS"

owner:      .res 1
document:   .res 1              ; init's: the drive of one to open, or 0
commands:   .res 32             ; the window's command set
named:      .res 1              ; the name's length; 0: none yet
chosen:     .res FD_NAME_MAX + 1 ; the file dialog's; or the document's name
        .assert FD_NAME_MAX >= DOC_NAME_MAX, error
pages:      .res 1              ; grow_to's
needed:     .res 2              ; paste's: the text's length after it

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts Notepad: builds its window, finds the file dialog and opens the
; window, and the document it is started with.
;
; @param A  its owner
; @param X  the drive of a document, its name in doc_name; 0: none
; ------------------------------------------------------------------------
init:
        sta     owner
        stx     document

        ; The window, with the memo current.
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        lda     #<bar_name
        ldx     #>bar_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_CLASS scroll + V_CLASS, SCROLLBAR_CLASS
        WIDGET_ENTRY bar_set, SB_SET
        lda     #<memo
        ldx     #>memo
        jsr     put_in_self
        lda     #<scroll
        ldx     #>scroll
        jsr     put_in_self
        lda     #0
        jsr     select_next

        ; FILEDLG is loaded already, being named in the tag.
        lda     #<dialog_name
        ldx     #>dialog_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_ENTRY fd_run, FD_RUN
        lda     #<window
        ldx     #>window
        ldy     owner
        jsr     open_window
        lda     document
        beq     @none
        jsr     keep_document
        jmp     open_kept
@none:
        rts

; ------------------------------------------------------------------------
; Puts a view into self.
;
; @param A  the view, low byte (X high byte)
; ------------------------------------------------------------------------
put_in_self:
        sta     target
        stx     target + 1
        jmp     insert

; ------------------------------------------------------------------------
; The memo's draw, the text locked meanwhile.
; ------------------------------------------------------------------------
draw_text:
        jsr     hold
        jsr     draw_memo
        jmp     let_go

; ------------------------------------------------------------------------
; The memo's events, the text locked meanwhile, and the Edit menu's
; commands. After a press, the text is locked only while each step of the
; dragging is worked on. A character typed when
; the handle is full makes it grow first; without memory for that the
; character is refused, and a box says so. At TEXT_SIZE the memo refuses
; it by itself, and one that replaces what is selected needs no room.
;
; While a file is read or written the text stays as it is: only what the
; memo is told (the scroll bar, the focus) gets by.
; ------------------------------------------------------------------------
text_event:
        lda     event + EVENT_TYPE
        ldx     busy
        beq     @free
        cmp     #EV_BROADCAST
        beq     @pass
        rts
@free:
        cmp     #EV_COMMAND
        beq     edit_command
        cmp     #EV_KEY_DOWN
        bne     @pass
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @pass
        lda     event + EVENT_CODE
        cmp     #KEY_RETURN
        beq     @typed
        cmp     #' '
        bcc     @pass
        cmp     #127
        bcs     @pass
@typed:
        jsr     is_full
        bne     @pass
        jsr     load_fields
        jsr     selection
        bcc     @pass
        jsr     grow
        bcc     @pass
        lda     memo + M_SIZE + 1
        cmp     #>TEXT_SIZE
        beq     @pass
        lda     #<no_memory
        ldx     #>no_memory
        jsr     error_box
        jmp     clear_event
@pass:
        jsr     hold
        jsr     memo_handle_event
        jsr     let_go
        lda     pressed
        beq     no_drag
        dec     pressed                 ; 1 to 0
        ; fall through

; ------------------------------------------------------------------------
; Has the memo follow the mouse until the button is let go. Of moves
; waiting in a row only the last counts, so a slow redraw does not fall
; behind.
; ------------------------------------------------------------------------
drag:
        jsr     get_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_UP
        beq     @up
        and     #EV_MOUSE_MOVE | EV_MOUSE_AUTO
        beq     drag
        jsr     queue_peek
        bcs     @last
        and     #EV_MOUSE_MOVE | EV_MOUSE_AUTO
        bne     drag
@last:
        jsr     hold
        jsr     memo_drag
        jsr     let_go
        jmp     drag
@up:
        jmp     clear_event
no_drag:
        rts

; ------------------------------------------------------------------------
; The Edit menu's commands.
; ------------------------------------------------------------------------
edit_command:
        lda     event + EVENT_COMMAND
        cmp     #CM_COPY
        beq     copy
        cmp     #CM_PASTE
        beq     paste
        cmp     #CM_CUT
        bne     no_drag
        jsr     copy
        bcs     no_drag
        jsr     hold
        jsr     memo_delete
        jmp     let_go

; ------------------------------------------------------------------------
; Edit, Copy: what is selected, to the clipboard.
;
; @return C  set when nothing is, or there was no room (a box said so)
; ------------------------------------------------------------------------
copy:
        jsr     load_fields
        jsr     selection
        bcs     no_drag
        lda     #0                      ; nothing of its own
        sta     r0
        sta     r0 + 1
        ldx     #to - text
        ldy     #from - text
        jsr     difference
        lda     span
        ldx     span + 1
        ldy     #CLIP_TEXT
        jsr     clip_new
        bcs     no_room
        adc     #CL_DATA                ; C clear
        sta     clip_data
        txa
        adc     #0
        sta     clip_data + 1
        jsr     hold
        jsr     memo_copy
        jsr     let_go
        jsr     clip_done
        jsr     update_commands         ; Paste
        jsr     clear_event
        clc
        rts

; ------------------------------------------------------------------------
; Says why the clipboard cannot be used (refuse: A/X the text), and takes
; the event.
;
; @return C  set
; ------------------------------------------------------------------------
no_room:
        lda     #<no_memory
        ldx     #>no_memory
refuse:
        jsr     error_box
        jsr     clear_event
        sec
        rts

; ------------------------------------------------------------------------
; Edit, Paste: the clipboard's text, in the place of what is selected; all
; of it or, when it does not fit, nothing.
; ------------------------------------------------------------------------
paste:
        lda     clip_type
        cmp     #CLIP_TEXT
        bne     no_drag
        jsr     clip_open
        bcs     no_room
        sta     r0
        stx     r0 + 1
        adc     #CL_DATA                ; C clear
        sta     clip_data
        txa
        adc     #0
        sta     clip_data + 1
        ldy     #CL_LENGTH
        lda     (r0),y
        sta     gap
        iny
        lda     (r0),y
        sta     gap + 1

        ; How long the text gets: gap more, what is selected less.
        jsr     load_fields
        jsr     selection
        ldx     #to - text
        ldy     #from - text
        jsr     difference
        lda     length
        sec
        sbc     span
        tax
        lda     length + 1
        sbc     span + 1
        tay
        txa
        clc
        adc     gap
        sta     needed
        tya
        adc     gap + 1
        sta     needed + 1
        lda     #<TEXT_SIZE
        cmp     needed
        lda     #>TEXT_SIZE
        sbc     needed + 1
        lda     #<no_fit
        ldx     #>no_fit
        bcc     @refuse

        lda     needed                  ; in pages, rounded up
        cmp     #1                      ; C set when not 0
        lda     needed + 1
        adc     #0
        cmp     memo + M_SIZE + 1
        bcc     @room
        beq     @room
        tax
        jsr     grow_to
        lda     #<no_memory
        ldx     #>no_memory
        bcs     @refuse
@room:
        jsr     hold
        jsr     memo_paste
        jsr     let_go
        jmp     clip_close

@refuse:
        pha
        txa
        pha
        jsr     clip_close              ; no box while it is open
        pla
        tax
        pla
        jmp     refuse

; ------------------------------------------------------------------------
; Locks the text and gives the memo its address; let_go unlocks it once
; it was called as often as hold (the memo draws while it takes an event).
; They change r0 to r3.
; ------------------------------------------------------------------------
hold:
        inc     held
        ldx     block + 1
        beq     @none
        lda     block
        jsr     mem_lock
        sta     memo + M_TEXT
        stx     memo + M_TEXT + 1
@none:
        rts

let_go:
        dec     held
        bne     @held
        ldx     block + 1
        beq     @held
        lda     block
        jmp     mem_unlock
@held:
        rts

; ------------------------------------------------------------------------
; @return Z  set when the text fills its handle
; ------------------------------------------------------------------------
is_full:
        lda     memo + M_LENGTH
        cmp     memo + M_SIZE
        bne     @done
        lda     memo + M_LENGTH + 1
        cmp     memo + M_SIZE + 1
@done:
        rts

; ------------------------------------------------------------------------
; Makes the text's handle GROW larger, or (grow_to) X pages large, or takes
; one. The text must not be held: it may move.
;
; @return C  set when there is no memory, or it is TEXT_SIZE already; the
;            text is as it was
; ------------------------------------------------------------------------
grow:
        .assert GROW = 256 && <TEXT_SIZE = 0, error, "grow counts in pages"
        ldx     memo + M_SIZE + 1
        cpx     #>TEXT_SIZE
        bcs     grow_done
        inx                             ; the size: X pages
grow_to:
        stx     pages
        lda     block + 1
        beq     @new
        sta     r1 + 1
        lda     block
        sta     r1
        lda     #0
        jsr     mem_set_size
        bcs     grow_done
        bcc     @grown                  ; always
@new:
        ldy     owner                   ; A 0
        jsr     mem_new_handle
        bcs     grow_done
        sta     block
        stx     block + 1
@grown:
        lda     pages
        sta     memo + M_SIZE + 1
        clc
grow_done:
        rts

; ------------------------------------------------------------------------
; Gives the text's memory back: the memo is empty.
; ------------------------------------------------------------------------
drop_text:
        ldx     block + 1
        beq     @none
        lda     block
        jsr     mem_dispose_handle
@none:
        lda     #0
        sta     block + 1
        ldx     #M_LEFT - M_SIZE        ; its size, length, cursor and what
@field:                                 ; it shows
        sta     memo + M_SIZE,x
        dex
        bpl     @field
        rts

; ------------------------------------------------------------------------
; Takes the text's name away: the title says Untitled, and Save asks for
; a name.
; ------------------------------------------------------------------------
no_name:
        ldx     #$FF
@char:
        inx
        lda     untitled,x
        sta     name,x
        bne     @char
        sta     named
        rts

; ------------------------------------------------------------------------
; The window's events, then the File menu's commands: the routine's
; address is pushed, for clear_event's rts to go to. They do nothing while
; a file is read or written. What waited for the window's focus comes
; first (settle), in the event's place. RUN/STOP stops a file that is
; being read.
; ------------------------------------------------------------------------
notepad_handle_event:
        jsr     settle
        bcs     quit
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        beq     told
        cmp     #EV_KEY_DOWN
        beq     key
        cmp     #EV_COMMAND
        bne     quit
        lda     busy
        bne     quit
        lda     event + EVENT_COMMAND
        sec
        sbc     #CM_OPEN
        cmp     #COMMANDS
        bcs     quit
        asl
        tax
        lda     routines + 1,x
        pha
        lda     routines,x
        pha
        jmp     clear_event

; ------------------------------------------------------------------------
; A key the text did not take. RUN/STOP while a file is read cancels it:
; the window is not told of it any more, nothing of the file is kept, the
; text has no name, and nothing is said. A file that is written is not
; stopped: its start would be on the disk in the old file's place.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_CODE
        cmp     #KEY_STOP
        bne     quit
        lda     busy
        cmp     #IO_READ
        bne     quit
        jsr     clear_event
        lda     #<file
        ldx     #>file
        jsr     io_cancel
        jsr     let_go
        jsr     drop_text               ; (A 0)
        sta     busy
        tax                             ; nothing to say
        jmp     unread

; ------------------------------------------------------------------------
; Ends Notepad: nothing to do.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; A broadcast to the window (self). CM_IO_DONE: the file is read or
; written (io_done). CM_APP_OPEN with Notepad's owner brings it forward
; and opens the document, once the changes are saved or let go; while a
; file is read or written it is only brought forward (ask). The
; document's name is kept, as doc_name is another's after this, and the
; text may first be saved.
; ------------------------------------------------------------------------
told:
        lda     event + EVENT_COMMAND
        cmp     #CM_IO_DONE
        beq     io_done
        cmp     #CM_APP_OPEN
        bne     quit
        lda     event + EVENT_INFO
        cmp     owner
        bne     quit
        lda     event + EVENT_INFO + 1
        sta     document
        jsr     clear_event
        jsr     select
        lda     #CM_DOCUMENT
        jsr     ask
        php
        jsr     keep_document           ; after ask, whose dialog has chosen too
        plp
        bcs     quit
        ; fall through

; ------------------------------------------------------------------------
; CM_DOCUMENT: reads the document kept (keep_document; its drive in
; document) into the memo.
; ------------------------------------------------------------------------
open_kept:
        lda     document
        jsr     take_chosen
        ; fall through

; ------------------------------------------------------------------------
; Reads the file named into the memo (start; read has the rest). The
; text's handle cannot grow while the drive fills it, so it is made as
; large as the memory that is free now allows, up to TEXT_SIZE; room is
; made only for its first page.
; ------------------------------------------------------------------------
read_named:
        jsr     drop_text
        jsr     mem_largest             ; X: the pages to be had as it is
        cpx     #>TEXT_SIZE
        bcc     @pages
        ldx     #>TEXT_SIZE
@pages:
        txa
        bne     @take
        inx                             ; a page at least
@take:
        jsr     grow_to
        bcc     @room
        ldx     pages
        dex
        bne     @take
        lda     #<no_memory
        ldx     #>no_memory
        bne     unread                  ; always
@room:
        lda     #0                      ; as much as the handle holds
        sta     file + RQ_LENGTH
        lda     memo + M_SIZE + 1
        sta     file + RQ_LENGTH + 1
        lda     #IO_READ
        jmp     start

; ------------------------------------------------------------------------
; CM_IO_DONE: the file is read or written, or could not be. The text is
; let go, and read or written looks at what came of it.
; ------------------------------------------------------------------------
io_done:
        lda     busy
        beq     quit                    ; none was begun
        jsr     clear_event
        jsr     let_go
        ldx     busy
        lda     #0
        sta     busy
        cpx     #IO_WRITE
        beq     written
        ; fall through

; ------------------------------------------------------------------------
; A file was read: the text is as long as what came, and its handle only
; as large as that needs. One not read, or only in part, does not give
; the text its name (Save would write over it), and a box says why. The
; window gets its title and commands back, and the memo starts on the
; text.
;
; unread: no file was read; A/X what to say (X 0: nothing).
; ------------------------------------------------------------------------
read:
        lda     file + RQ_ACTUAL
        sta     memo + M_LENGTH
        cmp     #1                      ; C set when not 0
        lda     file + RQ_ACTUAL + 1
        sta     memo + M_LENGTH + 1
        adc     #0                      ; its pages, rounded up
        bne     @pages
        lda     #1                      ; a page at least
@pages:
        tax
        jsr     grow_to                 ; no larger: that does not fail

        ; What came of it: all of the file (nothing to say), none, its
        ; start, or something went wrong.
        ldx     #0
        ldy     file + RQ_ERROR
        beq     show
        lda     #<not_found
        ldx     #>not_found
        cpy     #IO_NO_FILE
        beq     unread
        lda     #<not_read
        ldx     #>not_read
        cpy     #IO_TOO_LONG
        bne     unread
        lda     #<not_all               ; the handle is full, and the file
        ldx     #>not_all               ; goes on
        ldy     memo + M_SIZE + 1
        cpy     #>TEXT_SIZE
        bcc     unread
        lda     #<too_long
        ldx     #>too_long
unread:
        pha
        txa
        pha
        jsr     no_name
        pla
        tax
        pla
show:
        pha
        txa
        pha
        jsr     own_title
        jsr     reset_memo
        jmp     say

; ------------------------------------------------------------------------
; A file was written: the text is no longer changed, or a box says that it
; could not be, or that the disk has no room for it (IO_FULL: nothing of
; it was written, and a file of that name is as it was), and what was to
; follow the save does not. The window gets its title and commands back.
; ------------------------------------------------------------------------
written:
        lda     file + RQ_ERROR
        bne     @failed
        sta     memo + M_CHANGED        ; A 0
        tax
        beq     @show                   ; always
@failed:
        ldx     #0
        stx     then
        cmp     #IO_FULL
        beq     @full
        lda     #<not_written
        ldx     #>not_written
        bne     @show                   ; always: not in page 0
@full:
        lda     #<disk_full
        ldx     #>disk_full
@show:
        pha
        txa
        pha
        jsr     own_title
        ; fall through

; Has a box say what is on the stack (the text's high byte, 0 for nothing,
; above its low byte) when the window has the focus (settle). What was
; still to be said of a file before is not said any more.
say:
        pla
        sta     saying + 1
        pla
        sta     saying
        ; fall through

; ------------------------------------------------------------------------
; Does what waits for the window to have the focus, when it has: the File
; menu's commands are enabled if they are not, the box that is still to
; be shown is shown, or the window gets the command that waited for the
; text to be saved (then): it closes, Notepad ends, or another file is
; opened. The window is told that its file is done wherever events are
; waited for, which may be in a dialog: another application's, deep in
; the stack, or the system's, over this window. A box cannot be opened
; there, as the desktop has one message box, and the commands in force
; there are put back as they were when the dialog ends. With the focus no
; dialog is open. Nothing is done while a file is read or written: the
; commands stay off, and a box of the file before waits, until say puts
; the next in its place.
;
; @return C  set when a box was shown, or the command given: the event
;            is no longer looked at
; ------------------------------------------------------------------------
settle:
        lda     busy
        bne     settled
        lda     window + V_STATE
        and     #SF_FOCUSED
        beq     settled
        lda     #CM_OPEN
        jsr     command_enabled
        bcs     @box
        jsr     file_commands           ; (C clear: enabled)
@box:
        ldx     saying + 1
        beq     @then
        lda     #0
        sta     saying + 1
        lda     saying
        jmp     error_box               ; (C set)
@then:
        ldx     then
        beq     settled
        lda     #0
        sta     then
        lda     #<window                ; CM_CLOSE says which
        sta     r1
        lda     #>window
        sta     r1 + 1
        lda     #EV_COMMAND
        jsr     send_message
        sec
        rts
settled:
        clc
        rts

; ------------------------------------------------------------------------
; File, Quit Notepad.
; ------------------------------------------------------------------------
notepad_quit:
        ldy     owner
        jmp     app_quit

; ------------------------------------------------------------------------
; Tells whether the window may close or Notepad end, offering to save
; unsaved changes first (ask). Neither may be while a file is read or
; written.
;
; @param A  the command: CM_CLOSE, CM_QUIT, ...
; @return C  set when it may not
; ------------------------------------------------------------------------
notepad_valid:
        cmp     #CM_CLOSE
        beq     ask
        cmp     #CM_QUIT
        bne     may
        lda     #CM_NOTEPAD_QUIT
        ; fall through

; ------------------------------------------------------------------------
; Tells whether the text may go, offering to save unsaved changes first.
; A save is begun as any, and is not waited for: the answer is no for
; now, and the window gets the command again once the text is saved
; (then, settle), when the answer is yes.
;
; @param A  the command to give the window then: what was asked for
; @return C  set when the text may not go (yet)
; ------------------------------------------------------------------------
ask:
        ldx     busy
        bne     may_not
        ldx     memo + M_CHANGED
        beq     may
        pha
        lda     #<save_question
        sta     r1
        lda     #>save_question
        sta     r1 + 1
        lda     #MB_YES_NO_CANCEL | MB_CONFIRMATION
        jsr     message_box
        tax
        pla
        cpx     #CM_NO
        beq     may
        cpx     #CM_YES
        bne     may_not
        pha
        jsr     save_file
        pla
        ldx     busy
        beq     may_not                 ; no name was given: nothing is saved
        sta     then
may_not:
        sec
        rts
may:
        clc
        rts

; ------------------------------------------------------------------------
; File, Open: asks for a name and reads that file into the memo, once the
; changes are saved or let go.
; ------------------------------------------------------------------------
open_file:
        lda     #CM_OPEN
        jsr     ask
        bcs     may_not
        lda     #<open_title
        ldx     #>open_title
        jsr     ask_name
        bcs     may_not
        jmp     read_named

; ------------------------------------------------------------------------
; File, Save: writes the memo to its file, asking for a name if none.
; ------------------------------------------------------------------------
save_file:
        lda     named
        bne     write_text
        ; fall through

; ------------------------------------------------------------------------
; File, Save as: asks for a name and writes the memo to that file.
; ------------------------------------------------------------------------
save_as:
        lda     #<save_as_title
        ldx     #>save_as_title
        jsr     ask_name
        bcs     may_not
        ; fall through

; ------------------------------------------------------------------------
; Writes the memo to the file named, in the place of one of that name
; (start; written has the rest).
; ------------------------------------------------------------------------
write_text:
        lda     memo + M_LENGTH
        sta     file + RQ_LENGTH
        lda     memo + M_LENGTH + 1
        sta     file + RQ_LENGTH + 1
        lda     #IO_WRITE
        ; fall through

; ------------------------------------------------------------------------
; Begins reading or writing the file named: the kernel does all of it
; (read_file, write_file), with the text held until the window is told (CM_IO_DONE:
; io_done). Until then its title says what goes on and the File menu's
; commands are disabled.
;
; @param A  IO_READ or IO_WRITE; the length is set
; ------------------------------------------------------------------------
start:
        sta     busy
        jsr     hold
        lda     memo + M_TEXT
        sta     file + RQ_DATA
        lda     memo + M_TEXT + 1
        sta     file + RQ_DATA + 1
        lda     #<file
        ldx     #>file
        ldy     busy
        cpy     #IO_READ
        bne     @write
        jsr     read_file
        lda     #<reading_title
        ldx     #>reading_title
        bne     @begun                  ; always: not in page 0
@write:
        jsr     write_file
        lda     #<saving_title
        ldx     #>saving_title
@begun:
        ldy     file + RQ_DONE          ; done already (a RAM disk): the
        bne     @done                   ; window is told before it shows
        sec
        jmp     retitle
@done:
        rts

; ------------------------------------------------------------------------
; Gives the window its own title back, with the File menu's commands; or
; (retitle) the title A/X, with them enabled when C is clear and disabled
; when it is set. The window is drawn again.
; ------------------------------------------------------------------------
own_title:
        lda     #<title
        ldx     #>title
        clc
retitle:
        sta     window + W_TITLE
        stx     window + W_TITLE + 1
        jsr     file_commands
        ; fall through

; ------------------------------------------------------------------------
; Draws the window again, its title with the name.
; ------------------------------------------------------------------------
draw_window:
        lda     #<window
        ldx     #>window
        jmp     draw_view_of

; ------------------------------------------------------------------------
; Enables the File menu's commands, or disables them. The set in force is
; the window's only while it is selected (its commands are then changed
; as any are); else its own waits in commands. Selected under a dialog,
; what is enabled does not last: settle does it again.
;
; @param C  set to disable them
; ------------------------------------------------------------------------
file_commands:
        lda     window + V_STATE
        and     #SF_SELECTED
        bne     @in_force
        lda     commands + FILE_BYTE
        ora     #FILE_BITS
        bcc     @store
        eor     #FILE_BITS
@store:
        sta     commands + FILE_BYTE
        rts
@in_force:
        ldx     #FILE_COMMANDS - 1
@each:
        php
        txa
        pha
        ora     #CM_OPEN                ; (keeps C)
        jsr     set_command
        pla
        tax
        plp
        dex
        bpl     @each
        rts

; ------------------------------------------------------------------------
; Starts the memo on the text there is now: cursor and view at its start,
; nothing changed.
; ------------------------------------------------------------------------
reset_memo:
        jsr     hold
        lda     #<memo
        sta     target
        lda     #>memo
        sta     target + 1
        lda     #<memo_reset
        ldx     #>memo_reset
        jsr     target_call
        jmp     let_go

; ------------------------------------------------------------------------
; Keeps the name of the document to open: doc_name is another's once the
; event is done.
; ------------------------------------------------------------------------
keep_document:
        ldx     #DOC_NAME_MAX
@char:
        lda     doc_name,x
        sta     chosen,x
        dex
        bpl     @char
        rts

; ------------------------------------------------------------------------
; Asks for a file name in the file dialog, starting from the current one
; and listing SEQ files.
;
; @param A  the dialog's title, low byte (X high byte)
; @return C  set when it was cancelled
; ------------------------------------------------------------------------
ask_name:
        pha
        ldy     #0
        lda     named                   ; not X: the title's high byte
        beq     @empty
@copy:
        lda     name,y
        sta     chosen,y
        beq     @run
        iny
        bne     @copy
@empty:
        sty     chosen
@run:
        lda     #<chosen
        sta     r1
        lda     #>chosen
        sta     r1 + 1
        lda     file + RQ_DEVICE        ; the file's drive first
        sta     r2
        pla
        ldy     #FD_SEQ
        jsr     fd_run
        cmp     #CM_OK
        bne     not_chosen
        lda     r2                      ; the drive chosen
        ; fall through

; Makes the name in chosen the text's, and a drive the file's.
;
; @param A  the drive
; @return C  clear
take_chosen:
        sta     file + RQ_DEVICE
        ldx     #0
@name:
        lda     chosen,x
        sta     name,x
        beq     @done
        inx
        cpx     #NAME_MAX
        bcc     @name
        lda     #0
        sta     name,x
@done:
        stx     named
        clc
        rts
not_chosen:
        sec
        rts

        .segment "RODATA"

; The File menu's commands, from CM_OPEN on (less 1, for rts).
routines:
        .word   open_file - 1, save_file - 1, save_as - 1, notepad_quit - 1
        .word   open_kept - 1
COMMANDS = (* - routines) / 2
FILE_COMMANDS = 4               ; those in the File menu (file_commands)
        .assert CM_SAVE = CM_OPEN + 1 && CM_SAVE_AS = CM_OPEN + 2 && CM_NOTEPAD_QUIT = CM_OPEN + 3, error, "commands in the routines' order"
        .assert CM_DOCUMENT = CM_OPEN + 4, error, "commands in the routines' order"
