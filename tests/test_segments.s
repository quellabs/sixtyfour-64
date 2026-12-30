; Test of segments (src/io/library.s, src/io/file.s) under sim65: SEGS, an
; application with two of them, the second needing LIBONE, read with the
; real file reader from a stand-in drive, which reads by place, or only by
; name, and counts how it was asked.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../tests/clear_zp owner library file o65 decrunch memory kext zp

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "request.inc"
        .include "segment.inc"

        .export _main, do_io, dos_status, ext_has_kind, kxt_load
        .export hooks_drop, io_end, column_bit
        .import _exit, clear_zp
        .import load_file, lib_use, lib_release, lib_users, owner_end, lib_find
        .import mem_init, mem_new_block, mem_dispose_block
        .importzp r0, r1

TEST_HEAP = $8000
TEST_END  = TEST_HEAP + 8192
ALL_ROOM  = 8192 - MP_GROUP_SIZE - 2 * HEADER    ; but the master pointers'
APP       = 16                  ; the application's owner
DRIVE     = 9

        .segment "RODATA"

; The keyboard's (keyboard.s), not linked here: a bit for each of 8.
column_bit:
        .byte   $01, $02, $04, $08, $10, $20, $40, $80

        .segment "ZEROPAGE"

rq:     .res 2                  ; the request
src:    .res 2                  ; the next byte of the file open
p:      .res 2

        .segment "BSS"

check:  .res 1
tag:    .res 2                  ; the application's
ended:  .res 2                  ; the end of the file open
first:  .res 1                  ; the block it was read from
reads:  .res 1
places: .res 1                  ; opened by place, by block, by name alone
blocks: .res 1
names:  .res 1
skipped: .res 1                 ; the blocks the last one by place passed over
to_do:  .res 1

        .segment "DATA"

by_place: .byte 1               ; 0: the drive reads by name only
disk:   .byte   1               ; the disk's number, in every place
shift:  .byte   0               ; put on every place asked: the wrong block

; Calls the routine whose address is written into it.
call:   jmp     $0000

        .segment "RODATA"

segs:       .incbin "segs.o65"
segs_end:
libone:     .incbin "libone_p.o65"
libone_end:
segs_name:  .byte "SEGS", 0
libone_name: .byte "LIBONE", 0

        .segment "CODE"

; What there is none of here.
ext_has_kind:
kxt_load:
        sec
        rts

; Fails unless A is the value.
.macro EXPECT_A value
        inc     check
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless the byte is the value.
.macro EXPECT at, value
        lda     at
        EXPECT_A value
.endmacro

; Fails unless C is clear (or set).
.macro EXPECT_CC
        inc     check
        bcc     :+
        jmp     fail
:
.endmacro
.macro EXPECT_CS
        inc     check
        bcs     :+
        jmp     fail
:
.endmacro

; ------------------------------------------------------------------------
; Runs the checks: with a drive that reads by place, then with one that
; does not.
;
; @return A  0 (X = 0)
; ------------------------------------------------------------------------
_main:
        jsr     clear_zp
        lda     #0
        sta     check
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1 + 1
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0 + 1
        jsr     mem_init

        jsr     place_checks
        jsr     changed_checks
        jsr     end_checks
        jsr     name_checks
        jsr     load_place_checks
        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; The program and its segments, read by place.
; ------------------------------------------------------------------------
place_checks:
        ; 1-3: the program: its table in its tag, the first segment's place
        ; known.
        jsr     load_program
        EXPECT_CC
        jsr     table_to_p
        ldy     #SG_BLOCKS
        lda     (p),y
        ldy     #SG_PLACES
        sec
        sbc     (p),y                   ; the drive's places are block + 1
        EXPECT_A $FF
        ldy     #SG_OWNER
        lda     (p),y
        EXPECT_A APP

        ; 4-9: segment 2 first: from segment 1's place on, passing over its
        ; blocks; it takes LIBONE, and gets at the program's data.
        lda     #2
        jsr     use
        EXPECT_CC
        jsr     entry_call
        EXPECT_A 5
        EXPECT  places, 1               ; LIBONE is read by its name
        EXPECT  blocks, 0
        jsr     table_to_p
        ldy     #SG_BLOCKS + 1
        lda     (p),y
        dey
        sec
        sbc     (p),y
        sec
        sbc     skipped
        EXPECT_A 0
        jsr     find_libone
        EXPECT_CC

        ; 10-15: segment 1 with it: its own data starts at 0 and stays
        ; while it is held; a second user reads nothing.
        lda     #1
        jsr     use
        EXPECT_CC
        jsr     entry_call
        EXPECT_A 6
        lda     #1
        jsr     use
        jsr     entry_call
        EXPECT_A 7
        txa
        EXPECT_A 2
        EXPECT  places, 2
        EXPECT  skipped, 0

        ; 16-17: given back, LIBONE is no longer in use, but both segments
        ; are there still: nothing is read.
        lda     #1
        jsr     release
        lda     #1
        jsr     release
        lda     #2
        jsr     release
        lda     #2
        jsr     use
        EXPECT_CC
        EXPECT  places, 2
        lda     #2
        jsr     release

        ; 18-22: the room wanted, they go, and are read again, segment 2
        ; now from its own place.
        jsr     purge
        jsr     find_libone
        EXPECT_CS
        lda     #2
        jsr     use
        EXPECT_CC
        jsr     entry_call
        EXPECT_A 7
        EXPECT  places, 3
        EXPECT  skipped, 0
        lda     #2
        jmp     release

; ------------------------------------------------------------------------
; Places that no longer hold.
; ------------------------------------------------------------------------
changed_checks:
        ; 23-26: the disk was changed: refused, found by name at its block.
        inc     disk
        jsr     purge
        lda     #1
        jsr     use
        EXPECT_CC
        jsr     entry_call
        EXPECT_A 8
        txa
        EXPECT_A 1                      ; its own data afresh
        EXPECT  blocks, 1
        lda     #1
        jsr     release

        ; 27-29: a place with another segment there: the same.
        jsr     purge
        inc     shift
        lda     #1
        jsr     use
        dec     shift
        EXPECT_CC
        jsr     entry_call
        EXPECT_A 9
        EXPECT  blocks, 2
        lda     #1
        jsr     release

        ; 30-31: a segment there is not, and a program without any.
        lda     #3
        jsr     use
        EXPECT_CS
        lda     #<no_segment
        ldx     #>no_segment
        jsr     lib_use
        EXPECT_CS

        ; 32-33: no room: said so.
        lda     #<(ALL_ROOM - 900)
        ldx     #>(ALL_ROOM - 900)
        ldy     #OWNER_MAIN
        jsr     mem_new_block
        sta     to_free
        stx     to_free + 1
        lda     #1
        jsr     use
        EXPECT_CS
        tya
        EXPECT_A O65_NO_ROOM
        lda     to_free
        ldx     to_free + 1
        jmp     mem_dispose_block

; ------------------------------------------------------------------------
; The program ends with a segment in use: all its memory, and LIBONE's, can
; be had.
; ------------------------------------------------------------------------
end_checks:
        ; 34-42: the application takes LIBONE too, by its name in its own
        ; memory. The segment that needs it given back leaves it that, and
        ; the end takes back both.
        lda     #16
        ldx     #0
        ldy     #APP
        jsr     mem_new_block
        EXPECT_CC
        sta     to_free
        stx     to_free + 1
        sta     p
        stx     p + 1
        ldy     #6
@name:
        lda     libone_name,y
        sta     (p),y
        dey
        bpl     @name
        lda     to_free
        ldx     to_free + 1
        ldy     #DRIVE
        sty     SYSTEM_DRIVE
        jsr     lib_use
        EXPECT_CC
        lda     #2
        jsr     use
        EXPECT_CC
        jsr     users_libone
        EXPECT_A 2
        lda     #2
        jsr     release
        jsr     users_libone
        EXPECT_A 1
        lda     #2
        jsr     use
        EXPECT_CC
        ldy     #APP
        jsr     owner_end
        lda     #<ALL_ROOM
        ldx     #>ALL_ROOM
        ldy     #OWNER_MAIN
        jsr     mem_new_block
        EXPECT_CC
        jsr     mem_dispose_block
        jsr     find_libone
        EXPECT_CS
        rts

; ------------------------------------------------------------------------
; A drive that reads by name only: read over what is before.
; ------------------------------------------------------------------------
name_checks:
        ; The checks after those.
        lda     #0
        sta     by_place
        sta     places
        jsr     load_program
        EXPECT_CC
        lda     #2
        jsr     use
        EXPECT_CC
        jsr     entry_call
        EXPECT_A 5
        lda     #1
        jsr     use
        EXPECT_CC
        jsr     entry_call
        EXPECT_A 6
        EXPECT  places, 0
        jsr     table_to_p
        ldy     #SG_PLACES
        lda     (p),y
        EXPECT_A 0
        rts

        .segment "BSS"
to_free: .res 2
name:   .res 3
        .segment "RODATA"
no_tag: .res    16                      ; a tag with no segments
no_segment:
        SEGMENT_NAME 1, no_tag
        .segment "CODE"

; ------------------------------------------------------------------------
; load_file by a place: SEGS by that of its first block, with no name asked for;
; refused when the disk was changed (A 0), and by a drive that has none.
; ------------------------------------------------------------------------
load_place_checks:
        inc     by_place
        lda     #0
        sta     names
        sta     places
        lda     disk
        sta     segs_place + 2
        jsr     @load
        EXPECT_CC
        sta     r1
        stx     r1 + 1
        ldy     #0
        lda     (r1),y
        EXPECT_A '6'                    ; its tag
        EXPECT  places, 1
        EXPECT  names, 0
        EXPECT  skipped, 0

        inc     disk
        jsr     @load
        EXPECT_CS
        EXPECT_A 0
        dec     disk
        dec     by_place
        jsr     @load
        EXPECT_CS
        EXPECT_A 0
        EXPECT  names, 0
        rts
@load:
        lda     #<segs_place
        sta     r1
        lda     #>segs_place
        sta     r1 + 1
        lda     #KIND_APPLICATION
        ldx     #DRIVE
        ldy     #APP
        jmp     load_file

segs_place:     .byte 0, 1, 0, 0, 0        ; no name; its block + 1, the disk

; ------------------------------------------------------------------------
; Reads SEGS and keeps its tag.
; ------------------------------------------------------------------------
load_program:
        lda     #<segs_name
        sta     r1
        lda     #>segs_name
        sta     r1 + 1
        lda     #KIND_APPLICATION
        ldx     #DRIVE
        ldy     #APP
        jsr     load_file
        sta     tag
        stx     tag + 1
        rts

; Calls lib_use, or lib_release, with segment A of SEGS.
use:
        jsr     name_it
        jmp     lib_use
release:
        jsr     name_it
        jmp     lib_release
name_it:
        sta     name
        lda     tag
        sta     name + 1
        lda     tag + 1
        sta     name + 2
        lda     #<name
        ldx     #>name
        rts
tag_to_r1:
        ldx     tag
        stx     r1
        ldx     tag + 1
        stx     r1 + 1
        rts

; Points p at the table of segments.
table_to_p:
        jsr     tag_to_r1
        ldy     #TAG_SEGMENTS
        lda     (r1),y
        sta     p
        iny
        lda     (r1),y
        sta     p + 1
        rts

users_libone:
        lda     #<libone_name
        ldx     #>libone_name
        jmp     lib_users

; Of owner_end, not tested here.
hooks_drop:
io_end:
        rts

find_libone:
        lda     #<libone_name
        ldx     #>libone_name
        jmp     lib_find

; Takes nearly all the room there is but the program's, and gives it back:
; what is purgeable goes.
purge:
        lda     #<(ALL_ROOM - 900)
        ldx     #>(ALL_ROOM - 900)
        ldy     #OWNER_MAIN
        jsr     mem_new_block
        bcs     @failed
        jmp     mem_dispose_block
@failed:
        jmp     fail

; Calls entry 0 of the entry table at A/X.
entry_call:
        sta     call + 1
        stx     call + 2
        jmp     call

; ------------------------------------------------------------------------
; The stand-in drive.
;
; @param A  the request, low byte (X high byte)
; @return A  its error
; ------------------------------------------------------------------------
do_io:
        sta     rq
        stx     rq + 1
        lda     #$EE                    ; as a drive's work may leave them
        ldx     #7
@spoil:
        sta     r0,x
        dex
        bpl     @spoil
        ldy     #RQ_DEVICE
        lda     (rq),y
        cmp     #DRIVE
        beq     :+
        jmp     no_file
:
        ldy     #RQ_COMMAND
        lda     (rq),y
        cmp     #IO_READ
        bne     :+
        jmp     read
:       cmp     #IO_CLOSE
        bne     :+
        jmp     close
:
        ldy     #RQ_UNIT
        lda     (rq),y
        and     #UNIT_PLACE | UNIT_AT
        beq     @named
        ldx     by_place
        beq     bad_open
        cmp     #UNIT_AT
        beq     @at

        ; By place: its block + 1, and the disk's number.
        inc     places
        ldy     #RQ_PLACE + 1
        lda     (rq),y
        cmp     disk
        bne     no_file
        ldy     #RQ_SKIP
        lda     (rq),y
        sta     skipped
        clc
        ldy     #RQ_PLACE
        adc     (rq),y
        clc
        adc     shift
        sec
        sbc     #1
        jsr     open_segs
        jmp     ok
@at:
        inc     blocks
        jsr     find
        bcs     no_file
        ldy     #RQ_BLOCK
        lda     (rq),y
        jsr     open_segs
        jmp     ok
@named:
        inc     names
        jsr     find
        bcs     no_file
        lda     #0
        sta     reads
        sta     first
        ldy     #RQ_UNIT                ; by name only: not fast either
        ldx     by_place
        bne     ok
        lda     (rq),y
        and     #<~UNIT_FAST
        sta     (rq),y
ok:
        lda     #IO_OK
reply:
        ldy     #RQ_ERROR
        sta     (rq),y
        cmp     #0
        rts
bad_open:
        lda     #IO_BAD_COMMAND
        bne     reply
no_file:
        lda     #IO_NO_FILE
        bne     reply

; Points src at block A of SEGS.
open_segs:
        sta     first
        tax
        lda     #<segs
        sta     src
        lda     #>segs
        sta     src + 1
        lda     #<segs_end
        sta     ended
        lda     #>segs_end
        sta     ended + 1
        txa
        beq     @done
@block:
        lda     src
        clc
        adc     #254
        sta     src
        bcc     :+
        inc     src + 1
:       dex
        bne     @block
@done:
        lda     #0
        sta     reads
        rts

; Points src at the file the request names, up to its comma; C set when
; there is none.
find:
        ldy     #RQ_DATA
        lda     (rq),y
        sta     p
        iny
        lda     (rq),y
        sta     p + 1
        ldy     #0
        lda     (p),y
        cmp     #'S'
        bne     @libone
@segs:
        lda     (p),y
        cmp     segs_text,y
        bne     @none
        iny
        cpy     #8
        bne     @segs
        lda     #0
        jsr     open_segs
        clc
        rts
@libone:
        lda     (p),y
        cmp     libone_text,y
        bne     @none
        iny
        cpy     #10
        bne     @libone
        lda     #<libone
        sta     src
        lda     #>libone
        sta     src + 1
        lda     #<libone_end
        sta     ended
        lda     #>libone_end
        sta     ended + 1
        clc
        rts
@none:
        sec
        rts
segs_text:      .byte "SEGS,U,R"
libone_text:    .byte "LIBONE,U,R"

; Reads half a block, or what is left.
read:
        inc     reads
        ldy     #RQ_LENGTH
        lda     (rq),y
        cmp     #127
        bne     @wrong
        sta     to_do
        ldy     #RQ_DATA
        lda     (rq),y
        sta     p
        iny
        lda     (rq),y
        sta     p + 1
        ldx     #0
@byte:
        lda     src
        cmp     ended
        bne     @more
        lda     src + 1
        cmp     ended + 1
        beq     @end
@more:
        ldy     #0
        lda     (src),y
        sta     (p),y
        inc     src
        bne     :+
        inc     src + 1
:       inc     p
        bne     :+
        inc     p + 1
:       inx
        cpx     to_do
        bne     @byte
        jsr     actual
        jmp     ok
@end:
        jsr     actual
        lda     #IO_END
        jmp     reply
@wrong:
        jmp     fail
actual:
        txa
        ldy     #RQ_ACTUAL
        sta     (rq),y
        rts

; Closes: the place of the first block, or of the one after the last read.
close:
        ldy     #RQ_UNIT
        lda     (rq),y
        and     #UNIT_PLACE | UNIT_AT
        beq     @done
        ldx     by_place
        beq     @none
        ldx     first
        inx
        cmp     #UNIT_PLACE
        beq     @tell
        lda     reads                   ; two a block
        clc
        adc     #1
        lsr
        clc
        adc     first
        tax
        inx
@tell:
        txa
@none:
        ldy     #RQ_PLACE
        ldx     by_place
        bne     :+
        lda     #0
:       sta     (rq),y
        iny
        lda     disk
        sta     (rq),y
@done:
        jmp     ok

; The drive's status: all is well.
dos_status:
        clc
        rts

; ------------------------------------------------------------------------
; Ends with the number of the check that failed.
; ------------------------------------------------------------------------
fail:
        lda     check
        ldx     #0
        jmp     _exit
