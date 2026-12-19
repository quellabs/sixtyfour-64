; The jump table's entries, in order (docs/plan.md, "Objects in machine
; code"): each a JMP at $0400 + 3 * its number. Entries are only ever
; added at the end, raising API_VERSION (tag.inc), so files built for an
; older table keep working.
;
; Whoever includes this defines J: the system as a JMP to the routine,
; an application (sixtyfour.inc) as the routine's address in the table.

        ; The allocator (src/kernel/memory.s); each changes r0 to r3.
        J       mem_new_block           ; A/X size, Y owner: A/X data, C no room
        J       mem_dispose_block       ; A/X data
        J       mem_new_handle          ; A/X size, Y owner: A/X handle, C no room
        J       mem_dispose_handle      ; A/X handle
        J       mem_reallocate          ; A/X size, r1 handle: C no room
        J       mem_lock                ; A/X handle
        J       mem_unlock              ; A/X handle
        J       mem_purgeable           ; A/X handle
        J       mem_unpurgeable         ; A/X handle
        J       mem_compact
        J       mem_largest             ; A/X the largest free block

        ; The pointer (src/kernel/pointer.s), for pointer extensions' interrupt
        ; routines: they use no zero page and keep nothing but the pointer.
        J       pointer_move            ; A across, Y down, signed
        J       pointer_buttons         ; A the BUTTON_ bits a device holds
        J       pointer_port1           ; A control port 1's lines, 1 = active

        ; Requests (src/io/io.s, request.inc).
        J       begin_io                ; A/X the request
        J       do_io                   ; A/X the request: A its RQ_ERROR
        J       io_reply                ; A/X the request (for extensions)

        ; Views and groups (view.s, group.s, view.inc): each works on the
        ; view in self and keeps it, unless said otherwise.
        J       call_method             ; Y a CLASS_ entry; A and X its arguments
        J       insert                  ; target in front of self's views
        J       remove                  ; target out of self
        J       select                  ; self, in its owner
        J       select_next             ; A 0 forwards, else backwards
        J       draw_view               ; self, again (changes r0)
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
        J       end_modal               ; A the command self's modal view ends with
        J       exec_view               ; target run modally in self: A its command

        ; Commands (program.s, commands.inc).
        J       enable_command          ; A the command
        J       disable_command         ; A the command
        J       command_enabled         ; A the command: C set when it is
        J       enable_all_commands
        J       save_commands           ; r1 where to (32 bytes)
        J       load_commands           ; r1 the set (32 bytes)
        J       cursor_start            ; self's blinking cursor, shown
        J       cursor_stop

        ; Applications (app.s).
        J       open_window             ; A/X a window, Y the owner init got
        J       app_quit                ; Y the owner: quit, when its windows agree
        J       memo_reset              ; self a memo: new text put in

        ; Libraries and widgets (library.s); also named widget_find, ...
        J       lib_find                ; A/X a name: A/X its entries, r1 its classes
        J       lib_use                 ; A/X a name: the same, read if need be; C failed
        J       lib_release             ; A/X a name

        ; For views of programs' own: drawing, the mouse, messages.
        J       buf_fill                ; A code, X colour, Y count: from buf_at on
        J       buf_text                ; r0 text, A bits to add, X colour: from buf_at on
        J       write_row               ; A column, X row, Y cells: the buffer into self
        J       mouse_rel               ; rel_x, rel_y: the mouse in self
        J       get_event               ; the next event, into event
        J       send_message            ; A type, X command, r1 info: to self at once

        ; The shell's (step 7g).
        J       app_start               ; A/X a name: starts that application; C failed
        J       desk_menus              ; A/X menu list, r1 handler, Y owner: the desk's
        J       drive_known             ; A a device: C clear when a drive answered

        ; Arithmetic (math.s): whole numbers, unsigned.
        J       mul8                    ; A times X: A/X the product
        J       mul32                   ; r0r1 times r2r3: r0r1; C too large
        J       div32                   ; r0r1 by r2r3: r0r1, r2r3 the rest; C by 0

        ; Starting applications with something to open (app.s), and the
        ; shell's views on the desktop (desk.s).
        J       app_open                ; A/X a name, Y an argument: started, or told
        J       desk_add                ; target a view: on the desktop, behind windows

        ; API_VERSION 2: what nearly every program needs, once in the system.
        J       message_owner           ; A a command: broadcast to self's owner, self the info
        J       upper                   ; A a character: in capitals if a letter
        J       text_length             ; r1 a text ending in 0: A its length; keeps X
        J       dos_status              ; A a drive: r1 its status as text; C an error
        J       dos_command             ; A a drive, r1 the command, Y its length: as dos_status
        J       error_box               ; A/X a text: shown with OK as an error; C set
        J       draw_view_of            ; A/X a view: drawn again; self kept, target changed
        J       target_call             ; A/X a routine: called with self target; self kept

        ; API_VERSION 3: for storage extensions.
        J       io_queue                ; A/X a request, r1 a queue: put at its end
