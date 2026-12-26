; Exomizer's decruncher (Magnus Lind's, tools/exomizer/exodecrs/exodecrunch.s,
; but for its zero page addresses), run forwards, for the o65 loader's packed files.
;
; It uses 6 bytes of the zero page from UNPACK_ZP on, after event and
; ticks (zp.s), and writes at r0, where the loader has it start: build.ps1
; changes the copy included here so. Its table is in its code, 140 bytes:
; build.ps1 puts the high bytes of the 16 length entries, which only the
; making of those entries reads (no length has a high byte here), where
; the low bytes of the last 16 entries are written after them.
; build.ps1 packs with sequences of at most 32 bytes (exomizer's -M, the
; loader's MAX_SEQUENCE), so it is built for none over 256: it keeps no
; high byte of a length.
; The loader checks a stream through calls build.ps1 puts in: its table,
; once made (table_made, X 0 after it), and what it is about to write. A
; literal comes from get_literal, and a sequence's length from
; take_sequence (in X, as the ldx it stands for), each counted off the
; part first: nothing is written past the part's end.

UNPACK_ZP       = $10

DECRUNCH_FORWARDS = 1
MAX_SEQUENCE_LENGTH_256 = 1
LITERAL_SEQUENCES_NOT_USED = 1  ; exomizer's -c
DONT_REUSE_OFFSET = 1           ; and -P 7

        .importzp r0
        .import table_made, get_literal, take_sequence

        .segment "HICODE"
        .include "exodecrunch.s"

        .export tabl_bi, tabl_lo
        .exportzp zp_len_lo             ; take_sequence's: the length
        .assert tabl_hi + 16 = tabl_lo + 52 && * = tabl_hi + 52, error, "build.ps1's shorter table"
