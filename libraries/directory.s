; The directory library, DIRECTORY (docs/plan.md, "Libraries"): reads a
; drive's directory ("$", as LOAD gives it: a line of BASIC a file) into a
; block of the caller's, ends each name where its closing quote was (its
; type's first letter after that), and makes a table of the names of the
; type asked for, but for the system's own (EXTENSIONS). How it is used
; is in sdk/directory.inc. FILEDLG, the filer and the extension manager
; use it.
;
; As every library, it keeps nothing of a caller's between calls: each
; call sets up all it uses.

        .include "sixtyfour.inc"
        .include "request.inc"
        .include "directory.inc"

LISTING_SIZE    = 2048          ; the most of the directory read
FILES_MAX       = 128           ; the most files listed
BLOCK_SIZE      = LISTING_SIZE + 2 * FILES_MAX
at_zp           = r3            ; at, for (at_zp),y

        .segment "TAG"

        LIBRARY 1, entries, "DIRECTORY"

        .segment "CODE"

entries:
        jmp     read

        .segment "RODATA"

dollar:         .byte "$"

; The system's own files, never listed: they are not for the user to
; open or write (the extension manager writes EXTENSIONS).
hidden:         .byte "EXTENSIONS", 0

        .segment "DATA"

; The requests: open the directory, read it, close it.
open_rq:    REQUEST 8, 0, IO_OPEN, dollar, 1, 0
read_rq:    REQUEST 8, 0, IO_READ, 0, LISTING_SIZE, 0
close_rq:   REQUEST 8, 0, IO_CLOSE, 0, 0, 0

        .segment "BSS"

filter:     .res 1              ; DIR_, the files listed
block:      .res 2              ; the directory, then the table of names
table:      .res 2              ; where the table starts in it
count:      .res 1              ; how many names
at:         .res 2              ; parse's: where in the listing
ends:       .res 2              ; and its end
owner:      .res 1              ; whose the block is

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
; Reads a drive's directory into a block; nothing listed when there is no
; room (block stays 0) or the drive does not answer.
;
; @param A  the drive
; @param X  the block's owner
; ------------------------------------------------------------------------
read_directory:
        sta     open_rq + RQ_DEVICE
        sta     read_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        stx     owner
        lda     #<BLOCK_SIZE
        ldx     #>BLOCK_SIZE
        ldy     owner
        jsr     mem_new_block
        bcs     @done
        sta     block
        stx     block + 1
        sta     read_rq + RQ_DATA
        stx     read_rq + RQ_DATA + 1
        jsr     table_at

        lda     #<open_rq
        ldx     #>open_rq
        jsr     do_io
        cmp     #IO_OK
        bne     @done
        lda     #<LISTING_SIZE
        sta     read_rq + RQ_LENGTH
        lda     #>LISTING_SIZE
        sta     read_rq + RQ_LENGTH + 1
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        pha
        lda     #<close_rq
        ldx     #>close_rq
        jsr     do_io
        pla
        cmp     #IO_END + 1
        bcs     @done
        jmp     parse
@done:
        rts

; ------------------------------------------------------------------------
; Goes through the listing read: past its load address and its first line
; (the disk's name), a file a line, its name in quotes and its type after
; it. Each name of the type asked for is ended where its closing quote
; was and put in the table.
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
        bcs     @done
@header:
        jsr     find_char
        bcc     @header
@line:
        jsr     next_line
        bcs     @done
        jsr     file_name
        jmp     @line
@done:
        rts

; ------------------------------------------------------------------------
; Points table after the listing's room in the block.
; ------------------------------------------------------------------------
table_at:
        lda     block
        clc
        adc     #<LISTING_SIZE
        sta     table
        lda     block + 1
        adc     #>LISTING_SIZE
        sta     table + 1
        rts

; ------------------------------------------------------------------------
; Moves at to the next line's text, past the line it is at (its link and
; number, then its text up to its 0).
;
; @return C  set at the listing's end
; ------------------------------------------------------------------------
next_line:
        jsr     at_end
        bcs     @done
        ldy     #1
        lda     (at_zp),y               ; the link's high byte: 0 at the end
        beq     @end
        lda     #4
        jsr     move_at
        clc
@done:
        rts
@end:
        sec
        rts

; ------------------------------------------------------------------------
; Takes the name of the line at at, up to its 0, which at is left past.
; ------------------------------------------------------------------------
file_name:
        ; The opening quote, or none: the last line, BLOCKS FREE.
        jsr     find_char
        bcs     @done
        cmp     #'"'
        bne     file_name
        lda     at
        sta     r1
        lda     at + 1
        sta     r1 + 1

        ; The closing quote becomes the name's end.
@name:
        jsr     find_char
        bcs     @done
        cmp     #'"'
        bne     @name
        lda     #0
        jsr     put_before_at

        ; The type: its first letter after the spaces (and a splat's *),
        ; kept after the name's end.
@type:
        jsr     find_char
        bcs     @done
        cmp     #' ' + 1
        bcc     @type
        cmp     #'*'
        beq     @type
        ldy     #1
        sta     (r0),y                  ; r0: the name's end, put_before_at's
        jsr     wanted
        bne     @skip
        jsr     add_name
@skip:
        jsr     find_char
        bcc     @skip
@done:
        rts

; ------------------------------------------------------------------------
; Gives the character at at and moves past it.
;
; @return A  it; C set at the line's 0 (or the listing's end)
; ------------------------------------------------------------------------
find_char:
        jsr     at_end
        bcs     @done
        ldy     #0
        lda     (at_zp),y
        pha
        lda     #1
        jsr     move_at
        pla
        beq     @zero
        clc
        rts
@zero:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether a file's type is one listed.
;
; @param A  its type's first letter
; @return Z  set when it is
; ------------------------------------------------------------------------
wanted:
        ldx     filter
        beq     @all
        cmp     filter
        rts
@all:
        lda     #0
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
; Writes A at the byte just before at, and points r0 at it.
; ------------------------------------------------------------------------
put_before_at:
        pha
        lda     at
        sec
        sbc     #1
        sta     r0
        lda     at + 1
        sbc     #0
        sta     r0 + 1
        pla
        ldy     #0
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Moves at on by A bytes; at_zp follows it.
; ------------------------------------------------------------------------
move_at:
        clc
        adc     at
        sta     at
        bcc     at_to_zp
        inc     at + 1
        ; fall through

; ------------------------------------------------------------------------
; Copies at into at_zp, for (at_zp),y.
; ------------------------------------------------------------------------
at_to_zp:
        lda     at
        sta     at_zp
        lda     at + 1
        sta     at_zp + 1
        rts

; ------------------------------------------------------------------------
; Tells whether at is at the listing's end. Points at_zp at it.
;
; @return C  set when it is
; ------------------------------------------------------------------------
at_end:
        jsr     at_to_zp
        lda     at
        cmp     ends
        lda     at + 1
        sbc     ends + 1
        rts
