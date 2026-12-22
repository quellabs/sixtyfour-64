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

; ------------------------------------------------------------------------
; The drive program, run at D_CODE.
; ------------------------------------------------------------------------
drive_image:
        .org    D_CODE

; Holds CLK (busy), finds the file d_name and sends it; "$" is the
; directory itself, from its first block.
d_start:
        cli                             ; the DOS reads in its interrupt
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

        ; The disk's ID, from a header on the directory's track: the jobs
        ; fail on a disk whose ID the DOS does not know (after a reset).
        ; At a place, its own track: the head need not go elsewhere.
        ldx     #DIR_TRACK
        lda     d_name
        bne     @track
        lda     d_name + 3
        cmp     d_count
        bne     @lost                   ; perhaps another disk
        lda     d_name + 4
        cmp     d_upload
        bne     @lost
        ldx     d_name + 1
@track:
        stx     D_TRACK
        lda     #JOB_SEEK
        sta     D_JOB
@seek:
        lda     D_JOB
        bmi     @seek
        cmp     #JOB_ERRORS
        bcc     @id
@lost:
        jmp     d_failed
@id:
        lda     D_HEADER_ID
        sta     D_DISK_ID
        lda     D_HEADER_ID + 1
        sta     D_DISK_ID + 1

        ldy     d_name
        bne     @named
        lda     d_name + 1
        ldx     d_name + 2
        jmp     d_file
@named:
        lda     #DIR_TRACK
        ldx     #DIR_SECTOR
        cpy     #'$'
        bne     @block
        jmp     d_file

        ; The directory's blocks, each with 8 entries: the type (bit 7
        ; set: a closed file), the first block, the name.
@block:
        jsr     d_read
        bcs     @lost
        ldy     #2
@entry:
        sty     d_entry
        lda     D_BUF,y
        bpl     @next
        ldx     #0
@char:
        lda     D_BUF + 3,y
        cmp     d_name,x
        bne     @next
        iny
        inx
        cpx     #NAME_SIZE
        bne     @char
        ldy     d_entry
        lda     D_BUF + 1,y
        ldx     D_BUF + 2,y
        jmp     d_file
@next:
        lda     d_entry
        clc
        adc     #ENTRY_SIZE
        tay
        bcc     @entry
        ldx     D_BUF + 1
        lda     D_BUF
        bne     @block
        beq     d_failed

; Sends the file's blocks from track A, sector X on: each block's link
; is the next one's track and sector, or 0 and the last byte's place.
; The next block is read into D_AHEAD while one is sent, then copied.
d_file:
        jsr     d_read
        bcs     d_failed
        lda     d_skip
        beq     @first
        dec     d_skip
        ldx     D_BUF + 1
        lda     D_BUF
        bne     d_file
        beq     d_failed                ; the file is not that long
@first:
        lda     D_TRACK
        sta     d_first
        sta     D_TRACK + 2             ; as if it had been read ahead
        lda     D_SECTOR
        sta     d_first + 1
        sta     D_SECTOR + 2
@block:
        lda     D_TRACK + 2
        sta     d_at
        lda     D_SECTOR + 2
        sta     d_at + 1
        ldx     D_BUF + 1
        lda     D_BUF
        sta     d_track
        beq     @last
        ldy     #1
        jsr     d_job
        lda     #254
        bne     @send
@last:
        dex
        txa
@send:
        jsr     d_send
        lda     d_track
        beq     d_ended
        ldy     #1
        jsr     d_wait
        bcs     d_failed
        ldx     #0
@copy:
        lda     D_AHEAD,x
        sta     D_BUF,x
        inx
        bne     @copy
        jmp     @block

d_ended:
        lda     #0
        sta     d_at
        sta     d_at + 1
        .byte   $2C                     ; bit $xxxx: skips the next lda
d_failed:
        lda     #255
        jsr     d_send
        lda     #0
        sta     D_PORT
        rts

; Reads track A, sector X into D_BUF. C set on an error.
d_read:
        ldy     #0
        jsr     d_job
        ; fall through

; Waits for buffer Y's job to be done.
;
; C set on an error.
d_wait:
        lda     D_JOB,y
        bmi     d_wait
        cmp     #JOB_ERRORS
        rts

; Starts reading track A, sector X into buffer Y (0 or 1).
d_job:
        pha
        tya
        asl
        tay
        pla
        sta     D_TRACK,y
        txa
        sta     D_SECTOR,y
        tya
        lsr
        tay
        lda     #JOB_READ
        sta     D_JOB,y
        rts

; Sends the count A and that many bytes from D_BUF + 2 (none after a
; count of 0 or 255). For each byte: its pairs ready (d_pairs, the low
; half's in X), CLK let go, and once the C64 lets DATA go, a pair every
; 12 cycles, then CLK held again.
d_send:
        sta     D_BUF + 1
        tax
        inx
        bne     @end
        inx
@end:
        stx     d_end

        ; Asks the C64 whether to go on: DATA let go is yes, ATN stop.
        lda     #0
        sta     D_PORT
@ask:
        lda     D_PORT
        bmi     d_stop
        and     #D_DATA_IN
        bne     @ask
        lda     #D_CLK_OUT
        sta     D_PORT
@held:
        lda     D_PORT
        and     #D_DATA_IN
        beq     @held

        ldy     #0
@byte:
        lda     D_BUF + 1,y
        lsr
        lsr
        lsr
        lsr
        tax
        lda     d_pairs,x
        sta     d_high
        lda     D_BUF + 1,y
        and     #%00001111
        tax
        lda     d_pairs,x
        tax
        lda     #0
        sei                             ; the DOS's interrupt waits
        sta     D_PORT                  ; ready
        lda     #D_DATA_IN
@wait:
        bit     D_PORT
        bne     @wait
        stx     D_PORT                  ; bits 0 and 1
        txa
        asl
        and     #%00001111
        nop
        sta     D_PORT                  ; bits 2 and 3
        lda     d_high
        nop
        nop
        sta     D_PORT                  ; bits 4 and 5
        asl
        and     #%00001111
        nop
        nop
        sta     D_PORT                  ; bits 6 and 7
        nop
        nop
        nop
        lda     #D_CLK_OUT
        sta     D_PORT                  ; busy
        cli
        iny
        cpy     d_end
        bne     @byte
        rts

; Stops in the middle of a file, as the C64 asked: waits for the block
; being read ahead, and goes back to the DOS, which takes the ATN.
d_stop:
        pla                             ; d_send's return
        pla
        ldy     #1
        jsr     d_wait
        lda     #0
        sta     D_PORT
        rts

; Each half byte as two pairs: bits 3 (CLK) and 1 (DATA) the low pair,
; bits 2 and 0 the high, which asl moves to 3 and 1; a bit pulls its
; line for 0, as the C64 reads a line let go as 1.
d_pairs:
        .repeat 16, n
        .byte   ((n & 1) ^ 1) << 3 | ((n >> 1 & 1) ^ 1) << 1 | ((n >> 2 & 1) ^ 1) << 2 | ((n >> 3 & 1) ^ 1)
        .endrepeat

d_high:     .byte   0
d_entry:    .byte   0
d_end:      .byte   0
d_track:    .byte   0
d_first:    .res    2               ; these four together (read by M-R)
d_count:    .byte   0
d_upload:   .byte   0
d_at:       .res    2
d_name:     .res    NAME_SIZE       ; these two too (written by M-W)
d_skip:     .byte   0

d_image_end:
        .reloc

DRIVE_SIZE = d_image_end - d_start
        .assert DRIVE_SIZE <= $200, error, "the drive program is too large"
