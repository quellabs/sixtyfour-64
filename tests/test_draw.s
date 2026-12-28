; Unit test of drawing (src/tv/draw.s, src/tv/rect.s) and the dirty parts
; (src/tv/dirty.s), run under sim65, where screen RAM ($C000) and colour RAM
; ($D800) are plain memory to read back.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: draw rect math dirty zp shared deskzp ../tests/overlay

        .include "hw.inc"
        .include "view.inc"
        .include "rect.inc"
        .include "charset.inc"

        .export _main, call_method
        .import _exit
        .importzp r0, r1, self, vector
        .import buf_at, buf_fill, buf_text, buf_code
        .import write_row, paint, full_paint_area, paint_area
        .import rect_intersect, rect_union, rect_empty
        .import mark_dirty, dirty, dirty_count
        .import outline, invert_outline

; A test view draws itself filled with the code in its V_HELP byte and the
; colour in the byte after.
FILL_CODE  = V_HELP
FILL_COLOR = V_HELP + 1

        .segment "DATA"

; A view record with its links given, so that no group code is needed.
.macro LINKED class, owner, next, prev, xx, yy, ww, hh, state, options
        .word   class, owner, next, prev
        .byte   xx, yy, ww, hh, state, options, 0
        .word   0, 0
        .byte   0
.endmacro

root:   LINKED  0,    0, 0,     0,     0, 0, 40, 25, SF_VISIBLE, OF_GROUP
        .word   front
front:  LINKED  class, root, back, 0,  2, 1, 4,  2,  SF_VISIBLE | SF_SHADOW, 0
back:   LINKED  class, root, 0, front, 0, 0, 10, 5,  SF_VISIBLE, 0

rect_a: .byte   0, 0, 0, 0
rect_b: .byte   0, 0, 0, 0

; A name with a shifted D, plain and reversed.
name:   .byte   $C4, "Os", 0

        .segment "RODATA"

class:  .word   draw_filled

        .segment "BSS"

check:  .res 1
rows:   .res 1
draws:  .res 1                  ; the draws called since it was last read

        .segment "CODE"

; Fails the test unless the cell at (column, row) holds code and colour.
.macro EXPECT_CELL column, row, code, color
        inc     check
        lda     SCREEN + (row) * 40 + (column)
        cmp     #code
        beq     :+
        jmp     fail
:       lda     COLOR_RAM + (row) * 40 + (column)
        cmp     #color
        beq     :+
        jmp     fail
:
.endmacro

; Fails the test unless the byte at address holds value.
.macro EXPECT_BYTE address, value
        lda     address
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro

; Sets the part being drawn.
.macro PAINT_AREA ax, ay, bx, by
        lda     #ax
        sta     paint_area + RECT_AX
        lda     #ay
        sta     paint_area + RECT_AY
        lda     #bx
        sta     paint_area + RECT_BX
        lda     #by
        sta     paint_area + RECT_BY
.endmacro

; Fails the test unless that many draws were called since the last time.
.macro EXPECT_DRAWS count
        inc     check
        lda     draws
        cmp     #count
        beq     :+
        jmp     fail
:       lda     #0
        sta     draws
.endmacro

; Fails the test unless dirty part number index is the rectangle given.
.macro EXPECT_PART index, ax, ay, bx, by
        inc     check
        EXPECT_BYTE dirty + (index) * 4 + 0, ax
        EXPECT_BYTE dirty + (index) * 4 + 1, ay
        EXPECT_BYTE dirty + (index) * 4 + 2, bx
        EXPECT_BYTE dirty + (index) * 4 + 3, by
.endmacro

; Fails the test unless dirty_count is count.
.macro EXPECT_COUNT count
        inc     check
        lda     dirty_count
        cmp     #count
        beq     :+
        jmp     fail
:
.endmacro

; Sets rect_a and marks it dirty.
.macro MARK ax, ay, bx, by
        lda     #ax
        sta     rect_a + 0
        lda     #ay
        sta     rect_a + 1
        lda     #bx
        sta     rect_a + 2
        lda     #by
        sta     rect_a + 3
        lda     #<rect_a
        sta     r0
        lda     #>rect_a
        sta     r0+1
        jsr     mark_dirty
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        jsr     clear_screen
        jsr     full_paint_area
        jsr     set_fills

        ; 1-11: the whole screen: the front view over the back one, its
        ; shadow over the back one's cells, reversed in black.
        jsr     paint_root
        EXPECT_CELL 0, 0, 'b', COLOR_LIGHTBLUE
        EXPECT_CELL 2, 1, 'f', COLOR_WHITE
        EXPECT_CELL 5, 2, 'f', COLOR_WHITE
        EXPECT_CELL 6, 1, 'b', COLOR_LIGHTBLUE      ; shadow starts a row down
        EXPECT_CELL 6, 2, 'b' | REVERSED, COLOR_BLACK
        EXPECT_CELL 6, 3, 'b' | REVERSED, COLOR_BLACK
        EXPECT_CELL 3, 3, 'b' | REVERSED, COLOR_BLACK
        EXPECT_CELL 2, 3, 'b', COLOR_LIGHTBLUE      ; and a column in
        EXPECT_CELL 7, 2, 'b', COLOR_LIGHTBLUE
        EXPECT_CELL 9, 4, 'b', COLOR_LIGHTBLUE
        EXPECT_CELL 10, 0, ' ', 0                   ; outside both

        ; 12-14: only the part being drawn changes.
        lda     #'c'
        sta     back + FILL_CODE
        lda     #0
        sta     paint_area + RECT_AX
        sta     paint_area + RECT_AY
        lda     #3
        sta     paint_area + RECT_BX
        sta     paint_area + RECT_BY
        jsr     paint_root
        EXPECT_CELL 0, 0, 'c', COLOR_LIGHTBLUE
        EXPECT_CELL 2, 1, 'f', COLOR_WHITE
        EXPECT_CELL 5, 0, 'b', COLOR_LIGHTBLUE

        ; 15-18: a view hanging over the left edge.
        jsr     full_paint_area
        lda     #<-2
        sta     front + V_X
        jsr     paint_root
        EXPECT_CELL 0, 1, 'f', COLOR_WHITE
        EXPECT_CELL 1, 1, 'f', COLOR_WHITE
        EXPECT_CELL 2, 1, 'c', COLOR_LIGHTBLUE
        EXPECT_CELL 2, 2, 'c' | REVERSED, COLOR_BLACK

        ; 19-21: a view is not drawn where one in front hides it: the
        ; part being drawn is the front view's body.
        lda     #2
        sta     front + V_X
        lda     #'d'
        sta     back + FILL_CODE
        lda     #0
        sta     draws
        PAINT_AREA 2, 1, 6, 3
        jsr     paint_root
        EXPECT_DRAWS 1
        EXPECT_CELL 2, 1, 'f', COLOR_WHITE
        EXPECT_CELL 5, 2, 'f', COLOR_WHITE

        ; 22-23: it is drawn when the part reaches the shadow's column,
        PAINT_AREA 2, 1, 7, 3
        jsr     paint_root
        EXPECT_DRAWS 2
        EXPECT_CELL 6, 2, 'd' | REVERSED, COLOR_BLACK

        ; 24-25: or its row,
        PAINT_AREA 3, 2, 6, 4
        jsr     paint_root
        EXPECT_DRAWS 2
        EXPECT_CELL 3, 3, 'd' | REVERSED, COLOR_BLACK

        ; 26-27: or past the front view, at its left here.
        PAINT_AREA 1, 1, 6, 3
        jsr     paint_root
        EXPECT_DRAWS 2
        EXPECT_CELL 1, 1, 'd', COLOR_LIGHTBLUE

        ; 28-30: with no shadow, the column after it is the back view's.
        lda     #SF_VISIBLE
        sta     front + V_STATE
        PAINT_AREA 2, 1, 6, 3
        jsr     paint_root
        EXPECT_DRAWS 1
        PAINT_AREA 2, 1, 7, 3
        jsr     paint_root
        EXPECT_DRAWS 2
        EXPECT_CELL 6, 2, 'd', COLOR_LIGHTBLUE
        lda     #SF_VISIBLE | SF_SHADOW
        sta     front + V_STATE
        jsr     full_paint_area

        jsr     rect_checks
        jsr     dirty_checks
        jsr     outline_checks
        jsr     text_checks
        lda     #0
        tax
        rts

; Ends the program with the failed check's number, from however deep.
fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; buf_text: a shifted letter goes in as its capital, plain or reversed as
; asked, never by its own bit 7.
; ------------------------------------------------------------------------
text_checks:
        ; 46-48: its length, the plain one, the reversed one.
        lda     #0
        sta     buf_at
        lda     #<name
        sta     r0
        lda     #>name
        sta     r0 + 1
        lda     #0
        ldx     #COLOR_WHITE
        jsr     buf_text
        lda     #REVERSED
        ldx     #COLOR_WHITE
        jsr     buf_text
        inc     check
        EXPECT_BYTE buf_at, 6
        inc     check
        EXPECT_BYTE buf_code, 'D'
        EXPECT_BYTE buf_code + 1, 'O'
        EXPECT_BYTE buf_code + 2, 's'
        inc     check
        EXPECT_BYTE buf_code + 3, 'D' | REVERSED
        EXPECT_BYTE buf_code + 4, 'O' | REVERSED
        EXPECT_BYTE buf_code + 5, 's' | REVERSED
        rts

; ------------------------------------------------------------------------
; Checks intersecting and joining rectangles with negative corners.
; ------------------------------------------------------------------------
rect_checks:
        ; 31-32: (-5,-5)-(5,5) and (0,0)-(10,10) meet in (0,0)-(5,5) and
        ; join into (-5,-5)-(10,10).
        jsr     set_rects
        jsr     point_at_rects
        jsr     rect_intersect
        inc     check
        lda     rect_a + RECT_AX
        ora     rect_a + RECT_AY
        bne     @fail
        lda     rect_a + RECT_BX
        cmp     #5
        bne     @fail

        jsr     set_rects
        jsr     point_at_rects
        jsr     rect_union
        inc     check
        lda     rect_a + RECT_AX
        cmp     #<-5
        bne     @fail
        lda     rect_a + RECT_BY
        cmp     #10
        bne     @fail

        ; 33: (5,0)-(5,10) is empty.
        inc     check
        lda     #5
        sta     rect_a + RECT_AX
        sta     rect_a + RECT_BX
        jsr     rect_empty
        bcc     @fail
        rts
@fail:
        pla
        pla
        jmp     fail

; ------------------------------------------------------------------------
; Sets rect_a to (-5,-5)-(5,5) and rect_b to (0,0)-(10,10).
; ------------------------------------------------------------------------
set_rects:
        lda     #<-5
        sta     rect_a + RECT_AX
        sta     rect_a + RECT_AY
        lda     #5
        sta     rect_a + RECT_BX
        sta     rect_a + RECT_BY
        lda     #0
        sta     rect_b + RECT_AX
        sta     rect_b + RECT_AY
        lda     #10
        sta     rect_b + RECT_BX
        sta     rect_b + RECT_BY
        rts

; ------------------------------------------------------------------------
; Points r0 at rect_a and r1 at rect_b.
; ------------------------------------------------------------------------
point_at_rects:
        lda     #<rect_a
        sta     r0
        lda     #>rect_a
        sta     r0+1
        lda     #<rect_b
        sta     r1
        lda     #>rect_b
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Checks the outline: its edge reversed, inside and off the screen left
; alone, and reversing again putting it back.
; ------------------------------------------------------------------------
outline_checks:
        jsr     clear_screen
        lda     #37
        sta     outline + RECT_AX
        lda     #22
        sta     outline + RECT_AY
        lda     #42
        sta     outline + RECT_BX
        lda     #27
        sta     outline + RECT_BY
        jsr     invert_outline

        ; 40-43: the corner, the edges on the screen, not the inside.
        EXPECT_CELL 37, 22, ' ' | REVERSED, 0
        EXPECT_CELL 39, 22, ' ' | REVERSED, 0
        EXPECT_CELL 37, 24, ' ' | REVERSED, 0
        EXPECT_CELL 38, 23, ' ', 0

        ; 44-45: again, and all is back.
        jsr     invert_outline
        EXPECT_CELL 37, 22, ' ', 0
        EXPECT_CELL 37, 24, ' ', 0
        rts

; ------------------------------------------------------------------------
; Checks how parts wait: apart, together, and at most four.
; ------------------------------------------------------------------------
dirty_checks:
        ; 34: overlapping by a corner wastes cells: two parts.
        lda     #0
        sta     dirty_count
        MARK    0, 0, 10, 10
        MARK    5, 5, 15, 15
        EXPECT_COUNT 2

        ; 35-36: side by side wastes none: one part holding both.
        lda     #0
        sta     dirty_count
        MARK    0, 0, 10, 10
        MARK    10, 0, 20, 10
        EXPECT_COUNT 1
        EXPECT_PART 0, 0, 0, 20, 10

        ; 37: five far apart: still four.
        lda     #0
        sta     dirty_count
        MARK    0, 0, 1, 1
        MARK    10, 0, 11, 1
        MARK    20, 0, 21, 1
        MARK    30, 0, 31, 1
        MARK    0, 20, 1, 21
        EXPECT_COUNT 4

        ; 38: off the screen: nothing.
        lda     #0
        sta     dirty_count
        MARK    50, 50, 60, 60
        EXPECT_COUNT 0

        ; 39: cut to the screen.
        MARK    35, 20, 50, 30
        EXPECT_PART 0, 35, 20, 40, 25
        rts

; ------------------------------------------------------------------------
; Gives the views their fill: the back one 'b' in light blue, the front
; one 'f' in white.
; ------------------------------------------------------------------------
set_fills:
        lda     #'b'
        sta     back + FILL_CODE
        lda     #COLOR_LIGHTBLUE
        sta     back + FILL_COLOR
        lda     #'f'
        sta     front + FILL_CODE
        lda     #COLOR_WHITE
        sta     front + FILL_COLOR
        rts

; ------------------------------------------------------------------------
; Fills the screen with spaces in colour 0.
; ------------------------------------------------------------------------
clear_screen:
        ldx     #0
@cell:
        .repeat 4, page
        lda     #' '
        sta     SCREEN + page * 250,x
        lda     #0
        sta     COLOR_RAM + page * 250,x
        .endrepeat
        inx
        cpx     #250
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Paints the root view into the part being drawn.
; ------------------------------------------------------------------------
paint_root:
        lda     #<root
        sta     self
        lda     #>root
        sta     self+1
        jmp     paint

; ------------------------------------------------------------------------
; Calls entry Y of self's class, as view.s's call_method does (paint
; calls the draw through it); A and X are not kept.
;
; @param Y  the entry
; ------------------------------------------------------------------------
call_method:
        sty     rows                    ; scratch
        ldy     #V_CLASS
        lda     (self),y
        sta     vector
        iny
        lda     (self),y
        sta     vector + 1
        ldy     rows
        lda     (vector),y
        tax
        iny
        lda     (vector),y
        sta     vector + 1
        stx     vector
        jmp     (vector)

; ------------------------------------------------------------------------
; A test view's draw: every row filled with its code and colour.
; ------------------------------------------------------------------------
draw_filled:
        inc     draws
        lda     #0
        sta     rows
@row:
        lda     #0
        sta     buf_at
        ldy     #FILL_COLOR
        lda     (self),y
        tax
        ldy     #FILL_CODE
        lda     (self),y
        pha
        ldy     #V_W
        lda     (self),y
        tay
        pla
        jsr     buf_fill

        ldy     #V_W
        lda     (self),y
        tay
        lda     #0
        ldx     rows
        jsr     write_row
        inc     rows
        lda     rows
        ldy     #V_H
        cmp     (self),y
        bne     @row
        rts
