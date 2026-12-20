; The boot loader (docs/plan.md, "The boot loader"): its second stage,
; LOADER, which the first (boot/stage1.s) loads at $B000, under BASIC's
; ROM, out of the way of the system, and starts at main. It is the
; mechanism, the same in every build: it reads the directory for the
; units and the list file EXTENSIONS for the extensions' names, loads the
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

        .import fast_open, fast_byte, fast_block, fast_close
        .import F_BUF, device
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
table_kxts:     .word   kxt_list
table_device:   .word   device
table_low:      .word   SPLASH_LOW
table_frame:    jmp     splash_frame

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
list_at:    .res 1              ; is_listed's: the entry, where and which
list_entry: .res 1
kxt_list:                       ; the extensions' names (table)
kxt_count:  .res 1
kxt_names:  .res BOOT_KXT_MAX * BOOT_KXT_SIZE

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
        jsr     read_list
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
; The interrupt while the KERNAL is in (the loader's, and the system's
; KERNAL calls): the splash's frame.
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
; the list names.
; ------------------------------------------------------------------------
note_file:
        jsr     is_boot_file
        bcs     @count
        jsr     is_listed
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
; Keeps the name read in kxt_list, while there is room.
; ------------------------------------------------------------------------
keep_kxt:
        lda     kxt_count
        cmp     #BOOT_KXT_MAX
        bcs     @done
        tax
        lda     #0
@place:
        dex
        bmi     @copy
        clc
        adc     #BOOT_KXT_SIZE
        jmp     @place
@copy:
        tax
        ldy     #0
@char:
        lda     name,y
        sta     kxt_names,x
        beq     @kept
        inx
        iny
        bne     @char
@kept:
        inc     kxt_count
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
; Tells whether the name read is one of boot_names: SYSTEM, and the files
; the build says the main program reads at start.
;
; @return C  set when it is
; ------------------------------------------------------------------------
is_boot_file:
        ldy     #0                      ; the list's place
@name:
        lda     boot_names,y
        beq     @no                     ; the list's end
        ldx     #0
@char:
        lda     boot_names,y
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
        lda     boot_names,y
        iny
        cmp     #0
        bne     @skip
        beq     @name
@no:
        clc
        rts

; ------------------------------------------------------------------------
; Tells whether the list names the name read.
;
; @return C  set when it does
; ------------------------------------------------------------------------
is_listed:
        lda     #0
        sta     list_at
        sta     list_entry
@entry:
        lda     list_entry
        cmp     kxt_count
        bcs     @no
        ldy     #0
        ldx     list_at
@char:
        lda     name,y
        cmp     kxt_names,x
        bne     @next
        inx
        iny
        cmp     #0
        bne     @char
        sec
        rts
@next:
        lda     list_at
        clc
        adc     #BOOT_KXT_SIZE
        sta     list_at
        inc     list_entry
        jmp     @entry
@no:
        clc
        rts

; ------------------------------------------------------------------------
; Reads the list of extensions to load (LIST_NAME: a name a line, each
; ending in RETURN) into kxt_list, for the system: fast when the drive
; allows, otherwise with the KERNAL. With no list, none are loaded.
; ------------------------------------------------------------------------
read_list:
        lda     #0
        sta     kxt_count
        sta     failed
        sta     name_len
        lda     #<list_name
        ldx     #>list_name
        jsr     fast_open
        bcc     @fast
        cmp     #0
        bne     @done                   ; the drive found no list
        lda     #LIST_OPEN_LENGTH
        ldx     #<list_open
        ldy     #>list_open
        jsr     SETNAM
        lda     #CHANNEL
        jsr     open_file
        lda     #0
        .byte   $2C                     ; bit $xxxx: skips the next lda
@fast:
        lda     #1
        sta     is_fast

@byte:
        jsr     next_byte
        bcs     @end
        cmp     #RETURN
        beq     @line
        ldx     name_len
        cpx     #NAME_MAX
        bcs     @byte
        sta     name,x
        inc     name_len
        bne     @byte
@line:
        jsr     list_name_read
        jmp     @byte
@end:
        jsr     list_name_read
        jmp     close_system
@done:
        rts

; ------------------------------------------------------------------------
; Ends a name read from the list, and keeps it (an empty line is none).
; ------------------------------------------------------------------------
list_name_read:
        ldx     name_len
        beq     @done
        lda     #0
        sta     name,x
        sta     name_len
        jmp     keep_kxt
@done:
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
; Opens SYSTEM: fast when the drive allows, otherwise with the KERNAL.
;
; @return C  set when it cannot be opened
; ------------------------------------------------------------------------
open_system:
        lda     #0
        sta     failed
        lda     #<system_name
        ldx     #>system_name
        jsr     fast_open
        lda     #1
        bcc     @fast
        lda     #SYSTEM_LENGTH
        ldx     #<system_name
        ldy     #>system_name
        jsr     SETNAM
        lda     #CHANNEL
        jsr     open_file
        lda     #0
@fast:
        sta     is_fast
        rts

; ------------------------------------------------------------------------
; Closes SYSTEM or the list, as it was opened.
; ------------------------------------------------------------------------
close_system:
        lda     is_fast
        beq     close_file
        jmp     fast_close

; ------------------------------------------------------------------------
; Reads the next byte of SYSTEM or the list, as it was opened.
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
SYSTEM_LENGTH = * - system_name - 1
boot_names:     .byte   "SYSTEM", 0, BOOT_NAMES, 0
cannot:         .byte   "?CANNOT LOAD SYSTEM", 0
dollar:         .byte   "$", 0
list_name:      .byte   "EXTENSIONS", 0
list_open:      .byte   "EXTENSIONS,S"
LIST_OPEN_LENGTH = * - list_open
