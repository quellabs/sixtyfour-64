; For the tests of applications with a document window: the desktop's
; document.s is linked with them as it is (links: document), and finds the
; jump tables' entries, which the test points at its stand-ins. After the
; application's source; DOCUMENT_ENTRY goes with the test's other entries.

        .export read_file, write_file, io_cancel, lib_find
        .export open_window, app_quit, select, draw_view
        .export window_handle_event, clear_event, send_message
        .export error_box, message_box
        .export command_enabled, enable_command, disable_command
        .export doc_name
        .exportzp self, vector

        .import document_open, doc_handle_event, doc_valid
        .import doc_read, doc_save, doc_ask_open, doc_no_name
        .import not_read, not_found, not_written, disk_full
        .import reading_title, saving_title, open_title, save_as_title
        .import save_question

; The window's fields, by short names.
title       = window + D_TITLE
name        = window + D_NAME
then        = window + D_THEN
saying      = window + D_SAYING
named       = window + D_NAMED

.macro DOCUMENT_ENTRY
        POKE_JMP doc_open, document_open
        POKE_JMP open_window, note_owner
.endmacro

        .segment "CODE"

; Calls a routine of the desktop's with self the window; self is as it was
; after it, and C as the routine left it.
.macro ON_WINDOW routine
        lda     self
        pha
        lda     self + 1
        pha
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     routine
        jmp     self_back
.endmacro

; open_window: the window gets its owner.
note_owner:
        cmp     #<window
        bne     @wrong
        cpx     #>window
        bne     @wrong
        sty     window + W_OWNER
        rts
@wrong:
        jmp     t_fail

self_back:
        pla
        sta     self + 1
        pla
        sta     self
        rts

read_named: ON_WINDOW doc_read
save_file:  ON_WINDOW doc_save
open_file:  ON_WINDOW doc_ask_open
no_name:    ON_WINDOW doc_no_name
window_event: ON_WINDOW doc_handle_event
window_valid:                           ; A the command
        sta     event + EVENT_INFO
        ON_WINDOW valid_a
valid_a:
        lda     event + EVENT_INFO
        jmp     doc_valid
