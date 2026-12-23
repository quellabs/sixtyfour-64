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
        .import screen_clear

COLOR_RED       = 2

PAGE_WIDTH      = 40
TITLE_CELL      = SCREEN + 5 * PAGE_WIDTH + (PAGE_WIDTH - TITLE_LENGTH) / 2
TEXT_CELL       = SCREEN + 8 * PAGE_WIDTH + 2
RETURN          = 13
BLINK           = 16            ; frames per cursor change, a bit of ticks:
                                ; about a third of a second, as the KERNAL's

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
        jsr     show_page               ; Z set (print's end)
@stop:
        beq     @stop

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
        cmp     #10                     ; C set: a letter
        sed                             ; $0A + $30 + 1 is $41, 'A'
        adc     #'0'
        cld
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

        jsr     screen_clear
@border:
        lda     #0                      ; border, written elsewhere
        sta     VIC_BORDER
        jmp     video_restore

border = @border + 1                    ; the colour before the page

; ------------------------------------------------------------------------
; Shows the kernel's text screen (the program's kept), clears it with a
; red border and writes the title and the text.
;
; @param A  the text, as error_page takes it
; @return as print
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
        jsr     screen_clear

        ldx     #TITLE_LENGTH - 1
@title:
        lda     title,x
        sta     TITLE_CELL,x
        dex
        bpl     @title

        lda     #<TEXT_CELL
        sta     r0
        lda     #>TEXT_CELL
        sta     r0 + 1
        pla
        tax
        pla
                                        ; on into print

; ------------------------------------------------------------------------
; Writes a text from the cell r0 on; a RETURN goes on a row under that
; cell (the font is indexed by ASCII).
;
; @param A  the text, ending in 0, low byte (X high byte)
; @return r0  the last row's first cell, Y the column after the text; Z
;             set
; ------------------------------------------------------------------------
print:
        sta     r1
        stx     r1 + 1
@line:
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
        tya                             ; the text goes on after it
        sec
        adc     r1
        sta     r1
        bcc     @row
        inc     r1 + 1
        clc
@row:
        lda     r0
        adc     #PAGE_WIDTH
        sta     r0
        bcc     @line
        inc     r0 + 1
        bcs     @line                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Waits for a key or mouse button, a cursor blinking at r0 + Y (a space).
; Reads the state (no event queue): first until nothing is held (the key
; that led here may still be down), then until something is.
; ------------------------------------------------------------------------
wait_key:
        sty     cursor
@let_go:
        jsr     blink
        bne     @let_go
@press:
        jsr     blink
        beq     @press
        rts

; ------------------------------------------------------------------------
; Shows the cursor or not, by ticks, and tells whether a key or a
; device's button is held.
;
; @return Z  clear when one is
; ------------------------------------------------------------------------
blink:
        .assert BLINK * 8 = REVERSED, error, "the cursor's bit is BLINK's"
        lda     ticks
        asl
        asl
        asl
        and     #REVERSED
        ora     #' '
cursor      = * + 1                     ; its column from r0, written above
        ldy     #0
        sta     (r0),y
        jsr     key_any
        bne     @held
        jsr     input_read
        txa
@held:
        rts

        .segment "RODATA"

title:
        .repeat .strlen(" SIXTYFOUR/64 "), i
        .byte   .strat(" SIXTYFOUR/64 ", i) | REVERSED
        .endrep
TITLE_LENGTH = * - title
press:  .byte   RETURN, "Press any key to continue ", 0
