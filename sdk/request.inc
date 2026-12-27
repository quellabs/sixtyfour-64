; Requests (docs/plan.md, "Requests"): how a program has a device do
; something, as the Amiga's IORequest. It fills one in and hands it to
; begin_io, which returns at once, or do_io, which waits; the extension
; that took the device does the work, in pieces while the system is idle,
; and replies: RQ_DONE becomes 1, and the view in RQ_REPLY, if any, gets
; CM_IO_DONE as a broadcast with the request as its info.
;
; A whole file is read or written with one call, read_file or write_file,
; and a file block (below): the kernel makes the requests, and the view is
; told once.
;
; Storage commands, for drives on the serial bus:
;
;   IO_OPEN   opens a channel (RQ_UNIT: the secondary address, 0 to 13;
;             14 is read_file's and write_file's)
;             with the name at RQ_DATA, RQ_LENGTH characters: a file
;             ("NAME,S,R"), or "$" on unit 0 for the directory as LOAD"$"
;             gives it
;   IO_READ   reads up to RQ_LENGTH bytes from a unit into RQ_DATA; at the
;             end of the file RQ_ERROR is IO_END, RQ_ACTUAL what was read
;   IO_WRITE  writes RQ_LENGTH bytes from RQ_DATA to a unit
;   IO_CLOSE  closes a unit
;
; Unit 15 is the drive's command channel: a drive command is an IO_WRITE
; to it, its status an IO_READ from it; it needs no IO_OPEN.
;
; UNIT_FAST, added to an IO_OPEN's unit, asks for a file to be read fast
; where the drive allows (one that runs a 1541's DOS, a 1571 too): it is read from its
; start, through IO_READs on the unit, and closed, nothing else asked of
; any drive meanwhile (another request stops it: its reads fail). The
; drive's status is not to be asked about it; a file that is not there
; gives IO_NO_FILE. The extension takes UNIT_FAST away when it opens the
; file the usual way instead.
;
; A file read fast can be read from a place on: what a place is, only the
; extension that gave it knows (4 bytes; the first is never 0). It is
; refused once a disk was put in or taken out, or the drive opened a file
; without UNIT_FAST. It does not say which file is there: whoever keeps
; one checks what is read by it. In RQ_UNIT, for IO_OPEN beside UNIT_FAST:
;
;   UNIT_PLACE  IO_OPEN: no name; the place in RQ_PLACE, and RQ_SKIP blocks
;               (of 254 bytes) of the file passed over from there
;               IO_CLOSE: RQ_PLACE becomes the place of the first block read
;   UNIT_AT     IO_OPEN: the file by its name, from its block RQ_BLOCK on
;               IO_CLOSE: RQ_PLACE becomes the place of the block after the
;               last one read
;
; An IO_CLOSE gives 0 for a place there is not, or not known. A drive that
; cannot do either answers IO_BAD_COMMAND to the IO_OPEN; a place
; refused, or a file shorter than the blocks asked for, gives
; IO_NO_FILE.

; What begin_io clears comes first, then the system's, then what the
; program fills in.
RQ_ACTUAL       = 0             ; 2: how much was done
RQ_ERROR        = 2             ; 1: set by the extension
RQ_DONE         = 3             ; 1: 1 once replied to
RQ_REPLY        = 4             ; 2: the view to tell when done, or 0
RQ_NEXT         = 6             ; 2: the system's and the extension's link
RQ_DEVICE       = 8             ; 1: the device, 8 to 15 for drives
RQ_UNIT         = 9             ; 1: which part of it (and UNIT_FAST)
RQ_COMMAND      = 10            ; 1: IO_
RQ_POSITION     = 11            ; 4: as the command says; for drives:
RQ_PLACE        = RQ_POSITION   ; 4: a place
RQ_BLOCK        = RQ_POSITION   ; 1: the block to start at (UNIT_AT)
RQ_LENGTH       = 15            ; 2: how much to do
RQ_SKIP         = RQ_LENGTH     ; 1: blocks to pass over (UNIT_PLACE: no name)
RQ_DATA         = 17            ; 2: where the data or the name is
RQ_SIZE         = 19

; A file block, for read_file and write_file: a request, then the file's
; name. The program fills in RQ_DEVICE, RQ_DATA (the buffer), RQ_LENGTH
; (what to write, or the most to read), RQ_REPLY (the view to tell),
; FL_NAME and FL_TYPE; the kernel does the rest, RQ_COMMAND too:
; RQ_ERROR is IO_OK when all of the file is read or written, and RQ_ACTUAL
; how much that was. A file written takes the place of one of that name.
FL_NAME         = RQ_SIZE       ; 2: the name's address; it ends with a 0,
                                ;    and has at most 16 characters
FL_TYPE         = RQ_SIZE + 2   ; 1: the file's type: 'S', 'P' or 'U'
FL_SIZE         = RQ_SIZE + 3

UNIT_FAST       = $40           ; IO_OPEN: read fast if the drive can
UNIT_PLACE      = $20           ; read from a place; or tell places
UNIT_AT         = $10           ; read from block RQ_BLOCK on; or tell the
                                ; place after
PLACE_SIZE      = 4

; Commands.
IO_OPEN         = 1
IO_READ         = 2
IO_WRITE        = 3
IO_CLOSE        = 4

; Errors.
IO_OK           = 0
IO_END          = 1             ; the end of the file: not a failure
IO_NO_DEVICE    = 2             ; no device there, or no extension for it
IO_TIMEOUT      = 3             ; the device did not answer in time
IO_BAD_COMMAND  = 4
IO_NO_FILE      = 5             ; a file opened with UNIT_FAST is not there,
                                ; or one that read_file was to read
IO_TOO_LONG     = 6             ; read_file: the file goes on after
                                ; RQ_LENGTH bytes, which were read
IO_DRIVE        = 7             ; read_file, write_file: the drive's
                                ; status says an error (20 or more)

; Declares a request.
.macro REQUEST device, unit, command, data, length, reply
        .word   0
        .byte   0, 0
        .word   reply, 0
        .byte   device, unit, command
        .dword  0
        .word   length, data
.endmacro

; Declares a file block.
.macro FILE_BLOCK device, type, name, data, length, reply
        REQUEST device, 0, 0, data, length, reply
        .word   name
        .byte   type
.endmacro
