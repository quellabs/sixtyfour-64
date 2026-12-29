; The scroll bar widget, SCROLLBAR, as Turbo Vision's TScrollBar; usage is
; in sdk/scrollbar.inc.
;
; An arrow at each end, the track between, and the thumb in the track at
; cell value * (track - 1) / highest. Dragging the thumb sets the value
; the other way round, rounded. With a highest value of 0 there is nothing
; to scroll: the bar is grey, with no thumb.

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

; The cells' shapes (cell_code): a vertical bar's arrows, a horizontal
; one's, the thumb.
shapes:     .byte CH_ARROWUP, CH_ARROWDOWN, CH_ARROWLEFT, CH_ARROWRIGHT, CH_THUMB

        .segment "CODE"

entries:
        jmp     set_bar

        .segment "BSS"

value:      .res 2              ; working copies of the bar's fields, in
highest:    .res 2              ; the record's order
page:       .res 1
FIELDS      = * - value
arrows_at:  .res 1              ; its arrows in shapes: 0 vertical, 2 not
length:     .res 1              ; cells along the bar
track:      .res 1              ; cells of the track: length - 2
thumb:      .res 1              ; the thumb's cell in the track, or NO_THUMB
along:      .res 1              ; the mouse's cell along the bar
part:       .res 1              ; what was clicked: PART_
cell:       .res 1              ; the cell dragged to

PART_UP     = 0                 ; the first arrow
PART_DOWN   = 1                 ; the last
PART_PAGE_UP = 2                ; the track before the thumb
PART_PAGE_DOWN = 3              ; and after it
PART_THUMB  = 4

NO_THUMB    = $FF               ; past any cell; bit 7 set in no other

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
        ldy     #SB_VALUE + FIELDS - 1
        ldx     #FIELDS - 1
@copy:
        lda     (self),y
        sta     value,x
        dey
        dex
        bpl     @copy

        ; Its height when one column wide, else its width.
        ldx     #0
        ldy     #V_W
        lda     (self),y
        cmp     #1
        bne     @across
        ldy     #V_H
        lda     (self),y
        .byte   $2C                     ; bit abs: skips the ldx
@across:
        ldx     #2
        stx     arrows_at
        sta     length
        sec
        sbc     #2
        sta     track
        ; fall through

; ------------------------------------------------------------------------
; Works out the thumb's cell: value * (track - 1) / highest, rounded;
; NO_THUMB when the highest is 0.
; ------------------------------------------------------------------------
place_thumb:
        lda     #NO_THUMB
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
        ldy     #SB_VALUE + FIELDS - 1
        ldx     #FIELDS - 1
@copy:
        lda     value,x
        sta     (self),y
        dey
        dex
        bpl     @copy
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

        lda     arrows_at
        beq     @vertical
        ldy     length                  ; across: its width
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
        ldy     arrows_at               ; the first arrow
        txa
        beq     @white
        iny                             ; the last: the track's cell
        sec                             ; track
        sbc     #1
        cmp     track
        beq     @white
        cmp     thumb
        bne     @track
        ldy     #4                      ; the thumb
@white:
        lda     shapes,y
        tay
        lda     #COLOR_WHITE
        bne     @colour                 ; always
@track:
        ldy     #CH_TRACK
        lda     #COLOR_LIGHTBLUE
@colour:
        bit     thumb
        bpl     @done
        lda     #COLOR_GREY             ; nothing to scroll
@done:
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
        jsr     load_fields             ; what the owner drew since may have
        jsr     step                    ; been another bar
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
        jsr     load_fields
        jsr     drag
        jsr     next_mouse
        bcc     @drag
        bcs     @up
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
        sec                             ; the track's cell
        sbc     #1
        cmp     track
        beq     @found
        ldx     #PART_THUMB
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
        lda     rel_y
        ldx     arrows_at
        beq     @along
        lda     rel_x
@along:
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
        cmp     #PART_THUMB
        beq     no_change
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
        beq     changed
@up:
        txa
        clc
        adc     value
        sta     value
        bcc     @clamp
        inc     value + 1
@clamp:
        jsr     clamp
        ; fall through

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
        beq     no_change
@new:
        jsr     store_fields
        jsr     place_thumb
        jsr     draw_view
        lda     #CM_SCROLLBAR_CHANGED
        jmp     message_owner
no_change:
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
