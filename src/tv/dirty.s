; The parts of the screen waiting to be drawn again (docs/plan.md, "Step
; 2"), as in the C port (tv_mark_dirty): up to four rectangles. A new part
; goes together with a waiting one when the rectangle holding both has no
; more cells than the two apart (they overlap, or touch along a side), or,
; when four are waiting, with the one that wastes fewest cells.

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
best:        .res 1             ; the part that wastes least, or $FF
best_waste:  .res 2
part_area:   .res 2             ; the waiting part's cells

        .segment "CODE"

; ------------------------------------------------------------------------
; Asks for a part of the screen to be drawn again.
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
        bcs     @done

        ; Take each partner out of the list into the new part, until it
        ; has none; then it goes in.
@partner:
        jsr     merge_partner
        cmp     #$FF
        beq     @append
        sta     part
        jsr     point_at_new_part
        jsr     point_r1_at_part
        jsr     rect_union
        jsr     remove_part
        jmp     @partner

@append:
        lda     dirty_count
        asl     a
        asl     a
        tax
        ldy     #0
@store:
        lda     new_part,y
        sta     dirty,x
        inx
        iny
        cpy     #RECT_SIZE
        bne     @store
        inc     dirty_count
@done:
        rts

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
; Points r1 at the waiting part at offset part.
; ------------------------------------------------------------------------
point_r1_at_part:
        lda     #<dirty
        clc
        adc     part
        sta     r1
        lda     #>dirty
        adc     #0
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Takes the part at offset part out of the list: the last one moves into
; its place.
; ------------------------------------------------------------------------
remove_part:
        dec     dirty_count
        lda     dirty_count
        asl     a
        asl     a
        tax
        ldy     part
        lda     #RECT_SIZE
        sta     joined                  ; as a counter
@move:
        lda     dirty,x
        sta     dirty,y
        inx
        iny
        dec     joined
        bne     @move
        rts

; ------------------------------------------------------------------------
; Finds the waiting part the new one goes together with: one where that
; wastes no cells, else, when no more fit apart, the one that wastes
; fewest (merge_partner in the C port).
;
; @return A  its offset in dirty, or $FF to keep the new part apart
; ------------------------------------------------------------------------
merge_partner:
        jsr     point_at_new_part
        jsr     rect_area
        sta     new_area
        stx     new_area+1
        lda     #$FF
        sta     best
        lda     dirty_count
        asl     a
        asl     a
        sta     end_offset

        lda     #0
        sta     part
@part:
        lda     part
        cmp     end_offset
        beq     @none
        jsr     waste_with_part
        lda     waste+1
        bmi     @take
        ora     waste
        beq     @take
        jsr     keep_if_best
        lda     part
        clc
        adc     #RECT_SIZE
        sta     part
        jmp     @part

@take:
        lda     part
        rts
@none:
        lda     dirty_count
        cmp     #PARTS
        bcc     @apart
        lda     best
        rts
@apart:
        lda     #$FF
        rts

; ------------------------------------------------------------------------
; Sets waste to the cells drawing the part at offset part and the new
; one together draws that drawing them apart would not: the rectangle
; holding both, less the two. Overlapping parts come to less than 0.
; ------------------------------------------------------------------------
waste_with_part:
        ldx     part
        ldy     #0
@copy:
        lda     dirty,x
        sta     joined,y
        inx
        iny
        cpy     #RECT_SIZE
        bne     @copy

        lda     #<joined
        sta     r0
        lda     #>joined
        sta     r0+1
        lda     #<new_part
        sta     r1
        lda     #>new_part
        sta     r1+1
        jsr     rect_union
        jsr     rect_area
        sec
        sbc     new_area
        sta     waste
        txa
        sbc     new_area+1
        sta     waste+1

        jsr     point_r1_at_part
        lda     r1
        sta     r0
        lda     r1+1
        sta     r0+1
        jsr     rect_area
        sta     part_area
        stx     part_area+1
        lda     waste
        sec
        sbc     part_area
        sta     waste
        lda     waste+1
        sbc     part_area+1
        sta     waste+1
        rts

; ------------------------------------------------------------------------
; Makes the part at offset part the best one if its waste is the least
; so far.
; ------------------------------------------------------------------------
keep_if_best:
        lda     best
        cmp     #$FF
        beq     @take
        lda     waste+1
        cmp     best_waste+1
        bcc     @take
        bne     @done
        lda     waste
        cmp     best_waste
        bcs     @done
@take:
        lda     part
        sta     best
        lda     waste
        sta     best_waste
        lda     waste+1
        sta     best_waste+1
@done:
        rts

; ------------------------------------------------------------------------
; Draws each waiting part again, by painting the root view into it, and
; empties the list. Keeps self.
; ------------------------------------------------------------------------
redraw:
        PUSH_SELF
        lda     #0
        sta     part
@part:
        lda     dirty_count
        asl     a
        asl     a
        cmp     part
        beq     @done

        ldx     part
        ldy     #0
@copy:
        lda     dirty,x
        sta     paint_area,y
        inx
        iny
        cpy     #RECT_SIZE
        bne     @copy

        lda     root_view
        sta     self
        lda     root_view+1
        sta     self+1
        jsr     paint

        lda     part
        clc
        adc     #RECT_SIZE
        sta     part
        jmp     @part

@done:
        lda     #0
        sta     dirty_count
        jsr     full_paint_area
        POP_SELF
        rts
