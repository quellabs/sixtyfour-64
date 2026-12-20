; The calculator: whole numbers from -2147483648 to 2147483647, using the
; system's mul32 and div32. Keys: the digits, + - * /, = or RETURN, DEL
; takes the last digit back, C clears. Division cuts toward 0; overflow or
; division by 0 shows Error until C.
;
; The buttons cannot be selected, so every key comes to the window and
; RETURN is always =.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"

; Key numbers (command CM_KEY + number): the digits 0 to 9, then these.
CM_KEY          = CM_USER
PAD_ADD         = 10
PAD_SUBTRACT    = 11
PAD_MULTIPLY    = 12
PAD_DIVIDE      = 13
PAD_EQUALS      = 14
PAD_CLEAR       = 15
PAD_BACK        = 16
PAD_COUNT       = 17

OP_NONE         = 0             ; no operation waiting

DISPLAY_W       = 15            ; the display's cells
DIGITS_MAX      = 11            ; "-2147483648"

        .segment "TAG"

        APPLICATION 1, init, quit, "CALCULATOR"

; A key of the keypad: column and row in the grid, its number.
.macro PAD col, row, key
        BUTTON  2 + 4 * (col), 4 + 2 * (row), 3, texts + 2 * (key), CM_KEY + (key), 0
.endmacro

        .segment "DATA"

window:     WINDOW_OF calc_class, 9, 4, 20, 13, title, 0, WF_MOVE | WF_CLOSE, 0, 0
display:    STATIC_TEXT 2, 2, DISPLAY_W, 1, shown
pad:        PAD 0, 0, 7
            PAD 1, 0, 8
            PAD 2, 0, 9
            PAD 3, 0, PAD_DIVIDE
            PAD 0, 1, 4
            PAD 1, 1, 5
            PAD 2, 1, 6
            PAD 3, 1, PAD_MULTIPLY
            PAD 0, 2, 1
            PAD 1, 2, 2
            PAD 2, 2, 3
            PAD 3, 2, PAD_SUBTRACT
            PAD 0, 3, 0
            PAD 1, 3, PAD_CLEAR
            PAD 2, 3, PAD_EQUALS
            PAD 3, 3, PAD_ADD
PAD_BUTTONS = 16
PAD_SIZE    = (* - pad) / PAD_BUTTONS

        .segment "RODATA"

calc_class:
        .word   view_draw, calc_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown

title:      .byte " Calculator ", 0
error_text: .byte "Error"          ; 5 characters (show_error)

; The buttons' texts, in their keys' order: each the key's keyboard
; character and a 0. Then the other characters that are keys, each with
; its key in place of the 0.
texts:      .byte "0", 0, "1", 0, "2", 0, "3", 0, "4", 0
            .byte "5", 0, "6", 0, "7", 0, "8", 0, "9", 0
            .byte "+", 0, "-", 0, "*", 0, "/", 0, "=", 0, "C", 0
            .byte KEY_DELETE, PAD_BACK, KEY_RETURN, PAD_EQUALS, 'c', PAD_CLEAR
TEXTS       = (* - texts) / 2
        .assert PAD_CLEAR = PAD_BUTTONS - 1, error, "a text for each button"

        .segment "BSS"

owner:      .res 1
acc:        .res 4              ; the result so far
entry:      .res 4              ; the number being typed
op:         .res 1              ; the operation waiting: PAD_ADD ..., or OP_NONE
entering:   .res 1              ; 1 while a number is being typed
failed:     .res 1              ; 1 while Error shows
sign:       .res 1              ; bit 7: the result is negative
shown:      .res DISPLAY_W + 1  ; the display's text
at:         .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the calculator: cleared, its window put together and opened.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        jsr     put_together
        lda     #<window
        ldx     #>window
        ldy     owner
        jsr     open_window
        jmp     clear                   ; drawn once the window is up

; ------------------------------------------------------------------------
; Ends it: the system takes its window off and gives its memory back.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Puts the window together; the keypad's buttons are made unselectable.
; ------------------------------------------------------------------------
put_together:
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        lda     #<display
        sta     target
        lda     #>display
        sta     target + 1
        jsr     insert

        lda     #<pad
        sta     target
        lda     #>pad
        sta     target + 1
        lda     #PAD_BUTTONS
        sta     at
@key:
        ldy     #V_OPTIONS
        lda     (target),y
        and     #<~OF_SELECTABLE
        sta     (target),y
        jsr     insert
        lda     target
        clc
        adc     #PAD_SIZE
        sta     target
        bcc     @next
        inc     target + 1
@next:
        dec     at
        bne     @key
        rts

; ------------------------------------------------------------------------
; The window's events: a keypad command or a keyboard key.
; ------------------------------------------------------------------------
calc_handle_event:
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        beq     @keyboard
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        sec
        sbc     #CM_KEY
        cmp     #PAD_COUNT
        bcc     @press
@done:
        rts

@keyboard:                              ; the key its character stands for
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        lda     event + EVENT_CODE
        ldx     #2 * (TEXTS - 1)
@char:
        cmp     texts,x
        beq     @found
        dex
        dex
        bpl     @char
        rts
@found:
        txa
        lsr     a
        cmp     #PAD_BUTTONS
        bcc     @press
        lda     texts + 1,x             ; not a button's
@press:
        tax
        jsr     clear_event             ; keeps X
        txa
        ; fall through

; ------------------------------------------------------------------------
; A key pressed: a digit, an operation, =, C or DEL. While Error shows,
; only C does anything.
;
; @param A  the key's number
; ------------------------------------------------------------------------
press:
        cmp     #PAD_CLEAR
        beq     clear
        ldx     failed
        bne     @done
        cmp     #10
        bcc     digit
        cmp     #PAD_EQUALS
        bcc     operation
        beq     equals
        jmp     back                    ; PAD_BACK, the last
@done:
        rts
        .assert PAD_BACK = PAD_COUNT - 1 && PAD_EQUALS = PAD_DIVIDE + 1, error, "press's order"

; ------------------------------------------------------------------------
; A digit: added to the number being typed (a new one after an
; operation), if it still fits.
;
; @param A  the digit
; ------------------------------------------------------------------------
digit:
        pha
        jsr     entry_to_r0             ; entry * 10 + the digit, kept
        lda     #10                     ; below 2^31; a new number is
        ldx     entering                ; entry * 0 + the digit
        bne     @times
        inc     entering
        lda     #0
@times:
        jsr     a_to_r2
        jsr     mul32
        pla
        bcs     @show
        clc
        adc     r0
        sta     r0
        bcc     @fits
        inc     r0 + 1
        bne     @fits
        inc     r0 + 2
        bne     @fits
        inc     r0 + 3
@fits:
        lda     r0 + 3
        bmi     @show
        jsr     r0_to_entry
@show:
        jmp     show_entry

; ------------------------------------------------------------------------
; An operation: the one waiting worked out first, if a number was typed
; since; then this one waits for the next number.
;
; @param A  PAD_ADD, PAD_SUBTRACT, PAD_MULTIPLY or PAD_DIVIDE
; ------------------------------------------------------------------------
operation:
        pha
        lda     entering
        beq     @wait
        jsr     work_out
@wait:
        pla
        ; fall through

; ------------------------------------------------------------------------
; Makes A the operation waiting, the next digit a new number, and shows
; the result.
; ------------------------------------------------------------------------
set_op:
        sta     op
        lda     #0
        sta     entering
        jmp     show_acc

; ------------------------------------------------------------------------
; =: the operation waiting worked out, with the number typed (or the last
; one again).
; ------------------------------------------------------------------------
equals:
        jsr     work_out
        lda     #OP_NONE
        beq     set_op

; ------------------------------------------------------------------------
; C: everything cleared, 0 shown.
; ------------------------------------------------------------------------
clear:
        lda     #0
        ldx     #3
@zero:
        sta     acc,x
        sta     entry,x
        dex
        bpl     @zero
        sta     failed
        beq     set_op                  ; OP_NONE
        .assert OP_NONE = 0, error, "clear and equals set op 0"

; ------------------------------------------------------------------------
; DEL: the last digit typed taken back.
; ------------------------------------------------------------------------
back:
        lda     entering
        beq     @done
        jsr     entry_to_r0
        jsr     ten_to_r2
        jsr     div32
        jsr     r0_to_entry
        jmp     show_r0
@done:
        rts

; ------------------------------------------------------------------------
; Works out acc (op) entry into acc; with no operation waiting, acc is
; the entry. A result that does not fit sets failed.
; ------------------------------------------------------------------------
work_out:
        lda     op
        cmp     #OP_NONE
        bne     @op
        jsr     entry_to_r0
        jmp     r0_to_acc

@op:
        cmp     #PAD_ADD
        beq     add
        cmp     #PAD_SUBTRACT
        beq     subtract
        cmp     #PAD_MULTIPLY
        beq     multiply
        jmp     divide

; ------------------------------------------------------------------------
; acc + entry into acc; the overflow flag says it did not fit.
; ------------------------------------------------------------------------
add:
        clc
        ldx     #-4 & $FF               ; to 0: inx keeps the carry
@byte:
        lda     acc + 4 - $100,x
        adc     entry + 4 - $100,x
        sta     acc + 4 - $100,x
        inx
        bne     @byte
        beq     overflow

; ------------------------------------------------------------------------
; acc - entry into acc.
; ------------------------------------------------------------------------
subtract:
        sec
        ldx     #-4 & $FF
@byte:
        lda     acc + 4 - $100,x
        sbc     entry + 4 - $100,x
        sta     acc + 4 - $100,x
        inx
        bne     @byte
        ; fall through

; ------------------------------------------------------------------------
; After the last byte of an addition or subtraction: V set means the
; result does not fit.
; ------------------------------------------------------------------------
overflow:
        bvc     @done
        lda     #1
        sta     failed
@done:
        rts

; ------------------------------------------------------------------------
; acc * entry into acc: the sizes multiplied (mul32), then the sign.
; ------------------------------------------------------------------------
multiply:
        jsr     sizes
        jsr     mul32
        bcs     too_large
        jmp     signed_result

; ------------------------------------------------------------------------
; acc / entry into acc, cut toward 0: the sizes divided (div32), then the
; sign. Dividing by 0 fails.
; ------------------------------------------------------------------------
divide:
        jsr     sizes
        jsr     div32
        bcs     too_large
        ; fall through

; ------------------------------------------------------------------------
; The size in r0 with the sign put back, into acc; a size of 2^31 and
; more does not fit (but -2^31 does).
; ------------------------------------------------------------------------
signed_result:
        lda     r0 + 3
        bpl     @fits
        bit     sign
        bpl     too_large
        cmp     #$80
        bne     too_large
        lda     r0 + 2
        ora     r0 + 1
        ora     r0
        bne     too_large
@fits:
        bit     sign
        bpl     @store
        jsr     negate_r0
@store:
r0_to_acc:
        ldx     #3
@copy:
        lda     r0,x
        sta     acc,x
        dex
        bpl     @copy
        rts

too_large:
        lda     #1
        sta     failed
        rts

; ------------------------------------------------------------------------
; Puts acc's size in r0, entry's in r2, and the result's sign (bit 7) in
; sign.
; ------------------------------------------------------------------------
sizes:
        lda     acc + 3
        eor     entry + 3
        sta     sign
        ldx     #3
@copy:
        lda     entry,x
        sta     r2,x
        lda     acc,x
        sta     r0,x
        dex
        bpl     @copy

        lda     r0 + 3
        bpl     @second
        jsr     negate_r0
@second:
        lda     r2 + 3
        bpl     @done
        ldx     #r2 - r0
        jmp     negate_at
@done:
        rts

; ------------------------------------------------------------------------
; Negates the four bytes at r0.
; ------------------------------------------------------------------------
negate_r0:
        ldx     #0
        ; fall through

; ------------------------------------------------------------------------
; Negates the four bytes at r0 + X: each byte's bits flipped, 1 added.
; ------------------------------------------------------------------------
negate_at:
        ldy     #4
        sec
@byte:
        lda     r0,x
        eor     #$FF
        adc     #0
        sta     r0,x
        inx
        dey
        bne     @byte
        rts

; ------------------------------------------------------------------------
; Copies entry into r0, and r0 into entry.
; ------------------------------------------------------------------------
entry_to_r0:
        ldx     #3
@copy:
        lda     entry,x
        sta     r0,x
        dex
        bpl     @copy
        rts

r0_to_entry:
        ldx     #3
@copy:
        lda     r0,x
        sta     entry,x
        dex
        bpl     @copy
        rts

; ------------------------------------------------------------------------
; Puts 10, or A, into r2 as a 32-bit number.
; ------------------------------------------------------------------------
ten_to_r2:
        lda     #10
a_to_r2:
        sta     r2
        lda     #0
        sta     r2 + 1
        sta     r2 + 2
        sta     r2 + 3
        rts

; ------------------------------------------------------------------------
; Shows the number being typed, or the result: right-aligned, in
; decimal; or Error.
; ------------------------------------------------------------------------
show_entry:
        jsr     entry_to_r0
        jmp     show_r0

show_acc:
        ldx     #3
@copy:
        lda     acc,x
        sta     r0,x
        dex
        bpl     @copy
        ; fall through

; ------------------------------------------------------------------------
; Shows the number in r0: its digits from the right, each the remainder
; of a division by 10, then the sign.
; ------------------------------------------------------------------------
show_r0:
        jsr     blank_display
        lda     failed
        bne     show_error
        lda     r0 + 3
        sta     sign
        bpl     @digits
        jsr     negate_r0

@digits:
        lda     #DISPLAY_W - 1
        sta     at
@digit:
        dec     at
        jsr     ten_to_r2
        jsr     div32
        lda     r2
        ora     #'0'
        ldx     at
        sta     shown,x
        lda     r0
        ora     r0 + 1
        ora     r0 + 2
        ora     r0 + 3
        bne     @digit

        bit     sign
        bpl     draw_display
        lda     #'-'                    ; X is at
        sta     shown - 1,x
        bne     draw_display

; ------------------------------------------------------------------------
; Shows Error, at the display's right.
; ------------------------------------------------------------------------
show_error:
        ldx     #4
@char:
        lda     error_text,x
        sta     shown + DISPLAY_W - 6,x
        dex
        bpl     @char
        ; fall through

; ------------------------------------------------------------------------
; Draws the display again.
; ------------------------------------------------------------------------
draw_display:
        lda     #<display
        ldx     #>display
        jmp     draw_view_of

; ------------------------------------------------------------------------
; Fills the display's text with spaces.
; ------------------------------------------------------------------------
blank_display:
        lda     #' '
        ldx     #DISPLAY_W - 1
@char:
        sta     shown,x
        dex
        bpl     @char
        rts                             ; its 0 stays from the start (BSS)
