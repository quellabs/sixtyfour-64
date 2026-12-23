; The list box widget, LISTBOX (widgets/listbox.s), as Turbo Vision's
; TListBox: a list of texts, one a row, one of them focused, with a
; vertical scroll bar (SCROLLBAR, which LISTBOX reads in itself) whose
; value is the focused item, hidden while every item is in sight.
;
; Clicking an item, the cursor keys, HOME and CLR move the focus, and a
; letter moves it to the next item starting with that letter; each move is
; broadcast to its owner as CM_LIST_ITEM_FOCUSED. A double click or SPACE
; selects the focused item: CM_LIST_ITEM_SELECTED. Both have the list box
; as the info.
;
; Include it after view.inc and scrollbar.inc. A program that uses it
; names "LISTBOX" in its tag (SCROLLBAR comes with it), and at init puts
; the class in its list boxes and the scroll bar's in their bars.

LB_ITEMS        = VIEW_SIZE     ; 2: a table of the items' texts, each ending in 0
LB_COUNT        = VIEW_SIZE + 2 ; 2: how many items
LB_TOP          = VIEW_SIZE + 4 ; 2: the first item shown
LB_FOCUSED      = VIEW_SIZE + 6 ; 2: the focused item
LB_BAR          = VIEW_SIZE + 8 ; 2: its scroll bar, or 0
LB_DETAIL       = VIEW_SIZE + 10 ; 2: a routine that adds to each row, or 0
LISTBOX_SIZE    = VIEW_SIZE + 12

; LB_DETAIL's routine (from version 2) puts what else a row shows, such as
; a second column, into buf_code: r0 the item's text, already in the
; buffer to before buf_at; A the bits to add to its codes (REVERSED in
; the focused row, or 0); self the list box, V_W the row's cells. The
; colours are there. It may change A, X, Y and r0 to r3.

; Its classes.
LISTBOX_CLASS   = 0

; Its entries.
LB_NEW_LIST     = 0             ; self a list box; r1 the table, A/X the
                                ; count: shown from its first item, drawn

; A list box, empty, with its scroll bar and, if given, its LB_DETAIL; its class put in at init.
.macro LIST_BOX xx, yy, ww, hh, bar, grow, detail
        VIEW    0, xx, yy, ww, hh, SF_VISIBLE, OF_SELECTABLE | OF_FIRST_CLICK, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_BROADCAST, grow
        .word   0, 0, 0, 0, bar
        .ifblank detail
        .word   0
        .else
        .word   detail
        .endif
.endmacro
