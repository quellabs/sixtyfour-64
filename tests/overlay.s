; The desktop's buffers for the tests (src/include/overlay.inc), in memory of
; their own: there the room is the jump table itself, not its image. And
; the two calls of the kernel's irq.s that the desktop makes, which these
; tests do not link: how often each was called.

        .include "overlay.inc"

        .export overlay, nmi_hold, nmi_free, nmi_holds, nmi_frees

; Not 0 at first, as it is not in the desktop.
        .segment "DATA"

overlay:        .res OV_CELLS_SIZE, $A5
nmi_holds:      .byte 0
nmi_frees:      .byte 0
        .assert OV_ROOM_END <= OV_LATER && OV_END <= OV_CELLS_SIZE, error

        .segment "CODE"

nmi_hold:
        inc     nmi_holds
        rts
nmi_free:
        inc     nmi_frees
        rts
