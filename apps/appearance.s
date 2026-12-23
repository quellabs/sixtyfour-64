; Appearance: chooses the desktop's pattern, the pattern's colour and the
; screen's border. Each is a row of 16 swatches (a picker), the chosen one
; underlined: a click chooses, and so do LEFT and RIGHT in the picker with
; the focus. A choice shows on the desktop at once.
;
; Save writes them to the settings (SETTINGS) with RECORDS, the other
; records in them left as they are. Ended without it, in whatever way, the
; desktop goes back to how it looked (quit).

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "charset.inc"
        .include "records.inc"
        .include "settings.inc"

SWATCHES        = 16            ; in each picker
SWATCH_W        = 2             ; a swatch's columns
PICKER_W        = SWATCHES * SWATCH_W

; A picker's own field.
PK_FIELD        = VIEW_SIZE     ; 1: what it chooses: SD_PATTERN, SD_COLOR
                                ; or SD_BORDER

        .segment "TAG"

        APPLICATION 1, init, quit, "APPEARANCE", "RECORDS"

.macro PICKER yy, field
        VIEW    picker_class, 2, yy, PICKER_W, 2, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN
        .byte   field
.endmacro

        .segment "DATA"

window:     WINDOW_OF look_class, 2, 1, PICKER_W + 4, 17, title, 0, WF_MOVE | WF_CLOSE, 0, 0
pattern_label: LABEL 1, 2, 9, pattern_text, pattern
pattern:    PICKER 3, SD_PATTERN
color_label: LABEL 1, 6, 8, color_text, color
color:      PICKER 7, SD_COLOR
border_label: LABEL 1, 10, 8, border_text, border
border:     PICKER 11, SD_BORDER
save:       BUTTON 7, 14, 10, save_text, CM_OK, BF_DEFAULT
cancel:     BUTTON 20, 14, 10, cancel_text, CM_CANCEL, 0

; The settings as settings_use takes them, with the desktop's record
; alone: what is chosen.
chosen:     .byte "64", SETTINGS_KIND, SET_DESKTOP, SD_SIZE
look:       .res SD_SIZE
            .byte 0

rec_read:   jmp     $0000           ; RECORDS's, found at init
rec_find:   jmp     $0000
rec_put:    jmp     $0000
rec_save:   jmp     $0000

        .segment "RODATA"

look_class:
        .word   view_draw, look_handle_event, window_set_state
        .word   group_change_bounds, group_valid, view_shutdown
picker_class:
        .word   draw_picker, picker_handle_event, picker_set_state
        .word   view_change_bounds, view_valid, view_shutdown

views:      .word pattern_label, pattern, color_label, color
            .word border_label, border, save, cancel, 0

; The patterns to choose from: a plain desktop, a filled one, and
; characters.
patterns:   .byte CH_DESKTOP, ' ', ' ' | REVERSED, CH_TRACK
            .byte '.', ':', '-', '=', '+', '*', '#', '%', '/', '\'
            .byte CH_BULLET, CH_VLINE
PATTERNS        = * - patterns

title:      .byte " Appearance ", 0
pattern_text: .byte "~P~attern", 0
color_text: .byte "~C~olour", 0
border_text: .byte "~B~order", 0
save_text:  .byte "~S~ave", 0
cancel_text: .byte "Cancel", 0
full_text:  .byte "The settings are full.", 0
records_name = need_1           ; the tag's name
file_name:  .byte SETTINGS_NAME, 0

        .segment "BSS"

owner:      .res 1
before:     .res SD_SIZE        ; the look to go back to: at the start's, or
                                ; the one saved
place:      .res 1              ; put_together's: where in views
settings:   .res REC_BUFFER     ; the settings

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts it: takes the desktop's look as it is and opens the window.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        lda     #<records_name
        ldx     #>records_name
        jsr     lib_find
        sta     r2
        stx     r2 + 1
        LIB_ENTRY rec_read, REC_READ
        LIB_ENTRY rec_find, REC_FIND
        LIB_ENTRY rec_put, REC_PUT
        LIB_ENTRY rec_save, REC_SAVE

        ldx     #SD_SIZE - 1
@byte:
        lda     desk_pattern,x
        sta     look,x
        sta     before,x
        dex
        bpl     @byte
        jsr     put_together
        lda     #<window
        ldx     #>window
        ldy     owner
        jmp     open_window

        .assert desk_color = desk_pattern + SD_COLOR && desk_border = desk_pattern + SD_BORDER, error, "the desktop's look is not in its record's order"

; ------------------------------------------------------------------------
; Ends it: the desktop as it was before, or as saved. The system frees
; its window and memory.
; ------------------------------------------------------------------------
quit:
        ldx     #SD_SIZE - 1
@byte:
        lda     before,x
        sta     look,x
        dex
        bpl     @byte
        ; fall through

; ------------------------------------------------------------------------
; Shows what is chosen on the desktop, which draws all that lies on it
; again, the pickers too. Keeps self.
; ------------------------------------------------------------------------
show:
        lda     #<chosen
        ldx     #>chosen
        jmp     settings_use

; ------------------------------------------------------------------------
; Builds the window: its frame, then its views in tab order, the first
; picker current.
; ------------------------------------------------------------------------
put_together:
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        ldx     #0
@view:
        lda     views + 1,x
        beq     @done
        sta     target + 1
        lda     views,x
        sta     target
        stx     place
        jsr     insert
        ldx     place
        inx
        inx
        bne     @view
@done:
        lda     #0
        jmp     select_next

; ------------------------------------------------------------------------
; The window's events: Save writes the settings and ends, Cancel ends.
; ------------------------------------------------------------------------
look_handle_event:
        jsr     window_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_CANCEL
        beq     @end
        cmp     #CM_OK
        bne     @done
        jsr     clear_event
        jsr     write
        bcs     @done
@end:
        jsr     clear_event
        ldy     owner
        jmp     app_quit
@done:
        rts

; ------------------------------------------------------------------------
; Writes what is chosen into the settings, read again for what other
; programs changed in them, with the busy pointer.
;
; @return C  set when not written (the reason shown)
; ------------------------------------------------------------------------
write:
        lda     #POINTER_BUSY
        jsr     pointer_set
        jsr     put_record
        php
        pha
        txa
        pha
        lda     #POINTER_ARROW
        jsr     pointer_set
        pla
        tax
        pla
        plp
        bcc     @saved
        jmp     error_box               ; C set
@saved:
        ldx     #SD_SIZE - 1
@byte:
        lda     look,x
        sta     before,x
        dex
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Reads the settings, puts the desktop's record in and saves them.
;
; @return C  set when that failed: A/X then why, as a text
; ------------------------------------------------------------------------
put_record:
        jsr     name_and_buffer
        lda     SYSTEM_DRIVE
        ldx     #SETTINGS_KIND
        jsr     rec_read                ; none good: one with no records
        jsr     name_and_buffer
        lda     #SET_DESKTOP
        ldy     #REC_FIRST
        jsr     rec_find
        lda     #<look
        sta     r1
        lda     #>look
        sta     r1 + 1
        lda     #SET_DESKTOP
        ldx     #SD_SIZE
        jsr     rec_put                 ; in the old one's place, if any
        lda     #<full_text
        ldx     #>full_text
        bcs     @done
        jsr     name_and_buffer
        lda     SYSTEM_DRIVE
        jsr     rec_save
        lda     r1                      ; why, if it failed
        ldx     r1 + 1
@done:
        rts

; ------------------------------------------------------------------------
; Points r1 at the settings' name and r2 at their buffer.
; ------------------------------------------------------------------------
name_and_buffer:
        lda     #<file_name
        sta     r1
        lda     #>file_name
        sta     r1 + 1
        lda     #<settings
        sta     r2
        lda     #>settings
        sta     r2 + 1
        rts

; ------------------------------------------------------------------------
; Draws a picker: its swatches, the patterns in the colour chosen, and a
; line under the chosen one, white with the focus.
; ------------------------------------------------------------------------
draw_picker:
        lda     #0
        sta     buf_at
        sta     PROGRAM_ZP
@swatch:
        ldy     #PK_FIELD
        lda     (self),y
        cmp     #SD_PATTERN
        beq     @pattern
        lda     #' ' | REVERSED
        ldx     PROGRAM_ZP
        bcs     @fill                   ; always: past SD_PATTERN
@pattern:
        ldx     PROGRAM_ZP
        lda     patterns,x
        ldx     look + SD_COLOR
@fill:
        ldy     #SWATCH_W
        jsr     buf_fill
        inc     PROGRAM_ZP
        lda     PROGRAM_ZP
        cmp     #SWATCHES
        bne     @swatch
        ldx     #0
        jsr     write_line

        lda     #0
        sta     buf_at
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
        ldy     #PICKER_W
        jsr     buf_fill
        jsr     find_chosen
        bcs     @line                   ; none of them
        txa
        asl     a
        sta     buf_at
        ldx     #COLOR_LIGHTBLUE
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @ink
        ldx     #COLOR_WHITE
@ink:
        lda     #CH_DHLINE
        ldy     #SWATCH_W
        jsr     buf_fill
@line:
        ldx     #1
        ; fall through

; ------------------------------------------------------------------------
; Writes the draw buffer as a row of the picker.
;
; @param X  the row
; ------------------------------------------------------------------------
write_line:
        lda     #0
        ldy     #PICKER_W
        jmp     write_row

        .assert SWATCH_W = 2, error, "the swatches' places are times 2"
        .assert SD_PATTERN = 0, error, "draw_picker counts on SD_PATTERN"

; ------------------------------------------------------------------------
; Finds the swatch chosen in the picker self.
;
; @return X  its number; C set when it is none of them (X then $FF)
; ------------------------------------------------------------------------
find_chosen:
        ldy     #PK_FIELD
        lda     (self),y
        tay
        ldx     #SWATCHES - 1
@swatch:
        txa
        cpy     #SD_PATTERN
        bne     @compare
        lda     patterns,x
@compare:
        cmp     look,y
        beq     @found
        dex
        bpl     @swatch
        sec
        rts
@found:
        clc
        rts

; ------------------------------------------------------------------------
; A picker's state: drawn again when it gets or loses the focus.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
picker_set_state:
        pha
        jsr     view_set_state
        pla
        cmp     #SF_FOCUSED
        bne     @done
        jmp     draw_view
@done:
        rts

; ------------------------------------------------------------------------
; A picker's events: a click chooses the swatch under it, LEFT and RIGHT
; the one beside the chosen one.
; ------------------------------------------------------------------------
picker_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @click
        cmp     #EV_KEY_DOWN
        bne     @done
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        jsr     find_chosen
        lda     event + EVENT_CODE
        cmp     #KEY_RIGHT
        beq     @right
        cmp     #KEY_LEFT
        bne     @done
        dex
        bmi     @taken
        bpl     @choose                 ; always
@right:
        inx                             ; from none ($FF): the first
        cpx     #SWATCHES
        bcc     @choose
        bcs     @taken                  ; always
@click:
        jsr     mouse_rel
        lda     rel_x
        lsr     a
        tax
@choose:
        ldy     #PK_FIELD
        lda     (self),y
        tay
        txa
        cpy     #SD_PATTERN
        bne     @store
        lda     patterns,x
@store:
        sta     look,y
        jsr     show
@taken:
        jmp     clear_event
@done:
        rts
