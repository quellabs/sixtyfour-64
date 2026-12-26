; Applications: starting them from disk, their windows, the system menu's
; list of them, quitting them, and RUN/STOP+RESTORE.
;
; An application is a USR file whose tag says KIND_APPLICATION. app_start
; reads it and the widgets it needs (from its own drive first, then the
; system drive) into memory of its own owner (OWNER_FIRST_APP and on),
; and calls its init with that owner in A. Its windows go on the desktop
; through open_window, which marks each with the owner (W_OWNER).
;
; An application ends when quit, if its windows agree (valid with
; CM_QUIT), or when its last window closes. The ending waits for its
; command to come round (CM_APP_QUIT, CM_APP_ENDED), so none of its code
; is running or on the stack when its memory is freed.
;
; RUN/STOP+RESTORE ends the active window's application without asking,
; for one that hangs. That one, and one that stopped at a BRK, is
; ended without calling anything in it: it may have written over itself.

        .include "event.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "commands.inc"
        .include "controls.inc"
        .include "request.inc"
        .include "tag.inc"
        .include "memory.inc"
        .include "o65.inc"
        .include "hw.inc"
        .include "app.inc"

STATUS_I        = %00000100     ; interrupts off, in a status on the stack

        .export app_start, open_window, app_quit, app_handle_event
        .export app_window_closed, app_nmi, app_brk, desk_menus
        .export app_load, app_run, app_open, error_box
        .export app_stop, app_break, app_tag_lo, app_tag_hi, crash_at
        .export end_asked
        .export desktop_to_self, pop_self, active_owner, slot_name_to_r1

        .import pointer_set
        .importzp r0, r1, r2, self, target, event, vector, ticks
        .import nmi_later, heard        ; the kernel's; sound.s
        .import load_file, system_crash
        .import mem_dispose_owner, message_box, remove
        .import set_state_of, draw_view, clear_event, put_event
        .import call_method, the_desktop, root_view, system_menu, quit_text
        .import redraw_menu_bar, desk_run, default_menus
        .import use_list, skip_name, send_message
        .import error_page, mem_owner_of, redraw
        .import timer_forget, timers_free, full_end, full_owner
        .import owner_end, hooks_end, seg_forget, clip_forget
        .import pending, queue_flush, cursor_forget, reset_current
        .import first_to_target, desk_open, select_target, desk_shell

NAME_MAX        = 16
BOUNCE          = 15            ; frames in which RESTORE again is the same press

        .segment "DATA"

desk_owner: .byte 0             ; the shell's owner, which never ends; or 0
desk_handler: jmp   $0000       ; its routine for the desk's commands, or 0
                                ; (a JMP: no jmp (abs) across a page)
kept_state: .byte $FF           ; the V_STATE bits remove_owned_views leaves:
                                ; all but SF_VISIBLE in an ending by force

        .segment "BSS"

app_tag_lo: .res APPS_MAX       ; each slot's application: its tag, or a
app_tag_hi: .res APPS_MAX       ; high byte of 0 when the slot is free
owner:      .res 1              ; the application being started or ended
argument:   .res 1              ; init gets it in X: app_open's, or 0
app_drive:  .res 1              ; the drive the application is read from
saved_event: .res EVENT_SIZE    ; post's
cannot:     .res 2 * NAME_MAX + 48 ; the message when one cannot start
crash_at:   .res 2              ; app_brk's: where the BRK was
end_asked:  .res 1              ; app_nmi's: the application to end, or 0
asked_at:   .res 1              ; ticks when it was asked

        .segment "RODATA"

; The message's parts, each up to its 0 or "$" (add_text).
cannot_text: .byte KEY_RETURN, "could not be started.", 0
needs_text: .byte KEY_RETURN, "It needs ", 0
room_text:  .byte KEY_RETURN, "Not enough memory for ", 0
no_room_text: .byte KEY_RETURN, "There is not enough memory.", 0
no_file_text: .byte KEY_RETURN, "Its file could not be read.", 0
stopped_text: .byte KEY_RETURN, "has stopped at $"
ended_text: .byte ".", KEY_RETURN, "It has been ended.", KEY_RETURN, 0
out_text:   .byte KEY_RETURN, "has been ended.", 0
hex_digits: .byte "0123456789ABCDEF"
too_many:   .byte "Too many applications are", KEY_RETURN
            .byte "running. Quit one first.", 0
quit_item:  .byte CM_QUIT, 'q', <quit_text, >quit_text ; the system menu's last

        .segment "HICODE"

; ------------------------------------------------------------------------
; Has the application named open something (jump table). One already
; running gets CM_APP_OPEN broadcast to the desktop (info: its owner, then
; the argument) and brings its window forward itself; otherwise it is
; started from the system drive, its init getting the argument in X.
; Keeps self.
;
; @param A  the name, ending in 0, low byte (X high byte)
; @param Y  the argument: what to open, as the application understands
;           (a document's drive, its name in doc_name: sdk/document.inc)
; @return C  set when it could not be started
; ------------------------------------------------------------------------
app_open:
        sty     argument
        ldy     full_owner
        bne     not_now
        sta     r0
        stx     r0 + 1
        jsr     running
        bcc     @tell
        lda     r0
        ldx     r0 + 1
        ldy     SYSTEM_DRIVE
        bcs     start_it                ; always: C set from running

@tell:
        txa
        adc     #OWNER_FIRST_APP        ; C clear from running
        sta     r1
        lda     argument
        sta     r1 + 1
        PUSH_SELF
        jsr     desktop_to_self
        lda     #EV_BROADCAST
        ldx     #CM_APP_OPEN
        jsr     send_message
        clc
        jmp     pop_self

; ------------------------------------------------------------------------
; Loads the application named from a drive and calls its init, or says
; why not in a message box. Keeps self.
;
; @param A  the name, ending in 0, low byte (X high byte)
; @param Y  the drive it is on (SYSTEM_DRIVE: the system's)
; @return C  set when it could not be started; nothing is said when that
;            is because a full-screen application runs
; ------------------------------------------------------------------------
app_start:
        pha
        lda     #0
        sta     argument
        lda     full_owner
        bne     no_start
        pla
start_it:
        jsr     app_load
        bcs     say_error
        ; fall through

; ------------------------------------------------------------------------
; Starts the application app_load read last: rebuilds the system menu,
; then calls its init. Keeps self.
;
; @return C  clear
; ------------------------------------------------------------------------
app_run:
        jsr     build_menu
        ldy     #TAG_INIT
        jsr     call_entry
        clc
        rts

; ------------------------------------------------------------------------
; Shows an error in a message box (jump table: error_box).
;
; @param A  the text, low byte (X high byte)
; @return C  set
; ------------------------------------------------------------------------
error_box:
say_error:
        sta     r1
        stx     r1 + 1
        lda     #MB_OK | MB_ERROR
        jsr     message_box
not_now:
        sec
        rts
no_start:                               ; app_start's, its A on the stack
        pla
        sec
        rts

; ------------------------------------------------------------------------
; Finds a running application by its name. Changes r1.
;
; @param r0  the name, ending in 0
; @return X  its slot; C set when none of that name runs
; ------------------------------------------------------------------------
running:
        ldx     #APPS_MAX - 1
@slot:
        lda     app_tag_hi,x
        beq     @next
        jsr     slot_name_to_r1
        ldy     #0
@char:
        lda     (r1),y
        cmp     (r0),y
        bne     @next
        iny
        cmp     #0
        bne     @char
        clc
        rts
@next:
        dex
        bpl     @slot
        sec
        rts

; ------------------------------------------------------------------------
; Reads an application and its widgets without starting it (app_run
; does), showing the hourglass meanwhile. desk.s reads the shell so at
; boot, while the boot loader reads fast.
;
; @param A  the name, ending in 0, low byte (X high byte)
; @param Y  the drive it is on
; @return C  set when it cannot be started: A/X then the message saying so
; ------------------------------------------------------------------------
app_load:
        sta     r1
        stx     r1 + 1
        lda     #POINTER_BUSY
        jsr     pointer_set             ; keeps Y and r1
        jsr     read_app

        ; The arrow again, A, X and C kept.
        php
        pha
        txa
        pha
        lda     #POINTER_ARROW
        jsr     pointer_set
        pla
        tax
        pla
        plp
        rts

; ------------------------------------------------------------------------
; Reads an application and its widgets for app_load, with its result, in
; the first free slot.
;
; @param r1  the name
; @param Y   the drive
; ------------------------------------------------------------------------
read_app:
        sty     app_drive
        ldx     #0
@slot:
        lda     app_tag_hi,x
        beq     @free
        inx
        cpx     #APPS_MAX
        bcc     @slot
        lda     #<too_many              ; C set
        ldx     #>too_many
        rts

@free:
        txa
        ora     #OWNER_FIRST_APP        ; the slot is below it
        sta     owner
        jsr     make_message

        lda     #KIND_APPLICATION
        ldx     app_drive
        ldy     owner
        jsr     load_file
        bcc     @widgets
        cmp     #O65_NO_ROOM
        bne     @cannot
        lda     #<no_room_text
        ldx     #>no_room_text
        jsr     append
@cannot:
        lda     #<cannot
        ldx     #>cannot
        sec
        rts

@widgets:
        ; All its widgets, or it does not start.
        sta     r1
        stx     r1 + 1
        pha
        txa
        pha
        ldy     #TAG_APPLICATION
        jsr     skip_name
        ldx     app_drive
        jsr     use_list
        bcs     @no_widget

        jsr     owner_slot
        pla
        sta     app_tag_hi,x
        pla
        sta     app_tag_lo,x
        clc
        rts

@no_widget:
        jsr     add_needs
        pla
        pla
        ldy     owner
        jsr     mem_dispose_owner
        jmp     @cannot

; ------------------------------------------------------------------------
; Makes the message that an application stopped, where, and was ended.
;
; @param r1  the name, ending in 0
; ------------------------------------------------------------------------
make_stopped:
        ldy     #0
        jsr     add_name
        lda     #<stopped_text
        ldx     #>stopped_text
        jsr     add_text
        jsr     add_crash_at
        lda     #<ended_text
        ldx     #>ended_text
        jmp     add_text

; ------------------------------------------------------------------------
; Makes the message that an application could not be started.
;
; @param r1  the name, ending in 0
; ------------------------------------------------------------------------
make_message:
        ldy     #0
        jsr     add_name
        lda     #<cannot_text
        ldx     #>cannot_text
        ; fall through

; ------------------------------------------------------------------------
; Adds a text to the message in cannot, up to its 0 or "$" inclusive.
;
; @param A  the text, low byte (X high byte)
; @param Y  where in cannot it goes
; @return Y  where the next goes
; ------------------------------------------------------------------------
add_text:
        sta     r2
        stx     r2 + 1
        tya
        tax
copy_text:
        ldy     #0
@char:
        lda     (r2),y
        sta     cannot,x
        beq     @done
        inx
        iny
        cmp     #'$'
        bne     @char
@done:
        txa
        tay
        rts

; ------------------------------------------------------------------------
; Adds a text at the end of the message so far, as add_text.
;
; @param A  the text, low byte (X high byte)
; @return Y  where the next goes
; ------------------------------------------------------------------------
append:
        sta     r2
        stx     r2 + 1
        ldx     #$FF
@end:
        inx
        lda     cannot,x
        bne     @end
        beq     copy_text

; ------------------------------------------------------------------------
; Adds the missing widget to the message: "It needs" and its name, or
; "Not enough memory for" and its name.
;
; @param A  the widget's name, low byte (X high byte)
; @param Y  why it could not be read (use_list's): O65_NO_ROOM, or else
; ------------------------------------------------------------------------
add_needs:
        sta     r1
        stx     r1 + 1
        lda     #<needs_text
        ldx     #>needs_text
        cpy     #O65_NO_ROOM
        bne     @text
        lda     #<room_text
        ldx     #>room_text
@text:
        jsr     append
        ; fall through

; ------------------------------------------------------------------------
; Adds a name to the message in cannot, at most NAME_MAX characters of
; it, and a 0.
;
; @param r1  the name, ending in 0
; @param Y   where in cannot it goes
; @return Y  where the 0 is
; ------------------------------------------------------------------------
add_name:
        tya
        tax
        ldy     #0
@char:
        lda     (r1),y
        beq     @end
        sta     cannot,x
        inx
        iny
        cpy     #NAME_MAX
        bcc     @char
        lda     #0
@end:
        sta     cannot,x
        txa
        tay
        rts

; ------------------------------------------------------------------------
; Calls an entry point of the tag of the application owner, with the
; owner in A and argument in X. Keeps self.
;
; @param Y  TAG_INIT or TAG_QUIT
; ------------------------------------------------------------------------
call_entry:
        PUSH_SELF
        jsr     owner_slot
        lda     app_tag_lo,x
        sta     r0
        lda     app_tag_hi,x
        sta     r0 + 1
        lda     (r0),y
        sta     vector
        iny
        lda     (r0),y
        sta     vector + 1
        lda     owner
        ldx     argument                ; init's, from app_open
        jsr     @call
        jmp     pop_self
@call:
        jmp     (vector)

; ------------------------------------------------------------------------
; Puts an application's window on the desktop in front, every command
; enabled in its command set if it has one (jump table). Keeps self.
;
; @param A  the window, put together (window_init), low byte (X high byte)
; @param Y  its application's owner, as init got it
; ------------------------------------------------------------------------
open_window:
        sta     target
        stx     target + 1
        tya
        ldy     #W_OWNER
        sta     (target),y

        ldy     #W_COMMANDS
        lda     (target),y
        sta     r1
        iny
        lda     (target),y
        sta     r1 + 1
        ora     r1
        beq     @open
        ldy     #31
        lda     #$FF
@enable:
        sta     (r1),y
        dey
        bpl     @enable
@open:
        jmp     desk_open

; ------------------------------------------------------------------------
; A window of an application was closed (window.s): if it was the last,
; the application ends once its code is done.
;
; @param A  the application's owner
; ------------------------------------------------------------------------
app_window_closed:
        tay
        lda     #CM_APP_ENDED
        .byte   $2C                     ; BIT abs (of RAM): skips the LDA below

; ------------------------------------------------------------------------
; Asks for an application to be quit once its code is done (jump table);
; it ends if its windows agree.
;
; @param Y  its owner
; ------------------------------------------------------------------------
app_quit:
        lda     #CM_APP_QUIT
        ; fall through

; ------------------------------------------------------------------------
; Puts a command in front of the coming events, an owner as its info.
; Keeps event.
;
; @param A  the command
; @param Y  the owner
; ------------------------------------------------------------------------
post:
        ldx     #EVENT_SIZE - 1
@save:
        pha
        lda     event,x
        sta     saved_event,x
        pla
        dex
        bpl     @save

        sta     event + EVENT_COMMAND
        sty     event + EVENT_INFO
        lda     #0
        sta     event + EVENT_INFO + 1
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        jsr     put_event

        ldx     #EVENT_SIZE - 1
@restore:
        lda     saved_event,x
        sta     event,x
        dex
        bpl     @restore
        rts

; ------------------------------------------------------------------------
; The shell gives the desk's menus (jump table), shown while no window
; has its own, and the routine for commands no window took. The shell
; never ends, except by RUN/STOP+RESTORE.
;
; @param A   the menu list, low byte (X high byte); 0: none
; @param r1  the routine, called with the command in event; 0: none
; @param Y   its owner
; ------------------------------------------------------------------------
desk_menus:
        sta     default_menus
        stx     default_menus + 1
        sty     desk_owner
        lda     r1
        sta     desk_handler + 1
        lda     r1 + 1
        sta     desk_handler + 2
        jmp     build_menu              ; now without the shell

; ------------------------------------------------------------------------
; Moves self to the view a field of self points at.
;
; @param Y  the field: G_FIRST or V_NEXT
; @return Z  set when there is none (self is then 0)
; ------------------------------------------------------------------------
next_link:
        lda     (self),y
        tax
        iny
        lda     (self),y
        sta     self + 1
        stx     self
        ora     self
        rts

; ------------------------------------------------------------------------
; Tells whether self is a window of the application owner.
;
; @return Z  set when it is
; ------------------------------------------------------------------------
owns_self:
        ldy     #V_OPTIONS
        lda     (self),y
        and     #OF_GROUP
        beq     @no
        ldy     #W_OWNER
        lda     (self),y
        cmp     owner
        rts
@no:
        lda     #1                      ; Z clear
        rts

; ------------------------------------------------------------------------
; Finds an application's frontmost window on the desktop. Keeps self.
;
; @param A  its owner, put in owner
; @return target  the window; C set when it has none
; ------------------------------------------------------------------------
first_window:
        sta     owner
        PUSH_SELF
        jsr     desktop_to_self
        ldy     #G_FIRST
@link:
        jsr     next_link
        sec
        beq     pop_self                ; none
        jsr     owns_self
        beq     @found
        ldy     #V_NEXT
        bne     @link
@found:
        lda     self
        sta     target
        lda     self + 1
        sta     target + 1
        clc
        ; fall through

; ------------------------------------------------------------------------
; Takes self back from the stack (POP_SELF) and returns, flags kept but
; N and Z: the tail of routines that keep self.
; ------------------------------------------------------------------------
pop_self:
        POP_SELF
        rts

; ------------------------------------------------------------------------
; The system's commands for applications, after the program's views had
; the event: Quit, an application's quitting or ending, and bringing one
; forward from the system menu.
; ------------------------------------------------------------------------
app_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        ldx     event + EVENT_INFO      ; before clear_event (which keeps X) takes it
        lda     event + EVENT_COMMAND
        cmp     #CM_QUIT
        beq     @quit
        cmp     #CM_APP_QUIT
        beq     @app_quit
        cmp     #CM_APP_ENDED
        beq     @ended
        sbc     #CM_APP_FIRST           ; one less below CM_APP_ENDED (C clear):
                                        ; still far past APPS_MAX
        cmp     #APPS_MAX
        bcc     @bring

        ; Any other goes to the shell.
        lda     desk_handler + 2
        beq     @done
        jmp     desk_handler
@done:
        rts

@bring:
        adc     #OWNER_FIRST_APP        ; C clear
        tax
        jsr     clear_event
        txa
        jsr     first_window
        bcs     @done
        jmp     select_target
@ended:
        jsr     clear_event
        txa
        cmp     desk_owner              ; the shell is not ended when its
        beq     @done                   ; windows close
        jsr     first_window            ; owner the application
        bcs     end_app                 ; it has no windows left
        rts
@quit:
        jsr     clear_event
        jsr     active_owner
        bne     ask_to_end
        rts
@app_quit:
        jsr     clear_event
        txa
        ; fall through

; ------------------------------------------------------------------------
; Ends an application if each of its windows agrees (valid with
; CM_QUIT, which may ask about unsaved work).
;
; @param A  its owner
; ------------------------------------------------------------------------
ask_to_end:
        cmp     desk_owner              ; the shell is not quit
        bne     @ask
        rts
@ask:
        sta     owner
        PUSH_SELF
        jsr     desktop_to_self
        ldy     #G_FIRST
@link:
        jsr     next_link
        beq     @agreed
        jsr     owns_self
        bne     @next
        lda     #CM_QUIT
        METHOD  CLASS_VALID
        bcs     pop_self                ; refused
@next:
        ldy     #V_NEXT
        bne     @link
@agreed:
        POP_SELF
        ; fall through

; ------------------------------------------------------------------------
; Ends the application owner, which is not the shell: calls its quit,
; then remove_app. Keeps self.
; ------------------------------------------------------------------------
end_app:
        jsr     owner_slot
        lda     app_tag_hi,x
        beq     @gone                   ; ended already
        lda     #POINTER_ARROW          ; whatever shape it left
        jsr     pointer_set
        ldy     #TAG_QUIT
        jsr     call_entry
        jmp     remove_app
@gone:
        rts

; ------------------------------------------------------------------------
; Ends the application owner without calling it: removes its windows,
; frees its memory and slot, and takes it off the system menu. Keeps self.
; ------------------------------------------------------------------------
remove_app:
        lda     owner
        jsr     full_end                ; before anything is drawn
        ldy     owner                   ; nor may its hooks draw any more
        jsr     hooks_end
        lda     owner
        cmp     desk_owner
        bne     @not_desk

        ; Forgets the shell's menus and routine (its high byte is the one
        ; looked at), as its code is removed.
        lda     #0
        sta     desk_owner
        sta     desk_handler + 2
        sta     default_menus
        sta     default_menus + 1
@not_desk:
        PUSH_SELF
@window:
        lda     owner
        jsr     first_window
        bcs     @memory
        jsr     desktop_to_self
        jsr     remove
        lda     target
        sta     self
        lda     target + 1
        sta     self + 1
        METHOD  CLASS_SHUTDOWN
        jmp     @window

@memory:
        jsr     remove_owned_views
        jsr     clip_forget

        jsr     owner_slot
        jsr     seg_forget
        ldy     owner
        jsr     owner_end
        jsr     owner_slot
        lda     #0
        sta     app_tag_hi,x
        jsr     timer_forget
        lda     owner
        eor     end_asked
        bne     @not_asked
        sta     end_asked               ; as asked
@not_asked:
        jsr     build_menu
        jmp     pop_self

; ------------------------------------------------------------------------
; Removes from the desktop every view in the memory of the application
; owner (the shell's drive icons), as its memory is about to go. In an
; ending by force its windows too: made invisible first (kept_state), so
; that taking them out calls nothing of theirs. Changes self, target and
; r0 to r2.
; ------------------------------------------------------------------------
remove_owned_views:
        jsr     desktop_to_self
@first:
        jsr     first_to_target
        beq     @done
@view:
        lda     target
        ldx     target + 1
        jsr     mem_owner_of
        bcs     @next
        cmp     owner
        bne     @next
        ldy     #V_STATE
        lda     (target),y
        and     kept_state
        sta     (target),y
        jsr     remove
        jmp     @first                  ; the list changed: from the start
@next:
        jsr     next_target
        bne     @view
@done:
        rts

; ------------------------------------------------------------------------
; Removes every modal view from the desktop (dialogs a broken application
; left running).
; ------------------------------------------------------------------------
remove_modal:
        jsr     desktop_to_self
        jsr     first_to_target
        beq     @done
@view:
        ldy     #V_STATE
        lda     (target),y
        and     #SF_MODAL
        bne     @modal
        jsr     next_target
        bne     @view
@done:
        rts
@modal:
        lda     #SF_MODAL
        ldx     #0
        jsr     set_state_of
        jsr     remove
        jmp     remove_modal

; ------------------------------------------------------------------------
; Moves target to the view behind it.
;
; @return Z  set when there is none (target is then 0)
; ------------------------------------------------------------------------
next_target:
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y
        sta     target + 1
        stx     target
        ora     target
        rts

; ------------------------------------------------------------------------
; Points self at the desktop.
; ------------------------------------------------------------------------
desktop_to_self:
        lda     the_desktop
        sta     self
        lda     the_desktop + 1
        sta     self + 1
        rts

; ------------------------------------------------------------------------
; Finds the owner of the frontmost selected application window (one under
; a modal dialog stays selected). Uses only r0.
;
; @return A  its owner; Z set when there is none
; ------------------------------------------------------------------------
active_owner:
        lda     the_desktop
        sta     r0
        lda     the_desktop + 1
        sta     r0 + 1
        ldy     #G_FIRST
@link:
        lda     (r0),y
        tax
        iny
        lda     (r0),y
        sta     r0 + 1
        stx     r0
        ora     r0
        beq     @done
        ldy     #V_OPTIONS
        lda     (r0),y
        and     #OF_GROUP
        beq     @next
        ldy     #V_STATE
        lda     (r0),y
        and     #SF_SELECTED
        beq     @next
        ldy     #W_OWNER
        lda     (r0),y
        bne     @done
@next:
        ldy     #V_NEXT
        bne     @link
@done:
        rts

; ------------------------------------------------------------------------
; Rebuilds the system menu: About, each running application (choosing
; one brings it forward) but the shell, which is the desktop to the user,
; then Quit; and draws the bar. Changes r1.
; ------------------------------------------------------------------------
build_menu:
        lda     #<(system_menu + MENU_ITEMS + 2 * ITEM_SIZE)
        sta     r0
        lda     #>(system_menu + MENU_ITEMS + 2 * ITEM_SIZE)
        sta     r0 + 1
        lda     #2                      ; About and its line
        sta     system_menu + MENU_COUNT

        ldx     #0
@slot:
        lda     app_tag_hi,x
        beq     @next
        txa
        clc
        adc     #OWNER_FIRST_APP
        cmp     desk_owner
        beq     @next
        jsr     slot_name_to_r1
        txa
        clc
        adc     #CM_APP_FIRST
        ldy     #ITEM_COMMAND
        sta     (r0),y
        lda     #0
        iny
        sta     (r0),y
        lda     r1                      ; the tag's name
        iny
        sta     (r0),y
        lda     r1 + 1
        iny
        sta     (r0),y
        jsr     next_item
@next:
        inx
        cpx     #APPS_MAX
        bcc     @slot

        ; A line after the applications, if there are any; then Quit.
        lda     system_menu + MENU_COUNT
        cmp     #3
        bcc     @quit
        ldy     #ITEM_SIZE - 1
        lda     #0
@line:
        sta     (r0),y
        dey
        bpl     @line
        jsr     next_item
@quit:
        ldy     #ITEM_SIZE - 1
@item:
        lda     quit_item,y
        sta     (r0),y
        dey
        bpl     @item
        inc     system_menu + MENU_COUNT
        jmp     redraw_menu_bar

; ------------------------------------------------------------------------
; Moves r0 to the next item, and counts the one written.
; ------------------------------------------------------------------------
next_item:
        lda     r0
        clc
        adc     #ITEM_SIZE
        sta     r0
        bcc     @count
        inc     r0 + 1
@count:
        inc     system_menu + MENU_COUNT
        rts

; ------------------------------------------------------------------------
; RUN/STOP+RESTORE, when an interrupt ends (irq.s): ends the active window's
; application, the one the event loop noted last (heard: the windows' list
; may be half linked now). At once when that came in its own code: none
; of the system's work is half done then. Else that goes on first, and
; this is called again (nmi_later) until it is in that code, or get_event
; is called. The keys once more, not just RESTORE bouncing, and it ends
; wherever that is.
;
; In the code of any application with interrupts off, it is that one that
; ends, at once: when the next raster interrupt waits already, half a frame
; later at least, it hangs there, in a frame hook most likely, and nothing
; else goes on, ticks neither.
;
; @param C  clear: the keys; set: called again
; ------------------------------------------------------------------------
app_nmi:
        pha
        txa
        pha
        tya
        pha
        bcs     @look
        tsx
        lda     $0104,x                 ; the status, under Y, X and A
        and     #STATUS_I
        beq     @asked
        lda     VIC_IRQ
        lsr                             ; the raster's
        bcc     @asked
        ldy     #APPS_MAX - 1
@hangs:
        lda     app_tag_hi,y
        beq     @other
        jsr     in_its_code
        bcc     @end_y
@other:
        dey
        bpl     @hangs
@asked:
        lda     end_asked
        bne     @once_more
        lda     heard
        sec
        sbc     #OWNER_FIRST_APP
        cmp     #APPS_MAX
        bcs     @go_on                  ; none
        tax
        lda     app_tag_hi,x
        beq     @go_on                  ; it has just ended
        lda     ticks
        sta     asked_at
        lda     heard
        sta     end_asked
@look:
        lda     end_asked
        beq     @go_on                  ; it ended meanwhile
        and     #OWNER_FIRST_APP - 1
        tay
        jsr     in_its_code
        bcc     @end_y
        pla
        tay
        pla
        tax
        pla
        jmp     nmi_later
@once_more:
        lda     ticks
        sec
        sbc     asked_at
        cmp     #BOUNCE
        bcc     @look
        ldy     end_asked
@end_y:
        tya
        ora     #OWNER_FIRST_APP        ; a slot, or its owner
        tay
        jmp     app_break
@go_on:
        pla
        tay
        pla
        tax
        pla
        rti

; ------------------------------------------------------------------------
; Tells whether the interrupt came in the code of an application: in the
; block its tag starts, whose size is in front of it. (mem_owner_of is
; not for an interrupt.) Its segments' code counts as the system's.
;
; @param Y  its slot
; @return C  clear when it did. Keeps Y.
; ------------------------------------------------------------------------
in_its_code:
        tya
        pha
        lda     r0
        pha
        lda     r0 + 1
        pha
        lda     app_tag_lo,y
        sec
        sbc     #HEADER
        sta     r0
        lda     app_tag_hi,y
        sbc     #0
        sta     r0 + 1

        ; The address, past r0, Y, our return address, Y, X, A and the
        ; status: less the block's, below its size?
        tsx
        lda     $010A,x
        sec
        sbc     r0
        pha                             ; no variable: an NMI may come here too
        lda     $010B,x
        sbc     r0 + 1
        tax
        pla
        ldy     #H_SIZE
        cmp     (r0),y
        iny
        txa
        sbc     (r0),y
        pla
        sta     r0 + 1
        pla
        sta     r0
        pla
        tay
        rts

; ------------------------------------------------------------------------
; Ends an application, which may hang, from anywhere: resets the stack,
; removes modal dialogs and the application, redraws and restarts the
; event loop.
;
; @param Y  its owner
; ------------------------------------------------------------------------
app_break:
        sty     owner
        ldx     #$FF
        txs
        cld
end_owner:
        jsr     take_out
        ; fall through

; ------------------------------------------------------------------------
; Goes on without the application that was ended: without a shell nothing
; can be started, so it is read again, painting first (the loop would
; paint only after).
; ------------------------------------------------------------------------
go_on:
        lda     desk_owner
        bne     @run
        jsr     redraw
        jmp     desk_shell
@run:
        jmp     desk_run

; ------------------------------------------------------------------------
; Removes the application owner without calling it, and modal dialogs, and
; redraws. The events waiting and the one put back were for it, and the
; cursor was perhaps its. The view in front then is made current, as hiding
; the application's would have done.
; ------------------------------------------------------------------------
take_out:
        jsr     timers_free
        lda     #0
        sta     pending
        jsr     queue_flush             ; keys meant for it, or for the error page
        jsr     cursor_forget
        lda     #POINTER_ARROW
        jsr     pointer_set
        lda     #$FF ^ SF_VISIBLE
        sta     kept_state
        jsr     remove_owned_views
        lda     #$FF
        sta     kept_state
        jsr     remove_modal
        jsr     remove_app

        ; What a program was given that was still being loaded: all that
        ; each slot without one has.
        ldy     #OWNER_FIRST_APP + APPS_MAX - 1
@slot:
        lda     app_tag_hi - OWNER_FIRST_APP,y
        bne     @next
        tya
        pha
        jsr     owner_end
        pla
        tay
@next:
        dey
        cpy     #OWNER_FIRST_APP
        bcs     @slot
        jsr     desktop_to_self
        jsr     reset_current
        lda     root_view
        sta     self
        lda     root_view + 1
        sta     self + 1
        ldy     #G_END
        lda     #0
        sta     (self),y
        jsr     draw_view
        jsr     redraw_menu_bar
        cli
        rts

; ------------------------------------------------------------------------
; A BRK, called by the kernel on a new stack (irq.s). In an application's
; memory, the error page says which one stopped and it is ended as by
; RUN/STOP+RESTORE; anywhere else the system is broken (system_crash).
;
; mem_lock comes here too, when a block out in expansion memory has no
; room to come back: the address is then its caller's JSR, not a BRK. The
; application cannot go on without the block, but that is no crash: it is
; ended, and a message box says why.
;
; @param A  where the BRK (or JSR) was, low byte (X high byte)
; ------------------------------------------------------------------------
app_brk:
        sta     crash_at
        stx     crash_at + 1

        jsr     mem_owner_of
        bcs     @system
        cmp     #OWNER_FIRST_APP
        bcc     @system
        pha
        lda     crash_at
        sta     r0
        lda     crash_at + 1
        sta     r0 + 1
        ldy     #0
        lda     (r0),y
        beq     @why                    ; a BRK: STOP_FAULT
        lda     #STOP_NO_ROOM
@why:
        tax
        pla
        tay
        txa
        .assert STOP_FAULT = 0, error, "a BRK's byte is STOP_FAULT"
        jmp     app_stop

@system:
        lda     crash_at
        ldx     crash_at + 1
        jmp     system_crash

; ------------------------------------------------------------------------
; Ends an application that cannot go on, from anywhere, saying why: on
; the error page for STOP_FAULT, else in a message box.
;
; @param A  why: STOP_
; @param Y  its owner
; @param crash_at  where it was, for STOP_FAULT
; ------------------------------------------------------------------------
app_stop:
        ldx     #$FF
        txs
        cld
        sty     owner
        pha
        jsr     tag_name_to_r1
        pla
        bne     @say
        jsr     make_stopped
        lda     owner                   ; its characters may not be letters
        jsr     full_end
        ldy     owner                   ; it may have stopped in a frame hook
        jsr     hooks_end

        ; The error page, interrupts on (the keys come through them).
        cli
        lda     #<cannot
        ldx     #>cannot
        jsr     error_page
        jmp     end_owner

@say:
        pha
        ldy     #0
        jsr     add_name
        lda     #<out_text
        ldx     #>out_text
        jsr     add_text
        pla
        lsr                             ; C set: STOP_NO_ROOM
        .assert STOP_NO_ROOM = 1 && STOP_NO_FILE = 2, error, "app_stop's lsr"
        lda     #<no_file_text
        ldx     #>no_file_text
        bcc     @reason
        lda     #<no_room_text
        ldx     #>no_room_text
@reason:
        jsr     append
        jsr     take_out                ; first: the box needs room too
        lda     #<cannot
        ldx     #>cannot
        jsr     say_error
        jmp     go_on

; ------------------------------------------------------------------------
; Points r1 at the name in the tag of the application owner. Changes X.
; ------------------------------------------------------------------------
tag_name_to_r1:
        jsr     owner_slot
        ; fall through

; ------------------------------------------------------------------------
; Points r1 at the name in the tag of a slot. Keeps X and Y.
;
; @param X  the slot
; ------------------------------------------------------------------------
slot_name_to_r1:
        lda     app_tag_lo,x
        clc
        adc     #TAG_APPLICATION
        sta     r1
        lda     app_tag_hi,x
        adc     #0
        sta     r1 + 1
        rts

; ------------------------------------------------------------------------
; Sets X to the slot of the application owner.
; ------------------------------------------------------------------------
owner_slot:
        lda     owner
        and     #OWNER_FIRST_APP - 1
        tax
        rts

; ------------------------------------------------------------------------
; Adds crash_at to the message in cannot, as four hexadecimal digits.
;
; @param Y  where in cannot it goes
; @return Y  where the next goes
; ------------------------------------------------------------------------
add_crash_at:
        lda     crash_at + 1
        jsr     add_hex
        lda     crash_at
        ; fall through

; ------------------------------------------------------------------------
; Adds a byte to the message in cannot, as two hexadecimal digits.
;
; @param A  the byte
; @param Y  where in cannot it goes
; @return Y  where the next goes
; ------------------------------------------------------------------------
add_hex:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr     @digit
        pla
@digit:
        and     #$0F
        tax
        lda     hex_digits,x
        sta     cannot,y
        iny
        rts
