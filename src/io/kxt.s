; Loading the extensions at start (docs/plan.md, "Built in and loaded"):
; those named in the settings (SETTINGS on the boot disk, which the boot
; loader read). The disk is not searched; a listed file whose tag
; says it is no extension, or that cannot be loaded, is left out. One that
; needs a KEXT not loaded (yet) is given up after its first bytes, and
; tried again after the others.
;
; Start-up only: in BOOT, which becomes heap after start (system.s).
;
; The boot loader reads the files, in the way the drive allows (BOOT_OPEN,
; boot/reader.s), shows the splash and asks the drives who they are, all
; through its table (boot.inc).

        .include "hw.inc"
        .include "event.inc"
        .include "memory.inc"
        .include "o65.inc"
        .include "boot.inc"
        .include "tag.inc"

        .export kxt_load_all, kxt_finish, kxt_load
        .export kxt_identify

        .importzp o65_want
        .import o65_load, ext_add, mem_new_block, drive_message
        .import o65_icons, o65_no_icons, o65_no_icon
        .import load_done, load_name
        .importzp r0, r1

NAME_MAX        = 16            ; a name's characters on a 1541
DRIVE_FIRST     = 8
DRIVES          = 8
SHOW_FULL       = 5             ; tenths of a second the full bar stays

        .segment "BOOT"

saved_a:    .res 1
saved_x:    .res 1
saved_y:    .res 1
current:    .res 1              ; the name being loaded
to_load:    .res BOOT_KXT_MAX   ; 1 for each name still to be loaded
added:      .res 1              ; how many this time round
file_name:  .res NAME_MAX + 1   ; and the name itself, ending in 0
owner:      .res 1              ; read_named's
drive:      .res 1              ; kxt_identify's: the drive, less 8
tries:      .res 1
present:    .res 1              ; a bit for each drive that answered
counting:   .res 1              ; 1: the bytes read count blocks for the splash
counted:    .res 1              ; bytes of the block being loaded
message_at: .res 2              ; the message being kept, in the loader
message_len: .res 1

; ------------------------------------------------------------------------
; Reads the next byte of the file, for the o65 loader.
;
; @return A  the byte; C set when there is none (the end, or an error).
;            Keeps X and Y.
; ------------------------------------------------------------------------
next_byte:
        jsr     BOOT_BYTE
        bcs     @none
        stx     saved_x
        sty     saved_y
        sta     saved_a
        jsr     count_byte
        ldx     saved_x
        ldy     saved_y
        lda     saved_a
        clc
        rts
@none:
        rts

; ------------------------------------------------------------------------
; Counts a byte read: each block is a unit of progress on the splash.
; ------------------------------------------------------------------------
count_byte:
        lda     counting
        beq     @done
        inc     counted
        lda     counted
        cmp     #BLOCK_BYTES
        bne     @done
        lda     #0
        sta     counted
        jsr     BOOT_TICK
@done:
        rts

; ------------------------------------------------------------------------
; Loads the extensions the settings name (ext_add); those that
; cannot be loaded are left out. Interrupts must be off.
; ------------------------------------------------------------------------
kxt_load_all:
        lda     #0
        sta     counting
        lda     BOOT_ICON_DATA
        ldx     BOOT_ICON_DATA + 1
        jsr     o65_icons

        lda     #1
        ldx     #BOOT_KXT_MAX - 1
@name:
        sta     to_load,x
        dex
        bpl     @name

        ; Each name in turn; then again, while that brought any, those that
        ; need a kind that was not there.
@round:
        lda     #0
        sta     current
        sta     added
@file:
        ldx     current
        cpx     #BOOT_KXT_MAX
        bcs     @end
        jsr     current_name
        bcs     @end
        ldx     current
        lda     to_load,x
        beq     @next
        jsr     load_file
        bcs     @left_out
        inc     added
@once:
        ldx     current
        lda     #0
        sta     to_load,x
@next:
        inc     current
        bne     @file                   ; always
@left_out:
        cmp     #LOAD_NOT_MET
        bne     @once
        beq     @next                   ; always
@end:
        lda     added
        bne     @round
        rts

; ------------------------------------------------------------------------
; Asks each drive there is who it is, keeping the answers in drive_message.
; ------------------------------------------------------------------------
kxt_identify:
        lda     #<looking
        ldx     #>looking
        jsr     BOOT_NAME
        jsr     BOOT_DRIVES
        sta     present
        lda     #0
        sta     drive
@drive:
        lsr     present
        bcc     @next
        lda     drive
        adc     #DRIVE_FIRST - 1        ; C is set
        jsr     BOOT_ASK
        bcs     @next
        jsr     keep_message
@next:
        inc     drive
        lda     drive
        cmp     #DRIVES
        bcc     @drive
        rts

; ------------------------------------------------------------------------
; Keeps a message in a system block as the drive's.
;
; @param A  the message, ending in 0, low byte (X high byte)
; @param Y  its length
; ------------------------------------------------------------------------
keep_message:
        sta     message_at
        stx     message_at + 1
        sty     message_len
        iny
        tya
        ldx     #0
        ldy     #OWNER_SYSTEM
        jsr     mem_new_block
        bcs     @done
        sta     r0
        stx     r0+1
        lda     message_at
        sta     r1
        lda     message_at + 1
        sta     r1+1
        ldy     message_len
@copy:
        lda     (r1),y
        sta     (r0),y
        dey
        bpl     @copy
        lda     drive
        asl
        tax
        lda     r0
        sta     drive_message,x
        lda     r0+1
        sta     drive_message + 1,x
@done:
        rts

; ------------------------------------------------------------------------
; Fills the splash screen's bar, and leaves it a moment.
; ------------------------------------------------------------------------
kxt_finish:
        ; No icon is copied: the splash's buffer becomes heap.
        jsr     o65_no_icons
        jsr     BOOT_FINISH
        lda     #SHOW_FULL
        sta     tries
@wait:
        jsr     pause
        dec     tries
        bne     @wait
        rts

; ------------------------------------------------------------------------
; Waits about a tenth of a second (interrupts are off).
; ------------------------------------------------------------------------
pause:
        ldy     #80
@outer:
        ldx     #0
@inner:
        dex
        bne     @inner
        dey
        bne     @outer
        rts

; ------------------------------------------------------------------------
; Copies the name current of the settings' (BOOT_KXTS) into file_name,
; cut to NAME_MAX.
;
; @return C  set when there are not so many
; ------------------------------------------------------------------------
current_name:
        lda     BOOT_KXTS
        sta     r0
        lda     BOOT_KXTS + 1
        sta     r0+1
        ldy     #0
        lda     (r0),y                  ; the names' bytes, which follow
        sta     @length + 1
        iny
        ldx     current
@skip:
        dex
        bmi     @length
@past:
        lda     (r0),y
        iny
        cmp     #0
        bne     @past
        beq     @skip                   ; always
@length:
        cpy     #0                      ; the names' bytes, written above
        beq     @name
        bcs     @none
@name:
        ldx     #0
@char:
        lda     (r0),y
        sta     file_name,x
        beq     @done
        iny
        inx
        cpx     #NAME_MAX
        bcc     @char
        lda     #0
        sta     file_name,x
@done:
        clc
@none:
        rts

; ------------------------------------------------------------------------
; Loads the file file_name as an extension, or silently skips it: of any
; kind (o65_want is WANT_ANY between files), as ext_add turns away what is
; no extension.
;
; @return C  set when it was left out: A then why
; ------------------------------------------------------------------------
load_file:
        ldy     #OWNER_SYSTEM
        jsr     read_named
        bcs     @done                   ; left out
        jsr     ext_add
        bcs     @done
        jsr     show_icon
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Reads a program at start like the extensions (file.s's load_file, via
; start_load): the main program and the desktop, read fast with the
; splash still on.
;
; @param r1  its name, ending in 0
; @param A   the kind it must be (o65_want)
; @param Y   the owner of its memory
; @return as load_file, whose end it goes on to (load_done)
; ------------------------------------------------------------------------
kxt_load:
        sta     o65_want
        sty     owner
        ldy     #0
@char:
        lda     (r1),y
        sta     file_name,y
        sta     load_name,y             ; for its segments' table
        beq     @named
        iny
        cpy     #NAME_MAX
        bcc     @char
        lda     #0
        sta     file_name,y
@named:
        ldy     owner
        jsr     read_named
        bcs     @done
        jsr     show_icon
        clc
@done:
        jmp     load_done

; ------------------------------------------------------------------------
; Reads the o65 file file_name, of the kind o65_want asks for (then reset
; to WANT_ANY), shown on the splash.
;
; @param Y  the owner of its memory
; @return C  set when it could not be read: A then an O65_ error, or 0
;            when it could not be opened
; ------------------------------------------------------------------------
read_named:
        sty     owner
        jsr     show_file
        lda     #<file_name
        ldx     #>file_name
        jsr     BOOT_OPEN
        bcc     @load
        lda     #0
        bcs     @end                    ; (always)
@load:
        ldy     owner
        lda     #<next_byte
        ldx     #>next_byte
        jsr     o65_load
@end:
        php
        pha                             ; the loader's error, if any
        lda     #0
        sta     counting
        jsr     BOOT_CLOSE
        lda     #WANT_ANY
        sta     o65_want
        pla
        plp
        rts

; ------------------------------------------------------------------------
; Shows the last file's icon on the splash, unless its tag says
; KIND_NO_ICON.
; ------------------------------------------------------------------------
show_icon:
        jsr     o65_no_icon
        bcs     @none
        jmp     BOOT_ICON
@none:
        rts

; ------------------------------------------------------------------------
; Shows file_name on the splash and counts its blocks while it loads.
; ------------------------------------------------------------------------
show_file:
        lda     #1
        sta     counting
        lda     #0
        sta     counted
        lda     #<file_name
        ldx     #>file_name
        jmp     BOOT_NAME

looking: .byte  "CHECKING DRIVES", 0
