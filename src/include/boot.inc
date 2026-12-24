; The boot loader's table (docs/plan.md, "The boot loader"): what
; boot/loader.s leaves at $AC00 for the system while it starts, so the
; splash goes on showing what is loaded. The system finds it by its
; magic, keeps the heap below BOOT_TABLE until done, then clears the
; magic and gives the loader's memory to the heap.
;
; Each routine may be called with the KERNAL banked out (BASIC out, I/O in)
; and uses only zero page $FB to $FE and $90; BOOT_FRAME, which comes in
; the interrupt between the others, none.

BOOT_TABLE      = $AC00
BOOT_END        = $C000         ; the end of the loader's memory
BOOT_MAGIC      = BOOT_TABLE    ; 2: "64"
BOOT_NAME       = BOOT_TABLE + 2  ; jmp: shows the text at A/X (ending in 0),
                                  ; the icon back to the default
BOOT_TICK       = BOOT_TABLE + 5  ; jmp: one unit of progress done
BOOT_ICON       = BOOT_TABLE + 8  ; jmp: draws the icon in the next place
BOOT_FINISH     = BOOT_TABLE + 11 ; jmp: the progress bar full
BOOT_ICON_DATA  = BOOT_TABLE + 14 ; 2: where the icon is (ICON_SIZE bytes)
BOOT_OPEN       = BOOT_TABLE + 16 ; jmp: starts reading the file named at A/X
                                  ; (ending in 0) from the boot drive; C set
                                  ; when it cannot. One that is not there may
                                  ; show only at its first byte (an error)
BOOT_BYTE       = BOOT_TABLE + 19 ; jmp: its next byte in A; C set when none,
                                  ; A then 0 at the end, 1 after an error.
                                  ; Keeps X and Y.
BOOT_CLOSE      = BOOT_TABLE + 22 ; jmp: ends reading it, at its end or not
BOOT_KXTS       = BOOT_TABLE + 25 ; 2: where the extensions' names are: how
                                  ; many bytes, then the names, each ending
                                  ; in 0 (the settings' SET_EXTENSIONS)
BOOT_DEVICE     = BOOT_TABLE + 27 ; 2: where the boot drive's number is
BOOT_LOW        = BOOT_TABLE + 29 ; 2: the lowest address the splash uses
                                  ; (BOOT_TABLE when none): the heap ends
                                  ; there, or at BOOT if lower, until the
                                  ; boot is done. Not below BOOT_TABLE, where
                                  ; BOOT is copied
BOOT_FRAME      = BOOT_TABLE + 31 ; jmp: once a frame in the interrupt while
                                  ; the boot goes on, for a splash that
                                  ; moves. Uses no zero page.
BOOT_SETTINGS   = BOOT_TABLE + 34 ; 2: where the settings are (settings.inc),
                                  ; checked: SETTINGS as it was read, or the
                                  ; build's own
BOOT_DRIVES     = BOOT_TABLE + 36 ; jmp: which drives are there, in A: device 8
                                  ; in bit 0, 15 in bit 7
BOOT_ASK        = BOOT_TABLE + 39 ; jmp: resets drive A, waits and reads its
                                  ; start-up message: at A/X, ending in 0, Y
                                  ; its length; C set when it gave none. After
                                  ; BOOT_DRIVES
BOOT_RATE       = BOOT_TABLE + 42 ; the frames in a second: 50 on a PAL
                                  ; machine, 60 on an NTSC one
BOOT_FRAME_LINE = 251             ; the raster line it comes at
BOOT_KXT_MAX    = 8               ; names used

; Where the loader starts the system: after start.s's 10 SYS 2061.
SYSTEM_START    = 2061

; The o65 header options the build adds: an icon, and the tag's first
; bytes (TAG_COMMON, an extension's TAG_HEAD), always first, so a file's
; kind and what it needs show in its first bytes.
O65_ICON        = $10
O65_TAG         = $11
O65_PACKED      = $12             ; 2: a packed file's size unpacked (o65.s)
O65_SEGMENTS    = $13             ; SG_OPTION: a program's segments, or which one
                                ; this is (segment.inc)

; An icon: its colour, then nine 8x8 characters, three rows of three
; (24x24 pixels), each from the top. The build makes it from an .icn file.
ICON_SIZE       = 1 + 9 * 8

; Progress units: one per file block, DRIVE_UNITS for asking the drives.
BLOCK_BYTES     = 254
DRIVE_UNITS     = 6
