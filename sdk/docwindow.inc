; Windows with a document (class document_class, src/desk/document.s): the
; desktop does what every application with files does the same way, and the
; application what is its own.
;
; The desktop's part: the File menu's commands (New, Open, Save, Save as and
; Quit; the menu itself is the application's), the file dialog, the name and
; the drive, the title, "Save the changes?" before the document goes or the
; window closes, a document FILER opens (document.inc), a save that is
; begun and what is to follow it, the boxes that say what went wrong, and
; RUN/STOP while a file is read. While a file is read or written (D_BUSY)
; the title says so, the File menu's commands are disabled, and the window
; does not close; the application then leaves the document as it is.
;
; The application's part: a table of four routines (DE_). Each is called
; with self the window, and keeps it.
;
; The window needs a command set (W_COMMANDS), and the application's tag
; names FILEDLG. After window.inc, request.inc and document.inc.

; The File menu's commands, in one byte of the command set. Quit's is the
; application's, whatever its menu calls it.
CM_NEW          = 40
CM_OPEN         = 41
CM_SAVE         = 42
CM_SAVE_AS      = 43
CM_DOC_QUIT     = 44
CM_DOCUMENT     = 45            ; not in a menu: the document whose name is
                                ; kept (D_CHOSEN) is read
FILE_COMMANDS   = 5             ; those in the File menu
FILE_BYTE       = CM_NEW / 8    ; where they are in a command set
FILE_BITS       = (1 << FILE_COMMANDS) - 1

; The window's record: after its frame's.
D_FILE          = WINDOW_SIZE + VIEW_SIZE ; FL_SIZE: the file block; its
                                ; device is the drive a file was chosen on
                                ; last
D_ENTRIES       = D_FILE + FL_SIZE ; 2: the application's table (DE_)
D_CHANGED       = D_ENTRIES + 2 ; 2: the address of a byte that is not 0
                                ; while there are changes not saved; made 0
                                ; when the document is saved
D_BUSY          = D_CHANGED + 2 ; 1: IO_READ or IO_WRITE while the file is
                                ; read or written, or 0
D_THEN          = D_BUSY + 1    ; 1: the command the window gets once the
                                ; document is saved, or 0
D_SAYING        = D_THEN + 1    ; 2: what a box is still to say, once the
                                ; window has the focus; high byte 0: nothing
D_NAMED         = D_SAYING + 2  ; 1: not 0 when the document has a name
D_DRIVE         = D_NAMED + 1   ; 1: the drive of a document to open; before
                                ; doc_open: as init got it (0: none)
D_TITLE         = D_DRIVE + 1   ; 18: a space, then its name or "Untitled",
D_NAME          = D_TITLE + 1   ; ending in 0
D_CHOSEN        = D_NAME + DOC_NAME_MAX + 1 ; 17: the file dialog's name, or
                                ; that of the document to open
D_SIZE          = D_CHOSEN + DOC_NAME_MAX + 1

; The application's routines, by their place in its table.
DE_READ         = 0             ; a file is to be read, its name set: says in
                                ; the file block where to (RQ_DATA,
                                ; RQ_LENGTH) and whether in parts (FL_MORE).
                                ; C set when it cannot be, A/X a text that
                                ; says why
DE_WRITE        = 2             ; one is to be written: says what (and
                                ; FL_ROOM, for one in parts)
DE_DONE         = 4             ; what was asked for, or a part of it, is
                                ; read or written (D_BUSY, and the file
                                ; block's RQ_ERROR and RQ_ACTUAL). C set to
                                ; go on with the next part. C clear at the
                                ; end; for a file read, A/X a text that says
                                ; what is wrong with it, X 0 for what
                                ; RQ_ERROR says. With either the document
                                ; has no name
DE_EMPTY        = 6             ; the document goes: New, or a file being
                                ; read was stopped

; Declares a document window, its name before it as a label: its menu list
; and command set, its table, and its byte for D_CHANGED.
.macro DOCUMENT_WINDOW window, xx, yy, ww, hh, menu, commands, entries, changed
window: WINDOW_OF document_class, xx, yy, ww, hh, window + D_TITLE, WF_ALL, menu, commands
        FILE_BLOCK 8, 'S', window + D_NAME, 0, 0, window
        .word   entries, changed
        .res    D_SIZE - D_BUSY
    .if * - window <> D_SIZE
        .error "a document window's record"
    .endif
.endmacro
