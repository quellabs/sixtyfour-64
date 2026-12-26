; The menu bar and its menus, as Turbo Vision's TMenuBar and TMenuBox
; with the Mac's ways.
;
; The bar shows the system menu (=), then the active window's menus or
; the default list. A menu box is drawn straight onto the screen in front
; of everything, after saving the cells it and its shadow cover; closing
; it puts them back, so nothing under it is redrawn.
;
; The mouse: press a title, drag to an item and let go; or click a title
; then an item. The keys: F1 opens the bar, the cursor keys move, RETURN
; chooses, RUN/STOP closes; C= with an item's letter chooses it directly.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"
        .include "window.inc"
        .include "menu.inc"

        .export menu_bar_class, the_menu_bar, the_desktop, default_menus
        .export text_length
        .export system_menu, quit_text
        .export redraw_menu_bar, menu_idle
        .export desk_first, r0_next

        .importzp r0, r1, r2, r3, self, event
        .import with_view, fill_row, write_first_row    ; view.s
        .import view_set_state, view_change_bounds, view_valid, view_shutdown
        .import clear_event, draw_view, put_event, take_event, redraw
        .import command_enabled
        .import buf_at, buf_fill, buf_code, buf_color, write_row
        .import row_low, row_high, full_owner

NONE            = $FF           ; no menu open, no item chosen
BOX_W_MAX       = 24            ; the widest a box may be
SAVE_SIZE       = (BOX_W_MAX + 1) * (ITEMS_MAX + 3)
FIRST_TITLE     = 4             ; where the window's menus start on the bar
BOX_Y           = 1             ; the box's top row, under the bar

        .segment "RODATA"

        ; active_list takes a group by its options' sign.
        .assert OF_GROUP = $80, error

menu_bar_class:
        .word   draw_menu_bar, menu_bar_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

system_title:   .byte CH_SYSTEM, 0
about_text:     .byte "About SIXTYFOUR/64", 0
quit_text:      .byte "Quit", 0

; The system menu while a full-screen application runs, the bar's only one.
full_menu:
        .word   system_title
        .byte   1
        ITEM    CM_QUIT, 'q', quit_text

        .segment "DATA"

; The system menu: About, the running applications (app.s), Quit.
system_menu:
        .word   system_title
        .byte   3
        ITEM    CM_ABOUT, 0, about_text
        SEPARATOR
        ITEM    CM_QUIT, 'q', quit_text
        .res    (ITEMS_MAX - 3) * ITEM_SIZE

        .segment "BSS"

the_menu_bar:  .res 2           ; the bar's view, the desktop (after it:
the_desktop:   .res 2           ; desk.s), and the list shown when no window
default_menus: .res 2           ; is active: set by whoever puts the program
                                ; together
        .if the_desktop - the_menu_bar <> 2
        .error "desk.s needs the_desktop after the_menu_bar"
        .endif

menus_low:     .res MENUS_MAX   ; the bar's menus now, the system's first
menus_high:    .res MENUS_MAX
title_x:       .res MENUS_MAX   ; where each title is on the bar
title_len:     .res MENUS_MAX
menu_count:    .res 1

open:          .res 1           ; the menu whose box is open
selected:      .res 1           ; its item shown chosen, or NONE
item_count:    .res 1
box_x:         .res 1           ; the box on the screen, frame included
box_w:         .res 1
box_h:         .res 1
fresh:         .res 1           ; the button went down on the title just opened
keyboard:      .res 1           ; the menu was opened with the keys
column:        .res 1           ; scratch
count:         .res 1
width:         .res 1
ink:           .res 1           ; an item's colour
item_x:        .res 1           ; item_enabled's
direction:     .res 1           ; step_selection's
item_row:      .res 1           ; draw_item's
restoring:     .res 1           ; copy_box's: not 0 to put the cells back
saved_code:    .res SAVE_SIZE   ; the cells under the box and its shadow
saved_color:   .res SAVE_SIZE

        .segment "DATA"

bar_open:      .byte NONE       ; the title shown open, or NONE

; ------------------------------------------------------------------------
; Called while a menu waits for an event, as TProgram::idle. menu_idle is
; this JMP's operand (a JMP (vector) would fail with the vector at $xxFF).
; ------------------------------------------------------------------------
idle:
        jmp     no_idle
menu_idle = idle + 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Redraws the menu bar, as when another window becomes active. Keeps
; self.
; ------------------------------------------------------------------------
redraw_menu_bar:
        lda     the_menu_bar
        ldx     the_menu_bar + 1
        jsr     with_view               ; the rest with self the bar, if
        jmp     draw_view               ; there is one

; ------------------------------------------------------------------------
; Fills menus with the system menu and the active window's menus (or the
; default list), and lays their titles out on the bar; only full_menu while
; a full-screen application runs.
; ------------------------------------------------------------------------
collect_menus:
        lda     #1
        sta     menu_count
        sta     title_x
        sta     title_len
        ldx     #<system_menu
        ldy     #>system_menu
        lda     full_owner
        beq     @first
        ldx     #<full_menu
        ldy     #>full_menu             ; not 0: Z clear
@first:
        stx     menus_low
        sty     menus_high
        bne     @done                   ; full_menu: alone

        jsr     active_list
        lda     r2+1                    ; 0 only for none: no list is in
        beq     @done                   ; page 0
        ldy     #0
        lda     (r2),y
        beq     @done
        sta     count
        lda     #FIRST_TITLE
        sta     column
@menu:
        ldx     menu_count
        cpx     #MENUS_MAX
        beq     @done
        iny
        lda     (r2),y
        sta     menus_low,x
        iny
        lda     (r2),y
        sta     menus_high,x
        tya
        pha

        ; Its title at column, and column past it.
        lda     column
        sta     title_x,x
        jsr     menu_to_r3
        jsr     title_to_r1
        jsr     text_length
        sta     title_len,x
        clc
        adc     column
        adc     #2
        sta     column

        pla
        tay
        inc     menu_count
        dec     count
        bne     @menu
@done:
        rts

; ------------------------------------------------------------------------
; Points r2 at the menu list shown: the frontmost window's that has one
; (a dialog has none, leaving the bar to the window behind), or the
; default.
; ------------------------------------------------------------------------
active_list:
        lda     default_menus
        sta     r2
        lda     default_menus + 1
        sta     r2+1
        lda     the_desktop + 1
        beq     @done                   ; no desktop
        jsr     desk_first
        beq     @done

        ; Front to back: a group with a list?
@view:
        ldy     #V_OPTIONS
        lda     (r0),y
        bpl     @next                   ; OF_GROUP
        ldy     #W_MENU + 1
        lda     (r0),y
        beq     @next
        sta     r2+1
        dey
        lda     (r0),y
        sta     r2
@done:
        rts
@next:
        jsr     r0_next
        bne     @view
        rts

; ------------------------------------------------------------------------
; Points r0 at the desktop's frontmost view (desk_first), or at the view
; behind the one it is at (r0_next): for going through the desktop's
; views with nothing but r0. Changes X and Y.
;
; @return Z  set when there is none (A, r0's high byte, is then 0)
; ------------------------------------------------------------------------
desk_first:
        lda     the_desktop
        sta     r0
        lda     the_desktop + 1
        sta     r0+1
        ldy     #G_FIRST
        .byte   $2C                     ; BIT abs: skips the LDY
r0_next:
        ldy     #V_NEXT
        lda     (r0),y
        tax
        iny
        lda     (r0),y                  ; 0 only for none: no view is in
        sta     r0+1                    ; page 0
        stx     r0
        rts

; ------------------------------------------------------------------------
; Points r3 at menu X.
;
; @param X  the menu
; ------------------------------------------------------------------------
menu_to_r3:
        lda     menus_low,x
        sta     r3
        lda     menus_high,x
        sta     r3+1
        rts

; ------------------------------------------------------------------------
; Points r1 at the title of the menu r3.
; ------------------------------------------------------------------------
title_to_r1:
        ldy     #MENU_TITLE
        lda     (r3),y
        sta     r1
        iny
        lda     (r3),y
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Measures the text r1. Keeps X and C.
;
; @return A  its length
; ------------------------------------------------------------------------
text_length:
        ldy     #0
@char:
        lda     (r1),y
        beq     @done
        iny
        bne     @char
@done:
        tya
        rts

; ------------------------------------------------------------------------
; Draws the bar: reversed cells, blue on light blue; the open title
; reversed white.
; ------------------------------------------------------------------------
draw_menu_bar:
        jsr     collect_menus
        lda     #' ' | REVERSED
        ldx     #COLOR_LIGHTBLUE
        jsr     fill_row

        ; Each title, last first, with a cell either side white if it is
        ; the open one.
        ldx     menu_count
@title:
        dex
        bmi     @write
        stx     count
        jsr     menu_to_r3
        jsr     title_to_r1
        lda     title_x,x
        tax
        ldy     #0
@char:
        lda     (r1),y
        beq     @open
        ora     #REVERSED
        sta     buf_code,x
        inx
        iny
        bne     @char

@open:
        ldx     count
        cpx     bar_open
        bne     @next
        ldy     title_x,x
        dey
        lda     title_len,x
        tax
        inx
        inx
        jsr     chosen_ink
@white:
        sta     buf_color,y
        iny
        dex
        bne     @white
@next:
        ldx     count
        bpl     @title                  ; always

@write:
        jmp     write_first_row

; ------------------------------------------------------------------------
; The bar's events: a click on a title opens its menu; F1 opens the system
; menu with the keys; C= with an item's letter chooses that item.
; ------------------------------------------------------------------------
menu_bar_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @click
        cmp     #EV_KEY_DOWN
        bne     @done

        lda     event + EVENT_CODE
        cmp     #KEY_F1
        beq     @keys
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     shortcut
@done:
        rts

@keys:
        lda     #0
        ldx     #1
        bne     run_menu                ; always

@click:
        jsr     collect_menus
        lda     event + EVENT_COLUMN
        jsr     title_at
        bmi     @done
        ldx     #0
        ; Falls through to run_menu.

; ------------------------------------------------------------------------
; Runs a menu until an item is chosen or the menu is closed, as
; TMenuView::execute. The event that opened it is taken first; a chosen
; item's command becomes the next event (put_event). Keeps self.
;
; @param A  the menu to open
; @param X  0 when the mouse opened it (the button is held), 1 the keys
; ------------------------------------------------------------------------
run_menu:
        stx     keyboard
        pha
        txa
        eor     #1
        sta     fresh
        jsr     clear_event             ; the bar's: no view gets it
        jsr     redraw                  ; pending drawing first
        pla
        jsr     open_menu

@event:
        jsr     take_event
        bcc     @got
        jsr     idle
        jmp     @event
@got:
        jsr     menu_event
        bcc     @event

        jmp     clear_event             ; the menu's: no view gets it

; ------------------------------------------------------------------------
; The title at a column of the bar. Titles do not overlap, so they are
; tried last first.
;
; @param A  the column
; @return A  the menu, or NONE
; @return N  set when NONE
; ------------------------------------------------------------------------
title_at:
        sta     column
        ldx     menu_count
@title:
        dex
        bmi     @found                  ; X NONE: none
        ldy     title_x,x
        dey
        cpy     column
        beq     @check
        bcs     @title
@check:
        ; Up to the cell after it.
        lda     title_x,x
        clc
        adc     title_len,x
        cmp     column
        bcc     @title
@found:
        txa
        rts

; ------------------------------------------------------------------------
; Turns a C= key into the command of the enabled item with that letter
; in the bar's menus; else leaves it.
; ------------------------------------------------------------------------
shortcut:
        jsr     collect_menus
        lda     event + EVENT_CODE
        ora     #$20
        sta     column
        ldx     #0
@menu:
        cpx     menu_count
        beq     @done
        jsr     menu_to_r3
        ldy     #MENU_COUNT
        lda     (r3),y
        beq     @next_menu
        sta     count
        ldy     #MENU_ITEMS
@item:
        iny
        lda     (r3),y                  ; ITEM_KEY
        dey
        cmp     column
        bne     @next_item
        lda     (r3),y                  ; ITEM_COMMAND
        beq     @next_item
        stx     item_x
        sty     width
        pha
        jsr     command_enabled
        pla
        ldx     item_x
        ldy     width
        bcs     command_event
@next_item:
        iny
        iny
        iny
        iny
        dec     count
        bne     @item
@next_menu:
        inx
        bne     @menu                   ; always
@done:
        rts

; ------------------------------------------------------------------------
; Makes event EV_COMMAND, with no info.
;
; @param A  the command
; ------------------------------------------------------------------------
command_event:
        sta     event + EVENT_COMMAND
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     #0
        sta     event + EVENT_INFO
        sta     event + EVENT_INFO + 1
        rts

; ------------------------------------------------------------------------
; Does nothing: menu_idle's first value.
; ------------------------------------------------------------------------
no_idle:
        rts

; ------------------------------------------------------------------------
; Acts on one event while a menu is open.
;
; @return C  set when the menu has closed
; ------------------------------------------------------------------------
menu_event:
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     mouse_down
        cmp     #EV_MOUSE_UP
        beq     mouse_up
        cmp     #EV_KEY_DOWN
        beq     menu_key
        cmp     #EV_MOUSE_MOVE
        bne     @stay
        jsr     track
@stay:
        clc
        rts

; ------------------------------------------------------------------------
; A press while a menu is open: on the box it is held to choose; on
; another title that menu opens; anywhere else, the open title included,
; the menu closes.
;
; @return C  set when the menu has closed
; ------------------------------------------------------------------------
mouse_down:
        lda     #0
        sta     fresh
        lda     event + EVENT_ROW
        bne     @not_bar
        lda     event + EVENT_COLUMN
        jsr     title_at
        bmi     close_menu
        cmp     open
        beq     close_menu
        jsr     switch_menu
        inc     fresh
        clc
        rts

@not_bar:
        jsr     track
        cmp     #2
        bne     close_menu
        clc
        rts

; ------------------------------------------------------------------------
; Closes the open menu, restoring the cells under its box.
;
; @return C  set
; ------------------------------------------------------------------------
close_menu:
        jsr     restore_box
        lda     #NONE
        sta     bar_open
        jsr     draw_bar_now
        sec
        rts

; ------------------------------------------------------------------------
; A release: over an enabled item, chooses it; over the title just
; pressed, the menu stays open to be clicked in; else the menu closes.
;
; @return C  set when the menu has closed
; ------------------------------------------------------------------------
mouse_up:
        jsr     track
        cmp     #2
        beq     @item
        cmp     #1
        bne     close_menu
        lda     fresh
        beq     close_menu
        dec     fresh                   ; 1 to 0
        clc
        rts

@item:
        lda     selected
        bmi     close_menu              ; NONE
        ; Falls through to choose.

; ------------------------------------------------------------------------
; Closes the menu and makes the chosen item's command the next event.
;
; @return C  set: the menu has closed
; ------------------------------------------------------------------------
choose:
        ldx     selected
        jsr     item_enabled            ; points r2 at it
        ldy     #ITEM_COMMAND
        lda     (r2),y
        pha
        jsr     close_menu
        pla
        jsr     command_event
        jsr     put_event
        sec
        rts

; ------------------------------------------------------------------------
; A key while a menu is open: left and right change menu, up and down
; change item, RETURN chooses, RUN/STOP and F1 close.
;
; @return C  set when the menu has closed
; ------------------------------------------------------------------------
menu_key:
        lda     event + EVENT_CODE
        cmp     #KEY_RETURN
        beq     @return
        cmp     #KEY_STOP
        beq     close_menu
        cmp     #KEY_F1
        beq     close_menu
        cmp     #KEY_LEFT
        beq     @left
        cmp     #KEY_RIGHT
        beq     @right
        cmp     #KEY_UP
        beq     @up
        cmp     #KEY_DOWN
        bne     @stay
        lda     #1
        .byte   $2C                     ; BIT abs: skips the LDA #$FF
@up:
        lda     #$FF
        jsr     step_selection
@stay:
        clc
        rts

@return:
        lda     selected
        bmi     @stay                   ; NONE
        bpl     choose                  ; always

@left:
        ldx     open
        bne     @before
        ldx     menu_count
@before:
        dex
        bpl     @switch                 ; always
@right:
        ldx     open
        inx
        cpx     menu_count
        bne     @switch
        ldx     #0
@switch:
        lda     #1
        sta     keyboard
        txa
        jsr     switch_menu
        clc
        rts

; ------------------------------------------------------------------------
; Follows the pointer while a menu is open: another title on the bar
; opens its menu; on the box, the enabled item under it is highlighted.
;
; @return A  0 outside, 1 on the bar, 2 on the box
; ------------------------------------------------------------------------
track:
        lda     event + EVENT_ROW
        bne     @box
        lda     event + EVENT_COLUMN
        jsr     title_at
        bmi     @bar
        cmp     open
        beq     @bar
        jsr     switch_menu
@bar:
        lda     #1
        .byte   $2C                     ; BIT abs: skips the LDA #0
@outside:
        lda     #0
        ldx     #NONE
@result:
        ; Highlights item X, and returns A.
        pha
        txa
        jsr     select_item
        pla
        rts

@box:
        ; Between the box's sides and on an item row?
        lda     event + EVENT_COLUMN
        clc
        sbc     box_x                   ; less 1: the left side is below 0
        bcc     @outside
        adc     #1                      ; C set: + 2; the right side box_w
        cmp     box_w
        bcs     @outside
        lda     event + EVENT_ROW
        sec
        sbc     #BOX_Y + 1
        cmp     item_count
        bcs     @outside

        tax
        jsr     item_enabled
        bcs     @enabled
        ldx     #NONE
@enabled:
        lda     #2
        bne     @result                 ; always

; ------------------------------------------------------------------------
; Points r2 at item X of the open menu.
;
; @param X  the item
; ------------------------------------------------------------------------
item_to_r2:
        txa
        asl     a                       ; no carry: X is small
        asl     a
        adc     #MENU_ITEMS
        adc     r3
        sta     r2
        lda     r3+1
        adc     #0
        sta     r2+1
        rts

; ------------------------------------------------------------------------
; Tells whether item X of the open menu can be chosen: not a separator,
; its command enabled. Keeps X; points r3 at the menu, r2 at the item.
;
; @param X  the item
; @return C  set when it can
; ------------------------------------------------------------------------
item_enabled:
        stx     item_x
        ldx     open
        jsr     menu_to_r3
        ldx     item_x
        jsr     item_to_r2
        ldy     #ITEM_COMMAND
        lda     (r2),y
        beq     @no
        jsr     command_enabled
        ldx     item_x
        rts
@no:
        clc
        rts

; ------------------------------------------------------------------------
; Opens another menu in place of the open one.
;
; @param A  the menu
; ------------------------------------------------------------------------
switch_menu:
        pha
        jsr     restore_box
        pla
        ; fall through

; ------------------------------------------------------------------------
; Opens a menu: its title shown open, the cells under its box saved and
; the box drawn; with the keys, its first enabled item highlighted.
;
; @param A  the menu
; ------------------------------------------------------------------------
open_menu:
        sta     open
        sta     bar_open
        jsr     draw_bar_now
        jsr     place_box
        jsr     save_box
        lda     #NONE
        sta     selected
        jsr     draw_box
        lda     keyboard
        beq     step_done
        ; 1: falls through to step_selection, down to the first.

; ------------------------------------------------------------------------
; Moves the highlight to the next enabled item up or down, wrapping.
;
; @param A  1 down, $FF up
; ------------------------------------------------------------------------
step_selection:
        sta     direction
        lda     item_count
        sta     count
        ldx     selected
        bpl     @step
        ldx     #$FF                    ; down from before the first
        lda     direction
        bpl     @step
        ldx     item_count              ; up from after the last
@step:
        txa
        clc
        adc     direction
        tax
        bpl     @not_above
        ldx     item_count
        dex
@not_above:
        cpx     item_count
        bcc     @in
        ldx     #0
@in:
        jsr     item_enabled
        bcs     step_found
        dec     count
        bne     @step
step_done:
        rts
step_found:
        txa
        ; Falls through to select_item.

; ------------------------------------------------------------------------
; Moves the highlight, redrawing the old and new items.
;
; @param A  the item, or NONE
; ------------------------------------------------------------------------
select_item:
        cmp     selected
        beq     @done
        ldx     selected
        sta     selected
        bmi     @new                    ; was NONE
        jsr     draw_item
@new:
        ldx     selected
        bpl     draw_item
@done:
        rts

; ------------------------------------------------------------------------
; Draws an item of the open box, grey when disabled and reversed white
; when highlighted; or a separator.
;
; @param X  the item
; ------------------------------------------------------------------------
draw_item:
        stx     item_row
        jsr     item_enabled            ; points r2 at it
        lda     #COLOR_LIGHTBLUE
        bcs     @ink
        lda     #COLOR_GREY
@ink:
        sta     ink
        ldy     #ITEM_COMMAND
        lda     (r2),y
        bne     @item

        lda     #CH_TEELEFT
        ldx     #CH_HLINE
        ldy     #CH_TEERIGHT
        jsr     line_to_buffer
        bmi     @put                    ; always: it leaves X $FF

@item:
        lda     #CH_VLINE
        ldx     #' '
        ldy     #CH_VLINE
        jsr     line_to_buffer
        jsr     item_text_to_buffer
        lda     item_row
        cmp     selected
        bne     @put
        jsr     reverse_inside
@put:
        ldx     item_row
        inx
        txa
        jmp     put_box_row

; ------------------------------------------------------------------------
; Draws the bar at once. No box may be open: drawing the bar may draw the
; row below it too.
; ------------------------------------------------------------------------
draw_bar_now:
        jsr     redraw_menu_bar
        jmp     redraw

; ------------------------------------------------------------------------
; Places the open menu's box: as wide as its widest item and shortcut,
; under its title, kept on the screen with its shadow.
; ------------------------------------------------------------------------
place_box:
        ldx     open
        jsr     menu_to_r3
        ldy     #MENU_COUNT
        lda     (r3),y
        sta     item_count
        clc
        adc     #2
        sta     box_h

        ; The widest item, with 3 for a shortcut: C=, the letter, a space.
        ldx     #0
        stx     width
@item:
        cpx     item_count
        beq     @measured
        jsr     item_to_r2
        jsr     item_width
        cmp     width
        bcc     @next
        sta     width
@next:
        inx
        bne     @item
@measured:
        lda     width
        clc
        adc     #4                      ; the sides and a space inside each
        cmp     #BOX_W_MAX
        bcc     @fits
        lda     #BOX_W_MAX
@fits:
        sta     box_w

        ; From the cell before the title, the shadow kept on the screen.
        ldx     open
        ldy     title_x,x
        dey
        sty     box_x
        tya
        clc
        adc     box_w
        cmp     #40
        bcc     @done
        lda     #40 - 1                 ; C set
        sbc     box_w
        sta     box_x
@done:
        rts

; ------------------------------------------------------------------------
; Measures item r2: its text, and 3 for a shortcut. Keeps X.
;
; @return A  its width in cells
; ------------------------------------------------------------------------
item_width:
        jsr     item_text_to_r1
        ora     r1
        beq     @done                   ; no text: 0
        ldy     #ITEM_KEY
        lda     (r2),y
        cmp     #1                      ; C set when it has a key
        jsr     text_length
        bcc     @done
        adc     #3 - 1                  ; C set
@done:
        rts

; ------------------------------------------------------------------------
; Points r1 at the text of item r2.
;
; @return A  the text's high byte
; ------------------------------------------------------------------------
item_text_to_r1:
        ldy     #ITEM_TEXT
        lda     (r2),y
        sta     r1
        iny
        lda     (r2),y
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Points r2 and r3 at row A of the saved codes and colours, box_w + 1
; cells a row with the shadow's column. Keeps A.
;
; @param A  the row in the box
; ------------------------------------------------------------------------
point_at_saved:
        pha
        tax
        lda     #<saved_code
        sta     r2
        lda     #>saved_code
        sta     r2+1
@row:
        dex
        bmi     @colours
        lda     r2
        sec                             ; + box_w + 1
        adc     box_w
        sta     r2
        bcc     @row
        inc     r2+1
        bcs     @row
@colours:
        lda     r2
        clc
        adc     #<(saved_color - saved_code)
        sta     r3
        lda     r2+1
        adc     #>(saved_color - saved_code)
        sta     r3+1
        pla
        rts

; ------------------------------------------------------------------------
; Points r0 and r1 at row A of the box on the screen, r2 and r3 at the
; same saved row; or (point_at_box_screen) only r0 and r1. Leaves X the
; row on the screen, which with BOX_Y 1 is the next row in the box.
;
; @param A  the row in the box
; ------------------------------------------------------------------------
        .if BOX_Y <> 1
        .error "copy_box and draw_shadow take X as the next row in the box"
        .endif

point_at_box_row:
        jsr     point_at_saved
point_at_box_screen:
        clc
        adc     #BOX_Y
        ; Falls through to point_at_row.

; ------------------------------------------------------------------------
; Points r0 and r1 at row A, column box_x, in screen and colour RAM.
; Leaves X the row.
;
; @param A  the row
; ------------------------------------------------------------------------
point_at_row:
        tax
        lda     row_low,x
        clc
        adc     box_x
        sta     r0
        sta     r1
        lda     row_high,x
        adc     #0
        sta     r0+1
        clc
        adc     #>(COLOR_RAM - SCREEN)
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Puts back the cells saved under the box.
; ------------------------------------------------------------------------
restore_box:
        ldx     #1
        bne     copy_box                ; always

; ------------------------------------------------------------------------
; Saves the cells the box and its shadow cover.
; ------------------------------------------------------------------------
save_box:
        ldx     #0
        ; fall through

; ------------------------------------------------------------------------
; Saves the cells under the box and its shadow, or puts them back, row by
; row.
;
; @param X  0 to save them, 1 to put them back
; ------------------------------------------------------------------------
copy_box:
        stx     restoring
        lda     #0
@row:
        jsr     point_at_box_row        ; X the next row
        ldy     box_w
        lda     restoring
        bne     @back
@save:
        lda     (r0),y
        sta     (r2),y
        lda     (r1),y
        sta     (r3),y
        dey
        bpl     @save
        bmi     @next                   ; always
@back:
        lda     (r2),y
        sta     (r0),y
        lda     (r3),y
        sta     (r1),y
        dey
        bpl     @back
@next:
        txa
        cmp     box_h
        bcc     @row
        beq     @row                    ; the shadow's row too
        rts

; ------------------------------------------------------------------------
; Draws the box: its frame, every item, and its shadow.
; ------------------------------------------------------------------------
draw_box:
        lda     #CH_TOPLEFT
        ldx     #CH_HLINE
        ldy     #CH_TOPRIGHT
        jsr     line_to_buffer
        lda     #0
        jsr     put_box_row
        lda     #CH_BOTTOMLEFT
        ldx     #CH_HLINE
        ldy     #CH_BOTTOMRIGHT
        jsr     line_to_buffer
        ldx     box_h
        dex
        txa
        jsr     put_box_row

        ldx     item_count              ; the items, last first
@item:
        dex
        bmi     draw_shadow
        jsr     draw_item
        ldx     item_row
        bpl     @item                   ; always

; ------------------------------------------------------------------------
; Draws the box's shadow from the saved cells, reversed in black: a
; column to its right from its second row, and a row below from its
; second column. None on a full-screen application, whose reversed
; characters may be any shape.
; ------------------------------------------------------------------------
draw_shadow:
        lda     full_owner
        bne     shadow_done
        lda     #1
@column:
        jsr     point_at_box_row        ; X the next row
        ldy     box_w
        jsr     shadow_cell
        txa
        cmp     box_h
        bcc     @column
        beq     @column

        lda     box_h
        jsr     point_at_box_row
        ldy     #1
@row:
        jsr     shadow_cell
        iny
        cpy     box_w
        bcc     @row
shadow_done:
        rts

; ------------------------------------------------------------------------
; Writes one shadow cell: the saved cell at column Y, reversed in black.
; Keeps Y.
;
; @param Y  the column in the box
; ------------------------------------------------------------------------
shadow_cell:
        lda     (r2),y
        ora     #REVERSED
        sta     (r0),y
        lda     #COLOR_BLACK
        sta     (r1),y
        rts

; ------------------------------------------------------------------------
; Puts item r2's text and shortcut in the draw buffer, in colour ink.
; ------------------------------------------------------------------------
item_text_to_buffer:
        jsr     item_text_to_r1
        ldx     #2
        ldy     #0
@char:
        lda     (r1),y
        beq     @key
        cpx     box_w
        bcs     @key
        sta     buf_code,x
        lda     ink
        sta     buf_color,x
        inx
        iny
        bne     @char

@key:
        ldy     #ITEM_KEY
        lda     (r2),y
        beq     @done
        and     #$DF                    ; shown in capitals
        ldx     box_w
        dex
        dex
        dex
        sta     buf_code,x
        lda     #CH_CBM
        sta     buf_code - 1,x
        lda     ink
        sta     buf_color,x
        sta     buf_color - 1,x
@done:
        rts

; ------------------------------------------------------------------------
; Gives the colour of what is chosen: white, or black when a full-screen
; application made the paper white. Keeps X and Y.
;
; @return A  the colour
; ------------------------------------------------------------------------
chosen_ink:
        lda     VIC_PAPER
        and     #$0F
        eor     #COLOR_WHITE
        beq     @black
        lda     #COLOR_WHITE
@black:
        .assert COLOR_BLACK = 0, error
        rts

; ------------------------------------------------------------------------
; Reverses the cells between the box's sides, in chosen_ink: the highlight.
; ------------------------------------------------------------------------
reverse_inside:
        ldx     box_w
        dex
        dex
@cell:
        lda     buf_code,x
        ora     #REVERSED
        sta     buf_code,x
        jsr     chosen_ink
        sta     buf_color,x
        dex
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Puts a line across the box's width in the draw buffer, light blue.
;
; @param A  the left end
; @param X  the middle
; @param Y  the right end
; ------------------------------------------------------------------------
line_to_buffer:
        sta     buf_code
        tya
        ldy     box_w
        dey
        sta     buf_code,y
        txa
@middle:
        dey
        beq     @colour
        sta     buf_code,y
        bne     @middle                 ; always
@colour:
        ldx     box_w
        dex
        lda     #COLOR_LIGHTBLUE
@cell:
        sta     buf_color,x
        dex
        bpl     @cell
        rts

; ------------------------------------------------------------------------
; Writes the draw buffer to a row of the box on the screen.
;
; @param A  the row in the box
; ------------------------------------------------------------------------
put_box_row:
        jsr     point_at_box_screen
        ldy     #0
@cell:
        lda     buf_code,y
        sta     (r0),y
        lda     buf_color,y
        sta     (r1),y
        iny
        cpy     box_w
        bne     @cell
        rts
