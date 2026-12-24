; The fast loader (docs/plan.md, "The boot loader"): reads files from a
; drive that runs a 1541's DOS (1541, 1541-II, 1571) several times faster than
; the KERNAL can. Other drives are read over the standard serial bus.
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
; This is the first part of LOADER, which the first stage (boot/stage1.s)
; reads with the KERNAL, and then has it write the drive program into the
; drive and read the second part. That is done with STARTCODE, STARTDATA
; and DRIVE; the rest (FASTCODE, FASTDATA, FASTBSS) stays at the end of
; the loader's memory, for the loader and the system.
;
; A byte goes in one handshake, two bits at a time on CLK and DATA (the
; way of Michael Steil's fastboot1541, github.com/mist64/fastboot1541;
; the timing here is our own, with more room). The drive holds CLK while
; it is busy, and lets it go when it has a byte ready; the C64 holds DATA
; while it is not ready, and lets it go when it is. The drive then puts
; the four pairs on the lines 12 microseconds apart, and holds CLK again;
; the C64 reads them 12 cycles apart, the first 17 cycles after letting
; DATA go, and holds DATA again. The drive sees DATA go up to 7 cycles
; late, so only some 5 of each pair's 12 cycles are sure; the reads fall
; in those, on PAL and NTSC, with a cycle to spare either way
; (FIRST_PAIR, ext/fast1541.inc). Nothing may stop the C64 in the
; middle: it waits until no bad line can come (the raster line's place
; among the character rows, VIC_CTRL1's scroll), with interrupts off;
; sprites must be off.
;
; Before each block the drive asks whether to go on: it lets CLK go, and
; the C64 either lets DATA go (send it: the drive holds CLK again, the C64
; DATA, and the block's bytes follow as above) or pulls ATN (stop: the
; drive goes back to its DOS, and the bus's UNLISTEN, under that ATN,
; leaves the bus as it was). So a file can be left part way, as the
; system does with one that is not an extension, once it has read its
; tag. ATN is used for nothing else, so other devices on the bus notice
; nothing while a file is read.
;
; The drive holds CLK from its start; the C64, holding DATA, waits for
; that to know the program runs.

        .include "boot.inc"
        .include "fast1541.inc"

        .export fast_ask, fast_setup, fast_open, fast_byte, fast_block, fast_close
        .export bus_calls
        .export F_BUF, device
        .importzp ptr
        .import splash_step
        .import __PART1_SIZE__

; The KERNAL's serial routines, those of the first stage; the others are
; called through bus_calls.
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

; LOADER's first part, in the blocks the drive program passes over; the
; file's address comes before it.
PART1_BLOCKS    = 5
        .assert __PART1_SIZE__ + 2 = PART1_BLOCKS * 254, lderror, "LOADER's first part is not whole blocks"

        .segment "FASTBSS"

device:     .res 1              ; the boot drive
fast:       .res 1              ; 1 when the drive holds the program
is_71:      .res 1              ; not 0 when it is a 1571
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

; The bus routines called after the first stage too: the KERNAL's, until
; LOADER puts its own here (boot/reader.s).
bus_calls:
bus_listen:     jmp     LISTEN
bus_second:     jmp     SECOND
bus_send:       jmp     CIOUT
bus_unlisten:   jmp     UNLSN

        .segment "STARTCODE"            ; the first stage's alone

; ------------------------------------------------------------------------
; Makes the drive, which fast_ask found to run a 1541's DOS, ready to
; send files fast: writes the program into it, told to pass over the first
; part of the first file it is asked for (LOADER). No file may be open.
; ------------------------------------------------------------------------
fast_setup:
        lda     #PART1_BLOCKS
        sta     drive_image + d_skip - D_CODE

        ; A 1571 in its own mode, as a C128 leaves it, back in its 1541's.
        lda     is_71
        beq     @upload
        jsr     command
        ldx     #0
@mode:
        lda     mode_1541,x
        jsr     bus_send
        inx
        cpx     #MODE_1541_SIZE
        bne     @mode
        jsr     bus_unlisten
@upload:
        jsr     upload
        lda     #1
        sta     fast
        rts

; ------------------------------------------------------------------------
; Finds out whether the boot drive runs a 1541's DOS: reads DOS_TEXT from
; its memory (M-R). A file may be open.
;
; @return C  clear when it is a 1541's or a 1571's (is_71 set)
; ------------------------------------------------------------------------
fast_ask:
        lda     #0
        sta     fast
        sta     is_71
        jsr     command
        bcs     @done
        ldx     #0
@send:
        lda     memory_read,x
        jsr     bus_send
        inx
        cpx     #MEMORY_READ_SIZE
        bne     @send
        jsr     bus_unlisten

        lda     device
        jsr     TALK
        lda     #SA_COMMANDS
        jsr     TKSA
        ldx     #0
@byte:
        jsr     ACPTR
        eor     dos_text,x
        beq     @same
        cpx     #DOS_71_AT
        bne     @other
        cmp     #DOS_71
        bne     @other
        sta     is_71
@same:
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
        jsr     splash_step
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
        jsr     bus_send
        iny
        cpy     #CHUNK
        bne     @byte
        jsr     bus_unlisten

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

        .segment "FASTCODE"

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
        jsr     bus_send
        lda     #'-'
        jsr     bus_send
        lda     #'W'
        jsr     bus_send
        pla
        tay
        pla
        jsr     bus_send
        tya
        jsr     bus_send
        pla
        jmp     bus_send

; ------------------------------------------------------------------------
; Makes the drive listen on its command channel.
;
; @return C  set when it is not there
; ------------------------------------------------------------------------
command:
        lda     #0
        sta     STATUS
        lda     device
        jsr     bus_listen
        lda     #SA_COMMANDS
        jsr     bus_second
        lda     STATUS
        asl                             ; bit 7: no device
        rts

; ------------------------------------------------------------------------
; Starts reading a file fast and reads its first block (table).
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
        ; in the drive, and it would not be found another way.
        lda     #1
        sec
        rts
@lost:
        lda     #0                      ; it is read another way, and may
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
        jsr     bus_send
        iny
        cpy     #NAME_SIZE
        bne     @name
        jsr     bus_unlisten
        jsr     command
        ldx     #0
@execute:
        lda     memory_execute,x
        jsr     bus_send
        inx
        cpx     #MEMORY_EXECUTE_SIZE
        bne     @execute
        jsr     bus_unlisten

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
; bus's UNLISTEN sends it back to listening. Keeps nothing.
; ------------------------------------------------------------------------
fast_close:
        lda     f_state
        bne     @done
        lda     #F_ENDED
        sta     f_state
        lda     f_busy
        ora     #ATN_OUT
        sta     CIA2_PRA
        jsr     bus_unlisten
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
        DELAY   FIRST_PAIR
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

memory_execute:
        .byte   "M-E", <D_CODE, >D_CODE
MEMORY_EXECUTE_SIZE = * - memory_execute

        .segment "STARTDATA"

memory_read:
        .byte   "M-R", <DOS_TEXT, >DOS_TEXT, DOS_TEXT_SIZE
MEMORY_READ_SIZE = * - memory_read
mode_1541:
        .byte   "U0>M0"
MODE_1541_SIZE = * - mode_1541
dos_text:
        .byte   "154", '1' | $80

        .segment "DRIVE"

; The drive program (ext/fast1541.inc, shared with IEC.KXT).
        .include "fastdrive.inc"
