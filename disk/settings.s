; The settings the build puts on the disk as SETTINGS (sdk/settings.inc),
; and into the boot loader for when that file is missing or damaged. At
; most a block (cfg/settings.cfg). The extensions' record comes first: the
; loader finds it there (boot/loader.s).

        .include "settings.inc"
        .include "main.inc"             ; BOOT_EXTENSIONS (build.ps1)

        .segment "CODE"

        .byte   "64", SETTINGS_KIND

        .byte   SET_EXTENSIONS, extensions_end - extensions
extensions:
        .byte   BOOT_EXTENSIONS
extensions_end:

        .byte   SET_POINTER, SP_SIZE
        .byte   DEFAULT_DOUBLE

        .byte   SET_DESKTOP, SD_SIZE
        .byte   DEFAULT_PATTERN, DEFAULT_COLOR, DEFAULT_BORDER

        .byte   0
