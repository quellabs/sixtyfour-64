; Segments (docs/plan.md, "Segments"): parts of a program's code that are
; read when they are called and thrown away when the room is needed. A
; segment is a library that belongs to one program: a record of the
; program's own file, known by its number, from 1. What a program has of
; them is in a table the kernel makes when it reads the program, whose
; address it puts in the program's tag (TAG_SEGMENTS; 0: it has none).
; The table is the program's owner's; programs leave it alone.

SEGMENTS_MAX    = 8             ; a program's
SEGMENT_BLOCK   = 254           ; each starts a new one of the file

; The bytes of the option O65_SEGMENTS in a file's header, and so the
; table's first: in the program's, its stamp (its high byte never 0) and
; each segment's first block in the file, 0 for one there is not; in a
; segment's, the program's stamp and the segment's number.
SG_STAMP        = 0             ; 2
SG_BLOCKS       = 2             ; SEGMENTS_MAX
SG_OPTION       = SG_BLOCKS + SEGMENTS_MAX

; The rest of the table.
SG_PLACES       = SG_OPTION     ; PLACE_SIZE each: where it is on the disk
                                ; (request.inc), or 0: not known
SG_DATA         = SG_PLACES + 4 * SEGMENTS_MAX ; 2: the program's data block
SG_DEVICE       = SG_DATA + 2   ; 1: the drive its file is on
SG_OWNER        = SG_DEVICE + 1 ; 1: whose the program is
SG_NAME         = SG_OWNER + 1  ; 17: its file's name, ending in 0
SG_SIZE         = SG_NAME + 17

; A segment's name for lib_use, lib_find and lib_release: its number, and
; its program's tag. The program's own; it goes nowhere in a list of names.
.macro SEGMENT_NAME number, tag
        .byte   number
        .word   tag
.endmacro
