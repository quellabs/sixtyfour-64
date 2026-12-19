; The boot loader (docs/plan.md, "The boot loader"): its second stage,
; LOADER, which the first (boot/stage1.s) loads at $B000, under BASIC's
; ROM, out of the way of the system, and starts at main. It shows the
; splash screen (the logo, a row of icons for what is loaded, the name of
; what is loading and a progress bar), reads the directory for the units
; and the extensions' names, loads the system and starts it: fast from a
; 1541 (boot/fast.s), otherwise with the KERNAL, byte by byte. The system
; then loads its extensions, calling the loader's table at $B000
; (src/include/boot.inc) to go on showing them.
;
; The screen is the system's: VIC bank 3, the screen at $C000, the
; characters at $C800, here a set of the loader's own: text from the ROM, the logo's pairs of
; half-width characters, the bar's and the icons'.
;
; The progress bar counts units: a block of each file to load (from the
; directory) and the drives' asking (DRIVE_UNITS).

        .include "boot.inc"

        .import fast_open, fast_byte, fast_block, fast_close
        .import F_BUF, device
        .export main
        .exportzp ptr, cptr

; The machine.
CPU_PORT        = $01
BANK_LOADER     = $36           ; RAM at $A000, I/O, the KERNAL
BANK_CHARS      = $32           ; RAM at $A000, the character ROM, the KERNAL
CHARROM         = $D000
SCREEN          = $C000
CHARSET         = $C800
COLOR_RAM       = $D800
VIC_CTRL1       = $D011
VIC_MEMPTR      = $D018
VIC_BORDER      = $D020
VIC_PAPER       = $D021
CIA2_PRA        = $DD00
CIA2_DDRA       = $DD02
COLOR_WHITE     = 1
COLOR_CYAN      = 3
COLOR_BLUE      = 6
COLOR_LIGHTBLUE = 14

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

; The character set: text as ASCII from $20 to $5F, then the bar's, the
; logo's and the icons'.
BAR_EMPTY       = $60           ; and on to $68: 0 to 8 pixels filled
BAR_LEFT        = $69
BAR_RIGHT       = $6A
LOGO_FIRST      = $80           ; up to 32 (build.ps1)
ICON_FIRST      = $A0           ; 9 for each icon

; The screen.
LOGO_ROW        = 4
LOGO_COL        = 2
LOGO_ROWS       = 6
LOGO_COLS       = 36
ICON_ROW        = 14
ICON_COL        = BAR_COL       ; and every 4 columns on, as far as the bar
ICONS_MAX       = BAR_CELLS / 4
TEXT_ROW        = 19
TEXT_COL        = 4
TEXT_MAX        = 32
BAR_ROW         = 21
BAR_COL         = 4
BAR_CELLS       = 32
BAR_PIXELS      = 255           ; the pixels the units are spread over

        .segment "ZEROPAGE"

ptr:    .res 2                  ; a cell on the screen
cptr:   .res 2                  ; and its colour

        .segment "LOADADDR2"
        .word   BOOT_TABLE

; ------------------------------------------------------------------------
; The table the system calls (src/include/boot.inc).
; ------------------------------------------------------------------------
        .segment "TABLE"

        .byte   "64"
table_name:     jmp     show_name
table_tick:     jmp     tick
table_icon:     jmp     show_icon
table_finish:   jmp     finish
table_data:     .word   icon
table_open:     jmp     fast_open
table_byte:     jmp     fast_byte
table_close:    jmp     fast_close
table_kxts:     .word   kxt_list
table_device:   .word   device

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

        .segment "BSS"

icon:       .res ICON_SIZE      ; the icon to draw next
icons:      .res 1              ; icons drawn
total:      .res 2              ; the units of the whole start
acc:        .res 2              ; tick's: units not yet a pixel, times BAR_PIXELS
pixels:     .res 1              ; the bar's filled pixels
ended:      .res 1              ; get_byte's: 1 after the last byte
failed:     .res 1              ; and 1 after an error
counted:    .res 1              ; bytes of the block being loaded
is_fast:    .res 1              ; 1 while the file is read fast
dest:       .res 2              ; load_blocks': where the next block goes
blocks:     .res 2              ; a directory line's
quotes:     .res 1
name:       .res NAME_MAX + 1   ; a directory line's name, ending in 0
name_len:   .res 1
row:        .res 1              ; for drawing
column:     .res 1
code:       .res 1
logo_at:    .res 1
left:       .res 1              ; count_units': bytes of the block not yet read
at:         .res 1              ; and where its next entry is in F_BUF
list_at:    .res 1              ; is_listed's: the entry, where and which
list_entry: .res 1
kxt_list:                       ; the extensions' names (table)
kxt_count:  .res 1
kxt_names:  .res BOOT_KXT_MAX * BOOT_KXT_SIZE

        .segment "CODE"

; ------------------------------------------------------------------------
; Shows the splash screen, counts the units, loads the system and starts
; it; when it cannot, says so and stops.
; ------------------------------------------------------------------------
main:
        lda     #1
        sta     BLNSW                   ; the old screen is the system's now
        lda     #0
        sta     icons
        sta     acc
        sta     acc + 1
        sta     pixels

        jsr     screen_setup
        jsr     read_list
        jsr     count_units
        lda     #<system_name
        ldx     #>system_name
        jsr     show_name
        jsr     load_system
        bcs     @failed

        ; Its icon, then the system.
        ldx     #ICON_SIZE - 1
@icon:
        lda     system_icon,x
        sta     icon,x
        dex
        bpl     @icon
        jsr     show_icon
        jmp     SYSTEM_START

@failed:
        lda     #<cannot
        ldx     #>cannot
        jsr     show_name
@stop:
        jmp     @stop

; ------------------------------------------------------------------------
; Points the VIC-II at bank 3 and the loader's characters, sets the
; colours, and draws the logo and the empty bar; the picture is off
; meanwhile.
; ------------------------------------------------------------------------
screen_setup:
        lda     VIC_CTRL1
        and     #%11101111
        sta     VIC_CTRL1
        lda     CIA2_DDRA
        ora     #%00000011
        sta     CIA2_DDRA
        lda     CIA2_PRA
        and     #%11111100              ; bank 3 is %00
        sta     CIA2_PRA
        lda     #%00000010              ; screen at $0000, characters at $0800
        sta     VIC_MEMPTR
        lda     #COLOR_LIGHTBLUE
        sta     VIC_BORDER
        lda     #COLOR_BLUE
        sta     VIC_PAPER

        jsr     build_charset
        jsr     clear_screen
        jsr     draw_logo
        jsr     draw_frame
        lda     VIC_CTRL1
        ora     #%00010000
        sta     VIC_CTRL1
        rts

; ------------------------------------------------------------------------
; Builds the character set: all clear, the ROM's upper case letters,
; digits and signs at their ASCII codes, the bar's and the logo's.
; ------------------------------------------------------------------------
build_charset:
        lda     #<CHARSET
        sta     ptr
        lda     #>CHARSET
        sta     ptr+1
        ldx     #8
        ldy     #0
        tya
@clear:
        sta     (ptr),y
        iny
        bne     @clear
        inc     ptr+1
        dex
        bne     @clear

        ; The ROM's screen codes 0 to 31 (@, A to Z...) go to ASCII $40,
        ; 32 to 63 (space, digits, signs) stay. The I/O is out meanwhile.
        sei
        lda     #BANK_CHARS
        sta     CPU_PORT
        ldx     #0
@rom:
        lda     CHARROM,x
        sta     CHARSET + $40 * 8,x
        lda     CHARROM + $100,x
        sta     CHARSET + $20 * 8,x
        inx
        bne     @rom
        lda     #BANK_LOADER
        sta     CPU_PORT
        cli

        ldx     #0
@bar:
        lda     bar_chars,x
        sta     CHARSET + BAR_EMPTY * 8,x
        inx
        cpx     #BAR_CHARS_SIZE
        bne     @bar
        ldx     #0
@logo:
        lda     logo_chars,x
        sta     CHARSET + LOGO_FIRST * 8,x
        inx
        bne     @logo
        rts

; ------------------------------------------------------------------------
; Clears the screen: spaces in light blue.
; ------------------------------------------------------------------------
clear_screen:
        ldx     #0
@cell:
        lda     #' '
        sta     SCREEN,x
        sta     SCREEN + $100,x
        sta     SCREEN + $200,x
        sta     SCREEN + $2E8,x
        lda     #COLOR_LIGHTBLUE
        sta     COLOR_RAM,x
        sta     COLOR_RAM + $100,x
        sta     COLOR_RAM + $200,x
        sta     COLOR_RAM + $2E8,x
        inx
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Draws the logo, each row in its colour.
; ------------------------------------------------------------------------
draw_logo:
        lda     #0
        sta     row
        sta     logo_at
@row:
        lda     row
        clc
        adc     #LOGO_ROW
        ldx     #LOGO_COL
        jsr     locate
        ldy     #0
@cell:
        ldx     logo_at
        lda     logo_screen,x
        sta     (ptr),y
        ldx     row
        lda     logo_colours,x
        sta     (cptr),y
        inc     logo_at
        iny
        cpy     #LOGO_COLS
        bne     @cell
        inc     row
        lda     row
        cmp     #LOGO_ROWS
        bne     @row
        rts

; ------------------------------------------------------------------------
; Draws the empty bar between its ends, in white.
; ------------------------------------------------------------------------
draw_frame:
        lda     #BAR_ROW
        ldx     #BAR_COL - 1
        jsr     locate
        ldy     #0
        lda     #BAR_LEFT
@cell:
        sta     (ptr),y
        lda     #COLOR_WHITE
        sta     (cptr),y
        lda     #BAR_EMPTY
        iny
        cpy     #BAR_CELLS + 1
        bne     @cell
        lda     #BAR_RIGHT
        sta     (ptr),y
        lda     #COLOR_WHITE
        sta     (cptr),y
        rts

; ------------------------------------------------------------------------
; Points ptr at a cell of the screen and cptr at its colour.
;
; @param A  the row
; @param X  the column
; ------------------------------------------------------------------------
locate:
        tay
        txa
        clc
        adc     row_low,y
        sta     ptr
        sta     cptr
        lda     row_high,y
        adc     #0
        tax
        clc
        adc     #>SCREEN
        sta     ptr+1
        txa
        clc
        adc     #>COLOR_RAM
        sta     cptr+1
        rts

; ------------------------------------------------------------------------
; Shows what is loading, and sets the icon back to the default (table).
;
; @param A  the text, ending in 0, low byte (X high byte)
; ------------------------------------------------------------------------
show_name:
        sta     @text + 1
        stx     @text + 2
        lda     #TEXT_ROW
        ldx     #TEXT_COL
        jsr     locate
        ldy     #0
@char:
@text:
        lda     $FFFF,y
        beq     @pad
        cmp     #' '
        bcc     @odd
        cmp     #$60
        bcc     @put
@odd:
        lda     #'?'
@put:
        sta     (ptr),y
        iny
        cpy     #TEXT_MAX
        bne     @char
        beq     @default
@pad:
        lda     #' '
        sta     (ptr),y
        iny
        cpy     #TEXT_MAX
        bne     @pad

@default:
        ldx     #ICON_SIZE - 1
@icon:
        lda     default_icon,x
        sta     icon,x
        dex
        bpl     @icon
        rts

; ------------------------------------------------------------------------
; Draws icon in the next place of the row (table): its characters into
; the set, then its cells.
; ------------------------------------------------------------------------
show_icon:
        lda     icons
        cmp     #ICONS_MAX
        bcs     @done

        ; Its characters: ICON_FIRST + icons * 9 on.
        lda     #<(CHARSET + ICON_FIRST * 8)
        sta     ptr
        lda     #>(CHARSET + ICON_FIRST * 8)
        sta     ptr+1
        ldx     icons
@place:
        dex
        bmi     @copy
        lda     ptr
        clc
        adc     #9 * 8
        sta     ptr
        bcc     @place
        inc     ptr+1
        bcs     @place
@copy:
        ldy     #9 * 8 - 1
@byte:
        lda     icon + 1,y
        sta     (ptr),y
        dey
        bpl     @byte

        ; Its cells: three rows of three.
        lda     icons
        asl
        asl
        asl
        clc
        adc     icons
        adc     #ICON_FIRST
        sta     code
        lda     icons
        asl
        asl
        adc     #ICON_COL
        sta     column
        lda     #0
        sta     row
@row:
        lda     row
        clc
        adc     #ICON_ROW
        ldx     column
        jsr     locate
        ldy     #0
@cell:
        lda     code
        sta     (ptr),y
        inc     code
        lda     icon
        sta     (cptr),y
        iny
        cpy     #3
        bne     @cell
        inc     row
        lda     row
        cmp     #3
        bne     @row
        inc     icons
@done:
        rts

; ------------------------------------------------------------------------
; One unit done (table): the bar grows by BAR_PIXELS / total pixels.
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
        bcc     draw_bar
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
        ; fall through

; ------------------------------------------------------------------------
; Draws the bar's filled cells up to pixels.
; ------------------------------------------------------------------------
draw_bar:
        lda     #BAR_ROW
        ldx     #BAR_COL
        jsr     locate
        lda     pixels
        lsr
        lsr
        lsr
        sta     code                    ; the full cells
        ldy     #0
@full:
        cpy     code
        beq     @part
        lda     #BAR_EMPTY + 8
        sta     (ptr),y
        iny
        bne     @full
@part:
        lda     pixels
        and     #%00000111
        clc
        adc     #BAR_EMPTY
        sta     (ptr),y
        rts

; ------------------------------------------------------------------------
; Fills the bar (table).
; ------------------------------------------------------------------------
finish:
        lda     #BAR_ROW
        ldx     #BAR_COL
        jsr     locate
        ldy     #BAR_CELLS - 1
        lda     #BAR_EMPTY + 8
@cell:
        sta     (ptr),y
        dey
        bpl     @cell
        rts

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
; or an extension the list names.
; ------------------------------------------------------------------------
note_file:
        jsr     is_system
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
; Tells whether the name read is SYSTEM or SHELL, which the system reads
; at start with the extensions (src/kernel/system.s).
;
; @return C  set when it is
; ------------------------------------------------------------------------
is_system:
        ldx     #0
@char:
        lda     name,x
        cmp     system_name,x
        bne     @shell
        inx
        cmp     #0
        bne     @char
        sec
        rts
@shell:
        ldx     #0
@shell_char:
        lda     name,x
        cmp     shell_name,x
        bne     @no
        inx
        cmp     #0
        bne     @shell_char
        sec
        rts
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
; block. It must end below the loader.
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
        cmp     #>BOOT_TABLE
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

        ; On past it, below the loader.
        tya
        clc
        adc     dest
        sta     dest
        bcc     @below
        inc     dest + 1
@below:
        lda     dest + 1
        cmp     #>BOOT_TABLE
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

; The start of each row of the screen.
row_low:
        .repeat 25, n
        .byte   <(n * 40)
        .endrepeat
row_high:
        .repeat 25, n
        .byte   >(n * 40)
        .endrepeat

; The bar's characters: a line at the top and the bottom, 0 to 8 pixels
; filled between; then its two ends.
bar_chars:
        .repeat 9, n
        .byte   $FF, 0, <($FF00 >> n), <($FF00 >> n), <($FF00 >> n)
        .byte   <($FF00 >> n), 0, $FF
        .endrepeat
        .byte   $01, $01, $01, $01, $01, $01, $01, $01
        .byte   $80, $80, $80, $80, $80, $80, $80, $80
BAR_CHARS_SIZE = * - bar_chars

; The logo (made by build.ps1 from boot/logo.txt): its characters, 32
; of them, and its screen, LOGO_ROWS rows of LOGO_COLS codes; and each
; row's colour.
logo_chars:     .incbin "logo_chars.bin"
logo_screen:    .incbin "logo_screen.bin"
logo_colours:   .byte   COLOR_WHITE, COLOR_WHITE, COLOR_CYAN
                .byte   COLOR_CYAN, COLOR_LIGHTBLUE, COLOR_LIGHTBLUE

; The icons (made by build.ps1 from boot/*.icn).
system_icon:    .incbin "system.icon"
default_icon:   .incbin "default.icon"

system_name:    .byte   "SYSTEM", 0
SYSTEM_LENGTH = * - system_name - 1
shell_name:     .byte   "SHELL", 0
cannot:         .byte   "?CANNOT LOAD SYSTEM", 0
dollar:         .byte   "$", 0
list_name:      .byte   "EXTENSIONS", 0
list_open:      .byte   "EXTENSIONS,S"
LIST_OPEN_LENGTH = * - list_open
