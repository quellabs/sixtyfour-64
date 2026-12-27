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

ramdisk_start   = start
ramdisk_request = take_request

        .segment "TAG"

        EXTENSION KIND_STORAGE, 1, 0, KIND_MEMORY, start, 0, 0, take_request, 0, 0, 0, "RAMDISK"

        .segment "RODATA"

used:           .byte 3 * XM_SIZE, 3 * XM_ALLOC, 3 * XM_FREE
                .byte 3 * XM_STASH, 3 * XM_FETCH

st_ok:          .byte "00, OK,00,00", 13, 0
st_syntax:      .byte "30,SYNTAX ERROR,00,00", 13, 0
st_not_found:   .byte "62,FILE NOT FOUND,00,00", 13, 0
st_exists:      .byte "63,FILE EXISTS,00,00", 13, 0
st_no_channel:  .byte "70,NO CHANNEL,00,00", 13, 0
st_full:        .byte "72,DISK FULL,00,00", 13, 0
SCRATCHED_LEN   = 20
scratched:      .byte "01, FILES SCRATCHED,"  ; SCRATCHED_LEN

header:         .byte $01, $04, $01, $01, 0, 0, $12, '"', "REU             "
                .byte '"', " 64 2A", 0
HEADER_LEN      = * - header
free_text:      .byte "BLOCKS FREE.", 0, 0, 0
FREE_LEN        = * - free_text
type_text:      .byte "PRGSEQUSR"
types:          .byte "PSU"

        .segment "BSS"

xm:         .res 3 * XM_USED    ; a JMP to each entry used
total:      .res 2              ; the REU's units
ours_at:    .res 3              ; where in the map the units' states start
map:        .res 2              ; the map's handle
dir_first:  .res 2              ; the directory's first page, or 0
spare:      .res 2              ; free pages in the RAM disk's units
hint:       .res 2              ; the unit a page was last taken from

; Map access.
moff:       .res 3              ; an offset in the map
p:          .res 2              ; a page
u:          .res 2              ; a unit
nx:         .res 2              ; a page's next
ob:         .res 1              ; a unit's state
pg:         .res 2              ; page_args': the page
po:         .res 1              ; and the offset in it
t:          .res 2
last:       .res 2
size:       .res 3              ; start's

; The request.
unit:       .res 1
placed:     .res 1              ; its UNIT_PLACE and UNIT_AT
data:       .res 2              ; where its data go or come from, on
want:       .res 2              ; how many bytes are still to go
done:       .res 2              ; how many went
n:          .res 2              ; bytes this time
error:      .res 1
status:     .res 2              ; the status text

; The directory entry worked on.
ep:         .res 2              ; its page
ei:         .res 1              ; its offset in the page
entry:      .res ENTRY

; The name or command given, and what it says.
line:       .res LINE_MAX
line_len:   .res 1
fname:      .res NAME_MAX
flen:       .res 1
newname:    .res NAME_MAX
newlen:     .res 1
replace:    .res 1
need:       .res 2              ; the pages a file to be written takes
mode:       .res 1
type:       .res 1
count:      .res 1

; The channels.
ch:         .res 1              ; the one worked on
ch_unit:    .res CHANNELS       ; its unit, $FF when free
ch_mode:    .res CHANNELS
ch_page_lo: .res CHANNELS       ; the page it is at (writing: 0 for none)
ch_page_hi: .res CHANNELS
ch_off:     .res CHANNELS       ; where in it
ch_left0:   .res CHANNELS       ; reading: the bytes left; writing: those
ch_left1:   .res CHANNELS       ; written
ch_left2:   .res CHANNELS
ch_first_lo: .res CHANNELS      ; its first page, 0 for none
ch_first_hi: .res CHANNELS
ch_ep_lo:   .res CHANNELS       ; writing: its directory entry
ch_ep_hi:   .res CHANNELS
ch_ei:      .res CHANNELS

; Copying.
src:        .res 2
old_type:   .res 1
old_first:  .res 2
old_length: .res 3
new_first:  .res 2
prev:       .res 2

out:        .res 48             ; a line of the listing
status_buf: .res 28             ; the status of a scratch
buf:        .res 256            ; a page

        .segment "CODE"

; ------------------------------------------------------------------------
; Finds the memory KEXT, of a version that lends pages, and makes a
; JMP to each of its entries used.
;
; @return C  set when there is none
; ------------------------------------------------------------------------
find_kext:
        lda     #KIND_MEMORY
        jsr     kext_find
        bcs     @no
        cpy     #XM_VERSION
        bcc     @no
        sta     t
        stx     t + 1
        ldx     #0
        ldy     #0
@entry:
        lda     #$4C                    ; JMP
        sta     xm,y
        lda     used,x
        clc
        adc     t
        sta     xm + 1,y
        lda     t + 1
        adc     #0
        sta     xm + 2,y
        iny
        iny
        iny
        inx
        cpx     #XM_USED
        bne     @entry
        clc
        rts
@no:
        sec
        rts

; ------------------------------------------------------------------------
; Starts it: finds the memory KEXT, takes device 16, makes the map, all
; 0, its size the REU's units times 33 (2 bytes a page, 1 a unit). An
; empty disk.
;
; @return C  set when there is no memory KEXT, device 16 is taken, or
;            there is no room for the map
; ------------------------------------------------------------------------
start:
        jsr     find_kext
        bcs     @declined
        lda     #16                     ; its device (given back with it
        jsr     device_take             ; when the start fails)
        bcc     @kext
@declined:
        rts
@kext:
        ldx     #CHANNELS - 1
        lda     #$FF
@channel:
        sta     ch_unit,x
        dex
        bpl     @channel
        lda     #0
        sta     dir_first
        sta     dir_first + 1
        sta     spare
        sta     spare + 1
        sta     hint
        sta     hint + 1
        jsr     status_ok

        jsr     x_size
        lda     r0
        sta     total
        sta     ours_at
        lda     r0 + 1
        sta     total + 1
        sta     ours_at + 1
        lda     #0
        sta     ours_at + 2
        ldx     #5                      ; 32 bytes a unit's pages
@times:
        asl     ours_at
        rol     ours_at + 1
        rol     ours_at + 2
        dex
        bne     @times

        ; Its units: (ours_at + total + 4095) / 4096.
        lda     ours_at
        clc
        adc     total
        sta     size
        lda     ours_at + 1
        adc     total + 1
        sta     size + 1
        lda     ours_at + 2
        adc     #0
        sta     size + 2
        lda     size
        clc
        adc     #$FF
        lda     size + 1
        adc     #$0F
        sta     size + 1
        lda     size + 2
        adc     #0
        sta     size + 2
        ldx     #4
@units:
        lsr     size + 2
        ror     size + 1
        dex
        bne     @units
        lda     size + 1
        ldx     size + 2
        ldy     #OWNER_SYSTEM
        jsr     x_alloc
        bcs     @done
        sta     map
        stx     map + 1

        ; Cleared a page at a time: its units times 16.
        jsr     zero_buf
        lda     #0
        sta     moff
        sta     moff + 1
        sta     moff + 2
        ldx     #4
@pages:
        asl     size + 1
        rol     size + 2
        dex
        bne     @pages
@clear:
        jsr     buf_to_r0
        lda     #0
        ldx     #1
        jsr     map_stash
        inc     moff + 1
        bne     @counted
        inc     moff + 2
@counted:
        lda     size + 1
        bne     @less
        dec     size + 2
@less:
        dec     size + 1
        lda     size + 1
        ora     size + 2
        bne     @clear
        clc
@done:
        rts

; ------------------------------------------------------------------------
; A request: done at once, and replied to.
;
; @param A  the request, low byte (X high byte; 0: none, requests are
;           cancelled)
; ------------------------------------------------------------------------
take_request:
        cpx     #0
        bne     @request
        rts                             ; cancelled: none waits here
@request:
        sta     get + 1
        stx     get + 2
        sta     put + 1
        stx     put + 2
        lda     #0
        sta     done
        sta     done + 1
        sta     error
        ldy     #RQ_UNIT
        jsr     get
        and     #<~UNIT_FAST
        jsr     put
        tax
        and     #%00001111
        sta     unit
        txa
        and     #UNIT_PLACE | UNIT_AT
        sta     placed
        ldy     #RQ_DATA
        jsr     get
        sta     data
        iny
        jsr     get
        sta     data + 1
        ldy     #RQ_LENGTH
        jsr     get
        sta     want
        iny
        jsr     get
        sta     want + 1
        ldy     #RQ_COMMAND
        jsr     get
        cmp     #IO_OPEN
        bne     :+
        lda     placed
        bne     @refused
        jmp     open
:       cmp     #IO_READ
        bne     :+
        jmp     read
:       cmp     #IO_WRITE
        bne     :+
        jmp     write
:       cmp     #IO_CLOSE
        bne     :+
        jmp     close
:
@refused:
        lda     #IO_BAD_COMMAND
        sta     error
        ; fall through

; ------------------------------------------------------------------------
; Replies to the request: RQ_ACTUAL done, RQ_ERROR error.
; ------------------------------------------------------------------------
reply:
        lda     done
        ldy     #RQ_ACTUAL
        jsr     put
        lda     done + 1
        iny
        jsr     put
        lda     error
        ldy     #RQ_ERROR
        jsr     put
        lda     get + 1
        ldx     get + 2
        jmp     io_reply

; The request's byte Y, read and written (the request's address is
; written into them).
get:    lda     $FFFF,y
        rts
put:    sta     $FFFF,y
        rts

; ------------------------------------------------------------------------
; IO_OPEN: a file, the listing, or on unit 15 a command.
; ------------------------------------------------------------------------
open:
        jsr     take_line
        lda     unit
        cmp     #UNIT_COMMANDS
        bne     @file
        jmp     command
@file:
        jsr     find_channel
        bcs     @free
        jsr     close_channel           ; opened again: the old one closed
@free:
        lda     #$FF
        jsr     channel_of
        bcc     @channel
        lda     #<st_no_channel
        ldx     #>st_no_channel
        jmp     status_reply
@channel:
        stx     ch
        lda     line
        cmp     #'$'
        bne     @named
        jmp     open_list
@named:
        jsr     parse_open
        bcc     @parsed
        jmp     syntax
@parsed:
        lda     mode
        cmp     #'W'
        beq     open_write

        ; Reading: from its first page.
        jsr     find_name
        bcc     @found
        jmp     not_found
@found:
        ldx     ch
        lda     #MODE_READ
        jsr     channel_open
        lda     entry + E_FIRST
        sta     ch_page_lo,x
        lda     entry + E_FIRST + 1
        sta     ch_page_hi,x
        lda     entry + E_LENGTH
        sta     ch_left0,x
        lda     entry + E_LENGTH + 1
        sta     ch_left1,x
        lda     entry + E_LENGTH + 2
        sta     ch_left2,x
        jmp     ok_reply

; Writing: its entry made now, marked open, its pages as written. A file
; of the kernel's (on its channels; RQ_FILE: its file block) is looked at first: what it
; takes, its length when it is written whole, FL_ROOM pages when in
; parts and its program says, against the pages free and those of a
; file it takes the place of. Without the room it is refused, IO_FULL,
; and that file stays.
open_write:
        jsr     find_name
        php                             ; (C clear: one of that name)
        lda     unit                    ; the kernel's channels only
        cmp     #UNIT_FILES - 1
        bcc     @room
        cmp     #UNIT_FILES + 1
        bcs     @room
        ldy     #RQ_FILE + 1
        jsr     get
        beq     @room                   ; no file block
        sta     r1+1
        dey
        jsr     get
        sta     r1
        ldy     #FL_MORE
        lda     (r1),y
        beq     @whole
        ldy     #FL_ROOM + 1
        lda     (r1),y
        sta     need + 1
        dey
        lda     (r1),y
        sta     need
        ora     need + 1
        bne     @said
        beq     @room                   ; always: in parts, and not known
@whole:
        ldy     #RQ_LENGTH              ; its pages, the last one begun too
        lda     (r1),y
        cmp     #1
        iny
        lda     (r1),y
        adc     #0
        sta     need
        lda     #0
        rol     a
        sta     need + 1
@said:
        jsr     blocks_free             ; (t: the pages free)
        plp
        php
        bcs     @free
        lda     entry + E_LENGTH        ; and that file's
        cmp     #1
        lda     entry + E_LENGTH + 1
        adc     t
        sta     t
        lda     entry + E_LENGTH + 2
        adc     t + 1
        sta     t + 1
        bcs     @room                   ; more than can be counted
@free:
        lda     t
        cmp     need
        lda     t + 1
        sbc     need + 1
        bcs     @room
        plp
        lda     #IO_FULL
        sta     error
        jmp     reply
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
        lda     #1
        sta     entry + E_OPEN
        jsr     entry_stash
        ldx     ch
        lda     #MODE_WRITE
        jsr     channel_open
        lda     ep
        sta     ch_ep_lo,x
        lda     ep + 1
        sta     ch_ep_hi,x
        lda     ei
        sta     ch_ei,x
        jmp     ok_reply

; ------------------------------------------------------------------------
; Makes channel ch (in X) unit's, in mode A, at no page with no bytes.
; Keeps X.
; ------------------------------------------------------------------------
channel_open:
        sta     ch_mode,x
        lda     unit
        sta     ch_unit,x
        lda     #0
        sta     ch_page_lo,x
        sta     ch_page_hi,x
        sta     ch_off,x
        sta     ch_left0,x
        sta     ch_left1,x
        sta     ch_left2,x
        sta     ch_first_lo,x
        sta     ch_first_hi,x
        rts

; ------------------------------------------------------------------------
; Opens the listing ("$") on channel ch: written as a file first, as LOAD
; gives a drive's (a BASIC line a file, its pages its number), then read.
; ------------------------------------------------------------------------
open_list:
        ldx     ch
        lda     #MODE_WRITE
        jsr     channel_open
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
        ldx     ch
        lda     #MODE_LIST
        sta     ch_mode,x
        lda     ch_first_lo,x
        sta     ch_page_lo,x
        lda     ch_first_hi,x
        sta     ch_page_hi,x
        lda     #0
        sta     ch_off,x
        sta     done
        sta     done + 1
        jmp     ok_reply

; ------------------------------------------------------------------------
; Puts the line start (link, the number t) into out.
; ------------------------------------------------------------------------
line_start:
        lda     #1
        sta     out
        sta     out + 1
        lda     t
        sta     out + 2
        lda     t + 1
        sta     out + 3
        rts

; ------------------------------------------------------------------------
; The listing's last line's start: the free pages (up to 65535).
; ------------------------------------------------------------------------
blocks_free:
        jsr     x_size                  ; free units, times 16
        sta     t
        stx     t + 1
        cpx     #$10
        bcs     @most
        ldx     #4
@times:
        asl     t
        rol     t + 1
        dex
        bne     @times
        lda     t
        clc
        adc     spare
        sta     t
        lda     t + 1
        adc     spare + 1
        sta     t + 1
        bcc     line_start
@most:
        lda     #$FF
        sta     t
        sta     t + 1
        bne     line_start              ; always

; ------------------------------------------------------------------------
; Writes the listing's line for the entry: its pages, its name in quotes,
; its type (after a * while it is being written).
; ------------------------------------------------------------------------
list_entry:
        ; Its pages: its length / 256, rounded up.
        lda     entry + E_LENGTH + 1
        sta     t
        lda     entry + E_LENGTH + 2
        sta     t + 1
        lda     entry + E_LENGTH
        beq     @pages
        inc     t
        bne     @pages
        inc     t + 1
@pages:
        jsr     line_start
        ldx     #4
        lda     #' '                    ; narrower numbers, more spaces
        ldy     t + 1
        bne     @name
        ldy     t
        cpy     #100
        bcs     @one
        cpy     #10
        bcs     @two
        sta     out,x
        inx
@two:
        sta     out,x
        inx
@one:
        sta     out,x
        inx
@name:
        lda     #'"'
        sta     out,x
        inx
        ldy     #0
@char:
        lda     entry + E_NAME,y
        beq     @closed
        sta     out,x
        inx
        iny
        cpy     #NAME_MAX
        bne     @char
@closed:
        lda     #'"'
        sta     out,x
        inx
@pad:
        lda     #' '
        sta     out,x
        inx
        iny
        cpy     #NAME_MAX + 1
        bcc     @pad
        lda     entry + E_OPEN
        beq     @type
        lda     #'*'
        sta     out - 1,x
@type:
        ldy     #0
@which:
        lda     types,y
        cmp     entry + E_TYPE
        beq     @this
        iny
        cpy     #2
        bcc     @which
@this:
        tya
        sta     t
        asl
        adc     t                       ; times 3
        tay
        lda     type_text,y
        sta     out,x
        lda     type_text + 1,y
        sta     out + 1,x
        lda     type_text + 2,y
        sta     out + 2,x
        lda     #0
        sta     out + 3,x
        inx
        inx
        inx
        inx
        ; fall through

; ------------------------------------------------------------------------
; Writes X bytes of out to channel ch.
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
; Writes want bytes from data to channel ch, taking pages as needed; the
; disk full, the status says so and the rest is not written.
; ------------------------------------------------------------------------
write_data:
        lda     want
        ora     want + 1
        bne     @more
        rts
@more:
        ldx     ch
        lda     ch_page_lo,x
        ora     ch_page_hi,x
        bne     @have
        jsr     take_page               ; its first
        bcc     @far5
        jmp     @full
@far5:
        ldx     ch
        lda     p
        sta     ch_page_lo,x
        sta     ch_first_lo,x
        lda     p + 1
        sta     ch_page_hi,x
        sta     ch_first_hi,x
        jmp     @room
@have:
        lda     ch_off,x
        bne     @room
        jsr     take_page               ; the page full: the next, linked
        bcs     @full
        lda     p
        sta     t
        lda     p + 1
        sta     t + 1
        ldx     ch
        lda     ch_page_lo,x
        sta     p
        lda     ch_page_hi,x
        sta     p + 1
        lda     t
        ldx     t + 1
        jsr     set_next
        ldx     ch
        lda     t
        sta     ch_page_lo,x
        lda     t + 1
        sta     ch_page_hi,x
@room:
        jsr     n_room
        jsr     channel_args
        ldx     n + 1
        jsr     x_stash
        jsr     advance
        ldx     ch
        lda     ch_left0,x
        clc
        adc     n
        sta     ch_left0,x
        lda     ch_left1,x
        adc     n + 1
        sta     ch_left1,x
        lda     ch_left2,x
        adc     #0
        sta     ch_left2,x
        lda     ch_off,x                ; 0 again when the page is full
        clc
        adc     n
        sta     ch_off,x
        jmp     write_data
@full:
        lda     #<st_full
        ldx     #>st_full
        jmp     set_status

; ------------------------------------------------------------------------
; Reads up to want bytes from channel ch into data; at the file's end
; error is IO_END.
; ------------------------------------------------------------------------
read_data:
        lda     want
        ora     want + 1
        bne     @far4
        jmp     @done
@far4:
        ldx     ch
        lda     ch_left0,x
        ora     ch_left1,x
        ora     ch_left2,x
        bne     @far3
        jmp     @end
@far3:
        jsr     n_room
        lda     ch_left2,x              ; no more than are left
        ora     ch_left1,x
        bne     @copy
        lda     n + 1
        bne     @left                   ; 256, more than are left
        lda     ch_left0,x
        cmp     n
        bcs     @copy
@left:
        lda     ch_left0,x
        sta     n
        lda     #0
        sta     n + 1
@copy:
        jsr     channel_args
        ldx     n + 1
        jsr     x_fetch
        jsr     advance
        ldx     ch
        lda     ch_left0,x
        sec
        sbc     n
        sta     ch_left0,x
        lda     ch_left1,x
        sbc     n + 1
        sta     ch_left1,x
        lda     ch_left2,x
        sbc     #0
        sta     ch_left2,x
        lda     ch_off,x
        clc
        adc     n
        sta     ch_off,x
        bcs     @next                   ; past the page's end
        lda     n + 1
        beq     read_data               ; not a whole page
@next:
        lda     ch_page_lo,x
        sta     p
        lda     ch_page_hi,x
        sta     p + 1
        jsr     get_next
        ldx     ch
        sta     ch_page_lo,x
        lda     nx + 1
        sta     ch_page_hi,x
        jmp     read_data
@done:
        ldx     ch
        lda     ch_left0,x
        ora     ch_left1,x
        ora     ch_left2,x
        bne     @more
@end:
        lda     #IO_END
        sta     error
@more:
        rts

; ------------------------------------------------------------------------
; n: the bytes up to channel X's page's end, no more than want. Keeps X.
; ------------------------------------------------------------------------
n_room:
        lda     ch_off,x
        beq     @page
        eor     #$FF
        clc
        adc     #1
        sta     n
        lda     #0
        sta     n + 1
        beq     @least                  ; always
@page:
        sta     n
        lda     #1
        sta     n + 1
@least:
        lda     want + 1
        cmp     n + 1
        bcc     @want
        bne     @done
        lda     want
        cmp     n
        bcs     @done
@want:
        lda     want
        sta     n
        lda     want + 1
        sta     n + 1
@done:
        rts

; ------------------------------------------------------------------------
; The memory KEXT's arguments for n bytes between data and channel X's place.
;
; @return A  n's low byte
; ------------------------------------------------------------------------
channel_args:
        lda     ch_page_lo,x
        sta     pg
        lda     ch_page_hi,x
        sta     pg + 1
        lda     ch_off,x
        sta     po
        jsr     page_args
        lda     data
        sta     r0
        lda     data + 1
        sta     r0 + 1
        lda     n
        rts

; ------------------------------------------------------------------------
; n bytes went: data on, want down, done up.
; ------------------------------------------------------------------------
advance:
        lda     data
        clc
        adc     n
        sta     data
        lda     data + 1
        adc     n + 1
        sta     data + 1
        lda     done
        clc
        adc     n
        sta     done
        lda     done + 1
        adc     n + 1
        sta     done + 1
        lda     want
        sec
        sbc     n
        sta     want
        lda     want + 1
        sbc     n + 1
        sta     want + 1
        rts

; ------------------------------------------------------------------------
; IO_READ: from a file, or the status from unit 15.
; ------------------------------------------------------------------------
read:
        lda     unit
        cmp     #UNIT_COMMANDS
        beq     read_status
        jsr     find_channel
        bcs     @end
        stx     ch
        lda     ch_mode,x
        cmp     #MODE_WRITE
        beq     @end
        jsr     read_data
        jmp     reply
@end:
        lda     #IO_END
        sta     error
        jmp     reply

; The status, up to want bytes; then it is 00, OK again.
read_status:
        lda     status
        sta     r1
        lda     status + 1
        sta     r1 + 1
        lda     data
        sta     r0
        lda     data + 1
        sta     r0 + 1
        ldx     want
        lda     want + 1
        beq     @most
        ldx     #$FF
@most:
        stx     n
        ldy     #0
@char:
        cpy     n
        beq     @end
        lda     (r1),y
        beq     @end
        sta     (r0),y
        iny
        bne     @char
@end:
        sty     done
        lda     #IO_END
        sta     error
        jsr     status_ok
        jmp     reply

; ------------------------------------------------------------------------
; IO_WRITE: to a file, or a command to unit 15.
; ------------------------------------------------------------------------
write:
        lda     unit
        cmp     #UNIT_COMMANDS
        bne     @file
        jsr     take_line
        jmp     command
@file:
        jsr     find_channel
        bcs     @done
        stx     ch
        lda     ch_mode,x
        cmp     #MODE_WRITE
        bne     @done
        jsr     write_data
@done:
        jmp     reply

; ------------------------------------------------------------------------
; IO_CLOSE.
; ------------------------------------------------------------------------
close:
        lda     placed
        beq     @unplaced
        lda     #0
        ldy     #RQ_PLACE + PLACE_SIZE - 1
@place:
        jsr     put
        dey
        cpy     #RQ_PLACE
        bcs     @place
@unplaced:
        lda     unit
        cmp     #UNIT_COMMANDS
        beq     @done
        jsr     find_channel
        bcs     @done
        jsr     close_channel
@done:
        jmp     reply

; ------------------------------------------------------------------------
; Closes channel X: a file written gets its first page and length, the
; listing's pages are freed.
; ------------------------------------------------------------------------
close_channel:
        stx     ch
        lda     ch_mode,x
        cmp     #MODE_WRITE
        beq     @written
        cmp     #MODE_LIST
        bne     @free
        lda     ch_first_lo,x
        sta     p
        lda     ch_first_hi,x
        sta     p + 1
        jsr     free_chain
        jmp     @free
@written:
        lda     ch_ep_lo,x
        sta     ep
        lda     ch_ep_hi,x
        sta     ep + 1
        lda     ch_ei,x
        sta     ei
        jsr     entry_fetch
        ldx     ch
        lda     ch_first_lo,x
        sta     entry + E_FIRST
        lda     ch_first_hi,x
        sta     entry + E_FIRST + 1
        lda     ch_left0,x
        sta     entry + E_LENGTH
        lda     ch_left1,x
        sta     entry + E_LENGTH + 1
        lda     ch_left2,x
        sta     entry + E_LENGTH + 2
        lda     #0
        sta     entry + E_OPEN
        jsr     entry_stash
@free:
        ldx     ch
        lda     #$FF
        sta     ch_unit,x
        rts

; ------------------------------------------------------------------------
; Finds the channel of unit.
;
; @return C  clear when there is one, X it
; ------------------------------------------------------------------------
find_channel:
        lda     unit
        ; fall through

; Finds the channel whose unit is A ($FF: a free one).
channel_of:
        ldx     #CHANNELS - 1
@channel:
        cmp     ch_unit,x
        beq     @found
        dex
        bpl     @channel
        sec
        rts
@found:
        clc
        rts

; ------------------------------------------------------------------------
; Copies the name or command given (data, want bytes, at most LINE_MAX)
; into line, a RETURN at its end taken off.
; ------------------------------------------------------------------------
take_line:
        lda     data
        sta     r0
        lda     data + 1
        sta     r0 + 1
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
        sty     t
@colon:
        cpy     line_len
        beq     @name
        lda     line,y
        cmp     #','
        beq     @name
        iny
        cmp     #':'
        bne     @colon
        sty     t                       ; the name follows the ":"
@name:
        ldy     t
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
        lda     mode
        bne     @moded
        ldx     #'R'
        lda     unit
        cmp     #1
        bne     @set_mode
        ldx     #'W'
@set_mode:
        stx     mode
@moded:
        lda     mode
        cmp     #'W'
        bne     @good
        lda     type
        bne     @good
        ldx     #'S'
        lda     unit
        cmp     #2
        bcs     @set_type
        ldx     #'P'
@set_type:
        stx     type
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
; A command, from line: S:NAME scratches, R:NEW=OLD renames, C:NEW=OLD
; copies (the drive's 0 before the ":" allowed); any other is all right.
; ------------------------------------------------------------------------
command:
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
        jmp     ok_reply

; S:NAME: every file of the name (* and ? match any) scratched.
scratch:
        jsr     take_name
        bcs     syntax
        lda     #0
        sta     count
@file:
        jsr     find_name
        bcs     @done
        jsr     delete_entry
        inc     count
        bne     @file
@done:
        ldx     #SCRATCHED_LEN - 1
@text:
        lda     scratched,x
        sta     status_buf,x
        dex
        bpl     @text
        lda     count
        ldx     #'0' - 1
@tens:
        inx
        sec
        sbc     #10
        bcs     @tens
        adc     #'0' + 10
        stx     status_buf + SCRATCHED_LEN
        sta     status_buf + SCRATCHED_LEN + 1
        ldx     #0
@end:
        lda     ok_end,x
        sta     status_buf + SCRATCHED_LEN + 2,x
        inx
        cpx     #OK_END_LEN
        bne     @end
        lda     #<status_buf
        ldx     #>status_buf
        jmp     status_reply

ok_end: .byte   ",00", 13, 0
OK_END_LEN = * - ok_end

; R:NEW=OLD.
rename:
        jsr     new_and_old
        bcs     syntax
        jsr     find_name
        bcs     not_found
        jsr     swap_names
        jsr     name_entry_keep
        jsr     entry_stash
        jmp     ok_reply

syntax:
        lda     #<st_syntax
        ldx     #>st_syntax
        jmp     status_reply
not_found:
        lda     #<st_not_found
        ldx     #>st_not_found
        jmp     status_reply
exists:
        lda     #<st_exists
        ldx     #>st_exists
        jmp     status_reply
full:
        lda     #<st_full
        ldx     #>st_full
        jmp     status_reply

; ------------------------------------------------------------------------
; Reads "NEW=OLD" from line at Y: fname OLD and newname NEW, after making
; sure no file is called NEW.
;
; @return C  set when it makes no sense (said so: the status set, the
;            reply to be made by the caller's syntax); a file called NEW
;            replies itself
; ------------------------------------------------------------------------
new_and_old:
        jsr     take_name
        bcs     @bad
        lda     line,y
        cmp     #'='
        bne     @bad
        cpy     line_len
        bcs     @bad
        iny
        jsr     swap_names              ; NEW kept in newname
        jsr     take_name
        bcs     @bad
        jsr     swap_names
        jsr     find_name
        bcs     @free
        pla                             ; NEW is there: replied from here
        pla
        jmp     exists
@free:
        jsr     swap_names
        clc
        rts
@bad:
        sec
        rts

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

; ------------------------------------------------------------------------
; C:NEW=OLD: OLD's pages copied, through buf, to a new file NEW.
; ------------------------------------------------------------------------
copy:
        jsr     new_and_old
        bcs     syntax
        jsr     find_name
        bcs     not_found
        lda     entry + E_TYPE
        sta     old_type
        lda     entry + E_FIRST
        sta     old_first
        lda     entry + E_FIRST + 1
        sta     old_first + 1
        ldx     #2
@length:
        lda     entry + E_LENGTH,x
        sta     old_length,x
        dex
        bpl     @length
        jsr     swap_names
        jsr     find_free
        bcs     full

        lda     #0
        sta     new_first
        sta     new_first + 1
        sta     prev
        sta     prev + 1
        lda     old_first
        sta     src
        lda     old_first + 1
        sta     src + 1
@page:
        lda     src + 1                 ; END or 0: done
        bne     @take
        lda     src
        cmp     #16
        bcs     @far2
        jmp     @copied
@far2:
@take:
        jsr     take_page
        bcc     @far1
        jmp     @full
@far1:
        lda     prev
        ora     prev + 1
        bne     @link
        lda     p
        sta     new_first
        lda     p + 1
        sta     new_first + 1
        jmp     @move
@link:
        lda     p
        sta     t
        lda     p + 1
        sta     t + 1
        lda     prev
        sta     p
        lda     prev + 1
        sta     p + 1
        lda     t
        ldx     t + 1
        jsr     set_next
        lda     t
        sta     p
        lda     t + 1
        sta     p + 1
@move:
        lda     p
        sta     prev
        lda     p + 1
        sta     prev + 1
        lda     src
        sta     pg
        lda     src + 1
        sta     pg + 1
        jsr     page_whole
        jsr     x_fetch
        lda     prev
        sta     pg
        lda     prev + 1
        sta     pg + 1
        jsr     page_whole
        jsr     x_stash
        lda     src
        sta     p
        lda     src + 1
        sta     p + 1
        jsr     get_next
        sta     src
        stx     src + 1
        jmp     @page

@copied:
        jsr     name_entry
        lda     old_type
        sta     entry + E_TYPE
        lda     new_first
        sta     entry + E_FIRST
        lda     new_first + 1
        sta     entry + E_FIRST + 1
        ldx     #2
@new_length:
        lda     old_length,x
        sta     entry + E_LENGTH,x
        dex
        bpl     @new_length
        jsr     entry_stash
        jmp     ok_reply
@full:
        lda     new_first
        sta     p
        lda     new_first + 1
        sta     p + 1
        jsr     free_chain
        jmp     full

; The memory KEXT's arguments for page pg, all of it, and buf.
page_whole:
        lda     #0
        sta     po
        jsr     page_args
        jsr     buf_to_r0
        lda     #0
        ldx     #1
        rts

; ------------------------------------------------------------------------
; The entry, empty, given fname and type; name_entry_keep only the name.
; ------------------------------------------------------------------------
name_entry:
        ldx     #ENTRY - 1
        lda     #0
@clear:
        sta     entry,x
        dex
        bpl     @clear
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

; ------------------------------------------------------------------------
; Scratches the entry: its pages freed, its type 0.
; ------------------------------------------------------------------------
delete_entry:
        lda     entry + E_FIRST
        sta     p
        lda     entry + E_FIRST + 1
        sta     p + 1
        jsr     free_chain
        lda     #0
        sta     entry + E_TYPE
        ; fall through

; The entry at ep, ei, written and read.
entry_stash:
        jsr     entry_args
        jmp     x_stash
entry_fetch:
        jsr     entry_args
        jmp     x_fetch
entry_args:
        lda     ep
        sta     pg
        lda     ep + 1
        sta     pg + 1
        lda     ei
        sta     po
        jsr     page_args
        lda     #<entry
        sta     r0
        lda     #>entry
        sta     r0 + 1
        lda     #ENTRY
        ldx     #0
        rts

; ------------------------------------------------------------------------
; The directory's first entry, and the next: at ep, ei, read into entry.
;
; @return C  set when there is none (walk_next: p its last page)
; ------------------------------------------------------------------------
walk_first:
        lda     dir_first
        sta     ep
        lda     dir_first + 1
        sta     ep + 1
        ora     dir_first               ; pages from 16 on: 0 is none
        beq     @none
        lda     #0
        sta     ei
        jsr     entry_fetch
        clc
        rts
@none:
        sec
        rts

walk_next:
        lda     ei
        clc
        adc     #ENTRY
        sta     ei
        bcc     @read
        lda     ep
        sta     p
        lda     ep + 1
        sta     p + 1
        jsr     get_next
        sta     ep
        stx     ep + 1
        cpx     #0
        bne     @read
        cmp     #16
        bcc     @none
@read:
        jsr     entry_fetch
        clc
        rts
@none:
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
; @return C  clear when there is one (at ep, ei); set when the disk is full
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
        lda     p
        sta     last
        lda     p + 1
        sta     last + 1
        jsr     take_page
        bcs     @done
        lda     p
        sta     ep
        lda     p + 1
        sta     ep + 1
        lda     #0
        sta     ei
        lda     ep                      ; all its entries unused
        sta     pg
        lda     ep + 1
        sta     pg + 1
        jsr     zero_buf
        jsr     page_whole
        jsr     x_stash
        lda     dir_first
        ora     dir_first + 1
        bne     @link
        lda     ep
        sta     dir_first
        lda     ep + 1
        sta     dir_first + 1
        jmp     @found
@link:
        lda     last
        sta     p
        lda     last + 1
        sta     p + 1
        lda     ep
        ldx     ep + 1
        jsr     set_next
@found:
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Takes a free page, END its next: from the unit last taken from, another
; of the RAM disk's, or a new unit.
;
; @return C  clear when there is one: p it; set when the disk is full
; ------------------------------------------------------------------------
take_page:
        lda     spare
        ora     spare + 1
        beq     @new
        lda     hint
        sta     u
        lda     hint + 1
        sta     u + 1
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
        lda     u
        sta     hint
        lda     u + 1
        sta     hint + 1
        sta     p + 1                   ; its first page: u * 16
        lda     u
        ldx     #4
@times:
        asl
        rol     p + 1
        dex
        bne     @times
        sta     p
        jsr     next_at                 ; its pages' nexts
        jsr     buf_to_r0
        lda     #32
        ldx     #0
        jsr     map_fetch
        ldx     #0
@free:
        lda     buf,x
        ora     buf + 1,x
        beq     @found
        inx
        inx
        cpx     #32
        bne     @free
@found:
        txa
        lsr
        ora     p
        sta     p
        lda     #END
        ldx     #0
        jsr     set_next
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
; Finds a unit of the RAM disk's with a free page, reading the states 256
; at a time.
;
; @return C  clear when there is one: u it
; ------------------------------------------------------------------------
find_unit:
        lda     #0
        sta     u
        sta     u + 1
@piece:
        jsr     ours_moff
        jsr     buf_to_r0
        lda     #0
        ldx     #1
        jsr     map_fetch
        ldx     #0
@unit:
        lda     u + 1                   ; past the last unit: none
        cmp     total + 1
        bne     @past
        cpx     total
@past:
        bcs     @none
        lda     buf,x
        jsr     has_room
        bcc     @found
        inx
        bne     @unit
        inc     u + 1
        bne     @piece                  ; always
@found:
        stx     u
@none:
        rts

; ------------------------------------------------------------------------
; Frees the pages of the chain from p on; a unit with none in use goes
; back to the memory KEXT.
; ------------------------------------------------------------------------
free_chain:
        lda     p + 1
        bne     @page
        lda     p
        cmp     #16                     ; 0 or END: done
        bcc     @done
@page:
        jsr     get_next
        lda     nx
        pha
        lda     nx + 1
        pha
        lda     #0
        tax
        jsr     set_next
        lda     p
        sta     u
        lda     p + 1
        sta     u + 1
        ldx     #4
@unit:
        lsr     u + 1
        ror     u
        dex
        bne     @unit
        jsr     get_ours
        sec
        sbc     #1
        jsr     set_ours
        inc     spare
        bne     @counted
        inc     spare + 1
@counted:
        lda     ob
        cmp     #1
        bne     @next
        lda     #0                      ; none in use: back
        jsr     set_ours
        lda     u
        ldx     u + 1
        jsr     x_free
        lda     spare
        sec
        sbc     #16
        sta     spare
        bcs     @next
        dec     spare + 1
@next:
        pla
        sta     p + 1
        pla
        sta     p
        jmp     free_chain
@done:
        rts

; ------------------------------------------------------------------------
; The map: page p's next, and unit u's state.
; ------------------------------------------------------------------------

; @return A  p's next, low byte (X high byte), also in nx
get_next:
        jsr     next_at
        jsr     nx_to_r0
        jsr     map_fetch
        lda     nx
        ldx     nx + 1
        rts

; @param A  p's next, low byte (X high byte)
set_next:
        sta     nx
        stx     nx + 1
        jsr     next_at
        jsr     nx_to_r0
        jmp     map_stash

nx_to_r0:
        lda     #<nx
        sta     r0
        lda     #>nx
        sta     r0 + 1
        lda     #2
        ldx     #0
        rts

; moff: where p's next is, p * 2.
next_at:
        lda     p
        asl
        sta     moff
        lda     p + 1
        rol
        sta     moff + 1
        lda     #0
        rol
        sta     moff + 2
        rts

; @return A  u's state, also in ob
get_ours:
        jsr     ours_moff
        jsr     ob_to_r0
        jsr     map_fetch
        lda     ob
        rts

; @param A  u's state
set_ours:
        sta     ob
        jsr     ours_moff
        jsr     ob_to_r0
        jmp     map_stash

ob_to_r0:
        lda     #<ob
        sta     r0
        lda     #>ob
        sta     r0 + 1
        lda     #1
        ldx     #0
        rts

; moff: where u's state is, ours_at + u.
ours_moff:
        lda     ours_at
        clc
        adc     u
        sta     moff
        lda     ours_at + 1
        adc     u + 1
        sta     moff + 1
        lda     ours_at + 2
        adc     #0
        sta     moff + 2
        rts

; A/X bytes between r0 and the map at moff.
map_stash:
        jsr     map_args
        jmp     x_stash
map_fetch:
        jsr     map_args
        jmp     x_fetch

; The memory KEXT's map arguments (moff in the map). Keeps A and X.
map_args:
        pha
        lda     map
        sta     r1
        lda     map + 1
        sta     r1 + 1
        lda     moff
        sta     r2
        lda     moff + 1
        sta     r2 + 1
        lda     moff + 2
        sta     r3
        pla
        rts

; The memory KEXT's arguments for the REU's own address: page pg, offset po.
page_args:
        lda     #0
        sta     r1
        sta     r1 + 1
        lda     po
        sta     r2
        lda     pg
        sta     r2 + 1
        lda     pg + 1
        sta     r3
        rts

buf_to_r0:
        lda     #<buf
        sta     r0
        lda     #>buf
        sta     r0 + 1
        rts

zero_buf:
        lda     #0
        tax
@byte:
        sta     buf,x
        inx
        bne     @byte
        rts

; ------------------------------------------------------------------------
; The status: set, and replied with.
; ------------------------------------------------------------------------
ok_reply:
        jsr     status_ok
        jmp     reply
status_reply:
        jsr     set_status
        jmp     reply
status_ok:
        lda     #<st_ok
        ldx     #>st_ok
set_status:
        sta     status
        stx     status + 1
        rts
