; The shell (docs/plan.md, "Applications", "Step 7g"): the application the
; system starts at start (desk.s), which never ends. It keeps small: an
; icon on the desktop for each drive that answered at start, down its
; right edge as on the Macintosh, and the desk's menus. A click picks an
; icon; a double click opens the drive in the filer (FILER, app_open with
; the drive: a running filer opens another window). Special's Extensions
; starts the extension manager (EXTMANAGER).
;
; Its menus are the desk's (desk_menus): shown while the active window
; has none of its own, their commands come to desk_command when no
; window took them. It needs no widgets, so the boot loader reads it
; alone.

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "menu.inc"
        .include "charset.inc"
        .include "hw.inc"

DRIVES          = 4             ; drives 8 to 11
FIRST_DRIVE     = 8
ICON_W          = 4
ICON_H          = 3             ; the picture's two rows, then its name
PICTURE_AT      = 1             ; the picture's first column
ICON_X          = 40 - ICON_W - 1 ; along the desktop's right edge
ICON_STEP       = ICON_H + 1

; An icon's own fields, after the view's.
ICON_DRIVE      = VIEW_SIZE     ; 1: its drive
ICON_NAME       = VIEW_SIZE + 1 ; 2: its name, under the picture
ICON_SIZE       = VIEW_SIZE + 3

; Its own commands.
CM_EXTENSIONS   = CM_USER       ; start the extension manager

        .segment "TAG"

        APPLICATION 1, init, quit, "SHELL"

; A drive's icon; its row is set when it is put on the desktop.
.macro DRIVE_ICON drive, name
        VIEW    icon_class, ICON_X, 0, ICON_W, ICON_H, SF_VISIBLE, 0, EV_MOUSE_DOWN
        .byte   drive
        .word   name
.endmacro

        .segment "DATA"

icons:      DRIVE_ICON 8, name8
            DRIVE_ICON 9, name9
            DRIVE_ICON 10, name10
            DRIVE_ICON 11, name11

picked:     .word 0                 ; the icon picked, or 0

        .segment "RODATA"

icon_class:
        .word   draw_icon, icon_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

menu_list:  .byte 1
            .word special_menu
special_menu: .word special_title
            .byte 1
            ITEM  CM_EXTENSIONS, 0, extensions_text

special_title:  .byte "Special", 0
extensions_text: .byte "Extensions...", 0
manager_name:   .byte "EXTMANAGER", 0
filer_name:     .byte "FILER", 0

; The picture: a floppy, in the character set's drive shapes.
picture:    .byte CH_DRIVE_TL, CH_DRIVE_TR, CH_DRIVE_BL, CH_DRIVE_BR
name8:      .byte " #8 ", 0        ; as wide as the icon
name9:      .byte " #9 ", 0
name10:     .byte "#10 ", 0
name11:     .byte "#11 ", 0

        .segment "BSS"

owner:      .res 1
row:        .res 1              ; the next icon's row
line:       .res 1              ; picture_row's
drive:      .res 1
bits:       .res 1              ; draw_icon's: REVERSED when picked

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the shell: its menus the desk's, and an icon for each drive that
; answered at start.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        sta     owner
        lda     #<desk_command
        sta     r1
        lda     #>desk_command
        sta     r1 + 1
        lda     #<menu_list
        ldx     #>menu_list
        ldy     owner
        jsr     desk_menus

        lda     #1
        sta     row
        lda     #<icons
        sta     target
        lda     #>icons
        sta     target + 1
        lda     #FIRST_DRIVE
        sta     drive
@drive:
        lda     drive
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
        inc     drive
        lda     drive
        cmp     #FIRST_DRIVE + DRIVES
        bcc     @drive
        rts

; ------------------------------------------------------------------------
; Puts the icon target on the desktop at the next row, drawn. Keeps
; target.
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
        PUSH_SELF
        tsx
        lda     $0103,x                 ; target, as pushed
        sta     self + 1
        lda     $0104,x
        sta     self
        jsr     draw_view
        POP_SELF
        pla
        sta     target + 1
        pla
        sta     target
        rts

; ------------------------------------------------------------------------
; Ends the shell: never, but by RUN/STOP+RESTORE, which gives its memory
; back by owner.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; The desk's commands that no window took: Special's Extensions.
; ------------------------------------------------------------------------
desk_command:
        lda     event + EVENT_COMMAND
        cmp     #CM_EXTENSIONS
        bne     @done
        jsr     clear_event
        lda     #<manager_name
        ldx     #>manager_name
        jmp     app_start
@done:
        rts

; ------------------------------------------------------------------------
; Draws an icon (self): the floppy, on the desktop's pattern, and the
; drive's name under it; both reversed when it is the one picked.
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
        ldx     #1
        jsr     picture_row

        ; The name.
        lda     #0
        sta     buf_at
        ldy     #ICON_NAME
        lda     (self),y
        sta     r0
        iny
        lda     (self),y
        sta     r0 + 1
        lda     bits
        ldx     #COLOR_WHITE
        jsr     buf_text
        ldx     #2
        jmp     write_icon_row

; ------------------------------------------------------------------------
; Draws a row of the picture: two of its shapes, the desktop's pattern
; either side.
;
; @param X  the row: 0 or 1
; ------------------------------------------------------------------------
picture_row:
        stx     line
        lda     #0
        sta     buf_at
        lda     #CH_DESKTOP
        ldx     #COLOR_LIGHTBLUE
        ldy     #ICON_W
        jsr     buf_fill
        lda     line
        asl     a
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
        ldx     line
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
; Makes self the icon picked: the one picked before drawn plain again,
; self reversed.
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
