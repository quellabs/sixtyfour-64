; The fast loader (docs/plan.md, "The boot loader"): reads files from a
; drive that runs a 1541's DOS (1541, 1541-II) several times faster than
; the KERNAL can. Other drives are read with the KERNAL, as before.
;
; A small program is written into the drive's memory at $0500 (M-W) and
; started for each file (M-E), with the file's name written into it. It
; finds the file in the directory and reads its blocks through the DOS's
; own job queue into its buffer at $0300, the next block into $0400
; while it sends one (the DOS reads in its interrupt, which only waits
; while a byte goes out), so it is ready when the block after passes
; under the head, 10 sectors on; it sends each block as a count
; (1 to 254 bytes; 0 after the last block, 255 after an error) and the
; bytes, then goes back to the DOS. Asked for "$", it sends the
; directory's blocks (the loader takes the extensions' names from them).
;
; The first stage (boot/stage1.s) holds this file and writes the drive
; program into the drive (from DRIVE, which only it holds); the rest
; (FASTCODE, FASTDATA, FASTBSS) stays at the end of the loader's memory,
; for the loader and the system.
;
; A byte goes in one handshake, two bits at a time on CLK and DATA (the
; way of Michael Steil's fastboot1541, github.com/mist64/fastboot1541;
; the timing here is our own, with more room). The drive holds CLK while
; it is busy, and lets it go when it has a byte ready; the C64 holds DATA
; while it is not ready, and lets it go when it is. The drive then puts
; the four pairs on the lines 12 microseconds apart, and holds CLK again;
; the C64 reads them 12 cycles apart, the first 15 cycles after letting
; DATA go, and holds DATA again. The drive's wait for DATA takes up to 7
; cycles, so the C64's reads fall at least 2 cycles inside each pair's
; 12. Nothing may stop the C64 in the middle: it waits until no bad
; line can come (the raster line's place among the character rows,
; VIC_CTRL1's scroll), with interrupts off; sprites must be off.
;
; Before each block the drive asks whether to go on: it lets CLK go, and
; the C64 either lets DATA go (send it: the drive holds CLK again, the C64
; DATA, and the block's bytes follow as above) or pulls ATN (stop: the
; drive goes back to its DOS, and the KERNAL's UNLISTEN, under that ATN,
; leaves the bus as it was). So a file can be left part way, as the
; system does with one that is not an extension, once it has read its
; tag. ATN is used for nothing else, so other devices on the bus notice
; nothing while a file is read.
;
; The drive holds CLK from its start; the C64, holding DATA, waits for
; that to know the program runs.

        .include "boot.inc"

        .export fast_setup, fast_open, fast_byte, fast_block, fast_close
        .export F_BUF, device
        .importzp ptr
        .import show_progress

; The KERNAL's serial routines.
LISTEN          = $FFB1
SECOND          = $FF93
CIOUT           = $FFA8
UNLSN           = $FFAE
TALK            = $FFB4
TKSA            = $FF96
ACPTR           = $FFA5
UNTLK           = $FFAB
STATUS          = $90
SA_COMMANDS     = $6F

; The C64's side of the bus (CIA 2, port A).
CIA2_PRA        = $DD00
KEEP_BITS       = %00000111     ; the VIC-II's bank and RS-232's output
DATA_OUT        = %00100000     ; 1: DATA pulled
ATN_OUT         = %00001000     ; 1: ATN pulled
                                ; bit 7 reads DATA, bit 6 CLK: 1 when released
VIC_CTRL1       = $D011         ; bits 0 to 2: the scroll
RASTER          = $D012

; The block being read, at the end of the loader's memory (cfg/boot.cfg).
F_BUF           = BOOT_END - $100

; The states of the file being read.
F_MORE          = 0
F_ENDED         = 1
F_FAILED        = 2

; The drive.
D_CODE          = $0500         ; buffers 2 and 3
D_BUF           = $0300         ; buffer 0: the block being sent
D_AHEAD         = $0400         ; buffer 1: the next, read meanwhile
D_JOB           = $00           ; buffer 0's job, then its result; 1's after
D_TRACK         = $06           ; buffer 0's track and sector; 1's after
D_SECTOR        = $07
D_PORT          = $1800         ; VIA 1, port B
D_DATA_IN       = %00000001     ; 1: DATA pulled
D_DATA_OUT      = %00000010     ; 1: DATA pulled
D_CLK_OUT       = %00001000     ; 1: CLK pulled
                                ; bit 7 reads ATN: 1 when pulled
JOB_READ        = $80
JOB_ERRORS      = 2             ; results from here on are errors
DIR_TRACK       = 18
DIR_SECTOR      = 1
ENTRY_SIZE      = 32
NAME_SIZE       = 16
NAME_PAD        = $A0
CHUNK           = 32            ; the bytes an M-W command carries

; The DOS's version, as its ROM has it at $E5C4 ("1541", the last
; character's bit 7 set).
DOS_TEXT        = $E5C4
DOS_TEXT_SIZE   = 4

; ------------------------------------------------------------------------
; Waits n cycles (at least 2).
; ------------------------------------------------------------------------
.macro DELAY n
    .if n .mod 2 = 1
        bit     $00
        .repeat (n - 3) / 2
        nop
        .endrepeat
    .else
        .repeat n / 2
        nop
        .endrepeat
    .endif
.endmacro

        .segment "FASTBSS"

device:     .res 1              ; the boot drive
fast:       .res 1              ; 1 when the drive holds the program
f_ready:    .res 1              ; CIA2_PRA with DATA let go
f_busy:     .res 1              ; and pulled
f_count:    .res 1              ; the bytes in F_BUF
f_pos:      .res 1              ; the next one to give
f_state:    .res 1
f_x:        .res 1
f_y:        .res 1
f_name:     .res NAME_SIZE      ; the name for the drive
sent:       .res 2              ; upload's: bytes of the program sent
timeout:    .res 3

        .segment "FASTCODE"

; ------------------------------------------------------------------------
; Finds out whether the boot drive runs a 1541's DOS, and if so writes
; the program into it (only the first stage, which holds it). The
; KERNAL must be banked in.
; ------------------------------------------------------------------------
fast_setup:
        lda     #0
        sta     fast
        jsr     ask_version
        bcs     @done
        jsr     upload
        lda     #1
        sta     fast
@done:
        rts

; ------------------------------------------------------------------------
; Reads DOS_TEXT from the drive's memory (M-R).
;
; @return C  clear when it is a 1541's
; ------------------------------------------------------------------------
ask_version:
        jsr     command
        bcs     @done
        ldx     #0
@send:
        lda     memory_read,x
        jsr     CIOUT
        inx
        cpx     #MEMORY_READ_SIZE
        bne     @send
        jsr     UNLSN

        lda     device
        jsr     TALK
        lda     #SA_COMMANDS
        jsr     TKSA
        ldx     #0
@byte:
        jsr     ACPTR
        cmp     dos_text,x
        bne     @other
        inx
        cpx     #DOS_TEXT_SIZE
        bne     @byte
        jsr     UNTLK
        clc
        rts
@other:
        jsr     UNTLK
        sec
@done:
        rts

; ------------------------------------------------------------------------
; Writes the drive program into the drive, CHUNK bytes to an M-W, a
; dot of progress for each (boot/stage1.s).
; ------------------------------------------------------------------------
upload:
        lda     #<drive_image
        sta     ptr
        lda     #>drive_image
        sta     ptr+1
        lda     #0
        sta     sent
        sta     sent + 1
@chunk:
        jsr     show_progress
        lda     sent
        clc
        adc     #<D_CODE
        tax
        lda     sent + 1
        adc     #>D_CODE
        tay
        lda     #CHUNK
        jsr     memory_write
        ldy     #0
@byte:
        lda     (ptr),y
        jsr     CIOUT
        iny
        cpy     #CHUNK
        bne     @byte
        jsr     UNLSN

        lda     ptr
        clc
        adc     #CHUNK
        sta     ptr
        bcc     @count
        inc     ptr+1
@count:
        lda     sent
        clc
        adc     #CHUNK
        sta     sent
        bcc     @more
        inc     sent + 1
@more:
        cmp     #<DRIVE_SIZE
        lda     sent + 1
        sbc     #>DRIVE_SIZE
        bcc     @chunk
        rts

; ------------------------------------------------------------------------
; Starts an M-W command: the drive listens on its command channel, and
; has been sent "M-W", the address and the count.
;
; @param A  the count
; @param X  the address, low byte (Y high byte)
; ------------------------------------------------------------------------
memory_write:
        pha
        txa
        pha
        tya
        pha
        jsr     command
        lda     #'M'
        jsr     CIOUT
        lda     #'-'
        jsr     CIOUT
        lda     #'W'
        jsr     CIOUT
        pla
        tay
        pla
        jsr     CIOUT
        tya
        jsr     CIOUT
        pla
        jmp     CIOUT

; ------------------------------------------------------------------------
; Makes the drive listen on its command channel.
;
; @return C  set when it is not there
; ------------------------------------------------------------------------
command:
        lda     #0
        sta     STATUS
        lda     device
        jsr     LISTEN
        lda     #SA_COMMANDS
        jsr     SECOND
        lda     STATUS
        asl                             ; bit 7: no device
        rts

; ------------------------------------------------------------------------
; Starts reading a file fast and reads its first block (table). The
; KERNAL must be banked in.
;
; @param A  the name, ending in 0, low byte (X high byte)
; @return C  set when the file cannot be read fast: the drive is not a
;            1541, or does not answer, or the file is not there
; ------------------------------------------------------------------------
fast_open:
        sta     @char + 1
        stx     @char + 2
        lda     fast
        beq     @no

        ; The name, padded as the directory pads it.
        ldy     #0
@char:
        lda     $FFFF,y
        beq     @pad
        sta     f_name,y
        iny
        cpy     #NAME_SIZE
        bne     @char
        beq     @start
@pad:
        lda     #NAME_PAD
        sta     f_name,y
        iny
        cpy     #NAME_SIZE
        bne     @pad

@start:
        jsr     start_drive
        bcs     @lost
        lda     #F_MORE
        sta     f_state
        jsr     read_block
        lda     f_state
        cmp     #F_FAILED
        beq     @unread
        clc
        rts
@unread:
        ; The drive could not read it (no such file): the program stays
        ; in the drive, and the KERNAL would not find it either.
        lda     #1
        sec
        rts
@lost:
        lda     #0                      ; the KERNAL reads it, and may
        sta     fast                    ; use the program's buffers
@no:
        lda     #0
        sec
        rts

; ------------------------------------------------------------------------
; Writes f_name into the drive program, starts it, and waits for it to
; answer.
;
; @return C  set when it does not answer within about 2 seconds
; ------------------------------------------------------------------------
start_drive:
        ldx     #<d_name
        ldy     #>d_name
        lda     #NAME_SIZE
        jsr     memory_write
        ldy     #0
@name:
        lda     f_name,y
        jsr     CIOUT
        iny
        cpy     #NAME_SIZE
        bne     @name
        jsr     UNLSN
        jsr     command
        ldx     #0
@execute:
        lda     memory_execute,x
        jsr     CIOUT
        inx
        cpx     #MEMORY_EXECUTE_SIZE
        bne     @execute
        jsr     UNLSN

        ; The lines as they are, with DATA let go or pulled; and what the
        ; bits besides DATA and CLK add to a byte read (byte_in).
        lda     CIA2_PRA
        and     #KEEP_BITS
        sta     f_ready
        sta     @fix
        lsr
        lsr
        eor     @fix
        sta     fix + 1
        lda     f_ready
        ora     #DATA_OUT
        sta     f_busy
        sta     CIA2_PRA

        ; The scroll, for byte_in's bad lines.
        lda     VIC_CTRL1
        and     #%00000111
        sec
        adc     #0
        sta     scroll + 1

        ; Then the drive holds CLK once its program runs.
        lda     #0
        sta     timeout
        sta     timeout + 1
        lda     #3
        sta     timeout + 2
@hello:
        bit     CIA2_PRA
        bvc     @answered
        dec     timeout
        bne     @hello
        dec     timeout + 1
        bne     @hello
        dec     timeout + 2
        bne     @hello
        lda     f_ready
        sta     CIA2_PRA
        sec
        rts
@answered:
        clc
        rts
@fix:   .byte   0

; ------------------------------------------------------------------------
; Gives the next byte of the file being read fast (table).
;
; @return A  the byte; C set when there is none: A is then 0 at the end,
;            1 after an error. Keeps X and Y.
; ------------------------------------------------------------------------
fast_byte:
        stx     f_x
        sty     f_y
@next:
        ldy     f_pos
        cpy     f_count
        bcc     @have
        lda     f_state
        bne     @none
        jsr     read_block
        jmp     @next
@have:
        lda     F_BUF,y
        inc     f_pos
        ldx     f_x
        ldy     f_y
        clc
        rts
@none:
        sec
        sbc     #F_ENDED
        ldx     f_x
        ldy     f_y
        sec
        rts

; ------------------------------------------------------------------------
; Gives the rest of the block read, reading the next one when it is used
; up: the loader copies it as a whole, quickly enough for the drive to
; find the next block before it has passed under the head.
;
; @return A  its bytes (0: none left); X  where in F_BUF they start;
;            C set after an error
; ------------------------------------------------------------------------
fast_block:
        ldx     f_pos
        cpx     f_count
        bcc     @have
        lda     f_state
        bne     @none
        jsr     read_block
        jmp     fast_block
@have:
        stx     f_x
        lda     f_count
        sta     f_pos
        sec
        sbc     f_x
        clc
        rts
@none:
        cmp     #F_FAILED
        lda     #0
        rts

; ------------------------------------------------------------------------
; Ends reading a file fast (table), read to the end or not: part way, the
; drive is told to stop when it asks about the next block (ATN), and the
; KERNAL's UNLISTEN sends it back to listening. Keeps nothing. The KERNAL
; must be banked in.
; ------------------------------------------------------------------------
fast_close:
        lda     f_state
        bne     @done
        lda     #F_ENDED
        sta     f_state
        lda     f_busy
        ora     #ATN_OUT
        sta     CIA2_PRA
        jsr     UNLSN
@done:
        rts

; ------------------------------------------------------------------------
; Reads the next block into F_BUF: its count, then its bytes. When the
; count says the file ended, or failed, the drive has gone back to its
; DOS, and DATA is let go.
; ------------------------------------------------------------------------
read_block:
        php
        sei
        lda     #0
        sta     f_pos
        ldx     f_ready
        ldy     f_busy

        ; The drive asks whether to go on: yes.
@asked:
        bit     CIA2_PRA
        bvc     @asked                  ; CLK held: not yet
        stx     CIA2_PRA
@heard:
        bit     CIA2_PRA
        bvs     @heard                  ; CLK let go: not yet seen
        sty     CIA2_PRA

        jsr     byte_in
        sta     f_count
        beq     @ended
        cmp     #255
        beq     @failed
        lda     #<F_BUF
        sta     @store + 1
@byte:
        jsr     byte_in
@store:
        sta     F_BUF
        inc     @store + 1
        lda     @store + 1
        cmp     f_count
        bne     @byte
        plp
        rts

@failed:
        lda     #0
        sta     f_count
        lda     #F_FAILED
        .byte   $2C                     ; bit $xxxx: skips the next lda
@ended:
        lda     #F_ENDED
        sta     f_state
        stx     CIA2_PRA
        plp
        rts

; ------------------------------------------------------------------------
; Reads a byte from the drive: waits for it to be ready and for no bad
; line to come in the next three raster lines, lets DATA go, reads the
; four pairs and holds DATA again. Interrupts must be off.
;
; @param X  CIA2_PRA with DATA let go
; @param Y  and pulled
; @return A  the byte
; ------------------------------------------------------------------------
byte_in:
        bit     CIA2_PRA
        bvc     byte_in                 ; CLK held: the drive is busy

        ; A bad line is one whose low 3 bits are the scroll's; neither this
        ; line nor the two after may be one (m 5 to 7, from scroll + 1).
wait_line:
        lda     RASTER
        sec
scroll:
        sbc     #0
        and     #%00000111
        cmp     #5
        bcs     wait_line

        stx     CIA2_PRA                ; ready
        DELAY   11
        lda     CIA2_PRA                ; bits 0 and 1 in 6 and 7
        lsr
        lsr
        DELAY   4
        eor     CIA2_PRA                ; bits 2 and 3
        lsr
        lsr
        DELAY   4
        eor     CIA2_PRA                ; bits 4 and 5
        lsr
        lsr
        DELAY   4
        eor     CIA2_PRA                ; bits 6 and 7
        sty     CIA2_PRA                ; not ready
fix:
        eor     #0                      ; the other bits read, undone
        rts

        .segment "FASTDATA"

memory_read:
        .byte   "M-R", <DOS_TEXT, >DOS_TEXT, DOS_TEXT_SIZE
MEMORY_READ_SIZE = * - memory_read
memory_execute:
        .byte   "M-E", <D_CODE, >D_CODE
MEMORY_EXECUTE_SIZE = * - memory_execute
dos_text:
        .byte   "154", '1' | $80

        .segment "DRIVE"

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
        lda     #DIR_TRACK
        ldx     #DIR_SECTOR
        ldy     d_name
        cpy     #'$'
        bne     @block
        jmp     d_file

        ; The directory's blocks, each with 8 entries: the type (bit 7
        ; set: a closed file), the first block, the name.
@block:
        jsr     d_read
        bcs     d_failed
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
@block:
        ldx     D_BUF + 1
        stx     d_next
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
@sent:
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
d_next:     .byte   0
d_track:    .byte   0
d_name:     .res    NAME_SIZE

d_image_end:
        .reloc

DRIVE_SIZE = d_image_end - d_start
        .assert DRIVE_SIZE <= $200, error, "the drive program is too large"
