; The fast loader, as boot/fast.s tells it (docs/plan.md, "The boot
; loader"): the 1541's memory and ports, what the program in
; ext/fastdrive.inc uses, and what must fit its timing on the C64's side:
; the macros that read a byte. Shared by the boot loader and the serial
; bus extension (ext/iec.s). Needs sdk/hw.inc and ext/bus.inc.

; The drive.
D_CODE          = $0400         ; buffers 1, 2 and 3
DRIVE_ROOM      = $0300
D_BUF           = $0300         ; buffer 0: the block being sent
D_RAW           = $01BA         ; where a sector's first bytes go as they are on
RAW_SIZE        = 70            ; the disk (as the DOS has it), the rest in D_BUF
D_HIGHS         = $0150         ; where the program makes its tables: below the
D_LOWS          = D_HIGHS + CODES ; bytes at D_RAW, above the DOS's stack
CODES           = 32
DOS_HIGHS       = $F8A0         ; the DOS's: a high half for each five bits, and
                                ; the low ones after them
D_JOB           = $00           ; buffer 0's job, then its result
D_TRACK         = $06           ; its track and sector
D_SECTOR        = $07
D_PORT          = $1800         ; VIA 1, port B
D_DATA_IN       = %00000001     ; 1: DATA pulled
D_DATA_OUT      = %00000010     ; 1: DATA pulled
D_CLK_OUT       = %00001000     ; 1: CLK pulled
                                ; bit 7 reads ATN: 1 when pulled
D_DISK_ID       = $12           ; 2: the ID the jobs expect
D_HEADER_ID     = $16           ; 2: the ID of the header last read; its track,
                                ; its sector and its sum after it
D_HEADER        = $24           ; DOS_HEADER's: a header as it is on the disk,
HEADER_SIZE     = 8             ; the bytes of it that tell
DOS_HEADER      = $F934         ; makes it of what is at D_HEADER_ID
D_HEAD          = $1C00         ; VIA 2: bit 7 is 0 in a sync mark
D_DISK          = $1C01         ; the byte read; it sets V,
D_HEAD_LINES    = $1C0C         ; with this
BYTES_ON        = $EE           ; (and the head reading)
D_STATUS        = $20           ; bit 7: the motor was started and is waited for,
D_START_TIME    = $48           ; for so many of the DOS's interrupts (15 ms)
SHORT_START     = 5             ; as many are enough to begin with
READ_TRIES      = 9             ; for a sector, its track found too
HEADERS         = 90            ; sync marks: more than two turns of the disk
SYNC_WAIT       = 10            ; times 2.8 ms for one of them
SUM_RIGHT       = $0E           ; the sum of a right sector, its mark (7) with it,
                                ; as D_BUF has it
D_CHANGED       = $1C           ; the DOS makes it 1 when the disk may have been
                                ; changed (its write protect sensor), and reads
                                ; the BAM again when bit 0 is set, then clears it
D_MARK          = $81           ; the drive program's: bit 0 set, but not by the DOS
JOB_READ        = $80
JOB_SEEK        = $B0           ; goes to the track, and reads a header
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
; Tells whether a bad line may come before READ_PAIRS is done, within 71
; cycles: one is a line whose low 3 bits are the scroll's, so this one's
; less the scroll + 1 must not be 6 or 7. (Begun at the end of line 5 it is
; done in the bad line's first cycles; the VIC-II takes them from 12 on.)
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
        cmp     #6
.endmacro

; ------------------------------------------------------------------------
; Lets DATA go, reads a byte's four pairs and holds DATA again, in step
; with the drive program's d_send. Interrupts must be off, the drive ready
; (CLK let go) and no cycles taken by the VIC-II. An eor # with KEEP_LINES'
; fix must follow, to undo the other bits read.
;
; DATA is held right after the last pair: a bad line may begin there, and
; the drive, seeing it let go still, would send the next byte.
;
; @param busy  a label for the ldx # that is to load CIA2_PRA with DATA
;              pulled, for a loop that needs Y; else Y holds it
; @param X  CIA2_PRA with DATA let go
; @return A  the byte, before the eor
; ------------------------------------------------------------------------
.macro READ_PAIRS busy
        stx     CIA2_PRA                ; ready
    .ifblank busy
        DELAY   FIRST_PAIR
    .else
busy:
        ldx     #0
        DELAY   (FIRST_PAIR - 2)
    .endif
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
    .ifblank busy
        sty     CIA2_PRA                ; not ready
    .else
        stx     CIA2_PRA
    .endif
.endmacro
