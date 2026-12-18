; The demo's directory window (docs/plan.md, "Step 7d"): drive 8's
; directory, read through the request of an extension while the desktop
; goes on.
;
; Test's Directory opens "$" on drive 8 and waits for that (do_io: a
; moment), then asks for up to BUFFER bytes of it without waiting
; (begin_io), with the window's text as the view to reply to. When the
; reply comes (CM_IO_DONE), the file is closed and the listing turned
; into lines of text: each line of a BASIC listing, its number (the
; blocks) and its text, with what cannot be shown left out.

        .include "event.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "commands.inc"
        .include "request.inc"

        .export show_directory, setup_directory

        .importzp r0, r1, self, target, event
        .import view_handle_event, view_set_state, view_change_bounds
        .import view_valid, view_shutdown, draw_static_text
        .import window_init, insert, select, draw_view, clear_event
        .import begin_io, do_io, mem_new_block, the_desktop, window_list
        .import window_class, frame_class

DRIVE           = 8
BUFFER          = 2048          ; bytes of the listing read
TEXT            = 2048          ; and of the text made of it
LINE_MAX        = 40            ; the longest line written
SHIFTED_SPACE   = $A0
OWNER_SYSTEM    = 1             ; memory.inc's (its GROUP_SIZE clashes with view.inc's)

        .segment "DATA"

window:     WINDOW 4, 2, 32, 20, title, 0, WF_ALL, window_list
listing:    VIEW   directory_class, 1, 1, 30, 18, SF_VISIBLE, 0, 0, GF_GROW_SIZE
            .word  reading

; The requests: open "$", read it, close it.
open:       REQUEST DRIVE, 0, IO_OPEN, dollar, 1, 0
read:       REQUEST DRIVE, 0, IO_READ, 0, BUFFER, listing
close:      REQUEST DRIVE, 0, IO_CLOSE, 0, 0, 0

        .segment "RODATA"

directory_class:
        .word   draw_static_text, directory_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

title:      .byte " Drive 8 ", 0
reading:    .byte "Reading the directory...", 0
failed:     .byte "The drive did not answer.", 0
no_room:    .byte "No room for the directory.", 0
dollar:     .byte "$"
powers:     .word 10000, 1000, 100, 10, 1

        .segment "BSS"

buffer:     .res 2              ; the listing as read, in a block
text:       .res 2              ; and the text, in another
busy:       .res 1              ; 1 while a read goes on
from:       .res 2              ; to_text's: where in the listing
to:         .res 2              ; where in the text
ends:       .res 2              ; the end of the listing read
number:     .res 2              ; put_number's
digit:      .res 1
started:    .res 1              ; 1 once a digit other than 0 was put

        .segment "HICODE"

; ------------------------------------------------------------------------
; Puts the window together, not yet on the desktop.
; ------------------------------------------------------------------------
setup_directory:
        lda     #<window
        sta     self
        lda     #>window
        sta     self+1
        jsr     window_init
        lda     #<listing
        sta     target
        lda     #>listing
        sta     target+1
        jmp     insert

; ------------------------------------------------------------------------
; Test's Directory: brings the window forward and reads the directory
; again, unless a read still goes on. Keeps self.
; ------------------------------------------------------------------------
show_directory:
        lda     busy
        bne     @done
        jsr     get_blocks
        bcs     @done
        PUSH_SELF
        jsr     bring_forward
        lda     #<reading
        ldx     #>reading
        jsr     show_text
        jsr     start_read
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Gets the blocks for the listing and its text, the first time.
;
; @return C  set when there is no room (said in the window)
; ------------------------------------------------------------------------
get_blocks:
        lda     text + 1
        bne     @have
        lda     #<BUFFER
        ldx     #>BUFFER
        ldy     #OWNER_SYSTEM
        jsr     mem_new_block
        bcs     @no_room
        sta     buffer
        stx     buffer + 1
        lda     #<TEXT
        ldx     #>TEXT
        ldy     #OWNER_SYSTEM
        jsr     mem_new_block
        bcs     @no_room
        sta     text
        stx     text + 1
@have:
        clc
        rts
@no_room:
        PUSH_SELF
        jsr     bring_forward
        lda     #<no_room
        ldx     #>no_room
        jsr     show_text
        POP_SELF
        sec
        rts

; ------------------------------------------------------------------------
; Brings the window forward, putting it on the desktop if it is not
; there.
; ------------------------------------------------------------------------
bring_forward:
        lda     #<window
        sta     self
        lda     #>window
        sta     self+1
        ldy     #V_OWNER + 1
        lda     (self),y
        beq     @insert
        jmp     select
@insert:
        ldy     #V_STATE
        lda     (self),y
        and     #<~(SF_SELECTED | SF_FOCUSED | SF_ACTIVE)
        sta     (self),y
        lda     #<window
        sta     target
        lda     #>window
        sta     target+1
        lda     the_desktop
        sta     self
        lda     the_desktop + 1
        sta     self+1
        jmp     insert

; ------------------------------------------------------------------------
; Shows a text in the window, drawn if the window is on the desktop (the
; reply may come after it was closed).
;
; @param A  the text, low byte (X high byte)
; ------------------------------------------------------------------------
show_text:
        sta     listing + ST_TEXT
        stx     listing + ST_TEXT + 1
        lda     window + V_OWNER + 1
        beq     @done
        lda     #<listing
        sta     self
        lda     #>listing
        sta     self+1
        jmp     draw_view
@done:
        rts

; ------------------------------------------------------------------------
; Opens "$" and starts reading it; the reply comes to the listing.
; ------------------------------------------------------------------------
start_read:
        lda     #<open
        ldx     #>open
        jsr     do_io
        cmp     #IO_OK
        bne     @failed
        lda     buffer
        sta     read + RQ_DATA
        lda     buffer + 1
        sta     read + RQ_DATA + 1
        lda     #1
        sta     busy
        lda     #<read
        ldx     #>read
        jmp     begin_io
@failed:
        lda     #<failed
        ldx     #>failed
        jmp     show_text

; ------------------------------------------------------------------------
; The listing's events: the reply to its read.
; ------------------------------------------------------------------------
directory_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_BROADCAST
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_IO_DONE
        bne     @done
        lda     event + EVENT_INFO
        cmp     #<read
        bne     @done
        lda     event + EVENT_INFO + 1
        cmp     #>read
        bne     @done
        jsr     clear_event
        jmp     read_done
@done:
        rts

; ------------------------------------------------------------------------
; The read is done: closes the file and shows what was read.
; ------------------------------------------------------------------------
read_done:
        lda     #0
        sta     busy
        PUSH_SELF
        lda     #<close
        ldx     #>close
        jsr     do_io
        POP_SELF
        lda     read + RQ_ERROR
        cmp     #IO_END + 1
        bcs     @failed
        jsr     to_text
        lda     text
        ldx     text + 1
        jmp     show_text
@failed:
        lda     #<failed
        ldx     #>failed
        jmp     show_text

; ------------------------------------------------------------------------
; Turns the listing read into text: a line for each line of the listing,
; ending in KEY_RETURN, the whole ending in 0.
;
; The listing is a BASIC program: its load address, then each line's
; link (0 after the last), number and text, ending in 0.
; ------------------------------------------------------------------------
to_text:
        lda     buffer
        sta     from
        clc
        adc     read + RQ_ACTUAL
        sta     ends
        lda     buffer + 1
        sta     from + 1
        adc     read + RQ_ACTUAL + 1
        sta     ends + 1
        lda     text
        sta     to
        lda     text + 1
        sta     to + 1
        jsr     skip_two                ; the load address

@line:
        ; Room for another line, and a link that is not 0?
        lda     text
        clc
        adc     #<(TEXT - LINE_MAX - 2)
        tax
        lda     text + 1
        adc     #>(TEXT - LINE_MAX - 2)
        cmp     to + 1
        bcc     @end
        bne     @room
        cpx     to
        bcc     @end
@room:
        jsr     get_byte
        bcs     @end
        sta     number
        jsr     get_byte
        bcs     @end
        ora     number
        beq     @end
        jsr     line_to_text
        bcc     @line
@end:
        lda     #0
        jmp     put_byte

; ------------------------------------------------------------------------
; Turns a line of the listing into a line of text: its number, a space
; and what can be shown of its text, at most LINE_MAX in all.
;
; @return C  set when the listing ended within it
; ------------------------------------------------------------------------
line_to_text:
        jsr     get_byte
        bcs     @done
        sta     number
        jsr     get_byte
        bcs     @done
        sta     number + 1
        jsr     put_number
        lda     #' '
        jsr     put_byte
        ldx     #LINE_MAX - 6
@char:
        jsr     get_byte
        bcs     @done
        cmp     #0
        beq     @end
        cmp     #SHIFTED_SPACE
        bne     @shown
        lda     #' '
@shown:
        cmp     #' '
        bcc     @char
        cmp     #127
        bcs     @char
        cpx     #0
        beq     @char
        jsr     put_byte
        dex
        jmp     @char
@end:
        lda     #KEY_RETURN
        jsr     put_byte
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Skips two bytes of the listing.
; ------------------------------------------------------------------------
skip_two:
        jsr     get_byte
        jmp     get_byte

; ------------------------------------------------------------------------
; Takes the next byte of the listing. Keeps X.
;
; @return A  the byte; C set when the listing ended
; ------------------------------------------------------------------------
get_byte:
        lda     from
        cmp     ends
        lda     from + 1
        sbc     ends + 1
        bcs     @done
        ldy     #0
        lda     from
        sta     r0
        lda     from + 1
        sta     r0+1
        lda     (r0),y
        inc     from
        bne     @done
        inc     from + 1
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Adds a byte to the text. Keeps X.
;
; @param A  the byte
; ------------------------------------------------------------------------
put_byte:
        ldy     to
        sty     r1
        ldy     to + 1
        sty     r1+1
        ldy     #0
        sta     (r1),y
        inc     to
        bne     @done
        inc     to + 1
@done:
        rts

; ------------------------------------------------------------------------
; Adds number to the text in decimal, without leading zeros.
; ------------------------------------------------------------------------
put_number:
        lda     #0
        sta     started
        ldx     #0
@power:
        lda     #0
        sta     digit
@subtract:
        lda     number
        sec
        sbc     powers,x
        tay
        lda     number + 1
        sbc     powers + 1,x
        bcc     @put
        sta     number + 1
        sty     number
        inc     digit
        bne     @subtract
@put:
        lda     digit
        ora     started
        cpx     #8                      ; the ones: always a digit
        bne     @maybe
        ora     #1
@maybe:
        cmp     #0
        beq     @next
        sta     started
        lda     digit
        ora     #'0'
        jsr     put_byte
@next:
        inx
        inx
        cpx     #10
        bne     @power
        rts
