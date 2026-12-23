; The system's settings (docs/plan.md, "Settings"): the file SETTINGS on
; the system drive, one block of records as the RECORDS library reads and
; writes them (sdk/records.inc). The boot loader reads it at start; a
; program that changes a setting reads it, puts its record and saves it,
; all at once, and for the pointer's and the desktop's hands its buffer to
; settings_use, which has them used at once.
;
; A reader ignores a record shorter than it expects (its default holds)
; and takes the first bytes of a longer one, so a record can grow at its
; end. Applications keep their own settings in files of their own.

        .define SETTINGS_NAME "SETTINGS"
SETTINGS_KIND   = 'S'           ; the file's kind (REC_KIND)

; Its records' tags.
SET_EXTENSIONS  = 1             ; the extensions loaded at start: their files'
                                ; names, each ending in 0, at most 8
SET_POINTER     = 2
SET_DESKTOP     = 3
SET_OPTIONS     = 4             ; an extension's own: its name, ending in 0,
                                ; then its bytes; one for each that has any

; The pointer's.
SP_DOUBLE       = 0             ; 1: the frames within which a second press
                                ; is a double click
SP_SIZE         = 1

; The desktop's.
SD_PATTERN      = 0             ; 1: the character it is filled with
SD_COLOR        = 1             ; 1: and its colour
SD_BORDER       = 2             ; 1: the screen's border
SD_SIZE         = 3

; What holds without them.
DEFAULT_DOUBLE  = 25
DEFAULT_PATTERN = 27            ; CH_DESKTOP
DEFAULT_COLOR   = 14            ; COLOR_LIGHTBLUE
DEFAULT_BORDER  = 14
