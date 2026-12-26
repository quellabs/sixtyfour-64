; Libraries (docs/plan.md, "Libraries", "Widgets"): code in files of its
; own, loaded when needed and shared. A widget is a library that also
; gives view classes; below, "widget" stands for both, as the loader
; takes a KIND_WIDGET when KIND_LIBRARY is asked for.
;
; A widget's tag names its class tables (TAG_CLASSES, 12 bytes each) and
; entry table (TAG_ENTRIES, a JMP each), then its name and the widgets it
; needs. An application's tag lists the widgets it needs after its name:
; app_start takes them before init (use_list) and gives them back when it
; ends (release_list).
;
; A widget is read into OWNER_LIBRARY memory the first time it is asked
; for: from the asking program's drive (use_list's X), then the system
; drive. Its code is locked while it has users, as views point at its
; classes, and purgeable from the last one's leaving on (a locked block
; is never thrown away, so the mark stays), its data with it; one asked
; for after being purged is read again.
;
; So a widget may be reused with its variables as the last user left
; them, and a widget it needs may have been reloaded elsewhere. A widget
; therefore sets up its variables on each call and finds the widgets it
; uses (lib_find) each time, never keeping their addresses.
;
; Needed widgets are taken depth first, before the widget needing them,
; and given back after it. A widget that would need itself is refused
; (TAKING), or the two would hold each other for ever. Each level takes
; some 12 bytes of stack while it is read, and each widget before it in a
; list 4.
;
; A segment (segment.inc) is a widget too, in all but this: it is its
; program's alone (slot_owner; 0 for a shared one), its name is its number
; and its program's tag (SEGMENT_NAME), in its own tag the number alone,
; it is read from its program's file into memory of its owner, and where a
; widget's tag names its class tables, the kernel puts the address of the
; program's data. lib_end forgets a program's before its memory goes.
;
; Who uses a widget: an application has it once, by its tag or by lib_use,
; however often it asks (marks), so that it can be given back for one that
; ends (lib_end). The main program's uses, and those of the widgets and
; segments that need it, are only counted.

        .include "memory.inc"
        .include "tag.inc"
        .include "segment.inc"
        .include "app.inc"

        .export lib_find, lib_use, lib_release, lib_users
        .export use_list, release_list, skip_name
        .export lib_end, seg_table
        .export r1_past_y               ; error.s's too

        .importzp r0, r1, r2
        .import load_file, load_segment, seg_want
        .importzp o65_handle
        .import mem_lock, mem_unlock, set_flag
        .import mem_dispose_handle, mem_owner_of
        .import r1_at_r0, set_r1        ; memory.s's

WIDGETS_MAX     = 12            ; known at once, in use or purgeable

        .segment "HIBSS"

; Each slot's widget: its code's handle (0: none), its users.
handle_lo:  .res WIDGETS_MAX
slot_owner: .res WIDGETS_MAX    ; whose segment it is, or 0: a shared widget
seg_table:  .res 2              ; find's segment's program's table of them

; Cleared when the main program ends (MAINBSS, mainprog.s), which gives
; OWNER_LIBRARY memory back with its own: every widget forgotten.
        .segment "MAINBSS"

handle_hi:  .res WIDGETS_MAX
users:      .res WIDGETS_MAX    ; TAKING while its own widgets are being taken
marks:      .res WIDGETS_MAX    ; the applications among them, a bit each (bit_of);
                                ; says nothing when there are no users
want_bit:   .res 1              ; the bit of who asks now; 0: only counted
look_first: .res 1              ; use_list's drive to look on first, or 0

TAKING          = $81           ; the first user's 1, and bit 7
MARKED          = 8             ; the applications a byte has bits for
        .assert APPS_MAX <= MARKED, error, "marks has no bit for each application"

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads the widget named in name, for lib_use, into a slot: an empty one
; or a purged one's, else an unused one's (given back now). C set when
; every one is in use.
; ------------------------------------------------------------------------
read_new:
        ldx     #WIDGETS_MAX - 1
@slot:
        lda     handle_hi,x
        beq     @free
        jsr     slot_tag
        bcs     @take                   ; purged
        dex
        bpl     @slot

        ldx     #WIDGETS_MAX - 1
@unused:
        lda     users,x
        beq     @take
        dex
        bpl     @unused
        sec
        rts

@take:
        txa
        pha
        jsr     slot_handle
        jsr     mem_dispose_handle
        pla
        tax
        lda     #0
        sta     handle_hi,x
@free:
        stx     slot
        lda     want_owner
        beq     @shared
        jsr     load_segment
        bcc     read_it
        bcs     @why                    ; always
@shared:
        ldx     look_first
        beq     @system
        cpx     SYSTEM_DRIVE
        beq     @system
        jsr     read_from
        bcc     read_it
@system:
        ldx     SYSTEM_DRIVE
        jsr     read_from
        bcc     read_it
@why:
        sta     why                     ; load_file's reason
        rts

read_it:
slot        = read_it + 1               ; the slot being read into
        ldx     #0                      ; slot, written above
        lda     want_owner
        sta     slot_owner,x
        lda     o65_handle
        sta     handle_lo,x
        lda     o65_handle + 1
        sta     handle_hi,x
        bne     hold_new                ; always: a block's high byte

; ------------------------------------------------------------------------
; Takes a widget into use with the widgets it needs, reading it if need
; be (jump table). An application, told by its name being in its memory,
; that has it already is no user more.
;
; @param A  its name, ending in 0, or a segment's (SEGMENT_NAME); low byte
;           (X high byte)
; @return A  its entry table, low byte (X high byte), and r1 its class
;            tables, or the segment's program's data; C set when it could
;            not be read, Y then why, as use_list gives it
; ------------------------------------------------------------------------
lib_use:
        jsr     whose
        ldy     #0
        sty     why
        jsr     use
        ldy     why
        rts
use:
        jsr     find
        bcs     read_new

        ; In memory: the first user locks it and takes its widgets. One
        ; asked for while its own are being taken is a cycle, refused.
        lda     users,x
        beq     hold_new
        bmi     refused
        lda     marks,x
        and     want_bit
        bne     tables                  ; it has it already
        inc     users,x
        lda     marks,x
        ora     want_bit
        sta     marks,x
        bcc     tables                  ; always (find's C)

; ------------------------------------------------------------------------
; Gives the widget in slot X its first user: locks its code, so it is not
; thrown away, takes the widgets it needs and gives its tables; if one
; cannot be read, the widget is let go again.
;
; @param X  its slot
; @return as lib_use
; ------------------------------------------------------------------------
hold_new:
        lda     #TAKING
        sta     users,x
        lda     want_bit
        sta     marks,x
        pha
        txa
        pha
        jsr     slot_handle
        jsr     mem_lock
        pla
        pha
        tax
        jsr     tag_list
        ldx     look_first
        lda     want_owner              ; find's, still this one's
        beq     @shared
@seg_drive:
        ldx     #0                      ; seg_drive, written by find
@shared:
        ldy     #0                      ; the widget's uses, no application's
        sty     want_bit
        jsr     take_names
        pla
        tax
        pla
        sta     want_bit
        lda     #1                      ; taken (C kept)
        sta     users,x
        bcc     have
        jsr     drop                    ; take_names gave back those it took
seg_drive   = @seg_drive + 1            ; the drive find's segment's program is on
refused:
        sec
        rts
have:
        jsr     slot_tag
        bcc     tables                  ; always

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
        jsr     r1_at_r0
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

; ------------------------------------------------------------------------
; Tells how many users a widget has (jump table).
;
; @param A  its name, ending in 0, low byte (X high byte)
; @return A  how many (0: it may be thrown away); C set when it is not in
;            memory
; ------------------------------------------------------------------------
lib_users:
        jsr     find
        bcs     done
        lda     users,x
        rts

; ------------------------------------------------------------------------
; Gives a widget back (jump table): one user less; the last makes it
; purgeable and gives back the widgets it needs. For an application (as
; lib_use tells one) that does not have it, nothing.
;
; @param A  its name, ending in 0, low byte (X high byte)
; ------------------------------------------------------------------------
lib_release:
        jsr     whose
release:
        jsr     find
        bcs     done
        lda     want_bit
        beq     let_go
        and     marks,x
        beq     done                    ; it does not have it
let_go:                                 ; A the bit of who lets go, or 0
        eor     marks,x
        sta     marks,x
        lda     users,x
        beq     done                    ; given back once too often
        dec     users,x
        bne     done
        lda     want_bit
        pha
        txa
        pha
        jsr     release_needs
        pla
        tax
        pla
        sta     want_bit
        ; fall through

; ------------------------------------------------------------------------
; Makes the code of the widget in slot X purgeable, with no users.
; ------------------------------------------------------------------------
drop:
        lda     #0
        sta     users,x
        jsr     slot_handle
        jsr     mem_unlock              ; r1 is the handle after it
        lda     #BF_PURGEABLE
        jmp     set_flag

; ------------------------------------------------------------------------
; Gives the code handle of the widget in slot X.
;
; @return A  the handle, low byte (X high byte). Changes Y.
; ------------------------------------------------------------------------
slot_handle:
        ldy     handle_lo,x
        lda     handle_hi,x
        tax
        tya
        rts

; ------------------------------------------------------------------------
; Reads the widget named in name from a drive.
;
; @param X  the drive
; @return C  set when it could not be read
; ------------------------------------------------------------------------
read_from:
        lda     #0                      ; name, written by find
        sta     r1
        lda     #0
        sta     r1 + 1
        lda     #KIND_LIBRARY           ; or a widget
        ldy     #OWNER_LIBRARY
        jmp     load_file

name_lo     = read_from + 1             ; the name looked for
name_hi     = read_from + 5

; ------------------------------------------------------------------------
; Takes each widget of a list into use (jump table), or none: on failure
; those before are given back. Looks on drive X first, then the system's.
;
; @param r1  the list: names ending in 0, the list in another 0
; @param X   the drive to look on first: the program's own (0: only the
;            system drive)
; @return C  set when one could not be read; A/X then its name, Y why:
;            an O65_ error (O65_NO_ROOM: no memory for it), or 0
; ------------------------------------------------------------------------
use_list:
        txa
        pha
        jsr     whose_list
        pla
        tax
take_names:                             ; for who want_bit says
        lda     #0
        sta     why
        lda     look_first
        pha
        stx     look_first
        jsr     take_list
        pla                             ; look_first as it was (C kept)
        sta     look_first
@failed:
        lda     #0                      ; the name that failed, both written
        ldx     #0                      ; by take_list
@why:
        ldy     #0                      ; why, written elsewhere
        rts

why = @why + 1                          ; the last read's O65_ error, or 0
failed_lo = why - 4                     ; the name that failed
failed_hi = why - 2

; ------------------------------------------------------------------------
; Takes each widget of a list into use, as use_list says: the first, then
; the rest by calling itself; when one of those fails, the first is given
; back.
;
; @param r1  the list
; @return C  set when one could not be read: its name in failed_lo and
;            failed_hi
; ------------------------------------------------------------------------
take_list:
        ldy     #0
        lda     (r1),y
        clc
        beq     @done
        lda     r1 + 1                  ; the name, kept round the call
        pha
        tax
        lda     r1
        pha
        jsr     use
        pla
        sta     r1
        pla
        sta     r1 + 1
        bcs     @failed
        pha                             ; and round the rest of the list
        lda     r1
        pha
        jsr     next_in_list
        jsr     take_list
        pla                             ; (these keep C)
        tay
        pla
        tax
        tya
        bcc     @done
        jsr     release                 ; one of the rest failed: this one back
        sec
@done:
        rts

@failed:
        sta     failed_hi               ; this name, for use_list (C set)
        lda     r1
        sta     failed_lo
        rts

; ------------------------------------------------------------------------
; Gives back the widgets that the one in slot X needs.
; ------------------------------------------------------------------------
release_needs:
        jsr     tag_list
        lda     #0
        sta     want_bit
        beq     release_names           ; always

; ------------------------------------------------------------------------
; Gives back each widget of a list (jump table).
;
; @param r1  the list
; ------------------------------------------------------------------------
release_list:
        jsr     whose_list
release_names:
        ldy     #0
        lda     (r1),y
        beq     @done
        lda     r1 + 1
        pha
        tax
        lda     r1
        pha
        jsr     release
        pla
        sta     r1
        pla
        sta     r1 + 1
        jsr     next_in_list
        bcc     release_names           ; always
@done:
        rts

; ------------------------------------------------------------------------
; Gives back the widgets an owner uses, and forgets its segments, giving
; back the widgets those need. For when a program ends, before its memory
; goes (owner_end). None is being read then: a widget still TAKING was when
; its program was ended by force, and is let go. Which of its own it had
; got is not known: those stay in use, as giving back too many would take
; one from who uses it.
;
; @param Y  the owner
; ------------------------------------------------------------------------
lib_end:
        sty     @owner + 1
        tya
        clc
        jsr     bit_of
        sta     @bit + 1
        ldx     #WIDGETS_MAX - 1
@slot:
        txa
        pha
        lda     slot_owner,x
@owner:
        cmp     #0                      ; the owner, written above
        beq     @segment
@bit:
        lda     #0                      ; its bit, written above
        and     marks,x
        beq     @taking
        jsr     let_go
        pla
        pha
        tax
@taking:
        lda     users,x
        bpl     @next
        jsr     drop
@next:
        pla
        tax
        dex
        bpl     @slot
        rts
@segment:
        lda     users,x
        beq     @forget
        bmi     @forget
        jsr     release_needs
        pla
        pha
        tax
@forget:
        lda     #0
        sta     users,x
        sta     handle_hi,x
        sta     slot_owner,x
        beq     @next                   ; always

; ------------------------------------------------------------------------
; Notes in want_bit which application asks: the one whose memory the name
; (or, whose_list, the list r1) is in.
;
; @param A  the name, low byte (X high byte)
; @return A  the name still, low byte (X high byte), and r1 too. Changes Y
;            and r0.
; ------------------------------------------------------------------------
whose_list:
        lda     r1
        ldx     r1 + 1
whose:
        jsr     mem_owner_of            ; r1 the address
        jsr     bit_of
        sta     want_bit
        lda     r1
        ldx     r1 + 1
        rts

; ------------------------------------------------------------------------
; Gives an application's bit in marks.
;
; @param A  the owner; C set: none
; @return A  its bit, or 0 when it is no application's. Changes X.
; ------------------------------------------------------------------------
bit_of:
        bcs     @none
        sbc     #OWNER_FIRST_APP - 1    ; C clear: one more
        cmp     #MARKED
        bcs     @none
        tax
        lda     #0
        sec
@shift:
        rol
        dex
        bpl     @shift
        rts
@none:
        lda     #0
        rts

; ------------------------------------------------------------------------
; Points r1 at the list of widgets the widget in slot X needs, in its tag.
; ------------------------------------------------------------------------
tag_list:
        jsr     slot_tag                ; A r0's high byte
        sta     r1 + 1
        lda     r0
        sta     r1
        ldy     #TAG_WIDGET
        .byte   $2C                     ; bit abs: skips the ldy
        ; fall through

; ------------------------------------------------------------------------
; Moves r1 past the name it points at.
;
; @return C  clear
; ------------------------------------------------------------------------
next_in_list:
        ldy     #0
        ; fall through

; ------------------------------------------------------------------------
; Points r1 past a name ending in 0: in a tag, the list after its own.
;
; @param r1  the tag (or a name)
; @param Y   where the name starts in it
; @return C  clear
; ------------------------------------------------------------------------
skip_name:
        dey
@char:
        iny
        lda     (r1),y
        bne     @char
r1_past_y:                              ; error.s's too: r1 past the byte at Y
        tya
        sec                             ; past the 0
        adc     r1
        sta     r1
        bcc     @done
        inc     r1 + 1
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Finds an unpurged widget in memory by its name.
;
; @param A  the name, or a segment's (SEGMENT_NAME); low byte (X high byte)
; @return X  its slot, r0 its tag; C set when there is none
; ------------------------------------------------------------------------
find:
        jsr     set_r1
        ldy     #0
        lda     (r1),y
        cmp     #SEGMENTS_MAX + 1       ; no name starts with so low a code
        bcs     @shared

        ; A segment: its table, from its program's tag; its name is then its
        ; number in seg_want, a 0 after it.
        sta     seg_want + 2
        iny
        lda     (r1),y
        sta     r0
        iny
        lda     (r1),y
        sta     r0 + 1
        ldy     #TAG_SEGMENTS + 1
        lda     (r0),y
        sta     seg_table + 1
        beq     @none
        sta     r1 + 1
        dey
        lda     (r0),y
        sta     seg_table
        sta     r1
        ldy     #SG_DEVICE
        lda     (r1),y
        sta     seg_drive
        .assert SG_OWNER = SG_DEVICE + 1, error, "find reads the owner after the drive"
        iny
        lda     (r1),y
        tay
        lda     #<(seg_want + 2)
        ldx     #>(seg_want + 2)
        bne     @named                  ; always
@none:
        lda     #OWNER_SYSTEM           ; the program has none: no slot's
        sta     want_owner              ; owner, and load_segment fails
        sec
        rts
@shared:
        lda     r1                      ; (Y still 0: no one's)
@named:
        sta     name_lo
        stx     name_hi
        sty     want_owner

        ; r2 = name - TAG_WIDGET, so one Y indexes both names.
        sec
        sbc     #TAG_WIDGET
        sta     r2
        txa
        sbc     #0
        sta     r2 + 1

        ldx     #WIDGETS_MAX - 1
@slot:
        lda     slot_owner,x
@want_owner:
        cmp     #0                      ; want_owner, written above
        bne     @next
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
want_owner  = @want_owner + 1           ; whose is looked for

no_widget:                              ; slot_tag's too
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
        beq     no_widget
        sta     r0 + 1
        lda     handle_lo,x
        sta     r0
        ldy     #1
        lda     (r0),y
        beq     no_widget               ; purged: its master pointer is 0
        pha
        dey
        lda     (r0),y
        sta     r0
        pla
        sta     r0 + 1
        clc
        rts
