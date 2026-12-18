; Loading the extensions at start (docs/plan.md, "Built in and loaded"):
; every .KXT file on the boot disk, read with the C64's own KERNAL before
; the system has a disk extension of its own.
;
; The KERNAL is banked in only for each call (kernal_call) and each byte
; read (kernal_byte), which therefore sit in the first part of the system;
; the rest runs at $E000, under the KERNAL's ROM, with it banked out. The
; KERNAL's zero page from $90 and its work area at $0200 to $03FF are left
; as it had them, and interrupts are off while it is used.
;
; A file that cannot be loaded is named on the screen afterwards, with
; why (kxt_report), until a key is pressed.
;
; Started by the boot loader (booted), it reads each file fast when the
; loader can (BOOT_OPEN, a 1541), and goes on with the splash screen
; through the loader's table (boot.inc): each file's name while it loads,
; a unit of progress for each block, its icon once it is in, and the
; drives' units while they start again; kxt_finish fills the bar.
;
; Then each device from 8 to 15 that answers is asked who it is (docs/plan.md,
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

        .export kxt_load_all, kxt_report, kxt_finish

        .import o65_load, ext_add, queue_get, mem_new_block, drive_message
        .import o65_icon, booted
        .importzp event, r0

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
NAMES_MAX       = BOOT_KXT_MAX  ; .KXT files it loads
NAME_MAX        = 16            ; a name's characters on a 1541
NAME_SIZE       = BOOT_KXT_SIZE
QUOTE           = $22
COMMANDS        = 15            ; the logical file and channel of a drive's commands
DRIVE_FIRST     = 8
DRIVES          = 8
MESSAGE_MAX     = 40
TRIES           = 20            ; for the message after UJ, 0.1 s apart
RESTART         = 30            ; tenths of a second a drive takes to start again
RESTART_TICK    = RESTART / DRIVE_UNITS ; tenths of a second a unit
SHOW_FULL       = 5             ; tenths of a second the full bar stays
SA_COMMANDS     = $6F

; Fills in the KERNAL routine for kernal_call, keeping A.
.macro KERNAL routine
        pha
        lda     #<routine
        sta     kernal_jsr + 1
        lda     #>routine
        sta     kernal_jsr + 2
        pla
        jsr     kernal_call
.endmacro

        .segment "BSS"

device:     .res 1
name_count: .res 1              ; as the loader's list (BOOT_KXTS): the count,
names:      .res NAMES_MAX * NAME_SIZE  ; then the .KXT files, each ending in 0
name_at:    .res 1              ; reading a directory line: where in names
quotes:     .res 1              ; the quotes seen on the line
open_name:  .res NAME_MAX + 2   ; a name and ",U" for OPEN
open_len:   .res 1
ended:      .res 1              ; 1 once the last byte was read
disk_error: .res 1              ; 1 when the drive gave an error
saved_a:    .res 1
saved_x:    .res 1
saved_y:    .res 1
current:    .res 1              ; the name being loaded
errors:     .res 1              ; files that could not be loaded
error_name: .res NAMES_MAX      ; each one's name, by number
error_code: .res NAMES_MAX      ; and why: O65_ or LOAD_
line:       .res 1              ; kxt_report's row
drive:      .res 1              ; identify_drives': the drive, less 8
tries:      .res 1
present:    .res 1              ; a bit for each drive that answered
counting:   .res 1              ; 1: the bytes read count blocks for the splash
is_fast:    .res 1              ; 1: the file is read through BOOT_BYTE
counted:    .res 1              ; bytes of the block being loaded
tick_in:    .res 1              ; pauses before the next unit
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
        jsr     $0000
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
; Loads every .KXT file on the boot disk into the list of extensions
; (ext_add); those that cannot be loaded are kept for kxt_report.
; Interrupts must be off.
; ------------------------------------------------------------------------
kxt_load_all:
        lda     #0
        sta     errors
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
        jmp     identify_drives

; ------------------------------------------------------------------------
; Asks each device from 8 to 15 who it is, and keeps the answers in
; drive_message: first which are there, then those are reset together,
; waited for together, and read one by one. No bus traffic may happen
; while a drive starts again: a 1541 holds DATA under ATN until its
; program runs, and misses an ATN that came before, so the bus hangs.
; ------------------------------------------------------------------------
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

        lda     #0
        sta     drive
@reset:
        jsr     reset_drive
        inc     drive
        lda     drive
        cmp     #DRIVES
        bcc     @reset

        lda     #RESTART
        sta     tries
        lda     #RESTART_TICK
        sta     tick_in
@wait:
        jsr     pause
        dec     tick_in
        bne     @next
        lda     #RESTART_TICK
        sta     tick_in
        jsr     splash_tick
@next:
        dec     tries
        bne     @wait

        lda     #0
        sta     drive
@read:
        jsr     identify
        inc     drive
        lda     drive
        cmp     #DRIVES
        bcc     @read
@done:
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
; Sends "UJ" to the device drive + 8 if it is there.
; ------------------------------------------------------------------------
reset_drive:
        ldx     drive
        lda     present
        and     bit_of,x
        beq     @done
        jsr     set_device
        jsr     send_uj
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
; Finds the .KXT files' names: from the boot loader, which read the
; directory already, or from the directory.
; ------------------------------------------------------------------------
find_names:
        lda     booted
        bne     @loader
        jmp     read_directory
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
; Reads the directory ("$", as LOAD"$",8 gives it: a BASIC listing) and
; keeps the names that end in .KXT.
; ------------------------------------------------------------------------
read_directory:
        lda     #1
        ldx     #<dollar
        ldy     #>dollar
        KERNAL  SETNAM
        lda     #0
        jsr     open_channel
        bcs     @close

        ; The load address, then line by line.
        jsr     kernal_byte
        jsr     kernal_byte
@line:
        jsr     kernal_byte             ; the link to the next line
        bcs     @close
        jsr     kernal_byte
        bcs     @close
        jsr     kernal_byte             ; the blocks
        jsr     kernal_byte
        bcs     @close
        jsr     read_line
        bcc     @line
@close:
        jmp     close_channel

; ------------------------------------------------------------------------
; Reads the rest of a directory line, to its 0, and keeps the name in its
; quotes when it ends in .KXT.
;
; @return C  set when the directory ended
; ------------------------------------------------------------------------
read_line:
        lda     #0
        sta     quotes
        lda     name_count
        cmp     #NAMES_MAX
        bcs     @skip_all
        jsr     name_slot
        stx     name_at
@byte:
        jsr     kernal_byte
        bcs     @done
        cmp     #0
        beq     @end
        cmp     #QUOTE
        beq     @quote
        ldx     quotes
        cpx     #1
        bne     @byte
        ldx     name_at
        sta     names,x
        inc     name_at
        jmp     @byte
@quote:
        inc     quotes
        jmp     @byte

@end:
        jsr     keep_name
        clc
@done:
        rts

@skip_all:
        jsr     kernal_byte
        bcs     @done
        cmp     #0
        bne     @skip_all
        clc
        rts

; ------------------------------------------------------------------------
; Ends the name read on the line, and keeps it when it ends in .KXT.
; ------------------------------------------------------------------------
keep_name:
        lda     quotes
        cmp     #2
        bcc     @drop
        ldx     name_at
        lda     #0
        sta     names,x

        ; At least one character, then ".KXT".
        jsr     name_slot
        stx     saved_x
        lda     name_at
        sec
        sbc     saved_x
        cmp     #5
        bcc     @drop
        ldx     name_at
        ldy     #3
@char:
        dex
        lda     names,x
        cmp     kxt,y
        bne     @drop
        dey
        bpl     @char
        inc     name_count
@drop:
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
; Loads the file named current into the list of extensions, or keeps why
; it could not be loaded.
; ------------------------------------------------------------------------
load_file:
        jsr     show_file
        jsr     open_file
        bcc     @load
        lda     #0
        sta     counting
        jsr     close_channel
        jmp     @disk

@load:
        lda     #<kernal_byte
        ldx     #>kernal_byte
        ldy     is_fast
        beq     @reader
        lda     #<fast_byte
        ldx     #>fast_byte
@reader:
        ldy     #OWNER_SYSTEM
        jsr     o65_load
        php
        pha
        lda     #0
        sta     counting
        jsr     close_file
        pla
        plp
        bcs     @failed
        jsr     ext_add
        bcs     @record
        lda     booted
        beq     @done
        jmp     BOOT_ICON
@done:
        rts

@failed:
        ldx     disk_error
        beq     @record
@disk:
        lda     #LOAD_DISK
@record:
        ldx     errors
        sta     error_code,x
        lda     current
        sta     error_name,x
        inc     errors
        rts

; ------------------------------------------------------------------------
; Opens the file named current: fast when the boot loader can, otherwise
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
        lda     current
        jsr     name_offset
        txa
        clc
        adc     #<names
        pha
        lda     #>names
        adc     #0
        tax
        pla
        KERNAL  BOOT_OPEN
        bcs     @kernal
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
; Closes the file, as it was opened.
; ------------------------------------------------------------------------
close_file:
        lda     is_fast
        bne     @fast
        jmp     close_channel
@fast:
        jmp     BOOT_CLOSE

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
        lda     current
        jsr     name_offset
        txa
        clc
        adc     #<names
        pha
        lda     #>names
        adc     #0
        tax
        pla
        jmp     BOOT_NAME
@done:
        rts

; ------------------------------------------------------------------------
; Writes the name current and ",U" (a USR file) into open_name.
; ------------------------------------------------------------------------
make_open_name:
        lda     current
        jsr     name_offset
        ldy     #0
@char:
        lda     names,x
        beq     @type
        sta     open_name,y
        inx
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

; ------------------------------------------------------------------------
; Names the files that could not be loaded on the screen, with why, and
; waits for a key or a click. Does nothing when all were loaded. The
; interrupt must be running.
; ------------------------------------------------------------------------
kxt_report:
        lda     errors
        beq     @done
        jsr     clear_screen

        lda     #0
        sta     line
        sta     current
@error:
        jsr     report_one
        inc     current
        lda     current
        cmp     errors
        bcc     @error
        inc     line
        lda     #<press
        ldx     #>press
        jsr     print
        jmp     wait_key
@done:
        rts

; ------------------------------------------------------------------------
; Writes "?CANNOT LOAD <name>: <why>" for error number current.
; ------------------------------------------------------------------------
report_one:
        lda     #<cannot
        ldx     #>cannot
        jsr     print
        ldx     current
        lda     error_name,x
        jsr     name_offset
        txa
        clc
        adc     #<names
        pha
        lda     #>names
        adc     #0
        tax
        pla
        jsr     print_more
        lda     #<colon
        ldx     #>colon
        jsr     print_more
        ldx     current
        ldy     error_code,x
        lda     why_low - 1,y
        ldx     why_high - 1,y
        jsr     print_more
        inc     line
        rts

; ------------------------------------------------------------------------
; Clears the screen: spaces in white.
; ------------------------------------------------------------------------
clear_screen:
        ldx     #0
@cell:
        lda     #' '
        sta     SCREEN,x
        sta     SCREEN + $100,x
        sta     SCREEN + $200,x
        sta     SCREEN + $2E8,x
        lda     #COLOR_WHITE
        sta     COLOR_RAM,x
        sta     COLOR_RAM + $100,x
        sta     COLOR_RAM + $200,x
        sta     COLOR_RAM + $2E8,x
        inx
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Writes a text at the start of row line (print), or on after the last
; one (print_more). The character set is indexed by ASCII.
;
; @param A  the text, ending in 0, low byte (X high byte)
; ------------------------------------------------------------------------
print:
        pha
        lda     #0
        sta     r0
        lda     line
        asl
        asl
        asl
        sta     saved_y                 ; line * 8, then * 40 = * 32 + * 8
        lda     #0
        sta     r0 + 1
        lda     line
        ldy     #5
@times_32:
        asl
        rol     r0 + 1
        dey
        bne     @times_32
        clc
        adc     saved_y
        sta     r0
        bcc     @screen
        inc     r0 + 1
@screen:
        lda     r0 + 1
        clc
        adc     #>SCREEN
        sta     r0 + 1
        pla
        ; fall through
print_more:
        sta     @text + 1
        stx     @text + 2
        ldx     #0
@char:
@text:
        lda     $FFFF,x
        beq     @done
        ldy     #0
        sta     (r0),y
        inc     r0
        bne     @next
        inc     r0 + 1
@next:
        inx
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Waits for a key or a mouse button.
; ------------------------------------------------------------------------
wait_key:
        jsr     queue_get
        bcs     wait_key
        lda     event + EVENT_TYPE
        and     #EV_KEY_DOWN | EV_MOUSE_DOWN
        beq     wait_key
        rts

        .segment "RODATA"

dollar: .byte   "$"
looking: .byte  "LOOKING FOR DRIVES", 0
bit_of: .byte   $01, $02, $04, $08, $10, $20, $40, $80
kxt:    .byte   ".KXT"
cannot: .byte   "?CANNOT LOAD ", 0
colon:  .byte   ": ", 0
press:  .byte   "PRESS A KEY", 0
why_1:  .byte   "BAD FILE", 0
why_2:  .byte   "NO ROOM", 0
why_3:  .byte   "NO TAG", 0
why_4:  .byte   "TOO NEW", 0
why_5:  .byte   "NOT AN EXTENSION", 0
why_6:  .byte   "TOO MANY", 0
why_7:  .byte   "DISK ERROR", 0
why_low:
        .byte   <why_1, <why_2, <why_3, <why_4, <why_5, <why_6, <why_7
why_high:
        .byte   >why_1, >why_2, >why_3, >why_4, >why_5, >why_6, >why_7
