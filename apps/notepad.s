; Notepad: the example application. One window with a memo (its text
; editor, memo.inc), and two menus. File: Open, Save and Save as read or
; write a SEQ file, asking for its name and drive in the file dialog
; (FILEDLG); Quit Notepad ends it. Edit: Cut, Copy and Paste, with the
; desktop's clipboard. Before the window closes or the system quits, it
; offers to save changes. A document FILER opens (document.inc) is read as
; File's Open reads one.
;
; quit has nothing to do: the system removes the window and frees its
; memory. The file's name is kept in the window's title.
;
; The text is in a handle that grows by GROW as it fills, so it takes
; only the memory it needs, and may move between events; it is locked
; while the memo draws or takes an event. The handle is not marked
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
                                ; (open_rq's, set_drive)
UNIT            = 2             ; the channel files go through

; Its own commands.
CM_OPEN         = CM_USER
CM_SAVE         = CM_USER + 1
CM_SAVE_AS      = CM_USER + 2
CM_NOTEPAD_QUIT = CM_USER + 3

        .include "memo.inc"

        .segment "TAG"

        APPLICATION 1, init, quit, "NOTEPAD", "FILEDLG", "SCROLLBAR"

        .segment "DATA"

window:     WINDOW_OF notepad_class, 2, 3, 36, 18, title, 5, WF_ALL, file_list, commands
memo:       VIEW   text_class, 1, 1, 33, 16, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_COMMAND | EV_BROADCAST, GF_GROW_SIZE
            .word  0, 0, 0, 0, 0, 0 ; no text yet
            .byte  0, 0
            .word  scroll
scroll:     SCROLL_BAR 34, 1, 1, 16, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
bar_name    = need_2           ; the tag's names

fd_run:     jmp     $0000           ; FILEDLG's FD_RUN and SCROLLBAR's SB_SET,
bar_set:    jmp     $0000           ; found at init

open_rq:    REQUEST DEVICE, UNIT, IO_OPEN, command, 0, 0
read_rq:    REQUEST DEVICE, UNIT, IO_READ, 0, 0, 0
write_rq:   REQUEST DEVICE, UNIT, IO_WRITE, 0, 0, 0
close_rq:   REQUEST DEVICE, UNIT, IO_CLOSE, 0, 0, 0

; The window's title: the file's name (named its length), or Untitled.
title:      .byte " Untitled", 0
            .res  NAME_MAX - 7
name        = title + 1         ; the name, ending in 0

block:      .word 0             ; the text's handle; high byte 0: none yet
held:       .byte 0             ; how many times hold has locked it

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
dialog_name     = need_1
write_prefix:   .byte "@0:"
suffix:         .byte ",S,"         ; then R or W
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

        .segment "BSS"

owner:      .res 1
document:   .res 1              ; init's: the drive of one to open, or 0
commands:   .res 32             ; the window's command set
named:      .res 1              ; the name's length; 0: none yet
missing:    .res 1              ; 1 when open_name found no such file
chosen:     .res FD_NAME_MAX + 1 ; the file dialog's
pages:      .res 1              ; grow_to's
needed:     .res 2              ; paste's: the text's length after it
command:    .res NAME_MAX + 7   ; the open command: "@0:", name, ",S,W"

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
        jmp     open_document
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
; ------------------------------------------------------------------------
text_event:
        lda     event + EVENT_TYPE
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
; Reads the open file into the memo, emptied first, growing the text as
; it comes.
;
; @return X  0 when all of it was read, else what to say, high byte (A low
;            byte): the text is then only a part of the file
; ------------------------------------------------------------------------
read_text:
        jsr     drop_text
@more:
        jsr     is_full
        bne     @room
        jsr     grow
        bcs     @full
@room:
        lda     memo + M_SIZE           ; as much as there is room for
        sec
        sbc     memo + M_LENGTH
        sta     read_rq + RQ_LENGTH
        lda     memo + M_SIZE + 1
        sbc     memo + M_LENGTH + 1
        sta     read_rq + RQ_LENGTH + 1
        jsr     hold
        lda     memo + M_TEXT
        clc
        adc     memo + M_LENGTH
        sta     read_rq + RQ_DATA
        lda     memo + M_TEXT + 1
        adc     memo + M_LENGTH + 1
        sta     read_rq + RQ_DATA + 1
        jsr     read_piece
        pha
        jsr     let_go
        pla
        cmp     #IO_END + 1
        bcs     @failed
        tax
        lda     memo + M_LENGTH
        adc     read_rq + RQ_ACTUAL     ; C clear
        sta     memo + M_LENGTH
        lda     memo + M_LENGTH + 1
        adc     read_rq + RQ_ACTUAL + 1
        sta     memo + M_LENGTH + 1
        txa
        beq     @more                   ; IO_OK
@all:
        ldx     #0
        rts

        ; No more room: a byte more tells whether the file ends here.
@full:
        lda     #1
        sta     read_rq + RQ_LENGTH
        lda     #0
        sta     read_rq + RQ_LENGTH + 1
        lda     #<chosen
        sta     read_rq + RQ_DATA
        lda     #>chosen
        sta     read_rq + RQ_DATA + 1
        jsr     read_piece
        cmp     #IO_END + 1
        bcs     @failed
        lda     read_rq + RQ_ACTUAL
        beq     @all
        lda     memo + M_SIZE + 1
        cmp     #>TEXT_SIZE
        lda     #<not_all
        ldx     #>not_all
        bcc     @done
        lda     #<too_long
        ldx     #>too_long
@done:
        rts
@failed:
        lda     #<not_read
        ldx     #>not_read
        rts

read_piece:
        lda     #<read_rq
        ldx     #>read_rq
        jmp     do_io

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
; address is pushed, for clear_event's rts to go to.
; ------------------------------------------------------------------------
notepad_handle_event:
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        beq     told
        cmp     #EV_COMMAND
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
; Ends Notepad: nothing to do.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; A broadcast to the window (self): CM_APP_OPEN with Notepad's owner brings
; it forward and opens the document, once the changes are saved or let go.
; ------------------------------------------------------------------------
told:
        lda     event + EVENT_COMMAND
        cmp     #CM_APP_OPEN
        bne     quit
        lda     event + EVENT_INFO
        cmp     owner
        bne     quit
        lda     event + EVENT_INFO + 1
        pha
        jsr     clear_event
        jsr     select
        lda     #CM_CLOSE
        jsr     notepad_valid
        pla
        bcs     quit
        ; fall through

; ------------------------------------------------------------------------
; Reads the document in doc_name into the memo.
;
; @param A  its drive
; ------------------------------------------------------------------------
open_document:
        jsr     set_drive
        ldx     #$FF
@char:
        inx
        lda     doc_name,x
        sta     name,x
        bne     @char
        stx     named
        .assert NAME_MAX = DOC_NAME_MAX, error
        beq     read_named              ; always

; ------------------------------------------------------------------------
; File, Quit Notepad.
; ------------------------------------------------------------------------
notepad_quit:
        ldy     owner
        jmp     app_quit

; ------------------------------------------------------------------------
; Tells whether the window may close or Notepad end, offering to save
; unsaved changes first.
;
; @param A  the command: CM_CLOSE, CM_QUIT, ...
; @return C  set when it may not
; ------------------------------------------------------------------------
notepad_valid:
        cmp     #CM_CLOSE
        beq     @ask
        cmp     #CM_QUIT
        bne     @may
@ask:
        lda     memo + M_CHANGED
        beq     @may
        lda     #<save_question
        sta     r1
        lda     #>save_question
        sta     r1 + 1
        lda     #MB_YES_NO_CANCEL | MB_CONFIRMATION
        jsr     message_box
        cmp     #CM_NO
        beq     @may
        cmp     #CM_YES
        bne     @may_not
        jsr     save_file
        lda     memo + M_CHANGED        ; still changed: not saved
        bne     @may_not
@may:
        clc
        rts
@may_not:
        sec
        rts

; ------------------------------------------------------------------------
; File, Open: asks for a name and reads that file into the memo, once the
; changes are saved or let go.
; ------------------------------------------------------------------------
open_file:
        lda     #CM_CLOSE
        jsr     notepad_valid
        bcs     @done
        lda     #<open_title
        ldx     #>open_title
        jsr     ask_name
        bcc     read_named
@done:
        rts

; ------------------------------------------------------------------------
; Reads the file named into the memo. One not read, or only in part, does
; not give the text its name: Save would write over it.
; ------------------------------------------------------------------------
read_named:
        ldx     #0
        lda     #'R'
        jsr     open_name
        bcs     @failed

        jsr     read_text
        pha
        txa
        pha
        jsr     close_file
        tsx
        lda     $0101,x                 ; read_text's X
        beq     @named
        jsr     no_name
@named:
        jsr     draw_window
        jsr     hold

        ; The memo reset onto the text read.
        lda     #<memo
        sta     target
        lda     #>memo
        sta     target + 1
        lda     #<memo_reset
        ldx     #>memo_reset
        jsr     target_call
        jsr     let_go
        jsr     arrow
        pla
        tax
        pla
        cpx     #0
        bne     @box
@done:
        rts
@failed:
        jsr     arrow
        jsr     no_name
        jsr     draw_window
        lda     #<not_read
        ldx     #>not_read
        ldy     missing
        beq     @box
        lda     #<not_found
        ldx     #>not_found
@box:
        jmp     error_box

; ------------------------------------------------------------------------
; File, Save: writes the memo to its file, asking for a name if none.
; ------------------------------------------------------------------------
save_file:
        lda     named
        bne     write_file
        ; fall through

; ------------------------------------------------------------------------
; File, Save as: asks for a name and writes the memo to that file.
; ------------------------------------------------------------------------
save_as:
        lda     #<save_as_title
        ldx     #>save_as_title
        jsr     ask_name
        bcs     done
        jsr     draw_window
        ; fall through

; ------------------------------------------------------------------------
; Writes the memo to the file named, replacing it ("@0:"); clears the
; changed flag on success.
; ------------------------------------------------------------------------
write_file:
        ldx     #0
@prefix:
        lda     write_prefix,x
        sta     command,x
        inx
        cpx     #3
        bcc     @prefix
        lda     #'W'
        jsr     open_name
        bcs     @failed

        lda     memo + M_LENGTH
        sta     write_rq + RQ_LENGTH
        lda     memo + M_LENGTH + 1
        sta     write_rq + RQ_LENGTH + 1
        jsr     hold
        lda     memo + M_TEXT
        sta     write_rq + RQ_DATA
        lda     memo + M_TEXT + 1
        sta     write_rq + RQ_DATA + 1
        lda     #<write_rq
        ldx     #>write_rq
        jsr     do_io
        pha
        jsr     let_go
        jsr     close_file
        pla
        bne     @failed
        lda     open_rq + RQ_DEVICE
        jsr     dos_status
        bcs     @failed
        lda     #0
        sta     memo + M_CHANGED
        jmp     arrow
@failed:
        lda     #<not_written
        ldx     #>not_written
        jmp     error_box
done:
        rts

; ------------------------------------------------------------------------
; Opens the file named: command gets the name, ",S," and the mode, after
; X characters; then checks the drive's status.
;
; @param A  the mode: 'R' or 'W'
; @param X  where the name goes in command
; @return C  set when it failed (the file is closed again; missing set
;            when the status was 62, FILE NOT FOUND)
; ------------------------------------------------------------------------
open_name:
        pha
        ldy     #0
@name:
        lda     name,y
        beq     @suffix
        sta     command,x
        inx
        iny
        bne     @name
@suffix:
        ldy     #0
@char:
        lda     suffix,y
        sta     command,x
        inx
        iny
        cpy     #3
        bcc     @char
        pla
        sta     command,x
        inx

        stx     open_rq + RQ_LENGTH     ; (its high byte stays 0)
        lda     #0
        sta     missing
        lda     #POINTER_BUSY
        jsr     pointer_set
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_OK
        bne     @failed
        lda     open_rq + RQ_DEVICE
        jsr     dos_status
        bcc     @done

        ldy     #0
        lda     (r1),y
        cmp     #'6'
        bne     @close
        iny
        lda     (r1),y
        cmp     #'2'
        bne     @close
        inc     missing
@close:
        jsr     close_file
@failed:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Shows the arrow pointer again.
; ------------------------------------------------------------------------
arrow:
        lda     #POINTER_ARROW
        jmp     pointer_set

; ------------------------------------------------------------------------
; Closes the file.
; ------------------------------------------------------------------------
close_file:
        lda     #<close_rq
        ldx     #>close_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Makes a drive the file's: the requests' device.
;
; @param A  the drive
; ------------------------------------------------------------------------
set_drive:
        sta     open_rq + RQ_DEVICE
        sta     read_rq + RQ_DEVICE
        sta     write_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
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
        lda     open_rq + RQ_DEVICE     ; the file's drive first
        sta     r2
        pla
        ldy     #FD_SEQ
        jsr     fd_run
        cmp     #CM_OK
        bne     @no
        lda     r2                      ; the drive chosen
        jsr     set_drive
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
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Draws the window again, its title with the name.
; ------------------------------------------------------------------------
draw_window:
        lda     #<window
        ldx     #>window
        jmp     draw_view_of

        .segment "RODATA"

; The File menu's commands, from CM_OPEN on (less 1, for rts).
routines:
        .word   open_file - 1, save_file - 1, save_as - 1, notepad_quit - 1
COMMANDS = (* - routines) / 2
        .assert CM_SAVE = CM_OPEN + 1 && CM_SAVE_AS = CM_OPEN + 2 && CM_NOTEPAD_QUIT = CM_OPEN + 3, error, "commands in the routines' order"
