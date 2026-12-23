; Appearance: the user draws the desktop's pattern, and chooses its colour
; and the screen's border's. The pattern is one character, 8 by 8 pixels,
; shown as a grid of cells: a press on a cell sets or clears its pixel and
; dragging does the same to the others it passes; the cursor keys move a
; cursor and SPACE changes the pixel under it. The colours are rows of 16
; swatches (pickers), the chosen one underlined: a click chooses, and so do
; LEFT and RIGHT. All shows on the desktop at once.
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

SWATCHES        = 16            ; in each picker, a column each
SIDE            = 8             ; the grid's columns and rows
PATTERN_SHAPE   = CHARSET + 8 * CH_DESKTOP

; A picker's own field.
PK_FIELD        = VIEW_SIZE     ; 1: what it chooses: SD_COLOR or SD_BORDER

        .segment "TAG"

        APPLICATION 1, init, quit, "APPEARANCE", "RECORDS"

.macro PICKER yy, field
        VIEW    picker_class, 13, yy, SWATCHES, 2, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN
        .byte   field
.endmacro

        .segment "DATA"

window:     WINDOW_OF look_class, 4, 1, 31, 15, title, 0, WF_MOVE | WF_CLOSE, 0, 0
pattern_label: LABEL 2, 2, 8, pattern_text, grid
grid:       VIEW    grid_class, 2, 3, SIDE, SIDE, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_MOUSE_MOVE | EV_KEY_DOWN
color_label: LABEL 13, 2, 7, color_text, color
color:      PICKER 3, SD_COLOR
border_label: LABEL 13, 6, 7, border_text, border
border:     PICKER 7, SD_BORDER
save:       BUTTON 4, 12, 10, save_text, CM_OK, BF_DEFAULT
cancel:     BUTTON 17, 12, 10, cancel_text, CM_CANCEL, 0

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
grid_class:
        .word   draw_grid, grid_handle_event, control_set_state
        .word   view_change_bounds, view_valid, view_shutdown
picker_class:
        .word   draw_picker, picker_handle_event, control_set_state
        .word   view_change_bounds, view_valid, view_shutdown

views:      .word pattern_label, grid, color_label, color
            .word border_label, border, save, cancel, 0

pixels:     .byte $80, $40, $20, $10, $08, $04, $02, $01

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
cursor_x:   .res 2              ; the grid's cursor: the pixel
cursor_y    = cursor_x + 1      ; and its row
ink:        .res 1              ; $FF while a drag sets pixels, 0 clears them
drawing:    .res 1              ; not 0 while a press in the grid is held
line:       .res 1              ; draw_grid's: the row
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
; Builds the window: its frame, then its views in tab order, the grid
; current.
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
; The window's events: Save writes the settings and ends, Cancel ends. A
; press ends the grid's drag, if it let go outside.
; ------------------------------------------------------------------------
look_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     @views
        lda     #0
        sta     drawing
@views:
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
; Draws the grid: a block for each pixel set, a dot for one that is not;
; the one under the cursor white with the focus.
; ------------------------------------------------------------------------
draw_grid:
        lda     #0
        sta     line
@row:
        ldx     line
        lda     look + SD_PATTERN,x
        sta     PROGRAM_ZP
        ldx     #0
@pixel:
        ldy     #COLOR_GREY
        lda     #CH_BULLET
        asl     PROGRAM_ZP
        bcc     @put
        ldy     #COLOR_LIGHTBLUE
        lda     #CH_THUMB
@put:
        sta     buf_code,x
        tya
        sta     buf_color,x
        inx
        cpx     #SIDE
        bne     @pixel

        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @write
        lda     line
        cmp     cursor_y
        bne     @write
        ldx     cursor_x
        lda     #COLOR_WHITE
        sta     buf_color,x
@write:
        lda     #0
        ldx     line
        ldy     #SIDE
        jsr     write_row
        inc     line
        lda     line
        cmp     #SIDE
        bne     @row
        rts

; ------------------------------------------------------------------------
; The grid's events: a press changes the pixel under it, and dragging
; gives the others the same; the cursor keys and SPACE.
; ------------------------------------------------------------------------
grid_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @press
        cmp     #EV_MOUSE_MOVE
        beq     @drag
        cmp     #EV_KEY_DOWN
        bne     @done
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        ldx     #0                      ; the cursor's column
        lda     event + EVENT_CODE
        cmp     #' '
        beq     @change
        cmp     #KEY_LEFT
        beq     @less
        cmp     #KEY_RIGHT
        beq     @more
        inx                             ; its row
        cmp     #KEY_UP
        beq     @less
        cmp     #KEY_DOWN
        bne     @done
@more:
        inc     cursor_x,x
        jmp     @moved
@less:
        dec     cursor_x,x
@moved:
        lda     cursor_x,x              ; round at the edges
        and     #SIDE - 1
        sta     cursor_x,x
        jsr     draw_view
        jmp     clear_event

@drag:
        lda     event + EVENT_BUTTONS
        and     #BUTTON_LEFT
        and     drawing
        sta     drawing                 ; let go outside: no longer
        beq     @done
        jsr     to_mouse
        jmp     paint

@press:
        lda     #BUTTON_LEFT
        sta     drawing
        jsr     to_mouse
@change:
        ldx     cursor_x
        ldy     cursor_y
        lda     look + SD_PATTERN,y
        and     pixels,x
        cmp     #1                      ; C clear when it is clear
        lda     #$FF
        adc     #0                      ; 0 when it was set, else $FF
        sta     ink
        jmp     paint
@done:
        rts

; ------------------------------------------------------------------------
; Puts the grid's cursor under the pointer, which is in the grid.
; ------------------------------------------------------------------------
to_mouse:
        jsr     mouse_rel
        lda     rel_x
        sta     cursor_x
        lda     rel_y
        sta     cursor_y
        rts

; ------------------------------------------------------------------------
; Gives the pixel under the cursor the ink, on the desktop too: straight
; into its character, as every cell of the desktop then shows it with
; nothing drawn again. Takes the event.
; ------------------------------------------------------------------------
paint:
        ldx     cursor_x
        ldy     cursor_y
        lda     look + SD_PATTERN,y
        eor     ink
        and     pixels,x                ; not 0 when it must change
        eor     look + SD_PATTERN,y
        sta     look + SD_PATTERN,y
        sta     PATTERN_SHAPE,y
        eor     #$FF
        sta     PATTERN_SHAPE + 8 * REVERSED,y
        jsr     draw_view
        jmp     clear_event

; ------------------------------------------------------------------------
; Draws a picker: its swatches, and a line under the chosen one, white
; with the focus.
; ------------------------------------------------------------------------
draw_picker:
        ldx     #SWATCHES - 1
@swatch:
        lda     #' ' | REVERSED
        sta     buf_code,x
        txa
        sta     buf_color,x
        dex
        bpl     @swatch
        ldx     #0
        jsr     write_line

        ldx     #SWATCHES - 1
        lda     #' '
@blank:
        sta     buf_code,x
        dex
        bpl     @blank
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @ink                    ; A 0
        lda     #COLOR_WHITE ^ COLOR_LIGHTBLUE
@ink:
        eor     #COLOR_LIGHTBLUE
        pha
        jsr     find_chosen
        pla
        sta     buf_color,x
        lda     #CH_DHLINE
        sta     buf_code,x
        ldx     #1
        ; fall through

; ------------------------------------------------------------------------
; Writes the draw buffer as a row of the picker.
;
; @param X  the row
; ------------------------------------------------------------------------
write_line:
        lda     #0
        ldy     #SWATCHES
        jmp     write_row

; ------------------------------------------------------------------------
; Gives the colour chosen in the picker self.
;
; @return X  the colour
; @return Y  its place in look
; ------------------------------------------------------------------------
find_chosen:
        ldy     #PK_FIELD
        lda     (self),y
        tay
        lda     look,y
        and     #SWATCHES - 1           ; whatever the file had
        tax
        rts

; ------------------------------------------------------------------------
; The grid's and a picker's state: drawn again when it gets or loses the
; focus.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
control_set_state:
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
        inx
        cpx     #SWATCHES
        bcc     @choose
        bcs     @taken                  ; always
@click:
        jsr     mouse_rel
        jsr     find_chosen
        ldx     rel_x
@choose:
        txa
        sta     look,y
        jsr     show
@taken:
        jmp     clear_event
@done:
        rts
