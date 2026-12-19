; The desktop and the program (docs/plan.md, "Step 4"), as Turbo Vision's
; TDeskTop, TBackground and TProgram: the desktop holds the windows in
; front of its pattern; the program turns C=+1 to C=+9 into bringing the
; window with that number forward (docs/plan.md, "The menu bar"). The
; other C= keys are the shortcuts of menu items (menu.s).

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"

        .export background_class
        .export program_handle_event

        .importzp self, event
        .import app_handle_event
        .import fill_view, view_handle_event, view_set_state, view_valid
        .import view_change_bounds, view_shutdown
        .import group_handle_event

        .segment "RODATA"

background_class:
        .word   draw_background, view_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

        .segment "CODE"

; ------------------------------------------------------------------------
; The program's events: C= with a number brings that window forward;
; then its views get the event.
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
        jsr     group_handle_event
        jmp     app_handle_event        ; Quit, and the applications'

; ------------------------------------------------------------------------
; Turns C= with a number into a broadcast to the window with it.
; ------------------------------------------------------------------------
key_to_command:
        lda     event + EVENT_CODE
        cmp     #'1'
        bcc     @done
        cmp     #'9' + 1
        bcs     @done
        sec
        sbc     #'0'
        sta     event + EVENT_INFO
        lda     #0
        sta     event + EVENT_INFO + 1
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_SELECT_WINDOW_NUM
        sta     event + EVENT_COMMAND
@done:
        rts

; ------------------------------------------------------------------------
; Draws the desktop's background: its pattern in every cell.
; ------------------------------------------------------------------------
draw_background:
        lda     #CH_DESKTOP
        ldx     #COLOR_LIGHTBLUE
        jmp     fill_view
