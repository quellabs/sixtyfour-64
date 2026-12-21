; The file dialog widget, FILEDLG (widgets/filedlg.s), as Turbo Vision's
; TFileDialog: a file name to type, the files on a drive in a list box to
; pick one from (focusing a file puts its name in the line; a double
; click or SPACE picks it), the drive in radio buttons beside it (8 to
; 11 and the RAM disk; one that did not answer at start lists nothing),
; OK and Cancel. It needs DIRECTORY and LISTBOX. From version 3 (the
; widget's) it takes and gives the drive.
;
; A program that uses it names "FILEDLG" in its tag and points a JMP at
; FD_RUN (WIDGET_ENTRY), from widget_find. FD_READ is DIRECTORY's
; DIR_READ (sdk/directory.inc), kept for programs built before it: a
; program that lists files itself names DIRECTORY instead.

; Its entries.
FD_RUN          = 0             ; A/X the title (" Open ", ending in 0),
                                ; r1 the name (FD_NAME_MAX + 1 bytes: the
                                ; one to show first, then the one chosen,
                                ; ending in 0), r2's low byte the drive to
                                ; show first (8 to 11, 16; else 8), Y the
                                ; files listed: FD_
                                ; returns A: CM_OK, r2's low byte then the
                                ; drive chosen; or CM_CANCEL (also when no
                                ; name was given)
FD_READ         = 1             ; A the drive, Y the files listed: FD_,
                                ; X the owner of the block
                                ; returns A/X the block (to give back with
                                ; mem_dispose_block), r1 the table, Y how
                                ; many files; C set when there is none
                                ; (no room: nothing to give back)

FD_NAME_MAX     = 16            ; a file name's characters (DIR_NAME_MAX)

; Which files are listed: DIRECTORY's DIR_ (sdk/directory.inc).
FD_ALL          = 0
FD_SEQ          = 'S'
FD_PRG          = 'P'
FD_USR          = 'U'
