; The scroll bar widget, SCROLLBAR (docs/plan.md, "Widgets", "Step 7f"),
; as Turbo Vision's TScrollBar: what it is and how it is used is in
; sdk/scrollbar.inc.
;
; Along the bar: an arrow at each end, the track between them, and the
; thumb in the track where the value is: at cell value * (track - 1) /
; highest. Dragging the thumb to a cell sets the value the other way
; round, rounded.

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

value:      .res 2              ; the bar's fields, while worked on
highest:    .res 2
page:       .res 1
length:     .res 1              ; cells along the bar
track:      .res 1              ; cells of the track: length - 2
thumb:      .res 1              ; the thumb's cell in the track
along:      .res 1              ; the mouse's cell along the bar
part:       .res 1              ; what was clicked: PART_
product:    .res 3              ; multiply's and divide's
divisor:    .res 2
remainder:  .res 2
count:      .res 1

PART_UP     = 0                 ; the first arrow
PART_DOWN   = 1                 ; the last
PART_PAGE_UP = 2                ; the track before the thumb
PART_PAGE_DOWN = 3              ; and after it
PART_THUMB  = 4

        .segment "CODE"

; ------------------------------------------------------------------------
; SB_SET: sets the bar's value, highest value and page, and draws it.
;
; @param A   the value, low byte (X high byte); more than the highest is
;            the highest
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
; Copies the bar's fields into the variables, and works out the track and
; where the thumb is.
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

        ; Along its height when it is one column wide, else its width.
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
; Works out the thumb's cell from the value: value * (track - 1) /
; highest, rounded; 0 when the highest is 0.
; ------------------------------------------------------------------------
place_thumb:
        lda     #0
        sta     thumb
        lda     highest
        ora     highest + 1
        beq     @done
        lda     value
        sta     product
        lda     value + 1
        sta     product + 1
        ldx     track
        dex
        txa
        jsr     multiply
        lda     highest                 ; rounded: half the divisor added
        sta     divisor
        lda     highest + 1
        sta     divisor + 1
        lsr     a
        tax
        lda     highest
        ror     a
        jsr     add_to_product
        jsr     divide
        lda     product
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
; Draws the bar: the arrows, the track, the thumb. Vertical bars a cell a
; row, horizontal ones in one row.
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

        ; A row for each cell: the buffer's cell X put first.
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
; Gives the code and colour of the bar's cell X: an arrow, the thumb or
; the track. Keeps X.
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

        ; The track: the thumb at its cell.
        txa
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
; A click: on an arrow or the track, the value moves, again and again
; while the button stays down; on the thumb, it follows the mouse until
; the button is let go.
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
; @return C  set once it was let go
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
; Gives the mouse's cell along the bar, in along: its row for a vertical
; bar, its column for a horizontal one.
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
; Moves the value as the part clicked says: an arrow by one, the track by
; a page, towards the mouse; past the thumb, the track stops moving it.
; ------------------------------------------------------------------------
step:
        ldx     #1
        lda     part
        cmp     #PART_PAGE_UP
        bcc     @by
        ; The track: only while the mouse is still on the same side.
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
; Follows the mouse with the thumb: the value for the cell it is on,
; value = cell * highest / (track - 1), rounded.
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
        sta     count                   ; the cell, kept a moment
        lda     highest
        sta     product
        lda     highest + 1
        sta     product + 1
        lda     count
        jsr     multiply
        ldx     track
        dex
        beq     @done                   ; a track of one cell
        stx     divisor
        lda     #0
        sta     divisor + 1
        txa
        lsr     a
        ldx     #0
        jsr     add_to_product
        jsr     divide
        lda     product
        sta     value
        lda     product + 1
        sta     value + 1
        jmp     changed
@done:
        rts

; ------------------------------------------------------------------------
; After the value moved: stored, the bar drawn, and its owner told, if it
; is another than it was.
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

        ; CM_SCROLLBAR_CHANGED to the owner, with the bar as the info.
        lda     self
        sta     r1
        lda     self + 1
        sta     r1 + 1
        lda     self + 1
        pha
        lda     self
        pha
        ldy     #V_OWNER
        lda     (r1),y
        sta     self
        iny
        lda     (r1),y
        sta     self + 1
        lda     #EV_BROADCAST
        ldx     #CM_SCROLLBAR_CHANGED
        jsr     send_message
        pla
        sta     self
        pla
        sta     self + 1
@same:
        rts

; ------------------------------------------------------------------------
; Multiplies the 16 bits in product by A, into product's 24 bits.
; ------------------------------------------------------------------------
multiply:
        sta     count
        lda     product
        sta     divisor                 ; the multiplicand, kept here
        lda     product + 1
        sta     divisor + 1
        lda     #0
        sta     product
        sta     product + 1
        sta     product + 2
        ldx     #8
@bit:
        asl     product
        rol     product + 1
        rol     product + 2
        asl     count
        bcc     @next
        lda     product
        clc
        adc     divisor
        sta     product
        lda     product + 1
        adc     divisor + 1
        sta     product + 1
        bcc     @next
        inc     product + 2
@next:
        dex
        bne     @bit
        rts

; ------------------------------------------------------------------------
; Adds A (low byte) and X (high byte) to product's 24 bits.
; ------------------------------------------------------------------------
add_to_product:
        clc
        adc     product
        sta     product
        txa
        adc     product + 1
        sta     product + 1
        bcc     @done
        inc     product + 2
@done:
        rts

; ------------------------------------------------------------------------
; Divides product's 24 bits by divisor's 16, into product.
; ------------------------------------------------------------------------
divide:
        lda     #0
        sta     remainder
        sta     remainder + 1
        ldx     #24
@bit:
        asl     product
        rol     product + 1
        rol     product + 2
        rol     remainder
        rol     remainder + 1
        lda     remainder
        sec
        sbc     divisor
        tay
        lda     remainder + 1
        sbc     divisor + 1
        bcc     @next
        sta     remainder + 1
        sty     remainder
        inc     product
@next:
        dex
        bne     @bit
        rts
