; The desktop's memory used twice: where its room's image and the code of
; its start were, buffers are once they are done with (overlay.inc). The
; linker file (cfg/desktop.cfg) puts the two segments one after the other.

        .include "overlay.inc"

        .import room, __ROOM_SIZE__, __ONCE_SIZE__
        .export overlay

overlay         = room

        .assert OV_ROOM_END <= __ROOM_SIZE__, lderror, "the buffers of the start run into its code"
        .assert __ROOM_SIZE__ <= OV_LATER, lderror, "variables of later in the room"
        .assert OV_END <= OV_CELLS_SIZE, error
        .assert OV_CELLS + OV_CELLS_SIZE <= __ROOM_SIZE__ + __ONCE_SIZE__, lderror, "the saved cells run into the code"
