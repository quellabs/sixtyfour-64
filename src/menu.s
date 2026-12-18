; The menu bar and its menus (docs/plan.md, "The menu bar, Lisa and Mac
; style", "Step 5"), as Turbo Vision's TMenuBar and TMenuBox with the
; Mac's ways.
;
; The bar shows the system menu (=) and then the active window's menus,
; or the default list when no window is active. A menu box is drawn
; straight onto the screen, in front of everything, after the cells it
; and its shadow cover are saved; closing it puts them back, so nothing
; under it is drawn again.
;
; The mouse: press a title, drag to an item and let go; or click a title
; and click an item. The keys: F1 opens the bar, the cursor keys move,
; RETURN chooses, RUN/STOP closes; C= with an item's letter chooses it
; without opening the menu. A disabled item is grey and cannot be chosen.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"
        .include "window.inc"
        .include "menu.inc"

        .export menu_bar_class, the_menu_bar, the_desktop, default_menus
        .export system_menu, quit_text
        .export redraw_menu_bar, menu_idle

        .importzp r0, r1, r2, r3, self, event
        .import view_set_state, view_change_bounds, view_valid, view_shutdown
        .import clear_event, draw_view, put_event, queue_get, redraw
        .import dirty_count, command_enabled
        .import buf_at, buf_fill, buf_code, buf_color, write_row
        .import row_low, row_high

NONE            = $FF           ; no menu open, no item chosen
BOX_W_MAX       = 24            ; the widest a box may be
SAVE_SIZE       = (BOX_W_MAX + 1) * (ITEMS_MAX + 3)
FIRST_TITLE     = 4             ; where the window's menus start on the bar

        .segment "RODATA"

menu_bar_class:
        .word   draw_menu_bar, menu_bar_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

system_title:   .byte CH_SYSTEM, 0
about_text:     .byte "About SIXTYFOUR/64", 0
quit_text:      .byte "Quit", 0

        .segment "DATA"

; The system menu (docs/plan.md, "The menu bar"): About, the running
; applications (app.s writes them in), Quit.
system_menu:
        .word   system_title
        .byte   3
        ITEM    CM_ABOUT, 0, about_text
        SEPARATOR
        ITEM    CM_QUIT, 'q', quit_text
        .res    (ITEMS_MAX - 3) * ITEM_SIZE

        .segment "BSS"

the_menu_bar:  .res 2           ; the bar's view, the desktop, and the list
the_desktop:   .res 2           ; shown when no window is active: set by
default_menus: .res 2           ; whoever puts the program together

menus_low:     .res MENUS_MAX   ; the bar's menus now, the system's first
menus_high:    .res MENUS_MAX
title_x:       .res MENUS_MAX   ; where each title is on the bar
title_len:     .res MENUS_MAX
menu_count:    .res 1

open:          .res 1           ; the menu whose box is open
selected:      .res 1           ; its item shown chosen, or NONE
item_count:    .res 1
box_x:         .res 1           ; the box on the screen, frame included
box_y:         .res 1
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
line_mid:      .res 1           ; line_to_buffer's
line_right:    .res 1
item_row:      .res 1           ; draw_item's
shadow_row:    .res 1           ; draw_shadow's
saved_code:    .res SAVE_SIZE   ; the cells under the box and its shadow
saved_color:   .res SAVE_SIZE

        .segment "DATA"

bar_open:      .byte NONE       ; the title shown open, or NONE

; ------------------------------------------------------------------------
; Calls the routine at menu_idle while a menu waits for an event, as
; TProgram::idle. menu_idle is this JMP's address, written by whoever
; wants the calls (a JMP (vector) would fail with the vector at $xxFF).
; ------------------------------------------------------------------------
idle:
        jmp     no_idle
menu_idle = idle + 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Asks for the menu bar to be drawn again, as when another window becomes
; active. Keeps self.
; ------------------------------------------------------------------------
redraw_menu_bar:
        lda     the_menu_bar
        ora     the_menu_bar + 1
        beq     @done
        PUSH_SELF
        lda     the_menu_bar
        sta     self
        lda     the_menu_bar + 1
        sta     self+1
        jsr     draw_view
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Fills menus with the system menu and the active window's menus (or the
; default list), and lays their titles out on the bar.
; ------------------------------------------------------------------------
collect_menus:
        lda     #<system_menu
        sta     menus_low
        lda     #>system_menu
        sta     menus_high
        lda     #1
        sta     menu_count
        lda     #1
        sta     title_x
        sta     title_len

        jsr     active_list
        lda     r2
        ora     r2+1
        beq     @done
        ldy     #0
        lda     (r2),y
        sta     count
        lda     #FIRST_TITLE
        sta     column
@menu:
        lda     count
        beq     @done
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
        jsr     lay_out_title
        pla
        tay
        inc     menu_count
        dec     count
        jmp     @menu
@done:
        rts

; ------------------------------------------------------------------------
; Puts title X at column on the bar, and moves column past it.
;
; @param X  the menu
; ------------------------------------------------------------------------
lay_out_title:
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
        rts

; ------------------------------------------------------------------------
; Points r2 at the menu list shown: that of the frontmost window with one
; (a dialog has none, and leaves the bar to the window behind it), or the
; default.
; ------------------------------------------------------------------------
active_list:
        lda     default_menus
        sta     r2
        lda     default_menus + 1
        sta     r2+1
        lda     the_desktop
        sta     r3
        lda     the_desktop + 1
        sta     r3+1
        ora     r3
        beq     @done
        ldy     #G_FIRST

        ; The next view, front to back; a window (a group) with a list?
@link:
        lda     (r3),y
        tax
        iny
        lda     (r3),y
        beq     @done
        sta     r3+1
        stx     r3
        ldy     #V_OPTIONS
        lda     (r3),y
        and     #OF_GROUP
        beq     @next
        ldy     #W_MENU + 1
        lda     (r3),y
        beq     @next
        sta     r2+1
        dey
        lda     (r3),y
        sta     r2
@done:
        rts
@next:
        ldy     #V_NEXT
        bne     @link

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
; The length of the text r1. Keeps X.
;
; @return A  it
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
        lda     #0
        sta     buf_at
        lda     #' ' | REVERSED
        ldx     #COLOR_LIGHTBLUE
        ldy     #40
        jsr     buf_fill

        ldx     #0
@title:
        cpx     menu_count
        beq     @write
        jsr     put_title
        inx
        bne     @title
@write:
        lda     #0
        ldx     #0
        ldy     #40
        jmp     write_row

; ------------------------------------------------------------------------
; Puts title X in the draw buffer, with a cell either side white if it is
; the open one. Keeps X.
;
; @param X  the menu
; ------------------------------------------------------------------------
put_title:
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
        bne     @done
        lda     title_x,x
        sec
        sbc     #1
        tay
        lda     title_len,x
        clc
        adc     #2
        tax
        lda     #COLOR_WHITE
@white:
        sta     buf_color,y
        iny
        dex
        bne     @white
        ldx     count
@done:
        rts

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
        beq     @done
        jmp     shortcut

@keys:
        jsr     clear_event
        lda     #0
        ldx     #1
        jmp     run_menu

@click:
        jsr     collect_menus
        lda     event + EVENT_COLUMN
        jsr     title_at
        cmp     #NONE
        beq     @done
        pha
        jsr     clear_event
        pla
        ldx     #0
        jmp     run_menu
@done:
        rts

; ------------------------------------------------------------------------
; The title at a column of the bar.
;
; @param A  the column
; @return A  the menu, or NONE
; ------------------------------------------------------------------------
title_at:
        sta     column
        ldx     #0
@title:
        cpx     menu_count
        beq     @none
        lda     title_x,x
        sec
        sbc     #1
        cmp     column
        beq     @check
        bcs     @next
@check:
        ; Up to the cell after it.
        lda     title_x,x
        clc
        adc     title_len,x
        cmp     column
        bcs     @found
@next:
        inx
        bne     @title
@none:
        lda     #NONE
        rts
@found:
        txa
        rts

; ------------------------------------------------------------------------
; Turns a C= key into the command of the item with that letter, in the
; bar's menus, if it is enabled; else leaves it.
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
        sta     count
        ldy     #MENU_ITEMS
@item:
        lda     count
        beq     @next_menu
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
        bcc     @next_item
        sta     event + EVENT_COMMAND
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     #0
        sta     event + EVENT_INFO
        sta     event + EVENT_INFO + 1
        rts
@next_item:
        iny
        iny
        iny
        iny
        dec     count
        jmp     @item
@next_menu:
        inx
        jmp     @menu
@done:
        rts

; ------------------------------------------------------------------------
; Runs a menu until an item is chosen or the menu is closed: the event
; loop of TMenuView::execute. A chosen item's command is put in the queue
; for the active window. Keeps self.
;
; @param A  the menu to open
; @param X  0 when the mouse opened it (the button is held), 1 the keys
; ------------------------------------------------------------------------
run_menu:
        stx     keyboard
        pha
        PUSH_SELF
        lda     dirty_count
        beq     @drawn
        jsr     redraw
@drawn:
        POP_SELF
        lda     keyboard
        eor     #1
        sta     fresh
        pla
        jsr     open_menu

@event:
        jsr     queue_get
        bcc     @got
        jsr     idle
        jmp     @event
@got:
        jsr     menu_event
        bcc     @event

        ; The event was the menu's: no view gets it.
        jmp     clear_event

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
        cmp     #EV_MOUSE_MOVE
        beq     @move
        cmp     #EV_MOUSE_DOWN
        beq     @down
        cmp     #EV_MOUSE_UP
        beq     @up
        cmp     #EV_KEY_DOWN
        bne     @stay
        jmp     menu_key
@move:
        jsr     track
@stay:
        clc
        rts
@down:
        jmp     mouse_down
@up:
        jmp     mouse_up

; ------------------------------------------------------------------------
; The button goes down while a menu is open (clicked open): on the box it
; is held to choose; on another title that menu opens; on the open title,
; or anywhere else, the menu closes.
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
        cmp     #NONE
        beq     @close
        cmp     open
        beq     @close
        jsr     switch_menu
        lda     #1
        sta     fresh
        clc
        rts

@not_bar:
        jsr     track
        cmp     #2
        bne     @close
        clc
        rts
@close:
        jmp     close_menu

; ------------------------------------------------------------------------
; The button is let go: over an enabled item, that item is chosen; over
; the title it went down on, the menu stays open to be clicked in;
; anywhere else, the menu closes.
;
; @return C  set when the menu has closed
; ------------------------------------------------------------------------
mouse_up:
        jsr     track
        cmp     #2
        bne     @not_item
        lda     selected
        cmp     #NONE
        beq     @close
        jmp     choose

@not_item:
        cmp     #1
        bne     @close
        lda     fresh
        beq     @close
        lda     #0
        sta     fresh
        clc
        rts
@close:
        jmp     close_menu

; ------------------------------------------------------------------------
; Follows the pointer while a menu is open: on the bar, another title
; opens its menu; on the box, the enabled item under it is chosen.
;
; @return A  0 outside, 1 on the bar, 2 on the box
; ------------------------------------------------------------------------
track:
        lda     event + EVENT_ROW
        bne     @box
        lda     event + EVENT_COLUMN
        jsr     title_at
        cmp     #NONE
        beq     @bar
        cmp     open
        beq     @bar
        jsr     switch_menu
@bar:
        lda     #NONE
        jsr     select_item
        lda     #1
        rts

@box:
        ; Between the box's sides and on an item row?
        lda     event + EVENT_COLUMN
        sec
        sbc     box_x
        beq     @outside
        bcc     @outside
        clc
        adc     #1
        cmp     box_w
        bcs     @outside
        lda     event + EVENT_ROW
        sec
        sbc     box_y
        beq     @outside
        bcc     @outside
        sec
        sbc     #1
        cmp     item_count
        bcs     @outside

        ; That item, if it can be chosen.
        tax
        jsr     item_enabled
        bcs     @enabled
        ldx     #NONE
@enabled:
        txa
        jsr     select_item
        lda     #2
        rts
@outside:
        lda     #NONE
        jsr     select_item
        lda     #0
        rts

; ------------------------------------------------------------------------
; A key while a menu is open: left and right go to the menu beside it,
; up and down to the item above or below, RETURN chooses, RUN/STOP and
; F1 close.
;
; @return C  set when the menu has closed
; ------------------------------------------------------------------------
menu_key:
        lda     event + EVENT_CODE
        cmp     #KEY_RETURN
        beq     @return
        cmp     #KEY_STOP
        beq     @close
        cmp     #KEY_F1
        beq     @close
        cmp     #KEY_LEFT
        beq     @left
        cmp     #KEY_RIGHT
        beq     @right
        cmp     #KEY_UP
        beq     @up
        cmp     #KEY_DOWN
        beq     @down
        clc
        rts

@return:
        lda     selected
        cmp     #NONE
        beq     @stay
        jmp     choose
@close:
        jmp     close_menu

@left:
        ldx     open
        bne     @before
        ldx     menu_count
@before:
        dex
        jmp     @switch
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
@stay:
        clc
        rts

@up:
        lda     #$FF
        jsr     step_selection
        clc
        rts
@down:
        lda     #1
        jsr     step_selection
        clc
        rts

; ------------------------------------------------------------------------
; Moves the chosen item to the next enabled one up or down, round the
; ends.
;
; @param A  1 down, $FF up
; ------------------------------------------------------------------------
step_selection:
        sta     direction
        lda     item_count
        sta     count
        ldx     selected
        cpx     #NONE
        bne     @step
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
        bcs     @found
        dec     count
        bne     @step
        rts
@found:
        txa
        jmp     select_item

; ------------------------------------------------------------------------
; Closes the menu and puts its chosen item's command in the queue.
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
        sta     event + EVENT_COMMAND
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     #0
        sta     event + EVENT_INFO
        sta     event + EVENT_INFO + 1
        jsr     put_event
        sec
        rts

; ------------------------------------------------------------------------
; Points r2 at item X of the open menu.
;
; @param X  the item
; ------------------------------------------------------------------------
item_to_r2:
        txa
        asl     a
        asl     a
        clc
        adc     #MENU_ITEMS
        clc
        adc     r3
        sta     r2
        lda     r3+1
        adc     #0
        sta     r2+1
        rts

; ------------------------------------------------------------------------
; Tells whether item X of the open menu can be chosen: not a separator,
; and its command enabled. Keeps X; points r3 at the open menu.
;
; @param X  the item
; @return C  set when it can
; ------------------------------------------------------------------------
item_enabled:
        txa
        pha
        ldx     open
        jsr     menu_to_r3
        pla
        tax
        jsr     item_to_r2
        ldy     #ITEM_COMMAND
        lda     (r2),y
        beq     @no
        stx     item_x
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
; Opens a menu: its title shown open, its box saved under and drawn;
; with the keys, its first enabled item chosen.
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
        beq     @done
        lda     #1
        jmp     step_selection
@done:
        rts

; ------------------------------------------------------------------------
; Closes the open menu: the cells under its box back, its title shown
; closed.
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
; Draws the bar at once. No box may be open: drawing the bar may draw the
; row below it too.
; ------------------------------------------------------------------------
draw_bar_now:
        jsr     redraw_menu_bar
        PUSH_SELF
        jsr     redraw
        POP_SELF
        rts

; ------------------------------------------------------------------------
; Works out the open menu's box: as wide as its widest item, with room
; for a shortcut; under its title, kept on the screen with its shadow.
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
        lda     #1
        sta     box_y

        ; The widest item, with 3 for a shortcut: C=, the letter, a space.
        lda     #0
        sta     width
        ldx     #0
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

        ; Under the title, from the cell before it; but on the screen.
        ldx     open
        lda     title_x,x
        sec
        sbc     #1
        sta     box_x
        clc
        adc     box_w
        cmp     #40
        bcc     @done
        lda     #40 - 1
        sec
        sbc     box_w
        sta     box_x
@done:
        rts

; ------------------------------------------------------------------------
; The cells item r2 needs: its text, and 3 for a shortcut. Keeps X.
;
; @return A  it
; ------------------------------------------------------------------------
item_width:
        ldy     #ITEM_TEXT
        lda     (r2),y
        sta     r1
        iny
        lda     (r2),y
        sta     r1+1
        ora     r1
        beq     @none
        jsr     text_length
        ldy     #ITEM_KEY
        pha
        lda     (r2),y
        beq     @no_key
        pla
        clc
        adc     #3
        rts
@no_key:
        pla
        rts
@none:
        lda     #0
        rts

; ------------------------------------------------------------------------
; Points r0 and r1 at screen row A, column box_x, in screen and colour
; RAM.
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
; Points r2 and r3 at row A of the saved cells (codes and colours): each
; row is box_w + 1 cells, the shadow's column included. Keeps A.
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
; Points r0 and r1 at row A of the box on the screen, and r2 and r3 at the
; same row of the saved cells.
;
; @param A  the row in the box
; ------------------------------------------------------------------------
point_at_box_row:
        jsr     point_at_saved
        clc
        adc     box_y
        jmp     point_at_row

; ------------------------------------------------------------------------
; Saves the cells the box and its shadow cover, row by row.
; ------------------------------------------------------------------------
save_box:
        lda     #0
@row:
        sta     count
        jsr     point_at_box_row
        ldy     box_w
@cell:
        lda     (r0),y
        sta     (r2),y
        lda     (r1),y
        sta     (r3),y
        dey
        bpl     @cell
        lda     count
        clc
        adc     #1
        cmp     box_h
        bcc     @row
        beq     @row                    ; the shadow's row too
        rts

; ------------------------------------------------------------------------
; Puts back the cells saved under the box.
; ------------------------------------------------------------------------
restore_box:
        lda     #0
@row:
        sta     count
        jsr     point_at_box_row
        ldy     box_w
@cell:
        lda     (r2),y
        sta     (r0),y
        lda     (r3),y
        sta     (r1),y
        dey
        bpl     @cell
        lda     count
        clc
        adc     #1
        cmp     box_h
        bcc     @row
        beq     @row
        rts

; ------------------------------------------------------------------------
; Draws the box: its frame, every item, and its shadow over the saved
; cells (reversed, in black).
; ------------------------------------------------------------------------
draw_box:
        ; The top and bottom lines.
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

        ldx     #0
@item:
        cpx     item_count
        beq     @shadow
        txa
        pha
        jsr     draw_item
        pla
        tax
        inx
        bne     @item
@shadow:
        jmp     draw_shadow

; ------------------------------------------------------------------------
; Draws one item of the open box: its text and shortcut, grey when it
; cannot be chosen, reversed white when it is chosen; or a separator.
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
        jmp     @put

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
        lda     item_row
        clc
        adc     #1
        jmp     put_box_row

; ------------------------------------------------------------------------
; Puts item r2's text and shortcut in the draw buffer, in the colour in
; ink.
; ------------------------------------------------------------------------
item_text_to_buffer:
        ldy     #ITEM_TEXT
        lda     (r2),y
        sta     r1
        iny
        lda     (r2),y
        sta     r1+1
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
        pha
        lda     box_w
        sec
        sbc     #3
        tax
        pla
        sta     buf_code,x
        lda     ink
        sta     buf_color,x
        dex
        lda     #CH_CBM
        sta     buf_code,x
        lda     ink
        sta     buf_color,x
@done:
        rts

; ------------------------------------------------------------------------
; Makes the cells between the box's sides reversed and white: the chosen
; item.
; ------------------------------------------------------------------------
reverse_inside:
        ldx     box_w
        dex
        dex
@cell:
        lda     buf_code,x
        ora     #REVERSED
        sta     buf_code,x
        lda     #COLOR_WHITE
        sta     buf_color,x
        dex
        bne     @cell
        rts

; ------------------------------------------------------------------------
; Shows another item as chosen, drawing the old and the new one again.
;
; @param A  the item, or NONE
; ------------------------------------------------------------------------
select_item:
        cmp     selected
        beq     @done
        ldx     selected
        sta     selected
        cpx     #NONE
        beq     @new
        jsr     draw_item
@new:
        ldx     selected
        cpx     #NONE
        beq     @done
        jsr     draw_item
@done:
        rts

; ------------------------------------------------------------------------
; Puts a line across the box's width in the draw buffer, light blue.
;
; @param A  the left end
; @param X  the middle
; @param Y  the right end
; ------------------------------------------------------------------------
line_to_buffer:
        sty     line_right
        stx     line_mid
        sta     buf_code
        ldx     box_w
        dex
        lda     line_right
        sta     buf_code,x
@middle:
        dex
        beq     @colour
        lda     line_mid
        sta     buf_code,x
        jmp     @middle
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
        clc
        adc     box_y
        jsr     point_at_row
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

; ------------------------------------------------------------------------
; Draws the box's shadow over the saved cells: a column right of it from
; its second row, and a row below it from its second column; each cell
; reversed, in black (docs/plan.md, "Drop shadows").
; ------------------------------------------------------------------------
draw_shadow:
        lda     #1
@column:
        sta     shadow_row
        jsr     point_at_box_row
        ldy     box_w
        jsr     shadow_cell
        lda     shadow_row
        clc
        adc     #1
        cmp     box_h
        bcc     @column
        beq     @column

        ; The row below, from the second column.
        lda     box_h
        jsr     point_at_box_row
        ldy     #1
@row:
        jsr     shadow_cell
        iny
        cpy     box_w
        bcc     @row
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
