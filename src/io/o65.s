; The loader of relocatable files (docs/plan.md, "Applications"):
; extensions, applications and widgets, written by ld65 in the o65 format
; (André Fachat's "o65 object file format", version 1.3).
;
; It reads a byte at a time through a routine the caller gives, so it
; loads from memory, the KERNAL or a drive. The text (code and constants,
; starting with the tag) goes into a code handle; the data and bss go into
; one fixed block, the bss cleared, which goes when the code's does: given
; back or purged. Addresses are fixed from the
; relocation tables as they are read. Only 6502 files with 16-bit sizes,
; byte-wise relocation, no zero page and no open references are loaded.
;
; Header options added by build.ps1: O65_ICON carries an icon, copied at
; start for the splash screen (o65_icons) and never kept; O65_TAG copies
; the tag's start, so a file of the wrong kind (o65_want) is turned away
; before any memory is taken, and while the system starts an extension
; that needs a kind of KEXT that is not there. O65_SEGMENTS (segment.inc)
; is kept for file.s; a segment asked for must have the stamp and the
; number wanted (seg_want), so another file's is turned away as early.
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
; time: a packed file needs SLACK bytes more free while it loads. After
; the data the bss, cleared later, is that room as far as it goes: what
; is cut off would stay a gap among the data blocks at the heap's top.

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "boot.inc"
        .include "segment.inc"

        .export o65_load, o65_icons, o65_no_icons, o65_no_icon, o65_give_back, get_crunched_byte, table_made
        .export o65_segments, seg_want
        .exportzp o65_handle, o65_text, o65_data, o65_kind, o65_want, o65_owner

        .import mem_new_code, mem_new_data, mem_new_block, mem_set_size
        .import mem_cut_block, mem_dispose_handle, mem_dispose_block, address_of_r1, decrunch
        .import set_r1
        .import tabl_bi, tabl_lo
        .import ext_has_kind
        .importzp r0, r1

; The longest sequence build.ps1 lets exomizer copy (its -M): it must be
; $MAX_SEQUENCE there, and at most 256 (decrunch.s). A table made for it
; reaches less than twice that (at most 58 for 32), which build.ps1
; checks for every stream.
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

; Cleared by o65_load too: absolute values do not move, nothing packed.
delta_low:  .res SEG_BSS + 1    ; what each segment moved by
delta_high: .res SEG_BSS + 1
tag_head:   .res TAG_HEAD       ; the O65_TAG option's bytes
head:       .res O_HEAD
packed_size: .res 2             ; O65_PACKED's unpacked size, or 0
o65_segments: .res SG_OPTION    ; O65_SEGMENTS's bytes, or 0
KEPT        = * - tag_head      ; what the options fill, from tag_head on

        .assert packed_size = head + O_PACKED, error, "packed_size must follow head"
; read_header reads the marker into the 6 bytes before head, both written
; again before they are used: tag_head but its first byte, which stays 0,
; as the tag's magic is not: no O65_TAG read yet.
        .assert tag_head + TAG_HEAD = head && head - 6 = tag_head + 1, error, "the marker lands before head"

        .segment "HIBSS"

; The segment wanted: its stamp and number, as its O65_SEGMENTS has them,
; and a 0: from the number on, its name for library.s.
seg_want:   .res 4

        .segment "KERNELZP": zeropage

o65_handle: .res 2              ; the code handle, or 0
o65_data:   .res 2              ; the data and bss block
unpacked:   .res 2              ; the block the rest was unpacked into, or 0
o65_text:   .res 2              ; where the text went (the tag)
o65_owner:  .res 1
owner       = o65_owner
o65_want:   .res 1              ; WANT_ANY, or a kind
o65_kind:   .res 1              ; the kind of a file refused as O65_WRONG_KIND
left:       .res 2              ; bytes still to copy or clear
option      = left              ; the type of an option skipped, while left is free
part_end    = left              ; where a packed part ends, while unpacked
writing:    .res 1              ; not 0 once the decruncher writes, its table made
stack_at:   .res 1              ; the stack in read_header, to fail out
got:        .res 1              ; table_made's bits
slack:      .res 1              ; SLACK for a packed file, else 0

; start_part finds a part's segment from its length's field.
        .assert O_TBASE = O_TLEN - 2 && O_DBASE = O_DLEN - 2 && O_BBASE = O_BLEN - 2, error, "bases must precede lengths"
        .assert O_TLEN / 4 = 1 && O_DLEN / 4 = 2 && O_BLEN / 4 = SEG_BSS - 1, error, "segments from lengths"

        .segment "RODATA"

marker: .byte   $01, $00, $6F, $36, $35, $00    ; "o65", version 0

; Where the bytes of the options kept go, from tag_head: O65_TAG's,
; O65_PACKED's, O65_SEGMENTS's.
option_at:
        .byte   0, packed_size - tag_head, o65_segments - tag_head
option_end:
        .assert O65_PACKED = O65_TAG + 1 && O65_SEGMENTS = O65_TAG + 2, error, "option_at's order"

        .segment "HICODE"

; ------------------------------------------------------------------------
; Loads a file into memory of an owner, relocated, its tag checked.
;
; @param A  the reading routine, low byte (X high byte): it gives the
;           next byte in A, or C set when there is none, and keeps X, Y,
;           r0 and r1
; @param Y  the owner of the memory it takes
; @return C  set when it cannot, A then an O65_ error and nothing kept;
;            else o65_handle, o65_text (the tag) and o65_data are set
; Changes r0 to r3.
; ------------------------------------------------------------------------
o65_load:
        sta     read_byte + 1
        stx     read_byte + 2
        sty     owner
        lda     #0
        sta     o65_handle + 1          ; no handle yet
        sta     unpacked + 1            ; and nothing unpacked
        ldx     #o65_segments + SG_OPTION - 1 - delta_low
@clear:
        sta     delta_low,x
        dex
        bpl     @clear

        ; read_header goes on through every step to check_tag; then the
        ; unpacked rest's block, if any, is given back.
        jsr     read_header
        php
        pha
        bcc     @kept
        jsr     o65_give_back
@kept:
        ldx     unpacked + 1
        beq     @done
        lda     unpacked
        jsr     mem_dispose_block
@done:
        pla
        plp
        rts

; ------------------------------------------------------------------------
; Reads the marker, the header and its options, and checks them; then
; takes the room, reads the parts, relocates them and checks the tag.
; Whatever fails on the way returns from here (bad).
;
; @return as o65_load, but all that was taken is still kept
; ------------------------------------------------------------------------
read_header:
        tsx
        stx     stack_at
        ldx     #0
@byte:
        jsr     next_byte
        cpx     #6
        bcs     @field
        cmp     marker,x
        bne     bad
@field:
        sta     head - 6,x              ; the marker before head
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
; a length of 0, O65_TAG's bytes into tag_head, O65_PACKED's into
; packed_size and O65_SEGMENTS's into o65_segments, then checks the tag's copy against o65_want.
; ------------------------------------------------------------------------
skip_options:
        jsr     next_byte
        tax
        beq     check_want
        dex
        beq     skip_options
        jsr     next_byte               ; the type
        dex
        sta     option                  ; for option_byte
        ldy     #KEPT                   ; where its bytes go, from tag_head:
        sbc     #O65_TAG - 1            ; nowhere, or by its type from O65_TAG
        cmp     #option_end - option_at ; on (C was clear)
        bcs     option_next
        tay
        lda     option_at,y
        tay
option_next:
        txa
        beq     skip_options
        jsr     next_byte
option_byte:                            ; jsr icon_byte while the system
        bit     icon_byte               ; starts (o65_icons), else nothing
        cpy     #KEPT
        bcs     over
        sta     tag_head,y
over:
        dex
        iny
        bne     option_next             ; an option too long is refused
        ; fall through

; ------------------------------------------------------------------------
; Fails: returns from read_header with C set and A an O65_ error, the
; stack as it was there.
; ------------------------------------------------------------------------
bad:
        lda     #O65_BAD
fail:                                   ; A the error
        ldx     stack_at
        txs
        sec
        rts

; ------------------------------------------------------------------------
; Takes a fixed block for a part, with slack.
;
; @param A  the part's size, low byte (X high byte)
; @return A  the block, low byte (X high byte); when there is no room, it
;            fails (O65_NO_ROOM)
; ------------------------------------------------------------------------
new_block:
        jsr     add_slack
        jsr     mem_new_block
        bcs     no_room
        rts

; ------------------------------------------------------------------------
; Adds slack to a size, and gives the owner for the memory it takes.
;
; @param A  the size, low byte (X high byte)
; @return A  the sum, low byte (X high byte); Y the owner. Over 64 KiB, it
;            fails (O65_NO_ROOM).
; ------------------------------------------------------------------------
add_slack:
        ldy     slack
        sty     left
add_left:                               ; left in place of slack
        clc
        adc     left
        bcc     @done
        inx
        beq     no_room
@done:
        ldy     owner
        rts

; ------------------------------------------------------------------------
; Gives the size of the data and bss.
;
; @return A  low byte (X high byte); over 64 KiB, it fails (O65_NO_ROOM)
; ------------------------------------------------------------------------
data_size:
        lda     head + O_DLEN
        clc
        adc     head + O_BLEN
        tay
        lda     head + O_DLEN + 1
        adc     head + O_BLEN + 1
        bcs     no_room
        tax
        tya
        rts

; ------------------------------------------------------------------------
; Checks that the file is the kind o65_want asks for, by the tag's copy;
; when not, it fails with O65_NO_TAG or O65_WRONG_KIND. A segment must be
; the one of seg_want too (O65_BAD).
; ------------------------------------------------------------------------
check_want:
        ldx     o65_want
        beq     take_room
        lda     tag_head                ; the magic, or 0: no O65_TAG
        beq     no_tag

        ; A library asked for may be a widget.
        lda     tag_head + TAG_KIND
        and     #<~(KIND_PACKED | KIND_NO_ICON)
        cmp     o65_want
        beq     @kind
        cpx     #KIND_LIBRARY
        bne     wrong_kind
        cmp     #KIND_WIDGET
        bne     wrong_kind
@kind:
        cpx     #KIND_SEGMENT
        bne     take_room
        ldx     #SG_BLOCKS
@same:
        lda     o65_segments,x
        cmp     seg_want,x
        bne     bad
        dex
        bpl     @same
        bmi     take_room               ; always

; ------------------------------------------------------------------------
; Fails with an error of its own (fail; each entry's BIT abs, of RAM at
; $02A9 to $06A9, skips the LDA after it).
; ------------------------------------------------------------------------
wrong_kind:
        sta     o65_kind
        lda     #O65_WRONG_KIND
        .byte   $2C
no_room:
        lda     #O65_NO_ROOM
        .byte   $2C
too_new:
        lda     #O65_TOO_NEW
        .byte   $2C
too_old:
        lda     #O65_TOO_OLD
        .byte   $2C
no_tag:
        lda     #O65_NO_TAG
        bne     fail                    ; always
        .assert O65_NO_TAG <> 0, error, "no_tag's bne"

; ------------------------------------------------------------------------
; Reads the next byte; a file that ends first fails (O65_BAD).
;
; @return A  the byte; C clear. Keeps X and Y.
; ------------------------------------------------------------------------
next_byte:
read_byte:
        jsr     $0000                   ; the caller's routine, or mem_byte
        bcs     bad
        rts

; ------------------------------------------------------------------------
; Checks the tag at the text's start: the magic, and a supported API.
;
; @return C  clear; when not, it fails with O65_NO_TAG, O65_TOO_NEW or
;            O65_TOO_OLD
; ------------------------------------------------------------------------
check_tag:
        lda     head + O_TLEN + 1
        bne     @long_enough
        lda     head + O_TLEN
        cmp     #TAG_COMMON
        bcc     no_tag
@long_enough:
        .assert TAG_MAGIC = 0 && TAG_API = 2, error, "check_tag reads the magic, then the API"
        ldy     #TAG_MAGIC
        lda     (o65_text),y
        cmp     #'6'
        bne     no_tag
        iny
        lda     (o65_text),y
        cmp     #'4'
        bne     no_tag
        iny
        lda     (o65_text),y            ; TAG_API
        cmp     #API_OLDEST
        bcc     too_old
        cmp     #API_VERSION + 1
        bcs     too_new
        rts

; ------------------------------------------------------------------------
; Takes a code handle for the text and reads the text, then a fixed block
; for data and bss and reads the data: a packed part's block is SLACK
; longer while it is read, the data's less its bss.
; ------------------------------------------------------------------------
take_room:
        ldx     #0                      ; with no O65_TAG, a byte of the
        lda     tag_head + TAG_KIND     ; marker, below KIND_PACKED
        bpl     @plain
        ldx     #SLACK
@plain:
        stx     slack

        lda     head + O_TLEN
        ldx     head + O_TLEN + 1
        jsr     add_slack
        jsr     mem_new_code
        bcs     no_room
        sta     o65_handle
        stx     o65_handle + 1

        ; The code never moves (BF_STAYS): its address holds from now on.
        ; r1 is its handle, and stays so while it is read.
        jsr     address_of_r1
        sta     o65_text
        stx     o65_text + 1

        ldy     #O_TLEN
        jsr     read_into
        lda     head + O_TLEN           ; shrinking, it stays where it is
        ldx     head + O_TLEN + 1
        jsr     mem_set_size

        ; No data, no stream; a bss of SLACK or more is room enough.
        lda     head + O_DLEN
        ora     head + O_DLEN + 1
        beq     @exact
        lda     head + O_BLEN + 1
        bne     @none
        lda     slack
        sec
        sbc     head + O_BLEN
        bcs     @exact
@none:
        lda     #0
@exact:
        sta     left
        jsr     data_size
        jsr     add_left
        jsr     mem_new_data            ; r1 still the code handle
        bcs     bad_room
        sta     o65_data
        stx     o65_data + 1
        ldy     #O_DLEN
        jsr     read_into
        ; fall through

; ------------------------------------------------------------------------
; Clears the bss, cuts the block to its size, unpacks a packed rest, and
; checks that no reference is left open.
; ------------------------------------------------------------------------
read_parts:
        lda     r0                      ; the bss, where the data ended
        ldx     r0+1
        ldy     #O_BLEN
        jsr     start_part
@clear:
        jsr     count_down
        bcc     @rest
        lda     #0
        jsr     put
        bcs     @clear                  ; always: count_down set C

        ; A packed rest (O65_PACKED) goes into a block of its own, and
        ; read_byte reads on from there.
@rest:
        lda     o65_data
        ldx     o65_data + 1
        jsr     set_r1
        jsr     data_size
        jsr     mem_cut_block
        lda     packed_size
        ldx     packed_size + 1
        bne     @packed
        tay
        beq     @refs
@packed:
        jsr     new_block
        sta     unpacked
        stx     unpacked + 1
        sta     mem_at + 1
        stx     mem_at + 2
        ldy     #O_PACKED
        jsr     read_into
        lda     #<mem_byte
        sta     read_byte + 1
        lda     #>mem_byte
        sta     read_byte + 2

        ; The list of references must be empty.
@refs:
        ldx     #2
@ref:
        jsr     next_byte
        tay
        bne     bad_crunch
        dex
        bne     @ref
        ; fall through

; ------------------------------------------------------------------------
; Relocates the text and the data, then checks the tag.
; ------------------------------------------------------------------------
relocate_all:
        lda     o65_text
        ldx     o65_text + 1
        jsr     relocate
        lda     o65_data
        ldx     o65_data + 1
        jsr     relocate
        jmp     check_tag
bad_crunch:
        jmp     bad                     ; for the branches near it
bad_room:
        jmp     no_room

        .segment "BOOT"

; ------------------------------------------------------------------------
; Has the icons of the files loaded from now on copied (o65_icons), or
; not (o65_no_icons).
;
; @param A  where to, low byte (X high byte)
; ------------------------------------------------------------------------
o65_icons:
        sec                             ; icon_byte's Y starts at KEPT
        sbc     #KEPT
        bcs     @page
        dex
@page:
        sta     store_icon + 1
        stx     store_icon + 2
        lda     #$20                    ; jsr icon_byte
        .byte   $2C                     ; bit $xxxx: skips the next lda
o65_no_icons:
        lda     #$2C                    ; bit icon_byte
        sta     option_byte
        rts

; Gets each byte of an option while the system starts, in A, Y its place
; from tag_head and option its type: stores an icon's (KEPT on), and at
; the tag's TAG_NEEDS fails (LOAD_NOT_MET) when there is no such KEXT.
; Keeps A, X and Y; changes r0.
icon_byte:
        pha
        lda     option
        cmp     #O65_TAG
        beq     tag_byte
        cmp     #O65_ICON
        bne     not_icon
        cpy     #KEPT + ICON_SIZE
        bcs     not_icon
        pla
store_icon:
        sta     $0000,y
        rts
tag_byte:
        cpy     #TAG_NEEDS
        bne     not_icon
        pla
        pha
        beq     not_icon                ; it needs none
        stx     option                  ; (its type, no longer needed: the
        jsr     ext_has_kind            ; tag's last byte)
        lda     #LOAD_NOT_MET
        bcs     fail_far
        ldx     option
        ldy     #TAG_NEEDS
        .assert TAG_NEEDS = TAG_HEAD - 1, error, "option is free only at the option's last byte"
not_icon:
        pla
        rts
fail_far:
        jmp     fail

; ------------------------------------------------------------------------
; Says whether the last file read has KIND_NO_ICON in its tag's copy.
;
; @return C  set when it did
; ------------------------------------------------------------------------
o65_no_icon:
        clc
        lda     tag_head                ; the magic, or 0: no O65_TAG
        beq     @done
        lda     tag_head + TAG_KIND
        and     #KIND_NO_ICON
        cmp     #KIND_NO_ICON
@done:
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Gives the decruncher its next byte. A failed read, or a write past the
; part's end, fails (O65_BAD).
;
; Its table made (table_made), the decruncher writes at r0's high byte *
; 256 + Y, and asks for a byte for each literal and whenever its 7
; buffered bits run out. So from where it asked last it writes at most
; SLACK bytes: a sequence (at most 63, by the table) whose last bits came
; with that byte, then one more from the 7 bits: 3 for the length, so the
; second entry (at most 32 + 1, as the 16 entries reach 63 at most), 4 for
; the offset. Anything else takes more bits, or bytes.
;
; @return A  the byte; keeps X, Y, C and V (as exodecrunch.s asks)
; ------------------------------------------------------------------------
get_crunched_byte:
        php
        lda     writing
        beq     @read
        tya                             ; not past the part's end (at it: the
        clc                             ; end's bits): where it writes, less
        sbc     part_end                ; the end, less 1
        lda     r0+1
        sbc     part_end + 1
        bcs     bad_crunch
@read:
        jsr     next_byte
        plp
        rts

; ------------------------------------------------------------------------
; Checks the decruncher's table, called by it once that is made: every
; length entry starts after the one before it, so none starts at 256 or
; more (an entry of 8 bits or more leaves the next one's low byte as it
; is, a sum past 255 makes it smaller; the entries' high bytes are gone
; by now: decrunch.s), and the last, of fewer than 8 bits (bit 7 clear),
; reaches less than MAX_SEQUENCE * 2, its bits the 1s after bit 7. Else it
; fails (O65_BAD).
;
; @return X  0
; ------------------------------------------------------------------------
table_made:
        ldx     #15
@entry:
        lda     tabl_lo - 1,x
        cmp     tabl_lo,x
        bcs     bad_crunch
        dex
        bne     @entry                  ; X 0 after it
        lda     tabl_bi + 15
        asl
        bcs     bad_crunch
        sta     got
        lda     #1
@bit:
        asl     got
        bcc     @counted
        asl
        bcc     @bit                    ; always: at most 7 bits
@counted:
        adc     tabl_lo + 15            ; C clear
        bcs     bad_crunch
        cmp     #MAX_SEQUENCE * 2
        bcs     bad_crunch
        dec     writing
        rts

; ------------------------------------------------------------------------
; Reads a part into memory, unpacking it when the file is packed (an
; empty part has no stream). A file that ends first, or a stream that
; does not end where the part does, fails (O65_BAD).
;
; @param A  where to, low byte (X high byte)
; @param Y  the field of head with its length
; @return r0  where it ended
; ------------------------------------------------------------------------
read_into:
        jsr     start_part
        lda     slack
        beq     @byte
        lda     left
        ora     left + 1
        beq     @done

        ; The decruncher writes from r0 up to part_end.
        lda     r0
        clc
        adc     left
        sta     part_end
        lda     r0+1
        adc     left + 1
        sta     part_end + 1
        lda     #0
        sta     writing
        jsr     decrunch

        ; It must end where the part does, at r0's high byte * 256 + Y.
        cpy     part_end
        bne     bad_part
        lda     r0+1
        cmp     part_end + 1
        bne     bad_part
        sty     r0
@done:
        rts
@byte:
        jsr     count_down
        bcc     @done
        jsr     next_byte
        jsr     put
        bcc     @byte                   ; always: next_byte cleared C
bad_part:                               ; for fix's branches too
        jmp     bad

; ------------------------------------------------------------------------
; Relocates a part by its table. Each entry is the distance from the last
; address (255: 254 on, nothing fixed), starting one before the part,
; then kind and segment; 0 ends it. A high-byte entry carries its low
; byte, for the carry. A table cut short, or one asking for what this
; loader does not do, fails (O65_BAD).
;
; @param A  the part's address, low byte (X high byte)
; ------------------------------------------------------------------------
relocate:
        sec
        sbc     #1
        sta     r0
        txa
        sbc     #0
        sta     r0+1
@entry:
        jsr     next_byte
        tax
        beq     fix_done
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
        jsr     next_byte
        jsr     fix
        jmp     @entry

; ------------------------------------------------------------------------
; Fixes the value at r0; kinds and segments this loader does not know
; fail (O65_BAD).
;
; @param A  its kind and segment
; ------------------------------------------------------------------------
fix:
        tay
        and     #$0F
        tax
        dex                             ; the segment less 1 ($FF: none)
        cpx     #SEG_BSS
        bcs     bad_part                ; another file's, zero page, unknown
        tya
        and     #$F0
        cmp     #R_HIGH
        beq     @high
        cmp     #R_LOW
        beq     add_low
        cmp     #R_WORD
        bne     bad_part
        jsr     add_low
        iny
        bne     @add_high               ; always

@high:
        ; Its low byte, from the table, gives the carry.
        jsr     next_byte
        adc     delta_low + 1,x         ; C clear
        ldy     #0
@add_high:
        lda     (r0),y
        adc     delta_high + 1,x
        sta     (r0),y
fix_done:
        rts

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
        tax                             ; the segment less 1
        lda     r0
        sec
        sbc     head - 2,y
        sta     delta_low + 1,x
        lda     r0+1
        sbc     head - 1,y
        sta     delta_high + 1,x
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
        lda     o65_handle
        ldx     o65_handle + 1
        beq     @done
        jmp     mem_dispose_handle      ; the data block with it
@done:
        rts

        .segment "DATA"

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
