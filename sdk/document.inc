; Documents: files an application made, which FILER opens in it.
;
; A document is a SEQ file whose first line is DOC_MARK, the name of its
; application's file, a space and the version of the format, then RETURN:
; "64:CALC64 1". Any other SEQ file is a text, NOTEPAD's.
;
; Whoever wants one opened puts the file's name in doc_name (at most
; DOC_NAME_MAX characters, ending in 0) and calls app_open with the
; application's name and the drive the file is on. An application that is
; started so has the drive in X at its init; one that runs gets CM_APP_OPEN
; with its owner, then the drive. doc_name stays as it is until it
; returns. X 0 at init: no document.

        .define DOC_MARK "64:"
DOC_NAME_MAX    = 16            ; a file name's characters
