; Unit test of the appearance program (apps/appearance.s, assembled in
; whole), run under sim65, with stand-ins for the desktop's routines and
; for RECORDS's: LEFT, RIGHT and clicks choose and show the choice, up to
; the last swatch and no further; the chosen swatch is underlined; saving
; puts the desktop's record; ending goes back to the look before, or to
; the one saved.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/appearance.s"
        .assert PATTERNS = SWATCHES, lderror, "a pattern for each swatch"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "BSS"

t_check:    .res 1
t_shown:    .res 1              ; the calls to settings_use
t_error:    .res 1              ; and to error_box
t_put:      .res 4              ; rec_put's: its tag and the data
t_fails:    .res 1              ; $80: rec_save fails
t_line:     .res PICKER_W       ; the picker's second row as written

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

; Puts a stand-in at an entry of a jump table, or at a JMP.
.macro STAND_IN entry, routine
        lda     #$4C
        sta     entry
        lda     #<(routine)
        sta     entry + 1
        lda     #>(routine)
        sta     entry + 2
.endmacro

; Gives a picker an event: a key and its modifiers, or a click at a column.
.macro EVENT view, type, code, mods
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
        jsr     picker_handle_event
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
        STAND_IN view_handle_event, t_nothing
        STAND_IN mouse_rel, t_nothing
        STAND_IN pointer_set, t_pointer
        STAND_IN clear_event, t_clear
        STAND_IN settings_use, t_use
        STAND_IN error_box, t_box
        STAND_IN buf_fill, t_fill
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

        ; 1-4: LEFT at the first pattern does nothing; RIGHT takes the
        ; second, shows it, and takes the event.
        KEY     pattern, KEY_LEFT
        EXPECT  t_shown, 0
        KEY     pattern, KEY_RIGHT
        EXPECT  look + SD_PATTERN, ' '
        EXPECT  t_shown, 1
        EXPECT  event + EVENT_TYPE, EV_NOTHING

        ; 5-8: a colour from 14 to 15 and no further, and back.
        KEY     color, KEY_RIGHT
        EXPECT  look + SD_COLOR, 15
        KEY     color, KEY_RIGHT
        EXPECT  look + SD_COLOR, 15
        EXPECT  t_shown, 2
        KEY     color, KEY_LEFT
        EXPECT  look + SD_COLOR, 14

        ; 9-10: with C= a key is a shortcut, not the picker's.
        EVENT   color, EV_KEY_DOWN, KEY_LEFT, MOD_CBM
        EXPECT  look + SD_COLOR, 14
        EXPECT  event + EVENT_TYPE, EV_KEY_DOWN

        ; 11-14: clicks: both columns of a swatch, the first and the last.
        EVENT   border, EV_MOUSE_DOWN, 5, 0
        EXPECT  look + SD_BORDER, 2
        EVENT   border, EV_MOUSE_DOWN, 4, 0
        EXPECT  look + SD_BORDER, 2
        EVENT   border, EV_MOUSE_DOWN, 0, 0
        EXPECT  look + SD_BORDER, 0
        EVENT   pattern, EV_MOUSE_DOWN, PICKER_W - 1, 0
        EXPECT  look + SD_PATTERN, CH_VLINE

        ; 15-19: the line lies under the chosen swatch, and only there.
        jsr     t_draw
        EXPECT  t_line + PICKER_W - 3, ' '
        EXPECT  t_line + PICKER_W - 2, CH_DHLINE
        EXPECT  t_line + PICKER_W - 1, CH_DHLINE
        ; A pattern that is none of them: no line, and RIGHT takes the first.
        lda     #'Q'
        sta     look + SD_PATTERN
        jsr     t_draw
        EXPECT  t_line + PICKER_W - 1, ' '
        KEY     pattern, KEY_RIGHT
        EXPECT  look + SD_PATTERN, CH_DESKTOP

        ; 20-22: not saved: said, and ending brings the old border back.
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

        ; 23-28: saved: the record as chosen, which then stays.
        lda     #0
        sta     t_fails
        EVENT   border, EV_MOUSE_DOWN, 4, 0
        jsr     write
        EXPECT  t_put, SET_DESKTOP
        EXPECT  t_put + 1, CH_DESKTOP
        EXPECT  t_put + 2, 14
        EXPECT  t_put + 3, 2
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

; Draws the pattern's picker.
t_draw:
        lda     #<pattern
        sta     self
        lda     #>pattern
        sta     self + 1
        jmp     draw_picker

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
t_fill:
        ldx     buf_at
@cell:
        sta     buf_code,x
        inx
        dey
        bne     @cell
        stx     buf_at
        rts
t_row:                                  ; the second row kept
        cpx     #1
        bne     @done
        ldx     #PICKER_W - 1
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
