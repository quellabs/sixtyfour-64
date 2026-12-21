; The directory library, DIRECTORY (libraries/directory.s): reads a
; drive's directory for a program that lists files (the file dialog, the
; filer, the extension manager).
;
; A program that uses it names "DIRECTORY" in its tag and points a JMP at
; DIR_READ (LIB_ENTRY), from lib_find. The directory read is a block of
; its owner's, just as large as what it holds: each file's name ending
; in 0, the byte after that 0 its type's first letter (DIR_SEQ, ...);
; then a table of the names' addresses, two bytes each. The listing
; ("$") is read a piece at a time and never kept whole, so a directory
; takes some 20 bytes a file. At most 128 files are listed; the system's
; own (EXTENSIONS) are left out.

; Its entries.
DIR_READ        = 0             ; A the drive, Y the files listed: DIR_,
                                ; X the owner of the block
                                ; returns A/X the block (to give back with
                                ; mem_dispose_block), r1 the table, Y how
                                ; many files; C set when there is none
                                ; (no room: nothing to give back)

DIR_NAME_MAX    = 16            ; a file name's characters

; Which files are listed: those of a type (by its first letter), or all.
DIR_ALL         = 0
DIR_SEQ         = 'S'
DIR_PRG         = 'P'
DIR_USR         = 'U'
