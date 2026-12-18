; Events: what the interrupt puts in the queue and the main loop takes out
; (docs/plan.md, "Step 3", started in step 1).
;
; An event is 4 bytes:
;
;   type   EV_KEY_DOWN, EV_KEY_UP, EV_MOUSE_MOVE, EV_BUTTON_DOWN, EV_BUTTON_UP
;   keys:  code (ASCII or a KEY_ code), modifiers (MOD_), key (0-63 in the matrix)
;   mouse: column (0-39), row (0-24), buttons (BUTTON_)

EVENT_SIZE      = 4

EV_KEY_DOWN     = 1             ; also sent again while a key is held
EV_KEY_UP       = 2
EV_MOUSE_MOVE   = 3             ; the pointer moved to another cell
EV_BUTTON_DOWN  = 4
EV_BUTTON_UP    = 5

; Offsets in an event.
EVENT_TYPE      = 0
EVENT_CODE      = 1
EVENT_MODS      = 2
EVENT_KEY       = 3
EVENT_COLUMN    = 1
EVENT_ROW       = 2
EVENT_BUTTONS   = 3

; Modifiers held with a key.
MOD_SHIFT       = %00000001
MOD_CTRL        = %00000010
MOD_CBM         = %00000100     ; C=, the Command key (docs/plan.md, "The keys")

; Mouse buttons.
BUTTON_LEFT     = %00000001
BUTTON_RIGHT    = %00000010

; Codes of keys that are not characters. Characters are ASCII.
KEY_DELETE      = $08
KEY_RETURN      = $0D
KEY_STOP        = $03
KEY_RIGHT       = $81
KEY_LEFT        = $82
KEY_DOWN        = $83
KEY_UP          = $84
KEY_F1          = $85
KEY_F2          = $86
KEY_F3          = $87
KEY_F4          = $88
KEY_F5          = $89
KEY_F6          = $8A
KEY_F7          = $8B
KEY_F8          = $8C
KEY_HOME        = $8D
KEY_CLEAR       = $8E
KEY_INSERT      = $8F
KEY_ARROW       = $90           ; the left arrow key: next control, as TAB
KEY_RUN         = $91           ; SHIFT+RUN/STOP
KEY_NONE        = $00           ; a modifier on its own
