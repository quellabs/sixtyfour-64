; The desktop and the program (docs/plan.md, "Step 4"), as Turbo Vision's
; TDeskTop, TBackground and TProgram: the desktop holds the windows in
; front of its pattern and brings the one at the back forward; the
; program turns the system's keys into commands (docs/plan.md, "The menu
; bar"):
;
;   C=+W            cmClose, the active window
;   C=+M            cmZoom
;   C=+<-           cmNext: the window at the back comes forward
;   C=+1 to C=+9    the window with that number comes forward

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"

        .export program_class, desktop_class, background_class

        .importzp r1, self, target, event
        .import view_draw, view_handle_event, view_set_state, view_valid
        .import view_change_bounds, view_shutdown
        .import group_handle_event, group_set_state, group_change_bounds
        .import group_valid, select, clear_event
        .import buf_at, buf_fill, write_row

        .segment "RODATA"

program_class:
        .word   view_draw, program_handle_event, group_set_state
        .word   group_change_bounds, group_valid, view_shutdown
desktop_class:
        .word   view_draw, desktop_handle_event, group_set_state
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
        lda     event + EVENT_CODE
        cmp     #KEY_ARROW
        beq     @arrow

        ; A number: the window with it.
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
        jmp     to_command

@arrow:
        lda     #CM_NEXT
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
; The desktop's events: its views' first; then cmNext brings the window
; at the back forward (TDeskTop::handleEvent).
; ------------------------------------------------------------------------
desktop_handle_event:
        jsr     group_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_COMMAND
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_NEXT
        bne     @done
        jsr     clear_event
        jmp     bring_last
@done:
        rts

; ------------------------------------------------------------------------
; Selects the last of self's views that can be selected: the window at
; the back comes forward.
; ------------------------------------------------------------------------
bring_last:
        lda     #0
        sta     r1
        sta     r1+1
        jsr     first_to_target
@view:
        lda     target
        ora     target+1
        beq     @found
        ldy     #V_OPTIONS
        lda     (target),y
        and     #OF_SELECTABLE
        beq     @next
        lda     target
        sta     r1
        lda     target+1
        sta     r1+1
@next:
        jsr     next_to_target
        jmp     @view

@found:
        lda     r1
        ora     r1+1
        beq     @done
        PUSH_SELF
        lda     r1
        sta     self
        lda     r1+1
        sta     self+1
        jsr     select
        POP_SELF
@done:
        rts

; ------------------------------------------------------------------------
; Points target at self's first view.
; ------------------------------------------------------------------------
first_to_target:
        ldy     #G_FIRST
        lda     (self),y
        sta     target
        iny
        lda     (self),y
        sta     target+1
        rts

; ------------------------------------------------------------------------
; Points target at the view behind it.
; ------------------------------------------------------------------------
next_to_target:
        ldy     #V_NEXT
        lda     (target),y
        tax
        iny
        lda     (target),y
        sta     target+1
        stx     target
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
