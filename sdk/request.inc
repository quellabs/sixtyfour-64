; Requests (docs/plan.md, "Requests"): how a program has a device do
; something, as the Amiga's IORequest. It fills one in and hands it to
; begin_io, which returns at once, or do_io, which waits; the extension
; that took the device does the work, in pieces while the system is idle,
; and replies: RQ_DONE becomes 1, and the view in RQ_REPLY, if any, gets
; CM_IO_DONE as a broadcast with the request as its info.
;
; A file is read or written with one call, read_file or write_file, and
; a file block (below): the kernel makes the requests, and the view is
; told once. A file too long for one buffer goes a part at a time, the
; same call for each (FL_MORE).
;
; Storage commands, for drives on the serial bus:
;
;   IO_OPEN   opens a channel (RQ_UNIT: the secondary address, 0 to 12;
;             13 and 14, UNIT_FILES and the one below, are read_file's
;             and write_file's)
;             with the name at RQ_DATA, RQ_LENGTH characters: a file
;             ("NAME,S,R"), or "$" on unit 0 for the directory as LOAD"$"
;             gives it. The kernel's own, for read_file and write_file,
;             has the file block in RQ_FILE: a file to be written whose
;             room the extension knows the device has not (FL_ROOM) is
;             refused, IO_FULL, with nothing written and a file of that
;             name left as it was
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
; file the usual way instead: on a drive that cannot, and while the
; kernel has a file open on the drive (read_file, write_file), whose
; buffers in the drive reading fast would take.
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
RQ_FILE         = RQ_POSITION   ; 2: IO_OPEN on UNIT_FILES or the one
                                ;    below: the file block the kernel
                                ;    opens the file for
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
;
; A part of a file: the RQ_LENGTH bytes from RQ_POSITION on (0, as the
; macro leaves it: the file's start). With FL_MORE not 0 the file stays
; open when there is more of it, and the kernel moves RQ_POSITION on past
; the part, so that the same call with the block as it is gives the part
; after it. A read then ends with IO_TOO_LONG while the file goes on, and
; with IO_OK at its end (RQ_ACTUAL may be less than asked for, or 0); a
; part written ends with IO_OK, and the last part is the one written
; with FL_MORE 0. A program that stops before the end gives the block to
; io_cancel, which closes the file. To read from another place, put it
; in RQ_POSITION; a file is written from its start to its end only.
;
; A file written needs room on its disk, and a drive that runs out of it
; halfway leaves a file that is not closed, and blocks that stay taken.
; So the extension looks before the file is opened, and write_file ends
; with IO_FULL, nothing written, when there is no room: for a file
; written whole, by its length; for one in parts, by FL_ROOM, which its
; program fills in when it knows (0: it does not; the file is opened
; with the room there is, and a part that would go past it is refused,
; IO_FULL, before it is sent). A file that takes the place of another
; needs its room beside it.
;
; Two files are open at a time, so that a program reads one and writes
; another in turns (a copy); a file that finds both places taken waits
; until one is closed.
FL_NAME         = RQ_SIZE       ; 2: the name's address; it ends with a 0,
                                ;    and has at most 16 characters
FL_TYPE         = RQ_SIZE + 2   ; 1: the file's type: 'S', 'P' or 'U'
FL_MORE         = RQ_SIZE + 3   ; 1: not 0: more of the file is to follow
                                ;    this part, and it stays open
FL_ROOM         = RQ_SIZE + 4   ; 2: a file written in parts: what it will
                                ;    take at most, in pages of 256 bytes
                                ;    (a file's blocks in a directory do as
                                ;    they are); 0: not known
FL_SIZE         = RQ_SIZE + 6

; A DOS command (S0:name, R0:new=old, V0) sent without waiting for it:
; write_file with a REQUEST on UNIT_DOS, RQ_DATA the command and
; RQ_LENGTH its length. It waits its turn among the files, and its view
; is told when the drive has done it, however long that takes. RQ_ERROR
; is then IO_OK, or by the drive's status (20 and up) IO_NO_FILE (62) or
; IO_DRIVE, or IO_NO_DEVICE or IO_TIMEOUT when no status came. Where the
; command was is the status, as text ending in 0, whenever one came: the
; buffer has COMMAND_STATUS + 1 bytes, and stays the request's until its
; view is told.
UNIT_DOS   = 15            ; a drive's command channel
COMMAND_STATUS   = 40            ; the most a status is long

UNIT_FILES      = 14            ; the kernel's own, and the one below it:
                                ; read_file, write_file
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
IO_FULL         = 8             ; write_file: the disk has no room for the
                                ; file, which was not begun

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
.macro FILE_BLOCK device, type, name, data, length, reply, more
        REQUEST device, 0, 0, data, length, reply
        .word   name
.ifblank more
        .byte   type, 0
.else
        .byte   type, more
.endif
        .word   0
.endmacro
