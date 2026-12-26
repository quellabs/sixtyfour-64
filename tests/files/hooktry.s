; HOOKTRY: an application with frame hooks, to end in every way in VICE
; (put it on a disk as a USR file). One hook counts frames in a cell of
; the screen's bottom row, the other both rounds in the cell beside it:
; they stand still once it has ended. B has the first hook run into a BRK,
; H has it hang, D stop the program itself with a BRK; L takes the library
; DIRECTORY, as many times as it is pressed.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"

CELLS           = $C000 + 24 * 40 + 1   ; the screen's

        .segment "TAG"

        APPLICATION 1, init, quit, "HOOKTRY"

        .segment "DATA"

window:     WINDOW_OF class, 8, 14, 24, 5, title, 0, WF_MOVE | WF_CLOSE, 0, 0

        .segment "RODATA"

class:      .word   view_draw, handle_event, window_set_state
            .word   group_change_bounds, group_valid, view_shutdown
title:      .byte " Hooks ", 0
library:    .byte "DIRECTORY", 0

        .segment "BSS"

owner:      .res 1
frames:     .res 1
rounds:     .res 1
wish:       .res 1              ; the key pressed

        .segment "CODE"

init:
        sta     owner
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        lda     #<each_frame
        ldx     #>each_frame
        ldy     #HOOK_FRAME
        jsr     frame_hook
        lda     #<each_round
        ldx     #>each_round
        ldy     #HOOK_BOTH
        jsr     frame_hook
        lda     #<window
        ldx     #>window
        ldy     owner
        jmp     open_window

each_frame:
        inc     frames
        lda     frames
        sta     CELLS
        lda     wish
        cmp     #'b'
        beq     @break
        cmp     #'h'
@hang:
        beq     @hang
        rts
@break:
        brk

quit:
        rts

each_round:
        inc     rounds
        lda     rounds
        sta     CELLS + 1
        rts

handle_event:
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @done
        lda     event + EVENT_CODE
        sta     wish
        jsr     clear_event
        lda     wish
        cmp     #'l'
        beq     @library
        cmp     #'d'
        bne     @done
        brk
@library:
        lda     #<library
        ldx     #>library
        jmp     lib_use
@done:
        rts
