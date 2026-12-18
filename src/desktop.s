; The desktop and the program (docs/plan.md, "Step 4"), as Turbo Vision's
; TDeskTop, TBackground and TProgram: the desktop holds the windows in
; front of its pattern; the
; program turns the system's keys into commands (docs/plan.md, "The menu
; bar"):
;
;   C=+W            cmClose, the active window
;   C=+M            cmZoom
;   C=+1 to C=+9    the window with that number comes forward

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"

        .export program_class, desktop_class, background_class

        .importzp self, event
        .import view_draw, view_handle_event, view_set_state, view_valid
        .import view_change_bounds, view_shutdown
        .import group_handle_event, group_set_state, group_change_bounds
        .import group_valid
        .import buf_at, buf_fill, write_row

        .segment "RODATA"

program_class:
        .word   view_draw, program_handle_event, group_set_state
        .word   group_change_bounds, group_valid, view_shutdown
desktop_class:
        .word   view_draw, group_handle_event, group_set_state
        .word   group_change_bounds, group_valid, view_shutdown
background_class:
        .word   draw_background, view_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

; The C= keys and their commands.
key_codes:
        .byte   'w', 'm'
key_commands:
        .byte   CM_CLOSE, CM_ZOOM
KEYS = * - key_commands

        .segment "BSS"

rows:   .res 1                  ; the row draw_background is at

        .segment "CODE"

; ------------------------------------------------------------------------
; The program's events: a C= key of the system's becomes its command
; first; then its views get the event.
; ------------------------------------------------------------------------
program_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @pass
        lda     event + EVENT_MODS
        and     #MOD_CBM
        beq     @pass
        jsr     key_to_command
@pass:
        jmp     group_handle_event

; ------------------------------------------------------------------------
; Turns the C= key in event into the system's command, if it is one.
; ------------------------------------------------------------------------
key_to_command:
        ; A number: the window with it.
        lda     event + EVENT_CODE
        cmp     #'1'
        bcc     @letter
        cmp     #'9' + 1
        bcs     @letter
        sec
        sbc     #'0'
        sta     event + EVENT_INFO
        lda     #0
        sta     event + EVENT_INFO + 1
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_SELECT_WINDOW_NUM
        sta     event + EVENT_COMMAND
        rts

@letter:
        ora     #$20                    ; with SHIFT too
        ldx     #KEYS - 1
@key:
        cmp     key_codes,x
        beq     @found
        dex
        bpl     @key
        rts
@found:
        lda     key_commands,x
        ; fall through

; ------------------------------------------------------------------------
; Makes event a command, for whichever window is active.
;
; @param A  the command
; ------------------------------------------------------------------------
to_command:
        sta     event + EVENT_COMMAND
        lda     #EV_COMMAND
        sta     event + EVENT_TYPE
        lda     #0
        sta     event + EVENT_INFO
        sta     event + EVENT_INFO + 1
        rts

; ------------------------------------------------------------------------
; Draws the desktop's background: its pattern in every cell.
; ------------------------------------------------------------------------
draw_background:
        lda     #0
        sta     buf_at
        ldy     #V_W
        lda     (self),y
        tay
        lda     #CH_DESKTOP
        ldx     #COLOR_LIGHTBLUE
        jsr     buf_fill

        lda     #0
        sta     rows
@row:
        ldy     #V_W
        lda     (self),y
        tay
        lda     #0
        ldx     rows
        jsr     write_row
        inc     rows
        lda     rows
        ldy     #V_H
        cmp     (self),y
        bne     @row
        rts
