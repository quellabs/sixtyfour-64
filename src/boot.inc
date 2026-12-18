; The boot loader's table (docs/plan.md, "The boot loader"): what the loader
; (boot/loader.s) leaves at $B000 for the system while it starts, so the
; splash screen goes on showing what is loaded. The system finds it by its
; magic, keeps the heap below BOOT_TABLE until it is done, then clears the
; magic and gives the loader's memory to the heap.
;
; Each routine may be called with the KERNAL banked in or out (BASIC out,
; I/O in), and uses only the zero page bytes $FB to $FE.

BOOT_TABLE      = $B000
BOOT_END        = $C000         ; the end of the loader's memory
BOOT_MAGIC      = BOOT_TABLE    ; 2: "64"
BOOT_NAME       = BOOT_TABLE + 2  ; jmp: shows the text at A/X (ending in 0),
                                  ; and sets the icon back to the default
BOOT_TICK       = BOOT_TABLE + 5  ; jmp: one unit of progress done
BOOT_ICON       = BOOT_TABLE + 8  ; jmp: draws the icon in the next place
BOOT_FINISH     = BOOT_TABLE + 11 ; jmp: the progress bar full
BOOT_ICON_DATA  = BOOT_TABLE + 14 ; 2: where the icon is (ICON_SIZE bytes)

; Where the loader starts the system: after the BASIC line of src/start.s
; (10 SYS 2061).
SYSTEM_START    = 2061

; The icon option of an o65 file's header: its type, its data an icon.
O65_ICON        = $10

; An icon: its colour, then nine 8x8 characters, three rows of three
; (24x24 pixels), each from the top. The build makes one from a text file
; (an .icn: "colour <n>", then 24 lines of 24 characters, # for a pixel).
ICON_SIZE       = 1 + 9 * 8

; The units of progress: one for each block of a file (254 bytes), and
; DRIVE_UNITS for asking the drives who they are.
BLOCK_BYTES     = 254
DRIVE_UNITS     = 6
