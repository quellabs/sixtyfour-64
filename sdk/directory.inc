; The directory library, DIRECTORY (libraries/directory.s): reads a
; drive's directory for a program that lists files (the file dialog, the
; filer, the extension manager).
;
; A program that uses it names "DIRECTORY" in its tag and points a JMP at
; each entry it calls (LIB_ENTRY), from lib_find. The directory read is a block of
; its owner's, just as large as what it holds: each file's name ending
; in 0, and after that 0 the first letter of its type (DIR_SEQ, ...) and
; its size in the drive's blocks, two bytes (from version 3); then a
; table of the names' addresses, two bytes each. The listing
; ("$") is read a piece at a time and never kept whole, so a directory
; takes some 22 bytes a file. At most 128 files are listed; the system's
; own (SETTINGS) is left out.

; Its entries.
DIR_READ        = 0             ; A the drive, Y the files listed: DIR_,
                                ; X the owner of the block
                                ; returns A/X the block (to give back with
                                ; mem_dispose_block), r1 the table, Y how
                                ; many files; C set when there is none
                                ; (no room: nothing to give back)

DIR_SORT        = 1             ; r1 a directory's table, A how many files,
                                ; Y the order, DIR_BY_: the table sorted,
                                ; r1 kept
                                ; (from version 2)

; The orders. A directory comes as on the disk; only its table is sorted,
; so any order can follow any other without reading the disk again.
; Capitals, small and shifted letters are alike.
DIR_BY_NAME     = 0
DIR_BY_TYPE     = 1             ; by type's letter, then by name
DIR_BY_DISK     = 2             ; as on the disk
DIR_BY_SIZE     = 3             ; the largest first, then by name (from
                                ; version 3)

DIR_NAME_MAX    = 16            ; a file name's characters

; Which files are listed: those of a type (by its first letter), or all.
DIR_ALL         = 0
DIR_SEQ         = 'S'
DIR_PRG         = 'P'
DIR_USR         = 'U'
