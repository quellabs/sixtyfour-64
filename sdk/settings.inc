; The system's settings (docs/plan.md, "Settings"): the file SETTINGS on
; the system drive, one block of records as the RECORDS library reads and
; writes them (sdk/records.inc). The boot loader reads it at start; a
; program that changes a setting reads it, puts its record and saves it,
; all at once, and for the desktop's hands its buffer to settings_use,
; which has it used at once.
;
; A reader ignores a record shorter than it expects (its default holds)
; and takes the first bytes of a longer one, so a record can grow at its
; end. Applications keep their own settings in files of their own.

        .define SETTINGS_NAME "SETTINGS"
SETTINGS_KIND   = 'S'           ; the file's kind (REC_KIND)

; Its records' tags.
SET_EXTENSIONS  = 1             ; the extensions loaded at start: their files'
                                ; names, each ending in 0, at most 8
SET_DESKTOP     = 2
SET_OPTIONS     = 3             ; an extension's own: its name, ending in 0,
                                ; then its bytes; one for each that has any

; The desktop's.
SD_PATTERN      = 0             ; 8: its pattern: the rows of the character
                                ; CH_DESKTOP, the top first, the left
                                ; pixel in bit 7
SD_COLOR        = 8             ; 1: and its colour
SD_BORDER       = 9             ; 1: the screen's border
SD_SIZE         = 10

; What holds without them.
        .define DEFAULT_PATTERN $88, $00, $22, $00, $88, $00, $22, $00
DEFAULT_COLOR   = 14            ; COLOR_LIGHTBLUE
DEFAULT_BORDER  = 14
