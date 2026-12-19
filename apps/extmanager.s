; The extension manager (docs/plan.md, "Step 7g"): which extensions the
; system loads at start. Started from the shell's Special menu. It finds
; the extensions on drive 8 (the USR files whose tag is an extension's:
; read from each file's first header option, O65_TAG, as the system
; does), shows them as check boxes, checked when the list EXTENSIONS
; names them, and Save writes the list again. The changes take effect at
; the next start, when the system reads the list.
;
; The list is written as EXTENSIONS.TMP first, and only then put in the
; old one's place (scratched, then the new one renamed): a list cut short
; would leave a system that cannot start. Nor is a list saved without a
; storage extension: without one the system cannot read its disk.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "filedlg.inc"
        .include "request.inc"

EXTENSIONS_MAX  = 8             ; as many as the system loads (BOOT_KXT_MAX)
NAME_SIZE       = FD_NAME_MAX + 1
DEVICE          = 8
UNIT            = 2             ; the channel files go through
UNIT_COMMANDS   = 15            ; the drive's command channel
COMMAND_MAX     = 40
STATUS_MAX      = 40
LIST_MAX        = EXTENSIONS_MAX * NAME_SIZE

; A file's first bytes, as build.ps1 writes them: the o65 header (26
; bytes), then the option O65_TAG: its length, its type, the tag's
; common part (tag.inc).
HEAD_SIZE       = 26 + 2 + TAG_COMMON
OPTION_AT       = 26
O65_TAG         = $11
TAG_AT          = 28

        .segment "TAG"

        APPLICATION 1, init, quit, "EXTMANAGER", "FILEDLG"

        .segment "DATA"

window:     WINDOW_OF ext_class, 5, 2, 30, 19, title, 0, WF_MOVE | WF_CLOSE, 0, 0
head:       STATIC_TEXT 2, 2, 26, 1, head_text
boxes:      CHECK_BOXES 2, 4, 24, EXTENSIONS_MAX, items
note:       STATIC_TEXT 2, 13, 26, 2, note_text
save:       BUTTON 3, 16, 10, save_text, CM_OK, BF_DEFAULT
cancel:     BUTTON 16, 16, 10, cancel_text, CM_CLOSE, 0

; The requests; their unit, name and length are filled in each time.
open_rq:    REQUEST DEVICE, UNIT, IO_OPEN, command, 0, 0
read_rq:    REQUEST DEVICE, UNIT, IO_READ, 0, 0, 0
write_rq:   REQUEST DEVICE, UNIT, IO_WRITE, 0, 0, 0
close_rq:   REQUEST DEVICE, UNIT, IO_CLOSE, 0, 0, 0
status_rq:  REQUEST DEVICE, UNIT_COMMANDS, IO_READ, status, STATUS_MAX, 0

fd_read:    jmp     $0000           ; FILEDLG's FD_READ, found at init

        .segment "RODATA"

ext_class:
        .word   view_draw, ext_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown

views:      .word head, boxes, note, save, cancel, 0

title:      .byte " Extensions ", 0
head_text:  .byte "Loaded at start:", 0
note_text:  .byte "Changes take effect at", KEY_RETURN
            .byte "the next start.", 0
save_text:  .byte "~S~ave", 0
cancel_text: .byte "Cancel", 0
saved_text: .byte "Saved. The changes take", KEY_RETURN
            .byte "effect at the next start.", 0
no_storage: .byte "Without a storage extension", KEY_RETURN
            .byte "the system cannot read its disk.", 0
fd_name:    .byte "FILEDLG", 0
list_read:  .byte "EXTENSIONS,S,R"
LIST_READ   = * - list_read
tmp_write:  .byte "EXTENSIONS.TMP,S,W"
TMP_WRITE   = * - tmp_write
tmp_scratch: .byte "S0:EXTENSIONS.TMP"
TMP_SCRATCH = * - tmp_scratch
list_scratch: .byte "S0:EXTENSIONS"
LIST_SCRATCH = * - list_scratch
tmp_rename: .byte "R0:EXTENSIONS=EXTENSIONS.TMP"
TMP_RENAME  = * - tmp_rename
usr_read:   .byte ",U,R"

        .segment "BSS"

owner:      .res 1
count:      .res 1              ; the extensions found
names:      .res EXTENSIONS_MAX * NAME_SIZE
kinds:      .res EXTENSIONS_MAX ; each one's KIND_
items:      .res EXTENSIONS_MAX * 2 ; the check boxes' texts: the names
files:      .res 1              ; the USR files still to look at
table:      .res 2              ; the next one's place in FD_READ's table
block:      .res 2              ; FD_READ's block
file_head:  .res HEAD_SIZE      ; a file's first bytes
list:       .res LIST_MAX + 1   ; the list, as read or as written
list_len:   .res 1
at:         .res 1              ; where in the list or a name
item:       .res 1              ; the check box worked on
command:    .res COMMAND_MAX    ; a DOS command, or a name to open
command_len: .res 1
status:     .res STATUS_MAX + 1 ; the drive's answer

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the extension manager: the extensions found and checked as the
; list says, its window put together and opened.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        lda     #<fd_name
        ldx     #>fd_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_ENTRY fd_read, FD_READ

        lda     #0
        sta     count
        sta     boxes + CL_VALUE
        jsr     find_extensions
        jsr     read_list
        lda     count
        sta     boxes + CL_COUNT
        sta     boxes + V_H

        jsr     put_together
        lda     #<window
        ldx     #>window
        ldy     owner
        jmp     open_window

; ------------------------------------------------------------------------
; Ends it: the system takes its window off and gives its memory back.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Puts the window together: its frame, then its views in tab order, the
; first that can be selected current.
; ------------------------------------------------------------------------
put_together:
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        ldx     #0
@view:
        lda     views + 1,x
        beq     @done
        sta     target + 1
        lda     views,x
        sta     target
        stx     at
        jsr     insert
        ldx     at
        inx
        inx
        bne     @view
@done:
        lda     #0
        jmp     select_next

; ------------------------------------------------------------------------
; The window's events: Save writes the list and ends it; Cancel (and the
; close box) closes the window, which ends it too.
; ------------------------------------------------------------------------
ext_handle_event:
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_OK
        bne     @done
        jsr     clear_event
        jsr     write_list
        bcs     @done
        lda     #<saved_text
        ldx     #>saved_text
        ldy     #MB_OK | MB_INFORMATION
        jsr     say
        ldy     owner
        jmp     app_quit
@done:
        rts

; ------------------------------------------------------------------------
; Finds the extensions among drive 8's USR files: their names into names
; and items, their kinds into kinds, up to EXTENSIONS_MAX.
; ------------------------------------------------------------------------
find_extensions:
        lda     #DEVICE
        ldx     owner
        ldy     #FD_USR
        jsr     fd_read
        bcs     @done
        sta     block
        stx     block + 1
        sty     files
        lda     r1
        sta     table
        lda     r1 + 1
        sta     table + 1

@file:
        lda     files
        beq     @free
        lda     count
        cmp     #EXTENSIONS_MAX
        bcs     @free
        jsr     look_at_file
        dec     files
        lda     table
        clc
        adc     #2
        sta     table
        bcc     @file
        inc     table + 1
        bne     @file

        ; FD_READ's block is not needed after.
@free:
        lda     block
        ldx     block + 1
        jmp     mem_dispose_block
@done:
        rts

; ------------------------------------------------------------------------
; Looks at the file table points at: if it is an extension, it is added
; to the check boxes.
; ------------------------------------------------------------------------
look_at_file:
        jsr     name_to_r1
        jsr     command_clear
        jsr     add_name
        ldx     #0
@usr:
        lda     usr_read,x
        jsr     add_char
        inx
        cpx     #4
        bcc     @usr
        jsr     read_head
        bcc     @done

        ; Its tag's kind: an extension's is below an application's.
        lda     file_head + OPTION_AT + 1
        cmp     #O65_TAG
        bne     @done
        lda     file_head + TAG_AT + TAG_MAGIC
        cmp     #$36
        bne     @done
        lda     file_head + TAG_AT + TAG_KIND
        beq     @done
        cmp     #KIND_APPLICATION
        bcs     @done
        ldx     count
        sta     kinds,x
        jsr     name_to_r1              ; the system's calls changed r1
        jmp     add_extension
@done:
        rts

; ------------------------------------------------------------------------
; Points r1 at the name table points at.
; ------------------------------------------------------------------------
name_to_r1:
        ldy     #0
        lda     table
        sta     r0
        lda     table + 1
        sta     r0 + 1
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1 + 1
        rts

; ------------------------------------------------------------------------
; Adds the name r1 points at as check box count: copied into names, its
; place in items.
; ------------------------------------------------------------------------
add_extension:
        lda     count
        asl     a
        tax
        jsr     name_place
        sta     items,x
        sta     r0
        tya
        sta     items + 1,x
        sta     r0 + 1
        ldy     #0
@char:
        lda     (r1),y
        sta     (r0),y
        beq     @done
        iny
        cpy     #FD_NAME_MAX
        bcc     @char
        lda     #0
        sta     (r0),y
@done:
        inc     count
        rts

; ------------------------------------------------------------------------
; Where check box count's name goes: names + count * NAME_SIZE.
;
; @return A  its low byte
; @return Y  its high byte
; ------------------------------------------------------------------------
name_place:
        lda     count
        pha
        lda     #<names
        ldy     #>names
@add:
        sta     r0
        pla
        beq     @done
        sec
        sbc     #1
        pha
        lda     r0
        clc
        adc     #NAME_SIZE
        bcc     @add
        iny
        bcs     @add
@done:
        lda     r0
        rts

; ------------------------------------------------------------------------
; Reads the first bytes of the file the command names into file_head.
;
; @return C  set when it was read whole
; ------------------------------------------------------------------------
read_head:
        jsr     open_unit
        bcs     @close
        lda     #<file_head
        ldx     #>file_head
        ldy     #HEAD_SIZE
        jsr     read_unit
        jsr     close_unit
        lda     read_rq + RQ_ACTUAL
        cmp     #HEAD_SIZE
        rts
@close:
        jsr     close_unit
        clc
        rts

; ------------------------------------------------------------------------
; Reads the list, EXTENSIONS, and checks the boxes whose names it holds.
; A list that cannot be read checks none.
; ------------------------------------------------------------------------
read_list:
        lda     #<list_read
        ldx     #>list_read
        ldy     #LIST_READ
        jsr     command_copy
        jsr     open_unit
        bcs     @close
        lda     #<list
        ldx     #>list
        ldy     #LIST_MAX
        jsr     read_unit
        lda     read_rq + RQ_ACTUAL
        sta     list_len
        jsr     close_unit

        ; Each line, ended in RETURN (or by the list's end).
        lda     #0
        sta     at
@line:
        lda     at
        cmp     list_len
        bcs     @done
        jsr     check_line
        jmp     @line
@close:
        jmp     close_unit
@done:
        rts

; ------------------------------------------------------------------------
; Checks the box named by the line at at, if there is one, and moves at
; past the line.
; ------------------------------------------------------------------------
check_line:
        lda     #<list
        clc
        adc     at
        sta     r1
        lda     #>list
        adc     #0
        sta     r1 + 1

        ; The line's end made a 0.
        ldx     at
@end:
        cpx     list_len
        bcs     @ended
        lda     list,x
        cmp     #KEY_RETURN
        beq     @ended
        inx
        bne     @end
@ended:
        lda     #0
        sta     list,x
        inx
        stx     at

        ; The box of that name, if any.
        lda     #0
        sta     item
@item:
        lda     item
        cmp     count
        bcs     @done
        jsr     item_matches
        bcc     @check
        inc     item
        bne     @item
@check:
        ldx     item
        lda     bit_of,x
        ora     boxes + CL_VALUE
        sta     boxes + CL_VALUE
@done:
        rts

; ------------------------------------------------------------------------
; Compares the name r1 points at with check box item's.
;
; @return C  clear when they are the same
; ------------------------------------------------------------------------
item_matches:
        lda     item
        asl     a
        tax
        lda     items,x
        sta     r0
        lda     items + 1,x
        sta     r0 + 1
        ldy     #0
@char:
        lda     (r0),y
        cmp     (r1),y
        bne     @differ
        cmp     #0
        beq     @same
        iny
        bne     @char
@same:
        clc
        rts
@differ:
        sec
        rts

        .segment "RODATA"
bit_of:     .byte $01, $02, $04, $08, $10, $20, $40, $80
        .segment "CODE"

; ------------------------------------------------------------------------
; Writes the list again, the checked extensions' names: first as
; EXTENSIONS.TMP, then in the old list's place.
;
; @return C  set when it was not written (and said why)
; ------------------------------------------------------------------------
write_list:
        jsr     storage_checked
        bcs     @no_storage
        jsr     make_list

        ; A copy left over from a write that failed goes first.
        lda     #<tmp_scratch
        ldx     #>tmp_scratch
        ldy     #TMP_SCRATCH
        jsr     send_command
        lda     #<tmp_write
        ldx     #>tmp_write
        ldy     #TMP_WRITE
        jsr     command_copy
        jsr     open_unit
        bcs     @close
        jsr     write_unit
        jsr     close_unit
        jsr     check_status
        bcs     @failed

        ; Then the new list in the old one's place.
        lda     #<list_scratch
        ldx     #>list_scratch
        ldy     #LIST_SCRATCH
        jsr     send_command
        bcs     @failed
        lda     #<tmp_rename
        ldx     #>tmp_rename
        ldy     #TMP_RENAME
        jmp     send_command

@no_storage:
        lda     #<no_storage
        ldx     #>no_storage
        ldy     #MB_OK | MB_ERROR
        jmp     say
@close:
        jsr     close_unit
@failed:
        sec
        rts

; ------------------------------------------------------------------------
; Whether a storage extension is checked.
;
; @return C  clear when one is
; ------------------------------------------------------------------------
storage_checked:
        ldx     count
@item:
        dex
        bmi     @none
        lda     kinds,x
        cmp     #KIND_STORAGE
        bne     @item
        lda     bit_of,x
        and     boxes + CL_VALUE
        beq     @item
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Makes the list: each checked box's name, ending in RETURN.
; ------------------------------------------------------------------------
make_list:
        lda     #0
        sta     list_len
        sta     item
@item:
        lda     item
        cmp     count
        bcs     @done
        tax
        lda     bit_of,x
        and     boxes + CL_VALUE
        beq     @next
        txa
        asl     a
        tax
        lda     items,x
        sta     r0
        lda     items + 1,x
        sta     r0 + 1
        ldy     #0
        ldx     list_len
@char:
        lda     (r0),y
        beq     @end
        sta     list,x
        inx
        iny
        bne     @char
@end:
        lda     #KEY_RETURN
        sta     list,x
        inx
        stx     list_len
@next:
        inc     item
        bne     @item
@done:
        rts

; ------------------------------------------------------------------------
; Empties the command.
; ------------------------------------------------------------------------
command_clear:
        lda     #0
        sta     command_len
        rts

; ------------------------------------------------------------------------
; Adds a character to the command. Keeps X and Y.
; ------------------------------------------------------------------------
add_char:
        sty     at
        ldy     command_len
        cpy     #COMMAND_MAX
        bcs     @full
        sta     command,y
        inc     command_len
@full:
        ldy     at
        rts

; ------------------------------------------------------------------------
; Adds the name r1 points at to the command.
; ------------------------------------------------------------------------
add_name:
        ldy     #0
@char:
        lda     (r1),y
        beq     @done
        jsr     add_char
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Makes a text the command.
;
; @param A  the text, low byte (X high byte)
; @param Y  its length
; ------------------------------------------------------------------------
command_copy:
        sta     r0
        stx     r0 + 1
        sty     command_len
        dey
@char:
        lda     (r0),y
        sta     command,y
        dey
        bpl     @char
        rts

; ------------------------------------------------------------------------
; Opens the unit with the name in the command.
;
; @return C  set when it failed (the drive's error shown)
; ------------------------------------------------------------------------
open_unit:
        lda     #<command
        sta     open_rq + RQ_DATA
        lda     #>command
        sta     open_rq + RQ_DATA + 1
        lda     command_len
        sta     open_rq + RQ_LENGTH
        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_END + 1
        bcs     @failed
        jmp     check_status
@failed:
        rts

; ------------------------------------------------------------------------
; Reads from the unit.
;
; @param A  where to, low byte (X high byte)
; @param Y  how many bytes
; ------------------------------------------------------------------------
read_unit:
        sta     read_rq + RQ_DATA
        stx     read_rq + RQ_DATA + 1
        sty     read_rq + RQ_LENGTH
        lda     #0
        sta     read_rq + RQ_LENGTH + 1
        sta     read_rq + RQ_ACTUAL
        lda     #<read_rq
        ldx     #>read_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Writes the list to the unit.
; ------------------------------------------------------------------------
write_unit:
        lda     #UNIT
        sta     write_rq + RQ_UNIT
        lda     #<list
        sta     write_rq + RQ_DATA
        lda     #>list
        sta     write_rq + RQ_DATA + 1
        lda     list_len
        sta     write_rq + RQ_LENGTH
        lda     #0
        sta     write_rq + RQ_LENGTH + 1
        lda     #<write_rq
        ldx     #>write_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Closes the unit.
; ------------------------------------------------------------------------
close_unit:
        lda     #<close_rq
        ldx     #>close_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Sends a DOS command to the drive, and checks its answer.
;
; @param A  the command, low byte (X high byte)
; @param Y  its length
; @return C  set when it was an error (shown)
; ------------------------------------------------------------------------
send_command:
        sta     write_rq + RQ_DATA
        stx     write_rq + RQ_DATA + 1
        sty     write_rq + RQ_LENGTH
        lda     #0
        sta     write_rq + RQ_LENGTH + 1
        lda     #UNIT_COMMANDS
        sta     write_rq + RQ_UNIT
        lda     #<write_rq
        ldx     #>write_rq
        jsr     do_io
        ; fall through

; ------------------------------------------------------------------------
; Reads the drive's status; when it is an error (20 and up, other than
; 62, a file not found), shows it as the drive gives it.
;
; @return C  set when it was an error
; ------------------------------------------------------------------------
check_status:
        lda     #<status_rq
        ldx     #>status_rq
        jsr     do_io
        cmp     #IO_END + 1
        bcs     @failed

        ; Ended in 0 instead of RETURN.
        ldx     status_rq + RQ_ACTUAL
@end:
        lda     #0
        sta     status,x
        dex
        bmi     @check
        lda     status,x
        cmp     #KEY_RETURN
        beq     @end
@check:
        lda     status
        cmp     #'2'
        bcc     @done
        cmp     #'6'
        bne     @error
        lda     status + 1
        cmp     #'2'
        beq     @not_found
@error:
        lda     #<status
        ldx     #>status
        ldy     #MB_OK | MB_ERROR
        jmp     say
@not_found:
        sec
@done:
        rts
@failed:
        sec
        rts

; ------------------------------------------------------------------------
; Shows a text in a message box.
;
; @param A  the text, low byte (X high byte)
; @param Y  the MB_ bits
; @return C  set
; ------------------------------------------------------------------------
say:
        sta     r1
        stx     r1 + 1
        tya
        jsr     message_box
        sec
        rts
