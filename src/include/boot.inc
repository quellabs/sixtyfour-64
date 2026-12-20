; The boot loader's table (docs/plan.md, "The boot loader"): what the loader
; (boot/loader.s) leaves at $B000 for the system while it starts, so the
; splash screen goes on showing what is loaded. The system finds it by its
; magic, keeps the heap below BOOT_TABLE until it is done, then clears the
; magic and gives the loader's memory to the heap.
;
; Each routine may be called with the KERNAL banked in or out (BASIC out,
; I/O in), and uses only the zero page bytes $FB to $FE; BOOT_FRAME, which
; comes in the interrupt between the others, none.

BOOT_TABLE      = $B000
BOOT_END        = $C000         ; the end of the loader's memory
BOOT_MAGIC      = BOOT_TABLE    ; 2: "64"
BOOT_NAME       = BOOT_TABLE + 2  ; jmp: shows the text at A/X (ending in 0),
                                  ; and sets the icon back to the default
BOOT_TICK       = BOOT_TABLE + 5  ; jmp: one unit of progress done
BOOT_ICON       = BOOT_TABLE + 8  ; jmp: draws the icon in the next place
BOOT_FINISH     = BOOT_TABLE + 11 ; jmp: the progress bar full
BOOT_ICON_DATA  = BOOT_TABLE + 14 ; 2: where the icon is (ICON_SIZE bytes)
BOOT_OPEN       = BOOT_TABLE + 16 ; jmp: starts reading the file named at A/X
                                  ; (ending in 0) fast, and C clear; C set
                                  ; when it cannot: A 0 when it is not a
                                  ; 1541 (read it with the KERNAL), 1 when
                                  ; the drive could not read it (no such
                                  ; file). The KERNAL must be banked in.
BOOT_BYTE       = BOOT_TABLE + 19 ; jmp: its next byte in A; C set when there
                                  ; is none, A then 0 at the end, 1 after an
                                  ; error. Keeps X and Y.
BOOT_CLOSE      = BOOT_TABLE + 22 ; jmp: ends reading it, read to the end or not
BOOT_KXTS       = BOOT_TABLE + 25 ; 2: where the extensions' names are, as
                                  ; the list file EXTENSIONS gives them:
                                  ; their count, then BOOT_KXT_MAX names
                                  ; of BOOT_KXT_SIZE bytes, each ending in 0
BOOT_DEVICE     = BOOT_TABLE + 27 ; 2: where the boot drive's number is (the
                                  ; drive it reads from: the kernel's
                                  ; SYSTEM_DRIVE)
BOOT_LOW        = BOOT_TABLE + 29 ; 2: the lowest address the splash uses
                                  ; below the table (BOOT_TABLE when none):
                                  ; the heap ends there (or at BOOT, if
                                  ; lower) until the boot is done. Not
                                  ; below $B000: BOOT is copied there
BOOT_FRAME      = BOOT_TABLE + 31 ; jmp: once a frame while the boot goes on,
                                  ; in the interrupt (the loader's, then the
                                  ; kernel's until boot_end): for a splash
                                  ; that moves. Uses no zero page.
BOOT_FRAME_LINE = 251             ; the raster line it comes at
BOOT_KXT_MAX    = 8
BOOT_KXT_SIZE   = 17

; Where the loader starts the system: after the BASIC line of src/kernel/start.s
; (10 SYS 2061).
SYSTEM_START    = 2061

; The options of an o65 file's header the build adds: an icon, and a
; copy of the tag's first TAG_COMMON bytes (sdk/tag.inc), always first,
; so a file's kind is known from its first bytes.
O65_ICON        = $10
O65_TAG         = $11
O65_PACKED      = $12             ; 2: a packed file's size unpacked (o65.s)

; An icon: its colour, then nine 8x8 characters, three rows of three
; (24x24 pixels), each from the top. The build makes one from a text file
; (an .icn: "colour <n>", then 24 lines of 24 characters, # for a pixel).
ICON_SIZE       = 1 + 9 * 8

; The units of progress: one for each block of a file (254 bytes), and
; DRIVE_UNITS for asking the drives who they are.
BLOCK_BYTES     = 254
DRIVE_UNITS     = 6
