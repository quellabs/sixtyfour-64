; Check boxes and radio buttons, as Turbo Vision's TCluster, an item a
; row. Check boxes keep a bit an item in CL_VALUE, radio buttons the
; chosen item. With the focus, up and down move the cursor (radio buttons
; choose as they go) and SPACE checks or chooses; an item's letter or a
; click does it at once.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "controls.inc"

        .export draw_cluster, cluster_handle_event

        .importzp r1, self, event
        .import view_handle_event, view_change_bounds, view_valid
        .import view_shutdown, clear_event, draw_view, select
        .import buf_at, buf_fill, buf_code, write_row
        .import put_marked, key_matches, owner_phase, mouse_rel, rel_y
        .import field_to_r1
        .import mark_ink, mark_hot, mark_bits, mark_end, focus_set_state

        .segment "RODATA"


bits:   .byte   1, 2, 4, 8, 16, 32, 64, 128

        .segment "BSS"

item:   .res 1                  ; the item being drawn or looked at

        .segment "CODE"

; ------------------------------------------------------------------------
; Draws every item, the last first: its box or circle, its mark and its
; text.
; ------------------------------------------------------------------------
draw_cluster:
        ldy     #CL_COUNT
        lda     (self),y
        sta     item
@item:
        dec     item
        bmi     @done
        jsr     draw_item
        jmp     @item
@done:
        rts

; ------------------------------------------------------------------------
; Draws the item in item.
; ------------------------------------------------------------------------
draw_item:
        ; White when it has the cursor and the cluster the focus.
        ldx     #COLOR_LIGHTBLUE
        ldy     #V_STATE
        lda     (self),y
        and     #SF_FOCUSED
        beq     @ink
        ldy     #CL_SEL
        lda     (self),y
        cmp     item
        bne     @ink
        ldx     #COLOR_WHITE
@ink:
        stx     mark_ink
        lda     #COLOR_WHITE
        sta     mark_hot
        lda     #0
        sta     buf_at
        sta     mark_bits
        ldy     #V_W
        lda     (self),y
        sta     mark_end
        tay
        lda     #' '
        jsr     buf_fill

        jsr     put_box
        lda     #5
        sta     buf_at
        jsr     item_text
        jsr     put_marked

        ldy     mark_end                ; self's width
        lda     #0
        ldx     item
        jmp     write_row

; ------------------------------------------------------------------------
; Puts the item's [X] or (*) in the draw buffer, from column 1: the mark
; only when the item is checked, or the chosen one.
; ------------------------------------------------------------------------
put_box:
        ldy     #CL_KIND
        lda     (self),y
        bne     @radio
        ldx     item
        ldy     #CL_VALUE
        lda     (self),y
        and     bits,x
        eor     bits,x                  ; 0 when checked
        cmp     #1                      ; C clear when checked
        lda     #CH_CHECK
        ldx     #'['
        ldy     #']'
        bne     @put                    ; always
@radio:
        ldy     #CL_VALUE
        lda     (self),y
        eor     item                    ; 0 when chosen
        cmp     #1                      ; C clear when chosen
        lda     #CH_BULLET
        ldx     #'('
        ldy     #')'
@put:
        stx     buf_code + 1
        sty     buf_code + 3
        bcs     @done
        sta     buf_code + 2
@done:
        rts

; ------------------------------------------------------------------------
; Points r1 at the item's text.
; ------------------------------------------------------------------------
item_text:
        ldy     #CL_ITEMS
        jsr     field_to_r1
        lda     item
        asl     a
        tay
        lda     (r1),y
        tax
        iny
        lda     (r1),y
        sta     r1+1
        stx     r1
        rts

; ------------------------------------------------------------------------
; A cluster's events (TCluster::handleEvent).
; ------------------------------------------------------------------------
cluster_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @click
        cmp     #EV_KEY_DOWN
        bne     @done

        jsr     owner_phase
        cmp     #PH_FOCUSED
        bne     letters
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     letters
        jsr     cursor_key
        bcc     letters
@taken:
        jmp     clear_event

@click:
        jsr     mouse_rel
        lda     rel_y
        ldy     #CL_COUNT
        cmp     (self),y
        bcs     @taken
        ldy     #CL_SEL
        sta     (self),y
        bcc     press_shown             ; always
@done:
        rts

; ------------------------------------------------------------------------
; Up, down and SPACE while the cluster has the focus.
;
; @return C  set when it was one of them
; ------------------------------------------------------------------------
cursor_key:
        ldy     #CL_SEL
        lda     (self),y
        tax
        lda     event + EVENT_CODE
        cmp     #' '
        beq     @space
        cmp     #KEY_UP
        beq     @up
        cmp     #KEY_DOWN
        beq     @down
        clc
        rts

@up:
        dex
        bmi     @stay
        bpl     @move
@down:
        inx
        txa
        ldy     #CL_COUNT
        cmp     (self),y
        bcs     @stay
@move:
        txa
        ldy     #CL_SEL
        sta     (self),y
        ldy     #CL_KIND
        lda     (self),y
        beq     @drawn                  ; check boxes: the cursor only
@space:
        jsr     press
@drawn:
        jsr     draw_view
@stay:
        sec
        rts

; ------------------------------------------------------------------------
; An item's letter: focuses the cluster and checks or chooses the item.
; ------------------------------------------------------------------------
letters:
        lda     #0
        sta     item
@item:
        ldy     #CL_COUNT
        lda     item
        cmp     (self),y
        bcs     @done
        jsr     item_text
        jsr     key_matches
        bcs     @found
        inc     item
        bne     @item                   ; always
@done:
        rts

@found:
        lda     item
        ldy     #CL_SEL
        sta     (self),y
        jsr     select
        ; fall through

; ------------------------------------------------------------------------
; Checks or chooses the item with the cursor, shows it and takes the
; event.
; ------------------------------------------------------------------------
press_shown:
        jsr     press
        jsr     draw_view
        jmp     clear_event

; ------------------------------------------------------------------------
; Toggles the check box with the cursor, or chooses the radio button.
; ------------------------------------------------------------------------
press:
        ldy     #CL_SEL
        lda     (self),y
        tax
        ldy     #CL_KIND
        lda     (self),y
        ldy     #CL_VALUE
        cmp     #1                      ; C set for radio buttons
        txa
        bcs     @store                  ; the one with the cursor
        lda     (self),y
        eor     bits,x
@store:
        sta     (self),y
        rts
