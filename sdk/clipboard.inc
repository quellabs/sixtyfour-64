; The desktop's clipboard (docs/plan.md, "The clipboard"): one block, for
; every application. Copy writes it with clip_new and clip_done, Paste
; reads it with clip_open and clip_close (desktop.inc), both calls of a
; pair within one event. clip_type (sixtyfour.inc) says what is in it
; without opening it.
;
; It holds a header, then the text, which is for everyone: ASCII, lines
; ended by RETURN, cells of a row parted by a TAB (9). The source's own
; part comes after it, for the program named in CL_FROM alone.

CL_TYPE         = 0             ; 1: CLIP_
CL_LENGTH       = 1             ; 2: the text's bytes
CL_OWN          = 3             ; 2: the own part's, 0 for none
CL_FROM         = 5             ; 17: the program it came from, its tag's
                                ; name, ending in 0
CL_DATA         = 22            ; the text, then the own part

CLIP_NONE       = 0             ; clip_type: it is empty
CLIP_TEXT       = 1
