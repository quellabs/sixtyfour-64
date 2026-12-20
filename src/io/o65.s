; The loader of relocatable files (docs/plan.md, "Applications"):
; extensions, applications and widgets, written by ld65 in the o65 format
; (André Fachat's "o65 object file format", version 1.3).
;
; It reads a byte at a time through a routine the caller gives, so it
; loads from memory, the KERNAL or a drive. The text (code and constants,
; starting with the tag) goes into a code handle; the data and bss go into
; one fixed block, the bss cleared. Addresses are fixed from the
; relocation tables as they are read. Only 6502 files with 16-bit sizes,
; byte-wise relocation, no zero page and no open references are loaded.
;
; For an application or a library, the places that hold the high byte of
; an address in the text are kept (o65_table), so that the code can be
; moved by whole pages later (docs/plan.md, "Before the REU"): a handle
; marked BF_TABLE, of the owner, holding the code handle, then the text's
; places and the data's, each list ending in 0. A place is its distance
; from the one before (from one before the part's start), 255 for 254 on
; with no place, as in o65's own tables. When there is no room for it
; the file still loads, without it: its code then never moves.
;
; Header options added by build.ps1: O65_ICON carries an icon, copied to
; o65_icon (if set) for the splash screen and never kept; O65_TAG copies
; the tag's start, so a file of the wrong kind (o65_want) is turned away
; before any memory is taken.
;
; A packed file (KIND_PACKED, bit 7, in that copy) has its text and data
; each packed by exomizer ("level -f", less the start address) as its
; own stream, unpacked straight into place (decrunch.s). The references
; and relocation tables follow plain, or as a third stream when O65_PACKED
; gives their unpacked size; that is unpacked into a temporary block.
;
; The decruncher writes wherever a stream takes it, and a garbled one
; (a disk changed under a read) once wrote past its block into the next
; block's header. So no stream is unpacked unchecked: its table must
; give no sequence of MAX_SEQUENCE * 2 or more, get_crunched_byte fails
; once the decruncher has gone past the part's end, and the stream must
; end at it exactly. Between two packed bytes it can still write SLACK
; bytes past (get_crunched_byte), so each packed part is unpacked into a
; block that much longer, cut back once read. One part is read at a
; time: a packed file needs SLACK bytes more free while it loads.

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "boot.inc"

        .export o65_load, o65_handle, o65_text, o65_data, o65_icon, o65_kind
        .export o65_table
        .export o65_no_icon
        .export o65_want, o65_give_back, get_crunched_byte

        .import mem_new_code, mem_new_block, mem_set_size, mem_cut_block
        .import mem_new_handle
        .import mem_dispose_handle, mem_dispose_block, decrunch
        .import tabl_bi, tabl_lo, tabl_hi, literal_start1
        .importzp r0, r1, zp_dest_hi

; The decruncher's zero page that a reader may share (the boot loader's
; $FB to $FE).
DECRUNCH_ZP     = $FD

; The longest sequence build.ps1 lets exomizer copy (its -M): it must be
; $MAX_SEQUENCE there. A table made for it reaches less than twice that
; (at most 58 for 32), which build.ps1 checks for every stream.
MAX_SEQUENCE    = 32

; The most the decruncher can write past a part's end (get_crunched_byte).
SLACK           = 96

; The header's fields after the marker and version, as kept in head.
O_MODE          = 0
O_TBASE         = 2
O_TLEN          = 4
O_DBASE         = 6
O_DLEN          = 8
O_BBASE         = 10
O_BLEN          = 12
O_ZBASE         = 14
O_ZLEN          = 16
O_STACK         = 18
O_HEAD          = 20
O_PACKED        = 20            ; packed_size, kept right after head

; Mode high-byte bits refused: 65816, page-wise relocation, 32-bit sizes,
; object file, chain.
MODE_REFUSED    = %11110100

; Relocation entries: the kind in the high nibble, the segment in the low.
R_WORD          = $80
R_HIGH          = $40
R_LOW           = $20
SEG_ABSOLUTE    = 1
SEG_BSS         = 4

        .segment "BSS"

; o65_load clears o65_handle to delta_high + SEG_ABSOLUTE at once.
o65_handle: .res 2              ; the code handle, or 0
o65_data:   .res 2              ; the data and bss block, or 0
o65_table:  .res 2              ; the places kept for moving the code, or 0
tag_seen:   .res 1              ; 1 once the O65_TAG option was read
delta_low:  .res SEG_BSS + 1    ; what each segment moved by
delta_high: .res SEG_BSS + 1
o65_text:   .res 2              ; where the text went (the tag)
owner:      .res 1
o65_want:   .res 1              ; WANT_ANY, WANT_EXTENSION, or a kind
tag_head:   .res TAG_COMMON     ; the O65_TAG option's bytes
o65_kind:   .res 1              ; the kind of a file refused as O65_WRONG_KIND
head:       .res O_HEAD
packed_size: .res 2             ; O65_PACKED's unpacked size, or 0
        .assert packed_size = head + O_PACKED, error, "packed_size must follow head"
left:       .res 2              ; bytes still to copy or clear
room        = left              ; an option's bytes to keep, while left is free
part_end    = left              ; where a packed part ends, while unpacked
unpacked:   .res 2              ; the block the rest was unpacked into, or 0
address_left: .res 1            ; bytes of the address still to give; then
                                ; 0 (the table), $FF (the main loop)
stack_at:   .res 1              ; the stack before decrunch, to fail out
got:        .res 1
reach:      .res 1              ; what the last length entry adds
slack:      .res 1              ; SLACK for a packed file, else 0
kept_len:   .res 2              ; o65_table's bytes so far
kept_at:    .res 2              ; the last place kept, or one before the part
kept_d:     .res 2              ; keep_text's distance
kept_byte:  .res 1              ; keep_byte's byte

; Bytes the kept table grows by: it is full whenever its length is a
; multiple of this, a power of two.
KEPT_STEP       = 32
        .assert (KEPT_STEP & (KEPT_STEP - 1)) = 0, error, "KEPT_STEP must be a power of two"

; start_part finds a part's segment from its length's field.
        .assert O_TBASE = O_TLEN - 2 && O_DBASE = O_DLEN - 2 && O_BBASE = O_BLEN - 2, error, "bases must precede lengths"
        .assert O_TLEN / 4 = 1 && O_DLEN / 4 = 2 && O_BLEN / 4 = SEG_BSS - 1, error, "segments from lengths"

        .segment "RODATA"

marker: .byte   $01, $00, $6F, $36, $35, $00    ; "o65", version 0
magic:  .byte   $36, $34                        ; "64"

        .segment "HICODE"

; ------------------------------------------------------------------------
; Loads a file into memory of an owner, relocated, its tag checked.
;
; @param A  the reading routine, low byte (X high byte): it gives the
;           next byte in A, or C set when there is none, and keeps X and Y
; @param Y  the owner of the memory it takes
; @return C  set when it cannot, A then an O65_ error and nothing kept;
;            else o65_handle, o65_text (the tag) and o65_data are set
; Changes r0 to r3.
; ------------------------------------------------------------------------
o65_load:
        sta     read_byte + 1
        stx     read_byte + 2
        sty     owner
        lda     #0                      ; no handles yet, and absolute
        ldx     #delta_high + SEG_ABSOLUTE - o65_handle
        jsr     clear                   ; values do not move
        ; unpacked and packed_size are 0: drop_unpacked ends every load.

        ; read_header goes on through every step to check_tag.
        jsr     read_header
        bcc     @kept
        pha
        jsr     o65_give_back
        pla
        sec
@kept:
        jmp     drop_unpacked

; ------------------------------------------------------------------------
; Reads the O65_TAG option's first TAG_COMMON bytes into tag_head.
;
; @param X  its bytes left
; ------------------------------------------------------------------------
read_tag_option:
        ldy     #0
@byte:
        txa
        beq     @done
        jsr     read_byte
        bcs     bad
        cpy     #TAG_COMMON
        bcs     @over
        sta     tag_head,y
@over:
        iny
        dex
        jmp     @byte
@done:
        cpy     #TAG_COMMON
        bcc     skip_options
        lda     #1
        sta     tag_seen
        bne     skip_options

; ------------------------------------------------------------------------
; Reads the O65_PACKED option's two bytes into packed_size.
;
; @param X  its bytes left: 2
; ------------------------------------------------------------------------
read_size_option:
        cpx     #2
        bne     bad
        ldy     #0
@byte:
        jsr     read_byte
        bcs     bad
        sta     packed_size,y
        iny
        dex
        bne     @byte
        beq     skip_options

; ------------------------------------------------------------------------
; Fails: C set, A = O65_BAD.
; ------------------------------------------------------------------------
bad:
        lda     #O65_BAD
        sec
        rts

; ------------------------------------------------------------------------
; Reads the marker, the header and its options, and checks them; then
; takes the room, reads the parts, relocates them and checks the tag.
;
; @return as o65_load, but all that was taken is still kept
; ------------------------------------------------------------------------
read_header:
        ldx     #0
@byte:
        jsr     read_byte
        bcs     bad
        cpx     #6
        bcs     @field
        cmp     marker,x
        bne     bad
        beq     @next
@field:
        sta     head - 6,x
@next:
        inx
        cpx     #6 + O_HEAD
        bne     @byte

        ; A 6502 file as ld65 writes it, with no zero page of its own.
        lda     head + O_MODE + 1
        and     #MODE_REFUSED
        bne     bad
        lda     head + O_ZLEN
        ora     head + O_ZLEN + 1
        bne     bad
        ; fall through

; ------------------------------------------------------------------------
; Reads the header's options (length counting itself, type, bytes) up to
; a length of 0, then checks the tag's copy against o65_want.
; ------------------------------------------------------------------------
skip_options:
        jsr     read_byte
        bcs     bad
        tax
        beq     check_want
        dex
        beq     skip_options
        jsr     read_byte               ; the type
        bcs     bad
        dex
        cmp     #O65_TAG
        beq     read_tag_option
        cmp     #O65_PACKED
        beq     read_size_option
        ldy     #0                      ; none kept
        cmp     #O65_ICON
        bne     @skip
        lda     o65_icon + 1
        beq     @skip
        ldy     #ICON_SIZE              ; an icon with somewhere to go
@skip:
        sty     room
        ldy     #0
@byte:
        txa
        beq     skip_options
        jsr     read_byte
        bcs     bad
        cpy     room
        bcs     @over
        jsr     store_icon
@over:
        iny
        dex
        jmp     @byte

; ------------------------------------------------------------------------
; Fails: C set, A = O65_NO_ROOM.
; ------------------------------------------------------------------------
no_room:
        lda     #O65_NO_ROOM
        sec
        rts

; ------------------------------------------------------------------------
; Tells whether the file is the kind o65_want asks for, by the tag's copy.
;
; @return C  set when not (A = O65_NO_TAG or O65_WRONG_KIND)
; ------------------------------------------------------------------------
check_want:
        ldx     o65_want
        beq     take_room
        lda     tag_seen
        beq     @no_tag
        ldy     #1
@magic:
        lda     tag_head + TAG_MAGIC,y
        cmp     magic,y
        bne     @no_tag
        dey
        bpl     @magic

        ; An extension is any kind below the applications'; a library
        ; asked for may be a widget.
        lda     tag_head + TAG_KIND
        and     #<~(KIND_PACKED | KIND_NO_ICON)
        cpx     #WANT_EXTENSION
        bne     @exact
        cmp     #KIND_APPLICATION
        bcc     take_room
@wrong:
        sta     o65_kind
        lda     #O65_WRONG_KIND
        sec
        rts
@no_tag:
        lda     #O65_NO_TAG
        sec
        rts
@exact:
        cmp     o65_want
        beq     take_room
        cpx     #KIND_LIBRARY
        bne     @wrong
        cmp     #KIND_WIDGET
        bne     @wrong
        ; fall through

; ------------------------------------------------------------------------
; Takes a code handle for the text and reads the text, then a fixed block
; for data and bss and reads the data: a packed part's block is SLACK
; longer while it is read.
; ------------------------------------------------------------------------
take_room:
        ldx     #0
        lda     tag_seen
        beq     @plain
        lda     tag_head + TAG_KIND
        bpl     @plain
        ldx     #SLACK
@plain:
        stx     slack

        lda     head + O_TLEN
        ldx     head + O_TLEN + 1
        jsr     add_slack
        bcs     @no_room
        ldy     owner
        jsr     mem_new_code
        bcs     @no_room
        sta     o65_handle
        stx     o65_handle + 1

        ; The code never moves (BF_STAYS): its address holds from now on.
        sta     r0
        stx     r0+1
        ldy     #MP_ADDRESS
        lda     (r0),y
        sta     o65_text
        iny
        lda     (r0),y
        sta     o65_text + 1

        tax
        lda     o65_text
        ldy     #O_TLEN
        jsr     read_into
        bcs     @bad
        lda     o65_handle              ; shrinking, it stays where it is
        sta     r1
        lda     o65_handle + 1
        sta     r1+1
        lda     head + O_TLEN
        ldx     head + O_TLEN + 1
        jsr     mem_set_size

        jsr     data_size
        bcs     @no_room
        jsr     add_slack
        bcs     @no_room
        ldy     owner
        jsr     mem_new_block
        bcs     @no_room
        sta     o65_data
        stx     o65_data + 1
        ldy     #O_DLEN
        jsr     read_into
        bcs     @bad
        lda     o65_data
        sta     r1
        lda     o65_data + 1
        sta     r1+1
        jsr     data_size
        jsr     mem_cut_block
        jmp     read_parts
@no_room:
        jmp     no_room
@bad:
        jmp     bad

; ------------------------------------------------------------------------
; Gives the size of the data and bss.
;
; @return A  low byte (X high byte); C set when over 64 KiB
; ------------------------------------------------------------------------
data_size:
        lda     head + O_DLEN
        clc
        adc     head + O_BLEN
        tay
        lda     head + O_DLEN + 1
        adc     head + O_BLEN + 1
        tax
        tya
        rts

; ------------------------------------------------------------------------
; Adds slack to a size.
;
; @param A  the size, low byte (X high byte)
; @return A  the sum, low byte (X high byte); C set when over 64 KiB
; ------------------------------------------------------------------------
add_slack:
        clc
        adc     slack
        bcc     @done
        inx
        clc
        bne     @done
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Clears the bss, unpacks a packed rest, and checks that no reference is
; left open.
; ------------------------------------------------------------------------
read_parts:
        ; The bss, after the data.
        lda     o65_data
        clc
        adc     head + O_DLEN
        pha
        lda     o65_data + 1
        adc     head + O_DLEN + 1
        tax
        pla
        ldy     #O_BLEN
        jsr     start_part
@clear:
        jsr     count_down
        bcc     @rest
        lda     #0
        jsr     put
        bcs     @clear

        ; A packed rest (O65_PACKED) goes into a block of its own, and
        ; read_byte reads on from there.
@rest:
        lda     packed_size
        ldx     packed_size + 1
        bne     @packed
        tay
        beq     @refs
@packed:
        jsr     add_slack
        bcs     @no_room
        ldy     owner
        jsr     mem_new_block
        bcs     @no_room
        sta     unpacked
        stx     unpacked + 1
        sta     mem_at + 1
        stx     mem_at + 2
        ldy     #O_PACKED
        jsr     read_into
        bcs     @bad
        lda     #<mem_byte
        sta     read_byte + 1
        lda     #>mem_byte
        sta     read_byte + 2

        ; The list of references must be empty.
@refs:
        ldx     #2
@ref:
        jsr     read_byte
        bcs     @bad
        cmp     #0
        bne     @bad
        dex
        bne     @ref
        beq     relocate_all
@bad:
        jmp     bad
@no_room:
        jmp     no_room

; ------------------------------------------------------------------------
; Relocates the text and the data, then checks the tag.
; ------------------------------------------------------------------------
relocate_all:
        jsr     start_kept
        lda     o65_text
        ldx     o65_text + 1
        jsr     relocate
        bcs     @done
        lda     o65_data
        ldx     o65_data + 1
        jsr     relocate
        bcs     @done
        jsr     end_kept
        jmp     check_tag
@done:
        rts

; ------------------------------------------------------------------------
; Makes o65_table, holding the code handle, for an application or a
; library; for anything else, or with no room, there is none.
; ------------------------------------------------------------------------
start_kept:
        lda     tag_seen
        beq     @none
        lda     tag_head + TAG_KIND
        and     #<~(KIND_PACKED | KIND_NO_ICON)
        cmp     #KIND_APPLICATION
        bcc     @none
        cmp     #KIND_LIBRARY + 1
        bcs     @none
        lda     #KEPT_STEP
        ldx     #0
        stx     kept_len + 1
        ldy     owner
        jsr     mem_new_handle
        bcs     @none
        sta     o65_table
        stx     o65_table + 1

        ; Marked, and the code handle first.
        jsr     kept_r1
        lda     r1
        sec
        sbc     #HEADER - H_FLAGS
        sta     r0
        lda     r1+1
        sbc     #0
        sta     r0+1
        ldy     #0
        lda     (r0),y
        ora     #BF_TABLE
        sta     (r0),y
        lda     o65_handle
        sta     (r1),y
        iny
        lda     o65_handle + 1
        sta     (r1),y
        iny
        sty     kept_len
@none:
        rts

; ------------------------------------------------------------------------
; Ends the data's list and cuts o65_table to its length, if there is one.
; ------------------------------------------------------------------------
end_kept:
        lda     o65_table + 1
        beq     @none
        lda     o65_table
        sta     r1
        lda     o65_table + 1
        sta     r1+1
        lda     kept_len
        ldx     kept_len + 1
        jmp     mem_set_size            ; smaller: it stays, and fits
@none:
        rts

; ------------------------------------------------------------------------
; Points r1 at o65_table's bytes.
; ------------------------------------------------------------------------
kept_r1:
        lda     o65_table
        sta     r1
        lda     o65_table + 1
        sta     r1+1
        ldy     #MP_ADDRESS
        lda     (r1),y
        tax
        iny
        lda     (r1),y
        stx     r1
        sta     r1+1
        rts

; ------------------------------------------------------------------------
; Checks the tag at the text's start: the magic, and a supported API.
;
; @return C  set when not (A = O65_NO_TAG, O65_TOO_NEW or O65_TOO_OLD)
; ------------------------------------------------------------------------
check_tag:
        lda     head + O_TLEN + 1
        bne     @long_enough
        lda     head + O_TLEN
        cmp     #TAG_COMMON
        bcc     @no_tag
@long_enough:
        lda     o65_text
        sta     r0
        lda     o65_text + 1
        sta     r0+1
        .assert TAG_MAGIC = 0, error, "the magic is indexed from the tag's start"
        ldy     #TAG_MAGIC + 1
@magic:
        lda     (r0),y
        cmp     magic,y
        bne     @no_tag
        dey
        bpl     @magic

        ldy     #TAG_API
        lda     (r0),y
        cmp     #API_VERSION + 1
        bcs     @too_new
        cmp     #API_OLDEST
        bcc     @too_old
        clc
        rts
@too_old:
        lda     #O65_TOO_OLD
        sec
        rts
@no_tag:
        lda     #O65_NO_TAG
        sec
        rts
@too_new:
        lda     #O65_TOO_NEW
        sec
        rts

        .segment "BOOT"

; ------------------------------------------------------------------------
; Says whether the last file read has KIND_NO_ICON in its tag's copy.
;
; @return C  set when it did
; ------------------------------------------------------------------------
o65_no_icon:
        clc
        lda     tag_seen
        beq     @done
        lda     tag_head + TAG_KIND
        and     #KIND_NO_ICON
        cmp     #KIND_NO_ICON
@done:
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Gives the decruncher its next byte: r0's high byte, then low byte, then
; the packed bytes via read_byte, saving the zero page a reader may share.
; A failed read, a bad table or a write past the part's end returns from
; read_into with O65_BAD.
;
; The main loop starts with the first call from literal_start1 (a stream
; starts with a literal), the table then whole; from there on the
; decruncher writes at zp_dest_hi * 256 + Y, and asks for a byte for
; each literal and whenever its 7 buffered bits run out. So from where
; it asked last it writes at most SLACK bytes: a sequence (at most 63,
; by the table) whose last bits came with that byte, then one more from
; the 7 bits: 3 for the length, so the second entry (at most 32 + 1, as
; the 16 entries reach 63 at most), 4 for the offset. Anything else
; takes more bits, or bytes.
;
; @return A  the byte; keeps X, Y, C and V (as exodecrunch.s asks)
; ------------------------------------------------------------------------
get_crunched_byte:
        php
        lda     address_left
        bmi     @main
        beq     @table
        dec     address_left
        beq     @low
        lda     r0+1
        plp
        rts
@low:
        lda     r0
        plp
        rts

        ; Still making the table, unless called from literal_start1.
@table:
        stx     got
        tsx
        lda     $0102,x
        cmp     #<(literal_start1 + 2)
        bne     @not_yet
        lda     $0103,x
        cmp     #>(literal_start1 + 2)
        bne     @not_yet

        ; No length entry of 8 bits or more, and the last reaching less
        ; than MAX_SEQUENCE * 2: its bits are the 1s after bit 7.
        ldx     #15
        lda     #0
@entry:
        ora     tabl_bi,x
        dex
        bpl     @entry
        asl
        bcs     @failed
        lda     tabl_hi + 15
        bne     @failed
        lda     #1
        sta     reach
        lda     tabl_bi + 15
        asl
@bit:
        asl
        bcc     @counted
        asl     reach
        bcc     @bit                    ; always: at most 7 bits
@counted:
        lda     reach
        clc
        adc     tabl_lo + 15
        bcs     @failed
        cmp     #MAX_SEQUENCE * 2
        bcs     @failed
        dec     address_left            ; $FF: the main loop
@not_yet:
        ldx     got
        jmp     @read

        ; Not past the part's end (at it: the end's bits).
@main:
        lda     zp_dest_hi
        cmp     part_end + 1
        bcc     @read
        bne     @failed
        cpy     part_end
        beq     @read
        bcs     @failed

@read:
        lda     DECRUNCH_ZP
        pha
        lda     DECRUNCH_ZP + 1
        pha
        jsr     read_byte
        sta     got
        pla
        sta     DECRUNCH_ZP + 1
        pla
        sta     DECRUNCH_ZP
        bcs     @failed
        lda     got
        plp
        rts
@failed:
        ldx     stack_at
        txs
        jmp     bad

; ------------------------------------------------------------------------
; Gives back the unpacked rest's block, if any, and clears packed_size.
; Keeps C and A.
; ------------------------------------------------------------------------
drop_unpacked:
        php
        pha
        ldx     unpacked + 1
        beq     @done
        lda     unpacked
        jsr     mem_dispose_block
@done:
        lda     #0
        sta     unpacked + 1
        sta     packed_size
        sta     packed_size + 1
        pla
        plp
        rts

; ------------------------------------------------------------------------
; Reads a part into memory, unpacking it when the file is packed (an
; empty part has no stream).
;
; @param A  where to, low byte (X high byte)
; @param Y  the field of head with its length
; @return C  set when the file ends first (A = O65_BAD when packed)
; ------------------------------------------------------------------------
read_into:
        jsr     start_part
        lda     slack
        beq     @byte
        lda     left
        ora     left + 1
        beq     @done

        ; The decruncher writes from r0 up to part_end; a failed read
        ; unwinds to our caller (get_crunched_byte).
        lda     r0
        clc
        adc     left
        sta     part_end
        lda     r0+1
        adc     left + 1
        sta     part_end + 1
        lda     #2
        sta     address_left
        tsx
        stx     stack_at
        jsr     decrunch

        ; It must end where the part does, at zp_dest_hi * 256 + Y.
        cpy     part_end
        bne     @wrong
        lda     zp_dest_hi
        cmp     part_end + 1
        beq     @done
@wrong:
        sec
        rts
@done:
        clc
@end:
        rts
@byte:
        jsr     count_down
        bcc     @end
        jsr     read_byte
        bcs     @end
        jsr     put
        bcc     @byte                   ; always: read_byte cleared C

; ------------------------------------------------------------------------
; Points r0 at a part's place and sets left to its length; for the text,
; data and bss, also their segment's delta: the place less its base.
;
; @param A  where it goes, low byte (X high byte)
; @param Y  the field of head with its length
; ------------------------------------------------------------------------
start_part:
        sta     r0
        stx     r0+1
        lda     head,y
        sta     left
        lda     head + 1,y
        sta     left + 1
        cpy     #O_PACKED
        bcs     @done
        tya
        lsr
        lsr
        tax
        inx                             ; the segment
        lda     r0
        sec
        sbc     head - 2,y
        sta     delta_low,x
        lda     r0+1
        sbc     head - 1,y
        sta     delta_high,x
@done:
        rts

; ------------------------------------------------------------------------
; Counts a byte off left.
;
; @return C  set when there was one to count; clear when left was 0
; ------------------------------------------------------------------------
count_down:
        clc
        lda     left
        bne     @low
        lda     left + 1
        beq     @none
        dec     left + 1
@low:
        dec     left
        sec
@none:
        rts

; ------------------------------------------------------------------------
; Stores A at r0 and moves r0 on by a byte. Keeps C.
; ------------------------------------------------------------------------
put:
        ldy     #0
        sta     (r0),y
        inc     r0
        bne     @done
        inc     r0+1
@done:
        rts

; ------------------------------------------------------------------------
; Relocates a part by its table. Each entry is the distance from the last
; address (255: 254 on, nothing fixed), starting one before the part,
; then kind and segment; 0 ends it. A high-byte entry carries its low
; byte, for the carry.
;
; @param A  the part's address, low byte (X high byte)
; @return C  set when the table is cut short or asks for what this
;            loader does not do (A = O65_BAD)
; ------------------------------------------------------------------------
relocate:
        sec
        sbc     #1
        sta     r0
        sta     kept_at
        txa
        sbc     #0
        sta     r0+1
        sta     kept_at + 1
@entry:
        jsr     read_byte
        bcs     @bad
        tax
        beq     @end                    ; C clear
        inx
        bne     @offset                 ; X 0: 255
        lda     #254
@offset:
        clc
        adc     r0
        sta     r0
        bcc     @moved
        inc     r0+1
@moved:
        txa
        beq     @entry                  ; 255: nothing fixed
        jsr     read_byte
        bcs     @bad
        jsr     fix
        bcc     @entry
@bad:
        jmp     bad
@end:
        lda     #0                      ; the part's list ends
        jmp     keep_byte

; ------------------------------------------------------------------------
; Fixes the value at r0.
;
; @param A  its kind and segment
; @return C  set when they are not ones this loader knows
; ------------------------------------------------------------------------
fix:
        tay
        and     #$0F
        tax
        dex                             ; the segment less 1 ($FF: none)
        cpx     #SEG_BSS
        bcs     @bad                    ; another file's, zero page, unknown
        tya
        and     #$F0
        cmp     #R_HIGH
        beq     @high
        cmp     #R_LOW
        beq     @low
        cmp     #R_WORD
        bne     @bad
        lda     #1                      ; the high byte: one on
        jsr     keep_text
        jsr     add_low
        iny
        bne     @add_high               ; always

@high:
        lda     #0
        jsr     keep_text
        ; Its low byte, from the table, gives the carry.
        jsr     read_byte
        bcs     @bad
        clc
        adc     delta_low + 1,x
        ldy     #0
@add_high:
        lda     (r0),y
        adc     delta_high + 1,x
        sta     (r0),y
        clc
        rts

@low:
        jsr     add_low
        clc
        rts
@bad:
        sec
        rts

; ------------------------------------------------------------------------
; Keeps the place r0 + A in o65_table when the value is an address in the
; text (segment X + 1 = 2). Keeps X and r0.
;
; @param A  0 or 1
; ------------------------------------------------------------------------
keep_text:
        cpx     #1
        bne     @out
        ldy     o65_table + 1
        bne     @keep
@out:
        rts
@keep:
        clc
        adc     r0
        tay
        lda     r0+1
        adc     #0
        pha
        tya
        sec                             ; its distance from the last
        sbc     kept_at
        sta     kept_d
        sty     kept_at
        pla
        tay
        sbc     kept_at + 1
        sta     kept_d + 1
        sty     kept_at + 1
@far:
        lda     kept_d + 1              ; 255 for each 254 past 254
        bne     @step
        lda     kept_d
        cmp     #255
        bcc     keep_byte
@step:
        lda     #255
        jsr     keep_byte
        lda     kept_d
        sec
        sbc     #254
        sta     kept_d
        bcs     @far
        dec     kept_d + 1
        jmp     @far

; ------------------------------------------------------------------------
; Adds a byte to o65_table, growing it when full; with no room to grow,
; o65_table is given back, and the code will not move. Keeps X, r0 and
; r1.
;
; @param A  the byte
; @return C  clear
; ------------------------------------------------------------------------
keep_byte:
        ldy     o65_table + 1
        beq     @out
        sta     kept_byte
        txa
        pha
        ldx     #3
@save:
        lda     r0,x
        pha
        dex
        bpl     @save

        lda     kept_len
        and     #KEPT_STEP - 1
        bne     @room
        lda     o65_table               ; full: KEPT_STEP more
        sta     r1
        lda     o65_table + 1
        sta     r1+1
        lda     kept_len
        clc
        adc     #KEPT_STEP
        ldx     kept_len + 1
        bcc     @grow
        inx
@grow:
        jsr     mem_set_size
        bcc     @room
        lda     o65_table
        ldx     o65_table + 1
        jsr     mem_dispose_handle
        lda     #0
        sta     o65_table + 1
        beq     @back                   ; always

@room:
        jsr     kept_r1
        lda     r1
        clc
        adc     kept_len
        sta     r1
        lda     r1+1
        adc     kept_len + 1
        sta     r1+1
        lda     kept_byte
        ldy     #0
        sta     (r1),y
        inc     kept_len
        bne     @back
        inc     kept_len + 1
@back:
        ldx     #0
@load:
        pla
        sta     r0,x
        inx
        cpx     #4
        bne     @load
        pla
        tax
        clc
@out:
        rts

; ------------------------------------------------------------------------
; Adds segment X + 1's delta to the byte at r0.
;
; @return Y  0; C the carry
; ------------------------------------------------------------------------
add_low:
        ldy     #0
        lda     (r0),y
        clc
        adc     delta_low + 1,x
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Gives back what the file o65_load loaded (or, when it failed, took).
; ------------------------------------------------------------------------
o65_give_back:
        ldx     o65_handle + 1
        beq     @data
        lda     o65_handle
        jsr     mem_dispose_handle
@data:
        ldx     o65_data + 1
        beq     @table
        lda     o65_data
        jsr     mem_dispose_block
@table:
        ldx     o65_table + 1
        beq     @done
        lda     o65_table
        jsr     mem_dispose_handle
@done:
        lda     #0
        ldx     #o65_table + 1 - o65_handle
        ; fall through

; ------------------------------------------------------------------------
; Stores A in o65_handle and the X bytes after it.
; ------------------------------------------------------------------------
clear:
        sta     o65_handle,x
        dex
        bpl     clear
        rts

        .segment "DATA"

; ------------------------------------------------------------------------
; Reads the next byte through the caller's routine, patched into the JMP
; (a JMP (vector) would fail with the vector at $xxFF).
;
; @return A  the byte; C set when there is none. Keeps X and Y.
; ------------------------------------------------------------------------
read_byte:
        jmp     $0000

; Reads the next byte of the unpacked rest; unchecked, as the file's own
; ends stop the reading.
mem_byte:
mem_at:
        lda     a:$0000                 ; a: absolute, as read_parts writes it
        inc     mem_at + 1
        bne     @done
        inc     mem_at + 2
@done:
        clc
        rts

; Stores A as byte Y of the icon at o65_icon (high byte 0: nowhere).
store_icon:
        sta     $0000,y
        rts
o65_icon = store_icon + 1
