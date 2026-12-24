; The boot loader (docs/plan.md, "The boot loader"): its second stage,
; LOADER, which the first (boot/stage1.s) loads at $B000, under BASIC's
; ROM, out of the way of the system, and starts at main. It is the
; mechanism, the same in every build: it reads the directory for the
; units and the settings (SETTINGS) for the extensions' names, loads the
; system and starts it: fast from a 1541 (boot/fast.s), otherwise with
; the KERNAL, byte by byte. The system then loads its extensions,
; calling the loader's table at $B000 (src/include/boot.inc).
;
; What is shown meanwhile is the splash's, which the build chooses
; (boot/<splash>/splash.s, docs/plan.md "The kernel on its own"): the
; loader calls splash_screen first, splash_name for what is loading
; (splash_error when SYSTEM cannot be loaded),
; splash_progress as the units go by, splash_system once the system is
; in, and the table hands splash_name, splash_icon and splash_finish to
; the system. The splash keeps below its memory no system: SPLASH_LOW,
; the table's BOOT_LOW.
;
; The progress counts units: a block of each file to load (from the
; directory) and the drives' asking (DRIVE_UNITS), spread over 0 to 255
; (BAR_PIXELS) for the splash.

        .include "boot.inc"
        .include "main.inc"             ; BOOT_NAMES (build.ps1)
        .include "settings.inc"

        .import fast_open, fast_byte, fast_block, fast_close
        .import F_BUF, device, bus_calls
        .import splash_screen, splash_name, splash_progress, splash_icon
        .import splash_system, splash_finish, splash_icon_data, SPLASH_LOW
        .import splash_frame, splash_error
        .export main
        .exportzp ptr, cptr

; The machine.
VIC_CTRL1       = $D011
VIC_RASTER      = $D012
VIC_IRQ         = $D019
VIC_IRQ_ENABLE  = $D01A
CIA1_ICR        = $DC0D
CINV            = $0314         ; the KERNAL's IRQ goes on through it
IRQ_RETURN      = $EA81         ; the KERNAL's: Y, X, A back, RTI

; The KERNAL's routines and variables.
SETLFS          = $FFBA
SETNAM          = $FFBD
OPEN            = $FFC0
CLOSE           = $FFC3
CHKIN           = $FFC6
CLRCHN          = $FFCC
CHRIN           = $FFCF
STATUS          = $90
STATUS_EOF      = $40
LAST_DEVICE     = $BA
BLNSW           = $CC           ; not 0: the cursor does not blink

CHANNEL         = 2
QUOTE           = $22
RETURN          = 13
NAME_MAX        = 16

; A directory entry, as the drive keeps it (its block less the link).
ENTRY_SIZE      = 32            ; one after the other in a block
ENTRY_USED      = 30            ; the bytes of the last in a block
ENTRY_NAME      = 3             ; 16 bytes, padded with NAME_PAD
ENTRY_BLOCKS    = 28            ; 2 bytes
NAME_PAD        = $A0

BAR_PIXELS      = 255           ; the steps the units are spread over

        .segment "ZEROPAGE"

ptr:    .res 2                  ; for the loader and the splash alike
cptr:   .res 2

        .segment "LOADADDR2"
        .word   BOOT_TABLE

; ------------------------------------------------------------------------
; The table the system calls (src/include/boot.inc).
; ------------------------------------------------------------------------
        .segment "TABLE"

        .byte   "64"
table_name:     jmp     splash_name
table_tick:     jmp     tick
table_icon:     jmp     splash_icon
table_finish:   jmp     splash_finish
table_data:     .word   splash_icon_data
table_open:     jmp     fast_open
table_byte:     jmp     fast_byte
table_close:    jmp     fast_close
table_kxts:     .word   default_settings + DEFAULT_KXTS
table_device:   .word   device
table_low:      .word   SPLASH_LOW
table_frame:    jmp     splash_frame
table_settings: .word   default_settings
table_bus:      .word   bus_calls

        .assert table_name = BOOT_NAME, error, "BOOT_NAME moved"
        .assert table_tick = BOOT_TICK, error, "BOOT_TICK moved"
        .assert table_icon = BOOT_ICON, error, "BOOT_ICON moved"
        .assert table_finish = BOOT_FINISH, error, "BOOT_FINISH moved"
        .assert table_data = BOOT_ICON_DATA, error, "BOOT_ICON_DATA moved"
        .assert table_open = BOOT_OPEN, error, "BOOT_OPEN moved"
        .assert table_byte = BOOT_BYTE, error, "BOOT_BYTE moved"
        .assert table_close = BOOT_CLOSE, error, "BOOT_CLOSE moved"
        .assert table_kxts = BOOT_KXTS, error, "BOOT_KXTS moved"
        .assert table_device = BOOT_DEVICE, error, "BOOT_DEVICE moved"
        .assert table_low = BOOT_LOW, error, "BOOT_LOW moved"
        .assert table_frame = BOOT_FRAME, error, "BOOT_FRAME moved"
        .assert table_settings = BOOT_SETTINGS, error, "BOOT_SETTINGS moved"
        .assert table_bus = BOOT_BUS, error, "BOOT_BUS moved"

        .segment "BSS"

total:      .res 2              ; the units of the whole start
acc:        .res 2              ; tick's: units not yet a pixel, times BAR_PIXELS
pixels:     .res 1              ; the progress, 0 to BAR_PIXELS
ended:      .res 1              ; get_byte's: 1 after the last byte
failed:     .res 1              ; and 1 after an error
counted:    .res 1              ; bytes of the block being loaded
is_fast:    .res 1              ; 1 while the file is read fast
dest:       .res 2              ; load_blocks': where the next block goes
blocks:     .res 2              ; a directory line's
quotes:     .res 1
name:       .res NAME_MAX + 1   ; a directory line's name, ending in 0
name_len:   .res 1
left:       .res 1              ; count_units': bytes of the block not yet read
at:         .res 1              ; and where its next entry is in F_BUF
names_end:  .res 1              ; is_in_list's: past the list's last byte
got:        .res 1              ; try_settings': the bytes read
kxts_at:    .res 1              ; and where the extensions' record is, or 0
opening:    .res 2              ; open_named's

        .segment "FASTBSS"              ; the room beside the fast loader

SETTINGS_ROOM   = 256
settings:   .res SETTINGS_ROOM  ; SETTINGS as read
        .assert settings + SETTINGS_ROOM <= F_BUF, lderror, "the settings run into F_BUF"

        .segment "CODE"

; ------------------------------------------------------------------------
; Has the splash shown, counts the units, loads the system and starts
; it; when it cannot, says so and stops.
; ------------------------------------------------------------------------
main:
        lda     #1
        sta     BLNSW                   ; the old screen is the system's now
        lda     #0
        sta     acc
        sta     acc + 1
        sta     pixels

        jsr     splash_screen
        jsr     frames_on
        jsr     read_settings
        jsr     count_units
        lda     #<system_name
        ldx     #>system_name
        jsr     splash_name
        jsr     load_system
        bcs     @failed
        jsr     splash_system
        jmp     SYSTEM_START

@failed:
        lda     #<cannot
        ldx     #>cannot
        jsr     splash_error
@stop:
        jmp     @stop

; ------------------------------------------------------------------------
; Calls the splash once a frame from here on (splash_frame): a raster
; interrupt at BOOT_FRAME_LINE, through the KERNAL's IRQ, whose timer
; interrupt goes off. The system keeps it going until its boot ends.
; ------------------------------------------------------------------------
frames_on:
        sei
        lda     #%01111111
        sta     CIA1_ICR
        lda     CIA1_ICR                ; reading clears what was pending
        lda     #<frame_irq
        sta     CINV
        lda     #>frame_irq
        sta     CINV + 1
        lda     #BOOT_FRAME_LINE
        sta     VIC_RASTER
        lda     VIC_CTRL1
        and     #%01111111              ; bit 8 of the line
        sta     VIC_CTRL1
        lda     #%00000001
        sta     VIC_IRQ_ENABLE
        sta     VIC_IRQ
        cli
        rts

; ------------------------------------------------------------------------
; The interrupt while the KERNAL is in, until the system runs: the
; splash's frame.
; ------------------------------------------------------------------------
frame_irq:
        lda     #%00000001
        sta     VIC_IRQ                 ; acknowledge the raster interrupt
        jsr     splash_frame
        jmp     IRQ_RETURN

; ------------------------------------------------------------------------
; One unit done (table): the progress grows by BAR_PIXELS / total, and
; the splash shows it.
; ------------------------------------------------------------------------
tick:
        lda     acc
        clc
        adc     #BAR_PIXELS
        sta     acc
        bcc     @step
        inc     acc + 1
@step:
        ; As many pixels as acc holds totals.
        lda     acc
        cmp     total
        lda     acc + 1
        sbc     total + 1
        bcc     @show
        lda     acc
        sbc     total
        sta     acc
        lda     acc + 1
        sbc     total + 1
        sta     acc + 1
        lda     pixels
        cmp     #BAR_PIXELS
        bcs     @step
        inc     pixels
        bne     @step
@show:
        lda     pixels
        jmp     splash_progress

; ------------------------------------------------------------------------
; Counts the units (the blocks of SYSTEM, SHELL and each extension listed,
; and the drives'): from the
; directory's own blocks, fast from a 1541, otherwise from the listing
; the KERNAL gives.
; ------------------------------------------------------------------------
count_units:
        lda     #DRIVE_UNITS
        sta     total
        lda     #0
        sta     total + 1
        lda     #<dollar
        ldx     #>dollar
        jsr     fast_open
        bcs     count_listing

        ; Block by block, 8 entries of 32 bytes in each (the last 30).
@block:
        jsr     fast_block
        bcs     @end
        cmp     #0
        beq     @end
        sta     left
        stx     at
@entry:
        lda     left
        cmp     #ENTRY_USED
        bcc     @block
        ldx     at
        jsr     read_entry
        bcs     @skip
        jsr     note_file
@skip:
        lda     at
        clc
        adc     #ENTRY_SIZE
        sta     at
        lda     left
        sec
        sbc     #ENTRY_SIZE
        sta     left
        bcs     @entry
        bcc     @block
@end:
        jmp     fast_close

; ------------------------------------------------------------------------
; Takes a directory entry's name and blocks.
;
; @param X  where it is in F_BUF
; @return C  set when it is no file
; ------------------------------------------------------------------------
read_entry:
        lda     F_BUF,x                 ; the type: bit 7 a closed file
        bpl     @none
        and     #%00000111
        beq     @none
        lda     F_BUF + ENTRY_BLOCKS,x
        sta     blocks
        lda     F_BUF + ENTRY_BLOCKS + 1,x
        sta     blocks + 1
        ldy     #0
@char:
        lda     F_BUF + ENTRY_NAME,x
        cmp     #NAME_PAD
        beq     @end
        sta     name,y
        inx
        iny
        cpy     #NAME_MAX
        bne     @char
@end:
        lda     #0
        sta     name,y
        sty     name_len
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Counts the units and keeps the names as count_units, from the listing
; LOAD"$" gives: the load address, then line by line the link (0 after
; the last), the blocks, the text.
; ------------------------------------------------------------------------
count_listing:
        lda     #1
        ldx     #<dollar
        ldy     #>dollar
        jsr     SETNAM
        lda     #0
        jsr     open_file
        bcs     @close
        jsr     get_byte
        jsr     get_byte
@line:
        jsr     get_byte
        bcs     @close
        sta     blocks
        jsr     get_byte
        bcs     @close
        ora     blocks
        beq     @close
        jsr     get_byte
        sta     blocks
        jsr     get_byte
        sta     blocks + 1
        bcs     @close
        jsr     read_name
        bcs     @close
        jsr     note_file
        jmp     @line
@close:
        jmp     close_file

; ------------------------------------------------------------------------
; Counts the file read (name, blocks) when the start loads it: SYSTEM,
; the main program and what its boot reads (boot_names), or an extension
; the settings name.
; ------------------------------------------------------------------------
note_file:
        lda     #<boot_names
        ldx     #>boot_names
        jsr     is_in_list
        bcs     @count
        lda     table_kxts
        ldx     table_kxts + 1
        jsr     is_in_list
        bcc     @done
@count:
        lda     total
        clc
        adc     blocks
        sta     total
        lda     total + 1
        adc     blocks + 1
        sta     total + 1
@done:
        rts

; ------------------------------------------------------------------------
; Reads the rest of a directory line, to its 0, keeping the name in its
; quotes.
;
; @return C  set when the directory ended
; ------------------------------------------------------------------------
read_name:
        lda     #0
        sta     quotes
        sta     name_len
@byte:
        jsr     get_byte
        bcs     @done
        cmp     #0
        beq     @end
        cmp     #QUOTE
        beq     @quote
        ldx     quotes
        cpx     #1
        bne     @byte
        ldx     name_len
        cpx     #NAME_MAX
        bcs     @byte
        sta     name,x
        inc     name_len
        bne     @byte
@quote:
        inc     quotes
        bne     @byte
@end:
        ldx     name_len
        lda     #0
        sta     name,x
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether a list has the name read: boot_names, or the extensions'.
;
; @param A  the list, low byte (X high byte): how many bytes, then the
;           names, each ending in 0
; @return C  set when it has
; ------------------------------------------------------------------------
is_in_list:
        sta     ptr
        stx     ptr + 1
        ldy     #0
        lda     (ptr),y
        clc
        adc     #1
        sta     names_end
        iny
@name:
        cpy     names_end
        bcs     @no
        ldx     #0
@char:
        lda     (ptr),y
        cmp     name,x
        bne     @skip
        iny
        inx
        cmp     #0
        bne     @char
        sec
        rts
@skip:
        ; On to the next name: past this one's 0.
        lda     (ptr),y
        iny
        cmp     #0
        bne     @skip
        beq     @name                   ; always
@no:
        clc
        rts

; ------------------------------------------------------------------------
; Reads the settings for the system: SETTINGS, or what a save cut short
; left (RECORDS' REC_SAVE scratches the old file only once the new one is
; whole), or when neither is good the build's, which the table has.
; ------------------------------------------------------------------------
read_settings:
        lda     #<settings_name
        ldx     #>settings_name
        jsr     try_settings
        bcc     @done
        lda     #<settings_tmp
        ldx     #>settings_tmp
        jmp     try_settings
@done:
        rts

; ------------------------------------------------------------------------
; Reads a file into settings and, if it is good, puts it in the table: its
; magic and kind, its records one after the other, and the 0 that ends
; them within what was read. A file with no record for the extensions
; leaves the build's.
;
; @param A  its name, low byte (X high byte)
; @return C  set when it is not good
; ------------------------------------------------------------------------
try_settings:
        jsr     open_named
        bcs     @close
        lda     #0
        sta     got
        sta     kxts_at
@byte:
        jsr     next_byte
        bcs     @end
        ldx     got
        cpx     #SETTINGS_ROOM - 1
        bcs     @byte
        sta     settings,x
        inc     got
        bne     @byte                   ; always
@end:
        jsr     close_system
        lda     failed
        bne     @bad

        ldx     #SETTINGS_HEAD - 1
@head:
        lda     settings,x
        cmp     default_settings,x
        bne     @bad
        dex
        bpl     @head
        ldx     #SETTINGS_HEAD
@record:
        cpx     got
        bcs     @bad
        lda     settings,x              ; its tag, or the end's 0
        beq     @good
        inx
        cmp     #SET_EXTENSIONS
        bne     @next
        stx     kxts_at
@next:
        txa                             ; past its length and its data
        sec
        adc     settings,x
        tax
        bcc     @record
@bad:
        sec
        rts
@close:
        jsr     close_system
        sec
        rts
@good:
        lda     #<settings
        sta     table_settings
        ldx     #>settings
        stx     table_settings + 1
        ldy     kxts_at
        beq     @done
        clc
        adc     kxts_at
        sta     table_kxts
        bcc     @page
        inx
@page:
        stx     table_kxts + 1
@done:
        clc
        rts

; ------------------------------------------------------------------------
; Loads SYSTEM at the address its first two bytes give, a unit for each
; block. It must end below the splash's memory (SPLASH_LOW).
;
; @return C  set when it could not be loaded
; ------------------------------------------------------------------------
load_system:
        jsr     open_system
        bcs     @failed
        lda     #0
        sta     counted
        jsr     next_byte
        sta     @store + 1
        jsr     next_byte
        sta     @store + 2
        bcs     @failed
        lda     is_fast
        beq     @byte
        lda     @store + 1
        ldx     @store + 2
        jmp     load_blocks

@byte:
        jsr     next_byte
        bcs     @end
@store:
        sta     $FFFF
        inc     @store + 1
        bne     @count
        inc     @store + 2
        lda     @store + 2
        cmp     #>SPLASH_LOW
        bcs     @failed
@count:
        inc     counted
        lda     counted
        cmp     #BLOCK_BYTES
        bne     @byte
        lda     #0
        sta     counted
        jsr     tick
        jmp     @byte

@end:
        lda     failed
        bne     @failed
        jsr     close_system
        clc
        rts
@failed:
        jsr     close_system
        sec
        rts

; ------------------------------------------------------------------------
; Loads the rest of SYSTEM read fast, a block at a time, each a unit.
;
; @param A  where it goes, low byte (X high byte)
; @return C  set when it could not be loaded
; ------------------------------------------------------------------------
load_blocks:
        sta     dest
        stx     dest + 1
@block:
        jsr     fast_block
        bcs     @failed
        cmp     #0
        beq     @end
        sta     counted
        lda     dest
        sta     ptr
        lda     dest + 1
        sta     ptr+1
        ldy     #0
@copy:
        lda     F_BUF,x
        sta     (ptr),y
        inx
        iny
        cpy     counted
        bne     @copy

        ; On past it, below the splash's memory.
        tya
        clc
        adc     dest
        sta     dest
        bcc     @below
        inc     dest + 1
@below:
        lda     dest + 1
        cmp     #>SPLASH_LOW
        bcs     @failed
        jsr     tick
        jmp     @block

@end:
        jsr     fast_close
        clc
        rts
@failed:
        jsr     fast_close
        sec
        rts

; ------------------------------------------------------------------------
; Opens SYSTEM, or a file: fast when the drive allows, otherwise with the
; KERNAL.
;
; @param A  its name (open_named), low byte (X high byte)
; @return C  set when it cannot be opened
; ------------------------------------------------------------------------
open_system:
        lda     #<system_name
        ldx     #>system_name
open_named:
        sta     opening
        stx     opening + 1
        ldy     #0
        sty     failed
        sty     is_fast
        jsr     fast_open
        bcc     @fast
        cmp     #1                      ; 1: the drive found none, nor would
        bcs     @done                   ; the KERNAL
        lda     opening
        sta     ptr
        lda     opening + 1
        sta     ptr + 1
        ldy     #$FF
@length:
        iny
        lda     (ptr),y
        bne     @length
        tya
        ldx     opening
        ldy     opening + 1
        jsr     SETNAM
        lda     #CHANNEL
        jmp     open_file
@fast:
        inc     is_fast
@done:
        rts

; ------------------------------------------------------------------------
; Closes SYSTEM or the settings, as it was opened.
; ------------------------------------------------------------------------
close_system:
        lda     is_fast
        beq     close_file
        jmp     fast_close

; ------------------------------------------------------------------------
; Reads the next byte of SYSTEM or the settings, as it was opened.
;
; @return A  the byte; C set when there is none (the end, or an error:
;            failed 1)
; ------------------------------------------------------------------------
next_byte:
        lda     is_fast
        beq     get_byte
        jsr     fast_byte
        bcc     @done
        cmp     #0
        beq     @none                   ; A 0: the end
        sta     failed
@none:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Opens CHANNEL on the device with the name set, and reads from it.
;
; @param A  the secondary address
; @return C  set when it cannot be opened
; ------------------------------------------------------------------------
open_file:
        tay
        lda     #0
        sta     ended
        sta     failed
        lda     #CHANNEL
        ldx     device
        jsr     SETLFS
        jsr     OPEN
        bcs     @done
        ldx     #CHANNEL
        jsr     CHKIN
@done:
        rts

; ------------------------------------------------------------------------
; Closes CHANNEL and sets input back to the keyboard.
; ------------------------------------------------------------------------
close_file:
        jsr     CLRCHN
        lda     #CHANNEL
        jmp     CLOSE

; ------------------------------------------------------------------------
; Reads the next byte of the open file.
;
; @return A  the byte; C set when there is none (the end, or an error:
;            failed 1)
; ------------------------------------------------------------------------
get_byte:
        lda     ended
        bne     @none
        jsr     CHRIN
        pha
        lda     STATUS
        and     #STATUS_EOF
        beq     @status
        inc     ended
@status:
        lda     STATUS
        and     #<~STATUS_EOF
        bne     @error
        pla
        clc
        rts
@error:
        pla
        lda     #1
        sta     failed
        sta     ended
@none:
        sec
        rts

        .segment "RODATA"

system_name:    .byte   "SYSTEM", 0
settings_name:  .byte   SETTINGS_NAME, 0
settings_tmp:   .byte   SETTINGS_NAME, ".TMP", 0
boot_names:     .byte   boot_names_end - boot_names - 1
                .byte   "SYSTEM", 0, BOOT_NAMES
boot_names_end:
cannot:         .byte   "?CANNOT LOAD SYSTEM", 0
dollar:         .byte   "$", 0

; The settings the build puts on the disk too (disk/settings.s): their
; head, then the extensions' record, whose length the table points at.
default_settings:
        .incbin "settings.seq"
SETTINGS_HEAD   = 3
DEFAULT_KXTS    = SETTINGS_HEAD + 1
