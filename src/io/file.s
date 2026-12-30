; Reading programs (the main program, applications, libraries) from the
; drive the caller names, through requests, whatever kind of drive it
; is. At start they come through the boot loader instead (start_load,
; a JMP to kxt_load while the main program is read then), from the
; system drive.
;
; A program with segments (segment.inc) gets its table of them here, and
; they are read here (load_segment): by their place on the disk where the
; drive tells places (request.inc), else by the file's name, from their
; first block on where the drive can, else reading over what is before
; it. A place learnt is kept in the table. When what is read by one is not
; the segment (its stamp and number are wrong, the disk was changed), every
; place is forgotten and the file is opened by its name.

        .include "request.inc"
        .include "o65.inc"
        .include "tag.inc"
        .include "segment.inc"

        .export dos_command, load_file, start_load, load_done, load_name, load_segment
        .export seg_table, seg_table_hi

        .importzp r0, r1
        .importzp o65_want, o65_text, o65_data, o65_kind, o65_owner
        .import chunk_next, chunk_byte
        .importzp chunk_left
        .import o65_load, o65_give_back, o65_segments, seg_want
        .import do_io, dos_status, mem_new_block
        .import word_at_r1, set_r1      ; memory.s's

UNIT            = 2             ; the channel they are read through
CHUNK           = 127           ; bytes read at a time: two in a block, as a
                                ; place told counts from the last one read
NAME_MAX        = 16

        .segment "DATA"

; The one request that opens (chunk then its name), reads and closes, and
; sends a command (dos_command), as only one of them is ever done at a time.
file_rq:    REQUEST 8, UNIT, IO_OPEN, chunk, 0, 0

        .segment "HIBSS"

chunk:      .res CHUNK          ; what was read; first the name and ",U,R"
        .assert NAME_MAX + 4 <= CHUNK, error, "the name must fit in chunk"
        .assert 2 * CHUNK = SEGMENT_BLOCK, error, "a block is two chunks"
load_name:  .res NAME_MAX + 1   ; the name of the file opened last, ending in 0

        .segment "KERNELZP": zeropage

saved_x:    .res 1
saved_y:    .res 1

        .segment "RODATA"

suffix:     .byte ",U,R"

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads a program from a drive (jump table). At start, while the boot
; loader reads, it comes from the system drive whatever X says.
;
; @param r1  its name, ending in 0; or a 0 and its place on the disk
;            (PLACE_SIZE bytes, request.inc), for a file without segments
; @param A   the kind it must be
; @param X   the drive's device number
; @param Y   the owner of its memory
; @return C  set when it could not be read: A then why (an O65_ error, or
;            0 when the drive could not open it), and for O65_WRONG_KIND
;            X its kind; else A/X its text, which starts with its tag.
;            Changes r0 to r3.
; ------------------------------------------------------------------------
load_file:
        stx     file_rq + RQ_DEVICE     ; the drive read from
start_load:                             ; jmp kxt_load while the system starts
        bit     start_load              ; (mainprog.s writes it), else nothing
        sta     o65_want
        sty     load_owner
        ldx     #UNIT | UNIT_FAST
        jsr     open_file
        bcs     load_done               ; A 0
        jsr     load_opened

load_done:                              ; kxt_load's end too
        bcs     @failed
        lda     o65_segments + SG_STAMP + 1
        beq     @loaded                 ; it has no segments
        jsr     make_table
        bcs     @failed
@loaded:
        lda     o65_text
        ldx     o65_text + 1
        rts
@failed:
        ldx     o65_kind
        rts

; ------------------------------------------------------------------------
; Loads the file opened, into memory of load_owner, and closes it.
;
; @return as o65_load
; ------------------------------------------------------------------------
load_opened:
        lda     #<file_byte
        ldx     #>file_byte
@load_owner:
        ldy     #0                      ; load_owner, written elsewhere
        jsr     o65_load
        php
        pha
        jsr     close_file
        pla
        plp
        rts

load_owner  = @load_owner + 1           ; its memory's owner

; ------------------------------------------------------------------------
; Makes the table of segments of the program just loaded, and puts its
; address in the program's tag. The first segment's place is what closing
; the file told: the block after the program's last.
;
; @return C  set when there is no room: the program is given back, A
;            O65_NO_ROOM
; ------------------------------------------------------------------------
make_table:
        lda     #SG_SIZE
        ldx     #0
        ldy     o65_owner
        jsr     mem_new_block
        bcs     table_no_room
        jsr     set_r1
        jsr     put_in_tag              ; TAG_SEGMENTS

        ldy     #SG_SIZE - 1
@byte:
        lda     load_name - SG_NAME,y
        cpy     #SG_NAME
        bcs     @store
        lda     o65_segments,y
        cpy     #SG_OPTION
        bcc     @store
        lda     #0
@store:
        sta     (r1),y
        dey
        bpl     @byte

        ldy     #SG_DATA
        lda     o65_data
        sta     (r1),y
        iny
        lda     o65_data + 1
        sta     (r1),y
        iny
        lda     file_rq + RQ_DEVICE
        sta     (r1),y
        iny
        lda     o65_owner
        sta     (r1),y
        .assert SG_DEVICE = SG_DATA + 2 && SG_OWNER = SG_DEVICE + 1, error, "make_table's inys"
        ldx     #1
        ; fall through

; ------------------------------------------------------------------------
; Keeps the place the file's closing told as segment X's.
;
; @param r1  the table
; @return C  clear
; ------------------------------------------------------------------------
keep_place:
        jsr     place_of
        ldx     #<-PLACE_SIZE
@byte:
        lda     file_rq + RQ_PLACE + PLACE_SIZE - $100,x
        sta     (r1),y
        iny
        inx
        bne     @byte
        clc
        rts

table_no_room:
        jsr     o65_give_back
        lda     #O65_NO_ROOM
no_segment:                             ; load_segment's too
        sec
        rts

; ------------------------------------------------------------------------
; Finds segment X's place in the table at r1.
;
; @return Y  where it is; A its first byte, Z set when it is not known.
;            Keeps X.
; ------------------------------------------------------------------------
place_of:
        .assert PLACE_SIZE = 4, error, "place_of's shifts"
        txa
        asl
        asl
        adc     #SG_PLACES - PLACE_SIZE ; C clear
        tay
        lda     (r1),y
        rts

; ------------------------------------------------------------------------
; Points r1 at the table of segments (seg_table), or at the file's name
; in it.
; ------------------------------------------------------------------------
name_to_r1:
        lda     #SG_NAME
        .byte   $2C                     ; bit abs: skips the lda
table_to_r1:
        lda     #0
        clc
        adc     #0
seg_table       := * - 1                ; library.s's find writes both
        sta     r1
        lda     #0
seg_table_hi    := * - 1
        adc     #0
        sta     r1 + 1
        rts

; ------------------------------------------------------------------------
; Puts A and X in the tag of what was read: TAG_SEGMENTS, a program's table
; of segments, or in a segment TAG_DATA, its program's data. Keeps X.
; ------------------------------------------------------------------------
put_in_tag:
        .assert TAG_DATA = TAG_SEGMENTS, error, "put_in_tag has one place"
        ldy     #TAG_SEGMENTS
        sta     (o65_text),y
        iny
        txa
        sta     (o65_text),y
        rts

; ------------------------------------------------------------------------
; Reads the segment whose number is in seg_want, of the program whose
; table is seg_table (high byte 0: none), and puts the address of that
; one's data in its tag.
;
; @param A  the program's owner
; @param X  the drive its file is on
; @return C  set when it could not be read: A then why, as load_file; else
;            o65_handle is its code. Changes r0 to r3.
; ------------------------------------------------------------------------
load_segment:
        stx     file_rq + RQ_DEVICE
        sta     load_owner
        lda     seg_table_hi
        beq     no_segment              ; the program has no segments: A 0
        jsr     table_to_r1
        ldy     #SG_STAMP + 1
        jsr     word_at_r1
        sta     seg_want
        stx     seg_want + 1
        lda     #KIND_SEGMENT
        sta     o65_want
        ldx     seg_want + 2
        jsr     block_of
        sta     block
        beq     no_segment              ; no such segment: A 0

        ; By the nearest place known, its own or one before it, and the
        ; blocks from there to pass over.
@near:
        jsr     place_of
        bne     @known
        dex
        bne     @near
        beq     @by_name                ; always
@known:
        txa                             ; the segment its place is counted
        pha                             ; from
        ldx     #<-PLACE_SIZE
@byte:
        lda     (r1),y
        sta     file_rq + RQ_PLACE + PLACE_SIZE - $100,x
        iny
        inx
        bne     @byte
        pla
        tax
        jsr     block_of
        eor     #$FF                    ; block less it
        sec
@block:
        adc     #0                      ; block: the segment's first block
        tay
        ldx     #UNIT | UNIT_FAST | UNIT_PLACE
        jsr     open_unit
        bcs     @forget
        jsr     load_opened
        bcc     @loaded
        cmp     #O65_NO_ROOM
        beq     @done                   ; (C set)
@forget:
        jsr     table_to_r1
        lda     #0
        ldy     #SG_PLACES + PLACE_SIZE * SEGMENTS_MAX - 1
@place:
        sta     (r1),y
        dey
        cpy     #SG_PLACES
        bcs     @place

@by_name:
        lda     block
        sta     file_rq + RQ_BLOCK
        jsr     name_to_r1
        ldx     #UNIT | UNIT_FAST | UNIT_AT
        jsr     open_file
        bcc     @load
        jsr     name_to_r1
        ldx     #UNIT | UNIT_FAST
        jsr     open_file
        bcs     @done                   ; A 0
@over:
        jsr     read_chunk              ; read over the blocks before it
        bne     close_failed
        jsr     read_chunk
        bne     close_failed
        dec     block
        bne     @over
        sta     file_rq + RQ_ACTUAL     ; nothing in chunk (A IO_OK, 0)
@load:
        jsr     load_opened
        bcs     @done

@loaded:
        jsr     table_to_r1
        ldy     #SG_DATA + 1
        jsr     word_at_r1
        jsr     put_in_tag              ; TAG_DATA
        ldx     seg_want + 2
        jmp     keep_place
@done:
        rts
block           := @block + 1

; Closes the file and fails (close_failed), or only fails (not_opened):
; open_unit's too.
close_failed:
        jsr     close_file
not_opened:
        lda     #0
        sec
        rts

; ------------------------------------------------------------------------
; Gives segment X's first block from the table at r1.
;
; @return A  the block, or 0: there is no such segment. Keeps X.
; ------------------------------------------------------------------------
block_of:
        txa
        tay
        iny
        .assert SG_BLOCKS = 2, error, "block_of's iny"
        lda     (r1),y
        rts

; ------------------------------------------------------------------------
; Opens a file, its name with ",U,R" put in chunk, fast where the drive
; can; otherwise the drive's status says whether it opened.
;
; @param r1  the name, ending in 0; or a 0 and a place, opened fast there
; @param X   UNIT with UNIT_FAST, and UNIT_AT for its block RQ_BLOCK
; @return C  set when it could not (the file is closed again), A then 0
; ------------------------------------------------------------------------
open_file:
        ldy     #0
@char:
        lda     (r1),y
        sta     load_name,y             ; its last stays 0
        beq     @end
        sta     chunk,y
        iny
        cpy     #NAME_MAX
        bcc     @char
@end:
        tya
        beq     @place
        txa
        pha
        ldx     #<-4                    ; -4 to -1: the suffix's 4
@suffix:
        lda     suffix + 4 - $100,x
        sta     chunk,y
        iny
        inx
        bne     @suffix
        pla
        tax
        bne     open_unit               ; always

@place:
        ldy     #PLACE_SIZE
@byte:
        lda     (r1),y
        sta     file_rq + RQ_PLACE - 1,y
        dey
        bne     @byte                   ; then 0 blocks passed over
        ldx     #UNIT | UNIT_FAST | UNIT_PLACE
        ; fall through

; ------------------------------------------------------------------------
; Opens a file: by its name in chunk, or with UNIT_PLACE at RQ_PLACE.
;
; @param X  the unit, with its UNIT_ flags
; @param Y  the name's length, or the blocks to pass over (UNIT_PLACE)
; @return as open_file
; ------------------------------------------------------------------------
open_unit:
        sty     file_rq + RQ_LENGTH     ; its high byte stays 0
        lda     #IO_OPEN
        jsr     request                 ; Z set: IO_OK
        bne     not_opened
        lda     #CHUNK                  ; from now on it reads
        sta     file_rq + RQ_LENGTH
        clc
        .assert UNIT_FAST = $40, error, "open_file reads UNIT_FAST as V"
        bit     file_rq + RQ_UNIT
        bvs     @done                   ; read fast: no status to ask
        jsr     drive_status
        bcs     close_failed
@done:
        rts

; ------------------------------------------------------------------------
; Sends a command to a drive on its command channel (jump table; as
; OPEN 15,8,15,"S:NAME" does), then reads its status.
;
; @param A   the drive
; @param r1  the command
; @param Y   its length, less than CHUNK
; @return r1 C, as dos_status gives them
; ------------------------------------------------------------------------
dos_command:
        sta     file_rq + RQ_DEVICE
        sty     file_rq + RQ_LENGTH
@byte:                                  ; (and the byte after it)
        lda     (r1),y
        sta     chunk,y
        dey
        bpl     @byte
        lda     #IO_WRITE
        ldx     #UNIT_DOS
        jsr     request
drive_status:                           ; the status of file_rq's drive
        lda     file_rq + RQ_DEVICE
        jmp     dos_status

; ------------------------------------------------------------------------
; Closes the file. When that of a segment, or of a program with them, was
; read, it asks for a place: the segment's, or that of the block after.
; ------------------------------------------------------------------------
close_file:
        ldx     #UNIT
        lda     o65_segments + SG_STAMP + 1
        beq     @plain
        ldx     #UNIT | UNIT_AT
        lda     o65_want
        cmp     #KIND_SEGMENT
        bne     @plain
        ldx     #UNIT | UNIT_PLACE
@plain:
        lda     #IO_CLOSE
        bne     request                 ; always

; ------------------------------------------------------------------------
; Reads the next CHUNK bytes of the file into chunk.
;
; @return A  as do_io: its error, Z set when it is IO_OK
; ------------------------------------------------------------------------
read_chunk:
        lda     #IO_READ
        ldx     #UNIT
        ; fall through

; ------------------------------------------------------------------------
; Has file_rq done.
;
; @param A  the command (X the unit)
; @return A  as do_io: its error, Z set when it is IO_OK
; ------------------------------------------------------------------------
request:
        sta     file_rq + RQ_COMMAND
        stx     file_rq + RQ_UNIT
        lda     #<file_rq
        ldx     #>file_rq
        jmp     do_io

; ------------------------------------------------------------------------
; Gives the file's next byte, for the o65 loader, reading the next chunk
; when needed; the loader takes the chunk's others itself when unpacking
; (o65.s's chunk_left, 0 when it starts). Its r0 to r3 are kept round the
; request.
;
; @return A  the byte; C set when there is none. Keeps X and Y.
; ------------------------------------------------------------------------
file_byte:
        dec     chunk_left
        bpl     @have
        stx     saved_x
        sty     saved_y
@read:
        inc     chunk_left              ; 0 again
        lda     file_rq + RQ_ERROR      ; IO_END, or an error, with the last
        cmp     #IO_OK + 1              ; ones: C set, none
        bcs     @out

        ; The next chunk; r0 to r3 wait on the stack meanwhile.
        ldx     #7
@save:
        lda     r0,x
        pha
        dex
        bpl     @save

        jsr     read_chunk

        ldx     #<-8
@restore:
        pla
        sta     <(r0 + 8),x             ; (zero page, so it wraps)
        inx
        bne     @restore
        lda     #<chunk
        sta     chunk_next
        lda     #>chunk
        sta     chunk_next + 1
        ldx     file_rq + RQ_ACTUAL     ; none: its error tells
        dex
        stx     chunk_left
        bmi     @read
        jsr     @have
@out:
        ldx     saved_x
        ldy     saved_y
        rts
@have:
        clc
        jmp     chunk_byte
