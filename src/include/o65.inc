; Why a file could not be loaded: what the o65 loader (o65.s) answers.

O65_BAD         = 1             ; not an o65 file it can load, or cut short
O65_NO_ROOM     = 2             ; its parts do not fit
O65_NO_TAG      = 3             ; it does not start with a tag
O65_TOO_NEW     = 4             ; built for a newer jump table
O65_WRONG_KIND  = 5             ; not of the kind o65_want asked for
O65_TOO_OLD     = 6             ; built for a jump table before API_OLDEST

; What o65_want may ask for, besides a kind: anything, or any extension.
WANT_ANY        = 0
WANT_EXTENSION  = $FF

; What the start-up loader (kxt.s, ext.s) answers.
LOAD_NOT_EXTENSION = O65_WRONG_KIND ; a program, not an extension
LOAD_TOO_MANY   = 8             ; no slot left in the list of extensions
LOAD_DISK       = 7             ; the drive gave an error
LOAD_NOT_THERE  = 9             ; its probe found no hardware for it
LOAD_NOT_MET    = 10            ; no extension of the kind it needs (TAG_NEEDS)
