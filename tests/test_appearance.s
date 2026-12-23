; Unit test of the appearance program (apps/appearance.s, assembled in
; whole), run under sim65, with stand-ins for the desktop's routines and
; for RECORDS's. The grid: a press changes a pixel, a drag gives the others
; the same, not one that began elsewhere or was let go; the cursor keys go
; round and SPACE changes a pixel; each goes into the desktop's character
; and its reversed one. The pickers: LEFT, RIGHT and clicks choose and show
; the colour, up to the last and no further; the chosen one is underlined.
; Saving puts the desktop's record; ending goes back to the look before, or
; to the one saved.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/appearance.s"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "BSS"

t_check:    .res 1
t_shown:    .res 1              ; the calls to settings_use
t_error:    .res 1              ; and to error_box
t_put:      .res 1 + SD_SIZE              ; rec_put's: its tag and the data
t_fails:    .res 1              ; $80: rec_save fails
t_line:     .res SWATCHES       ; the picker's second row as written

        .segment "CODE"

; Fails unless the byte is the value.
.macro EXPECT address, value
        inc     t_check
        lda     address
        cmp     #value
        beq     :+
        jmp     t_fail
:
.endmacro

; Makes a view self.
.macro SELF view
        lda     #<view
        sta     self
        lda     #>view
        sta     self + 1
.endmacro

; Puts a stand-in at an entry of a jump table, or at a JMP.
.macro STAND_IN entry, routine
        lda     #$4C
        sta     entry
        lda     #<(routine)
        sta     entry + 1
        lda     #>(routine)
        sta     entry + 2
.endmacro

; Gives a view an event: a key and its modifiers, or a click at a column.
.macro EVENT view, type, code, mods, handler
        lda     #type
        sta     event + EVENT_TYPE
        lda     #code
        sta     event + EVENT_CODE
        sta     rel_x                   ; mouse_rel's
        lda     #mods
        sta     event + EVENT_MODS
        lda     #<view
        sta     self
        lda     #>view
        sta     self + 1
        .ifblank handler
        jsr     picker_handle_event
        .else
        jsr     handler
        .endif
.endmacro
; Gives the grid a key, or the mouse at a pixel with the button held or not.
.macro GRID_KEY code
        EVENT   grid, EV_KEY_DOWN, code, 0, grid_handle_event
.endmacro
.macro GRID_MOUSE type, column, row, buttons
        lda     #row
        sta     rel_y
        lda     #buttons
        sta     event + EVENT_BUTTONS
        EVENT   grid, type, column, row, grid_handle_event
.endmacro
; Fails unless a row of the pattern is the value, in the character too.
.macro EXPECT_ROW row, value
        EXPECT  look + SD_PATTERN + row, value
        EXPECT  PATTERN_SHAPE + row, value
        EXPECT  PATTERN_SHAPE + 8 * REVERSED + row, <~(value)
.endmacro
.macro KEY view, code
        EVENT   view, EV_KEY_DOWN, code, 0
.endmacro

_main:
        lda     #0
        sta     t_check
        sta     t_shown
        sta     t_error
        sta     t_fails
        sta     cursor_x
        sta     cursor_y
        sta     drawing
        STAND_IN view_handle_event, t_nothing
        STAND_IN mouse_rel, t_nothing
        STAND_IN draw_view, t_nothing
        STAND_IN pointer_set, t_pointer
        STAND_IN clear_event, t_clear
        STAND_IN settings_use, t_use
        STAND_IN error_box, t_box
        STAND_IN write_row, t_row
        STAND_IN rec_read, t_nothing
        STAND_IN rec_find, t_nothing
        STAND_IN rec_put, t_record
        STAND_IN rec_save, t_save

        ; The look at the start: the build's.
        ldx     #SD_SIZE - 1
@byte:
        lda     t_look,x
        sta     look,x
        sta     before,x
        dex
        bpl     @byte

        ; A press sets the pixel, and dragging sets the others, one that
        ; is set already too; the desktop is not drawn again.
        GRID_MOUSE EV_MOUSE_DOWN, 1, 0, BUTTON_LEFT
        EXPECT_ROW 0, $C8
        EXPECT  event + EVENT_TYPE, EV_NOTHING
        GRID_MOUSE EV_MOUSE_MOVE, 7, 1, BUTTON_LEFT
        EXPECT_ROW 1, $01
        GRID_MOUSE EV_MOUSE_MOVE, 2, 2, BUTTON_LEFT
        EXPECT_ROW 2, $22
        EXPECT  t_shown, 0
        ; Let go, a move does nothing, nor one with the button held again
        ; elsewhere.
        GRID_MOUSE EV_MOUSE_MOVE, 0, 7, 0
        EXPECT  look + SD_PATTERN + 7, 0
        GRID_MOUSE EV_MOUSE_MOVE, 0, 7, BUTTON_LEFT
        EXPECT  look + SD_PATTERN + 7, 0
        ; A press on one that is set clears it, and the others dragged over.
        GRID_MOUSE EV_MOUSE_DOWN, 2, 2, BUTTON_LEFT
        EXPECT_ROW 2, $02
        GRID_MOUSE EV_MOUSE_MOVE, 7, 1, BUTTON_LEFT
        EXPECT_ROW 1, $00
        ; The keys: from (7, 1) right, round to 0; up twice, round to 7.
        GRID_KEY KEY_RIGHT
        EXPECT  cursor_x, 0
        GRID_KEY KEY_UP
        GRID_KEY KEY_UP
        EXPECT  cursor_y, 7
        GRID_KEY ' '
        EXPECT_ROW 7, $80
        GRID_KEY ' '
        EXPECT_ROW 7, $00
        GRID_KEY KEY_LEFT
        EXPECT  cursor_x, 7
        GRID_KEY KEY_DOWN
        EXPECT  cursor_y, 0
        ; Drawn: its last row's cells, without the focus.
        lda     #$81
        sta     look + SD_PATTERN + 7
        SELF    grid
        jsr     draw_grid
        EXPECT  buf_code, CH_THUMB
        EXPECT  buf_code + 1, CH_BULLET
        EXPECT  buf_code + 7, CH_THUMB
        EXPECT  buf_color + 7, COLOR_LIGHTBLUE

        ; A colour from 14 to 15 and no further, and back.
        KEY     color, KEY_RIGHT
        EXPECT  look + SD_COLOR, 15
        KEY     color, KEY_RIGHT
        EXPECT  look + SD_COLOR, 15
        EXPECT  t_shown, 1
        EXPECT  event + EVENT_TYPE, EV_NOTHING
        KEY     color, KEY_LEFT
        EXPECT  look + SD_COLOR, 14

        ; With C= a key is a shortcut, not the picker's.
        EVENT   color, EV_KEY_DOWN, KEY_LEFT, MOD_CBM
        EXPECT  look + SD_COLOR, 14
        EXPECT  event + EVENT_TYPE, EV_KEY_DOWN

        ; Clicks: the first swatch, the last, and one between.
        EVENT   border, EV_MOUSE_DOWN, 0, 0
        EXPECT  look + SD_BORDER, 0
        EVENT   border, EV_MOUSE_DOWN, SWATCHES - 1, 0
        EXPECT  look + SD_BORDER, 15
        EVENT   border, EV_MOUSE_DOWN, 2, 0
        EXPECT  look + SD_BORDER, 2

        ; The line lies under the chosen swatch, and only there.
        SELF    border
        jsr     draw_picker
        EXPECT  t_line + 1, ' '
        EXPECT  t_line + 2, CH_DHLINE
        EXPECT  t_line + 3, ' '

        ; Not saved: said, and ending brings the old border back.
        lda     #$80
        sta     t_fails
        jsr     write
        lda     #0
        rol     a
        sta     t_put
        EXPECT  t_put, 1
        EXPECT  t_error, 1
        jsr     quit
        EXPECT  look + SD_BORDER, 14
        EXPECT  look + SD_PATTERN, $88
        EXPECT  look + SD_PATTERN + 7, 0

        ; Saved: the record as chosen, which then stays.
        lda     #0
        sta     t_fails
        EVENT   border, EV_MOUSE_DOWN, 2, 0
        jsr     write
        EXPECT  t_put, SET_DESKTOP
        EXPECT  t_put + 1 + SD_PATTERN, $88
        EXPECT  t_put + 1 + SD_COLOR, 14
        EXPECT  t_put + 1 + SD_BORDER, 2
        EXPECT  t_error, 1
        jsr     quit
        EXPECT  look + SD_BORDER, 2

        lda     #0
        tax
        rts

t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; The stand-ins.
t_clear:
        lda     #EV_NOTHING
        sta     event + EVENT_TYPE
t_nothing:
        rts
t_pointer:                              ; as the system's: A and X changed
        lda     #0
        tax
        rts
t_use:                                  ; the settings whole, or no count
        cmp     #<chosen
        bne     t_nothing
        cpx     #>chosen
        bne     t_nothing
        inc     t_shown
        rts
t_box:                                  ; an error: with its own text
        cmp     #<t_text
        bne     @done
        cpx     #>t_text
        bne     @done
        inc     t_error
@done:
        sec
        rts
t_row:                                  ; the second row kept
        cpx     #1
        bne     @done
        ldx     #SWATCHES - 1
@cell:
        lda     buf_code,x
        sta     t_line,x
        dex
        bpl     @cell
@done:
        rts
t_record:
        sta     t_put
        cpx     #SD_SIZE
        bne     @full
        ldy     #SD_SIZE - 1
@byte:
        lda     (r1),y
        sta     t_put + 1,y
        dey
        bpl     @byte
        clc
        rts
@full:
        sec
        rts
t_save:
        lda     #<t_text
        sta     r1
        lda     #>t_text
        sta     r1 + 1
        asl     t_fails                 ; C set: failed
        rts

        .segment "RODATA"

t_look:     .byte DEFAULT_PATTERN, DEFAULT_COLOR, DEFAULT_BORDER
t_text:     .byte "FAILED", 0
