; The desktop's buffers for the tests (src/include/overlay.inc), in memory of
; their own: there the room is the jump table itself, not its image.

        .include "overlay.inc"

        .export overlay

; Not 0 at first, as it is not in the desktop.
        .segment "DATA"

overlay:        .res OV_CELLS_SIZE, $A5
        .assert OV_ROOM_END <= OV_LATER && OV_END <= OV_CELLS_SIZE, error
