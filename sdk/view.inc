; Views (docs/plan.md, "Objects in machine code").
;
; A group's views are a list from the front (G_FIRST) to the back: each
; view's V_NEXT is the one behind it, V_PREV the one in front. Origins are
; signed bytes relative to the owner, so a view may hang over its owner's
; edges.
;
; Every routine works on the view in self and keeps self, unless its
; header says otherwise.

V_CLASS         = 0             ; 2: the class's table of entry points
V_OWNER         = 2             ; 2: the group it is in, or 0
V_NEXT          = 4             ; 2: the view behind it, or 0
V_PREV          = 6             ; 2: the view in front of it, or 0
V_X             = 8             ; 1: origin in the owner, signed
V_Y             = 9
V_W             = 10            ; 1: size
V_H             = 11
V_STATE         = 12            ; 1: SF_ bits
V_OPTIONS       = 13            ; 1: OF_ bits
V_EVMASK        = 14            ; 1: the EV_ types it takes
V_CURSOR        = 15            ; 2: its cursor (step 6)
V_HELP          = 17            ; 2: help or command data
V_GROW          = 19            ; 1: GF_ bits: how it follows its owner's size
VIEW_SIZE       = 20            ; a class's own fields follow

; A group's fields, after the view's.
G_FIRST         = VIEW_SIZE     ; 2: its frontmost view
G_CURRENT       = VIEW_SIZE + 2 ; 2: its selected view, or 0
G_PHASE         = VIEW_SIZE + 4 ; 1: PH_, while it passes an event on
G_END           = VIEW_SIZE + 5 ; 1: the command a modal run ended with
GROUP_SIZE      = VIEW_SIZE + 6

; State (Turbo Vision's sfXxxx).
SF_VISIBLE      = %00000001
SF_SHADOW       = %00000010     ; casts a shadow, 1 right and 1 down
SF_ACTIVE       = %00000100     ; in the active window
SF_SELECTED     = %00001000     ; its owner's current view
SF_FOCUSED      = %00010000     ; on the chain of current views from the top
SF_DISABLED     = %00100000
SF_MODAL        = %01000000     ; runs modally: execute gets the events
SF_CURSOR       = %10000000     ; shows its cursor (step 6)

; cursor_at's row for a cursor that is not shown: outside any view, and
; off the screen wherever the view is.
OUT_OF_SIGHT    = 64

; Options (Turbo Vision's ofXxxx).
OF_SELECTABLE   = %00000001
OF_TOP_SELECT   = %00000010     ; selecting it brings it to the front
OF_FIRST_CLICK  = %00000100     ; the click that selects it is its too
OF_PRE_PROCESS  = %00001000     ; gets focused events before the current view
OF_POST_PROCESS = %00010000     ; and after it
OF_GROUP        = %10000000     ; holds views: the G_ fields are valid

; Grow modes (Turbo Vision's gfXxxx): which edges move with the owner's
; right and bottom edges when it changes size.
GF_GROW_LO_X    = %00000001
GF_GROW_LO_Y    = %00000010
GF_GROW_HI_X    = %00000100
GF_GROW_HI_Y    = %00001000
GF_GROW_ALL     = %00001111     ; keeps its place to the bottom right
GF_GROW_SIZE    = GF_GROW_HI_X | GF_GROW_HI_Y   ; grows with it

; A group's phase while it passes on a focused event (Turbo Vision's
; phaseType).
PH_FOCUSED      = 0
PH_PRE_PROCESS  = 1
PH_POST_PROCESS = 2

; How set_current treats the old and the new view (selectMode).
SELECT_NORMAL   = 0
SELECT_ENTER    = 1             ; the old one stays selected: a modal view starts
SELECT_LEAVE    = 2             ; the new one is not selected: it ends

; A class's table: an entry point for each, called through call_method
; with self, A and X as the arguments.
CLASS_DRAW          = 0         ; draws self with write_row
CLASS_HANDLE_EVENT  = 2         ; acts on event, and clears it if it took it
CLASS_SET_STATE     = 4         ; A: one SF_ bit; X: 0 to clear it, else set
CLASS_CHANGE_BOUNDS = 6         ; r0: the new rectangle, in the owner
CLASS_VALID         = 8         ; A: a command; returns C set to refuse it
CLASS_SHUTDOWN      = 10        ; before self goes away
CLASS_SIZE          = 12

; Calls an entry point of self's class.
.macro METHOD entry
        ldy     #entry
        jsr     call_method
.endmacro

; Saves self on the stack, and takes it back.
.macro PUSH_SELF
        lda     self
        pha
        lda     self+1
        pha
.endmacro

.macro POP_SELF
        pla
        sta     self+1
        pla
        sta     self
.endmacro

; Declares a view record with no class fields, not yet in a group.
.macro VIEW class, xx, yy, ww, hh, state, options, evmask, grow
        .word   class, 0, 0, 0
        .byte   xx, yy, ww, hh, state, options
        .ifblank evmask
        .byte   0
        .else
        .byte   evmask
        .endif
        .word   0, 0
        .ifblank grow
        .byte   0
        .else
        .byte   grow
        .endif
.endmacro

; Declares a group record, empty, not yet in a group.
.macro GROUP class, xx, yy, ww, hh, state, options, evmask, grow
        VIEW    class, xx, yy, ww, hh, state, options | OF_GROUP, evmask, grow
        .word   0, 0
        .byte   0, 0
.endmacro
