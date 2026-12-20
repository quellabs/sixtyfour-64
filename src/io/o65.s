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

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "boot.inc"

        .export o65_load, o65_handle, o65_text, o65_data, o65_icon, o65_kind
        .export o65_no_icon
        .export o65_want, o65_give_back, get_crunched_byte

        .import mem_new_code, mem_new_block
        .import mem_dispose_handle, mem_dispose_block, decrunch
        .importzp r0

; The decruncher's zero page that a reader may share (the boot loader's
; $FB to $FE).
DECRUNCH_ZP     = $FD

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

o65_handle: .res 2              ; the code handle, or 0
o65_text:   .res 2              ; where the text went (the tag)
o65_data:   .res 2              ; the data and bss block, or 0
owner:      .res 1
o65_want:   .res 1              ; WANT_ANY, WANT_EXTENSION, or a kind
tag_seen:   .res 1              ; 1 once the O65_TAG option was read
tag_head:   .res TAG_COMMON     ; its bytes
o65_kind:   .res 1              ; the kind of a file refused as O65_WRONG_KIND
head:       .res O_HEAD
packed_size: .res 2             ; O65_PACKED's unpacked size, or 0
        .assert packed_size = head + O_PACKED, error, "packed_size must follow head"
left:       .res 2              ; bytes still to copy or clear
kind:       .res 1              ; a relocation entry's
delta_low:  .res SEG_BSS + 1    ; what each segment moved by
delta_high: .res SEG_BSS + 1
unpacked:   .res 2              ; the block the rest was unpacked into, or 0
address_left: .res 1            ; bytes of the address still to give
stack_at:   .res 1              ; the stack before decrunch, to fail out
got:        .res 1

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
        lda     #0                      ; o65_give_back tests the high
        sta     o65_handle + 1          ; bytes only
        sta     o65_data + 1
        sta     tag_seen
        ; unpacked and packed_size are 0: drop_unpacked ends every load.

        jsr     read_header
        bcs     @fail
        jsr     take_room
        bcs     @fail
        jsr     read_parts
        bcs     @fail
        jsr     relocate_all
        bcs     @fail
        jsr     check_tag
        bcs     @fail
        jmp     drop_unpacked

@fail:
        pha
        jsr     o65_give_back
        jsr     drop_unpacked
        pla
        sec
        rts

; ------------------------------------------------------------------------
; Reads the marker, the header and its options, and checks them.
;
; @return C  set when the file cannot be loaded (A = O65_BAD)
; ------------------------------------------------------------------------
read_header:
        ldx     #0
@marker:
        jsr     read_byte
        bcs     bad
        cmp     marker,x
        bne     bad
        inx
        cpx     #6
        bne     @marker

        ldx     #0
@field:
        jsr     read_byte
        bcs     bad
        sta     head,x
        inx
        cpx     #O_HEAD
        bne     @field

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
;
; @return C  set when the file ends (A = O65_BAD) or is not what o65_want
;            asks for (A = O65_NO_TAG or O65_WRONG_KIND)
; ------------------------------------------------------------------------
skip_options:
        jsr     read_byte
        bcs     bad
        tax
        bne     @option
        jmp     check_want
@option:
        dex
        beq     skip_options
        jsr     read_byte               ; the type
        bcs     bad
        dex
        cmp     #O65_TAG
        bne     @packed_option
        jmp     read_tag_option
@packed_option:
        cmp     #O65_PACKED
        bne     @icon_option
        jmp     read_size_option
@icon_option:
        cmp     #O65_ICON
        bne     @skip
        lda     o65_icon + 1
        beq     @skip

        ; An icon with somewhere to go: as many bytes as fit.
        ldy     #0
@icon:
        txa
        beq     skip_options
        jsr     read_byte
        bcs     bad
        cpy     #ICON_SIZE
        bcs     @over
        jsr     store_icon
@over:
        iny
        dex
        jmp     @icon

@skip:
        txa
        beq     skip_options
@byte:
        jsr     read_byte
        bcs     bad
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
        bcc     @short
        lda     #1
        sta     tag_seen
@short:
        jmp     skip_options

; ------------------------------------------------------------------------
; Tells whether the file is the kind o65_want asks for, by the tag's copy.
;
; @return C  set when not (A = O65_NO_TAG or O65_WRONG_KIND)
; ------------------------------------------------------------------------
check_want:
        lda     o65_want
        beq     @yes
        lda     tag_seen
        beq     @no_tag
        lda     tag_head + TAG_MAGIC
        cmp     magic
        bne     @no_tag
        lda     tag_head + TAG_MAGIC + 1
        cmp     magic + 1
        bne     @no_tag

        ; An extension is any kind below the applications'; a library
        ; asked for may be a widget.
        lda     tag_head + TAG_KIND
        and     #<~(KIND_PACKED | KIND_NO_ICON)
        ldx     o65_want
        cpx     #WANT_EXTENSION
        bne     @exact
        cmp     #KIND_APPLICATION
        bcs     @wrong
        bcc     @yes
@exact:
        cmp     o65_want
        beq     @yes
        cpx     #KIND_LIBRARY
        bne     @wrong
        cmp     #KIND_WIDGET
        bne     @wrong
@yes:
        clc
        rts
@no_tag:
        lda     #O65_NO_TAG
        sec
        rts
@wrong:
        sta     o65_kind
        lda     #O65_WRONG_KIND
        sec
        rts

; ------------------------------------------------------------------------
; Takes a code handle for the text and a fixed block for data and bss.
;
; @return C  set when they do not fit (A = O65_NO_ROOM)
; ------------------------------------------------------------------------
take_room:
        lda     head + O_TLEN
        ldx     head + O_TLEN + 1
        ldy     owner
        jsr     mem_new_code
        bcs     @no_room
        sta     o65_handle
        stx     o65_handle + 1

        lda     head + O_DLEN
        clc
        adc     head + O_BLEN
        tax
        lda     head + O_DLEN + 1
        adc     head + O_BLEN + 1
        bcs     @no_room
        pha
        txa
        tay
        pla
        tax
        tya
        ldy     owner
        jsr     mem_new_block
        bcs     @no_room
        sta     o65_data
        stx     o65_data + 1

        ; The code never moves (BF_STAYS): its address holds from now on.
        lda     o65_handle
        sta     r0
        lda     o65_handle + 1
        sta     r0+1
        ldy     #MP_ADDRESS
        lda     (r0),y
        sta     o65_text
        iny
        lda     (r0),y
        sta     o65_text + 1
        clc
        rts

@no_room:
        lda     #O65_NO_ROOM
        sec
        rts

        .segment "BOOT"

; ------------------------------------------------------------------------
; Says whether the last file read has KIND_NO_ICON in its tag's copy.
;
; @return C  set when it did
; ------------------------------------------------------------------------
o65_no_icon:
        lda     tag_seen
        beq     @show
        lda     tag_head + TAG_KIND
        and     #KIND_NO_ICON
        beq     @show
        sec
        rts
@show:
        clc
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Unpacks a packed rest (O65_PACKED) into a block of its own and points
; read_byte at it; a plain rest is left as it is.
;
; @return C  set when there is no room (A = O65_NO_ROOM) or the file
;            ends first (A = O65_BAD)
; ------------------------------------------------------------------------
unpack_rest:
        lda     packed_size
        ora     packed_size + 1
        beq     @plain
        lda     packed_size
        ldx     packed_size + 1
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
@plain:
        clc
        rts

@bad:
        jmp     bad
@no_room:
        lda     #O65_NO_ROOM
        sec
        rts

; ------------------------------------------------------------------------
; Gives the decruncher its next byte: r0's high byte, then low byte, then
; the packed bytes via read_byte, saving the zero page a reader may share.
; A failed read returns from read_into with O65_BAD.
;
; @return A  the byte; keeps X, Y, C and V (as exodecrunch.s asks)
; ------------------------------------------------------------------------
get_crunched_byte:
        php
        lda     address_left
        beq     @read
        dec     address_left
        beq     @low
        lda     r0+1
        plp
        rts
@low:
        lda     r0
        plp
        rts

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
        lda     unpacked + 1
        beq     @done
        tax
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
; Reads the O65_PACKED option's two bytes into packed_size.
;
; @param X  its bytes left: 2
; ------------------------------------------------------------------------
read_size_option:
        cpx     #2
        bne     @bad
        jsr     read_byte
        bcs     @bad
        sta     packed_size
        jsr     read_byte
        bcs     @bad
        sta     packed_size + 1
        jmp     skip_options
@bad:
        jmp     bad

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads the text and data, clears the bss, unpacks a packed rest, and
; checks that no reference is left open.
;
; @return C  set when the file is cut short or has open references
;            (A = O65_BAD), or there is no room to unpack the rest
;            (A = O65_NO_ROOM)
; ------------------------------------------------------------------------
read_parts:
        lda     o65_text
        ldx     o65_text + 1
        ldy     #O_TLEN
        jsr     read_into
        bcs     @bad
        lda     o65_data
        ldx     o65_data + 1
        ldy     #O_DLEN
        jsr     read_into
        bcs     @bad
        jsr     clear_bss
        jsr     unpack_rest
        bcs     @fail

        ; The list of references must be empty.
        jsr     read_byte
        bcs     @bad
        cmp     #0
        bne     @bad
        jsr     read_byte
        bcs     @bad
        cmp     #0
        bne     @bad
        clc
@fail:
        rts
@bad:
        jmp     bad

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
        lda     tag_seen
        beq     @byte
        lda     tag_head + TAG_KIND
        bpl     @byte
        lda     left
        ora     left + 1
        beq     @done

        ; The decruncher writes from r0; a failed read unwinds to our
        ; caller (get_crunched_byte).
        lda     #2
        sta     address_left
        tsx
        stx     stack_at
        jsr     decrunch
        clc
        rts
@byte:
        jsr     count_down
        bcc     @done
        jsr     read_byte
        bcs     @end
        ldy     #0
        sta     (r0),y
        jsr     step_r0
        jmp     @byte
@done:
        clc
@end:
        rts

; ------------------------------------------------------------------------
; Clears the bss, after the data.
; ------------------------------------------------------------------------
clear_bss:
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
@byte:
        jsr     count_down
        bcc     @done
        lda     #0
        tay
        sta     (r0),y
        jsr     step_r0
        jmp     @byte
@done:
        rts

; ------------------------------------------------------------------------
; Points r0 at a part's place and sets left to its length.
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
        rts

; ------------------------------------------------------------------------
; Counts a byte off left.
;
; @return C  set when there was one to count; clear when left was 0
; ------------------------------------------------------------------------
count_down:
        lda     left
        ora     left + 1
        beq     @none
        lda     left
        bne     @low
        dec     left + 1
@low:
        dec     left
        sec
        rts
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Moves r0 on by a byte.
; ------------------------------------------------------------------------
step_r0:
        inc     r0
        bne     @done
        inc     r0+1
@done:
        rts

; ------------------------------------------------------------------------
; Works out each segment's delta, then relocates the text and the data.
;
; @return C  set when a table is cut short or asks for what this loader
;            does not do (A = O65_BAD)
; ------------------------------------------------------------------------
relocate_all:
        jsr     deltas
        lda     o65_text
        ldx     o65_text + 1
        jsr     relocate
        bcs     @done
        lda     o65_data
        ldx     o65_data + 1
        jmp     relocate
@done:
        rts

; ------------------------------------------------------------------------
; Sets each segment's delta: where it went less where it was linked for.
; ------------------------------------------------------------------------
deltas:
        lda     #0
        sta     delta_low + SEG_ABSOLUTE
        sta     delta_high + SEG_ABSOLUTE
        lda     o65_text
        sta     r0
        lda     o65_text + 1
        sta     r0+1
        ldx     #SEG_ABSOLUTE + 1
        ldy     #O_TBASE
        jsr     delta
        lda     o65_data
        sta     r0
        lda     o65_data + 1
        sta     r0+1
        ldy     #O_DBASE
        jsr     delta

        ; The bss, after the data.
        lda     o65_data
        clc
        adc     head + O_DLEN
        sta     r0
        lda     o65_data + 1
        adc     head + O_DLEN + 1
        sta     r0+1
        ldy     #O_BBASE
        ; fall through

; ------------------------------------------------------------------------
; Sets one segment's delta: r0 less its base.
;
; @param X  its segment number: on to the next
; @param Y  the field of head with its base
; ------------------------------------------------------------------------
delta:
        lda     r0
        sec
        sbc     head,y
        sta     delta_low,x
        lda     r0+1
        sbc     head + 1,y
        sta     delta_high,x
        inx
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
        txa
        sbc     #0
        sta     r0+1
@entry:
        jsr     read_byte
        bcs     @bad
        cmp     #0
        beq     @done
        cmp     #255
        bne     @offset
        lda     #254
        jsr     add_to_r0
        jmp     @entry
@offset:
        jsr     add_to_r0
        jsr     read_byte
        bcs     @bad
        jsr     fix
        bcc     @entry
@bad:
        jmp     bad
@done:
        clc
        rts

; ------------------------------------------------------------------------
; Fixes the value at r0.
;
; @param A  its kind and segment
; @return C  set when they are not ones this loader knows
; ------------------------------------------------------------------------
fix:
        sta     kind
        and     #$0F
        tax
        beq     @bad                    ; a reference to another file
        cpx     #SEG_BSS + 1
        bcs     @bad                    ; zero page, or unknown
        lda     kind
        and     #$F0
        cmp     #R_WORD
        beq     @word
        cmp     #R_HIGH
        beq     @high
        cmp     #R_LOW
        beq     @low
@bad:
        sec
        rts

@word:
        ldy     #0
        lda     (r0),y
        clc
        adc     delta_low,x
        sta     (r0),y
        iny
        lda     (r0),y
        adc     delta_high,x
        sta     (r0),y
        clc
        rts

@high:
        ; Its low byte, from the table, gives the carry.
        jsr     read_byte
        bcs     @bad
        clc
        adc     delta_low,x
        ldy     #0
        lda     (r0),y
        adc     delta_high,x
        sta     (r0),y
        clc
        rts

@low:
        ldy     #0
        lda     (r0),y
        clc
        adc     delta_low,x
        sta     (r0),y
        clc
        rts

; ------------------------------------------------------------------------
; Adds A to r0.
; ------------------------------------------------------------------------
add_to_r0:
        clc
        adc     r0
        sta     r0
        bcc     @done
        inc     r0+1
@done:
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
        ldy     #TAG_MAGIC + 1
@magic:
        lda     (r0),y
        cmp     magic,y
        bne     @no_tag
        dey
        bpl     @magic

        ldy     #TAG_API
        lda     #API_VERSION
        cmp     (r0),y
        bcc     @too_new
        lda     (r0),y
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

; ------------------------------------------------------------------------
; Gives back what the file o65_load loaded (or, when it failed, took).
; ------------------------------------------------------------------------
o65_give_back:
        lda     o65_handle + 1
        beq     @data
        ldx     o65_handle + 1
        lda     o65_handle
        jsr     mem_dispose_handle
@data:
        lda     o65_data + 1
        beq     @done
        ldx     o65_data + 1
        lda     o65_data
        jsr     mem_dispose_block
@done:
        lda     #0
        sta     o65_handle
        sta     o65_handle + 1
        sta     o65_data
        sta     o65_data + 1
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
        lda     a:$0000                 ; a: absolute, as unpack_rest writes it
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
