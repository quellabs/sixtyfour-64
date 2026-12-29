; The kernel's jump table's entries, in order (docs/plan.md, "The kernel
; on its own"): each a JMP at $0400 + 3 * its number. What every program
; on the kernel has, the desktop or a game: memory, requests, loading,
; libraries, events, the error page. Entries are only ever added at the
; end, raising API_VERSION (tag.inc), so files built for an older table
; keep working. The main program's entries (the desktop's: desktop.inc)
; are a table of their own, at MAIN_ROOM.
;
; Whoever includes this defines J: the kernel as a JMP to the routine, a
; program (sixtyfour.inc) as the routine's address in the table.

        ; The allocator (src/kernel/memory.s); each changes r0 to r3.
        J       mem_new_block           ; A/X size, Y owner: A/X data, C no room
        J       mem_dispose_block       ; A/X data
        J       mem_new_handle          ; A/X size, Y owner: A/X handle, C no room
        J       mem_dispose_handle      ; A/X handle
        J       mem_reallocate          ; A/X size, r1 handle: C no room
        J       mem_lock                ; A/X handle: A/X its address (back from expansion memory); API 11
        J       mem_unlock              ; A/X handle
        J       mem_purgeable           ; A/X handle
        J       mem_unpurgeable         ; A/X handle
        J       mem_compact
        J       mem_largest             ; A/X the largest free block
        J       mem_dispose_owner       ; Y an owner: all its blocks and handles
        J       mem_owner_of            ; A/X an address: A its block's owner; C none

        ; The pointing devices (src/kernel/devices.s), for input extensions'
        ; interrupt routines: they use no zero page and report their device.
        J       input_move              ; A across, Y down, signed
        J       input_buttons           ; A the BUTTON_ bits a device holds
        J       input_port1             ; A control port 1's lines, 1 = active

        ; Requests and drives (src/io/io.s, dos.s, ext.s; request.inc).
        J       begin_io                ; A/X the request
        J       do_io                   ; A/X the request: A its RQ_ERROR
        J       io_reply                ; A/X the request (for extensions)
        J       io_queue                ; A/X a request, r1 a queue: put at its end
        J       io_take_reply           ; C set when a reply waits: A/X its request
        J       ext_idle                ; a piece of the extensions' work
        J       drive_known             ; A a device: C clear when a drive answered
        J       dos_status              ; A a drive: r1 its status as text; C an error
        J       dos_command             ; A a drive, r1 the command, Y its length (126 at most): as dos_status

        ; Programs and libraries (src/io/file.s, library.s); also named
        ; widget_find, ...
        J       load_file               ; r1 a name, A a kind, X a drive, Y an owner: A/X its tag; C failed, A why
        J       lib_find                ; A/X a name: A/X its entries, r1 its classes
        J       lib_use                 ; A/X a name: the same, read if need be; C failed, Y why
        J       lib_release             ; A/X a name
        J       use_list                ; r1 a list of names: each used; C failed, A/X which
        J       release_list            ; r1 a list of names: each released
        J       skip_name               ; r1 a tag, Y where a name is: r1 past it

        ; The error page (src/kernel/error.s).
        J       error_page              ; A/X a text: shown until a key
        J       error_halt              ; A/X a text: shown, the machine stopped
        J       system_crash            ; A/X an address: "stopped at", the machine stopped

        ; Arithmetic (math.s): whole numbers, unsigned.
        J       mul8                    ; A times X: A/X the product
        J       mul32                   ; r0r1 times r2r3: r0r1; C too large
        J       div32                   ; r0r1 by r2r3: r0r1, r2r3 the rest; C by 0

        ; Frames (src/kernel/frame.s), from API_VERSION 5.
        J       frame_wait              ; returns at the next frame
        J       frame_hook              ; A/X a routine, Y HOOK_FRAME or HOOK_BOTH: C no room
        J       frame_unhook            ; A/X a routine

        ; Input (src/kernel/keyboard.s, devices.s), from API_VERSION 6: the
        ; state, as the IRQ last read it; its events are below.
        J       key_down                ; A a key (row * 8 + column): Z clear when down
        J       key_char                ; A a key, X MOD_ bits: A its code, Z KEY_NONE
        J       key_matrix              ; A/X the 8 rows (1 = down), then the MOD_ bits
        J       input_read              ; A across, Y down (signed, since last read), X BUTTON_

        ; The screen and the sprites (src/kernel/video.s, memory.s), from
        ; API_VERSION 7.
        J       video_mode              ; A VM_ mode, X the bank, Y VIDEO_MEMORY: C not one
        J       mem_reserve             ; A/X an address, Y pages: a fixed block there; C taken
        J       sprite_take             ; A a sprite or SPRITE_ANY: A the sprite; C taken
        J       sprite_give             ; A a sprite: free, and off

        ; Memory (src/kernel/memory.s), from API_VERSION 9.
        J       mem_set_size            ; A/X size, r1 handle: contents kept; C no room

        ; KEXTs' entry tables (src/kernel/kext.s), from API_VERSION 10.
        J       kext_find               ; A a kind: A/X its KEXT's entry table, Y their version; C none

        ; Memory again (step B), from API_VERSION 11.
        J       mem_swappable           ; A/X handle: may wait in expansion memory (if there, room)
        J       mem_unswappable         ; A/X handle: back, and stays

        ; Devices (src/io/ext.s), from API_VERSION 12, in an extension's
        ; start alone: after it both only fail.
        J       device_take             ; A a device: the extension starting serves it; C taken
        J       device_message          ; A a drive: A/X what it said at start; C none

        ; The end of a program (src/kernel/owner.s).
        J       owner_end               ; Y an owner: all it has taken back: hooks, requests, segments, libraries, memory

        ; Events (src/kernel/events.s, event.inc), from API_VERSION 21: keys
        ; going down and up and a held key's repeat, put in each frame, and
        ; what a program puts in itself.
        J       queue_get               ; the oldest event into event; C none
        J       queue_peek              ; A the next event's type; C none
        J       queue_put               ; A/X an event's 4 bytes: put at the end, from
                                        ; a frame hook too; C full (uses no zero page)
        J       queue_flush             ; the events waiting forgotten
        J       hooks_end               ; Y an owner: its frame hooks taken out, for when owner_end is too late
        J       io_drop                 ; r1 a queue: the requests being cancelled taken out (for extensions)
        J       nmi_later               ; MAIN_NMI's way out: call it again, C clear, a moment later
        J       nmi_hold                ; RESTORE does nothing until nmi_free is called (for
        J       nmi_free                ; extensions, for some ms at most); both change A
        J       lib_users               ; A/X a library's name: A its users; C not in memory
        J       io_cancel               ; A/X a request: cancelled, no reply comes; X 0: all of the owner's in Y
        J       read_file               ; A/X a file block: the whole file read into its buffer, and its view told (CM_IO_DONE)
        J       write_file              ; A/X a file block: its buffer written as a whole file, and its view told (CM_IO_DONE)

        ; Segments (src/io/segments.s, segment.inc), from API_VERSION 35,
        ; each of the program it is called from. lib_use, lib_find and
        ; lib_release take a segment's name (SEGMENT_NAME) too.
        J       seg_call                ; SEG_CALL: the segment's and the entry's number follow the JSR
        J       seg_hold                ; A a number: kept in memory, with its data; 0: the one held no longer
