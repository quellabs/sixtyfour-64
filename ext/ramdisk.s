; The RAM disk (docs/plan.md, "The RAM disk"): device 16, a drive kept in
; expansion memory, through the memory KEXT (sdk/xmem.inc). A storage
; extension that takes device 16 in its start (device_take); with no
; memory KEXT its start declines, so it is given back and there is no
; device 16. Its priority is below the memory KEXT's, so that one has
; started first.
;
; Files are chains of pages of 256 bytes, in units it takes from the
; memory KEXT as files grow (its owner the system's) and gives back as files
; go. A map in the REU, made at start, holds a page's next (2 bytes a
; page of the whole REU: 0 a page free, END a file's last, else the
; next) and a unit's state (a byte a unit: 0 not the RAM disk's, else 1
; and its pages in use). The directory is a chain of pages too, 8
; entries a page.
;
; It answers as a drive's DOS, as far as the system uses one: opening by
; name ("NAME,S,R", ",W", "@0:" to replace; on unit 0 "$", the listing
; as LOAD gives it), reading, writing, closing; a file of the kernel's
; that has no room is refused before it is begun (IO_FULL); on the command channel
; (15) S: scratch, R: rename and C: copy, and its status. Every request is
; done at once: data go straight between the REU and the request's
; memory, no buffer between. UNIT_FAST is taken away: it is fast anyway.
; It gives no places: an IO_OPEN with UNIT_PLACE or UNIT_AT is refused.
; Nothing is kept through a reset: the RAM disk starts empty.

        .include "sixtyfour.inc"
        .include "request.inc"
        .include "xmem.inc"

        .export ramdisk_start, ramdisk_request ; for the tests

CHANNELS        = 4             ; files open at once
END             = 1             ; a page's next when it is a file's last
NAME_MAX        = 16
LINE_MAX        = 48            ; a name or command, as given
UNIT_COMMANDS   = 15

; A directory entry; type 0 when unused.
ENTRY           = 32
E_TYPE          = 0             ; 1: 'P', 'S' or 'U'
E_OPEN          = 1             ; 1: not 0 while being written
E_FIRST         = 2             ; 2: its first page, 0 when empty
E_LENGTH        = 4             ; 3: its bytes
E_NAME          = 16            ; NAME_MAX: its name, 0 after it

; A channel's use.
MODE_READ       = 1
MODE_WRITE      = 2
MODE_LIST       = 3             ; read, the listing: its pages freed at close

; The memory KEXT's entries used, in xm's order.
x_size          = xm
x_alloc         = xm + 3
x_free          = xm + 6
x_stash         = xm + 9
x_fetch         = xm + 12
XM_USED         = 5

CHANNEL_SIZE    = 13            ; a channel's bytes, as in c
PIECE           = 128           ; bytes of a page copied at a time
CLEAR           = 64            ; and cleared at a time
TAKE            = 32            ; bytes of the map read at a time

ramdisk_start   = start
ramdisk_request = take_request

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 0, KIND_MEMORY, start, 0, 0, take_request, 0, 0, 0, "RAMDISK"

        .segment "RODATA"

; The status texts, all but the last after one another in the tail.
texts:
st_ok:          .byte "00, OK", 0
st_syntax:      .byte "30,SYNTAX ERROR", 0
st_not_found:   .byte "62,FILE NOT FOUND", 0
st_exists:      .byte "63,FILE EXISTS", 0
st_no_channel:  .byte "70,NO CHANNEL", 0
st_full:        .byte "72,DISK FULL", 0
st_scratched:   .byte "01, FILES SCRATCHED", 0
tail:           .byte ","
digits:         .byte "00,00", 13, 0    ; the first two written: files scratched
TAIL_END        = * - 1 - texts
        .assert st_ok = texts && * - texts <= 256, error, "status is a place in texts"

header:         .byte $01, $04, $01, $01, 0, 0, $12, '"', "REU             "
                .byte '"', " 64 2A", 0
HEADER_LEN      = * - header
free_text:      .byte "BLOCKS FREE.", 0, 0, 0
FREE_LEN        = * - free_text
type_text:      .byte "PRGSEQUSR"
types:          .byte "PSU"

        .segment "DATA"

; A JMP to each entry of the memory KEXT used: at first to its place in
; its table, which start adds the table's address to.
xm:
        .byte   $4C
        .word   3 * XM_SIZE
        .byte   $4C
        .word   3 * XM_ALLOC
        .byte   $4C
        .word   3 * XM_FREE
        .byte   $4C
        .word   3 * XM_STASH
        .byte   $4C
        .word   3 * XM_FETCH
        .assert * - xm = 3 * XM_USED, error

; The channels: the fields of c, in its order, CHANNELS bytes each. The
; first is the unit, $FF for a free one.
channels:
        .repeat CHANNELS
        .byte   $FF
        .endrepeat
        .res    CHANNELS * (CHANNEL_SIZE - 1)

        .segment "BSS"

; Variables with a place in v (their address less v), for the routines
; that take one in X or Y: two bytes, low first; or where something is in
; expansion memory, three bytes: the byte in the page, then the page.
v:
page:       .res 2              ; a page
other:      .res 2              ; and one more
u:          .res 2              ; a unit
nx:         .res 2              ; a page's next, to put in the map
last:       .res 2              ; the directory's last page
map_at:     .res 3              ; a place in the map
state:      .res 1              ; a unit's state

; The directory, and the pages in use.
dir_first:  .res 2              ; the directory's first page, or 0
hint:       .res 2              ; the unit a page was last taken from

; The entry worked on: where it is, and its bytes.
ei:         .res 1              ; its byte in the page
ep:         .res 2              ; its page
entry:      .res ENTRY

; The name or command given, and what it says. Once the names are taken from
; it, line holds what is read of the map.
line:       .res LINE_MAX
line_len:   .res 1
fname:      .res NAME_MAX
flen:       .res 1
newname:    .res NAME_MAX
newlen:     .res 1

; The request: its bytes from RQ_UNIT to RQ_DATA, in its order.
request:
unit:       .res 1
command:    .res 1
position:   .res 4
want:       .res 2              ; how many bytes are still to go
data:       .res 2              ; where they go or come from, on
        .assert request + RQ_COMMAND - RQ_UNIT = command && request + RQ_POSITION - RQ_UNIT = position && request + RQ_LENGTH - RQ_UNIT = want && request + RQ_DATA - RQ_UNIT = data, error, "the request's order"
placed:     .res 1              ; its UNIT_PLACE and UNIT_AT
done:       .res 2              ; how many went: RQ_ACTUAL,
error:      .res 1              ; and RQ_ERROR
        .assert RQ_ACTUAL = 0 && RQ_ERROR = 2, error, "reply's order"
n:          .res 2              ; bytes this time

; The channel worked on; its fields are in channels otherwise.
c:
c_unit:     .res 1
c_mode:     .res 1
c_first:    .res 2              ; its first page, 0 for none
c_left:     .res 3              ; reading: the bytes left; writing: those
                                ; written
        .assert c_left - c_first = E_LENGTH - E_FIRST, error, "as in an entry"
c_at:       .res 1              ; where it is: the byte,
c_page:     .res 2              ; and the page (writing: 0 for none)
c_ei:       .res 1              ; writing: where its directory entry is
c_ep:       .res 2
        .assert * - c = CHANNEL_SIZE, error, "CHANNEL_SIZE"
        .assert c + CHANNEL_SIZE - v <= 256, error, "the places in v are bytes"

; Copying: the old file's entry, as far as its length. Its byte E_OPEN and
; its first page are where the page to copy is.
old:        .res E_LENGTH + 3
OLD_FIRST       = E_LENGTH + 3

old_at      = old + E_OPEN
old_page    = old + E_FIRST
        .assert E_FIRST = E_OPEN + 1, error, "a place in expansion memory"
        .assert old + OLD_FIRST - v <= 256, error, "the places in v are bytes"

ours_at:    .res 3              ; where in the map the units' states start
map:        .res 2              ; the map's handle
total:      .res 2              ; the REU's units
spare:      .res 2              ; free pages in the RAM disk's units
ch:         .res 1              ; the place in channels of the one worked on
status:     .res 1              ; the status: its text's place in texts
number:     .res 2              ; a line's number: pages
need:       .res 2              ; the pages a file to be written takes
replace:    .res 1
mode:       .res 1
type:       .res 1
count:      .res 1

; Over the code of start, which is done once.
buf         = start             ; PIECE: part of a page being copied
out         = start             ; 48: a line of the listing
        .assert PIECE >= 48, error, "out is the shorter"

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts it: finds the memory KEXT, of a version that lends pages, takes
; device 16, makes the map, all 0, its size the REU's units times 33 (2
; bytes a page, 1 a unit). An empty disk.
;
; @return C  set when there is no memory KEXT, device 16 is taken, or
;            there is no room for the map
; ------------------------------------------------------------------------
start:
        lda     #KIND_MEMORY
        jsr     kext_find
        bcs     @declined
        cpy     #XM_VERSION
        bcs     @found
@declined:
        sec
        rts
@found:
        sta     page
        stx     page + 1
        ldx     #3 * (XM_USED - 1)
@entry:
        lda     xm + 1,x
        clc
        adc     page
        sta     xm + 1,x
        lda     xm + 2,x
        adc     page + 1
        sta     xm + 2,x
        dex
        dex
        dex
        bpl     @entry
        lda     #16                     ; its device (given back with it
        jsr     device_take             ; when the start fails)
        bcs     @done

        jsr     x_size
        lda     r0+1
        sta     total + 1
        sta     ours_at + 1
        lda     r0
        sta     total
        ldx     #5                      ; 32 bytes a unit's pages
@times:
        asl     a
        rol     ours_at + 1
        rol     ours_at + 2
        dex
        bne     @times
        sta     ours_at

        ; Its units, rounded up: total / 128, one more for the rest and the
        ; states (an REU has a power of two of them).
        lda     total
        asl
        lda     total + 1
        rol
        adc     #1                      ; C clear
        sta     count
        ldx     #0
        ldy     #OWNER_SYSTEM
        jsr     x_alloc
        bcs     @done
        sta     map
        stx     map + 1

        ; Cleared from variables that are 0 yet.
@clear:
        lda     #CLEAR
        ldx     #line - v
        jsr     map_stash
        lda     map_at
        clc
        adc     #CLEAR
        sta     map_at
        bne     @clear
        inc     map_at + 1
        bne     @unit
        inc     map_at + 2
@unit:
        lda     map_at + 1
        and     #(>XM_UNIT) - 1
        bne     @clear
        dec     count
        bne     @clear
        sta     map_at + 1              ; (A 0)
        clc
        rts
@done:
        rts
        .assert * - start >= PIECE, error, "start is too short for the buffer over it"
        .assert CLEAR <= request - line, error, "start needs that many bytes of 0"

; ------------------------------------------------------------------------
; A request: done at once, and replied to: RQ_ACTUAL done, RQ_ERROR error.
;
; @param A  the request, low byte (X high byte; 0: none, requests are
;           cancelled)
; ------------------------------------------------------------------------
take_request:
        cpx     #0
        beq     nothing                 ; cancelled: none waits here
        sta     get + 1
        stx     get + 2
        sta     put + 1
        stx     put + 2
        ldy     #RQ_DATA + 1
@byte:
        jsr     get
        sta     request - RQ_UNIT,y
        dey
        cpy     #RQ_UNIT
        bcs     @byte
        lda     #0
        sta     done
        sta     done + 1
        sta     error
        iny                             ; RQ_UNIT
        lda     unit
        and     #<~UNIT_FAST
        jsr     put
        and     #UNIT_PLACE | UNIT_AT
        sta     placed
        lda     unit
        and     #%00001111
        sta     unit
        jsr     do_command
        ldy     #RQ_ERROR
@reply:
        lda     done,y
        jsr     put
        dey
        bpl     @reply
        lda     get + 1
        ldx     get + 2
        jmp     io_reply

; The request's byte Y, read and written (the request's address is
; written into them).
get:    lda     $FFFF,y
        rts
put:    sta     $FFFF,y
nothing:
        rts

; ------------------------------------------------------------------------
; Does what the request asks.
; ------------------------------------------------------------------------
do_command:
        ldx     command
        dex
        .assert IO_OPEN = 1 && IO_READ = 2 && IO_WRITE = 3 && IO_CLOSE = 4, error, "do_command's order"
        beq     open
        dex
        beq     read
        dex
        bne     @not_write
        jmp     write
@not_write:
        dex
        bne     refused
        jmp     close
refused:
        lda     #IO_BAD_COMMAND
        .byte   $2C                     ; BIT: skips the next
at_end:
        lda     #IO_END
        sta     error
        rts

; ------------------------------------------------------------------------
; IO_READ: from a file, or the status from unit 15.
; ------------------------------------------------------------------------
read:
        lda     unit
        cmp     #UNIT_COMMANDS
        beq     read_status
        jsr     channel_in
        bcs     at_end
        lda     c_mode
        cmp     #MODE_WRITE
        beq     @not_read
        jsr     read_data
        jmp     exchange
@not_read:
        jsr     exchange
        jmp     at_end

; The status, up to want bytes; then it is 00, OK again.
read_status:
        jsr     data_to_r0
        lda     want + 1
        beq     @most
        lda     #$FF
        sta     want
@most:
        ldx     status
        ldy     #0
@char:
        cpy     want
        beq     @end
@next:
        lda     texts,x
        bne     @put
        cpx     #TAIL_END
        beq     @end
        ldx     #tail - texts
        bne     @next                   ; always
@put:
        sta     (r0),y
        inx
        iny
        bne     @char
@end:
        sty     done
        jsr     ok
        jmp     at_end

; ------------------------------------------------------------------------
; IO_OPEN: a file, the listing, or on unit 15 a command.
; ------------------------------------------------------------------------
open:
        lda     placed
        bne     refused
        jsr     take_line
        lda     unit
        cmp     #UNIT_COMMANDS
        bne     @file
        jmp     do_line
@file:
        jsr     close_channel           ; opened again: the old one closed
        lda     #$FF
        jsr     channel_of
        bcs     no_channel
        jsr     new_channel
        lda     line
        cmp     #'$'
        bne     @named
        jmp     open_list
@named:
        jsr     parse_open
        bcs     syntax
        lda     mode
        cmp     #'W'
        beq     open_write

        ; Reading: from its first page.
        jsr     find_name
        bcs     not_found
        ldx     #OLD_FIRST - E_FIRST - 1
@field:
        lda     entry + E_FIRST,x
        sta     c_first,x
        dex
        bpl     @field
        lda     #MODE_READ
        ; fall through

; ------------------------------------------------------------------------
; Channel c is to be read, in mode A, from its first page on; it is opened.
; ------------------------------------------------------------------------
from_start:
        sta     c_mode
        ldx     #c_page - v
        ldy     #c_first - v
        jsr     copy_pair
opened:
        jsr     exchange
        ; fall through

; ------------------------------------------------------------------------
; Sets the status. (Each BIT skips the next LDA.)
; ------------------------------------------------------------------------
ok:
        lda     #st_ok - texts
        .byte   $2C
syntax:
        lda     #st_syntax - texts
        .byte   $2C
not_found:
        lda     #st_not_found - texts
        .byte   $2C
exists:
        lda     #st_exists - texts
        .byte   $2C
no_channel:
        lda     #st_no_channel - texts
        .byte   $2C
full:
        lda     #st_full - texts
        sta     status
        lda     #'0'
        ldx     #'0'
set_digits:
        stx     digits
        sta     digits + 1
        rts

; Writing: its entry made now, marked open, its pages as written. A file
; of the kernel's (on its channels; RQ_FILE: its file block) is looked at
; first: what it takes, its length when it is written whole, FL_ROOM pages
; when in parts and its program says (0: no pages, always there), against
; the pages free and those of a file it takes the place of. Without the
; room it is refused, IO_FULL, and that file stays.
open_write:
        jsr     find_name
        php                             ; (C clear: one of that name)
        lda     unit                    ; the kernel's channels only (15 has
        cmp     #UNIT_FILES - 1         ; no files)
        bcc     @room
        lda     position + RQ_FILE - RQ_POSITION + 1
        beq     @room                   ; no file block
        sta     r1+1
        lda     position + RQ_FILE - RQ_POSITION
        sta     r1
        ldy     #FL_MORE
        lda     (r1),y
        beq     @whole
        ldy     #FL_ROOM + 1
        lda     (r1),y
        tax
        dey
        lda     (r1),y
        jmp     @said
@whole:
        ldy     #RQ_LENGTH              ; its pages, the last one begun too
        lda     (r1),y
        cmp     #1
        iny
        lda     (r1),y
        adc     #0
        ldx     #0
        bcc     @said
        inx
@said:
        sta     need
        stx     need + 1
        jsr     blocks_free
        plp
        php
        bcs     @free
        lda     entry + E_LENGTH        ; and that file's
        cmp     #1
        lda     entry + E_LENGTH + 1
        adc     number
        sta     number
        lda     entry + E_LENGTH + 2
        adc     number + 1
        sta     number + 1
        bcs     @room                   ; more than can be counted
@free:
        lda     number
        cmp     need
        lda     number + 1
        sbc     need + 1
        bcs     @room
        plp
        lda     #IO_FULL
        sta     error
        rts
@room:
        plp
        bcs     @new
        lda     replace
        bne     @replace
        jmp     exists
@replace:
        jsr     delete_entry
@new:
        jsr     find_free
        bcc     @entry
        jmp     full
@entry:
        jsr     name_entry
        lda     #MODE_WRITE
        sta     c_mode
        sta     entry + E_OPEN
        jsr     entry_stash
        ldx     #2
@place:
        lda     ei,x
        sta     c_ei,x
        dex
        bpl     @place
        jmp     opened

; ------------------------------------------------------------------------
; Makes c a channel of unit's, at no page with no bytes.
; ------------------------------------------------------------------------
new_channel:
        ldx     #CHANNEL_SIZE - 1
        lda     #0
@field:
        sta     c,x
        dex
        bpl     @field
        lda     unit
        sta     c_unit
        rts

; ------------------------------------------------------------------------
; Opens the listing ("$") on channel c: written as a file first, as LOAD
; gives a drive's (a BASIC line a file, its pages its number), then read.
; ------------------------------------------------------------------------
open_list:
        ldx     #HEADER_LEN - 1
@header:
        lda     header,x
        sta     out,x
        dex
        bpl     @header
        ldx     #HEADER_LEN
        jsr     write_out

        jsr     walk_first
        bcs     @free
@entry:
        lda     entry + E_TYPE
        beq     @next
        jsr     list_entry
@next:
        jsr     walk_next
        bcc     @entry

@free:
        jsr     blocks_free
        ldx     #FREE_LEN - 1
@text:
        lda     free_text,x
        sta     out + 4,x
        dex
        bpl     @text
        ldx     #FREE_LEN + 4
        jsr     write_out

        ; Read from its start.
        lda     #0
        sta     c_at
        sta     done
        sta     done + 1
        lda     #MODE_LIST
        jmp     from_start

; ------------------------------------------------------------------------
; Counts the free pages (up to 65535) in number, and begins the listing's
; last line with them.
; ------------------------------------------------------------------------
blocks_free:
        jsr     x_size                  ; free units, times 16
        sta     number
        txa
        ldx     #4
@times:
        asl     number
        rol     a
        bcs     @most
        dex
        bne     @times
        tax
        lda     number
        clc
        adc     spare
        sta     number
        txa
        adc     spare + 1
        bcc     line_start
@most:
        lda     #$FF
        sta     number
        ; fall through

; ------------------------------------------------------------------------
; Puts a line's start (link, number, its high byte in A) into out.
; ------------------------------------------------------------------------
line_start:
        sta     number + 1
        sta     out + 3
        lda     number
        sta     out + 2
        lda     #1
        sta     out
        sta     out + 1
        rts

; ------------------------------------------------------------------------
; Writes the listing's line for the entry: its pages, its name in quotes,
; its type (after a * while it is being written).
; ------------------------------------------------------------------------
list_entry:
        lda     entry + E_LENGTH        ; its pages: its length / 256,
        cmp     #1                      ; rounded up
        lda     entry + E_LENGTH + 1
        adc     #0
        sta     number
        lda     entry + E_LENGTH + 2
        adc     #0
        jsr     line_start
        ldx     #4
        ldy     #' '                    ; narrower numbers, more spaces
        lda     number + 1
        bne     @name
        lda     number
        cmp     #100
        bcs     @one
        cmp     #10
        bcs     @two
        jsr     out_y
@two:
        jsr     out_y
@one:
        jsr     out_y
@name:
        jsr     out_quote
        ldy     #0
@char:
        lda     entry + E_NAME,y
        beq     @closed
        jsr     out_a
        iny
        cpy     #NAME_MAX
        bne     @char
@closed:
        jsr     out_quote
@pad:
        lda     #' '
        jsr     out_a
        iny
        cpy     #NAME_MAX + 1
        bcc     @pad
        lda     entry + E_OPEN
        beq     @type
        lda     #'*'
        sta     out - 1,x
@type:
        ldy     #2
@which:
        lda     types,y
        cmp     entry + E_TYPE
        beq     @this
        dey
        bne     @which
@this:
        tya
        sta     number
        asl
        adc     number                  ; times 3
        tay
        lda     type_text,y
        jsr     out_a
        lda     type_text + 1,y
        jsr     out_a
        lda     type_text + 2,y
        jsr     out_a
        lda     #0
        jsr     out_a
        ; fall through

; ------------------------------------------------------------------------
; Writes X bytes of out to channel c.
; ------------------------------------------------------------------------
write_out:
        stx     want
        lda     #0
        sta     want + 1
        lda     #<out
        sta     data
        lda     #>out
        sta     data + 1
        ; fall through

; ------------------------------------------------------------------------
; Writes want bytes from data to channel c, taking pages as needed; the
; disk full, the status says so and the rest is not written.
; ------------------------------------------------------------------------
write_data:
        lda     want
        ora     want + 1
        beq     @done
        lda     c_at                    ; 0: no page yet, or it is full
        bne     @room
        jsr     add_page
        bcs     @full
@room:
        jsr     n_room
        jsr     channel_args
        jsr     x_stash
        jsr     advance
        ldx     #c_left - v
        jsr     add_n
        bcc     write_data
        inc     c_left + 2
        jmp     write_data
@full:
        jmp     full
@done:
        rts

; Puts a quote, Y or A at X in out, and moves X on. Keep Y.
out_quote:
        lda     #'"'
        bne     out_a                   ; always
out_y:
        tya
out_a:
        sta     out,x
        inx
        rts

; ------------------------------------------------------------------------
; Reads up to want bytes from channel c into data; at the file's end
; error is IO_END.
; ------------------------------------------------------------------------
read_data:
        lda     c_left
        ora     c_left + 1
        ora     c_left + 2
        bne     @more
        jmp     at_end
@more:
        lda     want
        ora     want + 1
        beq     @done
        jsr     n_room
        lda     c_left + 2              ; no more than are left
        bne     @copy
        ldx     #c_left - v
        jsr     at_most
@copy:
        jsr     channel_args
        jsr     x_fetch
        jsr     advance
        php
        ldx     #c_left - v
        jsr     sub_n
        bcs     @counted
        dec     c_left + 2
@counted:
        plp
        bne     read_data
        ldx     #c_page - v             ; the page's end
        jsr     next_page
        jmp     read_data
@done:
        rts

; ------------------------------------------------------------------------
; n: the bytes up to channel c's page's end, no more than want; or
; (at_most) no more than the variable X.
; ------------------------------------------------------------------------
n_room:
        lda     #0
        sec
        sbc     c_at
        sta     n
        lda     #0
        rol                             ; 256 at a page's start
        sta     n + 1
        ldx     #want - v
at_most:
        lda     v,x
        cmp     n
        lda     v + 1,x
        sbc     n + 1
        bcs     no_change
        txa
        tay
        ldx     #n - v
        ; fall through

; ------------------------------------------------------------------------
; Copies the variable Y to the variable X. Keeps X, Y and C.
; ------------------------------------------------------------------------
copy_pair:
        lda     v,y
        sta     v,x
        lda     v + 1,y
        sta     v + 1,x
no_change:
        rts

; ------------------------------------------------------------------------
; The memory KEXT's arguments for n bytes between data and channel c's
; place.
; ------------------------------------------------------------------------
channel_args:
        ldy     #c_at - v
        jsr     reu_at
        lda     n
        ldx     n + 1
data_to_r0:
        ldy     data
        sty     r0
        ldy     data + 1
        sty     r0+1
        rts

; ------------------------------------------------------------------------
; n bytes went: data on, want down, done up, and channel c on in its page.
;
; @return Z  set at the page's end
; ------------------------------------------------------------------------
advance:
        ldx     #want - v
        jsr     sub_n
        ldx     #data - v
        jsr     add_n
        ldx     #done - v
        jsr     add_n
        lda     c_at
        clc
        adc     n
        sta     c_at
        rts

; Adds n to the variable X, or takes it from it. C as the addition and the
; subtraction leave it.
add_n:
        lda     v,x
        clc
        adc     n
        sta     v,x
        lda     v + 1,x
        adc     n + 1
        sta     v + 1,x
        rts
sub_n:
        lda     v,x
        sec
        sbc     n
        sta     v,x
        lda     v + 1,x
        sbc     n + 1
        sta     v + 1,x
        rts

; ------------------------------------------------------------------------
; IO_WRITE: to a file, or a command to unit 15.
; ------------------------------------------------------------------------
write:
        lda     unit
        cmp     #UNIT_COMMANDS
        bne     @file
        jsr     take_line
        jmp     do_line
@file:
        jsr     channel_in
        bcs     @done
        lda     c_mode
        cmp     #MODE_WRITE
        bne     @back
        jsr     write_data
@back:
        jmp     exchange
@done:
        rts

; ------------------------------------------------------------------------
; IO_CLOSE.
; ------------------------------------------------------------------------
close:
        lda     placed
        beq     close_channel
        lda     #0
        ldy     #RQ_PLACE + PLACE_SIZE - 1
@place:
        jsr     put
        dey
        cpy     #RQ_PLACE
        bcs     @place
        ; fall through

; ------------------------------------------------------------------------
; Closes unit's channel, if there is one: a file written gets its first
; page and length, the listing's pages are freed.
; ------------------------------------------------------------------------
close_channel:
        jsr     channel_in
        bcs     closed
        lda     c_mode
        cmp     #MODE_WRITE
        bcc     @free
        beq     @written
        jsr     free_written
        jmp     @free
@written:
        ldy     #c_ei - v
        jsr     fetch_entry
        ldx     #OLD_FIRST - E_FIRST - 1
@field:
        lda     c_first,x
        sta     entry + E_FIRST,x
        dex
        bpl     @field
        inx
        stx     entry + E_OPEN
        ldy     #c_ei - v
        jsr     stash_entry
@free:
        lda     #$FF
        sta     c_unit
        ; fall through

; ------------------------------------------------------------------------
; Exchanges c's fields with the ones at ch in channels: the channel worked
; on is in c between two calls.
; ------------------------------------------------------------------------
exchange:
        lda     ch
        clc
        adc     #CHANNELS * (CHANNEL_SIZE - 1)
        tay
        ldx     #CHANNEL_SIZE - 1
@field:
        lda     channels,y
        pha
        lda     c,x
        sta     channels,y
        pla
        sta     c,x
        .repeat CHANNELS
        dey
        .endrepeat
        dex
        bpl     @field
        clc
closed:
        rts

; ------------------------------------------------------------------------
; Finds unit's channel, and has it in c.
;
; @return C  clear when there is one
; ------------------------------------------------------------------------
channel_in:
        lda     unit
        jsr     channel_of
        bcc     exchange
        rts

; ------------------------------------------------------------------------
; Finds the channel whose unit is A ($FF: a free one).
;
; @return C  clear when there is one, ch it
; ------------------------------------------------------------------------
channel_of:
        ldx     #CHANNELS - 1
@channel:
        cmp     channels,x
        beq     @found
        dex
        bpl     @channel
        sec
        rts
@found:
        stx     ch
        clc
        rts

; ------------------------------------------------------------------------
; Copies the name or command given (data, want bytes, at most LINE_MAX)
; into line, a RETURN at its end taken off.
; ------------------------------------------------------------------------
take_line:
        jsr     data_to_r0
        ldx     want
        lda     want + 1
        bne     @most
        cpx     #LINE_MAX
        bcc     @length
@most:
        ldx     #LINE_MAX
@length:
        stx     line_len
        ldy     #0
        sty     line                    ; an empty name is not the last one
@char:
        cpy     line_len
        beq     @copied
        lda     (r0),y
        sta     line,y
        iny
        bne     @char
@copied:
        dey
        bmi     @done
        lda     line,y
        cmp     #13
        bne     @done
        sty     line_len
@done:
        rts

; ------------------------------------------------------------------------
; Reads what an open's name says: "@" to replace, a drive before a ":",
; the name, then ",P", ",S" or ",U" for the type and ",R" or ",W" for the
; mode, as a drive's DOS does. Unit 1 writes, others read; written, the
; type is PRG on units 0 and 1, else SEQ.
;
; @return C  set when it makes no sense
; ------------------------------------------------------------------------
parse_open:
        lda     #0
        sta     replace
        sta     type
        sta     mode
        ldy     #0
        lda     line
        cmp     #'@'
        bne     @drive
        inc     replace
        iny
@drive:
        sty     count
@colon:
        cpy     line_len
        beq     @name
        lda     line,y
        cmp     #','
        beq     @name
        iny
        cmp     #':'
        bne     @colon
        sty     count                       ; the name follows the ":"
@name:
        ldy     count
        jsr     take_name
        bcs     @bad
@option:
        cpy     line_len
        beq     @defaults
        lda     line,y
        cmp     #','
        bne     @bad
        iny
        cpy     line_len
        beq     @defaults
        lda     line,y
        iny
        cmp     #'R'
        beq     @mode
        cmp     #'W'
        beq     @mode
        ldx     #2
@type:
        cmp     types,x
        beq     @typed
        dex
        bpl     @type
@bad:
        sec
        rts
@mode:
        sta     mode
        jmp     @rest
@typed:
        sta     type
@rest:
        cpy     line_len                ; the rest of the word ("SEQ")
        beq     @defaults
        lda     line,y
        cmp     #','
        beq     @option
        iny
        bne     @rest

@defaults:
        ldx     unit
        lda     mode
        bne     @moded
        lda     #'R'
        cpx     #1
        bne     @set_mode
        lda     #'W'
@set_mode:
        sta     mode
@moded:
        lda     type
        bne     @good
        lda     #'P'
        cpx     #2
        bcc     @set_type
        lda     #'S'
@set_type:
        sta     type
@good:
        clc
        rts

; ------------------------------------------------------------------------
; Takes the name in line from Y on, up to a "," or "=" or its end, into
; fname. Y is left there.
;
; @return C  set when it is empty or too long
; ------------------------------------------------------------------------
take_name:
        ldx     #0
@char:
        cpy     line_len
        beq     @end
        lda     line,y
        cmp     #','
        beq     @end
        cmp     #'='
        beq     @end
        cpx     #NAME_MAX
        beq     @bad
        sta     fname,x
        inx
        iny
        bne     @char
@end:
        stx     flen
        cpx     #1
        bcc     @bad
        clc
        rts
@bad:
        sec
        rts

; ------------------------------------------------------------------------
; Does the command in line: S:NAME scratches, R:NEW=OLD renames, C:NEW=OLD
; copies (the drive's 0 before the ":" allowed); any other is all right.
; ------------------------------------------------------------------------
do_line:
        ldy     #0
@colon:
        cpy     line_len
        beq     @other
        lda     line,y
        iny
        cmp     #':'
        bne     @colon
        lda     line
        cmp     #'S'
        beq     scratch
        cmp     #'R'
        beq     rename
        cmp     #'C'
        bne     @other
        jmp     copy
@other:
        jmp     ok

; S:NAME: every file of the name (* and ? match any) scratched.
scratch:
        jsr     take_name
        bcs     bad_line
        lda     #0
        sta     count
@file:
        jsr     find_name
        bcs     @done
        jsr     delete_entry
        inc     count
        bne     @file
@done:
        lda     #st_scratched - texts
        sta     status
        lda     count
        ldx     #'0' - 1
@tens:
        inx
        sec
        sbc     #10
        bcs     @tens
        adc     #'0' + 10
        jmp     set_digits

; R:NEW=OLD.
rename:
        jsr     new_and_old
        jsr     name_entry_keep
        jsr     entry_stash
        jmp     ok

; ------------------------------------------------------------------------
; Reads "NEW=OLD" from line at Y, for rename and copy; when it makes no
; sense, there is a file NEW or none OLD, the status says so and they are
; not gone back to.
;
; @return fname  NEW; the entry OLD's
; ------------------------------------------------------------------------
new_and_old:
        jsr     take_name
        bcs     no_sense
        lda     line,y
        cmp     #'='
        bne     no_sense
        cpy     line_len
        bcs     no_sense
        iny
        jsr     swap_names              ; NEW kept in newname
        jsr     take_name
        bcs     no_sense
        jsr     swap_names
        jsr     find_name
        bcc     new_there
        jsr     swap_names
        jsr     find_name
        bcs     old_gone
        ; fall through

; Exchanges fname (and flen) with newname (and newlen).
swap_names:
        ldx     #NAME_MAX
@byte:
        lda     fname,x
        pha
        lda     newname,x
        sta     fname,x
        pla
        sta     newname,x
        dex
        bpl     @byte
        rts                             ; flen and newlen follow the names

no_sense:
        pla
        pla
bad_line:
        jmp     syntax
new_there:
        pla
        pla
        jmp     exists
old_gone:
        pla
        pla
        jmp     not_found

; ------------------------------------------------------------------------
; C:NEW=OLD: OLD's pages copied, through buf, to a new file NEW.
; ------------------------------------------------------------------------
copy:
        jsr     new_and_old
        ldx     #OLD_FIRST - 1
@keep:
        lda     entry,x
        sta     old,x
        dex
        bpl     @keep
        jsr     find_free
        bcs     @no_entry
        jsr     new_channel             ; c for the pages written
        jsr     name_entry
        ldx     #OLD_FIRST - 1
@fields:
        lda     old,x
        sta     entry,x
        dex
        bpl     @fields
        inx
        stx     entry + E_OPEN
        stx     old_at
@page:
        ldx     #old_page - v
        jsr     is_page
        bcc     @copied
        jsr     add_page
        bcs     @full
@piece:
        ldy     #old_at - v
        jsr     buf_args
        jsr     x_fetch
        ldy     #c_at - v
        jsr     buf_args
        jsr     x_stash
        lda     c_at
        eor     #PIECE
        sta     c_at
        sta     old_at
        bne     @piece
        ldx     #old_page - v
        jsr     next_page
        jmp     @page
@copied:
        ldx     #entry + E_FIRST - v
        ldy     #c_first - v
        jsr     copy_pair
        jsr     entry_stash
        jmp     ok
@full:
        jsr     free_written
@no_entry:
        jmp     full
        .assert PIECE = 128, error, "copy's two pieces a page"

; The memory KEXT's arguments for PIECE bytes between buf and the variable
; Y's place.
buf_args:
        lda     #<buf
        sta     r0
        lda     #>buf
        sta     r0+1
        jsr     reu_at
        lda     #PIECE
        ldx     #0
        rts

; ------------------------------------------------------------------------
; The entry, empty, given fname and type; name_entry_keep only the name.
; ------------------------------------------------------------------------
name_entry:
        jsr     clear_entry
        lda     type
        sta     entry + E_TYPE
name_entry_keep:
        ldx     #0
@char:
        lda     #0
        cpx     flen
        bcs     @put
        lda     fname,x
@put:
        sta     entry + E_NAME,x
        inx
        cpx     #NAME_MAX
        bne     @char
        rts

clear_entry:
        ldx     #ENTRY - 1
        lda     #0
@clear:
        sta     entry,x
        dex
        bpl     @clear
        rts

; ------------------------------------------------------------------------
; Scratches the entry: its pages freed, its type 0.
; ------------------------------------------------------------------------
delete_entry:
        ldy     #entry + E_FIRST - v
        jsr     free_chain
        lda     #0
        sta     entry + E_TYPE
        ; fall through

; ------------------------------------------------------------------------
; Writes the entry at ei and ep (stash_entry: at the variable Y's place), or
; (fetch_entry) reads it there.
; ------------------------------------------------------------------------
entry_stash:
        ldy     #ei - v
stash_entry:
        ldx     #entry - v
        lda     #ENTRY
        bne     stash                   ; always
fetch_entry:
        ldx     #entry - v
        lda     #ENTRY
        bne     fetch                   ; always

; ------------------------------------------------------------------------
; Copies between a variable and expansion memory: map_stash and map_fetch
; with the map, at map_at.
;
; @param A  how many bytes
; @param X  the variable
; @param Y  the variable that says where in expansion memory
; ------------------------------------------------------------------------
map_fetch:
        ldy     #map_at - v
fetch:
        clc
        bcc     either                 ; always
map_stash:
        ldy     #map_at - v
stash:
        sec
either:
        php
        pha
        txa
        clc
        adc     #<v
        sta     r0
        lda     #>v
        adc     #0
        sta     r0+1
        jsr     reu_at
        pla
        ldx     #0
        plp
        bcs     @stash
        jmp     x_fetch
@stash:
        jmp     x_stash

; ------------------------------------------------------------------------
; The memory KEXT's arguments for the variable Y's place: in the map
; (map_at), or its own address.
; ------------------------------------------------------------------------
reu_at:
        lda     #0
        tax
        cpy     #map_at - v
        bne     @own
        lda     map
        ldx     map + 1
@own:
        sta     r1
        stx     r1+1
        lda     v,y
        sta     r2
        lda     v + 1,y
        sta     r2+1
        lda     v + 2,y
        sta     r3
        rts

; ------------------------------------------------------------------------
; The directory's first entry, and the next: at ei and ep, read into entry.
;
; @return C  set when there is none (walk_next: page its last page; ei 0)
; ------------------------------------------------------------------------
walk_first:
        lda     #0
        sta     ei
        ldx     #ep - v
        ldy     #dir_first - v
        jsr     copy_pair
        jmp     walk_page

walk_next:
        lda     ei
        clc
        adc     #ENTRY
        sta     ei
        bcc     walk_read
        ldx     #page - v
        ldy     #ep - v
        jsr     copy_pair
        ldx     #ep - v
        jsr     next_page
walk_page:
        ldx     #ep - v
        jsr     is_page
        bcc     walk_none
walk_read:
        ldy     #ei - v
        jsr     fetch_entry
        clc
        rts
walk_none:
        sec
        rts

; ------------------------------------------------------------------------
; Finds the file called fname.
;
; @return C  clear when there is one: at ep, ei, in entry
; ------------------------------------------------------------------------
find_name:
        jsr     walk_first
        bcs     @done
@entry:
        lda     entry + E_TYPE
        beq     @next
        jsr     same_name
        bcc     @done
@next:
        jsr     walk_next
        bcc     @entry
@done:
        rts

; Tells whether entry is called fname (* matching the rest, ? a letter).
;
; @return C  clear when it is
same_name:
        ldy     #0
@char:
        cpy     flen
        beq     @end
        lda     fname,y
        cmp     #'*'
        beq     @same
        cmp     #'?'
        bne     @letter
        lda     entry + E_NAME,y
        beq     @differs
        bne     @on
@letter:
        cmp     entry + E_NAME,y
        bne     @differs
@on:
        iny
        bne     @char
@end:
        cpy     #NAME_MAX
        beq     @same
        lda     entry + E_NAME,y
        bne     @differs
@same:
        clc
        rts
@differs:
        sec
        rts

; ------------------------------------------------------------------------
; Finds an unused entry, adding a page to the directory when all are in
; use.
;
; @return C  clear when there is one (at ei, ep); set when the disk is full
; ------------------------------------------------------------------------
find_free:
        jsr     walk_first
        bcs     @add
@entry:
        lda     entry + E_TYPE
        beq     @found
        jsr     walk_next
        bcc     @entry
@add:
        ldx     #last - v
        ldy     #page - v
        jsr     copy_pair
        jsr     take_page
        bcs     @done
        ldx     #ep - v
        ldy     #page - v
        jsr     copy_pair
        jsr     clear_entry             ; all its entries unused
@unused:
        jsr     entry_stash
        lda     ei
        clc
        adc     #ENTRY
        sta     ei
        bne     @unused
        ldy     #ep - v
        ldx     #dir_first - v
        jsr     is_page
        bcc     @first
        ldx     #nx - v
        jsr     copy_pair
        ldx     #last - v
        jsr     put_next
@found:
        clc
@done:
        rts
@first:
        jmp     copy_pair               ; (C clear)

; ------------------------------------------------------------------------
; Takes a page for channel c: its first, or the one after the page it is
; at.
;
; @return C  clear when there is one, c_page it; set when the disk is full
; ------------------------------------------------------------------------
add_page:
        jsr     take_page
        bcs     @done
        ldy     #page - v
        ldx     #c_page - v
        jsr     is_page
        bcs     @link
        ldx     #c_first - v
        jsr     copy_pair
        jmp     @at
@link:
        ldx     #nx - v
        jsr     copy_pair
        ldx     #c_page - v
        jsr     put_next
@at:
        ldx     #c_page - v
        ldy     #page - v
        jsr     copy_pair
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Takes a free page, END its next: from the unit last taken from, another
; of the RAM disk's, or a new unit.
;
; @return C  clear when there is one: page it; set when the disk is full
; ------------------------------------------------------------------------
take_page:
        lda     spare
        ora     spare + 1
        beq     @new
        ldx     #u - v
        ldy     #hint - v
        jsr     copy_pair
        jsr     get_ours
        jsr     has_room
        bcc     @unit
        jsr     find_unit
        bcc     @unit
@new:
        lda     #1
        ldx     #0
        ldy     #OWNER_SYSTEM
        jsr     x_alloc
        bcs     @done
        sta     u
        stx     u + 1
        lda     #1
        jsr     set_ours
        lda     spare
        clc
        adc     #16
        sta     spare
        bcc     @unit
        inc     spare + 1

@unit:
        ldy     #u - v
        ldx     #hint - v
        jsr     copy_pair
        ldx     #page - v               ; its first page: u * 16
        jsr     copy_pair
        ldy     #4
@times:
        asl     page
        rol     page + 1
        dey
        bne     @times
        jsr     next_at                 ; its pages' nexts
        lda     #TAKE
        ldx     #line - v
        jsr     map_fetch
        ldx     #$FE
@free:
        inx
        inx
        lda     line,x
        ora     line + 1,x
        bne     @free                   ; (the unit has one)
        sta     nx + 1
        txa
        lsr
        ora     page
        sta     page
        lda     #END
        sta     nx
        ldx     #page - v
        jsr     put_next
        jsr     get_ours
        clc
        adc     #1
        jsr     set_ours
        lda     spare
        bne     @less
        dec     spare + 1
@less:
        dec     spare
        clc
@done:
        rts

; Tells whether a unit of state A has a free page (1 to 16).
;
; @return C  clear when it has
has_room:
        sec
        sbc     #1
        cmp     #16
        rts

; ------------------------------------------------------------------------
; Finds a unit of the RAM disk's with a free page, reading TAKE states at a
; time.
;
; @return C  clear when there is one: u it
; ------------------------------------------------------------------------
find_unit:
        lda     #0
        sta     u
        sta     u + 1
@piece:
        jsr     ours_map_at
        lda     #TAKE
        ldx     #line - v
        jsr     map_fetch
        ldx     #0
@unit:
        lda     u                       ; past the last unit: none
        cmp     total
        lda     u + 1
        sbc     total + 1
        bcs     @none
        lda     line,x
        jsr     has_room
        bcc     @none                   ; this one
        inc     u
        bne     @on
        inc     u + 1
@on:
        inx
        cpx     #TAKE
        bne     @unit
        beq     @piece                  ; always
@none:
        rts
        .assert TAKE = 32 && TAKE <= LINE_MAX, error, "a unit's nexts, in line"

; ------------------------------------------------------------------------
; Frees the pages of the chain from the page in the variable Y on
; (free_written: channel c's); a unit with none in use goes back to the
; memory KEXT.
; ------------------------------------------------------------------------
free_written:
        ldy     #c_first - v
free_chain:
        ldx     #page - v
        jsr     copy_pair
        jsr     is_page                 ; 0 or END: done
        bcc     @done
        ldx     #other - v
        ldy     #page - v
        jsr     copy_pair
        jsr     next_page
        lda     #0
        sta     nx
        sta     nx + 1
        ldx     #page - v
        jsr     put_next
        ldx     #u - v
        ldy     #page - v
        jsr     copy_pair
        ldx     #4
@unit:
        lsr     u + 1
        ror     u
        dex
        bne     @unit
        jsr     get_ours
        sec
        sbc     #1
        cmp     #1
        bne     @used
        lda     #0                      ; none in use: back
@used:
        jsr     set_ours
        lda     state
        bne     @count
        lda     u
        ldx     u + 1
        jsr     x_free
        lda     spare                   ; this page more, the unit's 16 less
        sec
        sbc     #15
        sta     spare
        bcs     @next
        dec     spare + 1
        jmp     @next
@count:
        inc     spare
        bne     @next
        inc     spare + 1
@next:
        ldy     #other - v
        jmp     free_chain
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the variable X is a page: not 0 or END. Keeps X and Y.
;
; @return C  set when it is
; ------------------------------------------------------------------------
is_page:
        lda     v,x
        cmp     #16
        lda     v + 1,x
        sbc     #0
        rts

; ------------------------------------------------------------------------
; The map: a page's next, and unit u's state.
; ------------------------------------------------------------------------

; Moves the variable X, a page, on to its next.
next_page:
        jsr     next_of                 ; (keeps X)
        lda     #2
        jmp     map_fetch

; Makes nx the next of the page in the variable X.
put_next:
        jsr     next_of
        ldx     #nx - v
        lda     #2
        jmp     map_stash

; map_at: where the next of page (next_of: the variable X) is, its number
; times 2.
next_at:
        ldx     #page - v
next_of:
        lda     v,x
        asl
        sta     map_at
        lda     v + 1,x
        rol
        sta     map_at + 1
        lda     #0
        rol
        sta     map_at + 2
        rts

; @return A  u's state, also in state
get_ours:
        jsr     ours_map_at
        lda     #1
        ldx     #state - v
        jsr     map_fetch
        lda     state
        rts

; @param A  u's state
set_ours:
        sta     state
        jsr     ours_map_at
        lda     #1
        ldx     #state - v
        jmp     map_stash

; map_at: where u's state is, ours_at + u.
ours_map_at:
        lda     ours_at
        clc
        adc     u
        sta     map_at
        lda     ours_at + 1
        adc     u + 1
        sta     map_at + 1
        lda     ours_at + 2
        adc     #0
        sta     map_at + 2
        rts
