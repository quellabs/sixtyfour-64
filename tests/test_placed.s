; Test of placed files (KIND_PLACED) in the o65 loader (src/io/o65.s)
; under sim65: tests/files/placed.s, plain and packed, its data and bss
; where it was linked for and its text in the heap, the addresses between
; them right; what lies before and after that place left alone, whatever
; the file; and no file placed that was not asked for as one.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../tests/clear_zp o65 decrunch memory kext zp

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"

        .export _main, ext_has_kind
        .import _exit, clear_zp
        .import o65_load, o65_give_back
        .importzp o65_handle, o65_text, o65_data, o65_want, o65_kind
        .import mem_init, mem_largest, mem_new_handle, mem_dispose_handle
        .importzp r0, r1

TEST_HEAP = $8000
TEST_END  = TEST_HEAP + 1024
OWNER     = 3
PLACE     = $C800               ; as build.ps1 links it
DATA_SIZE = 302
BSS_SIZE  = 5
PLACE_END = PLACE + DATA_SIZE + BSS_SIZE
GUARD     = $A5                 ; what the place and round it is filled with
O_DLEN    = 6 + 2 + 6           ; the data's length in a file

        .segment "ZEROPAGE"

src:    .res 2

        .segment "BSS"

check:  .res 1
left:   .res 2
save_y: .res 1
before: .res 2

        .segment "DATA"                 ; one is changed

plain:  .incbin "placed.o65"
plain_end:
packed: .incbin "placed_p.o65"
packed_end:
sample: .incbin "sample.o65"
sample_end:

        .segment "CODE"

ext_has_kind:
        sec
        rts

.macro EXPECT_A value
        inc     check
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro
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

; Loads a file as a kind, the place filled with GUARD first.
.macro LOAD first, last, kind
        jsr     fill
        lda     #kind
        sta     o65_want
        lda     #<first
        sta     src
        lda     #>first
        sta     src + 1
        lda     #<(last - first)
        sta     left
        lda     #>(last - first)
        sta     left + 1
        lda     #<next_byte
        ldx     #>next_byte
        ldy     #OWNER
        jsr     o65_load
.endmacro

_main:
        jsr     clear_zp
        lda     #0
        sta     check
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0 + 1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1 + 1
        jsr     mem_init
        lda     #1                      ; the master pointers' group first
        ldx     #0
        ldy     #OWNER
        jsr     mem_new_handle
        jsr     mem_dispose_handle
        jsr     mem_largest
        sta     before
        stx     before + 1

        ; Plain, then packed.
        LOAD    plain, plain_end, KIND_PLACED
        jsr     loaded
        lda     packed + 26 + 2 + TAG_KIND
        EXPECT_A KIND_PLACED | KIND_PACKED
        LOAD    packed, packed_end, KIND_PLACED
        jsr     loaded

        ; Asked for as another kind: refused, nothing written.
        LOAD    packed, packed_end, KIND_LIBRARY
        EXPECT_CS
        EXPECT_A O65_WRONG_KIND
        lda     o65_kind
        EXPECT_A KIND_PLACED
        jsr     untouched
        jsr     all_free

        ; Whatever kind it is: its data in a block, not at the place.
        LOAD    packed, packed_end, WANT_ANY
        EXPECT_CC
        lda     o65_data + 1
        and     #$F0
        EXPECT_A >TEST_HEAP
        jsr     untouched
        jsr     o65_give_back
        jsr     all_free

        ; Another kind of file asked for as a placed one: refused.
        LOAD    sample, sample_end, KIND_PLACED
        EXPECT_CS
        EXPECT_A O65_WRONG_KIND
        jsr     untouched
        jsr     all_free

        ; Its data one byte longer than its header says: refused, that
        ; byte not written, the text given back.
        dec     packed + O_DLEN
        LOAD    packed, packed_end, KIND_PLACED
        EXPECT_CS
        EXPECT_A O65_BAD
        lda     PLACE + DATA_SIZE - 1
        EXPECT_A GUARD
        jsr     guards
        jsr     all_free

        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; Checks the file just loaded (C as o65_load gave it), and gives it back:
; its data stays where it is.
; ------------------------------------------------------------------------
loaded:
        EXPECT_CC
        lda     o65_data
        EXPECT_A <PLACE
        lda     o65_data + 1
        EXPECT_A >PLACE

        ; The text in the heap, its two addresses those linked for.
        lda     o65_text + 1
        and     #$F0
        EXPECT_A >TEST_HEAP
        ldy     #5
        lda     (o65_text),y
        EXPECT_A <PLACE
        iny
        lda     (o65_text),y
        EXPECT_A >PLACE
        iny
        lda     (o65_text),y
        EXPECT_A <(PLACE + DATA_SIZE + 1)
        iny
        lda     (o65_text),y
        EXPECT_A >(PLACE + DATA_SIZE + 1)

        ; The address in the data: the name, in the text.
        lda     PLACE
        sta     src
        lda     PLACE + 1
        sta     src + 1
        ldy     #0
        lda     (src),y
        EXPECT_A 'R'
        lda     src + 1
        cmp     o65_text + 1
        clc
        beq     :+
        sec
:       EXPECT_CC

        ; The data's bytes, in both its pages; the bss cleared.
        inc     check
        ldx     #0
@byte:
        lda     PLACE + 2,x
        cmp     bytes,x
        bne     @wrong
        lda     PLACE + 2 + 44,x
        cmp     bytes + 44,x
        bne     @wrong
        inx
        bne     @byte
        ldx     #BSS_SIZE - 1
@bss:
        lda     PLACE + DATA_SIZE,x
        bne     @wrong
        dex
        bpl     @bss
        jsr     guards

        ; Given back: the heap free, the data still there.
        jsr     o65_give_back
        lda     PLACE + 2 + 299
        EXPECT_A <(299 * 7 + 299 / 16)
        jmp     all_free
@wrong:
        jmp     fail

; Fails unless the whole place is as fill left it.
untouched:
        inc     check
        ldx     #0
@byte:
        lda     PLACE,x
        cmp     #GUARD
        bne     changed
        lda     PLACE + 256,x
        cmp     #GUARD
        bne     changed
        inx
        bne     @byte
        ; fall through

; Fails unless the bytes just before and after the place are untouched.
guards:
        inc     check
        ldx     #15
@guard:
        lda     PLACE - 16,x
        cmp     #GUARD
        bne     @wrong
        lda     PLACE_END,x
        cmp     #GUARD
        bne     @wrong
        dex
        bpl     @guard
        rts
@wrong:
changed:
        jmp     fail

; Fails unless nothing of the heap is taken.
all_free:
        jsr     mem_largest
        inc     check
        cmp     before
        bne     @wrong
        cpx     before + 1
        bne     @wrong
        rts
@wrong:
        jmp     fail

; Fills the place, and what is round it, with GUARD.
fill:
        lda     #GUARD
        ldx     #0
@byte:
        sta     PLACE - 256,x
        sta     PLACE,x
        sta     PLACE + 256,x
        inx
        bne     @byte
        rts

; The reading routine: from src, left bytes.
next_byte:
        lda     left
        ora     left + 1
        beq     @none
        sty     save_y
        ldy     #0
        lda     (src),y
        pha
        inc     src
        bne     :+
        inc     src + 1
:       lda     left
        bne     :+
        dec     left + 1
:       dec     left
        pla
        ldy     save_y
        clc
        rts
@none:
        sec
        rts

fail:
        lda     check
        ldx     #0
        jmp     _exit

        .segment "RODATA"

bytes:
        .repeat 300, n
        .byte   <(n * 7 + n / 16)
        .endrepeat
