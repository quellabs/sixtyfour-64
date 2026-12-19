; The file dialog widget, FILEDLG (widgets/filedlg.s), as Turbo Vision's
; TFileDialog: a file name to type, and the files on drive 8 in a list box
; to pick one from (focusing a file puts its name in the line; a double
; click or SPACE picks it), OK and Cancel. It needs LISTBOX.
;
; A program that uses it names "FILEDLG" in its tag and points a JMP at
; FD_RUN (WIDGET_ENTRY), from widget_find. FD_READ reads a drive's
; directory as the dialog does, for a program that lists files itself
; (the shell).
;
; The directory read is a block of its owner's: the listing as the drive
; gives it ("$"), each file's name in it ending in 0, the byte after that
; 0 its type's first letter (FD_SEQ, ...); then a table of the names'
; addresses, two bytes each. The system's own files (EXTENSIONS) are left
; out.

; Its entries.
FD_RUN          = 0             ; A/X the title (" Open ", ending in 0),
                                ; r1 the name (FD_NAME_MAX + 1 bytes: the
                                ; one to show first, then the one chosen,
                                ; ending in 0), Y the files listed: FD_
                                ; returns A: CM_OK, or CM_CANCEL (also when
                                ; no name was given)
FD_READ         = 1             ; A the drive, Y the files listed: FD_,
                                ; X the owner of the block
                                ; returns A/X the block (to give back with
                                ; mem_dispose_block), r1 the table, Y how
                                ; many files; C set when there is none
                                ; (no room: nothing to give back)

FD_NAME_MAX     = 16            ; a file name's characters

; Which files are listed: those of a type (by its first letter), or all.
FD_ALL          = 0
FD_SEQ          = 'S'
FD_PRG          = 'P'
FD_USR          = 'U'
