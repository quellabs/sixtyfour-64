; The tag every loaded file starts with (docs/plan.md, "The extension
; file"): extensions, applications and widgets alike, so one loader reads
; them all. It is the first thing in the file's text; its addresses are
; fixed by the loader with the rest.
;
; Five bytes every file has, then its kind's own fields, then its name,
; ending in 0; a main program's, an application's and a library's then
; name the libraries they need, each name ending in 0 and the list in
; another 0. Write it with the EXTENSION, PROGRAM, APPLICATION, LIBRARY or
; WIDGET macro.

API_VERSION     = 36            ; the jump tables' version this system has
                                ; (9: the kernel's mem_set_size; 11: mem_lock
                                ; gives the address, mem_swappable; 12:
                                ; device_take, device_message; 13: the
                                ; desktop's draw_part, clip_of; 14: the
                                ; zero page's addresses; 15: memo_reset
                                ; and memo_class left the desktop; 16:
                                ; timer_set; 17: TAG_NEEDS; 18:
                                ; settings_use; 19: screen_take; 20:
                                ; TAG_SEGMENTS, segments; 21:
                                ; queue_get, _peek, _put, _flush; 22:
                                ; clip_new, _done, _open, _close; 23:
                                ; io_drop; 24: nmi_later, nmi_hold,
                                ; nmi_free; 25: lib_users; 26: owner_end,
                                ; hooks_end; 27: io_cancel; 28: the
                                ; desktop's cursor_at; 29: read_file,
                                ; write_file; 30: a file in parts,
                                ; FL_MORE; 31: a file's room, FL_ROOM,
                                ; IO_FULL; 32: write_file sends a
                                ; DOS command, UNIT_DOS; 33:
                                ; document_class, doc_open; 34:
                                ; HOOK_FIRST, KIND_PLACED; 35: seg_call
                                ; and seg_hold are the kernel's,
                                ; MAIN_SEGMENT; 36: load_file
                                ; by a place)
API_OLDEST      = 35            ; the oldest it runs: 35 moved the desktop's
                                ; entries

; The main program's room (docs/plan.md, "The kernel on its own"): a
; fixed place for its entry table, which the kernel copies there from the
; tag (TAG_ROOM) when it loads it, and for what else of it must be at a
; fixed address (the desktop's class tables and draw buffer). Its first
; three entries are the kernel's to call: RUN/STOP+RESTORE (MAIN_NMI, as an
; interrupt handler, C set: rti to go on, or nmi_later to be called
; again with C clear) and a BRK (MAIN_BRK: A/X where it was, the
; stack started again; it never returns). The third is for a segment to be read
; (MAIN_SEGMENT: A/X its name, for lib_use, which it has to call and give
; the answer of; it returns only with the segment, so when that cannot be
; read it ends the program). A program that has none, nor runs others that
; do, needs no such entry.
MAIN_ROOM       = $0500
MAIN_ROOM_SIZE  = $0300
MAIN_NMI        = MAIN_ROOM
MAIN_BRK        = MAIN_ROOM + 3
MAIN_SEGMENT    = MAIN_ROOM + 6

; The system drive: the device number of the drive the system was booted
; from, as the boot loader found it (the KERNAL's last device, or 8 when
; that was none), where the main program, the shell and the shared
; libraries are. Always a drive: programs take it as it is.
; A byte at a fixed place, after the kernel's jump table.
SYSTEM_DRIVE    = $04FF

; The frames in a second: 50 on a PAL machine, 60 on an NTSC one, as
; the boot loader measured it. What counts frames (ticks, CM_TIMER)
; keeps time with it.
FRAME_RATE      = $04FE
        .assert FRAME_RATE = SYSTEM_DRIVE - 1, error

EXT_MAX         = 8             ; extensions loaded at once

; frame_hook's rounds (src/kernel/frame.s): the frame's alone (below the
; text area), or both, the frame's and the half-way one; or both and
; before every other routine, the extensions' too (one at a time).
HOOK_FRAME      = 0
HOOK_BOTH       = 1
HOOK_FIRST      = 2

; The zero page, lowest first: the kernel's to $5F (r0 to r3, event,
; ticks, the unpacker's, its variables), then the main program's from
; MAIN_ZP to $FF, as it likes. The desktop keeps self, target and vector
; there and leaves programs PROGRAM_ZP to $FF. While the system starts,
; the KERNAL uses $90 and up: what a main program's boot entry puts there
; is lost before run.
MAIN_ZP         = $60
PROGRAM_ZP      = $70

; The part every file has.
TAG_MAGIC       = 0             ; 2: "64"
TAG_API         = 2             ; 1: the jump table's version it needs
TAG_KIND        = 3             ; 1: KIND_
TAG_VERSION     = 4             ; 1: the higher of two copies is kept
TAG_COMMON      = 5

; An extension's.
TAG_PRIORITY    = 5             ; 1: the higher starts first
TAG_NEEDS       = 6             ; 1: the kind of KEXT it needs (KIND_), or 0:
                                ; without one it is not loaded
TAG_HEAD        = 7             ; what the file's header has of its tag
TAG_START       = 7             ; 2: start (storage: take its devices), or 0
TAG_STOP        = 9             ; 2: stop, or 0
TAG_PROBE       = 11            ; 2: is its hardware there? or 0
TAG_BEGIN_IO    = 13            ; 2: a request (X 0: none, but io_drop the
                                ; queues: requests are cancelled), or 0
TAG_IDLE        = 15            ; 2: a piece of a request's work, or 0
TAG_INTERRUPT   = 17            ; 2: called each frame, or 0
TAG_TABLE       = 19            ; 2: its entry table, for programs (a KEXT's), or 0
TAG_EXTENSION   = 21            ; its name

; A program's: the main program's and an application's.
TAG_SEGMENTS    = 5             ; 2: its segments' table (segment.inc), or 0: the
                                ; kernel's to write

; The main program's.
TAG_BOOT        = 7             ; 2: called while the boot loader still reads fast
TAG_RUN         = 9             ; 2: called once everything is started
TAG_ROOM        = 11            ; 2: what goes into its room at MAIN_ROOM
TAG_ROOM_SIZE   = 13            ; 2: how many bytes of it, at most MAIN_ROOM_SIZE
TAG_PROGRAM     = 15            ; its name, then the libraries it needs

; An application's.
TAG_INIT        = 7             ; 2: make its windows and menus
TAG_QUIT        = 9             ; 2: close them
TAG_APPLICATION = 11            ; its name, then the widgets it needs

; A library's; a widget is a library with class tables, a plain one has 0.
TAG_CLASSES     = 5             ; 2: its class tables, 12 bytes each, or 0
TAG_ENTRIES     = 7             ; 2: its entry table: a JMP each, or 0
TAG_LIBRARY     = 9             ; its name, then the libraries it needs
TAG_WIDGET      = TAG_LIBRARY

; A segment's: a library's, its name its number and a 0.
TAG_DATA        = TAG_CLASSES   ; 2: its program's data block, the kernel's to
                                ; write

; Kinds: the extensions' first, then the others.
KIND_INPUT      = 1
KIND_STORAGE    = 2
KIND_MEMORY     = 3
KIND_CLOCK      = 4
KIND_PRINTER    = 5
KIND_SERIAL     = 6
KIND_SOUND      = 7             ; its entries: sound.inc
KIND_APPLICATION = 16
KIND_WIDGET     = 17            ; a library with view classes
KIND_LIBRARY    = 18            ; a plain library; asked for, both are taken
KIND_PROGRAM    = 19            ; a main program (the desktop, a game)
KIND_SEGMENT    = 20            ; a part of a program's file, for it alone
KIND_PLACED     = 21            ; a program's data, part of it at a fixed place

; Entry tables: KEXTs (kernel extensions) of a kind that programs call
; directly. One has its entry table in its tag (TAG_TABLE), which the
; kernel takes for its kind once it has started (the first of a kind
; only); a program asks for the kind (kext_find), keeps the table's
; address and calls through it (LIB_ENTRY). The table is a JMP an entry,
; the kind's in their order (sdk/xmem.inc for KIND_MEMORY), only ever
; added to at the end; the byte before it is the version of that order
; (KEXT_TABLE). Entry 0 is the kernel's for every kind: owners' memory
; went (Y the first, A the last, $FF for all from the first on), and
; what the KEXT holds for them goes with it.
KEXT_ENDED      = 0

.macro KEXT_TABLE version
        .byte   version
.endmacro

; In the kind the build copies into a file's header (O65_TAG), bit 7 says
; that its text is packed (exomizer's "raw -f", unpacked as it is read),
; and bit 6 that the splash screen shows no icon for it while the system
; starts. The tag in memory never has either: a file asks for no icon
; with NO_ICON = 1 before its tag (TAG puts KIND_NO_ICON in its kind),
; and the build moves the bit into the header.
KIND_PACKED     = $80
KIND_NO_ICON    = $40

; The part every file has.
.macro TAG kind, version
        .byte   $36, $34                ; "64", whatever the character set
    .ifdef NO_ICON
        .byte   API_VERSION, kind | KIND_NO_ICON, version
    .else
        .byte   API_VERSION, kind, version
    .endif
.endmacro

; An extension's tag; needs is the kind of KEXT it cannot do without (one
; with an entry table: KIND_MEMORY), or 0; the routines it has not are 0.
.macro EXTENSION kind, version, priority, needs, start, stop, probe, begin_io, idle, interrupt, table, name
        TAG     kind, version
        .byte   priority, needs
        .word   start, stop, probe, begin_io, idle, interrupt, table
        .byte   name, 0
.endmacro

; The names of the libraries (or widgets) needed, up to four, and the list's end. Each
; name is labelled need_1 to need_4, so the program can hand it to
; widget_find without a copy of its own (fd_name = need_1).
.macro NEEDS w1, w2, w3, w4
        .ifnblank w1
need_1: .byte   w1, 0
        .endif
        .ifnblank w2
need_2: .byte   w2, 0
        .endif
        .ifnblank w3
need_3: .byte   w3, 0
        .endif
        .ifnblank w4
need_4: .byte   w4, 0
        .endif
        .byte   0
.endmacro

; A main program's tag, with the libraries it needs.
.macro PROGRAM version, boot, run, room, room_size, name, w1, w2, w3, w4
        TAG     KIND_PROGRAM, version
        .word   0, boot, run, room, room_size
        .byte   name, 0
        NEEDS   w1, w2, w3, w4
.endmacro

; An application's tag, with the libraries it needs.
.macro APPLICATION version, init, quit, name, w1, w2, w3, w4
        TAG     KIND_APPLICATION, version
        .word   0, init, quit
        .byte   name, 0
        NEEDS   w1, w2, w3, w4
.endmacro

; A widget's tag, with the libraries it needs.
.macro WIDGET version, classes, entries, name, w1, w2, w3, w4
        TAG     KIND_WIDGET, version
        .word   classes, entries
        .byte   name, 0
        NEEDS   w1, w2, w3, w4
.endmacro

; A plain library's tag: a widget's with no class tables.
.macro LIBRARY version, entries, name, w1, w2, w3, w4
        TAG     KIND_LIBRARY, version
        .word   0, entries
        .byte   name, 0
        NEEDS   w1, w2, w3, w4
.endmacro

; A placed file's tag; what follows it is its program's to say. It is read
; with load_file, which puts its TAG, CODE and RODATA in a handle's block,
; as any file's, and its DATA and BSS at the address they are linked for:
; memory the program has taken there (mem_reserve). The kernel does not
; check that it has.
.macro PLACED version
        TAG     KIND_PLACED, version
.endmacro

; A segment's tag (segment.inc), with its number and the libraries it
; needs, and its routine app_data, which points r0 at the data block of
; its program: that one's DATA, then its BSS. Changes A.
.macro SEGMENT number, version, entries, w1, w2, w3, w4
        TAG     KIND_SEGMENT, version
segment_data:
        .word   0, entries
        .byte   number, 0
        NEEDS   w1, w2, w3, w4
        .pushseg
        .segment "CODE"
app_data:
        lda     segment_data
        sta     r0
        lda     segment_data + 1
        sta     r0 + 1
        rts
        .popseg
.endmacro
