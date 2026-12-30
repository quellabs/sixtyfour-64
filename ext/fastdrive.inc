; The fast loader's drive program (docs/plan.md, "The boot loader"),
; shared by the boot loader (boot/fast.s) and the serial bus extension
; (ext/iec.s), which include it where it is to sit in their file, after
; ext/fast1541.inc. It is written into a drive that runs a 1541's DOS at
; D_CODE (M-W) and started there for each file (M-E), with the name in
; d_name. How it finds and sends a file, and the protocol, are told in
; boot/fast.s.
;
; Instead of a name, d_name can hold a place: 0, a track and a sector, and
; the d_count and d_upload it was told with, which must still be those;
; the file is then sent from that block on, the directory left alone.
; Either way d_skip blocks are passed over first, their links followed in
; the drive. Afterwards d_first is the place of the first block sent, and
; d_at that of the first one not sent (0 when all were): what the serial
; bus extension tells a program (UNIT_PLACE); the boot loader uses none of
; it.
;
; d_count is how often the disk may have been changed: it goes up at every
; start that does not find D_MARK in D_CHANGED, where the last one left it.
; The DOS puts 1 there when a disk goes in or out, whatever its ID, and 0
; once it opened a file or obeyed a command. d_upload is another number
; each time the extension writes the program into a drive.

; It reads the sectors itself, with the drive's interrupt off, as they
; pass: the DOS only moves the head (a SEEK job) and starts the motor, and
; is asked for a sector (a READ job, with its own retries) when that did
; not go right. A sector is read as it is on the disk, 325 bytes, into
; D_RAW and D_BUF after it, then decoded in its place. There is one buffer:
; the next sector is read once a block is sent, while the C64 works on it.
;
; In D_BUF each half byte has its bits 0 and 3 changed round and all are
; the other way up (d_swap makes the one of the other): so they come out
; in pairs, on bits 1 and 3 of the port, with no table.

; The drive program's zero page: the DOS's own for sums, not kept.
        .scope  DZ
from        = $30               ; 2: where a sector's bytes, then its groups are
sum         = $54               ; of all bytes of the sector: 0 after DOS_HEADER
raw         = $56               ; 5: a group, as it is on the disk
on          = $86               ; the track the head is at, or 0
entry       = $87
end         = $88
track       = $89               ; the block's link
sector      = $8A
low         = $8B               ; the byte being sent: its low half in 0 to 3,
upper       = $8C               ; and its high half there
tries       = $8D
headers     = $8E
high        = $90               ; of a byte being put together
temp        = $91
last        = $92               ; the sector's last byte
place       = $8F               ; where in D_BUF a group goes
        .endscope

; ------------------------------------------------------------------------
; The drive program, run at D_CODE.
; ------------------------------------------------------------------------
drive_image:
        .org    D_CODE

; Holds CLK (busy), finds the file d_name and sends it; "$" is the
; directory itself, from its first block.
d_start:
        lda     #D_CLK_OUT
        sta     D_PORT

        ; The DOS may keep the disk's BAM in a buffer used here: told that
        ; the disk was changed, it reads the BAM again before it next opens
        ; a file or obeys a command. (Without this a save after a load
        ; failed with 71, DIRECTORY ERROR.) The mark does so too.
        lda     #D_MARK
        cmp     D_CHANGED
        beq     @same
        inc     d_count
        sta     D_CHANGED
@same:

        ; What five bits on the disk stand for, as D_BUF has it, from the
        ; DOS's own tables: as a high half with the low one's bits set, and
        ; the other way round.
        ldx     #2 * CODES - 1
@code:
        lda     DOS_HIGHS,x
        jsr     d_swap
        sta     D_HIGHS,x
        dex
        bpl     @code
        inx
        stx     DZ::on                  ; the head may be anywhere

        ; At a place: its own track, the head need not go elsewhere.
        lda     d_name
        bne     @named
        lda     d_name + 3
        cmp     d_count
        bne     @lost                   ; perhaps another disk
        lda     d_name + 4
        cmp     d_upload
        bne     @lost
        ldx     d_name + 2
        lda     d_name + 1
        bne     d_file                  ; always
@lost:
        jmp     d_failed

@named:
        ldx     #DIR_SECTOR
        cmp     #'$'
        bne     @block
        lda     #DIR_TRACK
        bne     d_file                  ; always

        ; The directory's blocks, each with 8 entries: the type (bit 7
        ; set: a closed file), the first block, the name.
@block:
        lda     #DIR_TRACK
        jsr     d_read
        bcs     @lost
        ldy     #2
@entry:
        sty     DZ::entry
        jsr     d_get
        bpl     @next
        iny
        iny
        iny
        ldx     #0
@char:
        jsr     d_get
        cmp     d_name,x
        bne     @next
        iny
        inx
        cpx     #NAME_SIZE
        bne     @char
        ldy     DZ::entry
        iny
        iny
        jsr     d_place
        bne     d_file                  ; always: the file's track
@next:
        lda     DZ::entry
        clc
        adc     #ENTRY_SIZE
        tay
        bcc     @entry
        ldy     #1
        jsr     d_place
        bne     @block
        beq     @lost

; Sends the file's blocks from track A, sector X on: each block's link
; is the next one's track and sector, or 0 and the last byte's place.
d_file:
        jsr     d_read
        bcs     d_failed
        jsr     d_link
        lda     d_skip
        beq     @first
        dec     d_skip
        lda     DZ::track
        bne     d_file
        beq     d_failed                ; the file is not that long
@first:
        lda     D_TRACK
        sta     d_first
        lda     D_SECTOR
        sta     d_first + 1
@block:
        lda     D_TRACK
        sta     d_at
        lda     D_SECTOR
        sta     d_at + 1
        jsr     d_link
        beq     @last
        ldx     #255
@last:
        dex
        txa
        jsr     d_send
        lda     DZ::track
        beq     d_ended
        ldx     DZ::sector
        jsr     d_read
        bcc     @block
        bcs     d_failed

d_ended:                                ; A: 0
        sta     d_at
        sta     d_at + 1
        .byte   $2C                     ; bit $xxxx: skips the next lda
d_failed:
        lda     #255
        jsr     d_send
        .byte   $2C                     ; bit $xxxx: skips the two plas

; Stops in the middle of a file, as the C64 asked: goes back to the DOS,
; which takes the ATN.
d_stop:
        pla                             ; d_send's return
        pla
d_leave:
        lda     #0
        sta     D_PORT
        cli
        rts

; Takes the block's link: DZ::track (in A too, with its flags) and
; DZ::sector (in X).
d_link:
        ldy     #1
        jsr     d_place
        stx     DZ::sector
        sta     DZ::track
        tay
        rts

; Gives the track (A, with its flags) and the sector (X) at Y - 1 and Y.
d_place:
        jsr     d_get
        tax
        dey
        ; fall through

; Gives the block's byte Y as it is, with its flags. Keeps X and Y.
d_get:
        lda     D_BUF,y
        ; fall through

; Changes a byte into what D_BUF has for it, or back. Keeps X and Y.
d_swap:
        sta     DZ::temp
        and     #%00010001
        asl
        asl
        asl
        sta     DZ::high
        lda     DZ::temp
        and     #%10001000
        lsr
        lsr
        lsr
        ora     DZ::high
        sta     DZ::high
        lda     DZ::temp
        and     #%01100110
        ora     DZ::high
        eor     #%11111111
        rts

; Sends the count A and that many bytes from D_BUF + 2 (none after a
; count of 0 or 255). For each byte: its pairs ready (the first in X),
; CLK let go, and once the C64 lets DATA go, a pair every 12 cycles, then
; CLK held again. The interrupt must be off.
d_send:
        sei
        tax
        inx
        bne     @end
        inx
@end:
        stx     DZ::end
        jsr     d_swap
        sta     D_BUF + 1

        ; Asks the C64 whether to go on: DATA let go is yes, ATN stop.
        lda     #0
        sta     D_PORT
@ask:
        lda     D_PORT
        bmi     d_stop
        lsr                             ; D_DATA_IN
        bcs     @ask
        lda     #D_CLK_OUT
        sta     D_PORT
@held:
        lda     D_PORT
        lsr
        bcc     @held

        ldy     #0
        lda     D_BUF + 1
@byte:
        sta     DZ::low
        lsr
        lsr
        lsr
        lsr
        sta     DZ::upper
        lda     DZ::low
        and     #D_CLK_OUT | D_DATA_OUT
        tax
        lda     #0
        sta     D_PORT                  ; ready
        lda     #D_DATA_IN
@wait:
        bit     D_PORT
        bne     @wait
        stx     D_PORT                  ; bits 0 and 1
        lda     a:DZ::low                 ; (a: a cycle more)
        asl
        and     #D_CLK_OUT | D_DATA_OUT
        sta     D_PORT                  ; bits 2 and 3
        lda     a:DZ::upper
        and     #D_CLK_OUT | D_DATA_OUT
        nop
        sta     D_PORT                  ; bits 4 and 5
        lda     a:DZ::upper
        asl
        and     #D_CLK_OUT | D_DATA_OUT
        sta     D_PORT                  ; bits 6 and 7
        iny
        lda     D_BUF + 1,y             ; the next one
        ldx     #D_CLK_OUT
        stx     D_PORT                  ; busy
        cpy     DZ::end
        bne     @byte
        rts

; Reads track A, sector X into D_BUF. C set on an error; the interrupt is
; off after it.
d_read:
        sta     D_TRACK
        stx     D_SECTOR
        ldx     #READ_TRIES
        stx     DZ::tries
        cmp     DZ::on
        beq     @try

        ; To the track. The disk's ID comes from the header the DOS read:
        ; its jobs fail on a disk whose ID it does not know (after a reset).
        ; That header may be another track's, as the job does not look: the
        ; DOS knows where the head is from then on, and is asked again.
        ; It would wait 0.9 seconds for a motor it started; a sector that is
        ; read right needs no such wait, and one that is not is tried again.
@seek:
        dec     DZ::tries
        beq     @slow
        ldy     #JOB_SEEK
        jsr     d_job
        bcs     @seek
        lda     D_HEADER_ID
        sta     D_DISK_ID
        lda     D_HEADER_ID + 1
        sta     D_DISK_ID + 1
        lda     D_TRACK
        cmp     D_HEADER_ID + 2
        bne     @seek
        sta     DZ::on
@try:
        jsr     d_sector_in
        bcc     @done
        dec     DZ::tries
        bne     @try

        ; The DOS's way, with its own retries.
@slow:
        ldy     #JOB_READ
        sty     DZ::on                  ; no track: the head may be anywhere
        jsr     d_job
        bcs     @done
        ldy     #0
@change:
        jsr     d_get
        sta     D_BUF,y
        iny
        bne     @change
        clc
@done:
        rts

; Has the DOS do job Y for D_TRACK and D_SECTOR. C set on an error; the
; interrupt is off after it.
d_job:
        sty     D_JOB
        cli
@wait:
        lda     D_STATUS
        bpl     @runs
        lda     D_START_TIME            ; the motor was started
        cmp     #SHORT_START + 1
        bcc     @runs
        lda     #SHORT_START
        sta     D_START_TIME
@runs:
        lda     D_JOB
        bmi     @wait
        sei
        cmp     #JOB_ERRORS
        rts

; Waits for the end of the next sync mark. C set when none comes; else
; the next byte of the disk is the first after it. Uses X and Y.
d_sync:
        ldx     #SYNC_WAIT
        ldy     #0
@wait:
        bit     D_HEAD                  ; bit 7: 0 in a sync mark
        bpl     @found
        dey
        bne     @wait
        dex
        bne     @wait
        sec
        rts
@found:
        lda     D_DISK
        clv
        clc
        rts

; Reads the sector D_TRACK, D_SECTOR, which must be on the track the head
; is at, and decodes it. C set when it is not found or not right.
d_sector_in:

        ; Its header, as it is on the disk; the ID is there still.
        lda     D_TRACK
        sta     D_HEADER_ID + 2
        lda     D_SECTOR
        sta     D_HEADER_ID + 3
        eor     D_TRACK
        eor     D_HEADER_ID
        eor     D_HEADER_ID + 1
        sta     D_HEADER_ID + 4
        lda     #0
        sta     DZ::from                ; (where it writes: this and its $34)
        jsr     DOS_HEADER
        lda     #BYTES_ON               ; the DOS's interrupt ends with them off
        sta     D_HEAD_LINES

        lda     #HEADERS
        sta     DZ::headers
@next:
        dec     DZ::headers
        beq     @no
        jsr     d_sync
        bcs     @no
        ldx     #0
@compare:
        bvc     @compare
        clv
        lda     D_DISK
        cmp     D_HEADER,x
        bne     @next
        inx
        cpx     #HEADER_SIZE
        bne     @compare

        ; The sector: the first bytes to D_RAW, the others to D_BUF.
        jsr     d_sync
        bcs     @no
        lda     #>D_RAW
        sta     DZ::from + 1
        ldy     #<D_RAW
@byte:
        bvc     @byte
        clv
        lda     D_DISK
        sta     (DZ::from),y
        iny
        bne     @byte
        lda     #>D_BUF
        cmp     DZ::from + 1
        sta     DZ::from + 1
        bne     @byte

        ; Decoded from its end on, so that what is written has been read:
        ; 65 groups of 5 bytes, each 4 of the sector: its mark, its 256
        ; bytes, their sum and two of 0. Those of the last group go where
        ; nothing is needed any more, and its first from there to its place.
        lda     #<(D_BUF + 5 * 64 - RAW_SIZE)
        sta     DZ::from
        ldy     #252
        jsr     d_group
        lda     D_BUF + 252
        sta     DZ::last
        ldy     #251
@group:
        jsr     d_group                 ; Y: 4 on
        tya
        sec
        sbc     #8
        tay
        cpy     #<-5
        bne     @group
        lda     DZ::last                ; over the mark
        sta     D_BUF + 255
        lda     DZ::sum
        cmp     #SUM_RIGHT
        clc
        beq     @yes
@no:
        sec
@yes:
        rts

; Decodes the group at from into D_BUF + Y, and adds its bytes to sum. Y
; goes 4 on, from 5 back.
d_group:
        sty     DZ::place
        ldy     #4
@copy:
        lda     (DZ::from),y
        sta     a:DZ::raw,y
        dey
        bpl     @copy
        ldy     DZ::place
        lda     DZ::from
        sec
        sbc     #5
        sta     DZ::from
        bcs     @page
        lda     #>D_RAW                 ; (the page below holds the rest)
        sta     DZ::from + 1
@page:

        ; Five bits each: aaaaabbb bbcccccd ddddeeee efffffgg ggghhhhh.
        lda     DZ::raw
        lsr
        lsr
        lsr
        tax
        lda     DZ::raw + 1
        asl
        rol     DZ::raw
        asl
        rol     DZ::raw
        pha                             ; cccccd00
        lda     DZ::raw
        jsr     d_put

        pla
        lsr
        lsr
        lsr                             ; C: the first d
        tax
        lda     DZ::raw + 2
        ror
        lsr
        lsr
        lsr
        jsr     d_put

        lda     DZ::raw + 3
        asl                             ; C: the last e
        lda     DZ::raw + 2
        rol
        and     #%00011111
        tax
        lda     DZ::raw + 3
        lsr
        lsr
        jsr     d_put

        lda     DZ::raw + 4
        lsr     DZ::raw + 3
        ror
        lsr     DZ::raw + 3
        ror
        lsr
        lsr
        lsr
        tax
        lda     DZ::raw + 4
        ; fall through

; Puts a byte into D_BUF + Y and adds it to sum: its high half is that of
; the five bits X, its low half that of those in A.
d_put:
        and     #%00011111
        sta     DZ::temp
        lda     D_HIGHS,x
        ldx     DZ::temp
        and     D_LOWS,x
        sta     D_BUF,y
        eor     DZ::sum
        sta     DZ::sum
        iny
        rts

d_first:    .res    2               ; these four together (read by M-R)
d_count:    .byte   0
d_upload:   .byte   0
d_at:       .res    2
d_name:     .res    NAME_SIZE       ; these two too (written by M-W)
d_skip:     .byte   0

d_image_end:
        .reloc

DRIVE_SIZE = d_image_end - d_start
        .assert DRIVE_SIZE <= DRIVE_ROOM, error, "the drive program is too large"
