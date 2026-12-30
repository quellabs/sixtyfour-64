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
; The text goes at any address. One with code timed to the cycle, where a
; branch or an indexed read over a page's end would take one more, says in
; its mode that it is to start a page, as the format has it (bits 0 and 1:
; aligned to a byte, to 2, to 4, or to a page; ld65 writes the first, and
; build.ps1 the last for a source with a line "; starts a page").
;
; A placed file (KIND_PLACED, tag.inc) has its data and bss go where it
; was linked for, into memory its program has there, and no block is taken
; for them. Only when that kind is what is asked for (o65_want): any other
; caller has it turned away, or its data put in a block as every file's.
;
; A packed file (KIND_PACKED, bit 7, in that copy) has its text and data
; each packed by exomizer ("level -f", less the start address) as its
; own stream, unpacked straight into place (decrunch.s). The references
; and relocation tables follow plain, or as a third stream when O65_PACKED
; gives their unpacked size; that is unpacked into a temporary block and
; read from there, no further than its size (mem_byte).
;
; The decruncher writes wherever a stream takes it, and a garbled one
; (a disk changed under a read) would write past its block into the next
; block's header. So it writes nothing uncounted: each literal
; (get_literal) and each sequence (take_sequence) is counted off what is
; left of the part before it is written, and one that would go past the
; part's end fails with nothing written; the stream must end at the
; part's end exactly. So a packed part is unpacked into a block of its
; own size, as a plain one is read, and a file fits where one of its size
; lay before. A stream's table is not checked: whatever lengths it gives,
; each is counted before it is written.

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "boot.inc"
        .include "segment.inc"

        .export o65_load, o65_icons, o65_no_icons, o65_no_icon, o65_give_back
        .export get_crunched_byte, get_literal, take_sequence ; decrunch.s's
        .export o65_segments, seg_want
        .export chunk_next, chunk_byte  ; file.s's
        .exportzp chunk_left
        .exportzp o65_handle, o65_text, o65_data, o65_kind, o65_want, o65_owner

        .import mem_new_code, mem_new_data, mem_new_block
        .import mem_dispose_handle, mem_dispose_block, address_of_r1, decrunch
        .import set_r1
        .importzp zp_len_lo             ; decrunch.s's: a sequence's length
        .import ext_has_kind
        .importzp r0, r1

; The header's fields after the marker and version, as kept in head.
O_MODE          = 0             ; bit 0 set: its text starts a page (below)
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
packed_size: .res 2             ; O65_PACKED's unpacked size, or 0; then what
                                ; mem_byte may still read of it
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
left:       .res 2              ; bytes still to copy, clear or unpack
option      = left              ; the type of an option skipped, while left is free
stack_at:   .res 1              ; the stack in read_header, to fail out
chunk_left: .res 1              ; bytes the reader has ready at chunk_next, at
                                ; most 128; 0 when it gives each itself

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
        sta     chunk_left
        sta     o65_handle + 1          ; no handle yet
        sta     unpacked + 1            ; and nothing unpacked
        ldx     #o65_segments + SG_OPTION - 1 - delta_low
@clear:
        sta     delta_low,x
        dex
        bpl     @clear

        ; read_header goes on through every step to relocate; then the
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
; takes the room, reads the parts (checking the tag) and relocates them.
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
; Reads the next byte; a file that ends first fails (O65_BAD).
;
; @return A  the byte; C clear. Keeps X, and Y but when it reads an
;            unpacked rest (mem_byte), which only relocating does
; ------------------------------------------------------------------------
next_byte:
read_byte:
        jsr     $0000                   ; the caller's routine, or mem_byte
        bcs     bad
        rts

; ------------------------------------------------------------------------
; Reads the next byte of the unpacked rest, at r1, in the reading
; routine's place (read_parts), counted off packed_size first: past the
; rest's end it fails (O65_BAD), as a file that ends does. So a table that
; has lost its end mark is not read on in the memory after its block.
;
; @return A  the byte; C clear. Keeps X.
; ------------------------------------------------------------------------
mem_byte:
        dec     packed_size             ; (each of its bytes one more than
        bne     @byte                   ; the size's: read_parts)
        dec     packed_size + 1
        beq     bad                     ; none left
@byte:
        ldy     #0
        lda     (r1),y
        inc     r1
        bne     @done
        inc     r1+1
@done:
        clc
        rts

; ------------------------------------------------------------------------
; Fails with an error of its own (fail; each entry's BIT abs, of RAM at
; $02A9 to $06A9, skips the LDA after it). no_room is the last, for
; take_room's branches to reach it.
; ------------------------------------------------------------------------
wrong_kind:
        sta     o65_kind
        lda     #O65_WRONG_KIND
        .byte   $2C
no_tag:
        lda     #O65_NO_TAG
        .byte   $2C
too_old:
        lda     #O65_TOO_OLD
        .byte   $2C
too_new:
        lda     #O65_TOO_NEW
        .byte   $2C
no_room:
        lda     #O65_NO_ROOM
        bne     fail                    ; always
        .assert O65_NO_ROOM <> 0, error, "no_room's bne"

; ------------------------------------------------------------------------
; Takes a code handle for the text and reads the text, then a fixed block
; for data and bss and reads the data, each of its own size. A text too
; short to hold a tag fails (O65_NO_TAG) before any memory is taken. The
; text read, its tag is checked: the magic, and a supported API, which no
; relocation changes; else it fails with O65_NO_TAG, O65_TOO_OLD or
; O65_TOO_NEW.
; ------------------------------------------------------------------------
take_room:
        lda     head + O_TLEN
        ldx     head + O_TLEN + 1
        bne     @long_enough
        cmp     #TAG_COMMON             ; too short to hold a tag
        bcc     no_tag
@long_enough:
        tay
        lda     head + O_MODE
        lsr                             ; C set: it starts a page
        tya
        ldy     owner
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
        .assert TAG_MAGIC = 0 && TAG_API = 2, error, "take_room reads the magic, then the API"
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

        ; The data and the bss: a placed file's where it was linked for,
        ; else one block.
        lda     head + O_DBASE
        ldx     head + O_DBASE + 1
        ldy     o65_want
        cpy     #KIND_PLACED
        beq     data_at
        lda     head + O_DLEN
        clc
        adc     head + O_BLEN
        tay
        lda     head + O_DLEN + 1
        adc     head + O_BLEN + 1
        bcs     no_room                 ; over 64 KiB
        tax
        tya
        ldy     owner
        jsr     mem_new_data            ; r1 still the code handle
to_no_room:
        bcs     no_room                 ; (read_parts's branch goes by here)
data_at:                                ; A/X where the data goes
        sta     o65_data
        stx     o65_data + 1
        ldy     #O_DLEN
        jsr     read_into
        ; fall through

; ------------------------------------------------------------------------
; Clears the bss, unpacks a packed rest, and checks that no reference is
; left open.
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
        ; read_byte reads on from there (mem_byte): at r1, which the
        ; reading routine keeps while the rest is unpacked, and no more
        ; than its size, each byte of which gets one more for mem_byte's
        ; counting (a low byte of 0 is a page, the high byte's to give).
@rest:
        lda     packed_size
        ldx     packed_size + 1
        bne     @packed
        tay
        beq     @refs
@packed:
        ldy     owner
        jsr     mem_new_block
        bcs     to_no_room
        sta     unpacked
        stx     unpacked + 1
        jsr     set_r1
        ldy     #O_PACKED
        jsr     read_into
        inc     packed_size
        inc     packed_size + 1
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
        bne     bad_far
        dex
        bne     @ref
        ; fall through

; ------------------------------------------------------------------------
; Relocates the text and the data.
;
; @return C  clear
; ------------------------------------------------------------------------
relocate_all:
        lda     o65_text
        ldx     o65_text + 1
        ldy     #O_TLEN
        jsr     relocate
        lda     o65_data
        ldx     o65_data + 1
        ldy     #O_DLEN
        ; fall through

; ------------------------------------------------------------------------
; Relocates a part by its table. Each entry is the distance from the last
; address (255: 254 on, nothing fixed), starting one before the part,
; then kind and segment; 0 ends it. A high-byte entry carries its low
; byte, for the carry. A table cut short, one asking for what this
; loader does not do (kinds and segments it does not know), or one that
; leaves the part fails (O65_BAD): each distance is counted off left,
; the bytes the part has after the last address, before anything there
; is fixed, and a word needs one more for its high byte. So no byte
; outside the part is changed.
;
; @param A  the part's address, low byte (X high byte)
; @param Y  the field of head with its length
; @return C  clear
; ------------------------------------------------------------------------
relocate:
        jsr     start_part              ; (its delta once more, the same)
        lda     r0                      ; one before the part
        bne     @at
        dec     r0+1
@at:
        dec     r0
@entry:
        jsr     next_byte
        tay
        beq     put_done                ; an rts; C clear from next_byte
        iny                             ; Y 0: 255
        bne     @step
        lda     #254
@step:
        sta     zp_len_lo               ; (the decruncher's, at rest now)
        jsr     take_sequence           ; past the part's end fails; X the distance
        txa
        clc
        adc     r0
        sta     r0
        bcc     @moved
        inc     r0+1
@moved:
        tya
        beq     @entry                  ; 255: nothing fixed

        ; Fixes the value at r0, by the entry's kind and segment.
        jsr     next_byte
        tay
        and     #$0F
        tax
        dex                             ; the segment less 1 ($FF: none)
        cpx     #SEG_BSS
        bcs     bad_far                 ; another file's, zero page, unknown
        tya
        and     #$F0
        cmp     #R_HIGH
        beq     @high
        cmp     #R_LOW
        beq     @low
        cmp     #R_WORD
        bne     bad_far
@low:
        pha                             ; the low byte, for both
        ldy     #0
        lda     (r0),y
        clc
        adc     delta_low + 1,x
        sta     (r0),y
        pla                             ; (keeps C)
        .assert R_WORD >= $80 && R_LOW < $80, error, "relocate tells R_WORD by its bit 7"
        bpl     @entry                  ; R_LOW: no more
        lda     left                    ; a word's high byte must lie in the
        ora     left + 1                ; part too (these keep C)
        beq     bad_far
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
        jmp     @entry

bad_far:
        jmp     bad                     ; for the branches from here on

; ------------------------------------------------------------------------
; Stores A at r0 and moves r0 on by a byte. Keeps C.
; ------------------------------------------------------------------------
put:
        ldy     #0
        sta     (r0),y
        inc     r0
        bne     put_done
        inc     r0+1
put_done:
        rts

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
; Gives the decruncher a literal, which it writes at once: counted off the
; part first, so one past the part's end fails (O65_BAD), unwritten.
;
; @return A  the byte. Keeps X and Y.
; ------------------------------------------------------------------------
get_literal:
        lda     left
        bne     @low
        lda     left + 1
        beq     bad_far
        dec     left + 1
@low:
        dec     left
        ; fall through

; ------------------------------------------------------------------------
; Gives the decruncher its next byte. A failed read fails (O65_BAD). Most
; come straight from what the reader has read (chunk_left): there are some
; 250 a block, and the drive waits for the C64 meanwhile.
;
; @return A  the byte; keeps X, Y, C and V (as exodecrunch.s asks)
; ------------------------------------------------------------------------
get_crunched_byte:
        dec     chunk_left
        bmi     @reader
@byte:
        lda     $FFFF
        inc     chunk_next
        bne     @done
        inc     chunk_next + 1
@done:
        rts
@reader:
        inc     chunk_left              ; 0 again
        php
        jsr     next_byte
        plp
        rts

chunk_byte      = @byte                 ; file.s's too: the next, counted already
chunk_next      = chunk_byte + 1

; ------------------------------------------------------------------------
; Counts a sequence off the part before the decruncher copies it: one that
; would go past the part's end fails (O65_BAD), unwritten. Its length is
; a byte, and 0 is 256: what the decruncher's loop copies for it. A
; garbled table may give any. relocate counts a distance off its part so.
;
; @return X  the length (0: 256). Keeps Y.
; ------------------------------------------------------------------------
take_sequence:
        ldx     zp_len_lo
        beq     @page                   ; 256: a page off left
        lda     left
        sec
        sbc     zp_len_lo
        sta     left
        bcs     @fits
@page:
        lda     left + 1
        beq     bad_far                 ; none left to borrow from
        dec     left + 1
@fits:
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
        lda     tag_head + TAG_KIND     ; with no O65_TAG, a byte of the
        bpl     @byte                   ; marker, below KIND_PACKED
        lda     left
        ora     left + 1
        beq     @done

        ; The decruncher writes from r0 on, counting left down (get_literal,
        ; take_sequence), and must end with none left: at the part's end,
        ; r0's high byte * 256 + Y.
        jsr     decrunch
        lda     left
        ora     left + 1
        bne     bad_far
        sty     r0
@done:
        rts
@byte:
        jsr     count_down
        bcc     @done
        jsr     next_byte
        jsr     put
        bcc     @byte                   ; always: next_byte cleared C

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
        beq     counted
        dec     left + 1
@low:
        dec     left
        sec
counted:
        rts

; ------------------------------------------------------------------------
; Gives back what the file o65_load loaded (or, when it failed, took).
; ------------------------------------------------------------------------
o65_give_back:
        lda     o65_handle
        ldx     o65_handle + 1
        beq     counted
        jmp     mem_dispose_handle      ; the data block with it
