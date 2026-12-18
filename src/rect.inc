; Rectangles: 4 signed bytes, as Turbo Vision's TRect: the top left
; (a, in) and the bottom right (b, just outside).

RECT_AX         = 0
RECT_AY         = 1
RECT_BX         = 2
RECT_BY         = 3
RECT_SIZE       = 4

; Compares A with a memory operand, signed: afterwards N is set when A was
; less. A is changed. (The 6510's CMP compares unsigned; SBC's overflow
; flag tells when the sign of the difference is the wrong way round.)
.macro LESS_SIGNED operand
        sec
        sbc     operand
        bvc     :+
        eor     #$80
:
.endmacro
