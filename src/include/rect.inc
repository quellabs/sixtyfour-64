; Rectangles: 4 signed bytes, as Turbo Vision's TRect: the top left
; (a, in) and the bottom right (b, just outside).

RECT_AX         = 0
RECT_AY         = 1
RECT_BX         = 2
RECT_BY         = 3
RECT_SIZE       = 4

; Compares A with a memory operand, signed: N set when A was less. A is
; changed. CMP is unsigned; SBC's V says when the sign is the wrong way.
.macro LESS_SIGNED operand
        sec
        sbc     operand
        bvc     :+
        eor     #$80
:
.endmacro
