; The desktop and the program, as Turbo Vision's TDeskTop, TBackground
; and TProgram. The program turns C=+1 to C=+9 into bringing that window
; forward; the other C= keys are menu shortcuts (menu.s).

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"

        .export background_class
        .export program_handle_event

        .importzp self, event
        .import app_handle_event, full_owner
        .import fill_view, view_handle_event, view_set_state, view_valid
        .import view_change_bounds, view_shutdown
        .import group_handle_event
        .import desk_color      ; shared.s

        .segment "RODATA"

background_class:
        .word   draw_background, view_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

        .segment "CODE"

; ------------------------------------------------------------------------
; The program's events: C= with a number becomes a broadcast to the
; window with it, bringing that window forward; then its views get the
; event.
; ------------------------------------------------------------------------
program_handle_event:
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @pass
        lda     event + EVENT_MODS
        and     #MOD_CBM
        beq     @pass
        lda     full_owner
        bne     @pass                   ; the others stay behind it
        lda     event + EVENT_CODE
        sec
        sbc     #'1'                    ; the number less one; below '1' wraps
        cmp     #9
        bcs     @pass
        adc     #1                      ; C clear: the number
        sta     event + EVENT_INFO
        lda     #0
        sta     event + EVENT_INFO + 1
        lda     #EV_BROADCAST
        sta     event + EVENT_TYPE
        lda     #CM_SELECT_WINDOW_NUM
        sta     event + EVENT_COMMAND
@pass:
        jsr     group_handle_event
        jmp     app_handle_event        ; Quit, and the applications'

; ------------------------------------------------------------------------
; Draws the desktop's background: its pattern in every cell.
; ------------------------------------------------------------------------
draw_background:
        lda     #CH_DESKTOP
        ldx     desk_color
        jmp     fill_view
