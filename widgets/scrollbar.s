; The scroll bar widget, SCROLLBAR, as Turbo Vision's TScrollBar; usage is
; in sdk/scrollbar.inc.
;
; An arrow at each end, the track between, and the thumb in the track at
; cell value * (track - 1) / highest. Dragging the thumb sets the value
; the other way round, rounded.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "scrollbar.inc"

        .segment "TAG"

        WIDGET  1, classes, entries, "SCROLLBAR"

        .segment "RODATA"

classes:
        .word   draw_bar, bar_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

        .segment "CODE"

entries:
        jmp     set_bar

        .segment "BSS"

value:      .res 2              ; working copies of the bar's fields
highest:    .res 2
page:       .res 1
length:     .res 1              ; cells along the bar
track:      .res 1              ; cells of the track: length - 2
thumb:      .res 1              ; the thumb's cell in the track
along:      .res 1              ; the mouse's cell along the bar
part:       .res 1              ; what was clicked: PART_
cell:       .res 1              ; the cell dragged to

PART_UP     = 0                 ; the first arrow
PART_DOWN   = 1                 ; the last
PART_PAGE_UP = 2                ; the track before the thumb
PART_PAGE_DOWN = 3              ; and after it
PART_THUMB  = 4

        .segment "CODE"

; ------------------------------------------------------------------------
; SB_SET: sets the bar's value, highest value and page, and draws it.
;
; @param A   the value, low byte (X high byte); clamped to the highest
; @param r1  the highest value
; @param Y   the page
; ------------------------------------------------------------------------
set_bar:
        sta     value
        stx     value + 1
        sty     page
        lda     r1
        sta     highest
        lda     r1 + 1
        sta     highest + 1
        jsr     clamp
        jsr     store_fields
        jmp     draw_view

; ------------------------------------------------------------------------
; Copies the bar's fields into the variables and works out the track and
; thumb.
; ------------------------------------------------------------------------
load_fields:
        ldy     #SB_VALUE
        lda     (self),y
        sta     value
        iny
        lda     (self),y
        sta     value + 1
        iny
        lda     (self),y
        sta     highest
        iny
        lda     (self),y
        sta     highest + 1
        iny
        lda     (self),y
        sta     page

        ; Its height when one column wide, else its width.
        ldy     #V_W
        lda     (self),y
        cmp     #1
        bne     @across
        ldy     #V_H
        lda     (self),y
@across:
        sta     length
        sec
        sbc     #2
        sta     track
        ; fall through

; ------------------------------------------------------------------------
; Works out the thumb's cell: value * (track - 1) / highest, rounded; 0
; when the highest is 0.
; ------------------------------------------------------------------------
place_thumb:
        lda     #0
        sta     thumb
        lda     highest
        ora     highest + 1
        beq     @done
        lda     value
        ldx     value + 1
        jsr     set_first
        ldx     track
        dex
        txa
        ldx     #0
        jsr     set_second
        jsr     mul32
        lda     highest + 1             ; rounded: half the divisor added
        lsr     a
        tax
        lda     highest
        ror     a
        jsr     add_to_first
        lda     highest
        ldx     highest + 1
        jsr     set_second
        jsr     div32
        lda     r0
        sta     thumb
@done:
        rts

; ------------------------------------------------------------------------
; Copies the variables back into the bar.
; ------------------------------------------------------------------------
store_fields:
        ldy     #SB_VALUE
        lda     value
        sta     (self),y
        iny
        lda     value + 1
        sta     (self),y
        iny
        lda     highest
        sta     (self),y
        iny
        lda     highest + 1
        sta     (self),y
        iny
        lda     page
        sta     (self),y
        rts

; ------------------------------------------------------------------------
; Keeps the value from going past the highest.
; ------------------------------------------------------------------------
clamp:
        lda     highest
        cmp     value
        lda     highest + 1
        sbc     value + 1
        bcs     @done
        lda     highest
        sta     value
        lda     highest + 1
        sta     value + 1
@done:
        rts

; ------------------------------------------------------------------------
; Draws the bar: a vertical one a cell per row, a horizontal one in one
; row.
; ------------------------------------------------------------------------
draw_bar:
        jsr     load_fields
        lda     #0
        sta     buf_at
        ldx     #0
@cell:
        jsr     cell_code
        sta     buf_color,x
        tya
        sta     buf_code,x
        inx
        cpx     length
        bcc     @cell

        ldy     #V_W
        lda     (self),y
        cmp     #1
        beq     @vertical
        tay
        lda     #0
        tax
        jmp     write_row

        ; A row per cell: the buffer's cell X moved to the front.
@vertical:
        ldx     #0
@row:
        lda     buf_code,x
        sta     buf_code
        lda     buf_color,x
        sta     buf_color
        txa
        pha
        lda     #0
        ldy     #1
        jsr     write_row
        pla
        tax
        inx
        cpx     length
        bcc     @row
        rts

; ------------------------------------------------------------------------
; Gives the code and colour of the bar's cell X. Keeps X.
;
; @return Y  the screen code; A its colour
; ------------------------------------------------------------------------
cell_code:
        ldy     #V_W
        lda     (self),y
        cmp     #1
        bne     @horizontal
        ldy     #CH_ARROWUP
        cpx     #0
        beq     @arrow
        ldy     #CH_ARROWDOWN
        bne     @last
@horizontal:
        ldy     #CH_ARROWLEFT
        cpx     #0
        beq     @arrow
        ldy     #CH_ARROWRIGHT
@last:
        inx
        cpx     length
        php
        dex
        plp
        beq     @arrow

        txa                             ; the track, or the thumb
        sec
        sbc     #1
        cmp     thumb
        bne     @track
        ldy     #CH_THUMB
@arrow:
        lda     #COLOR_WHITE
        rts
@track:
        ldy     #CH_TRACK
        lda     #COLOR_LIGHTBLUE
        rts

; ------------------------------------------------------------------------
; A click on an arrow or the track moves the value, repeating while the
; button is held; on the thumb, the value follows the mouse until release.
; ------------------------------------------------------------------------
bar_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     @done
        jsr     load_fields
        jsr     find_part
        cmp     #PART_THUMB
        beq     @drag
@step:
        jsr     step
@wait:
        jsr     next_mouse
        bcs     @up
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_AUTO          ; again while held, not when moved
        bne     @wait
        beq     @step
@up:
        jmp     clear_event
@drag:
        jsr     drag
        jsr     next_mouse
        bcc     @drag
        jmp     clear_event
@done:
        rts

; ------------------------------------------------------------------------
; Waits for the mouse's next event while the button is down.
;
; @return C  set once released
; ------------------------------------------------------------------------
next_mouse:
        jsr     get_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_UP
        beq     @up
        and     #EV_MOUSE_MOVE | EV_MOUSE_AUTO
        beq     next_mouse
        clc
        rts
@up:
        sec
        rts

; ------------------------------------------------------------------------
; Finds the part of the bar the mouse is on.
;
; @return A  PART_ (also in part)
; ------------------------------------------------------------------------
find_part:
        jsr     mouse_along
        ldx     #PART_UP
        lda     along
        beq     @found
        ldx     #PART_DOWN
        clc
        adc     #1
        cmp     length
        beq     @found
        ldx     #PART_THUMB
        lda     along
        sec
        sbc     #1
        cmp     thumb
        beq     @found
        ldx     #PART_PAGE_UP
        bcc     @found
        ldx     #PART_PAGE_DOWN
@found:
        stx     part
        txa
        rts

; ------------------------------------------------------------------------
; Sets along to the mouse's cell along the bar.
; ------------------------------------------------------------------------
mouse_along:
        jsr     mouse_rel
        ldy     #V_W
        lda     (self),y
        cmp     #1
        bne     @across
        lda     rel_y
        sta     along
        rts
@across:
        lda     rel_x
        sta     along
        rts

; ------------------------------------------------------------------------
; Moves the value for the part clicked: an arrow by one, the track by a
; page towards the mouse, stopping once the thumb reaches the mouse.
; ------------------------------------------------------------------------
step:
        ldx     #1
        lda     part
        cmp     #PART_PAGE_UP
        bcc     @by
        ; The track: only while the mouse is off the thumb.
        jsr     find_part
        lda     part
        cmp     #PART_THUMB
        beq     @done
        ldx     page
@by:
        and     #1                      ; PART_UP, PART_PAGE_UP: back
        bne     @up
        txa
        eor     #$FF
        sec
        adc     value
        sta     value
        bcs     changed
        dec     value + 1
        bpl     changed
        lda     #0
        sta     value
        sta     value + 1
        jmp     changed
@up:
        txa
        clc
        adc     value
        sta     value
        bcc     @clamp
        inc     value + 1
@clamp:
        jsr     clamp
        jmp     changed
@done:
        rts

; ------------------------------------------------------------------------
; Follows the mouse with the thumb: value = cell * highest / (track - 1),
; rounded.
; ------------------------------------------------------------------------
drag:
        jsr     mouse_along
        lda     along
        sec
        sbc     #1
        bcs     @in
        lda     #0
@in:
        cmp     track
        bcc     @inside
        lda     track
        sbc     #1
@inside:
        sta     cell
        ldx     track
        dex
        beq     @done                   ; a track of one cell
        lda     highest
        ldx     highest + 1
        jsr     set_first
        lda     cell
        ldx     #0
        jsr     set_second
        jsr     mul32
        lda     track                   ; rounded: half the divisor added
        sec
        sbc     #1
        pha
        lsr     a
        ldx     #0
        jsr     add_to_first
        pla
        ldx     #0
        jsr     set_second
        jsr     div32
        lda     r0
        sta     value
        lda     r0 + 1
        sta     value + 1
        jmp     changed
@done:
        rts

; ------------------------------------------------------------------------
; If the value changed: stores it, draws the bar and sends the owner
; CM_SCROLLBAR_CHANGED with the bar as the info.
; ------------------------------------------------------------------------
changed:
        ldy     #SB_VALUE
        lda     value
        cmp     (self),y
        bne     @new
        iny
        lda     value + 1
        cmp     (self),y
        beq     @same
@new:
        jsr     store_fields
        jsr     place_thumb
        jsr     draw_view
        lda     #CM_SCROLLBAR_CHANGED
        jmp     message_owner
@same:
        rts

; ------------------------------------------------------------------------
; Puts a 16-bit number into mul32's and div32's first operand (r0, r1).
;
; @param A  its low byte
; @param X  its high byte
; ------------------------------------------------------------------------
set_first:
        sta     r0
        stx     r0 + 1
        lda     #0
        sta     r0 + 2
        sta     r0 + 3
        rts

; ------------------------------------------------------------------------
; Puts a 16-bit number into the second (r2, r3).
;
; @param A  its low byte
; @param X  its high byte
; ------------------------------------------------------------------------
set_second:
        sta     r2
        stx     r2 + 1
        lda     #0
        sta     r2 + 2
        sta     r2 + 3
        rts

; ------------------------------------------------------------------------
; Adds a 16-bit number to the first (r0, r1).
;
; @param A  its low byte
; @param X  its high byte
; ------------------------------------------------------------------------
add_to_first:
        clc
        adc     r0
        sta     r0
        txa
        adc     r0 + 1
        sta     r0 + 1
        bcc     @done
        inc     r0 + 2
        bne     @done
        inc     r0 + 3
@done:
        rts
