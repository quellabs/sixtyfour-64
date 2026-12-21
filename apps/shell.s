; The shell: the application started at boot, which never ends. It shows
; an icon for each drive that answered, and the RAM disk's (REU, device
; 16) when there is one, down the desktop's right edge, and
; the desk's menus. A click picks an icon; a double click opens the drive
; in the filer (a running filer opens another window).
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
ICON_W          = 4
ICON_H          = 3             ; the picture's two rows, then its name
PICTURE_AT      = 1             ; the picture's first column
ICON_X          = 40 - ICON_W - 1 ; along the desktop's right edge
ICON_STEP       = ICON_H + 1

; An icon's own fields, after the view's.
ICON_DRIVE      = VIEW_SIZE     ; 1: its drive
ICON_NAME       = VIEW_SIZE + 1 ; 5: its name, under the picture, and a 0
ICON_SIZE       = VIEW_SIZE + 6

        .segment "TAG"

        APPLICATION 1, init, quit, "SHELL"

; A drive's icon; its row is set when it is put on the desktop.
.macro DRIVE_ICON drive, name
        VIEW    icon_class, ICON_X, 0, ICON_W, ICON_H, SF_VISIBLE, 0, EV_MOUSE_DOWN
        .byte   drive, name, 0
.endmacro

        .segment "DATA"

icons:      DRIVE_ICON 8, " #8 "    ; names as wide as the icon
            DRIVE_ICON 9, " #9 "
            DRIVE_ICON 10, "#10 "
            DRIVE_ICON 11, "#11 "
            DRIVE_ICON RAM_DRIVE, "REU "
icons_end:
.if icons_end - icons <> DRIVES * ICON_SIZE
        .error "an icon for each drive"
.endif

picked:     .word 0                 ; the icon picked, or 0
row:        .byte 1                 ; the next icon's row

        .segment "RODATA"

icon_class:
        .word   draw_icon, icon_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

filer_name:     .byte "FILER", 0

; The pictures: a floppy, in the character set's drive shapes; the RAM
; disk's a box, a chip.
picture:    .byte CH_DRIVE_TL, CH_DRIVE_TR, CH_DRIVE_BL, CH_DRIVE_BR
            .byte CH_DTOPLEFT, CH_DTOPRIGHT, CH_DBOTTOMLEFT, CH_DBOTTOMRIGHT

        .segment "BSS"

owner:      .res 1
line:       .res 1              ; picture_row's
bits:       .res 1              ; draw_icon's: REVERSED when picked

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the shell: the desk, with no menus or commands of its own, and
; an icon for each drive found.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        tay
        lda     #0
        sta     r1
        sta     r1 + 1
        tax
        jsr     desk_menus

        lda     #<icons
        sta     target
        lda     #>icons
        sta     target + 1
@drive:
        ldy     #ICON_DRIVE
        lda     (target),y
        jsr     drive_known
        bcs     @next
        jsr     add_icon
@next:
        lda     target
        clc
        adc     #ICON_SIZE
        sta     target
        bcc     @more
        inc     target + 1
@more:
        cmp     #<icons_end             ; the low bytes differ until then
        bne     @drive
        ; fall through

; ------------------------------------------------------------------------
; Ends the shell: never; RUN/STOP+RESTORE frees its memory by owner.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; Puts the icon target on the desktop at the next row and draws it.
; Keeps target.
; ------------------------------------------------------------------------
add_icon:
        lda     row
        ldy     #V_Y
        sta     (target),y
        clc
        adc     #ICON_STEP
        sta     row
        lda     target
        pha
        lda     target + 1
        pha
        jsr     desk_add
        pla
        tax
        pla
        jmp     draw_view_of            ; target the icon again

; ------------------------------------------------------------------------
; Draws an icon (self): the floppy and the drive's name under it,
; reversed when picked.
; ------------------------------------------------------------------------
draw_icon:
        lda     #0
        ldx     self
        cpx     picked
        bne     @bits
        ldx     self + 1
        cpx     picked + 1
        bne     @bits
        lda     #REVERSED
@bits:
        sta     bits

        ldx     #0
        jsr     picture_row
        ldx     #2
        jsr     picture_row

        ; The name.
        lda     #0
        sta     buf_at
        lda     self
        clc
        adc     #ICON_NAME
        sta     r0
        lda     self + 1
        adc     #0
        sta     r0 + 1
        lda     bits
        ldx     #COLOR_WHITE
        jsr     buf_text
        ldx     #2
        jmp     write_icon_row

; ------------------------------------------------------------------------
; Draws a row of the picture: two shapes on the desktop's pattern.
;
; @param X  the row, times 2: 0 or 2
; ------------------------------------------------------------------------
picture_row:
        stx     line
        lda     #0
        sta     buf_at
        lda     #CH_DESKTOP
        ldx     #COLOR_LIGHTBLUE
        ldy     #ICON_W
        jsr     buf_fill
        ldy     #ICON_DRIVE             ; the RAM disk's: the second
        lda     (self),y
        cmp     #RAM_DRIVE
        lda     line
        bcc     @floppy
        adc     #4 - 1                  ; C set
@floppy:
        tax
        lda     picture,x
        ora     bits
        sta     buf_code + PICTURE_AT
        lda     picture + 1,x
        ora     bits
        sta     buf_code + PICTURE_AT + 1
        lda     #COLOR_WHITE
        sta     buf_color + PICTURE_AT
        sta     buf_color + PICTURE_AT + 1
        lda     line
        lsr     a
        tax
        ; fall through

; ------------------------------------------------------------------------
; Writes the draw buffer as a row of the icon.
;
; @param X  the row
; ------------------------------------------------------------------------
write_icon_row:
        lda     #0
        ldy     #ICON_W
        jmp     write_row

; ------------------------------------------------------------------------
; An icon's events: a click picks it, a double click opens its drive in
; the filer.
; ------------------------------------------------------------------------
icon_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     @done
        lda     event + EVENT_BUTTONS
        pha
        jsr     clear_event
        jsr     pick
        pla
        and     #BUTTON_DOUBLE
        beq     @done
        ldy     #ICON_DRIVE
        lda     (self),y
        tay
        lda     #<filer_name
        ldx     #>filer_name
        jmp     app_open
@done:
        rts

; ------------------------------------------------------------------------
; Makes self the icon picked, redrawing the previous one plain.
; ------------------------------------------------------------------------
pick:
        lda     picked + 1
        beq     @new
        PUSH_SELF
        lda     picked
        sta     self
        lda     picked + 1
        sta     self + 1
        lda     #0
        sta     picked + 1
        jsr     draw_view
        POP_SELF
@new:
        lda     self
        sta     picked
        lda     self + 1
        sta     picked + 1
        jmp     draw_view
