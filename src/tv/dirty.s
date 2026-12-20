; The parts of the screen waiting to be redrawn: up to four rectangles. A
; new part joins a waiting one when the rectangle holding both has no
; more cells than the two apart (they overlap or share a side), or, when
; four are waiting, the one that wastes fewest cells.

        .include "rect.inc"
        .include "view.inc"

        .export mark_dirty, redraw, root_view, dirty, dirty_count

        .importzp r0, r1, self
        .import rect_intersect, rect_union, rect_empty, rect_area
        .import paint, paint_area, full_paint_area, full_screen

PARTS = 4

        .segment "BSS"

dirty:       .res PARTS * RECT_SIZE
dirty_count: .res 1
root_view:   .res 2             ; the view redraw paints: the root of all

new_part:    .res RECT_SIZE
joined:      .res RECT_SIZE     ; a waiting part and the new one together
part:        .res 1             ; a waiting part's offset in dirty
end_offset:  .res 1             ; the offset after the last
new_area:    .res 2
waste:       .res 2
best:        .res 1             ; the part that wastes least
best_waste:  .res 2

        .segment "CODE"

; ------------------------------------------------------------------------
; Points r0 at new_part.
; ------------------------------------------------------------------------
point_at_new_part:
        lda     #<new_part
        sta     r0
        lda     #>new_part
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; Points r0 and r1 at the waiting part at offset part.
; ------------------------------------------------------------------------
point_at_part:
        lda     #<dirty
        clc
        adc     part
        sta     r0
        sta     r1
        lda     #>dirty
        adc     #0
        sta     r0+1
        sta     r1+1
no_part:                                ; mark_dirty's way out
        rts

; ------------------------------------------------------------------------
; Asks for a part of the screen to be redrawn.
;
; @param r0  the part, in screen coordinates
; ------------------------------------------------------------------------
mark_dirty:
        ldy     #RECT_SIZE - 1
@copy:
        lda     (r0),y
        sta     new_part,y
        dey
        bpl     @copy

        ; Only what is on the screen.
        jsr     point_at_new_part
        lda     #<full_screen
        sta     r1
        lda     #>full_screen
        sta     r1+1
        jsr     rect_intersect
        jsr     rect_empty
        bcs     no_part

        ; Merge partners into the new part until none is left, then add
        ; it. A partner wastes no cells, else, when the list is full, it
        ; is the one that wastes fewest.
@partner:
        jsr     point_at_new_part
        jsr     rect_area
        sta     new_area
        stx     new_area+1
        lda     #$FF                    ; more than any waste
        sta     best_waste+1
        lda     dirty_count
        asl     a
        asl     a
        sta     end_offset

        lda     #0
@part:
        sta     part
        cmp     end_offset
        beq     @none

        ; waste: the area of the rectangle holding the part and the new
        ; one, less their two areas. Overlapping parts give less than 0.
        jsr     point_at_part           ; r0 and r1
        jsr     rect_area
        clc
        adc     new_area
        sta     waste
        txa
        adc     new_area+1
        sta     waste+1
        ldy     #RECT_SIZE - 1
@join:
        lda     new_part,y
        sta     joined,y
        dey
        bpl     @join
        lda     #<joined
        sta     r0
        lda     #>joined
        sta     r0+1
        jsr     rect_union              ; with the part, still in r1
        jsr     rect_area
        sec
        sbc     waste
        sta     waste
        txa
        sbc     waste+1
        sta     waste+1
        bmi     @merge
        ora     waste
        beq     @merge

        ; The best yet if its waste is less than best_waste.
        lda     waste
        cmp     best_waste
        lda     waste+1
        sbc     best_waste+1
        bcs     @next
        lda     part
        sta     best
        lda     waste
        sta     best_waste
        lda     waste+1
        sta     best_waste+1
@next:
        lda     part
        clc
        adc     #RECT_SIZE
        bne     @part                   ; always

@none:
        ; Kept apart while there is room.
        ldx     dirty_count
        cpx     #PARTS
        bcc     @append
        lda     best
        sta     part

@merge:
        ; Into the new part, and out of the list: the last part moves
        ; into its place.
        jsr     point_at_part
        jsr     point_at_new_part
        jsr     rect_union
        dec     dirty_count
        lda     dirty_count
        asl     a
        asl     a
        tax
        ldy     part
@move:
        lda     dirty,x
        sta     dirty,y
        inx
        iny
        cpx     end_offset
        bne     @move
        jmp     @partner

@append:
        ldx     end_offset
        ldy     #0
@store:
        lda     new_part,y
        sta     dirty,x
        inx
        iny
        cpy     #RECT_SIZE
        bne     @store
        inc     dirty_count
        rts

; ------------------------------------------------------------------------
; Redraws each waiting part by painting the root view into it, and
; empties the list. Keeps self.
; ------------------------------------------------------------------------
redraw:
        PUSH_SELF
        lda     #0
@part:
        sta     part
        tax
        lda     dirty_count
        asl     a
        asl     a
        cmp     part
        beq     @done

        ldy     #0
@copy:
        lda     dirty,x
        sta     paint_area,y
        inx
        iny
        cpy     #RECT_SIZE
        bne     @copy
        txa                             ; the next part's offset
        pha

        lda     root_view
        sta     self
        lda     root_view+1
        sta     self+1
        jsr     paint
        pla
        bne     @part                   ; always

@done:
        POP_SELF
        jsr     full_paint_area
        sta     dirty_count             ; A is 0
        rts
