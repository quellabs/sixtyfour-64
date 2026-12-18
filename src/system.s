; The system's start and, for step 1, a test screen: the character set,
; a line to type on, and the last event (docs/plan.md, "Step 1").

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"

        .export system_start

        .import charset_build, keyboard_init, mouse_init, irq_init
        .import queue_init, queue_get
        .importzp r0, r1, event
        .import __BSS_RUN__, __BSS_SIZE__

TYPE_TOP    = 13                ; the rows to type on
TYPE_BOTTOM = 20
SHOW_ROW    = 23                ; where the last event is shown

        .segment "BSS"

cursor_column: .res 1
cursor_row:    .res 1
ink:           .res 1           ; the colour put_text and put_char write

        .segment "RODATA"

title:        .byte CH_SYSTEM, "  SIXTYFOUR/64 - step 1", 0
charset_text: .byte "character set, normal and reversed:", 0
type_text:    .byte "type here (RETURN, DEL):", 0
event_text:   .byte "last event:", 0

; The screen address of each row's first cell.
row_low:
        .repeat 25, r
        .byte   <(SCREEN + r * 40)
        .endrepeat
row_high:
        .repeat 25, r
        .byte   >(SCREEN + r * 40)
        .endrepeat

hex_digits:   .byte "0123456789ABCDEF"

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the system: called by the copier with BASIC and the KERNAL
; banked out and interrupts off. Never returns.
; ------------------------------------------------------------------------
system_start:
        ldx     #$FF
        txs
        cld
        jsr     clear_bss
        jsr     screen_init
        jsr     charset_build
        jsr     draw_test_screen

        jsr     queue_init
        jsr     keyboard_init
        jsr     mouse_init
        jsr     irq_init

; The main loop: wait for an event, show it, act on a key.
main_loop:
        jsr     queue_get
        bcs     main_loop
        jsr     show_event
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     main_loop
        jsr     type_key
        jmp     main_loop

; ------------------------------------------------------------------------
; Clears the system's variables.
; ------------------------------------------------------------------------
clear_bss:
        lda     #<__BSS_RUN__
        sta     r0
        lda     #>__BSS_RUN__
        sta     r0+1
        ldx     #>__BSS_SIZE__
        ldy     #0
        tya
@page:
        cpx     #0
        beq     @tail
@byte:
        sta     (r0),y
        iny
        bne     @byte
        inc     r0+1
        dex
        jmp     @page
@tail:
        cpy     #<__BSS_SIZE__
        beq     @done
        sta     (r0),y
        iny
        bne     @tail
@done:
        rts

; ------------------------------------------------------------------------
; Points the VIC-II at bank 3 (screen $C000, characters $C800) and sets
; the theme's colours: blue paper, light blue border and ink.
; ------------------------------------------------------------------------
screen_init:
        lda     CIA2_DDRA
        ora     #%00000011
        sta     CIA2_DDRA
        lda     CIA2_PRA
        and     #%11111100              ; bank 3 is %00
        sta     CIA2_PRA

        ; Screen at offset 0 of the bank, characters at offset $0800.
        lda     #%00000010
        sta     VIC_MEMPTR

        lda     #COLOR_LIGHTBLUE
        sta     VIC_BORDER
        sta     ink
        lda     #COLOR_BLUE
        sta     VIC_PAPER

        ; Spaces in light blue everywhere.
        ldx     #0
@cell:
        .repeat 4, page
        lda     #' '
        sta     SCREEN + page * 250,x
        lda     #COLOR_LIGHTBLUE
        sta     COLOR_RAM + page * 250,x
        .endrepeat
        inx
        cpx     #250
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Draws the test screen: a menu bar, the character set, the typing rows
; and the event line.
; ------------------------------------------------------------------------
draw_test_screen:
        jsr     draw_menu_bar

        ldx     #2
        ldy     #0
        lda     #<charset_text
        sta     r0
        lda     #>charset_text
        jsr     put_text_at
        jsr     draw_charset

        ldx     #TYPE_TOP - 1
        ldy     #0
        lda     #<type_text
        sta     r0
        lda     #>type_text
        jsr     put_text_at

        ldx     #SHOW_ROW
        ldy     #0
        lda     #<event_text
        sta     r0
        lda     #>event_text
        jsr     put_text_at

        lda     #0
        sta     cursor_column
        lda     #TYPE_TOP
        sta     cursor_row
        jmp     show_cursor

; ------------------------------------------------------------------------
; Draws row 0 as a menu bar: reversed cells, blue on light blue.
; ------------------------------------------------------------------------
draw_menu_bar:
        ldx     #39
@blank:
        lda     #' ' | REVERSED
        sta     SCREEN,x
        lda     #COLOR_LIGHTBLUE
        sta     COLOR_RAM,x
        dex
        bpl     @blank

        ldx     #0
@char:
        lda     title,x
        beq     @done
        ora     #REVERSED
        sta     SCREEN + 1,x
        inx
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Shows all 256 codes, 32 to a row: rows 3-6 normal, rows 7-10 reversed.
; ------------------------------------------------------------------------
draw_charset:
        ldx     #0
@code:
        ; Column X of each row: each row 32 codes on from the one above.
        .repeat 8, r
        txa
        clc
        adc     #r * 32
        sta     SCREEN + (3 + r) * 40 + 4,x
        .endrepeat
        inx
        cpx     #32
        bne     @code
        rts

; ------------------------------------------------------------------------
; Writes a text, ended by 0, in ink.
;
; @param X     the row
; @param Y     the column
; @param r0  the text's low byte (set by the caller)
; @param A     the text's high byte
; ------------------------------------------------------------------------
put_text_at:
        sta     r0+1
        jsr     cell_address
        ldy     #0
@char:
        lda     (r0),y
        beq     @done
        jsr     put_char
        iny
        bne     @char
@done:
        rts

; ------------------------------------------------------------------------
; Sets r1 to a cell's screen address.
;
; @param X  the row
; @param Y  the column
; ------------------------------------------------------------------------
cell_address:
        tya
        clc
        adc     row_low,x
        sta     r1
        lda     row_high,x
        adc     #0
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Writes a screen code at r1 + Y, and ink at the same place in colour
; RAM ($D800 lies $1800 above the screen at $C000).
;
; @param A  the screen code
; @param Y  the offset from r1
; ------------------------------------------------------------------------
put_char:
        sta     (r1),y
        lda     r1+1
        pha
        clc
        adc     #>(COLOR_RAM - SCREEN)
        sta     r1+1
        lda     ink
        sta     (r1),y
        pla
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Shows the event: its four bytes in hex on the event row.
; ------------------------------------------------------------------------
show_event:
        ldx     #SHOW_ROW
        ldy     #12
        jsr     cell_address
        lda     #COLOR_WHITE
        sta     ink

        ldx     #0
        ldy     #0
@byte:
        lda     event,x
        jsr     put_hex
        lda     #' '
        jsr     put_char
        iny
        inx
        cpx     #EVENT_SIZE
        bne     @byte

        lda     #COLOR_LIGHTBLUE
        sta     ink
        rts

; ------------------------------------------------------------------------
; Writes a byte as two hex digits at r1 + Y, and moves Y past them.
;
; @param A  the byte
; @param Y  the offset from r1
; ------------------------------------------------------------------------
put_hex:
        pha
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        jsr     put_digit
        pla
        and     #$0F
put_digit:
        stx     @x + 1
        tax
        lda     hex_digits,x
        jsr     put_char
        iny
@x:
        ldx     #0                      ; X as it was, written above
        rts

; ------------------------------------------------------------------------
; Acts on a key: writes a character, starts a new row on RETURN, takes
; one back on DEL.
; ------------------------------------------------------------------------
type_key:
        jsr     hide_cursor
        lda     event + EVENT_CODE
        cmp     #KEY_RETURN
        beq     @return
        cmp     #KEY_DELETE
        beq     @delete
        cmp     #' '
        bcc     @done
        cmp     #$7F
        bcs     @done

        ; A character: write it in white and move on.
        pha
        jsr     cursor_address
        lda     #COLOR_WHITE
        sta     ink
        pla
        jsr     put_char
        lda     #COLOR_LIGHTBLUE
        sta     ink
        inc     cursor_column
        lda     cursor_column
        cmp     #40
        bne     @done
@return:
        jsr     new_row
        jmp     @done

@delete:
        lda     cursor_column
        beq     @done
        dec     cursor_column
        jsr     cursor_address
        lda     #' '
        jsr     put_char
@done:
        jmp     show_cursor

; ------------------------------------------------------------------------
; Moves the cursor to the start of the next typing row; past the last, it
; clears the rows and starts at the top again.
; ------------------------------------------------------------------------
new_row:
        lda     #0
        sta     cursor_column
        inc     cursor_row
        lda     cursor_row
        cmp     #TYPE_BOTTOM + 1
        bne     @done

        lda     #TYPE_TOP
        sta     cursor_row
@clear_row:
        ldx     cursor_row
        ldy     #0
        jsr     cell_address
        ldy     #39
        lda     #' '
@clear:
        sta     (r1),y
        dey
        bpl     @clear
        inc     cursor_row
        lda     cursor_row
        cmp     #TYPE_BOTTOM + 1
        bne     @clear_row
        lda     #TYPE_TOP
        sta     cursor_row
@done:
        rts

; ------------------------------------------------------------------------
; Sets r1 to the cursor's cell, and Y to 0.
; ------------------------------------------------------------------------
cursor_address:
        ldx     cursor_row
        ldy     cursor_column
        jsr     cell_address
        ldy     #0
        rts

; ------------------------------------------------------------------------
; Shows the cursor: its cell reversed.
; ------------------------------------------------------------------------
show_cursor:
        jsr     cursor_address
        lda     (r1),y
        ora     #REVERSED
        sta     (r1),y
        rts

; ------------------------------------------------------------------------
; Hides the cursor: its cell back to normal.
; ------------------------------------------------------------------------
hide_cursor:
        jsr     cursor_address
        lda     (r1),y
        and     #<~REVERSED
        sta     (r1),y
        rts
