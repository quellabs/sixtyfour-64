; Test of the o65 loader (src/io/o65.s) under sim65: it loads the programs
; in tests/files, built by build.ps1, from memory, and runs the one that
; loads to see that its addresses were fixed.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../tests/clear_zp o65 decrunch memory kext zp

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "boot.inc"

        .export _main, ext_has_kind
        .import _exit, clear_zp
        .import o65_load, o65_icons, o65_no_icons
        .importzp o65_handle, o65_text, o65_data
        .import o65_give_back
        .import mem_init, mem_largest, mem_dispose_owner, mem_fixed_high
        .import mem_new_handle, mem_dispose_handle, mem_new_block
        .importzp r0, r1

TEST_HEAP = $8003               ; an odd start
TEXT_AT   = TEST_HEAP + HEADER + MP_GROUP_SIZE + HEADER ; the first text: after
                                ; the first group of master pointers
        .assert <TEXT_AT <> 0, error, "it is to start no page by chance"
TEST_END  = TEST_HEAP + 2048
SMALL_END = TEST_HEAP + 120     ; too small for the sample
OWNER     = 2
HIGHS     = TAG_APPLICATION + 8     ; the sample's table, after "SAMPLE", 0, 0

        .segment "ZEROPAGE"

src:    .res 2                  ; the reading routine's place in the file
p:      .res 2                  ; for the checks

        .segment "BSS"

check:  .res 1
left:   .res 2                  ; the bytes the reading routine still gives
save_y: .res 1
free:   .res 2                  ; mem_largest before a load that fails
text_low: .res 1                ; where a sample's text is to start in a page
before: .res 2                  ; packed_checks' (loaded_checks uses free)
data:   .res 2                  ; o65_data of the sample
icon:   .res ICON_SIZE + 1      ; the sample's icon, and a byte after it

        .segment "RODATA"

sample: .incbin "sample.o65"
sample_end:
notag:  .incbin "notag.o65"
notag_end:
newer:  .incbin "newer.o65"
newer_end:
older:  .incbin "older.o65"
older_end:
packed: .incbin "packed.o65"    ; the sample, packed (KIND_PACKED), its
packed_end:                     ; relocation tables plain
packed_rest: .incbin "packed_rest.o65"  ; and with them packed (O65_PACKED)
packed_rest_end:
bigbss: .incbin "bigbss_p.o65"
bigbss_end:
BIG_DATA  = 3                   ; its data and bss
BIG_BSS   = 200

; That spoilt (build.ps1): a part's length in the header shorter or
; longer than its stream unpacks, and the text's table garbled.
text_long:  .incbin "spoilt_text_long.o65"
text_long_end:
text_one:   .incbin "spoilt_text_one.o65"
text_one_end:
text_short: .incbin "spoilt_text_short.o65"
text_short_end:
data_long:  .incbin "spoilt_data_long.o65"
data_long_end:
data_short: .incbin "spoilt_data_short.o65"
data_short_end:
rest_long:  .incbin "spoilt_rest_long.o65"
rest_long_end:
rest_one:   .incbin "spoilt_rest_one.o65"
rest_one_end:
rest_short: .incbin "spoilt_rest_short.o65"
rest_short_end:
table_bad:  .incbin "spoilt_table.o65"
table_bad_end:

; Where packed_rest's three streams start in it (build.ps1): the text's,
; the data's and the tables', and where the last ends.
streams:    .incbin "packed_rest.at"
garbled:    .byte 0, 2, 4, 0    ; the stream a round garbles: its place in streams

; The plain sample with another relocation table for its text (build.ps1),
; of one entry: a high byte fixed in the byte after the text, a word on the
; text's last byte, a high byte in that last byte, and a word in the last
; two bytes.
reloc_past: .incbin "reloc_past.o65"
reloc_past_end:
reloc_word: .incbin "reloc_word.o65"
reloc_word_end:
reloc_last: .incbin "reloc_last.o65"
reloc_last_end:
reloc_ends: .incbin "reloc_ends.o65"
reloc_ends_end:

; The sample packed with its tables (build.ps1), the tables ending with
; the end mark of the data's table, and without that mark; its data block
; 256 bytes with its header.
rest_ends:  .incbin "rest_ends.o65"
rest_ends_end:
rest_cut:   .incbin "rest_cut.o65"
rest_cut_end:

; Garbling it (garbled_checks).
ROUNDS      = 400               ; (some 170,000 cycles each, of the 200 million a test gets)
FILE_SIZE   = packed_rest_end - packed_rest
GUARD       = 16                ; bytes after the heap, watched
GUARD_BYTE  = $A5

        .segment "BSS"

seed:   .res 2                  ; the random number
rounds: .res 2                  ; still to go
spoil:  .res 1                  ; bytes still to garble
range:  .res 2                  ; a place is below it
base:   .res 2                  ; the stream garbled, in buf
buf:    .res (FILE_SIZE / 256 + 1) * 256        ; the file's copy, in whole pages

        .segment "DATA"

; Calls the routine whose address is written into it.
call:   jmp     $0000

        .segment "CODE"

; The extensions there are none of here (ext.s).
ext_has_kind:
        sec
        rts

; Fails unless A (low) and X (high) are the value of a variable.
.macro EXPECT_AX_VAR var
        inc     check
        cmp     var
        beq     :+
        jmp     fail
:       cpx     var + 1
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless A is the value.
.macro EXPECT_A value
        inc     check
        cmp     #value
        beq     :+
        jmp     fail
:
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

; Loads a file held from first to last (less cut bytes, cut short).
.macro LOAD first, last, cut
        lda     #<(first)
        sta     src
        lda     #>(first)
        sta     src + 1
        lda     #<(last - (first) - cut)
        sta     left
        lda     #>(last - (first) - cut)
        sta     left + 1
        lda     #<next_byte
        ldx     #>next_byte
        ldy     #OWNER
        jsr     o65_load
.endmacro

; Loads a spoilt file: refused as bad, the heap whole, nothing kept.
.macro SPOILT first, last
        LOAD    first, last, 0
        EXPECT_CS
        EXPECT_A O65_BAD
        jsr     heap_walk
        jsr     mem_largest
        EXPECT_AX_VAR before
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0 (X = 0)
; ------------------------------------------------------------------------
_main:
        jsr     clear_zp
        lda     #0
        sta     check
        lda     #<TEST_END
        ldx     #>TEST_END
        jsr     heap

        jsr     sample_checks
        jsr     refusal_checks
        jsr     no_room_checks
        jsr     icon_checks
        jsr     packed_checks
        jsr     spoilt_checks
        jsr     big_bss_checks
        jsr     exact_checks
        jsr     garbled_checks
        jsr     reloc_checks
        jsr     rest_checks

        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; The icon (tests/files/sample.icn, a frame in colour 5): copied where
; o65_icons was told, as much as an icon is.
; ------------------------------------------------------------------------
icon_checks:
        lda     #<TEST_END
        ldx     #>TEST_END
        jsr     heap
        ldx     #ICON_SIZE
        lda     #$AA
@fill:
        sta     icon,x
        dex
        bpl     @fill
        lda     #<icon
        ldx     #>icon
        jsr     o65_icons

        ; It loads; then its colour, the top left corner's top row, the
        ; middle's first row (empty), the left edge in the
        ; character below the corner, the bottom right corner's last row,
        ; and the byte after it untouched.
        LOAD    sample, sample_end, 0
        EXPECT_CC
        lda     icon
        EXPECT_A 5
        lda     icon + 1
        EXPECT_A $FF
        lda     icon + 1 + 4 * 8
        EXPECT_A 0
        lda     icon + 1 + 3 * 8 + 1
        EXPECT_A $80
        lda     icon + ICON_SIZE - 1
        EXPECT_A $FF
        lda     icon + ICON_SIZE
        EXPECT_A $AA
        jmp     o65_no_icons

; ------------------------------------------------------------------------
; The sample: where its parts went, and its addresses fixed.
; ------------------------------------------------------------------------
sample_checks:
        ; It loads, its text (the tag) starting a page when its mode says so.
        lda     sample + 6
        sta     before
        ora     #3
        sta     sample + 6
        LOAD    sample, sample_end, 0
        EXPECT_CC
        lda     #0
        jsr     loaded_checks
        jsr     o65_give_back
        lda     before
        sta     sample + 6

        ; And right after what is there when it does not.
        LOAD    sample, sample_end, 0
        EXPECT_CC
        lda     #<TEXT_AT
        ; fall through

; ------------------------------------------------------------------------
; Checks a sample just loaded: where its parts went, its addresses fixed.
;
; @param A  the low byte its text's address is to have
; ------------------------------------------------------------------------
loaded_checks:
        sta     text_low
        lda     o65_text
        eor     text_low
        EXPECT_A 0
        lda     o65_data
        sta     data
        lda     o65_data + 1
        sta     data + 1

        ; 3-4: its kind; its name, at the end of the tag.
        lda     o65_text
        sta     r0
        lda     o65_text + 1
        sta     r0+1
        ldy     #TAG_KIND
        lda     (r0),y
        EXPECT_A KIND_APPLICATION
        ldy     #TAG_APPLICATION
        lda     (r0),y
        EXPECT_A 'S'

        ; 5: its init, through the tag, gives msg: the start of its data.
        ldy     #TAG_INIT
        jsr     run
        EXPECT_AX_VAR data

        ; 6: the address in the data points at the bss, after msg and it.
        lda     data
        sta     r0
        lda     data + 1
        sta     r0+1
        ldy     #1
        jsr     word_at
        lda     data
        clc
        adc     #3
        sta     free
        lda     data + 1
        adc     #0
        sta     free + 1
        lda     p
        ldx     p + 1
        EXPECT_AX_VAR free

        ; 7: the high bytes of msg + 0 to 255, after the tag.
        jsr     check_highs

        ; 8-9: its quit counts from a cleared bss: 40 + 1; and gives the
        ; high byte of msg + $F0.
        lda     o65_text
        sta     r0
        lda     o65_text + 1
        sta     r0+1
        ldy     #TAG_QUIT
        jsr     run
        stx     p
        EXPECT_A 41
        lda     data
        clc
        adc     #$F0
        lda     data + 1
        adc     #0
        inc     check
        cmp     p
        beq     :+
        jmp     fail
:       rts

; ------------------------------------------------------------------------
; Files it refuses, and what it keeps of them: nothing.
; ------------------------------------------------------------------------
refusal_checks:
        jsr     mem_largest
        sta     free
        stx     free + 1

        ; 10-12: cut short: refused, and the room it took given back.
        LOAD    sample, sample_end, 3
        EXPECT_CS
        EXPECT_A O65_BAD
        jsr     mem_largest
        EXPECT_AX_VAR free

        ; 13-14: not an o65 file (the sample from its second byte on).
        LOAD    sample + 1, sample_end, 0
        EXPECT_CS
        EXPECT_A O65_BAD

        ; 15-16: no tag.
        LOAD    notag, notag_end, 0
        EXPECT_CS
        EXPECT_A O65_NO_TAG

        ; 17-19: a newer jump table, and nothing kept.
        LOAD    newer, newer_end, 0
        EXPECT_CS
        EXPECT_A O65_TOO_NEW
        jsr     mem_largest
        EXPECT_AX_VAR free

        ; 20: the sample given back with its owner's memory: all is free
        ; but the master pointers' group.
        ldy     #OWNER
        jsr     mem_dispose_owner
        jsr     mem_largest
        sta     free
        stx     free + 1
        lda     #<(2048 - MP_GROUP_SIZE - 2 * HEADER)
        ldx     #>(2048 - MP_GROUP_SIZE - 2 * HEADER)
        EXPECT_AX_VAR free
        rts

; ------------------------------------------------------------------------
; The sample packed: its parts unpacked straight into their places, the
; same as the sample; with its relocation tables packed too, the block
; they were unpacked into given back. Cut short, refused, nothing kept.
; ------------------------------------------------------------------------
packed_checks:
        lda     #<TEST_END
        ldx     #>TEST_END
        jsr     heap
        lda     #1                      ; the master pointers' group, which
        ldx     #0                      ; stays once made, made first
        ldy     #OWNER
        jsr     mem_new_handle
        jsr     mem_dispose_handle
        jsr     mem_largest
        sta     before
        stx     before + 1

        ; 31: the file says it is packed.
        lda     packed + 26 + 2 + TAG_KIND
        and     #KIND_PACKED
        EXPECT_A KIND_PACKED

        ; 32-40: it loads, as the sample does.
        LOAD    packed, packed_end, 0
        EXPECT_CC
        lda     #<TEXT_AT
        jsr     loaded_checks

        ; 41: given back, all is free again.
        jsr     o65_give_back
        jsr     mem_largest
        EXPECT_AX_VAR before

        ; 42-44: cut short in its relocation tables: refused, nothing kept.
        LOAD    packed, packed_end, 20
        EXPECT_CS
        EXPECT_A O65_BAD
        jsr     mem_largest
        EXPECT_AX_VAR before

        ; 45-47: built for a jump table before API_OLDEST: refused,
        ; nothing kept.
        LOAD    older, older_end, 0
        EXPECT_CS
        EXPECT_A O65_TOO_OLD
        jsr     mem_largest
        EXPECT_AX_VAR before

        ; 48-56: with its relocation tables packed, it loads as the sample
        ; does.
        LOAD    packed_rest, packed_rest_end, 0
        EXPECT_CC
        lda     #<TEXT_AT
        jsr     loaded_checks

        ; 57: given back, all is free again: no unpacking block is left.
        jsr     o65_give_back
        jsr     mem_largest
        EXPECT_AX_VAR before

        ; 58-60: cut short in the packed tables: refused, nothing kept.
        LOAD    packed_rest, packed_rest_end, 20
        EXPECT_CS
        EXPECT_A O65_BAD
        jsr     mem_largest
        EXPECT_AX_VAR before
        rts

; ------------------------------------------------------------------------
; The sample packed with its tables, in the heap packed_checks left: its
; blocks as long as its parts. Then spoilt (build.ps1): each refused,
; the heap's headers whole (nothing written past a block, and a block
; has no room to spare: the next one's header follows it), nothing kept.
; ------------------------------------------------------------------------
spoilt_checks:
        ; 61-64: it loads; the code handle's block holds just the text,
        ; the data block just the data and bss; given back, all is free.
        LOAD    packed_rest, packed_rest_end, 0
        EXPECT_CC
        lda     o65_text
        ldx     o65_text + 1
        jsr     size_of
        EXPECT_AX_VAR packed_rest + 10          ; the header's text length
        lda     packed_rest + 14                ; data length
        clc
        adc     packed_rest + 18                ; bss length
        sta     free
        lda     packed_rest + 15
        adc     packed_rest + 19
        sta     free + 1
        lda     o65_data
        ldx     o65_data + 1
        jsr     size_of
        EXPECT_AX_VAR free
        jsr     o65_give_back
        jsr     mem_largest
        EXPECT_AX_VAR before

        ; 65-100: each stream unpacking longer than its part (by many
        ; bytes, and by one) or shorter, and a table giving sequences too
        ; long: each four checks.
        SPOILT  text_long, text_long_end
        SPOILT  text_one, text_one_end
        SPOILT  text_short, text_short_end
        SPOILT  data_long, data_long_end
        SPOILT  data_short, data_short_end
        SPOILT  rest_long, rest_long_end
        SPOILT  rest_one, rest_one_end
        SPOILT  rest_short, rest_short_end
        SPOILT  table_bad, table_bad_end
        rts

; ------------------------------------------------------------------------
; A packed program with a bss far longer than its data, loaded as the
; system loads it once started: its data block is the heap's last bytes;
; its data there, its bss cleared.
; ------------------------------------------------------------------------
big_bss_checks:
        ; The heap's memory full of $FF first.
        lda     #<TEST_HEAP
        sta     p
        lda     #>TEST_HEAP
        sta     p + 1
        ldx     #>(TEST_END - TEST_HEAP)
        ldy     #0
        lda     #$FF
@fill:
        sta     (p),y
        iny
        bne     @fill
        inc     p + 1
        dex
        bne     @fill
        lda     #<TEST_END
        ldx     #>TEST_END
        jsr     heap
        jsr     mem_fixed_high

        ; 101-103: loaded, its data block the heap's last bytes.
        LOAD    bigbss, bigbss_end, 0
        EXPECT_CC
        lda     #<(TEST_END - BIG_DATA - BIG_BSS)
        sta     data
        lda     #>(TEST_END - BIG_DATA - BIG_BSS)
        sta     data + 1
        lda     o65_data
        ldx     o65_data + 1
        EXPECT_AX_VAR data
        jsr     heap_walk

        ; 104-105: the data, and the bss all 0.
        ldy     #BIG_DATA - 1
        lda     (o65_data),y
        EXPECT_A BIG_DATA
        ldx     #BIG_BSS
        lda     #0
@bss:
        iny
        ora     (o65_data),y
        dex
        bne     @bss
        EXPECT_A 0
        rts

; ------------------------------------------------------------------------
; A packed program needs no more room than its parts: loaded, with every
; other free block taken, then given back, it loads again into the room it
; left.
; ------------------------------------------------------------------------
exact_checks:
        lda     #<TEST_END
        ldx     #>TEST_END
        jsr     heap

        ; 106: loaded.
        LOAD    packed, packed_end, 0
        EXPECT_CC
        lda     o65_text
        sta     before
        lda     o65_text + 1
        sta     before + 1

        ; 107: every free block taken, the largest first, until none is left.
@take:
        jsr     mem_largest
        sta     free
        stx     free + 1
        ora     free + 1
        beq     @full
        lda     free
        ldy     #OWNER
        jsr     mem_new_block
        bcc     @take
@full:
        jsr     mem_largest
        stx     free
        ora     free
        EXPECT_A 0

        ; 108-110: given back and loaded again: there is room, the text is
        ; where it was, and the heap is whole.
        jsr     o65_give_back
        LOAD    packed, packed_end, 0
        EXPECT_CC
        lda     o65_text
        ldx     o65_text + 1
        EXPECT_AX_VAR before
        jmp     heap_walk

; ------------------------------------------------------------------------
; Garbled streams: the sample packed with its tables, two bytes of it
; changed, other ones each round, by a random number: in the table the
; text's stream starts with, anywhere in the data's stream, anywhere in
; the relocation tables', or anywhere in the text's. Whatever the loader
; makes of it (refused, or loaded with wrong bytes and given back), the
; heap is whole after, all of it is free again and the bytes after the
; heap are as they were: no stream, whatever its table says, has the
; decruncher write past its part, and no relocation table, whatever a
; garbled stream unpacks to, has the loader fix a byte outside its part.
; ------------------------------------------------------------------------
garbled_checks:
        lda     #<TEST_END
        ldx     #>TEST_END
        jsr     heap
        lda     #1                      ; the master pointers' group, which
        ldx     #0                      ; stays once made, made first
        ldy     #OWNER
        jsr     mem_new_handle
        jsr     mem_dispose_handle
        jsr     mem_largest
        sta     before
        stx     before + 1

        ldx     #GUARD - 1
        lda     #GUARD_BYTE
@guard:
        sta     TEST_END,x
        dex
        bpl     @guard

        lda     #<ROUNDS
        sta     rounds
        lda     #>ROUNDS
        sta     rounds + 1
        lda     #$E1
        sta     seed
        sta     seed + 1
        inc     check                   ; 111: all the rounds

@round:
        ; A fresh copy of the file.
        lda     #<packed_rest
        sta     src
        lda     #>packed_rest
        sta     src + 1
        lda     #<buf
        sta     p
        lda     #>buf
        sta     p + 1
        ldx     #FILE_SIZE / 256 + 1
        ldy     #0
@copy:
        lda     (src),y
        sta     (p),y
        iny
        bne     @copy
        inc     src + 1
        inc     p + 1
        dex
        bne     @copy

        ; The round's two low bits: the text's stream (0, 3), the data's
        ; (1) or the tables' (2), up to where the next one starts; of the
        ; text's only its first 32 bytes (0), its table (26 bytes) among
        ; them.
        lda     rounds
        and     #3
        tay
        ldx     garbled,y
        lda     streams + 2,x
        sec
        sbc     streams,x
        sta     range
        lda     streams + 3,x
        sbc     streams + 1,x
        sta     range + 1
        lda     streams,x
        clc
        adc     #<buf
        sta     base
        lda     streams + 1,x
        adc     #>buf
        sta     base + 1
        tya
        bne     @whole
        sta     range + 1
        lda     #32
        sta     range
@whole:

        lda     #2
        sta     spoil
@spoil:
        jsr     random                  ; a place below 1024, and below range
        lda     seed + 1
        and     #3
        tax
        ldy     seed
        tya
        cmp     range
        txa
        sbc     range + 1
        bcs     @spoil                  ; not below the range: another
        tya
        clc
        adc     base
        sta     p
        txa
        adc     base + 1
        sta     p + 1
        jsr     random
        lda     seed
        ldy     #0
        sta     (p),y
        dec     spoil
        bne     @spoil

        LOAD    buf, buf + FILE_SIZE, 0
        bcs     @refused
        jsr     o65_give_back
@refused:
        lda     check
        pha
        jsr     heap_walk               ; (counts itself: not here)
        pla
        sta     check
        jsr     mem_largest
        cmp     before
        bne     @fail
        cpx     before + 1
        bne     @fail
        ldx     #GUARD - 1
@watched:
        lda     TEST_END,x
        cmp     #GUARD_BYTE
        bne     @fail
        dex
        bpl     @watched

        lda     rounds
        bne     @more
        dec     rounds + 1
@more:
        dec     rounds
        lda     rounds
        ora     rounds + 1
        beq     @done
        jmp     @round
@done:
        rts
@fail:
        jmp     fail

; ------------------------------------------------------------------------
; A relocation table that leaves its part: the plain sample with a table
; for its text that fixes a byte after the text, or a word on the text's
; last byte (its high byte after it), is refused, nothing outside the
; text changed (the next block's header is right after it); one that
; fixes the last byte alone, or a word in the last two bytes, loads.
; ------------------------------------------------------------------------
reloc_checks:
        ; 112-119: refused, the heap whole, all free.
        SPOILT  reloc_past, reloc_past_end
        SPOILT  reloc_word, reloc_word_end

        ; 120-125: the last byte's loads, and the last two bytes'.
        LOAD    reloc_last, reloc_last_end, 0
        EXPECT_CC
        jsr     o65_give_back
        jsr     heap_walk
        jsr     mem_largest
        EXPECT_AX_VAR before
        LOAD    reloc_ends, reloc_ends_end, 0
        EXPECT_CC
        jsr     o65_give_back
        jsr     heap_walk
        jsr     mem_largest
        EXPECT_AX_VAR before
        rts

; ------------------------------------------------------------------------
; Packed relocation tables are read no further than the block they are
; unpacked into. The sample's, ending with the end mark of the data's
; table, load; without that mark they are refused, though the byte after
; their block is a 0 here, which would do for it: fixed blocks go to the
; heap's top, so the data block, taken before the tables', comes right
; after it, and being 256 bytes long its header starts with a 0.
; ------------------------------------------------------------------------
rest_checks:
        lda     #<TEST_END
        ldx     #>TEST_END
        jsr     heap
        jsr     mem_fixed_high
        lda     #1                      ; the master pointers' group, which
        ldx     #0                      ; stays once made, made first
        ldy     #OWNER
        jsr     mem_new_handle
        jsr     mem_dispose_handle
        jsr     mem_largest
        sta     before
        stx     before + 1

        ; 126-129: without the mark: refused, the heap whole, all free.
        SPOILT  rest_cut, rest_cut_end

        ; 130-133: with it, the block's last byte, it loads; its data block
        ; is the 256 bytes.
        LOAD    rest_ends, rest_ends_end, 0
        EXPECT_CC
        lda     o65_data
        ldx     o65_data + 1
        jsr     size_of
        EXPECT_A <(256 - HEADER)
        jsr     o65_give_back
        jsr     heap_walk
        jsr     mem_largest
        EXPECT_AX_VAR before
        rts

; ------------------------------------------------------------------------
; Makes seed the next random number: 8 steps of a shift register of 16
; bits. Changes A and Y.
; ------------------------------------------------------------------------
random:
        ldy     #8
@bit:
        lsr     seed + 1
        ror     seed
        bcc     @next
        lda     seed + 1
        eor     #$B4
        sta     seed + 1
@next:
        dey
        bne     @bit
        rts

; ------------------------------------------------------------------------
; Gives the size of a block less its header.
;
; @param A  its data, low byte (X high byte)
; @return A  the size, low byte (X high byte)
; ------------------------------------------------------------------------
size_of:
        sec
        sbc     #HEADER
        sta     p
        txa
        sbc     #0
        sta     p + 1
        ldy     #H_SIZE
        lda     (p),y
        sec
        sbc     #HEADER
        pha
        iny
        lda     (p),y
        sbc     #0
        tax
        pla
        rts

; ------------------------------------------------------------------------
; Fails unless the heap's blocks, each as long as its header says (at
; least a header), end just at TEST_END.
; ------------------------------------------------------------------------
heap_walk:
        inc     check
        lda     #<TEST_HEAP
        sta     p
        lda     #>TEST_HEAP
        sta     p + 1
@block:
        lda     p
        cmp     #<TEST_END
        lda     p + 1
        sbc     #>TEST_END
        bcs     @end
        ldy     #H_SIZE + 1
        lda     (p),y
        tax
        dey
        lda     (p),y
        cpx     #0
        bne     @long
        cmp     #HEADER
        bcc     @fail
@long:
        clc
        adc     p
        sta     p
        txa
        adc     p + 1
        sta     p + 1
        bcc     @block
@fail:
        jmp     fail
@end:
        lda     p
        cmp     #<TEST_END
        bne     @fail
        lda     p + 1
        cmp     #>TEST_END
        bne     @fail
        rts

; ------------------------------------------------------------------------
; A heap too small for the sample: refused, and nothing kept.
; ------------------------------------------------------------------------
no_room_checks:
        lda     #<SMALL_END
        ldx     #>SMALL_END
        jsr     heap

        ; 21-23: no room, and as much free as before (with the master
        ; pointers' group, which stays once made, already there).
        lda     #1
        ldx     #0
        ldy     #OWNER
        jsr     mem_new_handle
        jsr     mem_dispose_handle
        jsr     mem_largest
        sta     free
        stx     free + 1
        LOAD    sample, sample_end, 0
        EXPECT_CS
        EXPECT_A O65_NO_ROOM
        jsr     mem_largest
        EXPECT_AX_VAR free
        rts

; ------------------------------------------------------------------------
; Fails unless the 256 bytes after the sample's tag are the high bytes of
; its data + 0 to 255.
; ------------------------------------------------------------------------
check_highs:
        inc     check
        lda     o65_text
        clc
        adc     #HIGHS
        sta     p
        lda     o65_text + 1
        adc     #0
        sta     p + 1
        lda     data
        sta     free
        lda     data + 1
        sta     free + 1
        ldy     #0
@byte:
        lda     (p),y
        cmp     free + 1
        bne     @fail
        inc     free
        bne     @next
        inc     free + 1
@next:
        iny
        bne     @byte
        rts
@fail:
        jmp     fail

; ------------------------------------------------------------------------
; Makes a heap from TEST_HEAP.
;
; @param A  its end, low byte (X high byte)
; ------------------------------------------------------------------------
heap:
        sta     r1
        stx     r1+1
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0+1
        jmp     mem_init

; ------------------------------------------------------------------------
; Points p at the word at r0 + Y.
;
; @param Y  where it is
; ------------------------------------------------------------------------
word_at:
        lda     (r0),y
        sta     p
        iny
        lda     (r0),y
        sta     p + 1
        rts

; ------------------------------------------------------------------------
; Calls the routine whose address is the word at r0 + Y.
;
; @param Y  where it is
; @return   what the routine gives
; ------------------------------------------------------------------------
run:
        lda     (r0),y
        sta     call + 1
        iny
        lda     (r0),y
        sta     call + 2
        jmp     call

; ------------------------------------------------------------------------
; The loader's reading routine: the next byte at src, left counting down.
;
; @return A  the byte; C set when there is none. Keeps X and Y.
; ------------------------------------------------------------------------
next_byte:
        lda     left
        ora     left + 1
        bne     @byte
        sec
        rts
@byte:
        lda     left
        bne     @low
        dec     left + 1
@low:
        dec     left
        sty     save_y
        ldy     #0
        lda     (src),y
        inc     src
        bne     @done
        inc     src + 1
@done:
        ldy     save_y
        clc
        rts

; ------------------------------------------------------------------------
; Ends the program with the failed check's number.
; ------------------------------------------------------------------------
fail:
        lda     check
        ldx     #0
        jmp     _exit
