; Test of the o65 loader (src/io/o65.s) under sim65: it loads the programs
; in tests/files, built by build.ps1, from memory, and runs the one that
; loads to see that its addresses were fixed.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: o65 decrunch memory zp

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "boot.inc"

        .export _main
        .import _exit
        .import o65_load, o65_handle, o65_text, o65_data, o65_icon
        .import o65_give_back, o65_table
        .import mem_init, mem_largest, mem_dispose_owner
        .import mem_new_handle, mem_dispose_handle
        .importzp r0, r1

TEST_HEAP = $8003               ; an odd start: the text must still start a page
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
before: .res 2                  ; packed_checks' (loaded_checks uses free)
data:   .res 2                  ; o65_data of the sample
icon:   .res ICON_SIZE + 1      ; the sample's icon, and a byte after it
at:     .res 1                  ; count_places': its place in the table
places_n: .res 1                ; and the places it counted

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
places: .incbin "places.o65"    ; many addresses in its text, some far apart
places_end:

; That spoilt (build.ps1): a part's length in the header shorter or
; longer than its stream unpacks, and the text's table garbled.
text_long:  .incbin "spoilt_text_long.o65"
text_long_end:
text_short: .incbin "spoilt_text_short.o65"
text_short_end:
data_long:  .incbin "spoilt_data_long.o65"
data_long_end:
data_short: .incbin "spoilt_data_short.o65"
data_short_end:
rest_long:  .incbin "spoilt_rest_long.o65"
rest_long_end:
rest_short: .incbin "spoilt_rest_short.o65"
rest_short_end:
table_bad:  .incbin "spoilt_table.o65"
table_bad_end:

; The sample's kept places after the code handle (table_checks).
kept:   .byte   7, 2, 0, 0
KEPT_LEN = 2 + * - kept

        .segment "DATA"

; Calls the routine whose address is written into it.
call:   jmp     $0000

        .segment "CODE"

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
        lda     #<read_file
        ldx     #>read_file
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
        jsr     table_checks

        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; The icon (tests/files/sample.icn, a frame in colour 5): copied where
; o65_icon says, as much as an icon is.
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
        sta     o65_icon
        lda     #>icon
        sta     o65_icon + 1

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
        lda     #0
        sta     o65_icon + 1
        rts

; ------------------------------------------------------------------------
; The sample: where its parts went, and its addresses fixed.
; ------------------------------------------------------------------------
sample_checks:
        ; 1-2: it loads, its text (the tag) starting a page.
        LOAD    sample, sample_end, 0
        EXPECT_CC
        ; fall through

; ------------------------------------------------------------------------
; Checks a sample just loaded: where its parts went, its addresses fixed.
; ------------------------------------------------------------------------
loaded_checks:
        lda     o65_text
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
; blocks cut back to its parts. Then spoilt (build.ps1): each refused,
; the heap's headers whole (nothing written past a block), nothing kept.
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

        ; 65-92: each stream unpacking longer or shorter than its part, and
        ; a table giving sequences too long: each four checks.
        SPOILT  text_long, text_long_end
        SPOILT  text_short, text_short_end
        SPOILT  data_long, data_long_end
        SPOILT  data_short, data_short_end
        SPOILT  rest_long, rest_long_end
        SPOILT  rest_short, rest_short_end
        SPOILT  table_bad, table_bad_end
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
; The places kept for moving the code (o65_table), for the sample plain
; and with its tables packed: the code handle, then the high bytes of
; init and quit in the tag (7 and 2 on), the text's list ended, the
; data's list empty; marked BF_TABLE, cut to its length; given back with
; the rest.
; ------------------------------------------------------------------------
table_checks:
        lda     #<TEST_END
        ldx     #>TEST_END
        jsr     heap

        ; 93-95: the sample's; 96: given back, o65_table cleared.
        LOAD    sample, sample_end, 0
        jsr     table_kept
        jsr     o65_give_back
        lda     o65_table + 1
        EXPECT_A 0
        ; 97-99: with its tables packed, the same.
        LOAD    packed_rest, packed_rest_end, 0
        jsr     table_kept
        jsr     o65_give_back

        ; 100-102: PLACES: it loads; its table, grown past its first
        ; KEPT_STEP bytes and with steps of 254, leads to the 2 + 40 + 1
        ; high bytes in its text and the 2 in its data, each an address in
        ; the text.
        LOAD    places, places_end, 0
        EXPECT_CC
        lda     o65_table
        sta     r0
        lda     o65_table + 1
        sta     r0+1
        ldy     #MP_ADDRESS
        jsr     word_at
        lda     #2                      ; after the code handle
        sta     at
        lda     o65_text
        ldx     o65_text + 1
        jsr     count_places
        EXPECT_A 43
        lda     o65_data
        ldx     o65_data + 1
        jsr     count_places
        EXPECT_A 2
        jmp     o65_give_back

; ------------------------------------------------------------------------
; Follows one list of o65_table (at p, from byte at) for a part, counting
; its places; fails unless each holds the high byte of an address in the
; text, which is under two pages long.
;
; @param A  the part's start, low byte (X high byte)
; @return A  how many places
; ------------------------------------------------------------------------
count_places:
        sec
        sbc     #1
        sta     r0
        txa
        sbc     #0
        sta     r0+1
        lda     #0
        sta     places_n
@entry:
        ldy     at
        inc     at
        lda     (p),y
        beq     @done
        cmp     #255
        bne     @place
        lda     #254                    ; 255: 254 on, no place
        jsr     move_on
        jmp     @entry
@place:
        jsr     move_on
        ldy     #0
        lda     (r0),y
        sec
        sbc     o65_text + 1
        cmp     #2
        bcc     @text
        inc     check
        jmp     fail
@text:
        inc     places_n
        bne     @entry                  ; always
@done:
        lda     places_n
        rts

; Moves r0 on by A.
move_on:
        clc
        adc     r0
        sta     r0
        bcc     @done
        inc     r0+1
@done:
        rts

; ------------------------------------------------------------------------
; Fails unless o65_table holds what the sample's should.
; ------------------------------------------------------------------------
table_kept:
        lda     o65_table
        sta     r0
        lda     o65_table + 1
        sta     r0+1
        ldy     #MP_ADDRESS
        jsr     word_at                 ; p: its bytes
        ldy     #0
        lda     (p),y
        cmp     o65_handle
        bne     @wrong
        iny
        lda     (p),y
        cmp     o65_handle + 1
        bne     @wrong
@byte:
        iny
        lda     (p),y
        cmp     kept - 2,y
        bne     @wrong
        cpy     #KEPT_LEN - 1
        bne     @byte
        lda     #0                      ; the same
@wrong:
        EXPECT_A 0

        ; Its header: BF_TABLE, and its length.
        lda     p
        sec
        sbc     #HEADER
        sta     r0
        lda     p + 1
        sbc     #0
        sta     r0+1
        ldy     #H_FLAGS
        lda     (r0),y
        and     #BF_TABLE
        EXPECT_A BF_TABLE
        ldy     #H_SIZE
        lda     (r0),y
        EXPECT_A HEADER + KEPT_LEN
        rts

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
read_file:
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
