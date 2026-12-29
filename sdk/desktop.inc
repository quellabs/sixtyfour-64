; The desktop's jump table's entries, in order (docs/plan.md, "The kernel
; on its own"): the main program DESKTOP's (src/tv, src/desk), each a JMP
; at MAIN_ROOM + 3 * its number. The first two are the kernel's to call
; (tag.inc's MAIN_NMI and MAIN_BRK). Entries are only ever added at the
; end, raising API_VERSION (tag.inc).
;
; Whoever includes this defines J: the desktop as a JMP to the routine
; (src/desk/room.s), an application (sixtyfour.inc) as the routine's
; address in the table.

        ; The kernel's: RUN/STOP+RESTORE and a BRK (app.s).
        J       app_nmi
        J       app_brk

        ; Views and groups (view.s, group.s, view.inc): each works on the
        ; view in self and keeps it, unless said otherwise.
        J       call_method             ; Y a CLASS_ entry; A and X its arguments
        J       insert                  ; target in front of self's views
        J       remove                  ; target out of self
        J       select                  ; self, in its owner
        J       select_next             ; A 0 forwards, else backwards
        J       draw_view               ; self, again (changes r0)
        J       draw_view_of            ; A/X a view: drawn again; self kept, target changed
        J       target_call             ; A/X a routine: called with self target; self kept
        J       clear_event             ; event taken
        J       put_event               ; event the next one again
        J       view_draw               ; a class's entries, for programs'
        J       view_handle_event       ; own classes to build on
        J       view_set_state
        J       view_change_bounds
        J       view_valid
        J       view_shutdown
        J       group_handle_event
        J       group_set_state
        J       group_change_bounds
        J       group_valid

        ; Windows, dialogs and message boxes (window.s, dialog.s,
        ; window.inc, controls.inc).
        J       window_init             ; self's frame put in
        J       window_handle_event
        J       window_set_state
        J       dialog_run              ; A/X the dialog: A the command it ended with
        J       message_box             ; r1 the text, A MB_ bits: A the command
        J       error_box               ; A/X a text: shown with OK as an error; C set
        J       end_modal               ; A the command self's modal view ends with
        J       exec_view               ; target run modally in self: A its command

        ; Commands and events (program.s, commands.inc).
        J       enable_command          ; A the command
        J       disable_command         ; A the command
        J       command_enabled         ; A the command: C set when it is
        J       enable_all_commands
        J       save_commands           ; r1 where to (32 bytes)
        J       load_commands           ; r1 the set (32 bytes)
        J       cursor_start            ; self's blinking cursor, shown
        J       cursor_stop
        J       get_event               ; the next event, into event
        J       send_message            ; A type, X command, r1 info: to self at once
        J       message_owner           ; A a command: broadcast to self's owner, self the info

        ; For views of programs' own: drawing, the mouse, text.
        J       buf_fill                ; A code, X colour, Y count: from buf_at on
        J       buf_text                ; r0 text, A bits to add, X colour: from buf_at on
        J       write_row               ; A column, X row, Y cells: the buffer into self
        J       mouse_rel               ; rel_x, rel_y: the mouse in self
        J       upper                   ; A a character: in capitals if a letter
        J       strlen                  ; r1 a text ending in 0: A its length; keeps X

        ; Applications and the shell (app.s, desk.s).
        J       open_window             ; A/X a window, Y the owner init got
        J       app_quit                ; Y the owner: quit, when its windows agree
        J       app_start               ; A/X a name: starts that application; C failed
        J       app_open                ; A/X a name, Y an argument: started, or told
        J       desk_menus              ; A/X menu list, r1 handler, Y owner: the desk's
        J       desk_add                ; target a view: on the desktop, behind windows

        ; The pointer (pointer.s), from API_VERSION 8.
        J       pointer_set             ; A a POINTER_ shape (POINTER_OWN: r1 its data)

        ; Drawing a part (view.s, draw.s), from API_VERSION 13.
        J       draw_part               ; r0 a part of self, in its coordinates: drawn again
        J       clip_of                 ; r0 where to: in a draw, the part of self drawn

        ; Timer events (timer.s), from API_VERSION 16.
        J       timer_set               ; A/X a view, Y frames (0: stop): CM_TIMER so often; C no application's

        ; The settings (settings.s), from API_VERSION 18.
        J       settings_use            ; A/X a settings file as read (settings.inc): used from now on

        ; Full-screen applications (fullscreen.s), from API_VERSION 19.
        J       screen_take             ; A/X a FULL_WINDOW, Y the owner init got: the screen its own; C not (another has it)

        ; Segments (libraries/segments.s, segment.inc), from API_VERSION 20;
        ; each works on those of the application it is called from, which
        ; needs the library SEGMENTS: it writes these three.
        J       seg_call                ; SEG_CALL: the segment's and the entry's number follow the JSR
        J       seg_hold                ; A a number: kept in memory, with its data
        J       seg_let_go              ; the one held no longer

        ; The clipboard (clip.s, clipboard.inc), from API_VERSION 22; both
        ; calls of a pair within one event.
        J       clip_new                ; A/X the text's bytes, r0 the own part's, Y a CLIP_: A/X a new one's header; C no room
        J       clip_done               ; the new one takes the old one's place
        J       clip_open               ; A/X the header, to read from; C empty, or no room
        J       clip_close              ; read

        ; The blinking cursor's cell (program.s), from API_VERSION 28.
        J       cursor_at               ; in a draw: X the column, A the row of self's cursor: its blink reverses that cell, with no draw

        ; Windows with a document (document.s, docwindow.inc), from
        ; API_VERSION 33.
        J       doc_open                ; self the window, Y the owner init got: opened, with the document it was started with

        ; Ending an application that cannot go on (app.s, app.inc), for
        ; libraries, from API_VERSION 35; neither returns.
        J       app_stop                ; A why (STOP_), Y its owner, r1 where it was: ended, and said
        J       app_break               ; Y its owner: ended, nothing said
