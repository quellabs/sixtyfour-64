; Who has what of the 4 KB of RAM under the I/O chips (docs/plan.md,
; "Memory"). Only the desktop's under_copy (src/desk/under.s) reaches it.

UNDER_CHARS     = $D000                 ; fullscreen.s: the desktop's characters
UNDER_CLIP      = $D400                 ; clip.s: a clipboard of less than
UNDER_CLIP_SIZE = $0400                 ; this, header and all
; $D800 to $DFFF: free
