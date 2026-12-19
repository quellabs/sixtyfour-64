; The controls in the system (docs/plan.md, "Widgets", "Step 6"), as
; Turbo Vision's: static text, label, button, input line, check boxes and
; radio buttons; and the dialog and message box (dialog.s).
;
; A text with a shortcut letter marks it with tildes, as Turbo Vision
; does: "~N~ame" is chosen with N. In a dialog the letter works alone
; when the focused control does not take it, and with C= always.

; Static text (TStaticText): lines ended by KEY_RETURN, the last by 0.
ST_TEXT         = VIEW_SIZE     ; 2: the text

; Label (TLabel): selects its control when clicked or by its letter, and
; lights up while that control has the focus.
LB_TEXT         = VIEW_SIZE     ; 2: the text, with its letter marked
LB_LINK         = VIEW_SIZE + 2 ; 2: the control it names
LB_LIGHT        = VIEW_SIZE + 4 ; 1: not 0 while the control is focused

; Button (TButton): puts its command in the queue when pressed.
BT_TITLE        = VIEW_SIZE     ; 2: the title, with its letter marked
BT_COMMAND      = VIEW_SIZE + 2 ; 1: the command
BT_FLAGS        = VIEW_SIZE + 3 ; 1: BF_ bits
BT_DOWN         = VIEW_SIZE + 4 ; 1: not 0 while it is shown pressed
BF_DEFAULT      = 1             ; pressed by RETURN in its dialog

; Input line (TInputLine): one line of text, scrolled within its width.
IL_MAX          = VIEW_SIZE     ; 1: the most characters it holds
IL_LEN          = VIEW_SIZE + 1 ; 1: how many it holds
IL_POS          = VIEW_SIZE + 2 ; 1: the cursor, 0 to IL_LEN
IL_FIRST        = VIEW_SIZE + 3 ; 1: the first character shown
IL_DATA         = VIEW_SIZE + 4 ; IL_MAX: the characters

; Memo (TMemo, src/tv/memo.s): text of several lines, lines ended by RETURN.
M_TEXT          = VIEW_SIZE     ; 2: the text, the program's block
M_SIZE          = VIEW_SIZE + 2 ; 2: its size: the most bytes it holds
M_LENGTH        = VIEW_SIZE + 4 ; 2: how many it holds
M_CURSOR        = VIEW_SIZE + 6 ; 2: the cursor, 0 to M_LENGTH
M_TOP           = VIEW_SIZE + 8 ; 2: the first line shown, as an offset
M_LEFT          = VIEW_SIZE + 10 ; 1: the first column shown
M_CHANGED       = VIEW_SIZE + 11 ; 1: not 0 once the text was changed
M_BAR           = VIEW_SIZE + 12 ; 2: its vertical scroll bar (SCROLLBAR), or 0
MEMO_SIZE       = VIEW_SIZE + 14

; Check boxes and radio buttons (TCluster): one item a row.
CL_VALUE        = VIEW_SIZE     ; 1: a bit an item (check boxes), or the item
CL_SEL          = VIEW_SIZE + 1 ; 1: the item the cursor is on
CL_COUNT        = VIEW_SIZE + 2 ; 1: how many items, at most 8
CL_ITEMS        = VIEW_SIZE + 3 ; 2: a table of the items' texts
CL_KIND         = VIEW_SIZE + 5 ; 1: CL_CHECK or CL_RADIO
CL_CHECK        = 0
CL_RADIO        = 1

; Message boxes (message_box): the buttons, and the kind (its title).
MB_OK           = 0
MB_OK_CANCEL    = 1
MB_YES_NO       = 2
MB_YES_NO_CANCEL = 3
MB_INFORMATION  = $00
MB_WARNING      = $10
MB_ERROR        = $20
MB_CONFIRMATION = $30

CONTROL_OPTIONS = OF_SELECTABLE | OF_FIRST_CLICK
HOTKEY_OPTIONS  = OF_PRE_PROCESS | OF_POST_PROCESS

; Static text.
.macro STATIC_TEXT xx, yy, ww, hh, text
        VIEW    static_text_class, xx, yy, ww, hh, SF_VISIBLE, 0, 0
        .word   text
.endmacro

; A label for a control.
.macro LABEL xx, yy, ww, text, link
        VIEW    label_class, xx, yy, ww, 1, SF_VISIBLE, HOTKEY_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_BROADCAST
        .word   text, link
        .byte   0
.endmacro

; A button, with a shadow.
.macro BUTTON xx, yy, ww, title, command, flags
        VIEW    button_class, xx, yy, ww, 1, SF_VISIBLE | SF_SHADOW, CONTROL_OPTIONS | HOTKEY_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_BROADCAST
        .word   title
        .byte   command, flags, 0
.endmacro

; An input line, empty.
.macro INPUT_LINE xx, yy, ww, max
        VIEW    input_line_class, xx, yy, ww, 1, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN
        .byte   max, 0, 0, 0
        .res    max
.endmacro

; Check boxes, none checked.
.macro CHECK_BOXES xx, yy, ww, count, items
        VIEW    cluster_class, xx, yy, ww, count, SF_VISIBLE, CONTROL_OPTIONS | HOTKEY_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN
        .byte   0, 0, count
        .word   items
        .byte   CL_CHECK
.endmacro

; Radio buttons, the first chosen.
.macro RADIO_BUTTONS xx, yy, ww, count, items
        VIEW    cluster_class, xx, yy, ww, count, SF_VISIBLE, CONTROL_OPTIONS | HOTKEY_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN
        .byte   0, 0, count
        .word   items
        .byte   CL_RADIO
.endmacro

; A dialog: a window that moves and closes, without a number.
.macro DIALOG xx, yy, ww, hh, title
        WINDOW_OF dialog_class, xx, yy, ww, hh, title, 0, WF_MOVE | WF_CLOSE
.endmacro
