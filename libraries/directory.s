; The directory library, DIRECTORY: reads a drive's directory ("$", as
; LOAD gives it: a BASIC line per file) a piece at a time, keeps the
; name, the type's first letter and the blocks of each file asked for,
; except the system's own, and gives them in a block of the caller's
; just as large: the names, then a table of them, which it also sorts.
; Usage is in
; sdk/directory.inc.
;
; The listing is never all in memory: a 1541's full directory is some
; 4.6 KB of it, against 20 bytes a name kept. The names gather in a
; handle grown as they come, copied into the caller's block at the end;
; so a directory needs only a few hundred bytes in one piece.
;
; Like every library, it keeps no caller state between calls.

        .include "sixtyfour.inc"
        .include "request.inc"
        .include "directory.inc"
        .include "settings.inc"

PIECE           = 128           ; the listing's bytes read at a time
FILES_MAX       = 128           ; the most files listed
GROW            = 256           ; the names' handle grows by this
AFTER_NAME      = 4             ; after a name: its 0, its type, its blocks
ENTRY_MAX       = DIR_NAME_MAX + AFTER_NAME ; a name kept

        .segment "TAG"

        LIBRARY 3, entries, "DIRECTORY"

        .segment "CODE"

entries:
        jmp     read
        jmp     sort

        .segment "RODATA"

dollar:         .byte "$"

; The system's own files, never listed: not for the user to open or write.
hidden:         .byte SETTINGS_NAME, 0, SETTINGS_NAME, ".TMP", 0
HIDDEN_LENGTH   = * - hidden

        .segment "DATA"

; Drives are filled in each time.
open_rq:    REQUEST 8, 0, IO_OPEN, dollar, 1, 0
read_rq:    REQUEST 8, 0, IO_READ, piece, PIECE, 0
close_rq:   REQUEST 8, 0, IO_CLOSE, 0, 0, 0

        .segment "BSS"

filter:     .res 1              ; DIR_, the files listed
owner:      .res 1              ; the caller's, the block's owner
count:      .res 1              ; how many names
piece:      .res PIECE          ; a piece of the listing
avail:      .res 1              ; its bytes read
pos:        .res 1              ; the next one's place in it
ended:      .res 1              ; not 0 once the drive said IO_END
handle:     .res 2              ; the names while they gather
names:      .res 2              ; its address (locked)
size:       .res 2              ; its size
used:       .res 2              ; the names' bytes in it
dest:       .res 2              ; where the name being taken goes (not
                                ; r0: do_io may change it)
len:        .res 1              ; the name being taken's characters
blocks:     .res 2              ; the line's number: a file's blocks
block:      .res 2              ; the caller's block
table:      .res 2              ; where the table starts in it

        .segment "CODE"

; ------------------------------------------------------------------------
; DIR_READ: reads a drive's directory, as sdk/directory.inc says.
; ------------------------------------------------------------------------
read:
        sty     filter
        stx     owner
        sta     open_rq + RQ_DEVICE
        sta     read_rq + RQ_DEVICE
        sta     close_rq + RQ_DEVICE
        lda     #0
        sta     count
        sta     used
        sta     used + 1
        sta     avail
        sta     pos
        sta     ended
        lda     #<GROW                  ; the names' handle
        sta     size
        ldx     #>GROW
        stx     size + 1
        ldy     owner
        jsr     mem_new_handle
        bcs     @no_room
        sta     handle
        stx     handle + 1
        jsr     mem_lock
        sta     names
        stx     names + 1

        lda     #<open_rq               ; nothing listed when the drive
        ldx     #>open_rq               ; does not answer
        jsr     do_io
        cmp     #IO_OK
        bne     @read
        jsr     parse
        lda     #<close_rq
        ldx     #>close_rq
        jsr     do_io
@read:
        jsr     make_block
        php
        lda     handle
        ldx     handle + 1
        jsr     mem_dispose_handle
        plp
        bcs     @no_room
        lda     table
        sta     r1
        lda     table + 1
        sta     r1 + 1
        ldy     count
        lda     block
        ldx     block + 1
        clc
        rts
@no_room:
        sec
        rts

; ------------------------------------------------------------------------
; Gives the caller a block as large as the names and their table, the
; names copied in and the table made.
;
; @return C  set when there is no room
; ------------------------------------------------------------------------
make_block:
        lda     count                   ; the table's bytes, then the
        asl     a                       ; names' (1 at least)
        sta     r0
        lda     #0
        rol     a
        sta     r0 + 1
        lda     r0
        sec                             ; + 1
        adc     used
        pha
        lda     r0 + 1
        adc     used + 1
        tax
        pla
        ldy     owner
        jsr     mem_new_block
        bcc     @made_it
        rts                             ; no room: C set
@made_it:
        sta     block
        stx     block + 1
        clc
        adc     used
        sta     table
        txa
        adc     used + 1
        sta     table + 1

        lda     handle                  ; it may have moved: names again
        ldx     handle + 1
        jsr     mem_lock
        sta     r0
        stx     r0 + 1
        lda     block                   ; the names
        sta     r1
        lda     block + 1
        sta     r1 + 1
        lda     used
        sta     r2
        lda     used + 1
        sta     r2 + 1
@copy:
        lda     r2
        ora     r2 + 1
        beq     @table
        ldy     #0
        lda     (r0),y
        sta     (r1),y
        inc     r0
        bne     :+
        inc     r0 + 1
:       inc     r1
        bne     :+
        inc     r1 + 1
:       lda     r2
        bne     :+
        dec     r2 + 1
:       dec     r2
        jmp     @copy

@table:                                 ; each name's address, in order
        lda     block
        sta     r1
        lda     block + 1
        sta     r1 + 1
        lda     table
        sta     r0
        lda     table + 1
        sta     r0 + 1
        ldx     count
        beq     @made
@entry:
        ldy     #0
        lda     r1
        sta     (r0),y
        iny
        lda     r1 + 1
        sta     (r0),y
        lda     r0
        clc
        adc     #2
        sta     r0
        bcc     :+
        inc     r0 + 1
:       ldy     #0                      ; past the name and what follows
@past:
        lda     (r1),y
        iny
        cmp     #0
        bne     @past
        tya                             ; (its 0 counted)
        clc
        adc     #AFTER_NAME - 1
        adc     r1
        sta     r1
        bcc     :+
        inc     r1 + 1
:       dex
        bne     @entry
@made:
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Parses the listing as it comes: its load address, the disk name line,
; then one file a line, its name in quotes and its type after; to the
; line whose link is 0. Each name of the type asked for is kept.
; ------------------------------------------------------------------------
parse:
        jsr     next_byte               ; the load address
        bcs     @done
        jsr     next_byte
        bcs     @done
        jsr     line_start              ; the disk's name, all of it
        bcs     @done
        jsr     skip_line
        bcs     @done
@line:
        jsr     line_start
        bcs     @done
        jsr     file_line
        bcc     @line
@done:
        rts

; ------------------------------------------------------------------------
; Reads a line's link, and its number into blocks.
;
; @return C  set at the listing's end (a link of 0, or no more bytes)
; ------------------------------------------------------------------------
line_start:
        jsr     next_byte               ; the link
        bcs     @done
        jsr     next_byte
        bcs     @done
        cmp     #1                      ; its high byte: 0 at the end
        bcc     @end
        jsr     next_byte               ; the number
        bcs     @done
        sta     blocks
        jsr     next_byte
        sta     blocks + 1              ; C set when there was none
        rts
@end:
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Reads to the line's 0.
;
; @return C  set when the bytes ran out first
; ------------------------------------------------------------------------
skip_line:
        jsr     next_byte
        bcs     @done
        bne     skip_line
@done:
        rts

; ------------------------------------------------------------------------
; Takes a file's line, from after its number to its 0: the name in
; quotes, kept with its type when listed. The last line, BLOCKS FREE,
; has no quote.
;
; @return C  set when the bytes ran out
; ------------------------------------------------------------------------
file_line:
        jsr     next_byte               ; the opening quote
        bcs     @done
        beq     @done                   ; none: the line ended (C clear)
        cmp     #'"'
        bne     file_line
        jsr     room                    ; a name fits after the others
        bcs     skip_line               ; no room: not kept
        lda     #0
        sta     len
@name:
        jsr     next_byte
        bcs     @done
        beq     @done                   ; no closing quote: dropped
        cmp     #'"'
        beq     @closed
        ldy     len
        cpy     #DIR_NAME_MAX
        bcs     @name                   ; too long: the rest left out
        jsr     put
        inc     len
        bne     @name                   ; always
@closed:
        ldy     len
        lda     #0
        jsr     put

        ; The type's first letter, past spaces and a splat's *.
@type:
        jsr     next_byte
        bcs     @done
        beq     @done                   ; no type: dropped
        cmp     #' ' + 1
        bcc     @type
        cmp     #'*'
        beq     @type
        ldy     len
        iny
        jsr     put
        ldx     filter
        beq     @kept
        cmp     filter
        bne     @skip
@kept:
        iny                             ; after the type
        lda     blocks
        jsr     put
        iny
        lda     blocks + 1
        jsr     put
        jsr     keep
@skip:
        jmp     skip_line
@done:
        rts

; ------------------------------------------------------------------------
; Puts A at dest + Y. Keeps A.
; ------------------------------------------------------------------------
put:
        pha
        lda     dest
        sta     r0
        lda     dest + 1
        sta     r0 + 1
        pla
        sta     (r0),y
        rts

; ------------------------------------------------------------------------
; Makes room for a name after the others, growing the handle, and
; points dest there.
;
; @return C  set when there is none, or FILES_MAX are kept
; ------------------------------------------------------------------------
room:
        lda     count
        cmp     #FILES_MAX
        bcs     @done
        lda     used                    ; used + ENTRY_MAX > size: grow
        clc
        adc     #ENTRY_MAX
        tax
        lda     used + 1
        adc     #0
        cmp     size + 1
        bne     :+
        cpx     size
:       bcc     @there
        beq     @there
        lda     handle
        ldx     handle + 1
        jsr     mem_unlock
        lda     size
        clc
        adc     #<GROW
        sta     size
        lda     size + 1
        adc     #>GROW
        sta     size + 1
        lda     handle
        sta     r1
        lda     handle + 1
        sta     r1 + 1
        lda     size
        ldx     size + 1
        jsr     mem_set_size
        php
        lda     handle
        ldx     handle + 1
        jsr     mem_lock
        sta     names
        stx     names + 1
        plp
        bcc     @there
        lda     size                    ; as it was
        sec
        sbc     #<GROW
        sta     size
        lda     size + 1
        sbc     #>GROW
        sta     size + 1
        sec
        rts
@there:
        lda     names
        clc
        adc     used
        sta     dest
        lda     names + 1
        adc     used + 1
        sta     dest + 1
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Keeps the name at dest (len characters and AFTER_NAME), unless it
; is one of the system's own.
; ------------------------------------------------------------------------
keep:
        lda     dest
        sta     r0
        lda     dest + 1
        sta     r0 + 1
        ldx     #0
@hidden:
        ldy     #0
@char:
        lda     (r0),y
        cmp     hidden,x
        bne     @other
        iny
        inx
        cmp     #0
        bne     @char
        rts
@other:                                 ; on to the next one, past its 0
        lda     hidden,x
        inx
        cmp     #0
        bne     @other
        cpx     #HIDDEN_LENGTH
        bcc     @hidden
        lda     used
        clc
        adc     len
        bcc     :+
        inc     used + 1
:       clc
        adc     #AFTER_NAME
        sta     used
        bcc     :+
        inc     used + 1
:       inc     count
        rts

; ------------------------------------------------------------------------
; Gives the listing's next byte, reading a piece when the last is used.
;
; @return A  it, Z set when it is 0; C set when there are no more
; ------------------------------------------------------------------------
next_byte:
        ldx     pos
        cpx     avail
        bcc     @have
        lda     ended
        bne     @none
        lda     #<read_rq
        ldx     #>read_rq
        jsr     do_io
        cmp     #IO_END
        beq     @end
        cmp     #IO_OK
        bne     @none                   ; failed: as the end
        beq     @got
@end:
        sta     ended
@got:
        lda     read_rq + RQ_ACTUAL     ; at most PIECE
        sta     avail
        lda     #0
        sta     pos
        tax
        cpx     avail
        bcs     @none
@have:
        inc     pos
        ldy     piece,x
        clc
        tya
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; DIR_SORT: sorts a directory's table, as sdk/directory.inc says: a Shell
; sort, its places the table's bytes (two a name). No two names compare as
; equal, so the order never depends on how they were before. Uses the
; programs' zero page and calls nothing.
; ------------------------------------------------------------------------
sorted      = PROGRAM_ZP        ; 2: the table
held        = PROGRAM_ZP + 2    ; 2: the name whose place is looked for
other       = PROGRAM_ZP + 4    ; 2: the one it is compared with
last        = PROGRAM_ZP + 6    ; the last name's place
step        = PROGRAM_ZP + 7    ; the names compared are this far apart
step_at     = PROGRAM_ZP + 8    ; its place in steps
next        = PROGRAM_ZP + 9    ; the next name to put in its place
place       = PROGRAM_ZP + 10   ; where held may go
before      = PROGRAM_ZP + 11   ; other's place
order       = PROGRAM_ZP + 12   ; DIR_BY_
letter      = PROGRAM_ZP + 13   ; compare's
size_high   = PROGRAM_ZP + 14

sort:
        sty     order
        cmp     #2
        bcc     @done
        asl     a
        sbc     #1                      ; 2 off: C is clear, or 128 * 2 is 0
        and     #$FE
        sta     last
        lda     r1
        sta     sorted
        lda     r1 + 1
        sta     sorted + 1

        ldx     #STEPS - 1
@step:
        stx     step_at
        lda     steps,x
        sta     step
@name:
        sta     next
        cmp     last
        beq     @hold
        bcs     @next_step
@hold:
        tay
        sta     place
        lda     (sorted),y
        sta     held
        iny
        lda     (sorted),y
        sta     held + 1
@down:                                  ; names after it move up a step
        lda     place
        sec
        sbc     step
        bcc     @put
        sta     before
        tay
        lda     (sorted),y
        sta     other
        iny
        lda     (sorted),y
        sta     other + 1
        jsr     compare
        bcs     @put
        ldy     place
        lda     other
        sta     (sorted),y
        iny
        lda     other + 1
        sta     (sorted),y
        lda     before
        sta     place
        bcc     @down                   ; always
@put:
        ldy     place
        lda     held
        sta     (sorted),y
        iny
        lda     held + 1
        sta     (sorted),y
        lda     next
        clc
        adc     #2
        bcc     @name                   ; past 254: this step is done
@next_step:
        ldx     step_at
        dex
        bpl     @step
@done:
        rts

; ------------------------------------------------------------------------
; Compares two names by order; those it finds equal by their places on
; the disk (their addresses).
;
; @return C  clear when held comes before other
; ------------------------------------------------------------------------
compare:
        lda     order
        cmp     #DIR_BY_DISK
        beq     @disk
        .assert DIR_BY_NAME = 0, error, "compare takes 0 as DIR_BY_NAME"
        tax
        beq     @name
        ldy     #$FF
@other_end:
        iny
        lda     (other),y
        bne     @other_end
        iny
        cpx     #DIR_BY_SIZE
        bne     @other_type
        iny                             ; its blocks, after its type
        lda     (other),y
        sta     letter
        iny
        lda     (other),y
        sta     size_high
        jmp     @held
@other_type:
        lda     (other),y               ; the type, after the name's 0
        sta     letter
@held:
        ldy     #$FF
@held_end:
        iny
        lda     (held),y
        bne     @held_end
        iny
        cpx     #DIR_BY_SIZE
        beq     @size
        lda     (held),y
        cmp     letter
        bne     @done
        beq     @name
@size:                                  ; the larger comes first
        iny
        iny
        lda     size_high
        cmp     (held),y
        bne     @done
        dey
        lda     letter
        cmp     (held),y
        bne     @done

@name:
        ldy     #$FF
@char:
        iny
        lda     (held),y
        cmp     (other),y
        beq     @same
        lda     (other),y
        jsr     plain_letter
        sta     letter
        lda     (held),y
        jsr     plain_letter
        cmp     letter
        bne     @done                   ; a name's end, 0, before any letter
@same:
        cmp     #0
        bne     @char
@disk:
        lda     held
        cmp     other
        lda     held + 1
        sbc     other + 1
@done:
        rts

; ------------------------------------------------------------------------
; Makes letters that differ only in case the same: small ones, and the
; shifted ones other programs' files have ($C1 to $DA), capitals. Keeps Y.
; ------------------------------------------------------------------------
plain_letter:
        cmp     #$C1
        bcc     @small
        cmp     #$DA + 1
        bcs     @small
        and     #$7F
@small:
        cmp     #'a'
        bcc     @done
        cmp     #'z' + 1
        bcs     @done
        and     #$DF
@done:
        rts

        .segment "RODATA"
steps:      .byte 2, 2 * 4, 2 * 13, 2 * 40
STEPS       = * - steps
