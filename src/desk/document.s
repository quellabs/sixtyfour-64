; Windows with a document (sdk/docwindow.inc; class document_class): what
; applications with files have in common. An application gives the window a
; table of four routines (DE_) for what is its own.
;
; A file is read or written by the kernel (read_file, write_file), which
; tells the window when it, or a part of it, is done (CM_IO_DONE), so the
; other applications go on meanwhile and nothing here waits. A save that is
; offered before the document goes is begun as any, and what was asked for
; is done when the window hears that the document is saved (D_THEN).
;
; self is the window throughout. All there is to keep is in its record, so
; any number of them may be busy at once.

        .include "tag.inc"
        .include "memory.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "request.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "filedlg.inc"
        .include "document.inc"
        .include "docwindow.inc"

        .export doc_open, doc_handle_event, doc_valid
        .export document_open = doc_open        ; for the tests, in which
                                                ; doc_open is the jump
                                                ; table's entry
        .export doc_read, doc_save, doc_ask_open, doc_no_name ; and these
        .export not_read, not_found, not_written, disk_full
        .export reading_title, saving_title, open_title, save_as_title
        .export save_question
        .importzp r1, r2, event, self, vector
        .import read_file, write_file, io_cancel, lib_find
        .import open_window, app_quit, select, draw_view
        .import window_handle_event, clear_event, send_message
        .import error_box, message_box
        .import command_enabled, enable_command, disable_command
        .import doc_name                ; shared.s

        .segment "RODATA"

; The commands, from CM_NEW on (less 1, for rts).
routines:
        .word   new_document - 1, doc_ask_open - 1, doc_save - 1
        .word   save_as - 1, quit - 1, open_kept - 1
COMMANDS = (* - routines) / 2
        .assert CM_OPEN = CM_NEW + 1 && CM_SAVE = CM_NEW + 2 && CM_SAVE_AS = CM_NEW + 3 && CM_DOC_QUIT = CM_NEW + 4 && CM_DOCUMENT = CM_NEW + 5, error, "commands in the routines' order"
        .assert CM_NEW & 7 = 0, error, "file_commands: the commands' bits from 0 on, and CM_NEW ored with their number"

dialog_name:    .byte "FILEDLG", 0
open_title:     .byte " Open ", 0
save_as_title:  .byte " Save as ", 0
reading_title:  .byte " Reading...", 0
saving_title:   .byte " Saving...", 0
untitled:       .byte " Untitled", 0
save_question:  .byte "Save the changes?", 0
not_read:       .byte "The file could not be read.", 0
not_found:      .byte "There is no file of that name.", 0
not_written:    .byte "The file could not be written.", 0
disk_full:      .byte "There is no room on the disk.", 0

failed_lo:      .byte <not_found, <not_read, <not_written, <disk_full
failed_hi:      .byte >not_found, >not_read, >not_written, >disk_full

        .segment "CODE"

; ------------------------------------------------------------------------
; Opens a document window (jump table), its views in it: untitled, and then
; the document its application was started with, if any (D_DRIVE, and its
; name in doc_name).
;
; @param self  the window, put together (window_init)
; @param Y     its application's owner, as init got it
; ------------------------------------------------------------------------
doc_open:
        lda     self
        ldx     self + 1
        jsr     open_window
        jsr     doc_no_name
        ldy     #D_DRIVE
        lda     (self),y
        beq     nothing
        jsr     keep_document
        ; fall through

; ------------------------------------------------------------------------
; CM_DOCUMENT: reads the document kept (keep_document; its drive in
; D_DRIVE).
; ------------------------------------------------------------------------
open_kept:
        ldy     #D_DRIVE
        lda     (self),y
        jsr     take_chosen
        ; fall through

; ------------------------------------------------------------------------
; Reads the file named.
; ------------------------------------------------------------------------
doc_read:
        ldy     #DE_READ
        jsr     call_entry
        bcc     @read
        jmp     unread
@read:
        lda     #IO_READ
        ; fall through

; ------------------------------------------------------------------------
; Begins reading or writing the file named, from its start. Until it is
; done the title says what goes on, and the File menu's commands are
; disabled.
;
; @param A  IO_READ or IO_WRITE
; ------------------------------------------------------------------------
start:
        ldy     #D_BUSY
        sta     (self),y
        lda     #0
        ldy     #D_FILE + RQ_POSITION + 3
@place:
        sta     (self),y
        dey
        cpy     #D_FILE + RQ_POSITION
        bcs     @place
        jsr     next_part
        ldy     #D_FILE + RQ_DONE       ; done already (a RAM disk): the
        lda     (self),y                ; window is told before it shows
        bne     nothing
        jsr     get_busy
        cmp     #IO_WRITE
        beq     @saving
        lda     #<reading_title
        ldx     #>reading_title
        bne     @title                  ; always: not in page 0
@saving:
        lda     #<saving_title
        ldx     #>saving_title
@title:
        sec
        jmp     retitle

; ------------------------------------------------------------------------
; Asks the kernel for the file's next part: it follows the one before, as
; the kernel has moved the block's place on past that.
; ------------------------------------------------------------------------
next_part:
        jsr     get_busy
        cmp     #IO_WRITE
        beq     @write
        jsr     file_block
        jmp     read_file
@write:
        jsr     file_block
        jmp     write_file

; ------------------------------------------------------------------------
; @return A  the window's file block, low byte (X high byte)
; ------------------------------------------------------------------------
file_block:
        lda     #D_FILE
in_self:                                ; A bytes into the window: C clear
        ldx     self + 1
        clc
        adc     self
        bcc     nothing
        inx
        clc
nothing:
        rts

; ------------------------------------------------------------------------
; @return A  D_BUSY, and Z for it (Y D_BUSY)
; ------------------------------------------------------------------------
get_busy:
        ldy     #D_BUSY
        lda     (self),y
        rts

; ------------------------------------------------------------------------
; Calls a routine of the application's.
;
; @param Y  which: DE_
; @return   as the routine does
; ------------------------------------------------------------------------
call_entry:
        tya
        pha
        ldy     #D_ENTRIES
        jsr     field_to_r1
        pla
        tay
        lda     (r1),y
        sta     vector
        iny
        lda     (r1),y
        sta     vector + 1
to_vector:
        jmp     (vector)

; ------------------------------------------------------------------------
; Has r1 point where a field of the window's does; the byte there is in A
; for D_CHANGED.
;
; @param Y  the field
; @return Y  0
; ------------------------------------------------------------------------
field_to_r1:
        lda     (self),y
        sta     r1
        iny
        lda     (self),y
        sta     r1 + 1
        ldy     #0
        lda     (r1),y
        rts

; ------------------------------------------------------------------------
; CM_IO_DONE: the file, or a part of it, is read or written, or could not
; be. The application looks at it, and the next part is asked for or, at
; the end, a box says what went wrong. A document that is not read, or not
; all of it, has no name (Save would put what is there in the file's
; place). One that is written has no changes; what was to follow a save
; that failed does not.
; ------------------------------------------------------------------------
io_done:
        jsr     get_busy
        beq     nothing                 ; none was begun
        jsr     clear_event
        ldy     #DE_DONE
        jsr     call_entry
        bcs     next_part
        jsr     to_say
        jsr     get_busy
        cmp     #IO_WRITE
        beq     @written
        ldy     #D_SAYING + 1
        lda     (self),y
        bne     no_document
        ldy     #D_FILE + RQ_ERROR
        lda     (self),y
        beq     doc_end
        cmp     #IO_NO_FILE             ; (X 0, as D_SAYING's high byte)
        beq     @not_found
        inx
@not_found:
        jsr     say_text
        bne     no_document             ; always
@written:
        ldy     #D_FILE + RQ_ERROR
        lda     (self),y
        bne     @failed
        ldy     #D_CHANGED
        jsr     field_to_r1
        tya                             ; 0
        sta     (r1),y
        tax                             ; nothing to say
        beq     @say                    ; always
@failed:
        tax
        lda     #0
        ldy     #D_THEN
        sta     (self),y
        cpx     #IO_FULL
        beq     @full
        ldx     #2
        .byte   $2C                     ; bit abs: skips the ldx
@full:
        ldx     #3
        jsr     say_text
        bne     doc_end                 ; always
@say:
        jsr     to_say                  ; (Z set: X is 0)
        beq     doc_end                 ; always

; ------------------------------------------------------------------------
; No file was read: A/X says why, once the window has the focus.
; ------------------------------------------------------------------------
unread:
        jsr     to_say
no_document:
        jsr     doc_no_name
        ; fall through

; ------------------------------------------------------------------------
; The file is done with: the window gets its title and commands back, and
; what there is to say or do is, or waits for the focus (settle).
; ------------------------------------------------------------------------
doc_end:
        lda     #0
        ldy     #D_BUSY
        sta     (self),y
        jsr     own_title
        ; fall through

; ------------------------------------------------------------------------
; Does what waits for the window to have the focus, when it has: the File
; menu's commands are enabled if they are not, the box that is still to be
; shown is shown, or the window gets the command that waited for the
; document to be saved. The window is told of its file wherever events are
; waited for, which may be in a dialog: another application's, deep in the
; stack, or the system's, over this window. A box cannot be opened there,
; as there is one message box, and the commands in force there are put back
; as they were when the dialog ends. With the focus no dialog is open.
; Nothing is done while a file is read or written: the commands stay off,
; and a box of the file before waits, until that file's end puts the next
; in its place.
;
; @return C  set when a box was shown, or the command given: the event is
;            no longer looked at
; ------------------------------------------------------------------------
settle:
        jsr     get_busy
        bne     @settled
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @settled
        lda     #CM_NEW
        jsr     command_enabled
        bcs     @box
        jsr     file_commands           ; (C clear: enabled)
@box:
        ldy     #D_SAYING + 1
        lda     (self),y
        beq     @then
        tax
        lda     #0
        sta     (self),y
        dey
        lda     (self),y
        jmp     error_box               ; (C set)
@then:
        ldy     #D_THEN
        lda     (self),y
        beq     @settled
        tax
        lda     #0
        sta     (self),y
        lda     self                    ; CM_CLOSE says which
        sta     r1
        lda     self + 1
        sta     r1 + 1
        lda     #EV_COMMAND
        jsr     send_message
        sec
        rts
@settled:
        clc
        rts

; ------------------------------------------------------------------------
; Keeps one of the texts for a file that failed as what a box is to say.
;
; @param X  which: its place in failed_lo
; @return Z  clear
; ------------------------------------------------------------------------
say_text:
        lda     failed_lo,x
        pha
        lda     failed_hi,x
        tax
        pla
        ; fall through

; ------------------------------------------------------------------------
; Keeps what a box is to say, in the place of what it was to say before.
;
; @param A  a text, low byte (X high byte; 0: nothing)
; ------------------------------------------------------------------------
to_say:
        ldy     #D_SAYING
        sta     (self),y
        iny
        txa
        sta     (self),y
        rts

; ------------------------------------------------------------------------
; The class's handle_event: the window's, then the File menu's commands
; (the routine's address is pushed, for clear_event to return to), which do
; nothing while a file is read or written. What waited for the focus comes
; first, in the event's place (settle).
; ------------------------------------------------------------------------
doc_handle_event:
        jsr     settle
        bcs     handled
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        beq     told
        cmp     #EV_KEY_DOWN
        beq     key
        cmp     #EV_COMMAND
        bne     handled
        jsr     get_busy
        bne     handled
        lda     event + EVENT_COMMAND
        sbc     #CM_NEW                 ; (C set since the cmp)
        cmp     #COMMANDS
        bcs     handled
        asl     a
        tax
        lda     routines + 1,x
        pha
        lda     routines,x
        pha
        jmp     clear_event
handled:
        rts

; ------------------------------------------------------------------------
; A key the views did not take. RUN/STOP while a file is read cancels it:
; the window is not told of it any more, nothing of the file is kept, the
; document has no name, and nothing is said. A file that is written is not
; stopped: its start would be on the disk in the old file's place.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_CODE
        cmp     #KEY_STOP
        bne     handled
        jsr     get_busy
        cmp     #IO_READ
        bne     handled
        jsr     clear_event
        jsr     file_block
        jsr     io_cancel
        ldy     #DE_EMPTY
        jsr     call_entry
        ldx     #0                      ; nothing to say
        jmp     unread

; ------------------------------------------------------------------------
; A broadcast. CM_IO_DONE: io_done. CM_APP_OPEN with the application's
; owner brings the window forward and opens the document, once the changes
; are saved or let go; while a file is read or written it is only brought
; forward (ask). The document's name is kept, as doc_name is another's
; after this, and what is there may first be saved.
; ------------------------------------------------------------------------
told:
        lda     event + EVENT_COMMAND
        cmp     #CM_IO_DONE
        beq     @io_done
        cmp     #CM_APP_OPEN
        bne     handled
        ldy     #W_OWNER
        lda     (self),y
        cmp     event + EVENT_INFO
        bne     handled
        ldy     #D_DRIVE
        lda     event + EVENT_INFO + 1
        sta     (self),y
        jsr     clear_event
        jsr     select
        lda     #CM_DOCUMENT
        jsr     ask
        php
        jsr     keep_document           ; after ask, whose dialog has chosen too
        plp
        bcs     handled
        jmp     open_kept
@io_done:
        jmp     io_done

; ------------------------------------------------------------------------
; File, Quit.
; ------------------------------------------------------------------------
quit:
        ldy     #W_OWNER
        lda     (self),y
        tay
        jmp     app_quit

; ------------------------------------------------------------------------
; The class's valid: whether the window may close or its application end,
; offering to save unsaved changes first (ask). Neither may be while a file
; is read or written.
;
; @param A  the command: CM_CLOSE, CM_QUIT, ...
; @return C  set when it may not
; ------------------------------------------------------------------------
doc_valid:
        cmp     #CM_CLOSE
        beq     ask
        cmp     #CM_QUIT
        clc
        bne     handled
        lda     #CM_DOC_QUIT
        ; fall through

; ------------------------------------------------------------------------
; Tells whether the document may go, offering to save unsaved changes
; first. A save is begun as any, and is not waited for: the answer is no
; for now, and the window gets the command again once the document is saved
; (settle), when the answer is yes.
;
; @param A  the command to give the window then: what was asked for
; @return C  set when the document may not go (yet)
; ------------------------------------------------------------------------
ask:
        pha
        jsr     get_busy
        bne     @not
        ldy     #D_CHANGED
        jsr     field_to_r1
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
        bne     @not
        jsr     doc_save
        jsr     get_busy
        beq     @not                    ; no name was given: nothing is saved
        pla
        ldy     #D_THEN
        sta     (self),y
        sec
        rts
@not:
        pla
        sec
        rts
@may:
        pla
        clc
        rts

; ------------------------------------------------------------------------
; File, New: an empty document without a name, once the changes are saved
; or let go.
; ------------------------------------------------------------------------
new_document:
        lda     #CM_NEW
        jsr     ask
        bcs     not_now
        ldy     #DE_EMPTY
        jsr     call_entry
        jsr     doc_no_name
        jmp     draw_view

; ------------------------------------------------------------------------
; File, Open: asks for a name and reads that file, once the changes are
; saved or let go.
; ------------------------------------------------------------------------
doc_ask_open:
        lda     #CM_OPEN
        jsr     ask
        bcs     not_now
        lda     #<open_title
        ldx     #>open_title
        jsr     ask_name
        bcs     not_now
        jmp     doc_read

; ------------------------------------------------------------------------
; File, Save: writes the document to its file, asking for a name if it has
; none; File, Save as: asks for a name in any case. A file of that name is
; replaced.
; ------------------------------------------------------------------------
doc_save:
        ldy     #D_NAMED
        lda     (self),y
        bne     write_named
save_as:
        lda     #<save_as_title
        ldx     #>save_as_title
        jsr     ask_name
        bcs     not_now
write_named:
        ldy     #DE_WRITE
        jsr     call_entry
        lda     #IO_WRITE
        jmp     start
not_now:
        rts

; ------------------------------------------------------------------------
; Gives the window its own title back, with the File menu's commands; or
; (retitle) the title A/X, with them enabled when C is clear and disabled
; when it is set. The window is drawn again.
; ------------------------------------------------------------------------
own_title:
        lda     #D_TITLE
        jsr     in_self
retitle:
        ldy     #W_TITLE
        sta     (self),y
        iny
        txa
        sta     (self),y
        jsr     file_commands
        jmp     draw_view

; ------------------------------------------------------------------------
; Enables the File menu's commands, or disables them. The set in force is
; the window's only while it is selected (its commands are then changed as
; any are); else its own waits in W_COMMANDS. Selected under a dialog, what
; is enabled does not last: settle does it again.
;
; @param C  set to disable them
; ------------------------------------------------------------------------
file_commands:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_SELECTED
        bne     @in_force
        php
        ldy     #W_COMMANDS
        jsr     field_to_r1
        ldy     #FILE_BYTE
        lda     (r1),y
        ora     #FILE_BITS
        plp
        bcc     @store
        eor     #FILE_BITS
@store:
        sta     (r1),y
        rts
@in_force:
        ldx     #FILE_COMMANDS - 1
@each:
        php
        txa
        pha
        ora     #CM_NEW                 ; (keeps C)
        jsr     @set
        pla
        tax
        plp
        dex
        bpl     @each
        rts
@set:
        bcs     @off
        jmp     enable_command
@off:
        jmp     disable_command

; ------------------------------------------------------------------------
; Takes the document's name away: the title says Untitled, and Save asks
; for a name.
; ------------------------------------------------------------------------
doc_no_name:
        ldy     #D_NAMED
        lda     #0
        sta     (self),y
        ldx     #$FF
        ldy     #D_TITLE - 1
@char:
        inx
        iny
        lda     untitled,x
        sta     (self),y
        bne     @char
        rts

; ------------------------------------------------------------------------
; Keeps the name of the document to open: doc_name is another's once the
; event is done.
; ------------------------------------------------------------------------
keep_document:
        ldx     #$FF
        ldy     #D_CHOSEN - 1
@char:
        inx
        iny
        lda     doc_name,x
        sta     (self),y
        bne     @char
        rts

; ------------------------------------------------------------------------
; Has r1 point as far from the name kept as self is from the document's:
; (r1),y with a character of D_NAME is that of D_CHOSEN. to_r1: r1 A
; bytes into the window.
;
; @return Y  D_NAME
; ------------------------------------------------------------------------
chosen_to_r1:
        lda     #D_CHOSEN - D_NAME
to_r1:
        jsr     in_self
        sta     r1
        stx     r1 + 1
        ldy     #D_NAME
        rts

; ------------------------------------------------------------------------
; Asks for a file name in the file dialog, starting from the document's,
; and listing SEQ files. The name and the drive chosen are its file's.
;
; @param A  the dialog's title, low byte (X high byte)
; @return C  set when it was cancelled
; ------------------------------------------------------------------------
ask_name:
        pha
        txa
        pha
        lda     #<dialog_name           ; loaded: the application's tag
        ldx     #>dialog_name           ; names it
        jsr     lib_find
        .assert FD_RUN = 0, error, "FILEDLG's first entry"
        sta     vector
        stx     vector + 1
        jsr     chosen_to_r1
        ldy     #D_NAMED                ; without a name an empty line
        lda     (self),y
        beq     @empty
        ldy     #D_NAME
@char:
        lda     (self),y
@put:
        sta     (r1),y
        beq     @run
        iny
        bne     @char                   ; always
@empty:
        ldy     #D_NAME
        bne     @put                    ; always: A 0
@run:
        ldy     #D_FILE + RQ_DEVICE     ; the file's drive first
        lda     (self),y
        sta     r2
        lda     #D_CHOSEN
        jsr     to_r1
        pla
        tax
        pla
        ldy     #FD_SEQ
        jsr     to_vector
        cmp     #CM_OK
        bne     named                   ; (C set: CM_CANCEL is the larger)
        .assert CM_CANCEL > CM_OK, error
        lda     r2                      ; the drive chosen
        ; fall through

; ------------------------------------------------------------------------
; Makes the name kept the document's, and a drive its file's.
;
; @param A  the drive
; @return C  clear
; ------------------------------------------------------------------------
take_chosen:
        ldy     #D_FILE + RQ_DEVICE
        sta     (self),y
        jsr     chosen_to_r1
@char:
        lda     (r1),y
        sta     (self),y
        beq     @named
        iny
        bne     @char                   ; always
@named:
        tya                             ; not 0
        ldy     #D_NAMED
        sta     (self),y                ; (C clear since chosen_to_r1)
named:
        rts
