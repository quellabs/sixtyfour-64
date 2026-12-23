; Exomizer's decruncher (Magnus Lind's, tools/exomizer/exodecrs/exodecrunch.s,
; but for its zero page addresses), run forwards, for the o65 loader's packed files.
;
; It uses 8 bytes of the zero page from UNPACK_ZP on, after event and
; ticks (zp.s): build.ps1 puts them into the copy included here. Its
; 156-byte table is in its code.
; build.ps1 packs with sequences of at most 32 bytes (exomizer's -M, the
; loader's MAX_SEQUENCE), so it is built for none over 256: it keeps no
; high byte of a length.
; The loader checks a stream against the decruncher's own state: its
; table, where it writes, and the call that starts its main loop.

UNPACK_ZP       = $10

DECRUNCH_FORWARDS = 1
MAX_SEQUENCE_LENGTH_256 = 1
LITERAL_SEQUENCES_NOT_USED = 1  ; exomizer's -c
DONT_REUSE_OFFSET = 1           ; and -P 7

        .segment "HICODE"
        .include "exodecrunch.s"

        .export tabl_bi, tabl_lo, tabl_hi, literal_start1, decrunch_table
        .exportzp zp_dest_hi
