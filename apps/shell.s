; The shell: the application started at boot, which never ends. It shows
; an icon for each drive that answered, and the RAM disk's (REU, device
; 16) when there is one, down the desktop's right edge, and
; the desk's menus. A click picks an icon; a double click opens the drive
; in the filer (a running filer opens another window).
;
; The icons are one view, the column: ICON_H rows an icon, the last of them
; the desktop's pattern, which the last icon does without.
;
; It is the desk (desk_menus), so it is neither quit nor ended, but it
; has no menus of its own: with no window active the bar has only the
; system menu. It needs no widgets, so the boot loader reads it alone.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "charset.inc"
        .include "hw.inc"

DRIVES          = 5             ; drives 8 to 11, and the RAM disk
RAM_DRIVE       = 16
RAM_ICON        = DRIVES - 1    ; the RAM disk's place in drives
ICON_W          = 4
ICON_H          = 4             ; the picture's two rows, its name, a gap
NAME_ROW        = 2             ; the name's
PICTURE_AT      = 1             ; the picture's first column
ICON_X          = 40 - ICON_W - 1 ; along the desktop's right edge
NONE            = $FF           ; no icon

        .segment "TAG"

        APPLICATION 1, init, quit, "SHELL"

        .segment "DATA"

; The column; its height is an icon's more for each drive found.
column:     VIEW    column_class, ICON_X, 1, ICON_W, 0, SF_VISIBLE, 0, EV_MOUSE_DOWN
picked:     .byte   NONE                ; the icon picked, from 0

        .segment "RODATA"

column_class:
        .word   draw_column, pick, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

filer_name:     .byte "FILER", 0

; The drives, and their names, as wide as an icon.
drives:     .byte 8, 9, 10, 11, RAM_DRIVE
names:      .byte " #8 ", " #9 ", "#10 ", "#11 ", "REU "
        .assert * - names = DRIVES * ICON_W, error, "a name for each drive"

; The pictures: a floppy, in the character set's drive shapes; the RAM
; disk's a box, a chip.
picture:    .byte CH_DRIVE_TL, CH_DRIVE_TR, CH_DRIVE_BL, CH_DRIVE_BR
            .byte CH_DTOPLEFT, CH_DTOPRIGHT, CH_DBOTTOMLEFT, CH_DBOTTOMRIGHT

        .segment "BSS"

row:        .res 1              ; the row drawn; init's: the drive asked for
bits:       .res 1              ; REVERSED in the icon picked, else 0

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the shell: the desk, with no menus or commands of its own, and
; an icon for each drive found. The icons' drives (shown: each one's place
; in drives) are noted over the start of this, which has run by then and
; runs once.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
shown:
        tay
        lda     #0
        sta     r1
        sta     r1 + 1
        tax
        jsr     desk_menus
        .assert * - shown >= DRIVES, error, "the icons' drives lie over this"

        lda     #<column
        sta     target
        lda     #>column
        sta     target + 1
        ldy     #0                      ; (the icons so far)
@drive:
        ldx     row
        lda     drives,x
        jsr     drive_known             ; keeps Y
        bcs     @next
        lda     row
        sta     shown,y
        iny
        lda     column + V_H
        adc     #ICON_H                 ; C clear
        sta     column + V_H
@next:
        inc     row
        lda     row
        cmp     #DRIVES
        bne     @drive
        dec     column + V_H            ; the last one's gap
        bmi     quit                    ; no drive at all
        jmp     desk_add                ; drawn too

; ------------------------------------------------------------------------
; The column's events, which are clicks (its mask): one picks an icon, a
; double one opens its drive in the filer.
; ------------------------------------------------------------------------
pick:
        jsr     mouse_rel
        lda     rel_y
        and     #ICON_H - 1
        cmp     #ICON_H - 1
        beq     quit                    ; between two
        lda     rel_y
        lsr     a
        lsr     a
        sta     picked
        lda     event + EVENT_BUTTONS
        pha
        jsr     clear_event
        jsr     draw_view
        pla
        and     #BUTTON_DOUBLE
        beq     quit
        ldy     picked
        ldx     shown,y
        ldy     drives,x
        lda     #<filer_name
        ldx     #>filer_name
        jmp     app_open

; ------------------------------------------------------------------------
; Ends the shell: never; RUN/STOP+RESTORE frees its memory by owner.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Draws the column (self): the pictures, two shapes on the desktop's
; pattern, and the drives' names under them, reversed in the icon picked.
; ------------------------------------------------------------------------
draw_column:
        lda     #0
@row:
        sta     row
        lda     #0
        sta     buf_at
        lda     #CH_DESKTOP
        ldx     desk_color
        ldy     #ICON_W
        jsr     buf_fill
        ldx     #0
        lda     row
        lsr     a
        lsr     a
        .assert ICON_H = 4, error, "an icon's rows are counted in two bits"
        tay
        cpy     picked
        bne     @bits
        ldx     #REVERSED
@bits:
        stx     bits
        ldx     shown,y                 ; its drive
        lda     row
        and     #ICON_H - 1
        cmp     #NAME_ROW
        beq     @name
        bcs     @write                  ; the gap
        asl     a
        cpx     #RAM_ICON               ; the second picture
        bcc     @floppy
        adc     #4 - 1                  ; C set
@floppy:
        tax
        ldy     #PICTURE_AT
@shape:
        lda     picture,x
        jsr     put
        cpy     #PICTURE_AT + 2
        bne     @shape
        beq     @write                  ; always
@name:
        txa
        asl     a
        asl     a
        tax
        ldy     #0
@char:
        lda     names,x
        jsr     put
        cpy     #ICON_W
        bne     @char
@write:
        ldx     row
        lda     #0
        ldy     #ICON_W
        jsr     write_row
        ldx     row
        inx
        txa
        cmp     column + V_H
        bne     @row
        rts

; Puts character A, white, in cell Y of the row; X and Y go on.
put:
        ora     bits
        sta     buf_code,y
        lda     #COLOR_WHITE
        sta     buf_color,y
        inx
        iny
        rts
