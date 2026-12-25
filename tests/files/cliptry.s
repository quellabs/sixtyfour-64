; CLIPTRY: an application to try the clipboard with in VICE (put it on a
; disk as a USR file). While the clipboard is empty it copies 2,000 bytes
; of text and 300 of its own, and its title says Copied. Started again, it
; reads them back: Pasted, or Wrong, and the program's name they came from
; in the window; No room when either had none.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "clipboard.inc"

TEXT            = 2000
OWN             = 300
FIRST           = 7             ; the data's first number

        .segment "TAG"

        APPLICATION 1, init, quit, "CLIPTRY"

        .segment "DATA"

window:     WINDOW 8, 14, 24, 5, no_room, 0, WF_MOVE | WF_CLOSE, 0
from:       STATIC_TEXT 2, 2, 20, 1, name

        .segment "RODATA"

no_room:    .byte " No room ", 0
copied:     .byte " Copied ", 0
pasted:     .byte " Pasted ", 0
wrong:      .byte " Wrong ", 0

        .segment "BSS"

owner:      .res 1
name:       .res CL_DATA - CL_FROM
left:       .res 2
number:     .res 1

        .segment "CODE"

init:
        sta     owner
        lda     #0
        sta     name
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        lda     #<from
        sta     target
        lda     #>from
        sta     target + 1
        jsr     insert
        lda     #<window                ; first: the clipboard gets the
        ldx     #>window                ; active window's program's name
        ldy     owner
        jsr     open_window

        lda     clip_type
        bne     paste
        lda     #<OWN
        sta     r0
        lda     #>OWN
        sta     r0 + 1
        lda     #<TEXT
        ldx     #>TEXT
        ldy     #CLIP_TEXT
        jsr     clip_new
        bcs     quit
        jsr     to_data
@byte:
        lda     number
        sta     (r0),y
        jsr     next
        bne     @byte
        jsr     clip_done
        lda     #<copied
        ldx     #>copied
        bne     say                     ; always

paste:
        jsr     clip_open
        bcs     quit
        jsr     to_data
        ldy     #CL_FROM
        ldx     #0
@name:
        lda     (r1),y
        sta     name,x
        iny
        inx
        cpx     #CL_DATA - CL_FROM
        bne     @name
        ldy     #CL_LENGTH
        lda     (r1),y
        cmp     #<TEXT
        bne     @wrong
        ldy     #0
@byte:
        lda     (r0),y
        cmp     number
        bne     @wrong
        jsr     next
        bne     @byte
        jsr     clip_close
        lda     #<pasted
        ldx     #>pasted
        bne     say                     ; always
@wrong:
        jsr     clip_close
        lda     #<wrong
        ldx     #>wrong

; Shows the title A/X.
say:
        sta     window + W_TITLE
        stx     window + W_TITLE + 1
        lda     #<window
        ldx     #>window
        jmp     draw_view_of
quit:
        rts

; Points r1 at the header A/X and r0 at its data; Y 0.
to_data:
        sta     r1
        stx     r1 + 1
        clc
        adc     #CL_DATA
        sta     r0
        txa
        adc     #0
        sta     r0 + 1
        lda     #<(TEXT + OWN)
        sta     left
        lda     #>(TEXT + OWN)
        sta     left + 1
        lda     #FIRST
        sta     number
        ldy     #0
        rts

; Goes to the next byte; Z set when there is none.
next:
        inc     number
        iny
        bne     @count
        inc     r0 + 1
        inc     number
@count:
        lda     left
        bne     @low
        dec     left + 1
@low:
        dec     left
        lda     left
        ora     left + 1
        rts
