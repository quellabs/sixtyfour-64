; The directory library, DIRECTORY: reads a drive's directory ("$", as
; LOAD gives it: a BASIC line per file) into a block of the caller's, ends
; each name where its closing quote was (its type's first letter after
; that), and makes a table of the names of the type asked for, except the
; system's own. Usage is in sdk/directory.inc.
;
; Like every library, it keeps no caller state between calls.

        .include "sixtyfour.inc"
        .include "request.inc"
        .include "directory.inc"

LISTING_SIZE    = 2048          ; the most of the directory read
FILES_MAX       = 128           ; the most files listed
BLOCK_SIZE      = LISTING_SIZE + 2 * FILES_MAX
at              = r3            ; parse's: where in the listing
ends            = r2            ; and its end

        .segment "TAG"

        LIBRARY 1, entries, "DIRECTORY"

        .segment "CODE"

entries:
        jmp     read

        .segment "RODATA"

dollar:         .byte "$"

; The system's own files, never listed: not for the user to open or write.
hidden:         .byte "EXTENSIONS", 0

        .segment "DATA"

; Drives are filled in each time.
open_rq:    REQUEST 8, 0, IO_OPEN, dollar, 1, 0
read_rq:    REQUEST 8, 0, IO_READ, 0, LISTING_SIZE, 0
close_rq:   REQUEST 8, 0, IO_CLOSE, 0, 0, 0

        .segment "BSS"

filter:     .res 1              ; DIR_, the files listed
block:      .res 2              ; the directory, then the table of names
table:      .res 2              ; where the table starts in it
count:      .res 1              ; how many names

        .segment "CODE"

; ------------------------------------------------------------------------
; DIR_READ: reads a drive's directory, as sdk/directory.inc says.
; ------------------------------------------------------------------------
read:
        sty     filter
        ldy     #0
        sty     count
        sty     block + 1
        jsr     read_directory
        lda     block + 1
        beq     @none
        lda     table
        sta     r1
        lda     table + 1
        sta     r1 + 1
        ldy     count
        lda     block
        ldx     block + 1
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Reads a drive's directory into a block, the table after the listing's
; room. Block stays 0 when there is no room; nothing is listed when the
; drive does not answer. do_io keeps read_rq's length.
;
; @param A  the drive
; @param X  the block's owner
; ------------------------------------------------------------------------
read_directory:
        sta     open_rq + RQ_DEVICE
        sta     read_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        txa
        tay
        lda     #<BLOCK_SIZE
        ldx     #>BLOCK_SIZE
        jsr     mem_new_block
        bcs     done
        sta     block
        stx     block + 1
        sta     read_rq + RQ_DATA
        stx     read_rq + RQ_DATA + 1
        clc
        adc     #<LISTING_SIZE
        sta     table
        txa
        adc     #>LISTING_SIZE
        sta     table + 1

        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_OK
        bne     done
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        pha
        lda     #<close_rq
        ldx     #>close_rq
        jsr     do_io
        pla
        cmp     #IO_END + 1
        bcc     parse
done:
        rts

; ------------------------------------------------------------------------
; Parses the listing: past its load address and the disk name line, one
; file per line, its name in quotes and its type after. Each name of the
; type asked for is ended at its closing quote and put in the table.
; ------------------------------------------------------------------------
parse:
        lda     block
        clc
        adc     read_rq + RQ_ACTUAL
        sta     ends
        lda     block + 1
        adc     read_rq + RQ_ACTUAL + 1
        sta     ends + 1
        lda     block
        clc
        adc     #2
        sta     at
        lda     block + 1
        adc     #0
        sta     at + 1
        jsr     next_line               ; the disk's name, all of it
        bcc     done
@header:
        jsr     find_char
        bcs     @header
@line:
        jsr     next_line
        bcc     done
        jsr     file_name
        jmp     @line

; ------------------------------------------------------------------------
; Moves at past the link and number of the line it starts, to its text.
;
; @return C  clear at the listing's end
; ------------------------------------------------------------------------
next_line:
        jsr     at_end
        bcc     @done
        ldy     #1
        lda     (at),y                  ; the link's high byte: 0 at the end
        cmp     #1
        bcc     @done
        lda     at                      ; C set: 4 on
        adc     #4 - 1
        sta     at
        bcc     @moved
        inc     at + 1
@moved:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Takes the name of the line at at, up to its 0, which at is left past.
; ------------------------------------------------------------------------
file_name:
        ; The opening quote; the last line, BLOCKS FREE, has none.
        jsr     find_char
        bcc     @done
        cmp     #'"'
        bne     file_name
        lda     at
        sta     r1
        lda     at + 1
        sta     r1 + 1

        ; The closing quote becomes the name's end.
@name:
        jsr     find_char
        bcc     @done
        cmp     #'"'
        bne     @name
        lda     at                      ; the name's length: under 256
        sec
        sbc     r1
        tay
        dey
        sty     r0
        lda     #0
        sta     (r1),y

        ; The type's first letter, past spaces and a splat's *, kept after
        ; the name's end; then the name listed if of the type asked for.
@type:
        jsr     find_char
        bcc     @done
        cmp     #' ' + 1
        bcc     @type
        cmp     #'*'
        beq     @type
        ldy     r0
        iny
        sta     (r1),y
        ldx     filter
        beq     @add
        cmp     filter
        bne     @skip
@add:
        jsr     add_name
@skip:
        jsr     find_char
        bcs     @skip
@done:
        rts

; ------------------------------------------------------------------------
; Gives the character at at and moves past it.
;
; @return A  it; C clear at the line's 0 (or the listing's end). Keeps X.
; ------------------------------------------------------------------------
find_char:
        jsr     at_end
        bcc     @done
        ldy     #0
        lda     (at),y
        inc     at
        bne     @moved
        inc     at + 1
@moved:
        cmp     #1                      ; C clear at the 0
@done:
        rts

; ------------------------------------------------------------------------
; Puts the name at r1 in the table, if there is room and it is not one of
; the system's own.
; ------------------------------------------------------------------------
add_name:
        ldy     #0
@char:
        lda     (r1),y
        cmp     hidden,y
        bne     @shown
        iny
        cmp     #0
        bne     @char
        rts
@shown:
        lda     count
        cmp     #FILES_MAX
        bcs     @full
        asl     a
        tay
        lda     table
        sta     r0
        lda     table + 1
        sta     r0 + 1
        lda     r1
        sta     (r0),y
        iny
        lda     r1 + 1
        sta     (r0),y
        inc     count
@full:
        rts

; ------------------------------------------------------------------------
; Tells whether at is at the listing's end: ends - at - 1, borrowing.
;
; @return C  clear when it is
; ------------------------------------------------------------------------
at_end:
        lda     ends
        clc
        sbc     at
        lda     ends + 1
        sbc     at + 1
        rts
