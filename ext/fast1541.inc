; The fast loader, as boot/fast.s tells it (docs/plan.md, "The boot
; loader"): the 1541's memory and ports, what the program in
; ext/fastdrive.inc uses, and what must fit its timing on the C64's side:
; the macros that read a byte. Shared by the boot loader and the serial
; bus extension (ext/iec.s). Needs sdk/hw.inc and ext/bus.inc.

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
D_DISK_ID       = $12           ; 2: the ID the jobs expect
D_HEADER_ID     = $16           ; 2: the ID of the header last read
D_CHANGED       = $1C           ; the DOS makes it 1 when the disk may have been
                                ; changed (its write protect sensor), and reads
                                ; the BAM again when bit 0 is set, then clears it
D_MARK          = $81           ; the drive program's: bit 0 set, but not by the DOS
JOB_READ        = $80
JOB_SEEK        = $B0           ; reads a header of the track
JOB_ERRORS      = 2             ; results from here on are errors
DIR_TRACK       = 18
DIR_SECTOR      = 1
ENTRY_SIZE      = 32
NAME_SIZE       = 16
NAME_PAD        = $A0
CHUNK           = 32            ; the bytes an M-W command carries

; The delay from letting DATA go to the first pair's LDA, in the C64's
; cycles; the LDA reads in its fourth, so the read is 4 more (17) after
; DATA is let go. The drive sees DATA go up to 7 of its own cycles late,
; and sends a pair every 12. An NTSC C64 is 4% faster than a PAL one, so
; it reads earlier by the drive's clock. In VICE 10 to 14 work on PAL and
; 12 to 15 on NTSC.
FIRST_PAIR      = 13

; The DOS's version, as its ROM has it at $E5C4 ("1541", the last
; character's bit 7 set).
DOS_TEXT        = $E5C4
DOS_TEXT_SIZE   = 4

; A 1571's ("1571") differs in one character: it runs the same program, as
; long as it is in its 1541 mode, as after a reset (in its own mode its
; processor runs at twice the speed).
DOS_71_AT       = 2             ; the character
DOS_71          = '4' ^ '7'     ; and its difference

; The C64.
KEEP_BITS       = %00000111     ; CIA2_PRA: the VIC-II's bank, RS-232's output

; The states of the file being read.
F_MORE          = 0             ; the drive sends blocks
F_ENDED         = 1
F_FAILED        = 2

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

; ------------------------------------------------------------------------
; Works out the lines' values for READ_PAIRS from what CIA2_PRA has now,
; and what the bits besides DATA and CLK add to a byte it reads.
;
; @param ready  gets CIA2_PRA with DATA let go
; @param busy   and pulled (in A too)
; @param fix    the eor # after READ_PAIRS, which gets what they add
; @param temp   a byte to use
; ------------------------------------------------------------------------
.macro KEEP_LINES ready, busy, fix, temp
        lda     CIA2_PRA
        and     #KEEP_BITS
        sta     ready
        sta     temp
        lsr
        lsr
        eor     temp
        sta     fix + 1
        lda     ready
        ora     #DATA_OUT
        sta     busy
.endmacro

; ------------------------------------------------------------------------
; Puts the scroll into CHECK_LINE.
;
; @param scroll  CHECK_LINE's label
; ------------------------------------------------------------------------
.macro KEEP_SCROLL scroll
        lda     VIC_CTRL1
        and     #%00000111
        sec
        adc     #0
        sta     scroll + 1
.endmacro

; ------------------------------------------------------------------------
; Tells whether a bad line may come in this raster line or the two after:
; one is a line whose low 3 bits are the scroll's, so this one's less the
; scroll + 1 must not be 5 to 7.
;
; @param scroll  a label to give the sbc # that KEEP_SCROLL writes
; @return C  set when one may
; ------------------------------------------------------------------------
.macro CHECK_LINE scroll
        lda     VIC_RASTER
        sec
scroll:
        sbc     #0
        and     #%00000111
        cmp     #5
.endmacro

; ------------------------------------------------------------------------
; Lets DATA go, reads a byte's four pairs and holds DATA again, in step
; with the drive program's d_send. Interrupts must be off, the drive ready
; (CLK let go) and no cycles taken by the VIC-II. An eor # with KEEP_LINES'
; fix must follow, to undo the other bits read.
;
; @param X  CIA2_PRA with DATA let go
; @param Y  and pulled
; @return A  the byte, before the eor
; ------------------------------------------------------------------------
.macro READ_PAIRS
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
.endmacro
