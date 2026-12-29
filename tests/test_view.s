; Unit test of views, groups and events (src/tv/view.s, src/tv/group.s,
; src/tv/program.s), run under sim65: the order of views, the current view
; and the focus, how events are passed on, the command set, and running a
; view modally.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: view group program draw rect math dirty events keyboard devices zp io dos ext frame o65 decrunch memory kext shared deskzp ../tests/overlay

        .include "view.inc"
        .include "event.inc"
        .include "commands.inc"

        .export _main, pointer_set
        .export timer_deliver, sound_follow ; none here
        .export end_asked, app_break
        .export take_event              ; the pointer's: none here
        .import queue_get
        .import _exit
        .importzp self, target, event
        .import call_method, view_draw, view_handle_event
        .import group_handle_event, group_set_state, group_change_bounds
        .import group_valid
        .import view_set_state, view_change_bounds, view_valid, view_shutdown
        .import insert, remove, make_first, end_modal, exec_view, message
        .import enable_command, disable_command, command_enabled
        .import enable_all_commands, msg_info, queue_flush, queue_put
        .import full_paint_area
        .import draw_view, dirty, dirty_count
        .import cursor_start, cursor_stop, cursor_at, cursor_on, blink
        .import paint
        .importzp r0, ticks

ID = V_HELP                     ; a logging view's number

        .segment "RODATA"

; The system's group class (sdk/classes.inc), here without the rest of
; the class tables.
group_class:
        .word   view_draw, group_handle_event, group_set_state
        .word   group_change_bounds, group_valid, view_shutdown

        .segment "DATA"

;           class      x   y   w   h  state                      options                                     mask
root:   GROUP group_class, 0, 0, 40, 25, SF_VISIBLE | SF_SELECTED | SF_FOCUSED, 0, $FF
win1:   GROUP group_class, 2, 2, 10, 5, SF_VISIBLE, OF_SELECTABLE | OF_TOP_SELECT | OF_FIRST_CLICK, $FF
win2:   GROUP group_class, 20, 2, 10, 5, SF_VISIBLE, OF_SELECTABLE | OF_TOP_SELECT | OF_FIRST_CLICK, $FF
leaf1:  VIEW  log_class, 1, 1, 5, 1, SF_VISIBLE, OF_SELECTABLE, $FF
leaf2:  VIEW  log_class, 1, 1, 5, 1, SF_VISIBLE, OF_SELECTABLE, $FF
pre:    VIEW  log_class, 0, 24, 1, 1, SF_VISIBLE, OF_PRE_PROCESS, $FF
post:   VIEW  log_class, 39, 24, 1, 1, SF_VISIBLE, OF_POST_PROCESS, $FF
dialog: GROUP group_class, 10, 10, 20, 5, SF_VISIBLE, OF_SELECTABLE, $FF
leaf5:  VIEW  log_class, 1, 1, 5, 1, SF_VISIBLE, OF_SELECTABLE, $FF
cover:  VIEW  log_class, 13, 11, 1, 1, SF_VISIBLE, 0, $FF

        .segment "RODATA"

log_class:
        .word   view_draw, log_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

        .segment "BSS"

check:  .res 1
log:    .res 16
log_n:  .res 1
focus_seen: .res 1              ; leaf5's SF_FOCUSED when the modal view was ended

        .segment "CODE"

; Fails the test unless the byte at address holds value.
.macro EXPECT_BYTE address, value
        inc     check
        lda     address
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro

; Fails the test unless the word at address holds value.
.macro EXPECT_WORD address, value
        inc     check
        lda     address
        cmp     #<(value)
        beq     :+
        jmp     fail
:       lda     address + 1
        cmp     #>(value)
        beq     :+
        jmp     fail
:
.endmacro

; Fails the test unless the state of view has the bits in want of mask.
.macro EXPECT_STATE view, mask, want
        inc     check
        lda     view + V_STATE
        and     #mask
        cmp     #want
        beq     :+
        jmp     fail
:
.endmacro

; Fails the test unless the log holds the numbers given.
.macro EXPECT_LOG a1, a2, a3, a4
        inc     check
        .ifblank a1
        ldx     #0
        .elseif .blank(a2)
        ldx     #1
        .elseif .blank(a3)
        ldx     #2
        .elseif .blank(a4)
        ldx     #3
        .else
        ldx     #4
        .endif
        cpx     log_n
        beq     :+
        jmp     fail
:
        .ifnblank a1
        lda     log + 0
        cmp     #a1
        beq     :+
        jmp     fail
:
        .endif
        .ifnblank a2
        lda     log + 1
        cmp     #a2
        beq     :+
        jmp     fail
:
        .endif
        .ifnblank a3
        lda     log + 2
        cmp     #a3
        beq     :+
        jmp     fail
:
        .endif
        .ifnblank a4
        lda     log + 3
        cmp     #a4
        beq     :+
        jmp     fail
:
        .endif
.endmacro

; Puts view in group.
.macro PUT view, group
        lda     #<group
        sta     self
        lda     #>group
        sta     self+1
        lda     #<view
        sta     target
        lda     #>view
        sta     target+1
        jsr     insert
.endmacro

; Points self at view.
.macro SELF view
        lda     #<view
        sta     self
        lda     #>view
        sta     self+1
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0, or the failed check's number (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        jsr     queue_flush
        jsr     full_paint_area
        jsr     enable_all_commands
        lda     #1
        sta     leaf1 + ID
        lda     #2
        sta     leaf2 + ID
        lda     #5
        sta     leaf5 + ID
        lda     #8
        sta     pre + ID
        lda     #9
        sta     post + ID

        PUT     leaf1, win1
        PUT     leaf2, win2
        PUT     leaf5, dialog
        PUT     pre, root
        PUT     post, root
        PUT     win1, root
        PUT     win2, root

        jsr     order_checks
        jsr     key_checks
        jsr     mouse_checks
        jsr     broadcast_checks
        jsr     command_checks
        jsr     modal_checks
        jsr     move_checks
        jsr     mark_checks
        jsr     blink_checks
        lda     #0
        tax
        rts

; Ends the program with the failed check's number, from however deep.
fail:
        lda     check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; 1-9: the last view put in is in front, and current; the focus runs down
; the current views.
; ------------------------------------------------------------------------
order_checks:
        EXPECT_WORD root + G_FIRST, win2
        EXPECT_WORD win2 + V_NEXT, win1
        EXPECT_WORD win1 + V_PREV, win2
        EXPECT_WORD root + G_CURRENT, win2
        EXPECT_WORD win1 + G_CURRENT, leaf1
        EXPECT_STATE win2, SF_SELECTED | SF_FOCUSED, SF_SELECTED | SF_FOCUSED
        EXPECT_STATE leaf2, SF_SELECTED | SF_FOCUSED, SF_SELECTED | SF_FOCUSED
        EXPECT_STATE win1, SF_SELECTED | SF_FOCUSED, 0
        EXPECT_STATE leaf1, SF_SELECTED | SF_FOCUSED, SF_SELECTED
        rts

; ------------------------------------------------------------------------
; 10: a key goes to the view that pre-processes, the focused one, and the
; one that post-processes.
; ------------------------------------------------------------------------
key_checks:
        lda     #EV_KEY_DOWN
        ldx     #'k'
        jsr     send_root
        EXPECT_LOG 8, 2, 9
        rts

; ------------------------------------------------------------------------
; 11-17: a click in the back window brings it to the front and makes it
; current, and the click goes on to the view under the pointer.
; ------------------------------------------------------------------------
mouse_checks:
        lda     #3                      ; leaf1: window 1 at 2, itself at 1
        sta     event + EVENT_COLUMN
        sta     event + EVENT_ROW
        lda     #EV_MOUSE_DOWN
        jsr     send_root_keep
        EXPECT_LOG 1
        EXPECT_WORD root + G_FIRST, win1
        EXPECT_WORD win1 + V_NEXT, win2
        EXPECT_WORD root + G_CURRENT, win1
        EXPECT_STATE win1, SF_SELECTED | SF_FOCUSED, SF_SELECTED | SF_FOCUSED
        EXPECT_STATE leaf1, SF_FOCUSED, SF_FOCUSED
        EXPECT_STATE leaf2, SF_FOCUSED, 0
        rts

; ------------------------------------------------------------------------
; 18: a broadcast goes to every view, front to back.
; ------------------------------------------------------------------------
broadcast_checks:
        lda     #0
        sta     log_n
        SELF    root
        lda     #EV_BROADCAST
        ldx     #CM_USER
        jsr     message
        EXPECT_LOG 1, 2, 9, 8
        rts

; ------------------------------------------------------------------------
; 19-21: disabling and enabling a command.
; ------------------------------------------------------------------------
command_checks:
        lda     #CM_USER + 1
        jsr     disable_command
        inc     check
        lda     #CM_USER + 1
        jsr     command_enabled
        bcc     :+
        jmp     fail
:       inc     check
        lda     #CM_USER
        jsr     command_enabled
        bcs     :+
        jmp     fail
:       lda     #CM_USER + 1
        jsr     enable_command
        inc     check
        lda     #CM_USER + 1
        jsr     command_enabled
        bcs     :+
        jmp     fail
:       rts

; ------------------------------------------------------------------------
; 22-29: a view run modally gets the keys until one ends it; afterwards
; it is out of the group again and the old current view is back. Its own
; current view has the focus while it runs and not afterwards (an input
; line's cursor would go on blinking).
; ------------------------------------------------------------------------
modal_checks:
        lda     #'a'
        jsr     queue_key
        lda     #'x'
        jsr     queue_key
        lda     #0
        sta     log_n

        SELF    root
        lda     #<dialog
        sta     target
        lda     #>dialog
        sta     target+1
        jsr     exec_view
        inc     check
        cmp     #CM_OK
        beq     :+
        jmp     fail
:
        EXPECT_LOG 5, 5
        EXPECT_WORD dialog + V_OWNER, 0
        EXPECT_WORD root + G_CURRENT, win1
        EXPECT_STATE dialog, SF_MODAL, 0
        EXPECT_STATE win1, SF_SELECTED | SF_FOCUSED, SF_SELECTED | SF_FOCUSED
        EXPECT_STATE leaf5, SF_FOCUSED, 0
        EXPECT_BYTE focus_seen, SF_FOCUSED
        rts

; ------------------------------------------------------------------------
; 30-31: a view's new bounds, through its class: its place the near
; corner, its size the far one less that.
; ------------------------------------------------------------------------
move_checks:
        SELF    win2
        lda     #<new_bounds
        sta     r0
        lda     #>new_bounds
        sta     r0+1
        ldy     #CLASS_CHANGE_BOUNDS
        jsr     call_method
        EXPECT_WORD win2 + V_X, $0605
        EXPECT_WORD win2 + V_W, $050A
        rts

new_bounds:
        .byte   5, 6, 15, 11

; ------------------------------------------------------------------------
; 32-37: a view to be drawn again marks its own cells and no more; one
; with a shadow the shadow's column and row too, as does one whose shadow
; has just been taken away. leaf5 is at (11,11) on the screen, 5 by 1.
; ------------------------------------------------------------------------
mark_checks:
        SELF    leaf5
        jsr     @mark
        EXPECT_WORD dirty + 0, $0B0B
        EXPECT_WORD dirty + 2, $0C10

        lda     #SF_VISIBLE | SF_SHADOW
        sta     leaf5 + V_STATE
        jsr     @mark
        EXPECT_WORD dirty + 0, $0B0B
        EXPECT_WORD dirty + 2, $0D11

        lda     #0
        sta     dirty_count
        lda     #SF_SHADOW              ; taken away, through its class
        ldx     #0
        ldy     #CLASS_SET_STATE
        jsr     call_method
        EXPECT_STATE leaf5, SF_SHADOW, 0
        EXPECT_WORD dirty + 2, $0D11
        rts
@mark:
        lda     #0
        sta     dirty_count
        jmp     draw_view

; ------------------------------------------------------------------------
; 38-65: the blinking cursor. Until its view's draw has told where it is
; (cursor_at), a blink marks all of the view; once told, the cell is
; reversed on the screen, its colour kept, and nothing is marked. Another
; view's telling counts for nothing; a cell a view in front covers is
; left, one under a shadow stays as the shadow shows it, and nothing is
; done when the cursor is out of sight. After a cell was reversed a view
; is drawn as ever, anywhere on the screen. Another view does not stop
; the cursor; its own does. Started again, it is not told again. leaf5
; is at (11,11) on the screen, 5 by 1, leaf1 at (3,3).
; ------------------------------------------------------------------------
CELL    = $C000 + 11 * 40 + 13          ; leaf5's column 2
HUE     = $D800 + 11 * 40 + 13

blink_checks:
        PUT     dialog, root
        lda     #SF_VISIBLE
        sta     leaf5 + V_STATE
        lda     #'A'
        sta     CELL
        lda     #'B'
        sta     CELL - 2
        lda     #5
        sta     HUE
        SELF    leaf5
        jsr     cursor_start
        EXPECT_BYTE cursor_on, 1
        jsr     @blink                  ; not told where: all of leaf5
        EXPECT_BYTE dirty_count, 1
        EXPECT_WORD dirty + 0, $0B0B
        EXPECT_WORD dirty + 2, $0C10
        EXPECT_BYTE CELL, 'A'
        EXPECT_BYTE cursor_on, 0

        ldx     #2                      ; told, as leaf5's draw would
        lda     #0
        jsr     cursor_at
        jsr     @blink
        EXPECT_BYTE dirty_count, 0
        EXPECT_BYTE CELL, 'A' | $80
        EXPECT_BYTE HUE, 5
        EXPECT_BYTE cursor_on, 1
        lda     #'C'                    ; a view is drawn as ever after it
        sta     $C000 + 3 * 40 + 3
        SELF    leaf1
        jsr     paint
        EXPECT_BYTE $C000 + 3 * 40 + 3, ' '
        jsr     cursor_stop             ; not leaf1's to stop
        SELF    leaf5
        jsr     @blink
        EXPECT_BYTE CELL, 'A'

        SELF    leaf1                   ; not the view whose cursor blinks
        ldx     #0
        lda     #0
        jsr     cursor_at
        SELF    leaf5
        jsr     @blink
        EXPECT_BYTE CELL, 'A' | $80
        EXPECT_BYTE CELL - 2, 'B'

        PUT     cover, root             ; in front of the cell
        SELF    leaf5
        jsr     @blink
        EXPECT_BYTE CELL, 'A' | $80
        EXPECT_BYTE cursor_on, 0
        lda     #12                     ; beside the cell, with its shadow
        sta     cover + V_X             ; on it: the cell stays as the
        lda     #10                     ; shadow shows it
        sta     cover + V_Y
        lda     #SF_VISIBLE | SF_SHADOW
        sta     cover + V_STATE
        jsr     @blink
        EXPECT_BYTE CELL, 'A' | $80
        lda     #0                      ; and gone again
        sta     cover + V_STATE
        jsr     @blink
        EXPECT_BYTE CELL, 'A'

        ldx     #0
        lda     #OUT_OF_SIGHT
        jsr     cursor_at
        jsr     @blink
        EXPECT_BYTE dirty_count, 0
        EXPECT_BYTE CELL, 'A'
        EXPECT_BYTE CELL - 2, 'B'

        lda     #'D'                    ; a column past the view, and one
        sta     CELL + 3                ; before it: no cell of its
        sta     CELL - 3
        ldx     #5
        lda     #0
        jsr     cursor_at
        jsr     @blink
        EXPECT_BYTE CELL + 3, 'D'
        ldx     #$FF
        lda     #0
        jsr     cursor_at
        jsr     @blink
        EXPECT_BYTE CELL - 3, 'D'
        EXPECT_BYTE dirty_count, 0

        jsr     cursor_start
        jsr     @blink
        EXPECT_BYTE dirty_count, 1
        EXPECT_BYTE CELL, 'A'

        jsr     cursor_stop             ; its own: no blink after it
        jsr     @blink
        EXPECT_BYTE dirty_count, 0
        EXPECT_BYTE cursor_on, 0
        rts
@blink:
        lda     #0
        sta     dirty_count
        lda     ticks
        clc
        adc     #20                     ; a blink's frames on
        sta     ticks
        jmp     blink

; ------------------------------------------------------------------------
; Puts a key in the queue, as key_frame would.
;
; @param A  its code
; ------------------------------------------------------------------------
queue_key:
        sta     key_event + EVENT_CODE
        lda     #EV_KEY_DOWN
        sta     key_event + EVENT_TYPE
        lda     #0
        sta     key_event + EVENT_MODS
        sta     key_event + EVENT_KEY
        lda     #<key_event
        ldx     #>key_event
        jmp     queue_put

        .segment "BSS"

key_event: .res EVENT_SIZE

        .segment "CODE"

; ------------------------------------------------------------------------
; Gives root an event, with the log emptied first.
;
; @param A  its type
; @param X  its second byte
; ------------------------------------------------------------------------
send_root:
        stx     event + 1
send_root_keep:
        sta     event + EVENT_TYPE
        lda     #0
        sta     log_n
        SELF    root
        METHOD  CLASS_HANDLE_EVENT
        rts

; ------------------------------------------------------------------------
; A logging view's handle_event: the base view's, then its number in the
; log for anything but a focus broadcast; the key x ends the modal view.
; ------------------------------------------------------------------------
log_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        beq     @done
        cmp     #EV_BROADCAST
        bne     @log
        lda     event + EVENT_COMMAND
        cmp     #CM_USER
        bne     @done
@log:
        ldx     log_n
        ldy     #ID
        lda     (self),y
        sta     log,x
        inc     log_n

        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @done
        lda     event + EVENT_CODE
        cmp     #'x'
        bne     @done
        lda     leaf5 + V_STATE
        and     #SF_FOCUSED
        sta     focus_seen
        lda     #CM_OK
        jsr     end_modal
        lda     #EV_NOTHING
        sta     event + EVENT_TYPE
@done:
        rts

        .segment "CODE"

; ------------------------------------------------------------------------
; The desktop's pointer_set (src/desk/pointer.s), which modal views call:
; there is no pointer here.
;
; @param A  a POINTER_ shape
; ------------------------------------------------------------------------
pointer_set:
        rts

timer_deliver:
sound_follow:
app_break:
        rts

; The pointer's take_event (src/desk/pointer.s): with no pointer, the
; queue's event as it is.
take_event:
        jmp     queue_get

end_asked:
        .byte   0
