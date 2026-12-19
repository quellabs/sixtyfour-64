; Loading the extensions at start (docs/plan.md, "Built in and loaded"):
; those the boot disk's list names (the SEQ file EXTENSIONS, a name a
; line), read with the C64's own KERNAL before the system has a disk
; extension of its own. Files have no suffix, and the disk is not
; searched: a listed file whose tag (its copy at the start of the file)
; says it is no extension is left after its first block, without a word.
; With no list, none are loaded.
;
; The KERNAL is banked in only for each call (kernal_call) and each byte
; read (kernal_byte), which therefore sit in the first part of the system;
; the rest runs at $E000, under the KERNAL's ROM, with it banked out. The
; KERNAL's zero page from $90 and its work area at $0200 to $03FF are left
; as it had them, and interrupts are off while it is used.
;
; An extension that cannot be loaded (not on the disk, not an extension,
; no room) is left out: the system starts without it.
;
; Started by the boot loader (booted), it reads each file fast when the
; loader can (BOOT_OPEN, a 1541), and goes on with the splash screen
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

        .export kxt_load_all, kxt_finish, kxt_load
        .export kxt_identify

        .import o65_load, o65_want, ext_add, queue_get, mem_new_block, drive_message
        .import o65_icon, booted
        .importzp event, r0, r1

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
LAST_DEVICE     = $BA           ; the device the system was loaded from
BANK_KERNAL     = $36           ; RAM, I/O, KERNAL (BASIC out)

CHANNEL         = 2             ; the logical file the loader uses
NAMES_MAX       = BOOT_KXT_MAX  ; extensions it loads
NAME_MAX        = 16            ; a name's characters on a 1541
NAME_SIZE       = BOOT_KXT_SIZE
RETURN          = 13
COMMANDS        = 15            ; the logical file and channel of a drive's commands
DRIVE_FIRST     = 8
DRIVES          = 8
MESSAGE_MAX     = 40
TRIES           = 20            ; for the message after UJ, 0.1 s apart
RESTART         = 30            ; tenths of a second a drive takes to start again
RESTART_TICK    = RESTART / DRIVE_UNITS ; tenths of a second a unit
SHOW_FULL       = 5             ; tenths of a second the full bar stays
SA_COMMANDS     = $6F

; Calls a KERNAL routine through kernal_call, keeping A. The KERNAL's
; table is at $FFxx, the high byte kernal_jsr keeps, so only the low byte
; is written; a routine elsewhere (the boot loader's) gets both, and the
; $FF back after, its results kept.
.macro KERNAL routine
        pha
        lda     #<routine
        sta     kernal_jsr + 1
    .if >(routine) <> $FF
        lda     #>routine
        sta     kernal_jsr + 2
    .endif
        pla
        jsr     kernal_call
    .if >(routine) <> $FF
        php
        pha
        lda     #$FF
        sta     kernal_jsr + 2
        pla
        plp
    .endif
.endmacro

        .segment "BSS"

device:     .res 1
name_count: .res 1              ; as the loader's list (BOOT_KXTS): the count,
names:      .res NAMES_MAX * NAME_SIZE  ; then the extensions, each ending in 0
name_at:    .res 1              ; reading the list: where in names
open_name:  .res NAME_MAX + 2   ; a name and ",U" for OPEN
open_len:   .res 1
ended:      .res 1              ; 1 once the last byte was read
disk_error: .res 1              ; 1 when the drive gave an error
saved_a:    .res 1
saved_x:    .res 1
saved_y:    .res 1
current:    .res 1              ; the name being loaded
file_name:  .res NAME_MAX + 1   ; and the name itself, ending in 0
want:       .res 1              ; kxt_load's
owner:      .res 1
drive:      .res 1              ; identify_drives': the drive, less 8
tries:      .res 1
present:    .res 1              ; a bit for each drive that answered
counting:   .res 1              ; 1: the bytes read count blocks for the splash
is_fast:    .res 1              ; 1: the file is read through BOOT_BYTE
counted:    .res 1              ; bytes of the block being loaded
tick_in:    .res 1              ; pauses before the next unit
ticking:    .res 1              ; 1 while the drives' units go by
message:    .res MESSAGE_MAX + 1
message_len: .res 1

        .segment "DATA"

; ------------------------------------------------------------------------
; Calls the KERNAL routine written into it with the KERNAL banked in,
; and banks it out again.
;
; @return  what the routine gives in A, X, Y and C
; ------------------------------------------------------------------------
kernal_call:
        pha
        lda     #BANK_KERNAL
        sta     CPU_PORT
        pla
kernal_jsr:
        jsr     $FF00                   ; the high byte stays $FF
        php
        pha
        lda     #BANK_IO
        sta     CPU_PORT
        pla
        plp
        rts

        .segment "CODE"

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
        KERNAL  CHRIN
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

        .segment "HICODE"

; ------------------------------------------------------------------------
; Loads the extensions the boot disk's list names into the list of
; extensions (ext_add); those that cannot be loaded are left out.
; Interrupts must be off.
; ------------------------------------------------------------------------
kxt_load_all:
        lda     #WANT_EXTENSION
        sta     o65_want
        lda     #0
        sta     name_count
        sta     counting
        sta     o65_icon + 1
        lda     booted
        beq     @no_splash
        lda     BOOT_ICON_DATA
        sta     o65_icon
        lda     BOOT_ICON_DATA + 1
        sta     o65_icon + 1
@no_splash:
        lda     LAST_DEVICE
        cmp     #8
        bcs     @device
        lda     #8
@device:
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
        lda     #WANT_ANY
        sta     o65_want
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
identify_drives:
        lda     booted
        beq     @asking
        lda     #<looking
        ldx     #>looking
        jsr     BOOT_NAME
@asking:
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
        jsr     splash_tick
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
        lda     device
        KERNAL  LISTEN
        lda     #SA_COMMANDS
        KERNAL  SECOND
        lda     #'U'
        KERNAL  CIOUT
        lda     #'J'
        KERNAL  CIOUT
        KERNAL  UNLSN
        rts

; ------------------------------------------------------------------------
; Reads the start-up message of the device drive + 8 if it was there,
; trying again while it is not ready.
; ------------------------------------------------------------------------
identify:
        ldx     drive
        lda     present
        and     bit_of,x
        beq     @done
        jsr     set_device
        lda     #TRIES
        sta     tries
@try:
        jsr     answers
        bcs     @again
        jsr     read_message
        bcc     @keep
@again:
        jsr     pause
        dec     tries
        bne     @try
@done:
        rts
@keep:
        jmp     keep_message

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
        lda     device
        KERNAL  LISTEN
        lda     #SA_COMMANDS
        KERNAL  SECOND
        KERNAL  UNLSN
        lda     STATUS
        asl
        rts

; ------------------------------------------------------------------------
; Reads the device's status line from its command channel into message.
;
; @return C  set when it does not answer
; ------------------------------------------------------------------------
read_message:
        lda     #0
        jsr     open_commands
        ldx     #COMMANDS
        KERNAL  CHKIN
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
; Opens the command channel of the device, sending it a command.
;
; @param A  the command's length, 0 for none (X, Y: where it is)
; ------------------------------------------------------------------------
open_commands:
        KERNAL  SETNAM
        lda     #COMMANDS
        ldx     device
        ldy     #COMMANDS
        KERNAL  SETLFS
        KERNAL  OPEN
        rts

; ------------------------------------------------------------------------
; Closes the command channel and sets input back to the keyboard.
; ------------------------------------------------------------------------
close_commands:
        KERNAL  CLRCHN
        lda     #COMMANDS
        KERNAL  CLOSE
        rts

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
; A unit of progress on the splash screen, if there is one.
; ------------------------------------------------------------------------
splash_tick:
        lda     booted
        beq     @done
        jmp     BOOT_TICK
@done:
        rts

; ------------------------------------------------------------------------
; Fills the splash screen's bar, if there is one, and leaves it a moment.
; ------------------------------------------------------------------------
kxt_finish:
        lda     booted
        beq     @done
        jsr     BOOT_FINISH
        lda     #SHOW_FULL
        sta     tries
@wait:
        jsr     pause
        dec     tries
        bne     @wait
@done:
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
; Finds the extensions' names: from the boot loader, which read the list
; already, or from the list.
; ------------------------------------------------------------------------
find_names:
        lda     booted
        bne     @loader
        jmp     read_list
@loader:
        lda     BOOT_KXTS
        sta     @name + 1
        lda     BOOT_KXTS + 1
        sta     @name + 2
        ldx     #0
@name:
        lda     $FFFF,x
        sta     name_count,x
        inx
        cpx     #1 + NAMES_MAX * NAME_SIZE
        bne     @name
        rts

; ------------------------------------------------------------------------
; Reads the list of extensions (EXTENSIONS: a name a line, each ending
; in RETURN) with the KERNAL, into names. With no list there are none.
; ------------------------------------------------------------------------
read_list:
        lda     #LIST_OPEN_LENGTH
        ldx     #<list_open
        ldy     #>list_open
        KERNAL  SETNAM
        lda     #CHANNEL
        jsr     open_channel
        bcs     @close
        jsr     name_slot
        stx     name_at
@byte:
        jsr     kernal_byte
        bcs     @end
        cmp     #RETURN
        beq     @line
        sta     saved_a
        lda     name_count              ; the list is full: the rest is
        cmp     #NAMES_MAX              ; left out
        bcs     @byte
        jsr     name_slot
        txa
        clc
        adc     #NAME_MAX
        cmp     name_at
        beq     @byte                   ; too long: the rest is left out
        ldx     name_at
        lda     saved_a
        sta     names,x
        inc     name_at
        jmp     @byte
@line:
        jsr     keep_name
        jmp     @byte
@end:
        jsr     keep_name
@close:
        jmp     close_channel

; ------------------------------------------------------------------------
; Ends the name read from the list and keeps it (an empty line is none),
; while there is room.
; ------------------------------------------------------------------------
keep_name:
        lda     name_count
        cmp     #NAMES_MAX
        bcs     @done
        jsr     name_slot
        cpx     name_at
        beq     @done
        ldx     name_at
        lda     #0
        sta     names,x
        inc     name_count
        jsr     name_slot
        stx     name_at
@done:
        rts

; ------------------------------------------------------------------------
; The offset in names of the name number name_count.
;
; @return X  the offset
; ------------------------------------------------------------------------
name_slot:
        lda     name_count
        ; fall through

; ------------------------------------------------------------------------
; The offset in names of a name.
;
; @param A  its number
; @return X  the offset
; ------------------------------------------------------------------------
name_offset:
        tax
        lda     #0
@add:
        dex
        bmi     @done
        clc
        adc     #NAME_SIZE
        bne     @add
@done:
        tax
        rts

; ------------------------------------------------------------------------
; Loads the file named current into the list of extensions; one that
; cannot be loaded is left out without a word.
; ------------------------------------------------------------------------
load_file:
        jsr     current_name
        jsr     show_file
        jsr     open_file
        bcc     @load
        lda     #0
        sta     counting
        jmp     close_channel

@load:
        ldy     #OWNER_SYSTEM
        jsr     read_o65
        php
        pha
        lda     #0
        sta     counting
        jsr     close_file
        pla
        plp
        bcs     @done                   ; left out
        jsr     ext_add
        bcs     @done
        lda     booted
        beq     @done
        jmp     BOOT_ICON
@done:
        rts

; ------------------------------------------------------------------------
; Copies the name current into file_name.
; ------------------------------------------------------------------------
current_name:
        lda     current
        jsr     name_offset
        ldy     #0
@char:
        lda     names,x
        sta     file_name,y
        beq     @done
        inx
        iny
        bne     @char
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
; @return C  set when it could not be read
; ------------------------------------------------------------------------
kxt_load:
        sta     want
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
        jsr     show_file
        jsr     open_file
        bcc     @load
        lda     #0
        sta     counting
        jsr     close_channel
        sec
        rts

@load:
        lda     want
        sta     o65_want
        ldy     owner
        jsr     read_o65
        php
        lda     #0
        sta     counting
        jsr     close_file
        lda     #WANT_ANY
        sta     o65_want
        plp
        bcs     @done
        lda     booted
        beq     @done
        jsr     BOOT_ICON
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Reads the o65 file opened, fast or through the KERNAL.
;
; @param Y  the owner of its memory
; @return C  set when it was left out
; ------------------------------------------------------------------------
read_o65:
        lda     #<kernal_byte
        ldx     #>kernal_byte
        pha
        lda     is_fast
        beq     @reader
        pla
        lda     #<fast_byte
        ldx     #>fast_byte
        pha
@reader:
        pla
        jmp     o65_load

; ------------------------------------------------------------------------
; Opens the file named file_name: fast when the boot loader can, otherwise
; with the KERNAL.
;
; @return C  set when it cannot be opened
; ------------------------------------------------------------------------
open_file:
        lda     #0
        sta     is_fast
        sta     ended
        sta     disk_error
        lda     booted
        beq     @kernal
        lda     #<file_name
        ldx     #>file_name
        KERNAL  BOOT_OPEN
        bcc     @fast
        cmp     #0
        beq     @kernal
        inc     disk_error              ; the drive could not read it
        sec
        rts
@fast:
        inc     is_fast
        rts

@kernal:
        jsr     make_open_name
        lda     open_len
        ldx     #<open_name
        ldy     #>open_name
        KERNAL  SETNAM
        lda     #CHANNEL
        jmp     open_channel

; ------------------------------------------------------------------------
; Closes the file, as it was opened, read to the end or not.
; ------------------------------------------------------------------------
close_file:
        lda     is_fast
        bne     @fast
        jmp     close_channel
@fast:
        KERNAL  BOOT_CLOSE              ; it may send UNLISTEN
        rts

; ------------------------------------------------------------------------
; Shows the name current on the splash screen, if there is one, and
; counts its blocks while it loads.
; ------------------------------------------------------------------------
show_file:
        lda     booted
        beq     @done
        sta     counting
        lda     #0
        sta     counted
        lda     #<file_name
        ldx     #>file_name
        jmp     BOOT_NAME
@done:
        rts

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

; ------------------------------------------------------------------------
; Opens CHANNEL on the device with the name set, and reads from it.
;
; @param A  the secondary address
; @return C  set when it cannot be opened
; ------------------------------------------------------------------------
open_channel:
        tay
        lda     #0
        sta     ended
        sta     disk_error
        lda     #CHANNEL
        ldx     device
        KERNAL  SETLFS
        KERNAL  OPEN
        bcs     @done
        ldx     #CHANNEL
        KERNAL  CHKIN
@done:
        rts

; ------------------------------------------------------------------------
; Closes CHANNEL and sets input back to the keyboard.
; ------------------------------------------------------------------------
close_channel:
        KERNAL  CLRCHN
        lda     #CHANNEL
        KERNAL  CLOSE
        rts

        .segment "RODATA"

list_open: .byte "EXTENSIONS,S"
LIST_OPEN_LENGTH = * - list_open
looking: .byte  "LOOKING FOR DRIVES", 0
bit_of: .byte   $01, $02, $04, $08, $10, $20, $40, $80
