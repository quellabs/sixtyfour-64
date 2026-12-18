; Drawing (docs/plan.md, "Step 2"): views write rows of cells straight
; into screen RAM, as in Borland's Turbo Vision 1.0, with no screen buffer.
;
; A row is cut to the view, its owners, the part being drawn and the
; screen, and then against the views in front of it at every level: a
; cell a view in front covers is not written, and one only its shadow
; covers is written reversed in the shadow colour (docs/plan.md, "Drop
; shadows"). Instead of splitting the row recursively, as writeView does,
; the row's 40 columns get a mask: each view in front marks its columns
; hidden or shaded, and the row is written through the mask in one go.
;
; What does not change from row to row is worked out once, when paint
; calls a view's draw: where the view may write (clip), and the views in
; front that reach into that (the front list). So write_row only works
; inside a draw that paint called.
;
; So every cell is written only by the view that is frontmost there, and
; a part of the screen is drawn again by painting every view that touches
; it, in any order.

        .include "hw.inc"
        .include "charset.inc"
        .include "view.inc"
        .include "rect.inc"

        .export buf_code, buf_color, buf_at, buf_fill, buf_text
        .export write_row, view_origin, origin_x, origin_y
        .export view_area, area_rect, paint, paint_area, full_paint_area
        .export outline, invert_outline, row_low, row_high

        .importzp r0, r1, r2, r3, self, vector
        .import rect_intersect, rect_empty

SCREEN_COLUMNS  = 40
SCREEN_ROWS     = 25
COLOR_SHADOW    = COLOR_BLACK   ; the theme's shadow (docs/plan.md, "Colours")

SHADED          = %00000001     ; in mask: only a shadow covers the cell
HIDDEN          = %00000010     ; a view in front covers it
FRONT_MAX       = 24            ; views in front of one, at most

        .segment "BSS"

buf_code:   .res SCREEN_COLUMNS ; the draw buffer: screen codes,
buf_color:  .res SCREEN_COLUMNS ; and their colours
buf_at:     .res 1              ; where buf_fill and buf_text write next

paint_area: .res RECT_SIZE      ; the part being drawn
area_rect:  .res RECT_SIZE      ; view_area's result
clip:       .res RECT_SIZE      ; where write_row may write
vrect:      .res RECT_SIZE      ; a view's rectangle on the screen

origin_x:   .res 1              ; view_origin's result
origin_y:   .res 1
owner_x:    .res 1              ; the origin of the owner of the view at
owner_y:    .res 1              ; the level being cut against

write_x:    .res 1              ; write_row's arguments
write_y:    .res 1
write_n:    .res 1
row:        .res 1              ; the screen row being written
base:       .res 1              ; the screen column of buffer cell 0
base_high:  .res 1              ; its sign
lo:         .res 1              ; the columns written: lo to hi - 1
hi:         .res 1
mask:       .res SCREEN_COLUMNS ; SHADED and HIDDEN, by column

front_ax:   .res FRONT_MAX      ; the front list: views in front of the
front_ay:   .res FRONT_MAX      ; one being drawn, on the screen, that
front_bx:   .res FRONT_MAX      ; reach into its clip
front_by:   .res FRONT_MAX
front_sh:   .res FRONT_MAX      ; SF_SHADOW, or 0
front_count: .res 1
entry:      .res 1              ; build_mask's place in the list
sib_sh:     .res 1
reach_x:    .res 1              ; a view's right and bottom edge, with its
reach_y:    .res 1              ; shadow

sib_ax:     .res 1              ; a view in front, on the screen
sib_ay:     .res 1
sib_bx:     .res 1
sib_by:     .res 1
mark_a:     .res 1              ; mark_columns' arguments
mark_b:     .res 1
mark_bits:  .res 1

outline:    .res RECT_SIZE      ; invert_outline's rectangle
cell_x:     .res 1              ; invert_outline's place, and how many
cell_y:     .res 1              ; cells are left on the line
cell_n:     .res 1

fill_code:  .res 1              ; buf_fill's and buf_text's arguments
fill_color: .res 1
count:      .res 1
child:      .res 2              ; paint_views' view

        .segment "RODATA"

full_screen:
        .byte   0, 0, SCREEN_COLUMNS, SCREEN_ROWS

row_low:
        .repeat SCREEN_ROWS, r
        .byte   <(SCREEN + r * SCREEN_COLUMNS)
        .endrepeat
row_high:
        .repeat SCREEN_ROWS, r
        .byte   >(SCREEN + r * SCREEN_COLUMNS)
        .endrepeat

        .segment "CODE"

; ------------------------------------------------------------------------
; Makes the whole screen the part being drawn.
; ------------------------------------------------------------------------
full_paint_area:
        ldx     #RECT_SIZE - 1
@copy:
        lda     full_screen,x
        sta     paint_area,x
        dex
        bpl     @copy
        rts

; ------------------------------------------------------------------------
; Puts the same cell in the draw buffer several times, from buf_at on,
; and moves buf_at past them.
;
; @param A  the screen code
; @param X  its colour
; @param Y  how many
; ------------------------------------------------------------------------
buf_fill:
        sta     fill_code
        stx     fill_color
        cpy     #0
        beq     @done
        sty     count

        ldy     buf_at
@cell:
        lda     fill_code
        sta     buf_code,y
        lda     fill_color
        sta     buf_color,y
        iny
        dec     count
        bne     @cell
        sty     buf_at
@done:
        rts

; ------------------------------------------------------------------------
; Puts a text, ended by 0, in the draw buffer from buf_at on, and moves
; buf_at past it. The character set is indexed by ASCII (charset.inc).
;
; @param r0  the text
; @param A   bits put into every code: REVERSED, or 0
; @param X   the colour
; ------------------------------------------------------------------------
buf_text:
        sta     fill_code
        stx     fill_color
        ldx     buf_at
        ldy     #0
@char:
        lda     (r0),y
        beq     @done
        ora     fill_code
        sta     buf_code,x
        lda     fill_color
        sta     buf_color,x
        inx
        iny
        bne     @char
@done:
        stx     buf_at
        rts

; ------------------------------------------------------------------------
; Writes cells from the draw buffer, from its first on, into a row of
; self (TView::writeLine for one row). Only inside a draw that paint
; called. Changes r0 to r3.
;
; @param A  the first column, in self
; @param X  the row, in self
; @param Y  how many cells
; ------------------------------------------------------------------------
write_row:
        sta     write_x
        stx     write_y
        sty     write_n

        jsr     find_row
        bcs     @done
        jsr     find_columns
        bcs     @done

        jsr     build_mask
        jmp     put_cells
@done:
        rts

; ------------------------------------------------------------------------
; Sets row to the screen row being written; C set when clip leaves it out.
; ------------------------------------------------------------------------
find_row:
        lda     origin_y
        clc
        adc     write_y
        sta     row
        LESS_SIGNED clip + RECT_AY
        bmi     @out
        lda     row
        LESS_SIGNED clip + RECT_BY
        bpl     @out
        clc
        rts
@out:
        sec
        rts

; ------------------------------------------------------------------------
; Sets base to the screen column of buffer cell 0, and lo and hi to the
; columns clip leaves; C set when it leaves none.
; ------------------------------------------------------------------------
find_columns:
        lda     origin_x
        clc
        adc     write_x
        sta     base
        sta     lo
        LESS_SIGNED clip + RECT_AX
        bpl     @lo_done
        lda     clip + RECT_AX
        sta     lo
@lo_done:
        lda     base
        clc
        adc     write_n
        sta     hi
        LESS_SIGNED clip + RECT_BX
        bmi     @hi_done
        lda     clip + RECT_BX
        sta     hi
@hi_done:
        lda     lo
        LESS_SIGNED hi
        bpl     @none
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Cuts clip to self and each of its owners, all of which must be visible.
;
; @return C  set when one is not visible
; ------------------------------------------------------------------------
clip_to_owners:
        jsr     self_owner_origin

@view:
        ldy     #V_STATE
        lda     (r2),y
        and     #SF_VISIBLE
        beq     @hidden
        jsr     rect_of_r2
        lda     #<clip
        sta     r0
        lda     #>clip
        sta     r0+1
        lda     #<vrect
        sta     r1
        lda     #>vrect
        sta     r1+1
        jsr     rect_intersect

        jsr     up_a_level
        bcc     @view
        clc
        rts
@hidden:
        sec
        rts

; ------------------------------------------------------------------------
; Points r2 at self and sets owner_x and owner_y to the origin of self's
; owner, from origin_x and origin_y (view_origin's).
; ------------------------------------------------------------------------
self_owner_origin:
        lda     self
        sta     r2
        lda     self+1
        sta     r2+1
        ldy     #V_X
        lda     origin_x
        sec
        sbc     (r2),y
        sta     owner_x
        ldy     #V_Y
        lda     origin_y
        sec
        sbc     (r2),y
        sta     owner_y
        rts

; ------------------------------------------------------------------------
; Moves r2 up to its owner, and owner_x and owner_y to that owner's
; owner's origin.
;
; @return C  set when r2 had no owner (r2 is then 0)
; ------------------------------------------------------------------------
up_a_level:
        jsr     owner_of_r2
        lda     r2
        ora     r2+1
        beq     @top
        ldy     #V_X
        lda     owner_x
        sec
        sbc     (r2),y
        sta     owner_x
        ldy     #V_Y
        lda     owner_y
        sec
        sbc     (r2),y
        sta     owner_y
        clc
        rts
@top:
        sec
        rts

; ------------------------------------------------------------------------
; Points r2 at its owner.
; ------------------------------------------------------------------------
owner_of_r2:
        ldy     #V_OWNER
        lda     (r2),y
        tax
        iny
        lda     (r2),y
        sta     r2+1
        stx     r2
        rts

; ------------------------------------------------------------------------
; Sets vrect to (r2)'s rectangle on the screen, from its owner's origin
; in owner_x and owner_y.
; ------------------------------------------------------------------------
rect_of_r2:
        ldy     #V_X
        lda     (r2),y
        clc
        adc     owner_x
        sta     vrect + RECT_AX
        ldy     #V_W
        clc
        adc     (r2),y
        sta     vrect + RECT_BX

        ldy     #V_Y
        lda     (r2),y
        clc
        adc     owner_y
        sta     vrect + RECT_AY
        ldy     #V_H
        clc
        adc     (r2),y
        sta     vrect + RECT_BY
        rts

; ------------------------------------------------------------------------
; Sets origin_x and origin_y to self's top left on the screen: the sum of
; its origin and its owners'.
; ------------------------------------------------------------------------
view_origin:
        lda     self
        sta     r2
        lda     self+1
        sta     r2+1
        lda     #0
        sta     origin_x
        sta     origin_y

@view:
        lda     r2
        ora     r2+1
        beq     @done
        ldy     #V_X
        lda     (r2),y
        clc
        adc     origin_x
        sta     origin_x
        ldy     #V_Y
        lda     (r2),y
        clc
        adc     origin_y
        sta     origin_y
        jsr     owner_of_r2
        jmp     @view
@done:
        rts

; ------------------------------------------------------------------------
; Fills mask for columns lo to hi - 1 from the front list: HIDDEN where a
; view in front covers the row, SHADED where only a shadow does.
; ------------------------------------------------------------------------
build_mask:
        lda     #0
        ldx     lo
@clear:
        sta     mask,x
        inx
        cpx     hi
        bne     @clear

        ldx     #0
@entry:
        cpx     front_count
        beq     @done
        stx     entry
        lda     front_ax,x
        sta     sib_ax
        lda     front_ay,x
        sta     sib_ay
        lda     front_bx,x
        sta     sib_bx
        lda     front_by,x
        sta     sib_by
        lda     front_sh,x
        sta     sib_sh
        jsr     mark_view_in_front
        ldx     entry
        inx
        bne     @entry
@done:
        rts

; ------------------------------------------------------------------------
; Marks the columns of row that the view in sib_ covers: its body HIDDEN,
; its shadow SHADED. The shadow is a column right of it, from its second
; row on, and a row below it, from its second column on.
; ------------------------------------------------------------------------
mark_view_in_front:
        ; Above it, the row is clear of it.
        lda     row
        LESS_SIGNED sib_ay
        bmi     @done
        lda     row
        LESS_SIGNED sib_by
        bpl     @below

        ; A row of its body.
        lda     sib_ax
        ldx     sib_bx
        ldy     #HIDDEN
        jsr     mark_columns
        lda     sib_sh
        beq     @done
        lda     row
        cmp     sib_ay
        beq     @done
        lda     sib_bx
        tax
        inx
        ldy     #SHADED
        jmp     mark_columns

@below:
        ; The row just below it: its shadow's bottom row.
        lda     sib_sh
        beq     @done
        lda     row
        cmp     sib_by
        bne     @done
        ldx     sib_bx
        inx
        lda     sib_ax
        clc
        adc     #1
        ldy     #SHADED
        jmp     mark_columns
@done:
        rts

; ------------------------------------------------------------------------
; Sets clip to where self may write, and fills the front list. self_rect
; must have set origin_x and origin_y.
;
; @return C  set when self may write nowhere
; ------------------------------------------------------------------------
prepare_view:
        ; The part being drawn, cut to self and its owners, all visible.
        ldx     #RECT_SIZE - 1
@copy:
        lda     paint_area,x
        sta     clip,x
        dex
        bpl     @copy
        jsr     clip_to_owners
        bcs     @done
        lda     #<clip
        sta     r0
        lda     #>clip
        sta     r0+1
        jsr     rect_empty
        bcs     @done

        lda     #0
        sta     front_count
        jsr     self_owner_origin
@level:
        ; The views in front of r2, from the one just in front.
        ldy     #V_PREV
        lda     (r2),y
        sta     r3
        iny
        lda     (r2),y
        sta     r3+1
@in_front:
        lda     r3
        ora     r3+1
        beq     @up
        jsr     add_front
        ldy     #V_PREV
        lda     (r3),y
        tax
        iny
        lda     (r3),y
        sta     r3+1
        stx     r3
        jmp     @in_front

@up:
        jsr     up_a_level
        bcc     @level
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Puts the view (r3) on the front list if it is visible and it or its
; shadow reaches into clip. Past FRONT_MAX views, the rest are left out.
; ------------------------------------------------------------------------
add_front:
        ldy     #V_STATE
        lda     (r3),y
        and     #SF_VISIBLE
        beq     @done
        ldx     front_count
        cpx     #FRONT_MAX
        beq     @done

        ; Its rectangle on the screen, straight into the list.
        jsr     front_rect
        ldy     #V_STATE
        lda     (r3),y
        and     #SF_SHADOW
        sta     front_sh,x

        ; With its shadow, does it reach into clip?
        lda     front_bx,x
        sta     reach_x
        lda     front_by,x
        sta     reach_y
        lda     front_sh,x
        beq     @overlap
        inc     reach_x
        inc     reach_y
@overlap:
        lda     front_ax,x
        LESS_SIGNED clip + RECT_BX
        bpl     @done
        lda     front_ay,x
        LESS_SIGNED clip + RECT_BY
        bpl     @done
        lda     clip + RECT_AX
        LESS_SIGNED reach_x
        bpl     @done
        lda     clip + RECT_AY
        LESS_SIGNED reach_y
        bpl     @done
        inc     front_count
@done:
        rts

; ------------------------------------------------------------------------
; Sets entry X of the front list to the view (r3)'s rectangle on the
; screen, from its owner's origin in owner_x and owner_y. Keeps X.
; ------------------------------------------------------------------------
front_rect:
        ldy     #V_X
        lda     (r3),y
        clc
        adc     owner_x
        sta     front_ax,x
        ldy     #V_W
        clc
        adc     (r3),y
        sta     front_bx,x
        ldy     #V_Y
        lda     (r3),y
        clc
        adc     owner_y
        sta     front_ay,x
        ldy     #V_H
        clc
        adc     (r3),y
        sta     front_by,x
        rts

; ------------------------------------------------------------------------
; Sets bits in mask for columns A to X - 1, cut to lo and hi.
;
; @param A  the first column
; @param X  the column after the last
; @param Y  the bits
; ------------------------------------------------------------------------
mark_columns:
        sty     mark_bits
        sta     mark_a
        stx     mark_b

        lda     mark_a
        LESS_SIGNED lo
        bpl     @a_done
        lda     lo
        sta     mark_a
@a_done:
        lda     mark_b
        LESS_SIGNED hi
        bmi     @b_done
        lda     hi
        sta     mark_b
@b_done:
        lda     mark_a
        LESS_SIGNED mark_b
        bpl     @done

        ; HIDDEN wins over SHADED, so it is simply stored.
        ldx     mark_a
        lda     mark_bits
        cmp     #HIDDEN
        bne     @column
@hide:
        sta     mask,x
        inx
        cpx     mark_b
        bne     @hide
        rts
@column:
        lda     mask,x
        ora     mark_bits
        sta     mask,x
        inx
        cpx     mark_b
        bne     @column
@done:
        rts

; ------------------------------------------------------------------------
; Writes columns lo to hi - 1 of row from the draw buffer, through mask:
; HIDDEN cells are left, SHADED ones written reversed in the shadow colour.
; ------------------------------------------------------------------------
put_cells:
        ; r0 and r1: the row in screen RAM and in colour RAM.
        ldx     row
        lda     row_low,x
        sta     r0
        sta     r1
        lda     row_high,x
        sta     r0+1
        clc
        adc     #>(COLOR_RAM - SCREEN)
        sta     r1+1

        ; r2 and r3: the draw buffer, moved so that column Y reads its cell.
        ldx     #0
        lda     base
        bpl     @positive
        dex
@positive:
        stx     base_high
        lda     #<buf_code
        sec
        sbc     base
        sta     r2
        lda     #>buf_code
        sbc     base_high
        sta     r2+1
        lda     #<buf_color
        sec
        sbc     base
        sta     r3
        lda     #>buf_color
        sbc     base_high
        sta     r3+1

        ldy     lo
@cell:
        lda     mask,y
        beq     @plain
        and     #HIDDEN
        bne     @next
        lda     (r2),y
        ora     #REVERSED
        sta     (r0),y
        lda     #COLOR_SHADOW
        sta     (r1),y
        jmp     @next
@plain:
        lda     (r2),y
        sta     (r0),y
        lda     (r3),y
        sta     (r1),y
@next:
        iny
        cpy     hi
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Sets vrect to self's rectangle on the screen, and origin_x and origin_y
; to its top left.
; ------------------------------------------------------------------------
self_rect:
        jsr     view_origin
        lda     origin_x
        sta     vrect + RECT_AX
        ldy     #V_W
        clc
        adc     (self),y
        sta     vrect + RECT_BX
        lda     origin_y
        sta     vrect + RECT_AY
        ldy     #V_H
        clc
        adc     (self),y
        sta     vrect + RECT_BY
        rts

; ------------------------------------------------------------------------
; Sets area_rect to the cells self may change on the screen: its own and
; its shadow's.
; ------------------------------------------------------------------------
view_area:
        jsr     self_rect
        ldx     #RECT_SIZE - 1
@copy:
        lda     vrect,x
        sta     area_rect,x
        dex
        bpl     @copy

        ldy     #V_STATE
        lda     (self),y
        and     #SF_SHADOW
        beq     @done
        inc     area_rect + RECT_BX
        inc     area_rect + RECT_BY
@done:
        rts

; ------------------------------------------------------------------------
; Draws self, if it is visible and touches the part being drawn: a group
; by painting its views, any other view by its class's draw. Keeps self.
; ------------------------------------------------------------------------
paint:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_VISIBLE
        beq     @done

        ; Does it touch the part being drawn?
        jsr     self_rect
        lda     #<vrect
        sta     r0
        lda     #>vrect
        sta     r0+1
        lda     #<paint_area
        sta     r1
        lda     #>paint_area
        sta     r1+1
        jsr     rect_intersect
        jsr     rect_empty
        bcs     @done

        ldy     #V_OPTIONS
        lda     (self),y
        and     #OF_GROUP
        bne     paint_views

        ; Its class's draw, once where it may write is known.
        jsr     prepare_view
        bcs     @done
        ldy     #V_CLASS
        lda     (self),y
        sta     r0
        iny
        lda     (self),y
        sta     r0+1
        ldy     #CLASS_DRAW
        lda     (r0),y
        sta     vector
        iny
        lda     (r0),y
        sta     vector+1
        jmp     (vector)
@done:
        rts

; ------------------------------------------------------------------------
; Paints each view of the group self, and keeps self.
; ------------------------------------------------------------------------
paint_views:
        ldy     #G_FIRST
        lda     (self),y
        sta     child
        iny
        lda     (self),y
        sta     child+1

@view:
        lda     child
        ora     child+1
        beq     @done
        lda     self
        pha
        lda     self+1
        pha
        lda     child
        sta     self
        lda     child+1
        sta     self+1
        jsr     paint

        ; The next one is behind this one; then self is the group again.
        ldy     #V_NEXT
        lda     (self),y
        sta     child
        iny
        lda     (self),y
        sta     child+1
        pla
        sta     self+1
        pla
        sta     self
        jmp     @view
@done:
        rts

; ------------------------------------------------------------------------
; Reverses the cells along the edge of the rectangle outline, as far as
; they are on the screen: the outline a dragged window shows, as the Mac
; draws one in XOR (docs/plan.md, "Step 2"). Doing it again puts the
; cells back. The rectangle must be at least 2 by 2, or a cell would be
; reversed twice.
; ------------------------------------------------------------------------
invert_outline:
        ; The top and bottom lines.
        lda     outline + RECT_AY
        jsr     invert_line
        lda     outline + RECT_BY
        sec
        sbc     #1
        jsr     invert_line

        ; The sides, between them.
        lda     outline + RECT_AY
        sta     cell_y
        lda     outline + RECT_BY
        sec
        sbc     outline + RECT_AY
        sec
        sbc     #2
        beq     @done
        sta     cell_n
@side:
        inc     cell_y
        lda     outline + RECT_AX
        jsr     invert_at
        lda     outline + RECT_BX
        sec
        sbc     #1
        jsr     invert_at
        dec     cell_n
        bne     @side
@done:
        rts

; ------------------------------------------------------------------------
; Reverses a line of outline's width.
;
; @param A  its row
; ------------------------------------------------------------------------
invert_line:
        sta     cell_y
        lda     outline + RECT_AX
        sta     cell_x
        lda     outline + RECT_BX
        sec
        sbc     outline + RECT_AX
        sta     cell_n
@cell:
        lda     cell_x
        jsr     invert_at
        inc     cell_x
        dec     cell_n
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Reverses one cell in row cell_y, if it is on the screen.
;
; @param A  its column, signed
; ------------------------------------------------------------------------
invert_at:
        cmp     #SCREEN_COLUMNS         ; unsigned: below 0 is above 127
        bcs     @done
        tay
        ldx     cell_y
        cpx     #SCREEN_ROWS
        bcs     @done
        lda     row_low,x
        sta     r0
        lda     row_high,x
        sta     r0+1
        lda     (r0),y
        eor     #REVERSED
        sta     (r0),y
@done:
        rts
