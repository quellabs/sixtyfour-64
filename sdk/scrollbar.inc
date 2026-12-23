; The scroll bar widget, SCROLLBAR (widgets/scrollbar.s), as Turbo
; Vision's TScrollBar: vertical when one column wide, else horizontal. Its
; value goes from 0 to SB_MAX; the arrows move it by one, a click in the
; track by SB_PAGE, and the thumb can be dragged. Each change the user
; makes is broadcast to its owner as CM_SCROLLBAR_CHANGED, with the bar
; as the info. With SB_MAX 0 there is nothing to scroll: it is grey, with
; no thumb.
;
; Include it after view.inc. A program that uses it names "SCROLLBAR" in
; its tag, and at init puts the class in its bars (WIDGET_CLASS) and
; points its calls at the entries (WIDGET_ENTRY), from widget_find.

SB_VALUE        = VIEW_SIZE     ; 2: the value
SB_MAX          = VIEW_SIZE + 2 ; 2: the highest value
SB_PAGE         = VIEW_SIZE + 4 ; 1: how far a click in the track moves it
SCROLLBAR_SIZE  = VIEW_SIZE + 5

; Its classes.
SCROLLBAR_CLASS = 0

; Its entries.
SB_SET          = 0             ; self a bar; A/X the value, r1 the highest,
                                ; Y the page: set, and drawn

; A scroll bar, at 0 of 0; its class put in at init.
.macro SCROLL_BAR xx, yy, ww, hh, grow
        VIEW    0, xx, yy, ww, hh, SF_VISIBLE, 0, EV_MOUSE_DOWN, grow
        .word   0, 0
        .byte   1
.endmacro
