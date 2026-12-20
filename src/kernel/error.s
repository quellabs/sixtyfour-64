; The error page, in the manner of a blue screen: red border, the system's
; name reversed at the top, the caller's text below, and a C64 BASIC
; cursor blinking after "Press any key to continue" until a key or mouse
; button. Then the border gets its colour back and the caller redraws.
; The interrupt must be running (the keys come through it).
;
; A failure of the system itself gets error_halt: the same page, no key,
; the machine stopped. A crash (a BRK in no program's memory) gets
; system_crash, which says where.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"

        .export error_page, error_halt, system_crash

        .importzp r0, r1, ticks
        .import key_any, input_read, video_save, video_restore, video_kernel

COLOR_RED       = 2

PAGE_TOP        = 5             ; the title's row
PAGE_MARGIN     = 2             ; the text's column
PAGE_WIDTH      = 40
RETURN          = 13
BLINK           = 17            ; PAL frames per cursor change: a third of
                                ; a second, as the KERNAL's 20 at 60 Hz

        .segment "BSS"

line:       .res 1              ; the row and column being written
column:     .res 1
border:     .res 1              ; the border's colour before the page
let_go:     .res 1              ; bit 7 set once nothing was held
blink_at:   .res 1              ; ticks when last looked
blink_left: .res 1              ; frames before the cursor changes

        .segment "DATA"

crash_text: .byte "The system has stopped at $"
crash_digits: .byte "0000.", RETURN
            .byte "Switch the C64 off and on again.", 0

        .segment "HICODE"

; ------------------------------------------------------------------------
; Stops the machine with the error page saying where the system crashed
; (jump table; irq.s's BRK handler until a main program is there).
;
; @param A  the address, low byte (X high byte)
; ------------------------------------------------------------------------
system_crash:
        pha
        txa
        ldy     #0
        jsr     hex_at
        pla
        jsr     hex_at
        lda     #<crash_text
        ldx     #>crash_text
                                        ; on into error_halt

; ------------------------------------------------------------------------
; Shows the error page for a failure of the system itself: no key, the
; interrupt off, the CPU stopped here until the C64 is reset.
;
; @param A  the text, as error_page takes it
; ------------------------------------------------------------------------
error_halt:
        sei
        jsr     show_page
@stop:
        jmp     @stop

; ------------------------------------------------------------------------
; Writes a byte as two hexadecimal digits into crash_digits.
;
; @param A  the byte
; @param Y  where in crash_digits
; @return Y  where the next goes
; ------------------------------------------------------------------------
hex_at:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr     @digit
        pla
@digit:
        and     #$0F
        cmp     #10
        bcc     @number
        adc     #'A' - '0' - 10 - 1     ; C set
@number:
        adc     #'0'
        sta     crash_digits,y
        iny
        rts

; ------------------------------------------------------------------------
; Shows the error page and waits for a key or a mouse button.
;
; @param A  the text, low byte (X high byte): lines of at most 36
;           characters, each ended by RETURN (13), the whole by 0
; Changes r0 and r1.
; ------------------------------------------------------------------------
error_page:
        jsr     show_page
        lda     #<press                 ; a row under the text
        ldx     #>press
        jsr     print
        jsr     wait_key

        jsr     clear_page
        lda     border
        sta     VIC_BORDER
        jmp     video_restore

; ------------------------------------------------------------------------
; Shows the kernel's text screen (the program's kept), clears it with a
; red border and writes the title and the text.
;
; @param A  the text, as error_page takes it
; @return line  the row after the text
; ------------------------------------------------------------------------
show_page:
        pha
        txa
        pha
        jsr     video_save
        jsr     video_kernel
        lda     VIC_BORDER
        sta     border
        lda     #COLOR_RED
        sta     VIC_BORDER
        jsr     clear_page

        ; The title's RETURNs put the text 3 rows down, at PAGE_MARGIN.
        lda     #PAGE_TOP
        sta     line
        lda     #(PAGE_WIDTH - TITLE_LENGTH) / 2
        sta     column
        lda     #<title
        ldx     #>title
        jsr     print

        pla
        tax
        pla
                                        ; on into print

; ------------------------------------------------------------------------
; Writes a text from row line, column column on; a RETURN goes on at
; PAGE_MARGIN on the next row (the font is indexed by ASCII).
;
; @param A  the text, ending in 0, low byte (X high byte)
; @return r0  the last row's first cell, Y the column after the text
; ------------------------------------------------------------------------
print:
        sta     r1
        stx     r1 + 1
@line:
        jsr     cell_at
        ldy     #0
@char:
        lda     (r1),y
        beq     @done
        cmp     #RETURN
        beq     @return
        sta     (r0),y
        iny
        bne     @char                   ; always: lines are short
@return:
        iny                             ; the text goes on after it
        inc     line
        lda     #PAGE_MARGIN
        sta     column
        tya
        clc
        adc     r1
        sta     r1
        bcc     @line
        inc     r1 + 1
        bcs     @line
@done:
        rts

; ------------------------------------------------------------------------
; Points r0 at the cell at row line, column column. Changes X.
; ------------------------------------------------------------------------
        .assert <SCREEN = 0, error, "cell_at takes SCREEN on a page"
cell_at:
        lda     #>SCREEN
        sta     r0 + 1
        lda     column
        ldx     line
        beq     @done
        clc
@row:
        adc     #PAGE_WIDTH
        bcc     @next
        inc     r0 + 1
        clc
@next:
        dex
        bne     @row
@done:
        sta     r0
        rts

; ------------------------------------------------------------------------
; Clears the screen: spaces in white, on the paper's blue.
; ------------------------------------------------------------------------
clear_page:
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
; Waits for a key or mouse button, a cursor blinking at r0 + Y (a space)
; every BLINK frames. Reads the state (no event queue): first until
; nothing is held (the key that led here may still be down), then until
; something is.
; ------------------------------------------------------------------------
wait_key:
        tya
        clc
        adc     r0
        sta     @get + 1
        sta     @put + 1
        lda     r0 + 1
        adc     #0
        sta     @get + 2
        sta     @put + 2
        lsr     let_go                  ; bit 7 clear: not let go yet
        lda     ticks
        sta     blink_at
@blink:
        lda     #BLINK - 1
        sta     blink_left
@get:
        lda     $FFFF                   ; the cursor's cell
        eor     #REVERSED
@put:
        sta     $FFFF
@wait:
        lda     ticks
        cmp     blink_at
        beq     @key
        sta     blink_at
        dec     blink_left
        bmi     @blink
@key:
        jsr     key_any                 ; a key, or a device's button
        bne     @held
        jsr     input_read
        txa
        bne     @held
        sec
        ror     let_go
        bmi     @wait                   ; always
@held:
        bit     let_go
        bpl     @wait
        rts

        .segment "RODATA"

title:
        .repeat .strlen(" SIXTYFOUR/64 "), i
        .byte   .strat(" SIXTYFOUR/64 ", i) | REVERSED
        .endrep
TITLE_LENGTH = * - title
        .byte   RETURN, RETURN, RETURN, 0
press:  .byte   RETURN, "Press any key to continue ", 0
