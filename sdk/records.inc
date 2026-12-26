; The records library, RECORDS (libraries/records.s): small files of
; settings, a program's own or the system's (sdk/settings.inc). Such a
; file is one block at most, read into a buffer of the caller's:
;
;   2  "64"
;   1  the file's kind: 'S' the system's settings, else the program's own
;      letter, so that one is not taken for another; never ':', a
;      document's (document.inc)
;      the records, each its tag (1 byte, not 0), its data's length (1
;      byte) and the data
;   1  0, the end
;
; A program that changes a record reads the file, puts the record and
; saves it, all at once, and leaves the records it does not know as they
; are. Two programs that save at the same time may lose one's change,
; never the file.
;
; A program that uses it names "RECORDS" in its tag and points a JMP at
; each entry it calls (LIB_ENTRY), from lib_find. r2 is the buffer for
; every entry, REC_BUFFER bytes, and is kept by REC_FIND, REC_PUT and
; REC_DROP. A record's place is where it is in the buffer: its data is at
; the place + REC_DATA.

REC_BUFFER      = 256           ; the caller's buffer
REC_MAX         = 254           ; the bytes a file has at most
REC_KIND        = 2             ; where its kind is
REC_FIRST       = 3             ; the first record's place
REC_DATA        = 2             ; from a record's place to its data
REC_NAME_MAX    = 12            ; a file name's characters (".TMP" follows)

; Its entries.
REC_READ        = 0             ; A the drive, X the kind, r1 the file's name
                                ; ending in 0: read into the buffer; C set
                                ; when it is missing or damaged: the buffer
                                ; then a file of that kind with no records
REC_FIND        = 1             ; A a tag, Y the place to look from
                                ; (REC_FIRST): Y its place, A its data's
                                ; length, X the place to look on from for
                                ; the next; C set when there is none, Y 0
REC_PUT         = 2             ; A a tag, X its data's length, r1 the data
                                ; (not in the buffer), Y the place of the
                                ; record it replaces, or 0 (so after a
                                ; REC_FIND either way); C set when there is
                                ; no room, nothing changed
REC_DROP        = 3             ; Y a record's place: taken out
REC_SAVE        = 4             ; A the drive, r1 the name: written as
                                ; <name>.TMP, which then takes the old
                                ; file's place; C set when it failed, r1
                                ; why, as a text, the old file as it was
