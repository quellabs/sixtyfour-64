; Exomizer's decruncher (Magnus Lind's, tools/exomizer/exodecrs/exodecrunch.s,
; included unchanged), as the system's: the same routine pack/unpack.s
; unpacks the system with at start, here forwards and with its bit reads
; shared (shorter). The o65 loader (o65.s) unpacks packed files with it.
;
; It uses the zero page $9E, $9F, $A7, $A8, $AE, $AF and $FD to $FF, none
; of them the system's ($02 up), and its table of 156 bytes in its code.

DECRUNCH_FORWARDS = 1

        .segment "HICODE"
        .include "exodecrunch.s"
