; Events: what the interrupt puts in the queue and the main loop takes out
; (docs/plan.md, "Step 3"). Each type is a bit, so that a view's event
; mask can name the types it takes, as Turbo Vision's evXxxx do.
;
; An event is 4 bytes:
;
;   type      one EV_ bit, or EV_NOTHING once a view has handled it
;   keys:     code (ASCII or a KEY_ code), modifiers (MOD_), key (0-63)
;   mouse:    column (0-39), row (0-24), buttons (BUTTON_)
;   commands: the command (CM_, commands.inc), and 2 bytes of info

EVENT_SIZE      = 4

EV_NOTHING      = 0
EV_MOUSE_DOWN   = %00000001
EV_MOUSE_UP     = %00000010
EV_MOUSE_MOVE   = %00000100     ; the pointer is in another cell (one waits at most)
EV_MOUSE_AUTO   = %00001000     ; a button held: sent again and again
EV_KEY_DOWN     = %00010000     ; also sent again while a key is held
EV_KEY_UP       = %00100000
EV_COMMAND      = %01000000
EV_BROADCAST    = %10000000

EV_MOUSE        = EV_MOUSE_DOWN | EV_MOUSE_UP | EV_MOUSE_MOVE | EV_MOUSE_AUTO
EV_KEYBOARD     = EV_KEY_DOWN
EV_MESSAGE      = EV_COMMAND | EV_BROADCAST

; Offsets in an event.
EVENT_TYPE      = 0
EVENT_CODE      = 1
EVENT_MODS      = 2
EVENT_KEY       = 3
EVENT_COLUMN    = 1
EVENT_ROW       = 2
EVENT_BUTTONS   = 3
EVENT_COMMAND   = 1
EVENT_INFO      = 2

; Modifiers held with a key.
MOD_SHIFT       = %00000001
MOD_CTRL        = %00000010
MOD_CBM         = %00000100     ; C=, the Command key (docs/plan.md, "The keys")

; Mouse buttons.
BUTTON_LEFT     = %00000001
BUTTON_RIGHT    = %00000010
BUTTON_DOUBLE   = %10000000     ; EV_MOUSE_DOWN: a second press, soon after the first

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

; The pointer's shapes, for the desktop's pointer_set (src/desk/pointer.s).
; A shape stays until it is changed; the arrow comes back when an
; application ends.
POINTER_ARROW   = 0             ; the usual pointer
POINTER_BUSY    = 1             ; an hourglass: wait, the system is busy
POINTER_SHAPES  = 2             ; the built-in shapes
POINTER_OWN     = $FF           ; the program's own: r1 its 63 bytes of sprite data
