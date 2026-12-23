; Windows (docs/plan.md, "Step 4"), as Turbo Vision's TWindow: a group
; with a frame at the back and the application's views in front of it.
; The frame record follows the window's; window_init puts it in.

W_TITLE         = GROUP_SIZE    ; 2: its title, ended by 0
W_NUMBER        = GROUP_SIZE + 2 ; 1: 1 to 9, C=+number brings it forward; or 0
W_FLAGS         = GROUP_SIZE + 3 ; 1: WF_ bits
W_ZOOM          = GROUP_SIZE + 4 ; 4: its rectangle before it was zoomed
W_MENU          = GROUP_SIZE + 8 ; 2: its menu list (menu.inc), or 0 for the default
W_COMMANDS      = GROUP_SIZE + 10 ; 2: its command set (32 bytes), or 0 for none
W_OWNER         = GROUP_SIZE + 12 ; 1: the application it belongs to (its
                                  ; memory owner), or 0 for the system's
WINDOW_SIZE     = GROUP_SIZE + 13
W_FRAME         = WINDOW_SIZE   ; its frame's record

; What a window lets the user do (Turbo Vision's wfXxxx).
WF_MOVE         = %00000001
WF_GROW         = %00000010
WF_CLOSE        = %00000100
WF_ZOOM         = %00001000
WF_ALL          = WF_MOVE | WF_GROW | WF_CLOSE | WF_ZOOM

; The smallest a window can be made.
WINDOW_MIN_W    = 12
WINDOW_MIN_H    = 4

WINDOW_OPTIONS  = OF_SELECTABLE | OF_TOP_SELECT | OF_FIRST_CLICK
WINDOW_EVENTS   = $FF           ; all: its views choose with their own masks

; Declares a window and its frame, not yet in a group: with a menu list
; and a command set of its own, if given.
.macro WINDOW xx, yy, ww, hh, title, number, flags, menu, commands
        WINDOW_OF window_class, xx, yy, ww, hh, title, number, flags, menu, commands
.endmacro

; Declares a window of another class (a dialog's), as WINDOW.
.macro WINDOW_OF class, xx, yy, ww, hh, title, number, flags, menu, commands
        GROUP   class, xx, yy, ww, hh, SF_VISIBLE | SF_SHADOW, WINDOW_OPTIONS, WINDOW_EVENTS
        .word   title
        .byte   number, flags
        .byte   0, 0, 0, 0
        .ifblank menu
        .word   0
        .else
        .word   menu
        .endif
        .ifblank commands
        .word   0
        .else
        .word   commands
        .endif
        .byte   0
        VIEW    frame_class, 0, 0, ww, hh, SF_VISIBLE, 0, EV_MOUSE_DOWN, GF_GROW_SIZE
.endmacro
