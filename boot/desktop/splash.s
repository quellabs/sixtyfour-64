; The desktop's splash (docs/plan.md, "The kernel on its own", step 10e):
; what the boot loader shows while SIXTYFOUR/64 starts. Right after RUN,
; in the first stage, the splash's colours, the name and a dot for each
; step; then the splash screen: the logo, a row of icons for what is
; loaded, the name of what is loading and a progress bar.
;
; The screen is the system's: VIC bank 3, the screen at $C000, the
; characters at $C800, here a set of the splash's own: text from the
; ROM, the logo's pairs of half-width characters, the bar's and the
; icons'. It uses no memory below the loader (SPLASH_LOW is the table).

        .include "boot.inc"

        .export splash_early, splash_step
        .export splash_screen, splash_name, splash_progress, splash_icon
        .export splash_system, splash_finish, splash_icon_data, splash_frame
        .export splash_error = splash_name  ; the loader's failure: shown as a name
        .export SPLASH_LOW = BOOT_TABLE
        .importzp ptr, cptr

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

; CHROUT and its control codes.
CHROUT          = $FFD2
CLEAR_SCREEN    = 147
RETURN          = 13
WHITE           = 5
LIGHT_BLUE      = 154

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

; ------------------------------------------------------------------------
; The first stage's part: in the first file, which the KERNAL loads
; slowly, so small.
; ------------------------------------------------------------------------
        .segment "SPLASH1"

; ------------------------------------------------------------------------
; Shows right after RUN that the start is under way: the splash's
; colours, the screen cleared, the name in the middle of row 9, and the
; dots to come below it. The KERNAL's screen stays, for its messages.
; ------------------------------------------------------------------------
splash_early:
        lda     #COLOR_LIGHTBLUE
        sta     VIC_BORDER
        lda     #COLOR_BLUE
        sta     VIC_PAPER
        ldx     #0
@char:
        lda     title,x
        beq     @done
        jsr     CHROUT
        inx
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Shows a step of the start done: a dot after the others.
; ------------------------------------------------------------------------
splash_step:
        lda     #'.'
        jmp     CHROUT

TITLE_INDENT = 14
title:
        .byte   CLEAR_SCREEN, WHITE
        .repeat 9
        .byte   RETURN
        .endrepeat
        .repeat TITLE_INDENT
        .byte   ' '
        .endrepeat
        .byte   "SIXTYFOUR/64", RETURN, RETURN, LIGHT_BLUE
        .repeat TITLE_INDENT
        .byte   ' '
        .endrepeat
        .byte   0

        .segment "BSS"

splash_icon_data: .res ICON_SIZE ; the icon to draw next (the table's)
icons:      .res 1              ; icons drawn
pixels:     .res 1              ; the bar's filled pixels
row:        .res 1              ; for drawing
column:     .res 1
code:       .res 1
logo_at:    .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Shows the splash screen (the loader's first call): points the VIC-II
; at bank 3 and the splash's characters, sets the colours, and draws the
; logo and the empty bar; the picture is off meanwhile.
; ------------------------------------------------------------------------
splash_screen:
        lda     #0
        sta     icons
        sta     pixels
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
; Shows what is loading, and sets the icon back to the default (the
; loader, and the table: BOOT_NAME).
;
; @param A  the text, ending in 0, low byte (X high byte)
; ------------------------------------------------------------------------
splash_name:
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
        sta     splash_icon_data,x
        dex
        bpl     @icon
        rts

; ------------------------------------------------------------------------
; Draws the icon in splash_icon_data in the next place of the row (the
; table: BOOT_ICON): its characters into the set, then its cells.
; ------------------------------------------------------------------------
splash_icon:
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
        lda     splash_icon_data + 1,y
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
        lda     splash_icon_data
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
; Shows the progress (the loader's tick): the bar's filled cells up to it.
;
; @param A  the progress, 0 to 255: the bar's pixels
; ------------------------------------------------------------------------
splash_progress:
        sta     pixels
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
; Fills the bar (the table: BOOT_FINISH).
; ------------------------------------------------------------------------
splash_finish:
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
; Once a frame, in the interrupt (the table: BOOT_FRAME): nothing moves.
; ------------------------------------------------------------------------
splash_frame:
        rts

; ------------------------------------------------------------------------
; The system is loaded: its icon, the first in the row.
; ------------------------------------------------------------------------
splash_system:
        ldx     #ICON_SIZE - 1
@icon:
        lda     system_icon,x
        sta     splash_icon_data,x
        dex
        bpl     @icon
        jmp     splash_icon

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

; The logo (made by build.ps1 from boot/desktop/logo.txt): its characters, 32
; of them, and its screen, LOGO_ROWS rows of LOGO_COLS codes; and each
; row's colour.
logo_chars:     .incbin "logo_chars.bin"
logo_screen:    .incbin "logo_screen.bin"
logo_colours:   .byte   COLOR_WHITE, COLOR_WHITE, COLOR_CYAN
                .byte   COLOR_CYAN, COLOR_LIGHTBLUE, COLOR_LIGHTBLUE

; The icons (made by build.ps1 from boot/desktop/*.icn).
system_icon:    .incbin "system.icon"
default_icon:   .incbin "default.icon"
