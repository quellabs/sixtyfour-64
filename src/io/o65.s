; The loader of relocatable files (docs/plan.md, "Applications", "Step
; 7b"): extensions, applications and widgets, written by ld65 in the o65
; format (André Fachat's "o65 object file format", version 1.3).
;
; It reads the file a byte at a time, through a routine the caller gives,
; so it loads from memory, from the KERNAL at start, or from a drive. The
; file's text (its code and constant data, starting with its tag) goes
; into a code handle whose data starts a page; its data and its bss go
; into one fixed block, the bss cleared. Then the addresses in them are
; fixed by the file's relocation tables, as they are read.
;
; It loads 6502 files with 16-bit sizes and byte-wise relocation, as
; ld65 writes them; with no zero page of their own and no references
; left open (programs reach the system through the jump table).
;
; An extension's icon rides in a header option of its own (O65_ICON,
; added by build.ps1): when o65_icon holds an address, the icon is copied
; there as it is read, for the splash screen; it is never kept. One whose
; tag's copy has KIND_NO_ICON gets none on the splash screen (o65_no_icon).
;
; The build also copies the start of the tag into the first header option
; (O65_TAG): when o65_want asks for a kind, a file of another is turned
; away there, its first 33 bytes read, before any memory is taken.
;
; A packed file (the kind in that copy with KIND_PACKED, bit 7) has its
; text and its data packed by exomizer ("level -f", less the address it
; starts with), each a stream of its own (none for an empty part), each
; unpacked as it is read (decrunch.s) straight into its place. What
; follows them, the references and the relocation tables, is plain, or
; packed as a third stream when a header option (O65_PACKED) gives its
; size unpacked: that is unpacked into a block of that size, read on
; from there and the block given back. So a packed file takes no more
; memory while it loads than a plain one, or that block more; on the
; disk it is a third smaller and read that much faster.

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

; The decruncher's zero page that a reader may use too (the boot loader's
; $FB to $FE): its bit buffer and the low byte of where it writes.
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

; The mode's high byte: what it must not have. A 65816 file, page-wise
; relocation, 32-bit sizes, an object file (not linked), a chain.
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
packed_size: .res 2             ; O65_PACKED's: the rest's size unpacked,
                                ; or 0; read as head's field O_PACKED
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
; Loads a file: its parts into memory of an owner, its addresses fixed,
; its tag checked.
;
; @param A  the reading routine, low byte (X high byte): it gives the
;           next byte in A, or C set when there is none, and keeps X and Y
; @param Y  the owner of the memory it takes
; @return C  set when it cannot, A then an O65_ error and nothing kept;
;            else o65_handle is the code's handle, o65_text where its
;            text (the tag) went and o65_data its data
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
        ; Nothing of a file that did not load is kept.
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
; Reads the header's options: each its length (counting itself), its type
; and its bytes, up to a length of 0. An icon is kept, at o65_icon; the
; tag's copy is checked against o65_want.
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

        ; An icon, and somewhere to put it: its bytes, as many as fit.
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
; Fails with O65_BAD.
;
; @return C  set, A = O65_BAD
; ------------------------------------------------------------------------
bad:
        lda     #O65_BAD
        sec
        rts

; ------------------------------------------------------------------------
; Reads the O65_TAG option's bytes into tag_head (the first TAG_COMMON of
; them), and goes on with the next option.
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
; Tells whether the file is of the kind o65_want asks for, by its tag's
; copy in the header (as the build adds it).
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
; Takes the room for the parts: a code handle for the text, a fixed block
; for the data and the bss.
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

        .segment "CODE"                 ; HICODE is full

; ------------------------------------------------------------------------
; Says whether the file read last asked for no icon on the splash screen
; (KIND_NO_ICON in its tag's copy).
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

; ------------------------------------------------------------------------
; Unpacks what follows a packed file's parts, when it is packed too
; (O65_PACKED), into a block of its own, and points read_byte at it; a
; rest that is plain is left to be read as it is.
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

        ; From now on the file is read from the block.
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
; Gives the decruncher its next byte: the high byte of where it writes
; (r0), then the low byte, then the packed bytes, read through read_byte,
; round which the decruncher's zero page a reader may share is kept. A
; read that fails returns from read_into with O65_BAD.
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
; Gives back the block a packed file's rest was unpacked into, if there
; is one, and forgets the O65_PACKED option, for the next load.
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
; Reads the O65_PACKED option's two bytes into packed_size, and goes on
; with the next option.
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
; Reads the text and the data into their places and clears the bss after
; the data; unpacks the rest when it is packed; then checks that the file
; leaves no reference open.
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

        ; The list of references to other files: it must be empty.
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
; Reads a part of the file into memory: a packed file's unpacked from its
; stream (none when the part is empty), a plain file's as it is.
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

        ; The decruncher writes from r0 on; a read that fails ends it (in
        ; get_crunched_byte, back to this routine's caller).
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
; Works out what each segment moved by, then fixes the addresses in the
; text and the data, as their relocation tables say.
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
; Sets delta_low and delta_high for each segment: where it went less
; where it was linked for. Absolute values do not move.
; ------------------------------------------------------------------------
deltas:
        lda     #0
        sta     delta_low + SEG_ABSOLUTE
        sta     delta_high + SEG_ABSOLUTE

        ; The text, then the data.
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
; Fixes the addresses in a part, as its relocation table says. Each entry
; is the distance from the last address fixed (255: 254 on, nothing
; fixed), starting one before the part, then the kind and segment of the
; value there; 0 ends the table. A high byte carries its low byte after
; it, so the carry from the low byte is right.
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
;
; @param A  how much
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
; Checks the tag at the start of the text: there, with the magic, and for
; a jump table this system has.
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
; Reads the next byte of the file, through the caller's routine: o65_load
; writes its address into the JMP (a JMP (vector) would fail with the
; vector at $xxFF).
;
; @return A  the byte; C set when there is none. Keeps X and Y.
; ------------------------------------------------------------------------
read_byte:
        jmp     $0000

; Reads the next byte of a rest that was unpacked into its block: its
; length is not checked, as the file's own lengths and ends stop the
; reading.
mem_byte:
mem_at:
        lda     a:$0000                 ; a: absolute, as unpack_rest writes it
        inc     mem_at + 1
        bne     @done
        inc     mem_at + 2
@done:
        clc
        rts

; Stores A as byte Y of the icon; o65_icon is where the icon goes, 0 (its
; high byte) for nowhere.
store_icon:
        sta     $0000,y
        rts
o65_icon = store_icon + 1
