; The character set's own shapes (docs/plan.md, "Step 1"). The set is
; indexed by ASCII: codes 32 to 126 are the ASCII characters, 0 to 31 hold
; the shapes Turbo Vision needs and PETSCII lacks, and 128 to 255 are 0 to
; 127 reversed. So a screen code is a character's ASCII code, plus 128
; for a reversed cell.

CH_BLANK        = 0
CH_HLINE        = 1             ; single frame
CH_VLINE        = 2
CH_TOPLEFT      = 3
CH_TOPRIGHT     = 4
CH_BOTTOMLEFT   = 5
CH_BOTTOMRIGHT  = 6
CH_TEELEFT      = 7             ; a separator meeting the left side
CH_TEERIGHT     = 8
CH_DHLINE       = 9             ; double frame (the active window)
CH_DVLINE       = 10
CH_DTOPLEFT     = 11
CH_DTOPRIGHT    = 12
CH_DBOTTOMLEFT  = 13
CH_DBOTTOMRIGHT = 14
CH_ARROWUP      = 15            ; scroll bar
CH_ARROWDOWN    = 16
CH_ARROWLEFT    = 17
CH_ARROWRIGHT   = 18
CH_TRACK        = 19
CH_THUMB        = 20
CH_CHECK        = 21            ; check box mark
CH_BULLET       = 22            ; radio button mark
CH_SYSTEM       = 23            ; the system menu
CH_CLOSE        = 24            ; close box
CH_ZOOM         = 25            ; zoom box
CH_UNZOOM       = 26
CH_DESKTOP      = 27            ; the desktop's pattern, the user's (settings.inc)
CH_CBM          = 28            ; the C= logo, for shortcuts shown in menus
CH_DRIVE_TL     = 29            ; a drive's icon, 2 by 2: top left,
CH_DRIVE_TR     = 30            ; top right,
CH_DRIVE_BL     = 31            ; bottom left,
CH_DRIVE_BR     = 127           ; bottom right (127, DEL, is never typed)

REVERSED        = $80
