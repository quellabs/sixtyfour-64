; Libraries (docs/plan.md, "Libraries", "Widgets"): code in files of its
; own, loaded when a program needs it and shared by all that do. A widget
; is a library that also gives view classes (controls); below, "widget"
; stands for both kinds, as the loader takes both (KIND_LIBRARY asked
; for, KIND_WIDGET taken too).
;
; A widget's tag names its class tables (TAG_CLASSES, 12 bytes each, as
; the system's) and its entry table (TAG_ENTRIES, a JMP each), then its
; name and the widgets it needs itself. An application's tag names the
; widgets it needs after its own name: app_start has each in use before
; init (use_list), and gives them back when the application ends
; (release_list). An application finds a widget it uses with
; lib_find, and may take one while it runs with lib_use and give it
; back with lib_release (jump table).
;
; A widget is read (file.s's load_file) into memory of the libraries'
; (OWNER_LIBRARY), the first time one asks for it: from the drive of the program whose list
; names it (use_list's X: an application's own, so it may bring widgets
; of its own), then from the system drive (SYSTEM_DRIVE), where the
; shared ones are. Widgets a widget needs are looked for the same way.
; One taken with lib_use outside a list comes from the system drive. It is
; read and counts its users: its
; code is locked while it has any, as views point at its classes, and
; purgeable after, so it stays until the room is wanted; one asked for
; after its code was thrown away is read again.
;
; So a widget may wait in memory, unused, and be taken into use again with
; its variables as the last user left them, not as its file has them; and
; a widget it needs may meanwhile have been thrown away and read again at
; another address. A widget therefore sets up its variables on each call,
; and finds the widgets it uses (lib_find) each time, never keeping
; their addresses between users.
;
; Widgets needing widgets make a tree: each needed one counts the one
; needing it as a user, taken (and read) before it and given back after
; it, depth first. A widget that would need itself through others is
; refused (taking marks those whose own widgets are being taken), or the
; two would hold each other for ever. Each level of the tree takes some
; 12 bytes of stack while it is read.

        .include "memory.inc"
        .include "tag.inc"

        .export lib_find, lib_use, lib_release
        .export use_list, release_list, skip_name, lib_forget

        .importzp r0, r1, r2
        .import load_file, o65_handle, o65_data
        .import mem_lock, mem_unlock, mem_purgeable, mem_unpurgeable
        .import mem_dispose_handle, mem_dispose_block

WIDGETS_MAX     = 8             ; known at once, in use or purgeable

        .segment "HIBSS"

; Each slot's widget: its code's handle (0: none), its data, its users.
handle_lo:  .res WIDGETS_MAX
handle_hi:  .res WIDGETS_MAX
data_lo:    .res WIDGETS_MAX
data_hi:    .res WIDGETS_MAX
users:      .res WIDGETS_MAX
taking:     .res WIDGETS_MAX    ; 1 while its own widgets are being taken
slot:       .res 1
look_first: .res 1              ; use_list's drive to look on first, or 0
keep_a:     .res 1              ; use_list's A, while it puts look_first back
why:        .res 1              ; why the last one could not be read: an
                                ; O65_ error, or 0
name:       .res 2              ; the name looked for
list_name:  .res 2              ; release_before's
handle:     .res 2              ; hold's and drop's

        .segment "HICODE"

; ------------------------------------------------------------------------
; Finds a widget in use (jump table).
;
; @param A  its name, ending in 0, low byte (X high byte)
; @return A  its entry table, low byte (X high byte), and r1 its class
;            tables; C set when it is not loaded
; ------------------------------------------------------------------------
lib_find:
        jsr     find
        bcs     done
        ; fall through

; ------------------------------------------------------------------------
; Gives a loaded widget's tables, from its tag (r0).
;
; @return A  its entry table, low byte (X high byte), and r1 its class
;            tables; C clear
; ------------------------------------------------------------------------
tables:
        ldy     #TAG_CLASSES
        lda     (r0),y
        sta     r1
        iny
        lda     (r0),y
        sta     r1 + 1
        iny
        lda     (r0),y
        pha
        iny
        lda     (r0),y
        tax
        pla
        clc
done:
        rts
done_failed:
        sec
        rts

; ------------------------------------------------------------------------
; Takes a widget into use, reading it first if it is not in memory (jump
; table): with the widgets it needs, or not at all.
;
; @param A  its name, ending in 0, low byte (X high byte)
; @return A  its entry table, low byte (X high byte), and r1 its class
;            tables; C set when it could not be read
; ------------------------------------------------------------------------
lib_use:
        jsr     find
        bcs     @read

        ; In memory: one user more; the first locks it again and takes
        ; the widgets it needs. One asked for while its own are being
        ; taken needs itself through them: a cycle, refused.
        lda     taking,x
        bne     done_failed
        lda     users,x
        inc     users,x
        cmp     #0
        bne     tables
        jsr     hold
        jmp     needs

@read:
        jsr     free_slot
        bcs     done
        stx     slot
        ldx     look_first
        beq     @system
        cpx     SYSTEM_DRIVE
        beq     @system
        jsr     read_from
        bcc     @read_it
@system:
        ldx     SYSTEM_DRIVE
        jsr     read_from
        bcc     @read_it
        sta     why                     ; load_file's reason
        rts
@read_it:
        ldx     slot
        lda     o65_handle
        sta     handle_lo,x
        lda     o65_handle + 1
        sta     handle_hi,x
        lda     o65_data
        sta     data_lo,x
        lda     o65_data + 1
        sta     data_hi,x
        lda     #1
        sta     users,x
        jsr     hold
        ; fall through to its own widgets

; ------------------------------------------------------------------------
; Takes the widgets the widget in slot needs into use, and gives its
; tables; if one cannot be read, it is let go again.
;
; @param X  its slot
; @return as lib_use
; ------------------------------------------------------------------------
needs:
        lda     #1
        sta     taking,x
        txa
        pha
        jsr     tag_list
        ldx     look_first
        jsr     use_list
        pla
        tax
        lda     #0
        sta     taking,x
        bcc     @have
        jsr     drop                    ; use_list gave back those it took
        sec
        rts
@have:
        jsr     slot_tag
        jmp     tables

; ------------------------------------------------------------------------
; Gives a widget back (jump table): one user less; the last makes it
; purgeable and gives back the widgets it needs.
;
; @param A  its name, ending in 0, low byte (X high byte)
; ------------------------------------------------------------------------
lib_release:
        jsr     find
        bcs     @done
        lda     users,x
        beq     @done                   ; given back once too often
        dec     users,x
        beq     let_go
@done:
        rts

; ------------------------------------------------------------------------
; Lets the widget in slot X go: purgeable, its widgets given back.
; ------------------------------------------------------------------------
let_go:
        txa
        pha
        jsr     tag_list
        jsr     release_list
        pla
        tax
        ; fall through

; ------------------------------------------------------------------------
; Makes the code of the widget in slot X purgeable, with no users.
; ------------------------------------------------------------------------
drop:
        lda     #0
        sta     users,x
        jsr     slot_handle
        jsr     mem_unlock
        lda     handle
        ldx     handle + 1
        jmp     mem_purgeable

; ------------------------------------------------------------------------
; Locks the code of the widget in slot X and keeps it from being thrown
; away. Keeps X.
; ------------------------------------------------------------------------
hold:
        stx     slot
        jsr     slot_handle
        jsr     mem_unpurgeable
        lda     handle
        ldx     handle + 1
        jsr     mem_lock
        ldx     slot
        rts

; ------------------------------------------------------------------------
; Gives the code handle of the widget in slot X, also kept in handle.
;
; @return A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
slot_handle:
        lda     handle_lo,x
        sta     handle
        lda     handle_hi,x
        sta     handle + 1
        tax
        lda     handle
        rts

; ------------------------------------------------------------------------
; Forgets every widget, in use or not: when the main program is ended
; (system.s), which gives their memory back (OWNER_LIBRARY) with its own.
; ------------------------------------------------------------------------
lib_forget:
        ldx     #WIDGETS_MAX - 1
        lda     #0
@slot:
        sta     handle_hi,x
        sta     users,x
        sta     taking,x
        dex
        bpl     @slot
        sta     look_first
        rts

; ------------------------------------------------------------------------
; Reads the widget named in name from a drive.
;
; @param X  the drive
; @return C  set when it could not be read
; ------------------------------------------------------------------------
read_from:
        lda     name
        sta     r1
        lda     name + 1
        sta     r1 + 1
        lda     #KIND_LIBRARY           ; or a widget
        ldy     #OWNER_LIBRARY
        jmp     load_file

; ------------------------------------------------------------------------
; Takes each widget of a list into use (jump table); when one cannot be,
; those before it are given back. Each is looked for on the drive X says
; first, then on the system drive.
;
; @param r1  the list: names ending in 0, the list in another 0
; @param X   the drive to look on first: the program's own (0: only the
;            system drive)
; @return C  set when one could not be read; A/X then its name, Y why:
;            an O65_ error (O65_NO_ROOM: no memory for it), or 0
; ------------------------------------------------------------------------
use_list:
        lda     #0
        sta     why
        lda     look_first
        pha
        stx     look_first
        jsr     take_list

        ; look_first as it was, A, X and C kept; Y why.
        php
        sta     keep_a
        pla
        tay
        pla
        sta     look_first
        tya
        pha
        lda     keep_a
        ldy     why
        plp
        rts

; ------------------------------------------------------------------------
; Takes each widget of a list into use, as use_list says.
;
; @param r1  the list
; @return as use_list
; ------------------------------------------------------------------------
take_list:
        lda     r1 + 1                  ; the list's start, under the rest
        pha
        lda     r1
        pha
@name:
        ldy     #0
        lda     (r1),y
        beq     @done
        lda     r1 + 1                  ; the name, kept round the call
        pha
        lda     r1
        pha
        ldx     r1 + 1
        jsr     lib_use
        pla
        sta     r1
        pla
        sta     r1 + 1
        bcs     @failed
        jsr     next_in_list
        jmp     @name
@done:
        pla
        pla
        clc
        rts

@failed:
        ; Give back those from the start up to the one that failed.
        lda     r1
        sta     r2
        lda     r1 + 1
        sta     r2 + 1
        pla
        sta     r1
        pla
        sta     r1 + 1
        lda     r2 + 1
        pha
        lda     r2
        pha
        jsr     release_before
        pla
        sta     name
        pla
        tax
        lda     name
        sec
        rts

; ------------------------------------------------------------------------
; Gives back each widget of a list.
;
; @param r1  the list
; ------------------------------------------------------------------------
release_list:
        lda     #0
        sta     r2 + 1                  ; no end: the whole list
        ; fall through

; ------------------------------------------------------------------------
; Gives back each widget of the list at r1, up to the name at r2 (or the
; list's end).
; ------------------------------------------------------------------------
release_before:
        lda     r1
        sta     list_name
        lda     r1 + 1
        sta     list_name + 1
@name:
        lda     list_name
        sta     r1
        lda     list_name + 1
        sta     r1 + 1
        cmp     r2 + 1
        bne     @release
        lda     r1
        cmp     r2
        beq     @done
@release:
        ldy     #0
        lda     (r1),y
        beq     @done
        lda     r2 + 1
        pha
        lda     r2
        pha
        lda     list_name + 1
        pha
        lda     list_name
        pha
        lda     r1
        ldx     r1 + 1
        jsr     lib_release
        pla
        sta     r1
        pla
        sta     r1 + 1
        pla
        sta     r2
        pla
        sta     r2 + 1
        jsr     next_in_list
        lda     r1
        sta     list_name
        lda     r1 + 1
        sta     list_name + 1
        jmp     @name
@done:
        rts

; ------------------------------------------------------------------------
; Points r1 at the list of widgets the widget in slot X needs, in its tag.
; ------------------------------------------------------------------------
tag_list:
        jsr     slot_tag
        lda     r0
        sta     r1
        lda     r0 + 1
        sta     r1 + 1
        ldy     #TAG_WIDGET
        jmp     skip_name

; ------------------------------------------------------------------------
; Moves r1 past the name it points at.
; ------------------------------------------------------------------------
next_in_list:
        ldy     #0
        ; fall through

; ------------------------------------------------------------------------
; Points r1 past a name ending in 0: in a tag, the list after its own.
;
; @param r1  the tag (or a name)
; @param Y   where the name starts in it
; ------------------------------------------------------------------------
skip_name:
        lda     (r1),y
        php
        iny
        plp
        bne     skip_name
        tya
        clc
        adc     r1
        sta     r1
        bcc     @done
        inc     r1 + 1
@done:
        rts

; ------------------------------------------------------------------------
; Finds a widget in memory by its name: a slot whose code is still there
; (not thrown away) and whose tag has that name.
;
; @param A  the name, low byte (X high byte)
; @return X  its slot, r0 its tag; C set when there is none
; ------------------------------------------------------------------------
find:
        sta     name
        stx     name + 1

        ; r2 is the name less TAG_WIDGET: with Y from TAG_WIDGET on, the
        ; tag's name and the one looked for are at the same Y.
        sec
        sbc     #TAG_WIDGET
        sta     r2
        lda     name + 1
        sbc     #0
        sta     r2 + 1

        ldx     #WIDGETS_MAX - 1
@slot:
        jsr     slot_tag
        bcs     @next
        ldy     #TAG_WIDGET
@char:
        lda     (r0),y
        cmp     (r2),y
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
; Points r0 at the tag of the widget in slot X: the start of its code.
;
; @return C  set when the slot has none, or its code was thrown away.
;            Keeps X.
; ------------------------------------------------------------------------
slot_tag:
        lda     handle_hi,x
        beq     @none
        sta     r0 + 1
        lda     handle_lo,x
        sta     r0
        ldy     #1
        lda     (r0),y
        beq     @none                   ; purged: its master pointer is 0
        pha
        dey
        lda     (r0),y
        sta     r0
        pla
        sta     r0 + 1
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Finds a slot for a widget to read: first one whose code was thrown
; away, so that its data block (never purgeable) is given back at last;
; then an empty one; then one no one uses (given back now).
;
; @return X  the slot; C set when every one is in use
; ------------------------------------------------------------------------
free_slot:
        ldx     #WIDGETS_MAX - 1
@thrown:
        lda     handle_hi,x
        beq     @next
        jsr     slot_tag
        bcs     @take
@next:
        dex
        bpl     @thrown

        ldx     #WIDGETS_MAX - 1
@empty:
        lda     handle_hi,x
        beq     @free
        dex
        bpl     @empty

        ldx     #WIDGETS_MAX - 1
@slot:
        lda     users,x
        beq     @take
        dex
        bpl     @slot
        sec
        rts

@take:
        stx     slot
        jsr     slot_handle
        jsr     mem_dispose_handle
        ldy     slot
        lda     data_hi,y
        beq     @no_data
        tax
        lda     data_lo,y
        jsr     mem_dispose_block
@no_data:
        ldx     slot
        lda     #0
        sta     handle_hi,x
@free:
        clc
        rts
