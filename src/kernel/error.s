; The error page: for an error the system cannot go on from as it was,
; in the manner of a blue screen. The border turns red, the screen is
; cleared to the system's blue, the system's name stands reversed at the
; top, the caller's text below it, and a C64 BASIC cursor blinks after
; "Press any key to continue" until a key or a mouse button is pressed.
; The border then gets its colour back; the caller draws its screen
; again. The interrupt must be running (the keys come through it).
;
; A failure of the system itself gets error_halt: the same page without
; the key, and the machine stopped (it cannot be gone on from); a crash
; of it (a BRK in no program's memory) gets system_crash, which says
; where.
;
; Things that are not errors (an extension the start leaves out) do not
; come here.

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
BLINK           = 17            ; PAL frames between the cursor's changes:
                                ; a third of a second, as the KERNAL's 20
                                ; of its 60 Hz interrupts

        .segment "BSS"

line:       .res 1              ; the row and column being written
column:     .res 1
reverse:    .res 1              ; REVERSED, or 0
border:     .res 1              ; the border's colour before the page
times_8:    .res 1              ; cell_at's
cursor:     .res 2              ; wait_key's: the cursor's cell
let_go:     .res 1              ; 1 once nothing was held
blink_at:   .res 1              ; ticks when last looked
blink_left: .res 1              ; and frames before the cursor changes

        .segment "DATA"

crash_text: .byte "The system has stopped at $"
crash_digits: .byte "0000.", RETURN
            .byte "Switch the C64 off and on again.", 0

        .segment "RODATA"

hex_digits: .byte "0123456789ABCDEF"

        .segment "HICODE"

; ------------------------------------------------------------------------
; Stops the machine with the error page saying where the system crashed
; (jump table; and irq.s's for a BRK until a main program is there).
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
        jmp     error_halt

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
        tax
        lda     hex_digits,x
        sta     crash_digits,y
        iny
        pla
        and     #$0F
        tax
        lda     hex_digits,x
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

        ; The key to go on, under the text.
        inc     line
        lda     #PAGE_MARGIN
        sta     column
        lda     #<press
        ldx     #>press
        jsr     print
        jsr     wait_key

        jsr     clear_page
        lda     border
        sta     VIC_BORDER
        jmp     video_restore

; ------------------------------------------------------------------------
; Shows the error page for a failure of the system itself, which cannot
; be gone on from: no key to press, the pointer gone, the interrupt off,
; and the CPU stopped here until the C64 is switched off or reset.
;
; @param A  the text, as error_page takes it
; ------------------------------------------------------------------------
error_halt:
        sei
        jsr     show_page
@stop:
        jmp     @stop

; ------------------------------------------------------------------------
; Shows the kernel's text screen (the program's kept, and put back by
; error_page), clears it with a red border and writes the title and the
; text.
;
; @param A  the text, as error_page takes it
; @return line  the row after the text
; ------------------------------------------------------------------------
show_page:
        sta     r1
        stx     r1 + 1
        jsr     video_save              ; the program's screen, no sprites
        jsr     video_kernel
        lda     VIC_BORDER
        sta     border
        lda     #COLOR_RED
        sta     VIC_BORDER
        jsr     clear_page

        ; The title, reversed and in the middle.
        lda     #PAGE_TOP
        sta     line
        lda     #(PAGE_WIDTH - TITLE_LENGTH) / 2
        sta     column
        lda     #REVERSED
        sta     reverse
        lda     #<title
        ldx     #>title
        jsr     print
        lda     #0
        sta     reverse

        ; The caller's text.
        lda     #PAGE_TOP + 3
        sta     line
        jmp     print_lines

; ------------------------------------------------------------------------
; Writes the caller's text at PAGE_MARGIN, from row line on, a row for
; each line, and leaves line after the last.
;
; @param r1  the text, as error_page takes it
; ------------------------------------------------------------------------
print_lines:
        lda     #PAGE_MARGIN
        sta     column
        jsr     cell_at
        ldy     #0
@char:
        lda     (r1),y
        beq     @done
        iny
        cmp     #RETURN
        beq     @line
        sty     times_8                 ; scratch: where in the text
        ldy     #0
        sta     (r0),y
        inc     r0
        bne     @next
        inc     r0 + 1
@next:
        ldy     times_8
        bne     @char
@line:
        inc     line
        tya
        clc
        adc     r1
        sta     r1
        bcc     print_lines
        inc     r1 + 1
        bcs     print_lines
@done:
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
; Writes a text at row line, column column, each character with reverse
; added. The character set is indexed by ASCII.
;
; @param A  the text, ending in 0, low byte (X high byte)
; @return r0  the cell after it
; ------------------------------------------------------------------------
print:
        sta     @text + 1
        stx     @text + 2
        jsr     cell_at
        ldx     #0
@char:
@text:
        lda     $FFFF,x
        beq     @done
        ora     reverse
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
; Points r0 at the cell at row line, column column.
; ------------------------------------------------------------------------
cell_at:
        lda     #0
        sta     r0 + 1
        lda     line                    ; line * 40 = line * 32 + line * 8
        asl
        asl
        asl
        sta     times_8
        lda     line
        ldy     #5
@times_32:
        asl
        rol     r0 + 1
        dey
        bne     @times_32
        clc
        adc     times_8
        bcc     @column
        inc     r0 + 1
        clc
@column:
        adc     column
        sta     r0
        lda     r0 + 1
        adc     #>SCREEN
        sta     r0 + 1
        rts

; ------------------------------------------------------------------------
; Waits for a key or a mouse button, with a cursor at r0 blinking as
; C64 BASIC's does: the cell reversed and back every BLINK frames. It
; reads the keyboard's and the devices' state (no event queue): first
; until nothing is held (the key that led here may still be down), then
; until something is.
; ------------------------------------------------------------------------
wait_key:
        lda     #0
        sta     let_go
        lda     r0
        sta     cursor
        lda     r0 + 1
        sta     cursor + 1
        lda     ticks
        sta     blink_at
        lda     #BLINK - 1
        sta     blink_left
        lda     #' ' | REVERSED
        ldy     #0
        sta     (r0),y
@wait:
        lda     ticks
        cmp     blink_at
        beq     @key
        sta     blink_at
        dec     blink_left
        bpl     @key
        lda     #BLINK - 1
        sta     blink_left
        lda     cursor
        sta     r0
        lda     cursor + 1
        sta     r0 + 1
        ldy     #0
        lda     (r0),y
        eor     #REVERSED
        sta     (r0),y
@key:
        jsr     anything_held
        bne     @held
        lda     #1
        sta     let_go
        bne     @wait
@held:
        lda     let_go
        beq     @wait
        rts

; ------------------------------------------------------------------------
; Tells whether a key or a pointing device's button is held.
;
; @return Z  clear when one is
; ------------------------------------------------------------------------
anything_held:
        jsr     key_any
        bne     @done
        jsr     input_read
        txa
@done:
        rts

        .segment "RODATA"

title:  .byte   " SIXTYFOUR/64 ", 0
TITLE_LENGTH = * - title - 1
press:  .byte   "Press any key to continue ", 0
