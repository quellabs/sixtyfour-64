; Exomizer's decruncher (Magnus Lind's, tools/exomizer/exodecrs/exodecrunch.s,
; included unchanged), run forwards, for the o65 loader's packed files.
;
; It uses the zero page $9E, $9F, $A7, $A8, $AE, $AF and $FD to $FF, none
; of them the system's ($02 up), and keeps its 156-byte table in its code.
; The loader checks a stream against the decruncher's own state: its
; table, where it writes, and the call that starts its main loop.

DECRUNCH_FORWARDS = 1

        .segment "HICODE"
        .include "exodecrunch.s"

        .export tabl_bi, tabl_lo, tabl_hi, literal_start1
        .exportzp zp_dest_hi
