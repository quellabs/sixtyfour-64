; The list box widget, LISTBOX (docs/plan.md, "Widgets", "Step 7f"), as
; Turbo Vision's TListBox: what it is and how it is used is in
; sdk/listbox.inc. It needs SCROLLBAR, whose SB_SET it finds the first
; time it moves a bar.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "scrollbar.inc"
        .include "listbox.inc"

        .segment "TAG"

        WIDGET  1, classes, entries, "LISTBOX", "SCROLLBAR"

        .segment "RODATA"

classes:
        .word   draw_list, list_handle_event, list_set_state
        .word   view_change_bounds, view_valid, view_shutdown
bar_name:
        .byte   "SCROLLBAR", 0

        .segment "CODE"

entries:
        jmp     new_list

        .segment "DATA"

bar_set:
        jmp     $0000                   ; the scroll bar's SB_SET, found each time

        .segment "BSS"

; The list box's fields, while worked on, in the record's order.
items:      .res 2
count:      .res 2
top:        .res 2
focused:    .res 2
FIELDS = * - items

width:      .res 1
height:     .res 1
want:       .res 2              ; the item to focus
row:        .res 1              ; draw_list's
item:       .res 2
bits:       .res 1
letter:     .res 1              ; find_letter's
tries:      .res 2

        .segment "CODE"

; ------------------------------------------------------------------------
; LB_NEW_LIST: gives the list box a list, shown from its first item, the
; first focused, and draws it.
;
; @param r1  the table of the items' texts
; @param A   how many, low byte (X high byte)
; ------------------------------------------------------------------------
new_list:
        sta     count
        stx     count + 1
        lda     r1
        sta     items
        lda     r1 + 1
        sta     items + 1
        lda     #0
        sta     top
        sta     top + 1
        sta     focused
        sta     focused + 1
        jsr     store_fields
        jsr     load_fields
        jsr     set_bar
        jmp     draw_view

; ------------------------------------------------------------------------
; Copies the record's fields into the variables, and its size.
; ------------------------------------------------------------------------
load_fields:
        ldy     #LB_ITEMS
        ldx     #0
@copy:
        lda     (self),y
        sta     items,x
        iny
        inx
        cpx     #FIELDS
        bne     @copy
        ldy     #V_W
        lda     (self),y
        sta     width
        iny
        lda     (self),y
        sta     height
        rts

; ------------------------------------------------------------------------
; Copies the variables back into the record.
; ------------------------------------------------------------------------
store_fields:
        ldy     #LB_ITEMS
        ldx     #0
@copy:
        lda     items,x
        sta     (self),y
        iny
        inx
        cpx     #FIELDS
        bne     @copy
        rts

; ------------------------------------------------------------------------
; Draws the list: an item a row from the first shown, the focused one
; reversed: white while the list has the focus, light blue otherwise.
; ------------------------------------------------------------------------
draw_list:
        jsr     load_fields
        lda     #0
        sta     row
@row:
        lda     row
        clc
        adc     top
        sta     item
        lda     top + 1
        adc     #0
        sta     item + 1
        jsr     row_look

        ; A blank row, then the item's text after a space.
        lda     #0
        sta     buf_at
        lda     #' '
        ora     bits
        ldy     width
        jsr     buf_fill
        jsr     item_in_list
        bcs     @write
        jsr     item_text
        lda     #1
        sta     buf_at
        lda     bits
        jsr     buf_text
@write:
        lda     #0
        ldx     row
        ldy     width
        jsr     write_row
        inc     row
        lda     row
        cmp     height
        bcc     @row
        rts

; ------------------------------------------------------------------------
; How the row of item looks: reversed when it is the focused one.
;
; @return bits  REVERSED or 0; X the colour
; ------------------------------------------------------------------------
row_look:
        lda     #0
        sta     bits
        ldx     #COLOR_WHITE
        lda     item
        cmp     focused
        bne     @done
        lda     item + 1
        cmp     focused + 1
        bne     @done
        lda     #REVERSED
        sta     bits
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        bne     @done
        ldx     #COLOR_LIGHTBLUE
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether item is in the list.
;
; @return C  set when it is not (past its end). Keeps X.
; ------------------------------------------------------------------------
item_in_list:
        lda     item
        cmp     count
        lda     item + 1
        sbc     count + 1
        rts

; ------------------------------------------------------------------------
; Points r0 at item's text. Keeps X.
; ------------------------------------------------------------------------
item_text:
        lda     item
        asl     a
        sta     r0
        lda     item + 1
        rol     a
        sta     r0 + 1
        lda     r0
        clc
        adc     items
        sta     r0
        lda     r0 + 1
        adc     items + 1
        sta     r0 + 1
        ldy     #0
        lda     (r0),y
        pha
        iny
        lda     (r0),y
        sta     r0 + 1
        pla
        sta     r0
        rts

; ------------------------------------------------------------------------
; A click, a key or the scroll bar: moves the focus, or selects.
; ------------------------------------------------------------------------
list_handle_event:
        jsr     view_handle_event
        jsr     load_fields
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     click
        cmp     #EV_KEY_DOWN
        beq     key
        cmp     #EV_BROADCAST
        beq     broadcast
        rts

; ------------------------------------------------------------------------
; A click focuses the item clicked; a double click selects it too.
; ------------------------------------------------------------------------
click:
        jsr     mouse_rel
        lda     rel_y
        clc
        adc     top
        sta     want
        lda     top + 1
        adc     #0
        sta     want + 1
        lda     want
        cmp     count
        lda     want + 1
        sbc     count + 1
        bcs     @taken                  ; below the last item
        jsr     focus_item
        lda     event + EVENT_BUTTONS
        and     #BUTTON_DOUBLE
        beq     @taken
        jsr     select_item
@taken:
        jmp     clear_event

; ------------------------------------------------------------------------
; The scroll bar moved: its value is the item to focus.
; ------------------------------------------------------------------------
broadcast:
        lda     event + EVENT_COMMAND
        cmp     #CM_SCROLLBAR_CHANGED
        bne     @done
        ldy     #LB_BAR
        lda     (self),y
        cmp     event + EVENT_INFO
        bne     @done
        iny
        lda     (self),y
        cmp     event + EVENT_INFO + 1
        bne     @done
        sta     r0 + 1
        lda     event + EVENT_INFO
        sta     r0
        ldy     #SB_VALUE
        lda     (r0),y
        sta     want
        iny
        lda     (r0),y
        sta     want + 1
        jmp     focus_item
@done:
        rts

; ------------------------------------------------------------------------
; The keys: the cursor keys, HOME and CLR move the focus, SPACE selects,
; a letter finds the next item starting with it. With C= they are the
; menus'.
; ------------------------------------------------------------------------
key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        lda     focused
        sta     want
        lda     focused + 1
        sta     want + 1
        lda     event + EVENT_CODE
        cmp     #KEY_UP
        beq     @up
        cmp     #KEY_DOWN
        beq     @down
        cmp     #KEY_HOME
        beq     @first
        cmp     #KEY_CLEAR
        beq     @last
        cmp     #' '
        beq     @select
        jsr     find_letter
        bcc     @focus
@done:
        rts

@up:
        lda     want
        ora     want + 1
        beq     @taken
        lda     want
        bne     @low
        dec     want + 1
@low:
        dec     want
        jmp     @focus
@down:
        inc     want
        bne     @focus
        inc     want + 1
        bne     @focus
@first:
        lda     #0
        sta     want
        sta     want + 1
        beq     @focus
@last:
        lda     #$FF
        sta     want
        sta     want + 1
@focus:
        jsr     focus_item
@taken:
        jmp     clear_event
@select:
        jsr     select_item
        jmp     clear_event

; ------------------------------------------------------------------------
; Finds the next item after the focused one, round the list, whose text
; starts with the letter typed (upper and lower case alike).
;
; @param A  the key's code
; @return C  set when it is no letter or no item starts with it; else
;            want is the item
; ------------------------------------------------------------------------
find_letter:
        jsr     upper
        cmp     #'A'
        bcc     @none
        cmp     #'Z' + 1
        bcs     @none
        sta     letter
        lda     count
        sta     tries
        lda     count + 1
        sta     tries + 1
@try:
        lda     tries
        ora     tries + 1
        beq     @none
        lda     tries
        bne     @count
        dec     tries + 1
@count:
        dec     tries

        ; The next item, the first after the last.
        inc     want
        bne     @wrap
        inc     want + 1
@wrap:
        lda     want
        cmp     count
        lda     want + 1
        sbc     count + 1
        bcc     @look
        lda     #0
        sta     want
        sta     want + 1
@look:
        lda     want
        sta     item
        lda     want + 1
        sta     item + 1
        jsr     item_text
        ldy     #0
        lda     (r0),y
        jsr     upper
        cmp     letter
        bne     @try
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Gives a letter in upper case; other codes as they are.
;
; @param A  the code
; @return A  it, upper case
; ------------------------------------------------------------------------
upper:
        cmp     #'a'
        bcc     @done
        cmp     #'z' + 1
        bcs     @done
        and     #$DF
@done:
        rts

; ------------------------------------------------------------------------
; Focuses the item want (the last when past it), scrolls it into sight,
; draws the list, moves the bar and tells the owner.
; ------------------------------------------------------------------------
focus_item:
        lda     count
        ora     count + 1
        beq     @done
        lda     want
        cmp     count
        lda     want + 1
        sbc     count + 1
        bcc     @in
        ldx     count + 1
        ldy     count
        bne     @low
        dex
@low:
        dey
        sty     want
        stx     want + 1
@in:
        lda     want
        sta     focused
        lda     want + 1
        sta     focused + 1
        jsr     into_sight
        jsr     store_fields
        jsr     draw_view
        jsr     set_bar
        ldx     #CM_LIST_ITEM_FOCUSED
        jmp     tell_owner
@done:
        rts

; ------------------------------------------------------------------------
; Moves the first item shown so that the focused one is in sight.
; ------------------------------------------------------------------------
into_sight:
        ; Above the first: it becomes the first.
        lda     focused
        cmp     top
        lda     focused + 1
        sbc     top + 1
        bcs     @below
        lda     focused
        sta     top
        lda     focused + 1
        sta     top + 1
        rts

        ; At or past the first after the last shown: the last shown.
@below:
        lda     top
        clc
        adc     height
        tax
        lda     top + 1
        adc     #0
        tay
        cpx     focused
        tya
        sbc     focused + 1
        bcc     @move
        bne     @done
        cpx     focused
        bne     @done
@move:
        lda     focused
        sec
        sbc     height
        tax
        lda     focused + 1
        sbc     #0
        tay
        inx
        bne     @store
        iny
@store:
        stx     top
        sty     top + 1
@done:
        rts

; ------------------------------------------------------------------------
; Selects the focused item: tells the owner.
; ------------------------------------------------------------------------
select_item:
        lda     count
        ora     count + 1
        beq     @done
        ldx     #CM_LIST_ITEM_SELECTED
        jmp     tell_owner
@done:
        rts

; ------------------------------------------------------------------------
; Sets the scroll bar, if the list has one: its value the focused item,
; its highest the last, a page the rows shown less one.
; ------------------------------------------------------------------------
set_bar:
        ldy     #LB_BAR + 1
        lda     (self),y
        beq     @done

        ; Found each time: SCROLLBAR may have been read again elsewhere
        ; while this widget waited unused in memory.
        lda     #<bar_name
        ldx     #>bar_name
        jsr     widget_find
        bcs     @done
        sta     bar_set + 1
        stx     bar_set + 2

        ; The highest: the last item, or 0.
        lda     count
        sec
        sbc     #1
        sta     r1
        lda     count + 1
        sbc     #0
        sta     r1 + 1
        bcs     @call
        lda     #0
        sta     r1
        sta     r1 + 1
@call:
        lda     self + 1
        pha
        lda     self
        pha
        ldy     #LB_BAR
        lda     (self),y
        tax
        iny
        lda     (self),y
        sta     self + 1
        stx     self
        ldy     height
        dey
        lda     focused
        ldx     focused + 1
        jsr     bar_set
        pla
        sta     self
        pla
        sta     self + 1
@done:
        rts

; ------------------------------------------------------------------------
; Broadcasts a command to the list's owner, with the list as the info.
;
; @param X  the command
; ------------------------------------------------------------------------
tell_owner:
        lda     self
        sta     r1
        lda     self + 1
        sta     r1 + 1
        pha
        lda     self
        pha
        ldy     #V_OWNER
        lda     (r1),y
        sta     self
        iny
        lda     (r1),y
        sta     self + 1
        lda     #EV_BROADCAST
        jsr     send_message
        pla
        sta     self
        pla
        sta     self + 1
        rts

; ------------------------------------------------------------------------
; Draws the list again when it gets or loses the focus, which changes the
; focused item's colour.
;
; @param A  the SF_ bit
; @param X  0 to clear it, else set it
; ------------------------------------------------------------------------
list_set_state:
        pha
        jsr     view_set_state
        pla
        cmp     #SF_FOCUSED
        bne     @done
        jmp     draw_view
@done:
        rts
