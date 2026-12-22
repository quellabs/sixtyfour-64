; Notepad: the example application. One window with a memo, and a File
; menu: Open, Save and Save as read or write a SEQ file on drive 8, asking
; for its name in the file dialog (FILEDLG); Quit Notepad ends it. Before
; the window closes or the system quits, it offers to save changes.
;
; quit has nothing to do: the system removes the window and frees its
; memory. The file's name is kept in the window's title.
;
; The text is in a handle that grows by GROW as it fills, so it takes
; only the memory it needs, and may move between events. The memo's class
; is Notepad's own: the system's, with the text locked while the memo
; draws or takes an event. The handle is not marked swappable: a text
; waiting in expansion memory with no room to come back would be lost.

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

        .segment "TAG"

        APPLICATION 1, init, quit, "NOTEPAD", "FILEDLG", "SCROLLBAR"

        .segment "DATA"

window:     WINDOW_OF notepad_class, 2, 3, 36, 18, title, 5, WF_ALL, file_list, commands
memo:       VIEW   text_class, 1, 1, 33, 16, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_BROADCAST, GF_GROW_SIZE
            .word  0, 0, 0, 0, 0    ; no text yet
            .byte  0, 0
            .word  bar
bar:        SCROLL_BAR 34, 1, 1, 16, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
bar_name    = need_2           ; the tag's names

fd_run:     jmp     $0000           ; FILEDLG's FD_RUN, found at init

open_rq:    REQUEST DEVICE, UNIT, IO_OPEN, command, 0, 0
read_rq:    REQUEST DEVICE, UNIT, IO_READ, 0, 0, 0
write_rq:   REQUEST DEVICE, UNIT, IO_WRITE, 0, 0, 0
close_rq:   REQUEST DEVICE, UNIT, IO_CLOSE, 0, 0, 0

; The window's title: the file's name (named its length), or Untitled.
title:      .byte " Untitled", 0
            .res  NAME_MAX - 7
name        = title + 1         ; the name, ending in 0

text:       .word 0             ; the text's handle; high byte 0: none yet
held:       .byte 0             ; how many times hold has locked it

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
write_prefix:   .byte "@0:"
suffix:         .byte ",S,"         ; then R or W
save_question:  .byte "Save the changes?", 0
untitled:       .byte "Untitled", 0
no_memory:      .byte "There is not enough memory.", 0
not_all:        .byte "There is not enough memory", KEY_RETURN
                .byte "for the whole text.", 0
too_long:       .byte "The text is too long: only", KEY_RETURN
                .byte "its start was read.", 0
not_read:       .byte "The file could not be read.", 0
not_found:      .byte "There is no file of that name.", 0
not_written:    .byte "The file could not be written.", 0

        .segment "BSS"

owner:      .res 1
commands:   .res 32             ; the window's command set
named:      .res 1              ; the name's length; 0: none yet
missing:    .res 1              ; 1 when open_name found no such file
chosen:     .res FD_NAME_MAX + 1 ; the file dialog's
command:    .res NAME_MAX + 7   ; the open command: "@0:", name, ",S,W"
text_class: .res CLASS_SIZE     ; the memo's class (make_class)

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts Notepad: builds its window, finds the file dialog and opens the
; window.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        jsr     make_class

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
; Makes the memo's class: the system's memo, but for its draw and its
; events.
; ------------------------------------------------------------------------
make_class:
        ldx     #CLASS_SIZE - 1
@entry:
        lda     memo_class,x
        sta     text_class,x
        dex
        bpl     @entry
        ldx     #1
@own:
        lda     text_class + CLASS_DRAW,x
        sta     memo_draw + 1,x
        lda     text_class + CLASS_HANDLE_EVENT,x
        sta     memo_event + 1,x
        lda     own_draw,x
        sta     text_class + CLASS_DRAW,x
        lda     own_event,x
        sta     text_class + CLASS_HANDLE_EVENT,x
        dex
        bpl     @own
        rts

; ------------------------------------------------------------------------
; The memo's draw, the text locked meanwhile.
; ------------------------------------------------------------------------
draw_text:
        jsr     hold
        jsr     memo_draw
        jmp     let_go
memo_draw:
        jmp     $0000                   ; the system's

; ------------------------------------------------------------------------
; The memo's events, the text locked meanwhile. A character typed when
; the handle is full makes it grow first; without memory for that the
; character is refused, and a box says so. At TEXT_SIZE the memo refuses
; it by itself.
; ------------------------------------------------------------------------
text_event:
        lda     event + EVENT_TYPE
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
        jsr     memo_event
        jmp     let_go
memo_event:
        jmp     $0000                   ; the system's

; ------------------------------------------------------------------------
; Locks the text and gives the memo its address; let_go unlocks it once
; it was called as often as hold (the memo draws while it takes an event).
; They change r0 to r3.
; ------------------------------------------------------------------------
hold:
        inc     held
        ldx     text + 1
        beq     @none
        lda     text
        jsr     mem_lock
        sta     memo + M_TEXT
        stx     memo + M_TEXT + 1
@none:
        rts

let_go:
        dec     held
        bne     @held
        ldx     text + 1
        beq     @held
        lda     text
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
; Makes the text's handle GROW larger, or takes one. The text must not be
; held: it may move.
;
; @return C  set when there is no memory, or it is TEXT_SIZE already; the
;            text is as it was
; ------------------------------------------------------------------------
grow:
        .assert GROW = 256 && <TEXT_SIZE = 0, error, "grow counts in pages"
        ldx     memo + M_SIZE + 1
        cpx     #>TEXT_SIZE
        bcs     @done
        inx                             ; the size: X pages
        lda     text + 1
        beq     @new
        sta     r1 + 1
        lda     text
        sta     r1
        lda     #0
        jsr     mem_set_size
        bcs     @done
        bcc     @grown                  ; always
@new:
        ldy     owner                   ; A 0
        jsr     mem_new_handle
        bcs     @done
        sta     text
        stx     text + 1
@grown:
        inc     memo + M_SIZE + 1
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Gives the text's memory back: the memo is empty.
; ------------------------------------------------------------------------
drop_text:
        ldx     text + 1
        beq     @none
        lda     text
        jsr     mem_dispose_handle
@none:
        lda     #0
        sta     text + 1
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
; changes are saved or let go. A file not read, or only in part, does not
; give the text its name: Save would write over it.
; ------------------------------------------------------------------------
open_file:
        lda     #CM_CLOSE
        jsr     notepad_valid
        bcs     @done
        lda     #<open_title
        ldx     #>open_title
        jsr     ask_name
        bcs     @done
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

own_draw:       .word draw_text
own_event:      .word text_event

; The File menu's commands, from CM_OPEN on (less 1, for rts).
routines:
        .word   open_file - 1, save_file - 1, save_as - 1, notepad_quit - 1
COMMANDS = (* - routines) / 2
        .assert CM_SAVE = CM_OPEN + 1 && CM_SAVE_AS = CM_OPEN + 2 && CM_NOTEPAD_QUIT = CM_OPEN + 3, error, "commands in the routines' order"
