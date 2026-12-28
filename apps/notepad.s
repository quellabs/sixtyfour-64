; Notepad: the example application. One window with a memo (its text
; editor, memo.inc), and two menus. File: Open, Save and Save as read or
; write a SEQ file, asking for its name and drive in the file dialog
; (FILEDLG); Quit Notepad ends it. Edit: Cut, Copy and Paste, with the
; desktop's clipboard. Before the window closes or the system quits, it
; offers to save changes. A document FILER opens (document.inc) is read as
; File's Open reads one.
;
; The window is a document window (docwindow.inc): the desktop has the File
; menu's commands, the name, the title and the questions, and Notepad says
; only where a file's text goes and comes from (entries). The kernel reads
; and writes it, all of it at once, while the other applications go on;
; until it is done the text takes no changes (busy).
;
; quit has nothing to do: the system removes the window and frees its
; memory.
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
        .include "docwindow.inc"

TEXT_SIZE       = 3072          ; the most the memo holds, a multiple of GROW
GROW            = 256           ; the text's handle grows by this

        .include "memo.inc"

        .segment "TAG"

        APPLICATION 1, init, quit, "NOTEPAD", "FILEDLG", "SCROLLBAR"

        .segment "DATA"

            DOCUMENT_WINDOW window, 2, 3, 36, 18, file_list, commands, for_file, memo + M_CHANGED
file        = window + D_FILE
busy        = window + D_BUSY   ; not 0 while a file is read or written
memo:       VIEW   text_class, 1, 1, 33, 16, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_COMMAND | EV_BROADCAST, GF_GROW_SIZE
            .word  0, 0, 0, 0, 0, 0 ; no text yet
            .byte  0, 0
            .word  scroll
scroll:     SCROLL_BAR 34, 1, 1, 16, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y
bar_name    = need_2           ; the tag's name

bar_set:    jmp     $0000       ; SCROLLBAR's SB_SET, found at init

block:      .word 0             ; the text's handle; high byte 0: none yet
held:       .byte 0             ; how many times hold has locked it

        .segment "RODATA"

for_file:                       ; the document window's (DE_)
        .word   read_text, write_text, text_done, no_text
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
            ITEM  CM_DOC_QUIT, 0, quit_text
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
no_memory:      .byte "There is not enough memory.", 0
not_all:        .byte "There is not enough memory", KEY_RETURN
                .byte "for the whole text.", 0
too_long:       .byte "The text is too long: only", KEY_RETURN
                .byte "its start was read.", 0
no_fit:         .byte "The text is too long to paste.", 0

        .segment "BSS"

owner:      .res 1
commands:   .res 32             ; the window's command set
pages:      .res 1              ; grow_to's
needed:     .res 2              ; paste's: the text's length after it

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts Notepad: builds its window and opens it, with the document it is
; started with.
;
; @param A  its owner
; @param X  the drive of a document, its name in doc_name; 0: none
; ------------------------------------------------------------------------
init:
        sta     owner
        stx     window + D_DRIVE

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

        ldy     owner
        jmp     doc_open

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
; The document window's routines (DE_). A file is to be read: the text's
; handle cannot grow while the drive fills it, so it is made as large as
; the memory that is free now allows, up to TEXT_SIZE; room is made only
; for its first page. It is held until the file is read.
;
; @return C  set when there is no memory, A/X a text that says so
; ------------------------------------------------------------------------
read_text:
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
        rts                             ; (C set)
@room:
        lda     #0                      ; as much as the handle holds
        ldx     memo + M_SIZE + 1
        bcc     hold_text               ; always

; ------------------------------------------------------------------------
; The text is to be written: held until it is.
; ------------------------------------------------------------------------
write_text:
        lda     memo + M_LENGTH
        ldx     memo + M_LENGTH + 1
hold_text:
        sta     file + RQ_LENGTH
        stx     file + RQ_LENGTH + 1
        jsr     hold
        lda     memo + M_TEXT
        sta     file + RQ_DATA
        lda     memo + M_TEXT + 1
        sta     file + RQ_DATA + 1
        clc
        rts

; ------------------------------------------------------------------------
; The file is read or written, or could not be. One that was read: the
; text is as long as what came, its handle only as large as that needs,
; and the memo starts on it.
;
; @return C    clear: there are no parts
; @return A/X  for a file read only in part, a text that says so; else X 0
; ------------------------------------------------------------------------
text_done:
        jsr     let_go
        lda     busy
        cmp     #IO_READ
        clc
        bne     @done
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
        jsr     reset_memo
        ldx     #0
        ldy     file + RQ_ERROR
        cpy     #IO_TOO_LONG
        clc
        bne     @done
        lda     #<not_all               ; the handle is full, and the file
        ldx     #>not_all               ; goes on
        ldy     memo + M_SIZE + 1
        cpy     #>TEXT_SIZE
        bcc     @done
        lda     #<too_long
        ldx     #>too_long
        clc
@done:
        rts

; ------------------------------------------------------------------------
; The text goes: a new one, or the file being read was stopped (the text
; is held then).
; ------------------------------------------------------------------------
no_text:
        lda     held
        beq     @free
        jsr     let_go
@free:
        jsr     drop_text
        ; fall through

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
; Ends Notepad: nothing to do.
; ------------------------------------------------------------------------
quit:
        rts
