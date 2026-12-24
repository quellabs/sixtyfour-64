; Loading the extensions at start (docs/plan.md, "Built in and loaded"):
; those named in the settings (SETTINGS on the boot disk, which the boot
; loader read). The disk is not searched; a listed file whose tag
; says it is no extension, or that cannot be loaded, is left out. One that
; needs a KEXT not loaded (yet) is given up after its first bytes, and
; tried again after the others.
;
; Start-up only: in BOOT, which becomes heap after start (system.s).
;
; Each file is read fast when the boot loader can (BOOT_OPEN, a 1541),
; otherwise over the standard serial bus (startbus.s); the splash screen
; is driven through the loader's table (boot.inc).
;
; Then each device from 8 to 15 that answers is asked who it is, one at a
; time (docs/plan.md, "Matching"): sent "UJ", a reset (on a 1541 "UI" only
; sets the bus speed), it answers with its start-up message, kept in
; drive_message.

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
        .import bus_take, bus_answers, bus_open, bus_message, bus_byte
        .import bus_close, bus_untalk, bus_reset_drive, device
        .importzp r0, r1

NAME_MAX        = 16            ; a name's characters on a 1541
DRIVE_FIRST     = 8
DRIVES          = 8
MESSAGE_MAX     = 40
TRIES           = 20            ; for the message after UJ, 0.1 s apart
RESTART         = 30            ; tenths of a second a drive takes to start again
RESTART_TICK    = RESTART / DRIVE_UNITS ; tenths of a second a unit
SHOW_FULL       = 5             ; tenths of a second the full bar stays

        .segment "BOOT"

disk_error: .res 1              ; 1 when the drive gave an error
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
is_fast:    .res 1              ; 1: the file is read through BOOT_BYTE
counted:    .res 1              ; bytes of the block being loaded
tick_in:    .res 1              ; pauses before the next unit
ticking:    .res 1              ; 1 while the drives' units go by
message:    .res MESSAGE_MAX + 1
message_len: .res 1

; ------------------------------------------------------------------------
; Reads the next byte of the file, for the o65 loader: through the boot
; loader's fast reader, or bus_byte (open_file writes which).
;
; @return A  the byte; C set when there is none (the end, or an error:
;            disk_error is then 1). Keeps X and Y.
; ------------------------------------------------------------------------
next_byte:
        stx     saved_x
        sty     saved_y
reader:
        jsr     BOOT_BYTE
        bcs     @none
        sta     saved_a
        jsr     count_byte
        ldx     saved_x
        ldy     saved_y
        lda     saved_a
        clc
        rts
@none:
        sta     disk_error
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
        jsr     bus_take
        lda     #0
        sta     counting
        lda     BOOT_ICON_DATA
        ldx     BOOT_ICON_DATA + 1
        jsr     o65_icons
        lda     SYSTEM_DRIVE
        sta     device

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
; Asks each device from 8 to 15 who it is, keeping the answers in
; drive_message: first finds which are there, then resets, waits for and
; reads each in turn. No bus traffic may happen while a drive restarts:
; a 1541 holds DATA under ATN until its program runs and misses an
; earlier ATN, so resetting all drives at once hangs the bus.
; ------------------------------------------------------------------------
kxt_identify:
        lda     #<looking
        ldx     #>looking
        jsr     BOOT_NAME
        lda     #0
        sta     present
        sta     drive
@find:
        jsr     find_drive
        inc     drive
        lda     drive
        cmp     #DRIVES
        bcc     @find
        lda     present
        beq     @done

        lda     #1
        sta     ticking
        lda     #0
        sta     drive
@drive:
        ldx     drive
        lda     present
        and     bit_of,x
        beq     @next
        jsr     set_device
        jsr     bus_reset_drive
        jsr     wait_restart
        jsr     identify
@next:
        inc     drive
        lda     drive
        cmp     #DRIVES
        bcc     @drive
@done:
        rts

; ------------------------------------------------------------------------
; Waits while a drive restarts, with no bus traffic (see kxt_identify).
; The drives' units of progress go by during the first wait only.
; ------------------------------------------------------------------------
wait_restart:
        lda     #RESTART
        sta     tries
        lda     #RESTART_TICK
        sta     tick_in
@wait:
        jsr     pause
        lda     ticking
        beq     @next
        dec     tick_in
        bne     @next
        lda     #RESTART_TICK
        sta     tick_in
        jsr     BOOT_TICK
@next:
        dec     tries
        bne     @wait
        lda     #0
        sta     ticking
        rts

; ------------------------------------------------------------------------
; Marks the device drive + 8 in present if it is there.
; ------------------------------------------------------------------------
find_drive:
        jsr     set_device
        jsr     bus_answers
        bcs     @done
        ldx     drive
        lda     present
        ora     bit_of,x
        sta     present
@done:
        rts

; ------------------------------------------------------------------------
; Reads the device's start-up message, retrying while it is not ready.
; ------------------------------------------------------------------------
identify:
        lda     #TRIES
        sta     tries
@try:
        jsr     bus_answers
        bcs     @again
        jsr     read_message
        bcs     @again
        jmp     keep_message
@again:
        jsr     pause
        dec     tries
        bne     @try
        rts

; ------------------------------------------------------------------------
; Sets device to drive + 8.
; ------------------------------------------------------------------------
set_device:
        lda     drive
        clc
        adc     #DRIVE_FIRST
        sta     device
        rts

; ------------------------------------------------------------------------
; Reads the device's status line from its command channel into message.
;
; @return C  set when it does not answer
; ------------------------------------------------------------------------
read_message:
        jsr     bus_message
        bcs     @done
        lda     #0
        sta     message_len
@byte:
        jsr     bus_byte
        bcs     @end
        cmp     #KEY_RETURN
        beq     @byte                   ; the last, with EOI
        ldx     message_len
        cpx     #MESSAGE_MAX
        bcs     @byte
        sta     message,x
        inc     message_len
        bne     @byte                   ; always
@end:
        pha                             ; 1 after an error
        jsr     bus_untalk
        pla
        lsr
        bcs     @done
        lda     #0
        cmp     message_len             ; C set when there is nothing
@done:
        rts

; ------------------------------------------------------------------------
; Keeps message, ending in 0, in a system block as the drive's message.
; ------------------------------------------------------------------------
keep_message:
        ldx     message_len
        lda     #0
        sta     message,x
        inx
        txa
        ldx     #0
        ldy     #OWNER_SYSTEM
        jsr     mem_new_block
        bcs     @done
        sta     r0
        stx     r0+1
        ldy     message_len
@copy:
        lda     message,y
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
; Loads the file file_name as an extension, or silently skips it.
;
; @return C  set when it was left out: A then why
; ------------------------------------------------------------------------
load_file:
        lda     #WANT_EXTENSION
        sta     o65_want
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
; to WANT_ANY), fast or not, shown on the splash.
;
; @param Y  the owner of its memory
; @return C  set when it could not be read: A then an O65_ error, or 0
;            when it could not be opened
; ------------------------------------------------------------------------
read_named:
        sty     owner
        jsr     show_file
        jsr     open_file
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
        jsr     close_file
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
; Opens file_name for reading (next_byte): fast when the boot loader can,
; otherwise over the standard serial bus.
;
; @return C  set when it cannot be opened
; ------------------------------------------------------------------------
open_file:
        lda     #0
        sta     disk_error
        ldx     #1
        stx     is_fast
        lda     #<BOOT_BYTE
        ldx     #>BOOT_BYTE
        jsr     set_reader
        lda     #<file_name
        ldx     #>file_name
        jsr     BOOT_OPEN
        bcc     @done
        cmp     #0
        beq     @bus
        inc     disk_error              ; the drive could not read it
        rts                             ; C set
@bus:
        dec     is_fast
        lda     #<bus_byte
        ldx     #>bus_byte
        jsr     set_reader
        lda     #<file_name
        ldx     #>file_name
        jmp     bus_open
@done:
        rts

set_reader:
        sta     reader + 1
        stx     reader + 2
        rts

; ------------------------------------------------------------------------
; Closes the file, whichever way it was opened, and stops counting blocks.
; ------------------------------------------------------------------------
close_file:
        lda     #0
        sta     counting
        lda     is_fast
        bne     @fast
        jmp     bus_close
@fast:
        jmp     BOOT_CLOSE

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
bit_of: .byte   $01, $02, $04, $08, $10, $20, $40, $80
