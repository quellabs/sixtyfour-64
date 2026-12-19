; The calculator (docs/plan.md, "Step 7g"): a pocket calculator for whole
; numbers, from -2147483648 to 2147483647, worked out with the system's
; arithmetic (math.s: mul32, div32, through the jump table). Its keys are
; buttons, and the keyboard's: the digits, + - * /, = or RETURN, DEL
; takes the last digit back, C clears. A division keeps the whole part,
; cut toward 0; a result that does not fit, or a division by 0, shows
; Error until C.
;
; The buttons cannot be selected: they never take the focus, so every key
; comes to the window, and RETURN is always =.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"

; Its keys, as commands (CM_KEY + the key's number) and as numbers: the
; digits 0 to 9, then these.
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

; A key of the keypad: column and row in the grid, its text, its number.
.macro PAD col, row, text, key
        BUTTON  2 + 4 * (col), 4 + 2 * (row), 3, text, CM_KEY + (key), 0
.endmacro

        .segment "DATA"

window:     WINDOW_OF calc_class, 9, 4, 20, 13, title, 0, WF_MOVE | WF_CLOSE, 0, 0
display:    STATIC_TEXT 2, 2, DISPLAY_W, 1, shown
pad:        PAD 0, 0, t7, 7
            PAD 1, 0, t8, 8
            PAD 2, 0, t9, 9
            PAD 3, 0, t_div, PAD_DIVIDE
            PAD 0, 1, t4, 4
            PAD 1, 1, t5, 5
            PAD 2, 1, t6, 6
            PAD 3, 1, t_mul, PAD_MULTIPLY
            PAD 0, 2, t1, 1
            PAD 1, 2, t2, 2
            PAD 2, 2, t3, 3
            PAD 3, 2, t_sub, PAD_SUBTRACT
            PAD 0, 3, t0, 0
            PAD 1, 3, t_clear, PAD_CLEAR
            PAD 2, 3, t_equals, PAD_EQUALS
            PAD 3, 3, t_add, PAD_ADD
PAD_BUTTONS = 16
PAD_SIZE    = (* - pad) / PAD_BUTTONS

        .segment "RODATA"

calc_class:
        .word   view_draw, calc_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown

title:      .byte " Calculator ", 0
error_text: .byte "Error", 0
t0:         .byte "0", 0
t1:         .byte "1", 0
t2:         .byte "2", 0
t3:         .byte "3", 0
t4:         .byte "4", 0
t5:         .byte "5", 0
t6:         .byte "6", 0
t7:         .byte "7", 0
t8:         .byte "8", 0
t9:         .byte "9", 0
t_add:      .byte "+", 0
t_sub:      .byte "-", 0
t_mul:      .byte "*", 0
t_div:      .byte "/", 0
t_equals:   .byte "=", 0
t_clear:    .byte "C", 0

; The keyboard's characters for the keys, in their numbers' order; then
; those that are a key again (RETURN =, DEL back, c C).
key_chars:  .byte "0123456789+-*/=C", KEY_DELETE
            .byte KEY_RETURN, 'c'
key_of:     .byte PAD_EQUALS, PAD_CLEAR
KEY_CHARS   = 19

; The routine of each key above the digits.
key_routines:
        .word   operation, operation, operation, operation
        .word   equals, clear, back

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
; Puts the window together: its frame, the display and the keypad, whose
; buttons cannot be selected.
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
; The window's events: a key of the keypad (a command), or of the
; keyboard.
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

@keyboard:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        jsr     key_of_char
        bcs     @done
@press:
        pha
        jsr     clear_event
        pla
        jmp     press

; ------------------------------------------------------------------------
; Finds the key the keyboard's character stands for.
;
; @return A  the key's number
; @return C  set when it is none
; ------------------------------------------------------------------------
key_of_char:
        lda     event + EVENT_CODE
        ldx     #KEY_CHARS - 1
@char:
        cmp     key_chars,x
        beq     @found
        dex
        bpl     @char
        sec
        rts
@found:
        txa
        cmp     #PAD_COUNT
        bcc     @done
        lda     key_of - PAD_COUNT,x
@done:
        clc
        rts

; ------------------------------------------------------------------------
; A key pressed: a digit, an operation, =, C or DEL. While Error shows,
; only C does anything.
;
; @param A  the key's number
; ------------------------------------------------------------------------
press:
        cmp     #PAD_CLEAR
        beq     @key
        ldx     failed
        bne     @done
@key:
        cmp     #10
        bcc     digit
        pha
        sec
        sbc     #10
        asl     a
        tax
        lda     key_routines,x
        sta     vector
        lda     key_routines + 1,x
        sta     vector + 1
        pla
        jmp     (vector)
@done:
        rts

; ------------------------------------------------------------------------
; A digit: added to the number being typed (a new one after an
; operation), if it still fits.
;
; @param A  the digit
; ------------------------------------------------------------------------
digit:
        pha
        lda     entering
        bne     @times_ten
        lda     #0
        ldx     #3
@zero:
        sta     entry,x
        dex
        bpl     @zero
        lda     #1
        sta     entering

        ; entry * 10 + the digit, kept below 2^31.
@times_ten:
        jsr     entry_to_r0
        lda     #10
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
        sta     op
        lda     #0
        sta     entering
        jmp     show_acc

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
        sta     entering
        sta     failed
        lda     #OP_NONE
        sta     op
        jmp     show_acc

; ------------------------------------------------------------------------
; DEL: the last digit typed taken back.
; ------------------------------------------------------------------------
back:
        lda     entering
        beq     @done
        jsr     entry_to_r0
        lda     #10
        jsr     a_to_r2
        jsr     div32
        jsr     r0_to_entry
        jmp     show_entry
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
        ldx     #3
@copy:
        lda     entry,x
        sta     acc,x
        dex
        bpl     @copy
        rts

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
        ldx     #0
@byte:
        lda     acc,x
        adc     entry,x
        sta     acc,x
        inx
        txa
        eor     #4
        beq     overflow
        bne     @byte                   ; the carry kept: inx, eor leave it

; ------------------------------------------------------------------------
; acc - entry into acc.
; ------------------------------------------------------------------------
subtract:
        sec
        ldx     #0
@byte:
        lda     acc,x
        sbc     entry,x
        sta     acc,x
        inx
        txa
        eor     #4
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
; Puts acc's size in r0 and entry's in r2, and the result's sign (the two
; signs' exclusive or) in sign.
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

        ; Each made positive.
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
; Puts A into r2 as a 32-bit number.
; ------------------------------------------------------------------------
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
        ldx     #3
@copy:
        lda     entry,x
        sta     r0,x
        dex
        bpl     @copy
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
        lda     #10
        jsr     a_to_r2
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
        dec     at
        ldx     at
        lda     #'-'
        sta     shown,x
        jmp     draw_display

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
        PUSH_SELF
        lda     #<display
        sta     self
        lda     #>display
        sta     self + 1
        jsr     draw_view
        POP_SELF
        rts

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
        lda     #0
        sta     shown + DISPLAY_W
        rts
