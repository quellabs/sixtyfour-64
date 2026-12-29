; Where the desktop's buffers and scratch variables are in the memory it
; needs no more once it runs (src/desk/overlay.s): from the symbol overlay
; on, first the image of its room, which the kernel has copied to MAIN_ROOM
; by the time any of its code runs, then the code that runs only at its
; start (segment ONCE).
;
; The room's part is for what the start uses too; the start's code (from
; OV_LATER on) for the rest. A menu's saved cells take all of it: while a
; menu's box is open nothing is drawn but the box, no program is loaded, no
; message shown and no event given to a view, and what is here is not needed
; when it closes. So nothing may be here that lasts from one event to the
; next. None of it is cleared: each is written before it is read.

OV_DRAW         = 0                     ; draw.s
OV_DIRTY        = OV_DRAW + 189         ; dirty.s
OV_GROUP        = OV_DIRTY + 32         ; group.s
OV_VIEW         = OV_GROUP + 9          ; view.s
OV_APP          = OV_VIEW + 5           ; app.s
OV_SHAPE        = OV_APP + 82           ; seg.s: the pointer's shape
OV_ROOM_END     = OV_SHAPE + 63         ; at most the room's size

OV_LATER        = 388                   ; at least the room's size
OV_WINDOW       = OV_LATER              ; window.s
OV_DIALOG       = OV_WINDOW + 13        ; dialog.s
OV_CONTROLS     = OV_DIALOG + 6         ; controls.s, cluster.s, input.s
OV_CLUSTER      = OV_CONTROLS + 5
OV_INPUT        = OV_CLUSTER + 1
OV_SEG          = OV_INPUT + 3          ; seg.s
OV_TIMER        = OV_SEG + 4            ; timer.s
OV_FULL         = OV_TIMER + 4          ; fullscreen.s
OV_END          = OV_FULL + 3

OV_CELLS        = 0                     ; menu.s: the cells under a menu's box
OV_CELLS_SIZE   = 2 * 375

; Declares variables there: OVERLAY and the place of a file's first, then
; for each its name and how many bytes it has; OVERLAY_END and the place
; that is the next file's.
.macro OVERLAY first
        ov_place .set first
.endmacro
.macro OV name, bytes
        name = overlay + ov_place
        ov_place .set ov_place + bytes
.endmacro
.macro OVERLAY_END next
        .assert ov_place = next, error, "overlay.inc's size"
.endmacro
