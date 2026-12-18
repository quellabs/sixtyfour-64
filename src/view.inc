; Views (docs/plan.md, "Objects in machine code"). Step 2 uses the
; record's place, size, links and state to draw; the rest comes in step 3.
;
; A group's views are a list from the front (G_FIRST) to the back: each
; view's V_NEXT is the one behind it, V_PREV the one in front. Origins are
; signed bytes relative to the owner, so a view may hang over its owner's
; edges.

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
V_EVMASK        = 14            ; 1: the events it takes (step 3)
V_CURSOR        = 15            ; 2: its cursor (step 3)
V_HELP          = 17            ; 2: help or command data (step 3)
VIEW_SIZE       = 20            ; a class's own fields follow

G_FIRST         = VIEW_SIZE     ; 2: a group's frontmost view
GROUP_SIZE      = VIEW_SIZE + 2

; State.
SF_VISIBLE      = %00000001
SF_SHADOW       = %00000010     ; casts a shadow, 1 right and 1 down
SF_ACTIVE       = %00000100     ; the active window (its frame)

; Options.
OF_GROUP        = %10000000     ; holds views: G_FIRST is valid

; A class's table.
CLASS_DRAW      = 0             ; draws self; must keep self

; Declares a view record with no class fields.
.macro VIEW class, owner, next, prev, xx, yy, ww, hh, state, options
        .word   class, owner, next, prev
        .byte   xx, yy, ww, hh, state, options, 0
        .word   0, 0
        .byte   0
.endmacro
