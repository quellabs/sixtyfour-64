; TAKEALL: a full-screen application to try screen_take with in VICE (put
; it on a disk as a USR file). Every character the menu bar does not need
; becomes a checker, the paper black and the border red, and sprite 1 is
; taken. Its first row has two counts in cells 0 and 1: timer events, and
; dialogs that came back cancelled. A click on row 2 of its window asks for
; a dialog and starts CALCULATOR, both refused; row 4 is a BRK; row 6
; hangs; row 8 quits.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "charset.inc"

        .segment "TAG"

        APPLICATION 1, init, quit, "TAKEALL"

        .segment "DATA"

window:     FULL_WINDOW window_class
field:      VIEW field_class, 0, 0, 40, 24, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_BROADCAST

        .segment "RODATA"

field_class:
        .word   draw, handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown
; The characters kept, plain; their reversed ones too.
kept:       .byte " Quit", CH_SYSTEM, CH_CBM, CH_HLINE, CH_VLINE, CH_TOPLEFT
            .byte CH_TOPRIGHT, CH_BOTTOMLEFT, CH_BOTTOMRIGHT
KEPT        = * - kept
name:       .byte "CALCULATOR", 0
text:       .byte "Not to be seen", 0

        .segment "BSS"

owner:      .res 1
frames:     .res 1
refused:    .res 1

        .segment "CODE"

init:
        sta     owner
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        lda     #<field
        sta     target
        lda     #>field
        sta     target + 1
        jsr     insert
        lda     #0
        jsr     select_next
        lda     #<window
        ldx     #>window
        ldy     owner
        jsr     screen_take
        bcs     quit

        lda     #COLOR_BLACK
        sta     VIC_PAPER
        lda     #2
        sta     VIC_BORDER
        lda     #1
        jsr     sprite_take
        jsr     shapes
        lda     #<field
        ldx     #>field
        ldy     #5
        jmp     timer_set
quit:
        rts

; Every character but those kept becomes a checker.
shapes:
        lda     #<CHARSET
        sta     r0
        lda     #>CHARSET
        sta     r0 + 1
        lda     #0
@char:
        pha
        and     #<~REVERSED
        ldx     #KEPT - 1
@kept:
        cmp     kept,x
        beq     @next
        dex
        bpl     @kept
        ldy     #7
        lda     #$F0
@row:
        sta     (r0),y
        dey
        cpy     #3
        bne     @row
        lda     #$0F
@rest:
        sta     (r0),y
        dey
        bpl     @rest
@next:
        lda     r0
        clc
        adc     #8
        sta     r0
        bcc     @same
        inc     r0 + 1
@same:
        pla
        clc
        adc     #1
        bne     @char
        rts

draw:
        ldx     #0
@line:
        txa
        pha
        lda     #0
        sta     buf_at
        lda     #'x'
        ldx     #7
        ldy     #40
        jsr     buf_fill
        pla
        pha
        bne     @put
        lda     frames
        sta     buf_code
        lda     refused
        sta     buf_code + 1
@put:
        pla
        pha
        tax
        lda     #0
        ldy     #40
        jsr     write_row
        pla
        tax
        inx
        cpx     #24
        bne     @line
        rts

handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        bne     @mouse
        lda     event + EVENT_COMMAND
        cmp     #CM_TIMER
        bne     @done
        inc     frames
        jmp     draw_view
@mouse:
        cmp     #EV_MOUSE_DOWN
        bne     @done
        jsr     mouse_rel
        jsr     clear_event
        lda     rel_y
        cmp     #2
        beq     @ask
        cmp     #4
        beq     @break
        cmp     #6
        beq     @hang
        cmp     #8
        bne     @done
        ldy     owner
        jmp     app_quit
@break:
        brk
@hang:
        jmp     @hang
@ask:
        lda     #<text
        sta     r1
        lda     #>text
        sta     r1 + 1
        lda     #MB_YES_NO
        jsr     message_box
        cmp     #CM_CANCEL
        bne     @done
        lda     #<name
        ldx     #>name
        ldy     #0
        jsr     app_open
        bcc     @done
        lda     #<name
        ldx     #>name
        ldy     SYSTEM_DRIVE
        jsr     app_start
        bcc     @done
        inc     refused
@done:
        rts
