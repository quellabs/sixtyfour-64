; What the o65 loader (o65.s) answers when it cannot load a file.

O65_BAD         = 1             ; not an o65 file it can load, or cut short
O65_NO_ROOM     = 2             ; its parts do not fit
O65_NO_TAG      = 3             ; it does not start with a tag
O65_TOO_NEW     = 4             ; built for a newer jump table
