; Test of the libraries (src/desk/library.s) under sim65: a plain library,
; packed (LIBONE), a widget that needs it (WIDGETONE), a widget needing a
; library there is not (WIDGETBAD), and files that are no library. The
; drive is a stub load_file that loads them from memory with the o65
; loader and counts how often a file is asked for.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../tests/clear_zp library o65 decrunch memory kext zp

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"

        .export _main, load_file, load_segment, ext_has_kind
        .export seg_table, seg_table_hi
        .export column_bit
        .import _exit, clear_zp
        .import lib_find, lib_use, lib_release, lib_users
        .import o65_load
        .importzp o65_want
        .import mem_init, mem_new_block, mem_dispose_block
        .import __HIBSS_RUN__, __HIBSS_SIZE__
        .importzp r0, r1

TEST_HEAP = $8000
TEST_END  = TEST_HEAP + 8192
ALL_ROOM  = 8192 - MP_GROUP_SIZE - 2 * HEADER    ; but the master pointers'

        .segment "RODATA"

; The keyboard's (keyboard.s), not linked here: a bit for each of 8.
column_bit:
        .byte   $01, $02, $04, $08, $10, $20, $40, $80

        .segment "ZEROPAGE"

src:    .res 2                  ; the reading routine's place in the file
p:      .res 2                  ; a name in the stub's table

        .segment "BSS"

check:  .res 1
left:   .res 2                  ; the bytes the reading routine still gives
loads:  .res 1                  ; the files load_file was asked for
save_y: .res 1
before: .res 1                  ; loads, earlier

        .segment "RODATA"

libone:     .incbin "libone_p.o65"
libone_end:
widgetone:  .incbin "widgetone.o65"
widgetone_end:
widgetbad:  .incbin "widgetbad.o65"
widgetbad_end:
sample:     .incbin "sample.o65"
sample_end:

; The stub drive's files: each name's address, the file's start and end.
files:      .word   libone_name, libone, libone_end
            .word   widgetone_name, widgetone, widgetone_end
            .word   widgetbad_name, widgetbad, widgetbad_end
            .word   sample_name, sample, sample_end
FILES = (* - files) / 6

libone_name:    .byte "LIBONE", 0
widgetone_name: .byte "WIDGETONE", 0
widgetbad_name: .byte "WIDGETBAD", 0
sample_name:    .byte "SAMPLE", 0
nosuch_name:    .byte "NOSUCH", 0

        .segment "DATA"

; Calls the routine whose address is written into it.
call:   jmp     $0000

        .segment "CODE"

; The extensions there are none of here (ext.s), nor segments (file.s).
load_segment:
ext_has_kind:
        sec
        rts
seg_table:
        .res    1
seg_table_hi:
        .res    1

; Fails unless A is the value.
.macro EXPECT_A value
        inc     check
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless A (low) and X (high) are the value.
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

; Calls lib_use (or another) with a name.
.macro WITH routine, name
        lda     #<name
        ldx     #>name
        jsr     routine
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0 (X = 0)
; ------------------------------------------------------------------------
_main:
        jsr     clear_zp
        ; HIBSS cleared, as the system does at start (sim65's crt0 clears
        ; only BSS): the libraries' slots empty.
        .assert __HIBSS_SIZE__ < 256, error, "HIBSS too large to clear so"
        lda     #0
        ldx     #<__HIBSS_SIZE__
@clear:
        sta     __HIBSS_RUN__ - 1,x
        dex
        bne     @clear
        sta     check
        sta     loads
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1 + 1
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0 + 1
        jsr     mem_init

        jsr     plain_checks
        jsr     widget_checks
        jsr     refusal_checks
        jsr     purge_checks
        jsr     users_checks
        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; The plain library, packed: read once, no class tables, its entry works.
; ------------------------------------------------------------------------
plain_checks:
        ; 1-4: taken into use: read, with no classes; its entry gives
        ; $4C1B.
        WITH    lib_use, libone_name
        EXPECT_CC
        jsr     entry_call
        EXPECT_AX $4C1B
        lda     r1
        ora     r1 + 1
        EXPECT_A 0
        lda     loads
        EXPECT_A 1

        ; 5: found, being in use.
        WITH    lib_find, libone_name
        EXPECT_CC
        rts

; ------------------------------------------------------------------------
; The widget that needs LIBONE: LIBONE, in use, is not read again; given
; back, both stay in memory and are taken again without reading.
; ------------------------------------------------------------------------
widget_checks:
        ; 6-9: taken into use, with its class tables; one file more read.
        WITH    lib_use, widgetone_name
        EXPECT_CC
        jsr     entry_call
        EXPECT_AX $5A17
        lda     r1 + 1
        inc     check
        bne     :+
        jmp     fail
:       lda     loads
        EXPECT_A 2

        ; 10-12: both given back (LIBONE twice: once by the widget), then
        ; taken again: still in memory, nothing read.
        WITH    lib_release, widgetone_name
        WITH    lib_release, libone_name
        WITH    lib_use, widgetone_name
        EXPECT_CC
        jsr     entry_call
        EXPECT_AX $5A17
        lda     loads
        EXPECT_A 2
        rts

; ------------------------------------------------------------------------
; What is no library, or cannot be had.
; ------------------------------------------------------------------------
refusal_checks:
        ; 13-14: a widget needing a library there is not: refused, after
        ; it and the missing one were asked for.
        WITH    lib_use, widgetbad_name
        EXPECT_CS
        lda     loads
        EXPECT_A 4

        ; 15-16: an application is no library.
        WITH    lib_use, sample_name
        EXPECT_CS
        lda     loads
        EXPECT_A 5

        ; 17: a file there is not.
        WITH    lib_use, nosuch_name
        EXPECT_CS

        ; 18: WIDGETONE (in use) still found after all that.
        WITH    lib_find, widgetone_name
        EXPECT_CC
        rts

; ------------------------------------------------------------------------
; Libraries given back leave nothing behind when the room is needed, their
; data included, and are read again when asked for.
; ------------------------------------------------------------------------
purge_checks:
        ; 19: in use, LIBONE and WIDGETONE keep their room.
        lda     #<ALL_ROOM
        ldx     #>ALL_ROOM
        ldy     #OWNER_MAIN
        jsr     mem_new_block
        EXPECT_CS

        ; 20: given back, all the heap can be had.
        WITH    lib_release, widgetone_name
        lda     #<ALL_ROOM
        ldx     #>ALL_ROOM
        ldy     #OWNER_MAIN
        jsr     mem_new_block
        EXPECT_CC
        jsr     mem_dispose_block

        ; 21-25: both are gone, and read again, 2 files more.
        WITH    lib_find, libone_name
        EXPECT_CS
        lda     loads
        sta     before
        WITH    lib_use, widgetone_name
        EXPECT_CC
        jsr     entry_call
        EXPECT_AX $5A17
        lda     loads
        sec
        sbc     before
        EXPECT_A 2
        WITH    lib_find, libone_name
        EXPECT_CC
        rts

; ------------------------------------------------------------------------
; How many users a library has (after purge_checks: WIDGETONE in use, and
; LIBONE for it): the widgets needing it count, reading it does not.
; ------------------------------------------------------------------------
users_checks:
        WITH    lib_users, widgetone_name
        EXPECT_CC
        EXPECT_A 1
        WITH    lib_use, libone_name
        WITH    lib_users, libone_name
        EXPECT_A 2
        WITH    lib_release, widgetone_name
        WITH    lib_users, libone_name
        EXPECT_A 1
        WITH    lib_users, widgetone_name
        EXPECT_CC                       ; still in memory
        EXPECT_A 0
        WITH    lib_users, nosuch_name
        EXPECT_CS
        rts

; ------------------------------------------------------------------------
; Calls entry 0 of the entry table at A/X.
;
; @return  what it gives
; ------------------------------------------------------------------------
entry_call:
        sta     call + 1
        stx     call + 2
        jmp     call

; ------------------------------------------------------------------------
; The stub of file.s's load_file: loads the file of the name from the
; table, if there is one, as the kind asked for; counts each call.
;
; @param r1  its name
; @param A   the kind it must be
; @param Y   the owner of its memory
; @return C  set when it could not be read
; ------------------------------------------------------------------------
load_file:
        sta     o65_want
        sty     save_y
        inc     loads
        jsr     find_file
        bcs     @done
        lda     #<next_byte
        ldx     #>next_byte
        ldy     save_y
        jsr     o65_load
@done:
        lda     #WANT_ANY               ; keeps C
        sta     o65_want
        rts

; ------------------------------------------------------------------------
; Points src and left at the file named at r1, from the table.
;
; @return C  set when there is none
; ------------------------------------------------------------------------
find_file:
        ldx     #0
@file:
        lda     files,x
        sta     p
        lda     files + 1,x
        sta     p + 1
        ldy     #0
@char:
        lda     (r1),y
        cmp     (p),y
        bne     @next
        iny
        cmp     #0
        bne     @char

        ; Found: from its start to its end.
        lda     files + 2,x
        sta     src
        lda     files + 3,x
        sta     src + 1
        lda     files + 4,x
        sec
        sbc     src
        sta     left
        lda     files + 5,x
        sbc     src + 1
        sta     left + 1
        clc
        rts
@next:
        txa
        clc
        adc     #6
        tax
        cpx     #FILES * 6
        bcc     @file
        rts

; ------------------------------------------------------------------------
; The reading routine: the next byte of the file held at src.
;
; @return A  the byte; C set at the end. Keeps X and Y.
; ------------------------------------------------------------------------
next_byte:
        lda     left
        ora     left + 1
        beq     @end
        lda     left
        bne     @low
        dec     left + 1
@low:
        dec     left
        sty     save_y
        ldy     #0
        lda     (src),y
        ldy     save_y
        inc     src
        bne     @done
        inc     src + 1
@done:
        clc
        rts
@end:
        sec
        rts

; ------------------------------------------------------------------------
; Ends with the number of the check that failed.
; ------------------------------------------------------------------------
fail:
        lda     check
        ldx     #0
        jmp     _exit
