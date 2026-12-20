; Notepad (docs/plan.md, "Step 7e"): the example application. One window
; with a memo in it, and a File menu: Open, Save and Save as ask for a
; file name in the file dialog (the widget FILEDLG, step 7f) and read or
; write that SEQ file on drive 8;
; Quit Notepad ends it (app_quit). Before its window closes, or the
; system's Quit ends it, it asks whether unsaved changes should be saved.
;
; It is started from the shell (app.s's app_start): init gets
; its owner and opens the window; quit has nothing left to do, as the
; system takes the window off and gives its memory back.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "request.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "controls.inc"
        .include "filedlg.inc"
        .include "scrollbar.inc"

TEXT_SIZE       = 3072          ; the most the memo holds
NAME_MAX        = 16            ; a file name's characters
DEVICE          = 8
UNIT            = 2             ; the channel files go through

; Its own commands.
CM_OPEN         = CM_USER
CM_SAVE         = CM_USER + 1
CM_SAVE_AS      = CM_USER + 2
CM_NOTEPAD_QUIT = CM_USER + 3

        .segment "TAG"

        APPLICATION 1, init, quit, "NOTEPAD", "FILEDLG", "SCROLLBAR"

        .segment "DATA"

window:     WINDOW_OF notepad_class, 2, 3, 36, 18, title, 5, WF_ALL, file_list, commands
memo:       VIEW   memo_class, 1, 1, 33, 16, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_BROADCAST, GF_GROW_SIZE
            .word  text, TEXT_SIZE, 0, 0, 0
            .byte  0, 0
            .word  bar
bar:        SCROLL_BAR 34, 1, 1, 16, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
bar_name    = need_2           ; the tag's names

fd_run:     jmp     $0000           ; FILEDLG's FD_RUN, found at init

; The requests: open, read, write and close a file.
open_rq:    REQUEST DEVICE, UNIT, IO_OPEN, command, 0, 0
read_rq:    REQUEST DEVICE, UNIT, IO_READ, text, TEXT_SIZE, 0
write_rq:   REQUEST DEVICE, UNIT, IO_WRITE, text, 0, 0
close_rq:   REQUEST DEVICE, UNIT, IO_CLOSE, 0, 0, 0

; The window's title: the file's name, or Untitled.
title:      .byte " Untitled", 0
            .res  NAME_MAX - 7

        .segment "RODATA"

notepad_class:
        .word   view_draw, notepad_handle_event, window_set_state
        .word   group_change_bounds, notepad_valid, view_shutdown

file_list:  .byte 1
            .word file_menu
file_menu:  .word file_title
            .byte 5
            ITEM  CM_OPEN, 'o', open_text
            ITEM  CM_SAVE, 's', save_text
            ITEM  CM_SAVE_AS, 0, save_as_text
            SEPARATOR
            ITEM  CM_NOTEPAD_QUIT, 0, quit_text

file_title:     .byte "File", 0
open_text:      .byte "Open...", 0
save_text:      .byte "Save", 0
save_as_text:   .byte "Save as...", 0
quit_text:      .byte "Quit Notepad", 0
open_title:     .byte " Open ", 0
save_as_title:  .byte " Save as ", 0
dialog_name     = need_1
read_suffix:    .byte ",S,R"
write_prefix:   .byte "@0:"
write_suffix:   .byte ",S,W"
save_question:  .byte "Save the changes?", 0
not_read:       .byte "The file could not be read.", 0
not_found:      .byte "There is no file of that name.", 0
not_written:    .byte "The file could not be written.", 0

        .segment "BSS"

owner:      .res 1              ; init's: the owner the system gave
commands:   .res 32             ; the window's command set
name:       .res NAME_MAX       ; the file's name; name_length 0: none yet
name_length: .res 1
missing:    .res 1              ; 1 when open_command found no such file
chosen:     .res FD_NAME_MAX + 1 ; the file dialog's
command:    .res NAME_MAX + 8   ; what is opened: "@0:", the name, ",S,W"
text:       .res TEXT_SIZE

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts Notepad: finds the file dialog, puts its window together and
; opens it.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        lda     #0
        sta     name_length

        ; The window, with the memo current.
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        lda     #<bar_name
        ldx     #>bar_name
        jsr     widget_find
        WIDGET_CLASS bar + V_CLASS, SCROLLBAR_CLASS
        lda     #<memo
        ldx     #>memo
        jsr     put_in_self
        lda     #<bar
        ldx     #>bar
        jsr     put_in_self
        lda     #0
        jsr     select_next

        ; The file dialog's entry (the system read FILEDLG for its tag).
        lda     #<dialog_name
        ldx     #>dialog_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_ENTRY fd_run, FD_RUN
        lda     #<window
        ldx     #>window
        ldy     owner
        jmp     open_window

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
; Ends Notepad: nothing to do, the system takes its window and memory.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; The window's events: the window's own, then the File menu's commands.
; ------------------------------------------------------------------------
notepad_handle_event:
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_OPEN
        beq     @open
        cmp     #CM_SAVE
        beq     @save
        cmp     #CM_SAVE_AS
        beq     @save_as
        cmp     #CM_NOTEPAD_QUIT
        beq     @quit
@done:
        rts

@open:
        jsr     clear_event
        jmp     open_file
@save:
        jsr     clear_event
        jmp     save_file
@save_as:
        jsr     clear_event
        jmp     save_as
@quit:
        jsr     clear_event
        ldy     owner
        jmp     app_quit

; ------------------------------------------------------------------------
; Tells whether the window may close or Notepad end: with unsaved
; changes, it asks whether to save them first.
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
; File, Open: asks for a name and reads that file into the memo.
; ------------------------------------------------------------------------
open_file:
        lda     #<open_title
        ldx     #>open_title
        jsr     ask_name
        bcs     @done
        ldx     #0
        jsr     put_name
        ldy     #0
@suffix:
        lda     read_suffix,y
        sta     command,x
        inx
        iny
        cpy     #4
        bcc     @suffix
        jsr     open_command
        bcs     @failed

        ; As much as the memo holds; the rest is left out.
        lda     #<TEXT_SIZE
        sta     read_rq + RQ_LENGTH
        lda     #>TEXT_SIZE
        sta     read_rq + RQ_LENGTH + 1
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        pha
        jsr     close_file
        pla
        cmp     #IO_END + 1
        bcs     @failed
        lda     read_rq + RQ_ACTUAL
        sta     memo + M_LENGTH
        lda     read_rq + RQ_ACTUAL + 1
        sta     memo + M_LENGTH + 1
        jsr     show_name
        jsr     reset_memo
        jmp     arrow
@failed:
        lda     missing
        bne     @missing
        lda     #<not_read
        ldx     #>not_read
        jmp     error_box
@missing:
        lda     #<not_found
        ldx     #>not_found
        jmp     error_box
@done:
        rts

; ------------------------------------------------------------------------
; File, Save: writes the memo to its file, or asks for a name first if
; it has none.
; ------------------------------------------------------------------------
save_file:
        lda     name_length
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
        jsr     show_name
        ; fall through

; ------------------------------------------------------------------------
; Writes the memo to the file named, replacing it ("@0:"); the changes
; are saved once that worked.
; ------------------------------------------------------------------------
write_file:
        ldx     #0
@prefix:
        lda     write_prefix,x
        sta     command,x
        inx
        cpx     #3
        bcc     @prefix
        jsr     put_name
        ldy     #0
@suffix:
        lda     write_suffix,y
        sta     command,x
        inx
        iny
        cpy     #4
        bcc     @suffix
        jsr     open_command
        bcs     @failed

        lda     memo + M_LENGTH
        sta     write_rq + RQ_LENGTH
        lda     memo + M_LENGTH + 1
        sta     write_rq + RQ_LENGTH + 1
        lda     #<write_rq
        ldx     #>write_rq
        jsr     do_io
        pha
        jsr     close_file
        pla
        bne     @failed
        lda     #DEVICE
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
; Copies the name into command, from X on.
;
; @param X  where in command
; @return X  past the name
; ------------------------------------------------------------------------
put_name:
        ldy     #0
@char:
        cpy     name_length
        beq     @done
        lda     name,y
        sta     command,x
        inx
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Opens the file as command says (its length in X), and asks the drive
; whether it could.
;
; @return C  set when it could not (the file is closed again)
; ------------------------------------------------------------------------
open_command:
        stx     open_rq + RQ_LENGTH
        lda     #0
        sta     missing
        jsr     busy
        lda     #0
        sta     open_rq + RQ_LENGTH + 1
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_OK
        bne     @failed
        lda     #DEVICE
        jsr     dos_status
        bcc     @done
        jsr     not_there
        jsr     close_file
@failed:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Tells from the drive's status (r1, dos_status's) whether the file was
; not there: error 62, FILE NOT FOUND (the 1541's manual), into missing.
; ------------------------------------------------------------------------
not_there:
        ldy     #0
        lda     (r1),y
        cmp     #'6'
        bne     @done
        iny
        lda     (r1),y
        cmp     #'2'
        bne     @done
        lda     #1
        sta     missing
@done:
        rts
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
; Closes the file.
; ------------------------------------------------------------------------
close_file:
        lda     #<close_rq
        ldx     #>close_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Asks for a file name in the file dialog (FILEDLG), the current one put
; in first, with the SEQ files listed.
;
; @param A  the dialog's title, low byte (X high byte)
; @return C  set when it was cancelled
; ------------------------------------------------------------------------
ask_name:
        pha
        ldy     name_length
        lda     #0
        sta     chosen,y
@copy:
        dey
        bmi     @run
        lda     name,y
        sta     chosen,y
        jmp     @copy

@run:
        lda     #<chosen
        sta     r1
        lda     #>chosen
        sta     r1 + 1
        pla
        ldy     #FD_SEQ
        jsr     fd_run
        cmp     #CM_OK
        bne     @no
        ldx     #0
@name:
        lda     chosen,x
        beq     @done
        sta     name,x
        inx
        cpx     #NAME_MAX
        bcc     @name
@done:
        stx     name_length
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Puts the name in the window's title, and draws the window again.
; ------------------------------------------------------------------------
show_name:
        lda     #' '
        sta     title
        ldx     #0
@char:
        cpx     name_length
        beq     @end
        lda     name,x
        sta     title + 1,x
        inx
        bne     @char
@end:
        lda     #0
        sta     title + 1,x
        lda     #<window
        ldx     #>window
        jmp     draw_view_of

; ------------------------------------------------------------------------
; Starts the memo on the text read.
; ------------------------------------------------------------------------
reset_memo:
        lda     #<memo
        sta     target
        lda     #>memo
        sta     target + 1
        lda     #<memo_reset
        ldx     #>memo_reset
        jmp     target_call
