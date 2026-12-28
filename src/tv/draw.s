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
        .include "overlay.inc"

        .export buf_fill, buf_text
        .import buf_code, buf_color, buf_at     ; shared.s
        .export write_row, view_origin, origin_x, origin_y, clip_of
        .export self_rect, vrect, paint, paint_area, full_paint_area
        .export flip_cell
        .export owner_x                 ; owner_y after it (window.s)
        .export full_screen
        .export outline, invert_outline, row_at

        .importzp r0, r1, r2, r3, self, vector
        .import rect_intersect, rect_empty, call_method
        .import overlay                 ; overlay.s

SCREEN_COLUMNS  = 40
SCREEN_ROWS     = 25
COLOR_SHADOW    = COLOR_BLACK
        .assert COLOR_SHADOW = 0, error, "put_cells counts on it"

SHADED          = %00000001     ; in mask: only a shadow covers the cell
HIDDEN          = %00000010     ; a view in front covers it
FRONT_MAX       = 24            ; views in front of one, at most

        ; The loops over the two axes step through V_X and V_Y, and
        ; V_W and V_H, two on, as through a rectangle's bytes.
        .assert V_Y = V_X + 1 && V_W = V_X + 2 && V_H = V_Y + 2, error
        .assert RECT_AY = RECT_AX + 1 && RECT_BX = RECT_AX + 2, error
        .assert RECT_BY = RECT_AY + 2, error

        .segment "BSS"

paint_area: .res RECT_SIZE      ; the part being drawn

        ; Scratch (overlay.inc).
        OVERLAY OV_DRAW
        OV      vrect, RECT_SIZE        ; a view's rectangle on the screen

        OV      origin_x, 1             ; view_origin's result
        OV      origin_y, 1
        OV      owner_x, 1              ; the origin of the current level's owner
        OV      owner_y, 1

        ; cut_span reaches these from clip by X: keep them in this order.
        OV      clip, RECT_SIZE         ; where write_row may write
        OV      lo, 1                   ; the columns written: lo to hi - 1
        OV      row, 1                  ; the screen row being written
        OV      hi, 1
        OV      row_end, 1              ; cut_span's other result for row
        OV      mark_a, 1               ; mark_columns' columns, cut
        OV      mark_bits, 1            ; and its bits
        OV      mark_b, 1

        OV      base, 1                 ; the screen column of buffer cell 0
        OV      mask, SCREEN_COLUMNS    ; SHADED and HIDDEN, by column

        OV      front_ax, FRONT_MAX     ; the front list: screen rectangles of the
        OV      front_ay, FRONT_MAX     ; views in front that reach into clip
        OV      front_bx, FRONT_MAX
        OV      front_by, FRONT_MAX
        OV      front_sh, FRONT_MAX     ; not 0 when it casts a shadow
        OV      front_count, 1
        OV      entry, 1                ; build_mask's place in the list

        OV      outline, RECT_SIZE      ; invert_outline's rectangle
        OV      cell_y, 1               ; invert_outline's row

        OV      fill_color, 1
        OV      count, 1
        OVERLAY_END OV_DIRTY

        .if lo - clip <> 4 || row - lo <> 1 || hi - lo <> 2
        .error "cut_span needs lo, row and hi 4, 5 and 6 bytes after clip"
        .endif
        .if row_end - row <> 2 || mark_a - lo <> 4 || mark_b - hi <> 4
        .error "cut_span needs row_end, mark_a and mark_b in their places"
        .endif

        .segment "RODATA"

full_screen:
        .byte   0, 0, SCREEN_COLUMNS, SCREEN_ROWS

        .segment "CODE"

; ------------------------------------------------------------------------
; Makes the whole screen the part being drawn.
;
; @return A  0 (full_screen's first byte)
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
; Gives, in a view's draw, the part of it being drawn (where write_row
; may write), in its own coordinates (TView::getClipRect): a draw may
; leave out what lies outside. Keeps X.
;
; @param r0  where to put the rectangle
; ------------------------------------------------------------------------
clip_of:
        .assert RECT_AX = 0 && RECT_AY = 1 && RECT_BX = 2 && RECT_BY = 3, error
        ldy     #RECT_BY
@corner:
        lda     clip,y                  ; a row,
        sec
        sbc     origin_y
        sta     (r0),y
        dey
        lda     clip,y                  ; then a column
        sec
        sbc     origin_x
        sta     (r0),y
        dey
        bpl     @corner
        rts

; ------------------------------------------------------------------------
; Puts copies of a cell in the draw buffer at buf_at, and moves buf_at on.
;
; @param A  the screen code
; @param X  its colour
; @param Y  how many
; @return A  the colour
; ------------------------------------------------------------------------
buf_fill:
        sty     count
        ldy     buf_at
        bpl     @next                   ; always: the buffer is short
@cell:
        sta     buf_code,y
        pha
        txa
        sta     buf_color,y
        pla
        iny
@next:
        dec     count
        bpl     @cell
        sty     buf_at
        txa
        rts

; ------------------------------------------------------------------------
; Puts a 0-ended text in the draw buffer at buf_at, and moves buf_at on.
; The character set is indexed by ASCII (charset.inc). A shifted letter
; ($C1 to $DA, in names other programs gave their files) shows as its
; capital: bit 7 of a character is left off.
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
        and     #$FF ^ REVERSED
@fill_code:
        ora     #0
        sta     buf_code,x
        lda     fill_color
        sta     buf_color,x
        inx
        iny
        bne     @char
@done:
        stx     buf_at

fill_code = @fill_code + 1              ; buf_fill's and buf_text's arguments

no_cells:                               ; write_row's way out
        rts

; ------------------------------------------------------------------------
; Writes cells from the start of the draw buffer into a row of self
; (TView::writeLine for one row). Only inside a draw that paint called.
; May change r0 to r3.
;
; @param A  the first column, in self
; @param X  the row, in self
; @param Y  how many cells
; ------------------------------------------------------------------------
write_row:
        ; base: the screen column of buffer cell 0; row: the screen row,
        ; if it is inside clip; lo and hi: the columns written, cut to clip.
        clc
        adc     origin_x
        sta     base
        tya
        clc
        adc     base
        sta     hi                      ; uncut, until cut_span below
        txa
        clc
        adc     origin_y
        tay
        iny
        ldx     #row - lo
        jsr     cut_span
        bpl     no_cells
        lda     base
        ldy     hi
        ldx     #0
        jsr     cut_span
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
        ldx     row
        lda     #0
        jsr     row_at

        ; Screen column Y reads buffer cell X, Y less base.
        ldy     lo
        tya
        sec
        sbc     base
        tax
@cell:
        lda     mask,y
        beq     @plain
        and     #HIDDEN
        bne     @next
        lda     buf_code,x
        ora     #REVERSED
        sta     (r0),y
        lda     #COLOR_SHADOW
        sta     (r1),y
        beq     @next                   ; always: COLOR_SHADOW is 0
@plain:
        lda     buf_code,x
        sta     (r0),y
        lda     buf_color,x
        sta     (r1),y
@next:
        inx
        iny
        cpy     hi
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Points r0 and r1 at a cell in screen and colour RAM. Its row times 40 is
; worked out: 5 times, then 8 times, SCREEN's high byte with it in r0's.
; aim does so for column 0, unless the row is not on the screen. Keeps X
; and Y.
;
; @param A  the column (row_at)
; @param X  the row
; @return C  set when the row is not on the screen (aim)
; ------------------------------------------------------------------------
aim:
        cpx     #SCREEN_ROWS            ; unsigned: below 0 is above 127
        bcs     aimed
        lda     #0
row_at:
        .assert <SCREEN = 0 && (>SCREEN) & 7 = 0, error, "row_at's r0"
        sta     r1
        lda     #>SCREEN / 8
        sta     r0+1
        stx     r0
        txa
        asl     a
        asl     a
        adc     r0                      ; no carry so far
        asl     a
        rol     r0+1
        asl     a
        rol     r0+1
        asl     a
        rol     r0+1                    ; leaves C clear
        adc     r1
        sta     r0
        sta     r1
        lda     r0+1
        adc     #0
        sta     r0+1
        adc     #>(COLOR_RAM - SCREEN)
        sta     r1+1
aimed:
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
        ldy     front_ay,x              ; the shadow's column, if not the
        cpy     row                     ; top row
        beq     @done
        lda     front_bx,x
        bcc     @shadow                 ; always: row is below the top
@done:
        rts

@below:
        ; Only the row just below it has shadow.
        lda     front_sh,x
        beq     @done
        lda     row
        cmp     front_by,x
        bne     @done
        ldy     front_ax,x
        iny
        tya
@shadow:
        ; From column A to the shadow's column.
        ldy     front_bx,x
        iny
        ldx     #SHADED
        ; fall through

; ------------------------------------------------------------------------
; Sets bits in mask for columns A to Y - 1, cut to lo and hi. A column
; with HIDDEN is left whatever else it has, so ORing is enough.
;
; @param A  the first column
; @param Y  the column after the last
; @param X  the bits
; ------------------------------------------------------------------------
mark_columns:
        stx     mark_bits
        ldx     #mark_a - lo
        jsr     cut_span
        bpl     @done
        ldx     mark_a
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
; Cuts the span A to Y - 1 (signed) to the one at clip + X and clip + X
; + 2, and stores it at lo + X and lo + X + 2. So X 0 cuts columns to
; clip's into lo and hi; X 1 a row to clip's rows, into row (kept when it
; is inside) and row_end; X 4 columns to lo and hi, into mark_a and
; mark_b.
;
; @param X  which: 0, 1 or 4
; @return N  set when something is left
; ------------------------------------------------------------------------
cut_span:
        sta     lo,x
        tya
        sta     hi,x
        LESS_SIGNED {clip + RECT_BX,x}
        bmi     @end_done
        lda     clip + RECT_BX,x
        sta     hi,x
@end_done:
        lda     lo,x
        LESS_SIGNED {clip + RECT_AX,x}
        bpl     @start_done
        lda     clip + RECT_AX,x
        sta     lo,x
@start_done:
        lda     lo,x
        LESS_SIGNED {hi,x}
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
        ldx     #1
@copy:
        lda     origin_x,x
        sta     owner_x,x
        dex
        bpl     @copy
        ; fall through

; ------------------------------------------------------------------------
; Takes (r2)'s place from owner_x and owner_y, giving its owner's origin.
; Keeps X.
;
; @return C  set
; ------------------------------------------------------------------------
less_r2:
        ldy     #V_X
@axis:
        lda     owner_x - V_X,y
        sec
        sbc     (r2),y
        sta     owner_x - V_X,y
        iny
        cpy     #V_Y + 1
        bne     @axis                   ; leaves C set
        rts

; ------------------------------------------------------------------------
; Moves r2 up to its owner, and owner_x and owner_y to the new r2's
; owner's origin.
;
; @return C  clear when r2 had no owner (r2 is then 0)
; ------------------------------------------------------------------------
up_a_level:
        jsr     owner_of_r2
        bne     less_r2
        clc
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
        lda     (r2),y                  ; 0 only for none: no view is in
        sta     r2+1                    ; page 0
        stx     r2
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
@axis:
        lda     (r2),y
        clc
        adc     origin_x - V_X,y
        sta     origin_x - V_X,y
        iny
        cpy     #V_Y + 1
        bne     @axis
        jsr     owner_of_r2
        bne     @view
        rts

; ------------------------------------------------------------------------
; Sets vrect to self's rectangle on the screen, and origin_x and origin_y
; to its top left. Leaves r2 at self, and owner_x and owner_y at its
; owner's origin.
; ------------------------------------------------------------------------
self_rect:
        jsr     view_origin
        jsr     self_owner_origin
        ; fall through

; ------------------------------------------------------------------------
; Sets vrect to (r2)'s rectangle on the screen, from its owner's origin
; in owner_x and owner_y. Keeps X.
; ------------------------------------------------------------------------
rect_of_r2:
        ldy     #V_X
@axis:
        lda     (r2),y
        clc
        adc     owner_x - V_X,y
        sta     vrect + RECT_AX - V_X,y
        iny
        iny
        clc
        adc     (r2),y                  ; the width, then the height
        sta     vrect + RECT_BX - V_W,y
        dey
        cpy     #V_W
        bne     @axis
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
        beq     @done                   ; no view is in page 0
        sta     self+1
        stx     self
        jsr     paint
        ldy     #V_NEXT
        bpl     @view                   ; always
@done:
        POP_SELF
paint_done:
        rts

; ------------------------------------------------------------------------
; Draws self, if it is visible and touches the part being drawn: a group
; by painting its views, any other view by its class's draw. Keeps self.
;
; Before the draw it sets clip to where self may write: the part being
; drawn, cut to self and each of its owners, all of which must be
; visible. And it fills the front list. A view that one in front hides
; in all of clip is not drawn: a window behind another costs the part
; being drawn no row.
; ------------------------------------------------------------------------
paint:
        ldy     #V_STATE
        lda     (self),y
        and     #SF_VISIBLE
        beq     paint_done

        ; clip: the part being drawn, cut to self.
        jsr     self_rect               ; r2 at self, owner_x and owner_y
        ldx     #RECT_SIZE - 1
@copy:
        lda     paint_area,x
        sta     clip,x
        dex
        bpl     @copy
        lda     #<clip
        sta     r0
        lda     #>clip
        sta     r0+1
        lda     #<vrect
        sta     r1
        lda     #>vrect
        sta     r1+1
        jsr     rect_intersect          ; keeps r0 and r1
        jsr     rect_empty
        bcs     paint_done

        ldy     #V_OPTIONS
        lda     (self),y
        bmi     paint_views             ; OF_GROUP
        bpl     @up                     ; always

        ; Cut to each owner.
@owner:
        ldy     #V_STATE
        lda     (r2),y
        and     #SF_VISIBLE
        beq     paint_done
        jsr     rect_of_r2
        jsr     rect_intersect
@up:
        jsr     up_a_level
        bcs     @owner
        jsr     rect_empty              ; r0 at clip
        bcs     paint_done

        ; The front list: the views in front of self and of each owner.
        ; From here r0 is at vrect and r1 at clip.
        ldx     #1
@swap:
        lda     r0,x
        ldy     r1,x
        sta     r1,x
        sty     r0,x
        dex
        bpl     @swap
        inx
        stx     front_count
        jsr     self_owner_origin
@in_front:
        ; r2 to the view in front of it, if there is one.
        ldy     #V_PREV + 1
        lda     (r2),y
        beq     @up_level               ; no view is in page 0
        tax
        dey
        lda     (r2),y
        sta     r2
        stx     r2+1

        ; It goes on the list if it is visible, there is room, and it,
        ; with its shadow, reaches into clip. Views past FRONT_MAX are
        ; left out.
        ldy     #V_STATE
        lda     (r2),y
        lsr     a                       ; SF_VISIBLE
        bcc     @in_front
        ldx     front_count
        cpx     #FRONT_MAX
        beq     @in_front
        and     #SF_SHADOW >> 1
        sta     front_sh,x
        jsr     rect_of_r2              ; keeps X
        lda     vrect + RECT_AX
        sta     front_ax,x
        lda     vrect + RECT_AY
        sta     front_ay,x
        lda     vrect + RECT_BX
        sta     front_bx,x
        lda     vrect + RECT_BY
        sta     front_by,x
        lda     front_sh,x
        beq     @reach
        inc     vrect + RECT_BX
        inc     vrect + RECT_BY
@reach:
        jsr     rect_intersect
        jsr     rect_empty
        bcs     @in_front

        ; One whose body covers all of clip hides self there: every cell
        ; would be left, so self is not drawn at all. Cut to clip, its
        ; rectangle (with the shadow's place) is then clip itself, and
        ; clip ends before the shadow's column and row.
        ldy     #RECT_SIZE - 1
@same:
        lda     vrect,y
        cmp     clip,y
        bne     @listed
        dey
        bpl     @same
        ldx     front_count
        lda     front_bx,x              ; neither is below 0 here
        cmp     clip + RECT_BX
        bcc     @listed
        lda     front_by,x
        cmp     clip + RECT_BY
        bcc     @listed
        rts
@listed:
        inc     front_count
        bne     @in_front               ; always

@up_level:
        ; r2 is the frontmost at its level, with the same owner.
        jsr     up_a_level
        bcs     @in_front

flip_test:
        lda     #0                      ; not 0 while flip_cell paints
        bne     flip
        ldy     #CLASS_DRAW
        jmp     call_method

; ------------------------------------------------------------------------
; paint's end for flip_cell: the cell at clip's top left, which self may
; write, is reversed on the screen, through the mask as any cell written:
; where a view in front covers it, it is left, and under a shadow it
; stays as the shadow shows it.
; ------------------------------------------------------------------------
flip:
        ldx     clip + RECT_AY
        stx     row
        lda     #0
        jsr     row_at
        ldy     clip + RECT_AX
        sty     lo
        sty     base
        lda     (r0),y
        eor     #REVERSED
        sta     buf_code
        lda     (r1),y
        sta     buf_color
        iny
        sty     hi
        jmp     build_mask

; ------------------------------------------------------------------------
; Reverses a cell of self on the screen, unless self is not visible there
; or a view in front covers the cell: the blinking cursor's (program.s),
; which so costs no draw. Changes r0 to r2. Keeps self.
;
; @param X  the column, in self
; @param Y  the row
; ------------------------------------------------------------------------
flip_cell:
        .assert RECT_AX = 0 && RECT_AY = 1 && RECT_BX = 2 && RECT_BY = 3, error
        .if origin_y - origin_x <> 1
        .error "flip_cell needs origin_y after origin_x"
        .endif
        stx     paint_area + RECT_AX
        sty     paint_area + RECT_AY
        jsr     view_origin
        ldx     #1
@axis:
        lda     paint_area,x            ; on the screen: the cell,
        clc
        adc     origin_x,x
        sta     paint_area,x
        clc
        adc     #1
        sta     paint_area + RECT_BX,x  ; and the corner past it
        dex
        bpl     @axis
        inc     flip_test + 1
        jsr     paint
        dec     flip_test + 1
        jmp     full_paint_area

; ------------------------------------------------------------------------
; Reverses the on-screen cells along the edge of outline, as the Mac's XOR
; drag outline; doing it again puts them back. The rectangle must be at
; least 2 by 2, or a cell would be reversed twice.
;
; @return Z  set
; ------------------------------------------------------------------------
invert_outline:
        ldx     outline + RECT_AY
        jsr     invert_line
        ldx     outline + RECT_BY
        dex
        jsr     invert_line             ; leaves cell_y at the bottom line

        ; The sides, between the bottom and top lines, going up.
@side:
        dec     cell_y
        ldx     cell_y
        cpx     outline + RECT_AY
        beq     @done
        jsr     aim
        bcs     @side
        ldy     outline + RECT_AX
        jsr     invert_at
        ldy     outline + RECT_BX
        dey
        jsr     invert_at
        jmp     @side
@done:
        rts

; ------------------------------------------------------------------------
; Reverses a line of outline's width.
;
; @param X  its row
; ------------------------------------------------------------------------
invert_line:
        stx     cell_y
        jsr     aim
        bcs     @done
        ldy     outline + RECT_AX
@cell:
        jsr     invert_at
        iny
        cpy     outline + RECT_BX
        bne     @cell
@done:
        rts

; ------------------------------------------------------------------------
; Reverses one cell of the row r0 points at, if its column is on the
; screen. Keeps Y.
;
; @param Y  its column, signed
; ------------------------------------------------------------------------
invert_at:
        cpy     #SCREEN_COLUMNS         ; unsigned: below 0 is above 127
        bcs     @done
        lda     (r0),y
        eor     #REVERSED
        sta     (r0),y
@done:
        rts
