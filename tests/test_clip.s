; Unit test of the desktop's clipboard (src/desk/clip.s) under sim65, over
; the real allocator (src/kernel/memory.s) and the memory KEXT
; (ext/reu.s) with a stand-in for the REU as test_swap's: 6 units of
; plain memory at FAKE, 5 of them free.
;
; First without the KEXT, in the RAM under the I/O chips (the simulator
; has no chips over it), then with it: a new one replaces the old one
; only when it is done; its header, the program's name in it; too large,
; and no room; one never done, and one left open, let go. With the KEXT:
; nothing of it in the heap between a copy and a paste, the units it
; takes and gives back, no room to come back, the REU full, and the
; application it came from ending.
;
; The active application is a stand-in.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: clip under shared memory kext ../ext/reu zp

        .include "memory.inc"
        .include "tag.inc"
        .include "xmem.inc"
        .include "app.inc"
        .include "clipboard.inc"
        .include "under.inc"

        .export _main, active_owner, slot_name_to_r1, nmi_hold, nmi_free
        .import _exit
        .import units, init_table, dma, entries
        .import mem_init, mem_new_block, mem_dispose_owner, mem_largest
        .import mem_owner_of, kext_take
        .import clip_start, clip_new, clip_done, clip_open, clip_close
        .import clip_forget, clip_type
        .importzp r0, r1, r2, r3

x_size          = entries + 3 * XM_SIZE
x_alloc         = entries + 3 * XM_ALLOC
x_free          = entries + 3 * XM_FREE

FAKE            = $6000         ; the stand-in's memory
FAKE_UNITS      = 6
FREE_UNITS      = FAKE_UNITS - 1 ; less the one with the memory KEXT's tables
TEST_HEAP       = $3400
TEST_END        = $5C00
OWNER           = 20            ; whoever fills the heap or the REU
APP             = OWNER_FIRST_APP + 1 ; the active application
LARGEST         = UNDER_CLIP_SIZE - 1 - CL_DATA ; the most data that fits there

REU_C64         = $DF02
REU_REU         = $DF04
REU_LENGTH      = $DF07
REU_CONTROL     = $DF0A

        .segment "ZEROPAGE"

from:   .res 2                  ; the stand-in's pointers
to:     .res 2
ptr:    .res 2                  ; the clipboard's header, or its data

        .segment "DATA"

active: .byte APP               ; active_owner's
name_at: .word short_name       ; slot_name_to_r1's

        .segment "BSS"

check:  .res 1                  ; the number of the check running
left:   .res 2                  ; the stand-in's bytes to go
stash:  .res 1                  ; not 0: the C64 to the REU
count:  .res 2                  ; fill's and same's bytes to go
seed:   .res 1                  ; what they start with
room:   .res 2                  ; the heap's largest block, with no clipboard
taken:  .res 2                  ; the units taken to fill the REU

        .segment "RODATA"

short_name: .byte "CALC64", 0
long_name:  .byte "ABCDEFGHIJKLMNOPQRS", 0

        .segment "CODE"

; Fails unless A (low) and X (high) are the 16-bit value.
.macro EXPECT_AX value
        inc     check
        cmp     #<(value)
        beq     :+
        jmp     fail
:       cpx     #>(value)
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
.macro EXPECT_TYPE value
        lda     clip_type
        ldx     #0
        EXPECT_AX value
.endmacro

; Fails unless the header at ptr has the 16-bit value in a field.
.macro EXPECT_FIELD field, value
        ldy     #field + 1
        lda     (ptr),y
        tax
        dey
        lda     (ptr),y
        EXPECT_AX value
.endmacro

; Fails unless the heap's largest block is as with no clipboard, or
; (USED) is not.
.macro EXPECT_ROOM
        inc     check
        jsr     room_same
        beq     :+
        jmp     fail
:
.endmacro
.macro EXPECT_USED
        inc     check
        jsr     room_same
        bne     :+
        jmp     fail
:
.endmacro
.macro EXPECT_UNITS value
        jsr     x_size
        EXPECT_AX value
.endmacro

; A new clipboard: ptr its header; C as given.
.macro NEW text, own
        lda     #<(own)
        sta     r0
        lda     #>(own)
        sta     r0 + 1
        lda     #<(text)
        ldx     #>(text)
        ldy     #CLIP_TEXT
        jsr     clip_new
        sta     ptr
        stx     ptr + 1
.endmacro

; Fills, or checks, so many bytes after the header at ptr.
.macro BYTES routine, bytes, first
        lda     #<(bytes)
        sta     count
        lda     #>(bytes)
        sta     count + 1
        lda     #first
        jsr     routine
.endmacro

; Copies: a new one filled and done.
.macro COPY text, own, first
        NEW     text, own
        EXPECT_CC
        BYTES   fill, (text) + (own), first
        jsr     clip_done
.endmacro

; Opens it, and fails unless it is what COPY put in; it stays open.
.macro PASTE text, own, first
        jsr     clip_open
        sta     ptr
        stx     ptr + 1
        EXPECT_CC
        EXPECT_FIELD CL_LENGTH, text
        EXPECT_FIELD CL_OWN, own
        inc     check
        BYTES   same, (text) + (own), first
.endmacro

; Fails unless the block at ptr is locked (or, 0, is not).
.macro EXPECT_LOCKED value
        jsr     lock_of
        EXPECT_AX value
.endmacro

_main:
        lda     #0
        sta     check
        lda     #$20                    ; JSR
        sta     dma
        lda     #<fake_dma
        sta     dma + 1
        lda     #>fake_dma
        sta     dma + 2
        lda     #FAKE_UNITS
        sta     units
        lda     #0
        sta     units + 1
        jsr     init_table
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0 + 1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1 + 1
        jsr     mem_init
        lda     #$55                    ; whatever was there
        sta     clip_type
        jsr     clip_start

        ; 1-3: empty; done and closed without anything, nothing happens.
        EXPECT_TYPE CLIP_NONE
        jsr     clip_open
        EXPECT_CS
        jsr     clip_done
        jsr     clip_close
        jsr     clip_forget
        EXPECT_TYPE CLIP_NONE

        ; The first handle takes a group of master pointers, which stays.
        NEW     1, 0
        jsr     clip_forget
        jsr     mem_largest
        sta     room
        stx     room + 1

        jsr     common

        ; Nothing of it is in the heap but while it is open.
        COPY    100, 0, 1
        EXPECT_ROOM
        PASTE   100, 0, 1
        EXPECT_USED
        EXPECT_LOCKED BF_LOCKED
        PASTE   100, 0, 1               ; open already: the same one
        jsr     clip_forget             ; left open: let go, and kept
        EXPECT_ROOM
        EXPECT_TYPE CLIP_TEXT

        ; The largest that fits there, with nothing written round it; no
        ; room to come back: it is kept, and opens once there is.
        lda     #$A7
        sta     UNDER_CLIP - 1
        sta     UNDER_CLIP + UNDER_CLIP_SIZE
        COPY    LARGEST - 200, 200, 21
        EXPECT_ROOM
        ldx     #0
        lda     UNDER_CLIP - 1
        EXPECT_AX $A7
        ldx     #0
        lda     UNDER_CLIP + UNDER_CLIP_SIZE
        EXPECT_AX $A7
        jsr     fill_heap
        jsr     clip_open
        EXPECT_CS
        EXPECT_TYPE CLIP_TEXT
        ldy     #OWNER
        jsr     mem_dispose_owner
        PASTE   LARGEST - 200, 200, 21
        jsr     clip_close
        EXPECT_ROOM

        ; A byte more stays in the heap between, unlocked: it may move.
        COPY    LARGEST + 1, 0, 23
        EXPECT_LOCKED 0
        EXPECT_USED
        PASTE   LARGEST + 1, 0, 23
        EXPECT_LOCKED BF_LOCKED
        jsr     clip_forget
        EXPECT_LOCKED 0
        PASTE   LARGEST + 1, 0, 23
        COPY    30, 0, 25               ; and a small one goes out again
        EXPECT_ROOM
        PASTE   30, 0, 25
        jsr     clip_close
        NEW     1, 0
        jsr     clip_done

        ; A KEXT with an older order of entries is not used.
        lda     #<entries
        ldx     #>entries
        ldy     #KIND_MEMORY
        jsr     kext_take
        dec     entries - 1
        jsr     clip_start
        inc     entries - 1
        COPY    100, 0, 3
        EXPECT_UNITS FREE_UNITS
        EXPECT_ROOM

        ; With the KEXT.
        jsr     clip_start
        jsr     common

        ; Nothing of it is in the heap but while it is open.
        COPY    1000, 24, 5
        EXPECT_ROOM
        EXPECT_UNITS FREE_UNITS - 1
        PASTE   1000, 24, 5
        EXPECT_USED
        EXPECT_LOCKED BF_LOCKED
        PASTE   1000, 24, 5             ; open already: the same one
        jsr     clip_close
        EXPECT_ROOM
        PASTE   1000, 24, 5             ; and again
        jsr     clip_forget             ; left open
        EXPECT_ROOM
        EXPECT_TYPE CLIP_TEXT

        ; Its units: the last one full, then a byte more.
        COPY    XM_UNIT - CL_DATA, 0, 7
        EXPECT_UNITS FREE_UNITS - 1
        COPY    XM_UNIT - CL_DATA, 1, 9
        EXPECT_UNITS FREE_UNITS - 2
        PASTE   XM_UNIT - CL_DATA, 1, 9
        jsr     clip_close

        ; The application it came from ends: it stays.
        ldy     #APP
        jsr     mem_dispose_owner
        EXPECT_UNITS FREE_UNITS - 2
        PASTE   XM_UNIT - CL_DATA, 1, 9
        jsr     clip_close

        ; No room to come back: it is kept, and opens once there is.
        jsr     fill_heap
        jsr     clip_open
        EXPECT_CS
        EXPECT_TYPE CLIP_TEXT
        ldy     #OWNER
        jsr     mem_dispose_owner
        PASTE   XM_UNIT - CL_DATA, 1, 9
        jsr     clip_close

        ; Replaced while it is open.
        PASTE   XM_UNIT - CL_DATA, 1, 9
        COPY    10, 0, 11
        EXPECT_ROOM
        EXPECT_UNITS FREE_UNITS - 1

        ; The REU full but for the unit it had, and that too small: it
        ; stays in the heap; the next goes out again.
        lda     #FREE_UNITS - 1
        ldx     #0
        ldy     #OWNER
        jsr     x_alloc
        sta     taken
        stx     taken + 1
        COPY    XM_UNIT, 0, 13
        EXPECT_UNITS 1
        EXPECT_USED
        EXPECT_TYPE CLIP_TEXT
        PASTE   XM_UNIT, 0, 13
        jsr     clip_close
        EXPECT_LOCKED 0
        PASTE   XM_UNIT, 0, 13
        jsr     clip_close
        lda     taken
        ldx     taken + 1
        jsr     x_free
        COPY    XM_UNIT, 0, 15
        EXPECT_ROOM
        EXPECT_UNITS FREE_UNITS - 2
        PASTE   XM_UNIT, 0, 15
        jsr     clip_close
        EXPECT_ROOM

        lda     #0
        tax
        jmp     _exit

; ------------------------------------------------------------------------
; What holds with the KEXT and without: the header, the old one kept until
; the new one is done, what has no room.
; ------------------------------------------------------------------------
common:
        ; The header, and the type only once it is done.
        lda     clip_type
        ldx     #0
        EXPECT_AX CLIP_NONE
        NEW     300, 40
        EXPECT_CC
        EXPECT_FIELD CL_LENGTH, 300
        EXPECT_FIELD CL_OWN, 40
        EXPECT_LOCKED BF_LOCKED
        ldy     #CL_TYPE
        lda     (ptr),y
        ldx     #0
        EXPECT_AX CLIP_TEXT
        lda     ptr
        ldx     ptr + 1
        jsr     mem_owner_of
        ldx     #0
        EXPECT_AX OWNER_MAIN
        EXPECT_TYPE CLIP_NONE
        ldx     #6                      ; the name and its 0
        ldy     #CL_FROM + 6
@short:
        inc     check
        lda     (ptr),y
        cmp     short_name,x
        beq     :+
        jmp     fail
:       dey
        dex
        bpl     @short
        BYTES   fill, 340, 17
        jsr     clip_done
        EXPECT_TYPE CLIP_TEXT
        PASTE   300, 40, 17
        jsr     clip_close

        ; A new one, not done yet, then let go: the old one all the time.
        NEW     500, 0
        BYTES   fill, 500, 50
        PASTE   300, 40, 17
        jsr     clip_close
        jsr     clip_forget
        PASTE   300, 40, 17
        jsr     clip_close
        jsr     clip_done               ; there is no new one
        PASTE   300, 40, 17
        jsr     clip_close

        ; Asked for twice, only the second one counts.
        NEW     500, 0
        COPY    20, 0, 19
        PASTE   20, 0, 19
        jsr     clip_close

        ; No room, and sizes past any heap: the old one stays.
        NEW     $27E0, 0
        EXPECT_CS
        NEW     $C7F0, 0
        EXPECT_CS
        NEW     $FFFF, 1
        EXPECT_CS
        NEW     $FFF0, 0
        EXPECT_CS
        jsr     clip_done
        PASTE   20, 0, 19
        jsr     clip_close

        ; An empty text; a name as long as the field; no application.
        lda     #<long_name
        sta     name_at
        lda     #>long_name
        sta     name_at + 1
        COPY    0, 0, 0
        PASTE   0, 0, 0
        ldy     #CL_DATA - 2
        lda     (ptr),y
        ldx     #0
        EXPECT_AX 'P'
        ldy     #CL_DATA - 1
        lda     (ptr),y
        ldx     #0
        EXPECT_AX 0
        jsr     clip_close
        lda     #<short_name
        sta     name_at
        lda     #>short_name
        sta     name_at + 1
        lda     #0
        sta     active
        NEW     1, 0
        ldy     #CL_FROM
        lda     (ptr),y
        ldx     #0
        EXPECT_AX 0
        lda     #APP
        sta     active
        jmp     clip_forget

; ------------------------------------------------------------------------
; Fills count bytes after the header at ptr with numbers from A on, the
; next page's one further, and checks them (same).
; ------------------------------------------------------------------------
fill:
        sta     seed
        jsr     to_data
@byte:
        jsr     more
        beq     @done
        lda     seed
        sta     (ptr),y
        jsr     next
        jmp     @byte
@done:
        jmp     to_header
same:
        sta     seed
        jsr     to_data
@byte:
        jsr     more
        beq     @done
        lda     (ptr),y
        cmp     seed
        beq     :+
        jmp     fail
:       jsr     next
        jmp     @byte
@done:
        ; fall through

to_header:                              ; ptr the header again
        lda     clip_at
        sta     ptr
        lda     clip_at + 1
        sta     ptr + 1
        rts

        .segment "BSS"
clip_at: .res 2
        .segment "CODE"

to_data:
        lda     ptr
        sta     clip_at
        clc
        adc     #CL_DATA
        sta     ptr
        lda     ptr + 1
        sta     clip_at + 1
        adc     #0
        sta     ptr + 1
        ldy     #0
        rts
more:
        lda     count
        ora     count + 1
        rts
next:
        inc     seed
        iny
        bne     @count
        inc     ptr + 1
        inc     seed
@count:
        lda     count
        bne     :+
        dec     count + 1
:       dec     count
        rts

; ------------------------------------------------------------------------
; Compares the heap's largest block with room.
;
; @return Z  set when it is the same
; ------------------------------------------------------------------------
room_same:
        jsr     mem_largest
        cmp     room
        bne     @done
        cpx     room + 1
@done:
        rts

; ------------------------------------------------------------------------
; Takes the heap's largest block, so that nothing large fits.
; ------------------------------------------------------------------------
fill_heap:
        jsr     mem_largest
        ldy     #OWNER
        jmp     mem_new_block

; ------------------------------------------------------------------------
; Gives the BF_LOCKED bit of the block whose data is at ptr (X 0).
; ------------------------------------------------------------------------
lock_of:
        lda     ptr
        sec
        sbc     #HEADER - H_FLAGS
        sta     from
        lda     ptr + 1
        sbc     #0
        sta     from + 1
        ldy     #0
        lda     (from),y
        and     #BF_LOCKED
        ldx     #0
        rts

; ------------------------------------------------------------------------
; The stand-ins for app.s and irq.s.
; ------------------------------------------------------------------------
nmi_hold:
nmi_free:
        rts
active_owner:
        lda     active
        rts
slot_name_to_r1:
        cpx     #APP - OWNER_FIRST_APP
        beq     :+
        jmp     fail
:       lda     name_at
        sta     r1
        lda     name_at + 1
        sta     r1 + 1
        rts

; ------------------------------------------------------------------------
; The stand-in's copy, as test_reu's: the REU registers' bytes moved one
; at a time between the C64 address and FAKE plus the REU address.
;
; @param A  the command (bit 0: fetch)
; ------------------------------------------------------------------------
fake_dma:
        and     #1
        eor     #1
        sta     stash
        lda     REU_REU + 2
        beq     :+
        jmp     fail                    ; past the stand-in
:       lda     REU_LENGTH
        sta     left
        lda     REU_LENGTH + 1
        sta     left + 1
        ldy     #0
@byte:
        lda     REU_C64
        sta     from
        lda     REU_C64 + 1
        sta     from + 1
        lda     REU_REU
        sta     to
        lda     REU_REU + 1
        clc
        adc     #>FAKE
        sta     to + 1
        lda     stash
        beq     @fetch
        lda     (from),y
        sta     (to),y
        jmp     @moved
@fetch:
        lda     (to),y
        sta     (from),y
@moved:
        bit     REU_CONTROL
        bmi     @reu                    ; the C64 address stays
        inc     REU_C64
        bne     @reu
        inc     REU_C64 + 1
@reu:
        inc     REU_REU
        bne     @count
        inc     REU_REU + 1
@count:
        lda     left
        bne     :+
        dec     left + 1
:       dec     left
        lda     left
        ora     left + 1
        bne     @byte
        lda     #1
        sta     REU_LENGTH
        lda     #0
        sta     REU_LENGTH + 1
        rts

fail:
        lda     check
        ldx     #0
        jmp     _exit
