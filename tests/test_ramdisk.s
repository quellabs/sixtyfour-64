; Unit test of the RAM disk (ext/ramdisk.s) over the memory KEXT
; (ext/reu.s), run under sim65 with a stand-in for the REU as test_reu's:
; 7 units of plain memory at FAKE. The kernel's kext_find, io_reply and
; device_take are stand-ins at their jump table entries: the first gives
; REU's entries, the second counts replies, the third takes the device
; asked for if it is 16.
;
; Requests go to the RAM disk as the system would hand them over: a file
; written and read back, the listing, the command channel's scratch,
; rename and copy and the status they leave, a full disk, and the units
; given back once its files are gone; then files of the kernel's (RQ_FILE:
; a file block), which are refused before they are begun when the disk
; has no room for what they take.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../ext/reu ../ext/ramdisk zp

        .include "sixtyfour.inc"
        .include "request.inc"
        .include "xmem.inc"

        .export _main
        .import _exit
        .import units, init_table, dma, entries
        .import ramdisk_start, ramdisk_request
        .import __BSS_RUN__, __BSS_SIZE__

x_size          = entries + 3 * XM_SIZE

FAKE            = $4800         ; the stand-in's memory, above the test's
                                ; own and below the stack
FAKE_UNITS      = 7
FREE_AT_START   = FAKE_UNITS - 2 ; less the memory KEXT's table and the map
SIZE            = 600           ; the test file's bytes
PAGES_FREE      = (FREE_AT_START - 1) * 16 + 15 ; with no file: all but the
                                ; directory's page

        .assert __BSS_RUN__ + __BSS_SIZE__ <= FAKE, lderror, "the test has grown into the stand-in's memory"
        .assert FAKE + FAKE_UNITS * $1000 <= $C400 - $0800, error, "the stand-in's memory reaches the stack"

REU_C64         = $DF02
REU_REU         = $DF04
REU_LENGTH      = $DF07
REU_CONTROL     = $DF0A

        .segment "ZEROPAGE"

from:   .res 2                  ; the stand-in's pointers
to:     .res 2
ptr:    .res 2

        .segment "BSS"

check:  .res 1                  ; the number of the check running
replies: .res 1                 ; io_reply's count
taken:  .res 1                  ; the device device_take was given
left:   .res 2                  ; the stand-in's bytes to go
stash:  .res 1                  ; not 0: the C64 to the REU
rq:     .res RQ_SIZE            ; the request
fb:     .res FL_SIZE            ; a file block of the kernel's, as far as
                                ; the RAM disk looks at it
source: .res SIZE               ; the file's bytes
back:   .res 1024               ; what is read
listing: .res 2048

        .segment "RODATA"

name_w:     .byte "TEST,S,W"
name_r:     .byte "TEST,S,R"
copy_cmd:   .byte "C0:COPY=TEST"
copy_r:     .byte "COPY,S,R"
rename_cmd: .byte "R:NEW=COPY"
new_r:      .byte "NEW,S,R"
scratch_t:  .byte "S:TEST", 13
scratch_n:  .byte "S0:NEW"
big_w:      .byte "BIG,P,W"
big_s:      .byte "S:BIG"
replace_w:  .byte "@0:NEW,S,W"
dollar:     .byte "$"
quoted:     .byte '"', "TEST", '"'
st_ok:      .byte "00, OK,00,00", 13
st_exists:  .byte "63,FILE EXISTS,00,00", 13
st_missing: .byte "62,FILE NOT FOUND,00,00", 13
st_gone:    .byte "01, FILES SCRATCHED,01,00", 13
st_full:    .byte "72,DISK FULL,00,00", 13
st_end:
big_r:      .byte "BIG,P,R"
big_r_end:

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

; Sends a request: the command, the unit, the data and their length.
.macro SEND command, unit, data, length
        lda     #command
        ldx     #unit
        jsr     set_rq
        lda     #<(data)
        ldx     #>(data)
        ldy     #<(length)
        jsr     set_data
        lda     #>(length)
        sta     rq + RQ_LENGTH + 1
        jsr     send
.endmacro

; Opens or sends a text: its length from its label to the next's.
.macro OPEN unit, text, text_end
        SEND    IO_OPEN, unit, text, text_end - text
.endmacro
.macro COMMAND text, text_end
        SEND    IO_WRITE, 15, text, text_end - text
.endmacro

; Fails unless the status is the text (its length to the next label).
.macro EXPECT_STATUS text, text_end
        SEND    IO_READ, 15, back, 40
        lda     rq + RQ_ACTUAL
        ldx     rq + RQ_ACTUAL + 1
        EXPECT_AX text_end - text
        ldx     #text_end - text - 1
:       lda     back,x
        cmp     text,x
        beq     :+
        jmp     fail
:       dex
        bpl     :--
.endmacro

; Fails unless the request did as many bytes, with the error.
.macro EXPECT_DONE actual, err
        lda     rq + RQ_ACTUAL
        ldx     rq + RQ_ACTUAL + 1
        EXPECT_AX actual
        lda     rq + RQ_ERROR
        ldx     #0
        EXPECT_AX err
.endmacro

.macro EXPECT_FREE units
        jsr     x_size
        EXPECT_AX units
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        sta     replies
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
        lda     #$4C                    ; the kernel's entries
        sta     kext_find
        sta     io_reply
        sta     device_take
        lda     #<fake_take
        sta     device_take + 1
        lda     #>fake_take
        sta     device_take + 2
        lda     #<fake_find
        sta     kext_find + 1
        lda     #>fake_find
        sta     kext_find + 2
        lda     #<fake_reply
        sta     io_reply + 1
        lda     #>fake_reply
        sta     io_reply + 2
        ldx     #0                      ; the file's bytes
@fill:
        txa
        eor     #$A5
        sta     source,x
        sta     source + SIZE - 256,x
        inx
        bne     @fill

        ; Started: device 16 taken; the map takes a unit.
        jsr     ramdisk_start
        lda     #0
        rol
        ldx     taken
        EXPECT_AX 16 * 256
        EXPECT_FREE FREE_AT_START

        ; The status at first; a request replied to.
        EXPECT_STATUS st_ok, st_exists
        lda     replies
        ldx     #0
        EXPECT_AX 1

        ; A file written in two pieces (across pages), closed; it
        ; took a unit.
        OPEN    2, name_w, name_r
        SEND    IO_WRITE, 2, source, 100
        EXPECT_DONE 100, IO_OK
        SEND    IO_WRITE, 2, source + 100, SIZE - 100
        SEND    IO_CLOSE, 2, 0, 0
        EXPECT_FREE FREE_AT_START - 1

        ; Read back, more asked than it has: all of it, IO_END.
        OPEN    3, name_r, copy_cmd
        EXPECT_STATUS st_ok, st_exists
        SEND    IO_READ, 3, back, 1000
        EXPECT_DONE SIZE, IO_END
        jsr     same_bytes
        SEND    IO_CLOSE, 3, 0, 0

        ; In pieces: 256, then the rest, the end with its last.
        OPEN    3, name_r, copy_cmd
        SEND    IO_READ, 3, back, 256
        EXPECT_DONE 256, IO_OK
        SEND    IO_READ, 3, back + 256, SIZE - 256
        lda     rq + RQ_ERROR
        ldx     #0
        EXPECT_AX IO_END
        jsr     same_bytes
        SEND    IO_CLOSE, 3, 0, 0

        ; From a place, or a block on: refused. A close asking for places
        ; gets none, and closes.
        OPEN    3 | UNIT_FAST | UNIT_PLACE, name_r, copy_cmd
        EXPECT_DONE 0, IO_BAD_COMMAND
        OPEN    3 | UNIT_FAST | UNIT_AT, name_r, copy_cmd
        EXPECT_DONE 0, IO_BAD_COMMAND
        OPEN    3 | UNIT_FAST, name_r, copy_cmd
        lda     #$FF
        sta     rq + RQ_PLACE
        sta     rq + RQ_PLACE + 3
        SEND    IO_CLOSE, 3 | UNIT_PLACE, 0, 0
        EXPECT_DONE 0, IO_OK
        lda     rq + RQ_PLACE
        ldx     rq + RQ_PLACE + 3
        EXPECT_AX 0

        ; Written again without "@": it exists.
        OPEN    2, name_w, name_r
        EXPECT_STATUS st_exists, st_missing

        ; The listing: the file's line, its 3 pages.
        OPEN    0, dollar, quoted
        SEND    IO_READ, 0, listing, 2048
        lda     rq + RQ_ERROR
        ldx     #0
        EXPECT_AX IO_END
        jsr     find_line
        EXPECT_AX 3
        jsr     line_type               ; written ",S": SEQ
        EXPECT_AX 'S' + 'E' * 256
        SEND    IO_CLOSE, 0, 0, 0

        ; Copied, then the copy read.
        COMMAND copy_cmd, copy_r
        EXPECT_STATUS st_ok, st_exists
        OPEN    3, copy_r, rename_cmd
        SEND    IO_READ, 3, back, 1000
        EXPECT_DONE SIZE, IO_END
        jsr     same_bytes
        SEND    IO_CLOSE, 3, 0, 0

        ; Renamed: the old name gone, the new one read.
        COMMAND rename_cmd, new_r
        EXPECT_STATUS st_ok, st_exists
        OPEN    3, copy_r, rename_cmd
        EXPECT_STATUS st_missing, st_gone
        SEND    IO_CLOSE, 3, 0, 0

        ; Replaced with "@0:", 100 bytes, read back.
        OPEN    2, replace_w, dollar
        SEND    IO_WRITE, 2, source, 100
        SEND    IO_CLOSE, 2, 0, 0
        OPEN    3, new_r, scratch_t
        SEND    IO_READ, 3, back, 1000
        EXPECT_DONE 100, IO_END
        SEND    IO_CLOSE, 3, 0, 0

        ; Both scratched; the units back but the directory's.
        COMMAND scratch_t, scratch_n
        EXPECT_STATUS st_gone, st_full
        COMMAND scratch_n, big_w
        EXPECT_FREE FREE_AT_START - 1

        ; Written past the disk's end: as much as fits (every
        ; free unit, and the directory's unit's other 15 pages), and it
        ; says so; scratched, all back.
        OPEN    1, big_w, big_s
        jsr     write_big
        lda     rq + RQ_ACTUAL
        ldx     rq + RQ_ACTUAL + 1
        EXPECT_AX ((FREE_AT_START - 1) * 16 + 15) * 256
        SEND    IO_CLOSE, 1, 0, 0
        EXPECT_STATUS st_full, st_end
        COMMAND big_s, replace_w
        EXPECT_FREE FREE_AT_START - 1

        ; A file of the kernel's: its file block comes with the open.
        ; Written whole, its length is what it takes: as many pages as
        ; are free fit, and it is begun.
        lda     #<fb
        sta     rq + RQ_FILE
        lda     #>fb
        sta     rq + RQ_FILE + 1
        lda     #<(PAGES_FREE * 256)
        sta     fb + RQ_LENGTH
        lda     #>(PAGES_FREE * 256)
        sta     fb + RQ_LENGTH + 1
        OPEN    14, big_w, big_s
        EXPECT_DONE 0, IO_OK
        SEND    IO_CLOSE, 14, 0, 0
        OPEN    3, big_r, big_r_end     ; there (a file read is not looked at)
        EXPECT_DONE 0, IO_OK
        EXPECT_STATUS st_ok, st_exists
        SEND    IO_CLOSE, 3, 0, 0
        COMMAND big_s, replace_w

        ; A byte more is a page more: refused, and no file made.
        inc     fb + RQ_LENGTH
        OPEN    14, big_w, big_s
        EXPECT_DONE 0, IO_FULL
        OPEN    3, big_r, big_r_end
        EXPECT_STATUS st_missing, st_gone
        SEND    IO_CLOSE, 3, 0, 0
        EXPECT_FREE FREE_AT_START - 1

        ; In parts, its program says what it takes, in pages: as many as
        ; are free; one more; 256 of them; and not said, which is not
        ; looked at.
        inc     fb + FL_MORE
        lda     #PAGES_FREE
        sta     fb + FL_ROOM
        OPEN    14, big_w, big_s
        EXPECT_DONE 0, IO_OK
        SEND    IO_CLOSE, 14, 0, 0
        COMMAND big_s, replace_w
        inc     fb + FL_ROOM
        OPEN    14, big_w, big_s
        EXPECT_DONE 0, IO_FULL
        lda     #0
        sta     fb + FL_ROOM
        inc     fb + FL_ROOM + 1
        OPEN    14, big_w, big_s
        EXPECT_DONE 0, IO_FULL
        dec     fb + FL_ROOM + 1
        OPEN    14, big_w, big_s
        EXPECT_DONE 0, IO_OK
        SEND    IO_CLOSE, 14, 0, 0
        COMMAND big_s, replace_w

        ; In place of a file of 3 pages: that file's pages count. One
        ; page too many: refused, and the file is there as it was.
        OPEN    2, replace_w, dollar    ; (not the kernel's channel)
        SEND    IO_WRITE, 2, source, SIZE
        SEND    IO_CLOSE, 2, 0, 0
        lda     #PAGES_FREE + 1
        sta     fb + FL_ROOM
        OPEN    13, replace_w, dollar
        EXPECT_DONE 0, IO_FULL
        OPEN    3, new_r, scratch_t
        SEND    IO_READ, 3, back, 1000
        EXPECT_DONE SIZE, IO_END
        jsr     same_bytes
        SEND    IO_CLOSE, 3, 0, 0

        ; Just as many: begun, in its place.
        dec     fb + FL_ROOM
        OPEN    13, replace_w, dollar
        EXPECT_DONE 0, IO_OK
        SEND    IO_CLOSE, 13, 0, 0

        ; Any other channel's is not looked at, whatever its request
        ; holds there.
        lda     #PAGES_FREE + 1
        sta     fb + FL_ROOM
        OPEN    2, replace_w, dollar
        EXPECT_DONE 0, IO_OK
        SEND    IO_CLOSE, 2, 0, 0
        OPEN    3, new_r, scratch_t
        SEND    IO_READ, 3, back, 1000
        EXPECT_DONE 0, IO_END
        SEND    IO_CLOSE, 3, 0, 0
        COMMAND scratch_n, big_w
        EXPECT_FREE FREE_AT_START - 1

        lda     #0
        tax
        jmp     _exit

; ------------------------------------------------------------------------
; Writes one request of 32 KiB (any bytes) to unit 1.
; ------------------------------------------------------------------------
write_big:
        SEND    IO_WRITE, 1, $0800, $8000
        rts

; ------------------------------------------------------------------------
; Fails unless back holds the file's bytes.
; ------------------------------------------------------------------------
same_bytes:
        inc     check
        lda     #<source
        sta     from
        lda     #>source
        sta     from + 1
        lda     #<back
        sta     to
        lda     #>back
        sta     to + 1
        lda     #<SIZE
        sta     left
        lda     #>SIZE
        sta     left + 1
        ldy     #0
@byte:
        lda     (from),y
        cmp     (to),y
        bne     @wrong
        inc     from
        bne     :+
        inc     from + 1
:       inc     to
        bne     :+
        inc     to + 1
:       lda     left
        bne     :+
        dec     left + 1
:       dec     left
        lda     left
        ora     left + 1
        bne     @byte
        rts
@wrong:
        jmp     fail

; ------------------------------------------------------------------------
; The type of the line find_line found (ptr): the first two of the three
; letters before its 0.
;
; @return A  the first, X the second
; ------------------------------------------------------------------------
line_type:
        ldy     #4
@end:
        iny
        lda     (ptr),y
        bne     @end
        dey
        dey
        lda     (ptr),y
        tax
        dey
        lda     (ptr),y
        rts

; ------------------------------------------------------------------------
; Finds the listing's line with "TEST" in quotes.
;
; @return A  its number, low byte (X high byte); fails if there is none
; ------------------------------------------------------------------------
find_line:
        lda     #<(listing + 2)         ; past the load address
        sta     ptr
        lda     #>(listing + 2)
        sta     ptr + 1
@line:
        ldy     #1
        lda     (ptr),y                 ; the link: 0 at the end
        bne     @look
        jmp     fail
@look:
        ldy     #4
@at:
        lda     (ptr),y
        beq     @next
        ldx     #0
        sty     from
@same:
        lda     (ptr),y
        cmp     quoted,x
        bne     @on
        iny
        inx
        cpx     #6
        bne     @same
        ldy     #2
        lda     (ptr),y
        pha
        iny
        lda     (ptr),y
        tax
        pla
        rts
@on:
        ldy     from
        iny
        bne     @at
@next:
        iny                             ; past the 0: the next line
        tya
        clc
        adc     ptr
        sta     ptr
        bcc     @line
        inc     ptr + 1
        bne     @line

; ------------------------------------------------------------------------
; The request: command A, unit X; then its data A/X and length Y (low).
; ------------------------------------------------------------------------
set_rq:
        sta     rq + RQ_COMMAND
        stx     rq + RQ_UNIT
        lda     #16
        sta     rq + RQ_DEVICE
        lda     #0
        sta     rq + RQ_ERROR
        sta     rq + RQ_ACTUAL
        sta     rq + RQ_ACTUAL + 1
        sta     rq + RQ_DONE
        rts
set_data:
        sta     rq + RQ_DATA
        stx     rq + RQ_DATA + 1
        sty     rq + RQ_LENGTH
        rts
send:
        lda     #<rq
        ldx     #>rq
        jmp     ramdisk_request

; ------------------------------------------------------------------------
; The kernel's kext_find and io_reply, as stand-ins.
; ------------------------------------------------------------------------
fake_find:
        lda     #<entries
        ldx     #>entries
        ldy     #XM_VERSION
        clc
        rts
fake_reply:
        inc     replies
        rts
fake_take:
        sta     taken
        cmp     #16
        beq     :+
        sec
        rts
:       clc
        rts

; ------------------------------------------------------------------------
; The stand-in's copy, as test_reu's.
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
