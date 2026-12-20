; Drawing: views write rows of cells straight into screen RAM, as in
; Turbo Vision 1.0, with no screen buffer.
;
; A row is cut to the view, its owners, the part being drawn and the
; screen. Instead of splitting it recursively, as writeView does, each
; view in front marks its columns in a 40-column mask as hidden, or as
; shaded where only its shadow covers them (written reversed in the
; shadow colour), and the row is written through the mask in one go.
;
; Where the view may write (clip) and the views in front that reach into
; it (the front list) are worked out once, when paint calls the view's
; draw, so write_row only works inside such a draw. As every cell is
; written only by its frontmost view, an area is redrawn by painting
; every view that touches it, in any order.

        .include "hw.inc"
        .include "charset.inc"
        .include "view.inc"
        .include "rect.inc"

        .export buf_fill, buf_text
        .import buf_code, buf_color, buf_at     ; shared.s
        .export write_row, view_origin, origin_x, origin_y
        .export self_rect, vrect, paint, paint_area, full_paint_area
        .export full_screen
        .export outline, invert_outline, row_low, row_high

        .importzp r0, r1, r2, r3, self, vector
        .import rect_intersect, rect_empty, call_method

SCREEN_COLUMNS  = 40
SCREEN_ROWS     = 25
COLOR_SHADOW    = COLOR_BLACK
        .assert COLOR_SHADOW = 0, error, "put_cells counts on it"

SHADED          = %00000001     ; in mask: only a shadow covers the cell
HIDDEN          = %00000010     ; a view in front covers it
FRONT_MAX       = 24            ; views in front of one, at most

        .segment "BSS"


paint_area: .res RECT_SIZE      ; the part being drawn
clip:       .res RECT_SIZE      ; where write_row may write
vrect:      .res RECT_SIZE      ; a view's rectangle on the screen

origin_x:   .res 1              ; view_origin's result
origin_y:   .res 1
owner_x:    .res 1              ; the origin of the current level's owner
owner_y:    .res 1

row:        .res 1              ; the screen row being written
base:       .res 1              ; the screen column of buffer cell 0
base_high:  .res 1              ; its sign
lo:         .res 1              ; the columns written: lo to hi - 1
hi:         .res 1
mask:       .res SCREEN_COLUMNS ; SHADED and HIDDEN, by column

front_ax:   .res FRONT_MAX      ; the front list: screen rectangles of the
front_ay:   .res FRONT_MAX      ; views in front that reach into clip
front_bx:   .res FRONT_MAX
front_by:   .res FRONT_MAX
front_sh:   .res FRONT_MAX      ; SF_SHADOW, or 0
front_count: .res 1
entry:      .res 1              ; build_mask's place in the list
reach_x:    .res 1              ; a view's right and bottom edges, with
reach_y:    .res 1              ; its shadow

mark_a:     .res 1              ; mark_columns' arguments
mark_b:     .res 1
mark_bits:  .res 1

outline:    .res RECT_SIZE      ; invert_outline's rectangle
cell_x:     .res 1              ; invert_outline's place, and cells left
cell_y:     .res 1
cell_n:     .res 1

fill_code:  .res 1              ; buf_fill's and buf_text's arguments
fill_color: .res 1
count:      .res 1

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
; Puts copies of a cell in the draw buffer at buf_at, and moves buf_at on.
;
; @param A  the screen code
; @param X  its colour
; @param Y  how many
; ------------------------------------------------------------------------
buf_fill:
        cpy     #0
        beq     @done
        sty     count

        ldy     buf_at
@cell:
        sta     buf_code,y
        pha
        txa
        sta     buf_color,y
        pla
        iny
        dec     count
        bne     @cell
        sty     buf_at
        txa                             ; A the colour, as it always was
@done:
        rts

; ------------------------------------------------------------------------
; Puts a 0-ended text in the draw buffer at buf_at, and moves buf_at on.
; The character set is indexed by ASCII (charset.inc).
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
no_cells:                               ; write_row's way out
        rts

; ------------------------------------------------------------------------
; Writes cells from the start of the draw buffer into a row of self
; (TView::writeLine for one row). Only inside a draw that paint called.
; Changes r0 to r3.
;
; @param A  the first column, in self
; @param X  the row, in self
; @param Y  how many cells
; ------------------------------------------------------------------------
write_row:
        ; base: the screen column of buffer cell 0; lo and hi: the columns
        ; written, cut to clip below; row: the screen row.
        clc
        adc     origin_x
        sta     base
        sta     lo
        tya
        clc
        adc     base
        sta     hi
        txa
        clc
        adc     origin_y
        sta     row

        LESS_SIGNED clip + RECT_AY
        bmi     no_cells
        lda     row
        LESS_SIGNED clip + RECT_BY
        bpl     no_cells

        lda     lo
        LESS_SIGNED clip + RECT_AX
        bpl     @lo_done
        lda     clip + RECT_AX
        sta     lo
@lo_done:
        lda     hi
        LESS_SIGNED clip + RECT_BX
        bmi     @hi_done
        lda     clip + RECT_BX
        sta     hi
@hi_done:
        lda     lo
        LESS_SIGNED hi
        bpl     no_cells
        ; fall through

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

        ; From the back of the list: the order does not matter.
        ldx     front_count
@entry:
        dex
        bmi     @done
        stx     entry
        jsr     mark_view_in_front
        ldx     entry
        bpl     @entry                  ; always: at most FRONT_MAX
@done:
        ; fall through

; ------------------------------------------------------------------------
; Writes columns lo to hi - 1 of row from the draw buffer, through mask:
; HIDDEN cells are left, SHADED ones written reversed in the shadow colour.
; ------------------------------------------------------------------------
put_cells:
        ; r0 and r1: the row in screen and colour RAM.
        ldx     row
        lda     row_low,x
        sta     r0
        sta     r1
        lda     row_high,x
        sta     r0+1
        clc
        adc     #>(COLOR_RAM - SCREEN)
        sta     r1+1

        ; r2 and r3: the draw buffer less base, so screen column Y reads
        ; its cell.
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
        lda     r2
        clc
        adc     #<(buf_color - buf_code)
        sta     r3
        lda     r2+1
        adc     #>(buf_color - buf_code)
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
        beq     @next                   ; always: COLOR_SHADOW is 0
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
; Cuts clip to self and each of its owners, all of which must be visible.
;
; Leaves r0 pointing at clip.
;
; @return C  set when one is not visible
; ------------------------------------------------------------------------
clip_to_owners:
        lda     #<clip
        sta     r0
        lda     #>clip
        sta     r0+1
        lda     #<vrect
        sta     r1
        lda     #>vrect
        sta     r1+1
        jsr     self_owner_origin

@view:
        ldy     #V_STATE
        lda     (r2),y
        and     #SF_VISIBLE
        beq     @hidden
        jsr     rect_of_r2
        jsr     rect_intersect          ; keeps r0 and r1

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
        lda     origin_x
        sta     owner_x
        lda     origin_y
        sta     owner_y
        ; fall through

; ------------------------------------------------------------------------
; Takes (r2)'s place from owner_x and owner_y, giving its owner's origin.
;
; @return C  clear
; ------------------------------------------------------------------------
less_r2:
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

; ------------------------------------------------------------------------
; Moves r2 up to its owner, and owner_x and owner_y to the new r2's
; owner's origin.
;
; @return C  set when r2 had no owner (r2 is then 0)
; ------------------------------------------------------------------------
up_a_level:
        jsr     owner_of_r2
        bne     less_r2
        sec
        rts

; ------------------------------------------------------------------------
; Points r2 at its owner.
;
; @return Z  set when it has none
; ------------------------------------------------------------------------
owner_of_r2:
        ldy     #V_OWNER
        lda     (r2),y
        tax
        iny
        lda     (r2),y
        sta     r2+1
        stx     r2
        ora     r2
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
; Sets origin_x and origin_y to self's top left on the screen.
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
        bne     @view
        rts

; ------------------------------------------------------------------------
; Marks the columns of row that entry X of the front list covers: its body
; HIDDEN, its shadow SHADED. The shadow is a column right of it, from its
; second row on, and a row below it, from its second column on.
; ------------------------------------------------------------------------
mark_view_in_front:
        lda     row
        LESS_SIGNED {front_ay,x}
        bmi     @done
        lda     row
        LESS_SIGNED {front_by,x}
        bpl     @below

        lda     front_ax,x
        ldy     front_bx,x
        ldx     #HIDDEN
        jsr     mark_columns
        ldx     entry
        lda     front_sh,x
        beq     @done
        lda     row
        cmp     front_ay,x
        beq     @done
        lda     front_bx,x
        tay
        iny
        ldx     #SHADED
        jmp     mark_columns

@below:
        ; Only the row just below it has shadow.
        lda     front_sh,x
        beq     @done
        lda     row
        cmp     front_by,x
        bne     @done
        ldy     front_bx,x
        iny
        lda     front_ax,x
        clc
        adc     #1
        ldx     #SHADED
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
        ; The part being drawn, cut to self and its owners.
        ldx     #RECT_SIZE - 1
@copy:
        lda     paint_area,x
        sta     clip,x
        dex
        bpl     @copy
        jsr     clip_to_owners
        bcs     @done
        jsr     rect_empty              ; r0 at clip
        bcs     @done

        lda     #0
        sta     front_count
        jsr     self_owner_origin
@level:
        ; The views in front of r2 at this level.
        lda     r2
        sta     r3
        lda     r2+1
        sta     r3+1
@in_front:
        ldy     #V_PREV
        lda     (r3),y
        tax
        iny
        lda     (r3),y
        sta     r3+1
        stx     r3
        ora     r3
        beq     @up
        jsr     add_front
        jmp     @in_front

@up:
        jsr     up_a_level
        bcc     @level
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Puts the view (r3) on the front list if it is visible and it or its
; shadow reaches into clip. Views past FRONT_MAX are left out.
; ------------------------------------------------------------------------
add_front:
        ldy     #V_STATE
        lda     (r3),y
        and     #SF_VISIBLE
        beq     @done
        ldx     front_count
        cpx     #FRONT_MAX
        beq     @done

        jsr     front_rect

        ; Counted only if it, with its shadow, reaches into clip.
        lda     front_bx,x
        sta     reach_x
        lda     front_by,x
        sta     reach_y
        ldy     #V_STATE
        lda     (r3),y
        and     #SF_SHADOW
        sta     front_sh,x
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
; @param Y  the column after the last
; @param X  the bits
; ------------------------------------------------------------------------
mark_columns:
        stx     mark_bits
        sta     mark_a
        sty     mark_b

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

        ; HIDDEN wins over SHADED, so it is stored, not ORed.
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
; Draws self, if it is visible and touches the part being drawn: a group
; by painting its views, any other view by its class's draw. Keeps self.
; ------------------------------------------------------------------------
paint:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_VISIBLE
        beq     @done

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

        jsr     prepare_view
        bcs     @done
        ldy     #CLASS_DRAW
        jmp     call_method
@done:
        rts

; ------------------------------------------------------------------------
; Paints each view of the group self. Keeps self.
; ------------------------------------------------------------------------
paint_views:
        PUSH_SELF
        ldy     #G_FIRST
@view:
        ; self to the view at offset Y, which paint keeps.
        lda     (self),y
        tax
        iny
        lda     (self),y
        sta     self+1
        stx     self
        ora     self
        beq     @done
        jsr     paint
        ldy     #V_NEXT
        bpl     @view                   ; always
@done:
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Reverses the on-screen cells along the edge of outline, as the Mac's XOR
; drag outline; doing it again puts them back. The rectangle must be at
; least 2 by 2, or a cell would be reversed twice.
; ------------------------------------------------------------------------
invert_outline:
        lda     outline + RECT_AY
        jsr     invert_line
        lda     outline + RECT_BY
        sec
        sbc     #1
        jsr     invert_line

        ; The sides, between the top and bottom lines.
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
