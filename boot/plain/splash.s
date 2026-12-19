; The plain splash (docs/plan.md, "The kernel on its own", step 10e): the
; boot loader's look for a main program without one of its own. Right
; after RUN, in the first stage, the main program's name on a black
; screen and a dot for each step; then its splash screen: the name in
; large letters (the ROM's, four times their size; a name of more than
; BIG_MAX letters at their own size) and a wait icon that turns. Not what
; is loading, no bar and no icons; only the loader's failure is written.
;
; The wait icon is a ring of eight dots, one bright with a fading trail
; behind it, turned a dot each SPIN_FRAMES frames by splash_frame, which
; the raster interrupt calls the whole boot long (BOOT_FRAME): it only
; changes the dots' colours, and uses no zero page.
;
; The screen is bank 3's, as the kernel's: the screen at $C000, the
; characters at $C800: the ROM's first 64 (screen codes: letters,
; digits, signs), then the 16 quarter blocks the large letters are made
; of, then the dot. It uses no memory below the loader (SPLASH_LOW is the
; table).

        .include "boot.inc"
        .include "main.inc"             ; MAIN_NAME (build.ps1)

        .export splash_early, splash_step
        .export splash_screen, splash_name, splash_progress, splash_icon
        .export splash_system, splash_finish, splash_icon_data, splash_frame
        .export splash_error
        .export SPLASH_LOW = BOOT_TABLE
        .importzp ptr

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
COLOR_BLACK     = 0
COLOR_WHITE     = 1
COLOR_DARKGREY  = 11
COLOR_GREY      = 12
COLOR_LIGHTGREY = 15

; CHROUT and its control codes.
CHROUT          = $FFD2
CLEAR_SCREEN    = 147
RETURN          = 13
WHITE           = 5
GREY            = 152

; The characters after the ROM's.
QUARTER         = 64            ; 16: bit 0 top left, 1 top right,
                                ; 2 bottom left, 3 bottom right
DOT             = QUARTER + 16

; The screen.
TITLE_LENGTH    = .strlen(MAIN_NAME)
BIG_MAX         = 9             ; letters that fit four cells wide
BIG_ROW         = 6             ; the large name: 4 rows
BIG_COL         = (40 - TITLE_LENGTH * 4) / 2
SMALL_ROW       = 8             ; or the name at its own size
SMALL_COL       = (40 - TITLE_LENGTH) / 2
SPIN_ROW        = 13            ; the wait icon: 3 by 3 cells
SPIN_COL        = 18
SPIN_FRAMES     = 4             ; frames a dot stays
TEXT_ROW        = 19            ; the loader's failure, in the middle
TEXT_MAX        = 36

        .segment "SPLASH1"

; ------------------------------------------------------------------------
; Shows right after RUN that the start is under way: black, the screen
; cleared, the main program's name in the middle of row 9, and the dots
; to come below it. The KERNAL's screen stays, for its messages.
; ------------------------------------------------------------------------
splash_early:
        lda     #COLOR_BLACK
        sta     VIC_BORDER
        sta     VIC_PAPER
        ldx     #0
@char:
        lda     early,x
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

early:
        .byte   CLEAR_SCREEN, WHITE
        .repeat 9
        .byte   RETURN
        .endrepeat
        .repeat SMALL_COL
        .byte   ' '
        .endrepeat
        .byte   MAIN_NAME, RETURN, RETURN, GREY
        .repeat SMALL_COL
        .byte   ' '
        .endrepeat
        .byte   0

        .segment "BSS"

splash_icon_data: .res ICON_SIZE ; the table's icon, not drawn
spin_wait:  .res 1              ; frames until the next dot
spin_head:  .res 1              ; the bright dot, 0 to 7
spin_cell:  .res 1              ; splash_frame's
stopped:    .res 1              ; 1 after the loader's failure: the icon stands
letter:     .res 1              ; draw_big's: the letter, its column,
column:     .res 1              ; the glyph's rows, the cells' row
upper:      .res 1
lower:      .res 1
row_at:     .res 1
cells:      .res 1
quarter:    .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Shows the splash screen (the loader's first call): bank 3 and the
; splash's characters, black, the name and the wait icon; the picture is
; off meanwhile.
; ------------------------------------------------------------------------
splash_screen:
        lda     VIC_CTRL1
        and     #%01101111              ; the picture off, raster bit 8 clear
        sta     VIC_CTRL1
        lda     CIA2_DDRA
        ora     #%00000011
        sta     CIA2_DDRA
        lda     CIA2_PRA
        and     #%11111100              ; bank 3 is %00
        sta     CIA2_PRA
        lda     #%00000010              ; screen at $0000, characters at $0800
        sta     VIC_MEMPTR
        lda     #COLOR_BLACK
        sta     VIC_BORDER
        sta     VIC_PAPER

        jsr     build_charset
        jsr     clear_screen
        jsr     draw_title
        jsr     draw_spinner
        lda     VIC_CTRL1
        and     #%01111111
        ora     #%00010000
        sta     VIC_CTRL1
        rts

; ------------------------------------------------------------------------
; Builds the character set: the ROM's first 64 characters (the I/O is out
; while the ROM is read), the quarter blocks and the dot.
; ------------------------------------------------------------------------
build_charset:
        sei
        lda     #BANK_CHARS
        sta     CPU_PORT
        ldx     #0
@rom:
        lda     CHARROM,x
        sta     CHARSET,x
        lda     CHARROM + $100,x
        sta     CHARSET + $100,x
        inx
        bne     @rom
        lda     #BANK_LOADER
        sta     CPU_PORT
        cli

        ; The quarter blocks: each 4 rows of its top half, 4 of its bottom.
        ldx     #0                      ; the byte in the set
        ldy     #0                      ; the block
@block:
        tya
        and     #%00000011
        jsr     half_row
        jsr     four_rows
        tya
        lsr
        lsr
        jsr     half_row
        jsr     four_rows
        iny
        cpy     #16
        bne     @block

        ldx     #7
@dot:
        lda     dot,x
        sta     CHARSET + DOT * 8,x
        dex
        bpl     @dot
        rts

; ------------------------------------------------------------------------
; Turns two bits (a half of a quarter block) into a row of pixels.
;
; @param A  bit 0 the left half filled, bit 1 the right half
; @return A  the row
; ------------------------------------------------------------------------
half_row:
        stx     quarter
        tax
        lda     halves,x
        ldx     quarter
        rts

; ------------------------------------------------------------------------
; Writes a row of pixels four times into the quarter blocks.
;
; @param A  the row
; @param X  where in the quarter blocks: moved on past the four
; ------------------------------------------------------------------------
four_rows:
        sta     CHARSET + QUARTER * 8,x
        sta     CHARSET + QUARTER * 8 + 1,x
        sta     CHARSET + QUARTER * 8 + 2,x
        sta     CHARSET + QUARTER * 8 + 3,x
        inx
        inx
        inx
        inx
        rts

; ------------------------------------------------------------------------
; Clears the screen: spaces, in grey.
; ------------------------------------------------------------------------
clear_screen:
        ldx     #0
@cell:
        lda     #' '
        sta     SCREEN,x
        sta     SCREEN + $100,x
        sta     SCREEN + $200,x
        sta     SCREEN + $2E8,x
        lda     #COLOR_GREY
        sta     COLOR_RAM,x
        sta     COLOR_RAM + $100,x
        sta     COLOR_RAM + $200,x
        sta     COLOR_RAM + $2E8,x
        inx
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Writes the main program's name in white: large when it fits, else at
; its own size, in the middle.
; ------------------------------------------------------------------------
draw_title:
.if TITLE_LENGTH <= BIG_MAX
        jmp     draw_big
.else
        ldx     #0
@char:
        lda     title,x
        beq     @done
        jsr     screen_code
        sta     SCREEN + SMALL_ROW * 40 + SMALL_COL,x
        lda     #COLOR_WHITE
        sta     COLOR_RAM + SMALL_ROW * 40 + SMALL_COL,x
        inx
        bne     @char
@done:
        rts
.endif

; ------------------------------------------------------------------------
; Writes the name four times the ROM's size: each letter 4 by 4 cells,
; each cell a quarter block for 2 by 2 of the letter's pixels.
; ------------------------------------------------------------------------
draw_big:
        lda     #0
        sta     letter
        lda     #BIG_COL
        sta     column
@letter:
        ldx     letter
        lda     title,x
        beq     @done
        jsr     screen_code
        jsr     point_glyph
        jsr     big_letter
        inc     letter
        lda     column
        clc
        adc     #4
        sta     column
        bne     @letter
@done:
        rts

; ------------------------------------------------------------------------
; Points big_letter's reads at a character's 8 rows in the set.
;
; @param A  its screen code, 0 to 63
; ------------------------------------------------------------------------
point_glyph:
        pha
        asl
        asl
        asl
        sta     glyph_upper + 1
        sta     glyph_lower + 1
        pla
        lsr
        lsr
        lsr
        lsr
        lsr
        clc
        adc     #>CHARSET
        sta     glyph_upper + 2
        sta     glyph_lower + 2
        rts

; ------------------------------------------------------------------------
; Draws the letter point_glyph points at, at column: two of its rows of
; pixels make a row of 4 cells.
; ------------------------------------------------------------------------
big_letter:
        lda     #0
        sta     row_at
        ldy     #0
big_row:
glyph_upper:
        lda     $FFFF,y
        sta     upper
        iny
glyph_lower:
        lda     $FFFF,y
        sta     lower
        iny

        ; Four cells, two pixels of each row in each.
        lda     row_at
        clc
        adc     column
        tax
        lda     #4
        sta     cells
big_cell:
        jsr     next_quarter
        sta     SCREEN + BIG_ROW * 40,x
        lda     #COLOR_WHITE
        sta     COLOR_RAM + BIG_ROW * 40,x
        inx
        dec     cells
        bne     big_cell

        lda     row_at
        clc
        adc     #40
        sta     row_at
        cpy     #8
        bne     big_row
        rts

; ------------------------------------------------------------------------
; Takes the next two pixels off upper and lower, left first: the quarter
; block they make.
;
; @return A  its character
; ------------------------------------------------------------------------
next_quarter:
        lda     #0
        asl     upper
        bcc     @top_right
        ora     #%0001
@top_right:
        asl     upper
        bcc     @bottom_left
        ora     #%0010
@bottom_left:
        asl     lower
        bcc     @bottom_right
        ora     #%0100
@bottom_right:
        asl     lower
        bcc     @done
        ora     #%1000
@done:
        clc
        adc     #QUARTER
        rts

; ------------------------------------------------------------------------
; Draws the wait icon's ring of dots, all dim, and starts it turning.
; ------------------------------------------------------------------------
draw_spinner:
        ldx     #7
@dot:
        ldy     ring,x
        lda     #DOT
        sta     SCREEN + SPIN_ROW * 40 + SPIN_COL,y
        lda     #COLOR_DARKGREY
        sta     COLOR_RAM + SPIN_ROW * 40 + SPIN_COL,y
        dex
        bpl     @dot
        lda     #1
        sta     spin_wait
        lda     #0
        sta     spin_head
        sta     stopped
        rts

; ------------------------------------------------------------------------
; Once a frame, in the interrupt (the table: BOOT_FRAME): every
; SPIN_FRAMES frames the bright dot moves on, its trail fading behind it.
; ------------------------------------------------------------------------
splash_frame:
        lda     stopped
        bne     @done
        dec     spin_wait
        bne     @done
        lda     #SPIN_FRAMES
        sta     spin_wait
        lda     spin_head
        clc
        adc     #1
        and     #7
        sta     spin_head

        ; Each dot's colour: the trail's, by how far behind the head it is.
        ldx     #7
@dot:
        stx     spin_cell
        lda     spin_head
        sec
        sbc     spin_cell
        and     #7
        tay
        lda     trail,y
        ldy     ring,x
        sta     COLOR_RAM + SPIN_ROW * 40 + SPIN_COL,y
        dex
        bpl     @dot
@done:
        rts

; ------------------------------------------------------------------------
; Stops the wait icon, every dot dim: nothing goes on any more.
; ------------------------------------------------------------------------
stop_spinner:
        lda     #1
        sta     stopped
        ldx     #7
        lda     #COLOR_DARKGREY
@dot:
        ldy     ring,x
        sta     COLOR_RAM + SPIN_ROW * 40 + SPIN_COL,y
        dex
        bpl     @dot
        rts

; ------------------------------------------------------------------------
; Turns an ASCII character into the ROM's screen code: letters from 1,
; space, digits and signs as they are, anything else a question mark.
;
; @param A  the character
; @return A  its screen code
; ------------------------------------------------------------------------
screen_code:
        cmp     #' '
        bcc     @odd
        cmp     #$40
        bcc     @done
        cmp     #$60
        bcs     @odd
        sbc     #$40 - 1                ; C clear: one less
@done:
        rts
@odd:
        lda     #'?'
        rts

; ------------------------------------------------------------------------
; Shows why the loader stops (SYSTEM could not be loaded) in the middle of
; its row, under the wait icon.
;
; @param A  the text, ending in 0, low byte (X high byte)
; ------------------------------------------------------------------------
splash_error:
        sta     ptr
        stx     ptr + 1
        jsr     stop_spinner
        ldx     #39
        lda     #' '
@clear:
        sta     SCREEN + TEXT_ROW * 40,x
        dex
        bpl     @clear

        ; Its length, at most TEXT_MAX, then from (40 - length) / 2 on.
        ldy     #0
@length:
        lda     (ptr),y
        beq     @start
        iny
        cpy     #TEXT_MAX
        bne     @length
@start:
        tya
        eor     #$FF
        sec
        adc     #40                     ; 40 - length
        lsr
        tax
        ldy     #0
@char:
        lda     (ptr),y
        beq     @done
        jsr     screen_code
        sta     SCREEN + TEXT_ROW * 40,x
        inx
        iny
        cpy     #TEXT_MAX
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; No names, no bar and no icons: what is loading (the loader, and the
; table's BOOT_NAME), the progress (the loader's tick), the table's
; BOOT_ICON and BOOT_FINISH, and the system loaded show nothing; the wait
; icon turns on its own.
; ------------------------------------------------------------------------
splash_name:
splash_progress:
splash_icon:
splash_finish:
splash_system:
        rts

        .segment "RODATA"

title:  .byte   MAIN_NAME, 0

; A row of a quarter block for its two bits: none, left, right, both.
halves: .byte   $00, $F0, $0F, $FF

; The dot: round, 6 pixels across.
dot:    .byte   %00000000, %00111100, %01111110, %01111110
        .byte   %01111110, %01111110, %00111100, %00000000

; The ring's cells, clockwise from the top left, from the icon's corner.
ring:   .byte   0, 1, 2, 42, 82, 81, 80, 40

; The dots' colours by how far behind the bright one they are.
trail:  .byte   COLOR_WHITE, COLOR_LIGHTGREY, COLOR_GREY, COLOR_DARKGREY
        .byte   COLOR_DARKGREY, COLOR_DARKGREY, COLOR_DARKGREY, COLOR_DARKGREY
