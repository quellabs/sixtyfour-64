; Loading the extensions at start (docs/plan.md, "Built in and loaded"):
; those the boot disk's list names (the SEQ file EXTENSIONS, a name a
; line, which the boot loader read), read before the system has a disk
; extension of its own. Files have no suffix, and the disk is not
; searched: a listed file whose tag (its copy at the start of the file)
; says it is no extension is left after its first block, without a word.
; With no list, none are loaded.
;
; Start-up only: in BOOT, the heap's after start (system.s). The KERNAL
; is banked in only for each call (kernal_call) and byte read
; (kernal_byte), BASIC never, so BOOT stays visible. The KERNAL's zero
; page from $90 and its work area at $0200 to $03FF are left
; as it had them, and interrupts are off while it is used.
;
; An extension that cannot be loaded (not on the disk, not an extension,
; no room) is left out: the system starts without it.
;
; The kernel is always started by the boot loader (system.s). Each file
; is read fast when the loader can (BOOT_OPEN, a 1541), otherwise with
; the C64's own KERNAL; the splash screen goes on
; through the loader's table (boot.inc): each file's name while it loads,
; a unit of progress for each block, its icon once it is in, and the
; drives' units while they start again; kxt_finish fills the bar.
;
; Then each device from 8 to 15 that answers is asked who it is, one at a time (docs/plan.md,
; "Matching"): sent "UJ", a reset (on a 1541 "UI" only sets the bus's
; speed), it answers with its start-up message ("73,CBM DOS V2.6
; 1541,00,00"), kept in drive_message for matching the storage
; extensions to the drives. Whether a device is there is asked with
; LISTEN alone: the KERNAL's CHKIN waits for ever for a device that is
; not there to take the bus, and for one that is still starting.

        .include "hw.inc"
        .include "event.inc"
        .include "memory.inc"
        .include "o65.inc"
        .include "boot.inc"
        .include "tag.inc"

        .export kxt_load_all, kxt_finish, kxt_load
        .export kxt_identify

        .import o65_load, o65_want, ext_add, mem_new_block, drive_message
        .import o65_icon, o65_no_icon
        .importzp r0, r1

; The KERNAL's routines and variables.
LISTEN          = $FFB1
SECOND          = $FF93
UNLSN           = $FFAE
CIOUT           = $FFA8
SETLFS          = $FFBA
SETNAM          = $FFBD
OPEN            = $FFC0
CLOSE           = $FFC3
CHKIN           = $FFC6
CLRCHN          = $FFCC
CHRIN           = $FFCF
STATUS          = $90           ; the last serial operation's status
STATUS_EOF      = $40           ; the byte just read was the last
BANK_KERNAL     = $36           ; RAM, I/O, KERNAL (BASIC out)

CHANNEL         = 2             ; the logical file the loader uses
NAME_MAX        = 16            ; a name's characters on a 1541
NAME_SIZE       = BOOT_KXT_SIZE
COMMANDS        = 15            ; the logical file and channel of a drive's commands
DRIVE_FIRST     = 8
DRIVES          = 8
MESSAGE_MAX     = 40
TRIES           = 20            ; for the message after UJ, 0.1 s apart
RESTART         = 30            ; tenths of a second a drive takes to start again
RESTART_TICK    = RESTART / DRIVE_UNITS ; tenths of a second a unit
SHOW_FULL       = 5             ; tenths of a second the full bar stays
SA_COMMANDS     = $6F

        .segment "BSS"

device:     .res 1
name_count: .res 1              ; the loader's list's (BOOT_KXTS)
open_name:  .res NAME_MAX + 2   ; a name and ",U" for OPEN
open_len:   .res 1
ended:      .res 1              ; 1 once the last byte was read
disk_error: .res 1              ; 1 when the drive gave an error
saved_a:    .res 1
saved_x:    .res 1
saved_y:    .res 1
current:    .res 1              ; the name being loaded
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

        .segment "BOOT"

; ------------------------------------------------------------------------
; Banks the KERNAL in (BASIC stays out), keeping A; kernal_out banks it
; out again, keeping A and C. In between, only the KERNAL, the boot
; loader and this file (BOOT, its variables) may be used.
; ------------------------------------------------------------------------
kernal_in:
        pha
        lda     #BANK_KERNAL
        sta     CPU_PORT
        pla
        rts
kernal_out:
        php
        pha
        lda     #BANK_IO
        sta     CPU_PORT
        pla
        plp
        rts

; ------------------------------------------------------------------------
; Reads the next byte from CHANNEL, for the o65 loader and the directory.
;
; @return A  the byte; C set when there is none (the end, or an error:
;            disk_error is then 1). Keeps X and Y.
; ------------------------------------------------------------------------
kernal_byte:
        lda     ended
        bne     @none
        stx     saved_x
        sty     saved_y
        jsr     kernal_in
        jsr     CHRIN
        jsr     kernal_out
        sta     saved_a
        jsr     count_byte

        ; The status: the end is fine (this byte still counts), anything
        ; else is an error.
        lda     STATUS                  ; zero page: no banking needed
        and     #STATUS_EOF
        beq     @more
        inc     ended
@more:
        ldx     saved_x
        ldy     saved_y
        lda     STATUS
        and     #<~STATUS_EOF
        bne     @error
        lda     saved_a
        clc
        rts
@error:
        lda     #1
        sta     disk_error
        sta     ended
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Reads the next byte through the boot loader's fast loader, for the o65
; loader.
;
; @return A  the byte; C set when there is none (the end, or an error:
;            disk_error is then 1). Keeps X and Y.
; ------------------------------------------------------------------------
fast_byte:
        stx     saved_x
        sty     saved_y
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
        cmp     #0
        beq     @end
        sta     disk_error
@end:
        sec
        rts

; ------------------------------------------------------------------------
; Counts a byte read: a block loaded is a unit of progress on the splash
; screen.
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
; Loads the extensions the boot disk's list names into the list of
; extensions (ext_add); those that cannot be loaded are left out.
; Interrupts must be off.
; ------------------------------------------------------------------------
kxt_load_all:
        lda     #0
        sta     counting
        lda     BOOT_ICON_DATA
        sta     o65_icon
        lda     BOOT_ICON_DATA + 1
        sta     o65_icon + 1
        lda     SYSTEM_DRIVE
        sta     device

        jsr     find_names
        lda     #0
        sta     current
@file:
        lda     current
        cmp     name_count
        bcs     @done
        jsr     load_file
        inc     current
        bne     @file
@done:
        rts

; ------------------------------------------------------------------------
; After the extensions (and the shell, desk.s) are read: asks each device
; from 8 to 15 who it is, and keeps the answers in
; drive_message: first which are there, then each in turn is reset,
; waited for and read. No bus traffic may happen while a drive starts
; again: a 1541 holds DATA under ATN until its program runs, and misses
; an ATN that came before, so the bus hangs; resetting all of them first
; hung the second reset (two drives).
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

        ; One at a time: reset, its restart waited out, its message read.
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
        jsr     send_uj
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
; Waits while a drive starts again, with no bus traffic: a 1541 holds
; DATA under ATN until its program runs, so a LISTEN to any device on the
; bus would hang meanwhile. The drives' units of progress go by during
; the first wait only.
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
        jsr     answers
        bcs     @done
        ldx     drive
        lda     present
        ora     bit_of,x
        sta     present
@done:
        rts

; ------------------------------------------------------------------------
; Sends "UJ" on the device's command channel with the KERNAL's bus
; routines alone: through OPEN and CLOSE, the CLOSE would wait for ever
; for the drive, which is already starting again.
; ------------------------------------------------------------------------
send_uj:
        jsr     listen_commands
        lda     #'U'
        jsr     CIOUT
        lda     #'J'
        jsr     CIOUT
        jsr     UNLSN
        jmp     kernal_out

; ------------------------------------------------------------------------
; Reads the start-up message of the device, trying again while it is not
; ready.
; ------------------------------------------------------------------------
identify:
        lda     #TRIES
        sta     tries
@try:
        jsr     answers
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
; Asks whether the device is there: LISTEN and its command channel, then
; UNLISTEN; one that is not there leaves bit 7 of the status set.
;
; @return C  set when it is not there
; ------------------------------------------------------------------------
answers:
        lda     #0
        sta     STATUS
        jsr     listen_commands
        jsr     UNLSN
        jsr     kernal_out
        lda     STATUS
        asl
        rts

; ------------------------------------------------------------------------
; Banks the KERNAL in and has the device listen on its command channel.
; ------------------------------------------------------------------------
listen_commands:
        jsr     kernal_in
        lda     device
        jsr     LISTEN
        lda     #SA_COMMANDS
        jmp     SECOND

; ------------------------------------------------------------------------
; Reads the device's status line from its command channel into message.
;
; @return C  set when it does not answer
; ------------------------------------------------------------------------
read_message:
        jsr     kernal_in
        lda     #0
        jsr     SETNAM
        lda     #COMMANDS
        ldx     device
        ldy     #COMMANDS
        jsr     SETLFS
        jsr     OPEN
        ldx     #COMMANDS
        jsr     CHKIN
        jsr     kernal_out
        bcs     @failed
        lda     #0
        sta     ended
        sta     disk_error
        sta     message_len
@byte:
        jsr     kernal_byte
        bcs     @end
        cmp     #KEY_RETURN
        beq     @end
        ldx     message_len
        cpx     #MESSAGE_MAX
        bcs     @byte
        sta     message,x
        inc     message_len
        bne     @byte
@end:
        jsr     close_commands
        lda     disk_error
        bne     @no_answer
        lda     message_len
        beq     @no_answer
        clc
        rts
@failed:
        jsr     close_commands
@no_answer:
        sec
        rts

; ------------------------------------------------------------------------
; Closes the command channel, or CHANNEL (close_channel), and sets input
; back to the keyboard.
; ------------------------------------------------------------------------
close_commands:
        lda     #COMMANDS
        bne     close_file_number       ; (always)
close_channel:
        lda     #CHANNEL
close_file_number:
        jsr     kernal_in
        pha
        jsr     CLRCHN
        pla
        jsr     CLOSE
        jmp     kernal_out

; ------------------------------------------------------------------------
; Keeps message, ending in 0, in a block of the system's as drive's
; message.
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
        ; No icon is copied any more: the splash's buffer, in the boot
        ; loader's memory, becomes the heap's.
        lda     #0
        sta     o65_icon + 1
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
; Takes the extensions' count from the boot loader's list, and points
; current_name at it, read in place.
; ------------------------------------------------------------------------
find_names:
        lda     BOOT_KXTS
        sta     r0
        sta     name_char + 1
        lda     BOOT_KXTS + 1
        sta     r0+1
        sta     name_char + 2
        ldy     #0
        lda     (r0),y
        sta     name_count
        rts

; ------------------------------------------------------------------------
; Copies the name current, from the boot loader's list, into file_name.
; ------------------------------------------------------------------------
current_name:
        ldx     current
        lda     #1                      ; past the count
@offset:
        dex
        bmi     @at
        clc
        adc     #NAME_SIZE
        bne     @offset
@at:
        tax
        ldy     #0
name_char:
        lda     $FFFF,x                 ; the list (find_names)
        sta     file_name,y
        beq     @done
        inx
        iny
        bne     name_char
@done:
        rts

; ------------------------------------------------------------------------
; Loads the file named current into the list of extensions; one that
; cannot be loaded is left out without a word.
; ------------------------------------------------------------------------
load_file:
        jsr     current_name
        lda     #WANT_EXTENSION
        sta     o65_want
        ldy     #OWNER_SYSTEM
        jsr     read_named
        bcs     @done                   ; left out
        jsr     ext_add
        bcs     @done
        jmp     show_icon
@done:
        rts

; ------------------------------------------------------------------------
; Reads a program at start, as the extensions are read (file.s's
; load_file, through start_load): the main program, and what it reads in
; its boot (the desktop: the shell and its widgets), so
; the boot loader reads them fast, with the splash screen still on.
;
; @param r1  its name, ending in 0
; @param A   the kind it must be (o65_want)
; @param Y   the owner of its memory
; @return C  set when it could not be read: A then why, as load_file
;            says (an O65_ error, or 0 when it could not be opened)
; ------------------------------------------------------------------------
kxt_load:
        sta     o65_want
        sty     owner
        ldy     #0
@char:
        lda     (r1),y
        sta     file_name,y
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
        rts

; ------------------------------------------------------------------------
; Reads the o65 file named file_name, of the kind o65_want asks for (then
; WANT_ANY again), fast or through the KERNAL, with the splash showing it.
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
        lda     is_fast
        bne     @fast
        lda     #<kernal_byte
        ldx     #>kernal_byte
        jsr     o65_load
        jmp     @end
@fast:
        lda     #<fast_byte
        ldx     #>fast_byte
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
; Has the splash screen show the icon of the file read last, unless its
; tag asked for none (KIND_NO_ICON).
; ------------------------------------------------------------------------
show_icon:
        jsr     o65_no_icon
        bcs     @none
        jmp     BOOT_ICON
@none:
        rts

; ------------------------------------------------------------------------
; Opens the file named file_name: fast when the boot loader can, otherwise
; with the KERNAL, on CHANNEL, for reading.
;
; @return C  set when it cannot be opened
; ------------------------------------------------------------------------
open_file:
        lda     #0
        sta     is_fast
        sta     ended
        sta     disk_error
        jsr     kernal_in
        lda     #<file_name
        ldx     #>file_name
        jsr     BOOT_OPEN
        bcc     @fast
        cmp     #0
        beq     @kernal
        inc     disk_error              ; the drive could not read it
        jmp     kernal_out              ; C set
@fast:
        inc     is_fast
        jmp     kernal_out              ; C clear

@kernal:
        jsr     make_open_name
        lda     open_len
        ldx     #<open_name
        ldy     #>open_name
        jsr     SETNAM
        lda     #CHANNEL
        tay
        ldx     device
        jsr     SETLFS
        jsr     OPEN
        bcs     @out
        ldx     #CHANNEL
        jsr     CHKIN
@out:
        jmp     kernal_out

; ------------------------------------------------------------------------
; Closes the file, as it was opened, read to the end or not, and stops
; counting its blocks.
; ------------------------------------------------------------------------
close_file:
        lda     #0
        sta     counting
        lda     is_fast
        bne     @fast
        jmp     close_channel
@fast:
        jsr     kernal_in
        jsr     BOOT_CLOSE              ; it may send UNLISTEN
        jmp     kernal_out

; ------------------------------------------------------------------------
; Shows the name current on the splash screen, and counts its blocks
; while it loads.
; ------------------------------------------------------------------------
show_file:
        lda     #1
        sta     counting
        lda     #0
        sta     counted
        lda     #<file_name
        ldx     #>file_name
        jmp     BOOT_NAME

; ------------------------------------------------------------------------
; Writes the name current and ",U" (a USR file) into open_name.
; ------------------------------------------------------------------------
make_open_name:
        ldy     #0
@char:
        lda     file_name,y
        beq     @type
        sta     open_name,y
        iny
        bne     @char
@type:
        lda     #','
        sta     open_name,y
        iny
        lda     #'U'
        sta     open_name,y
        iny
        sty     open_len
        rts

looking: .byte  "CHECKING DRIVES", 0
bit_of: .byte   $01, $02, $04, $08, $10, $20, $40, $80
