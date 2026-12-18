; The tag every loaded file starts with (docs/plan.md, "The extension
; file"): extensions, applications and widgets alike, so one loader reads
; them all. It is the first thing in the file's code; its addresses are
; fixed by the loader with the rest.

API_VERSION     = 1             ; the jump table's version this system has

; The part every file has.
TAG_MAGIC       = 0             ; 4: "C64X"
TAG_API         = 4             ; 1: the jump table's version it needs
TAG_KIND        = 5             ; 1: KIND_
TAG_PRIORITY    = 6             ; 1: breaks ties between equal matches
TAG_VERSION     = 7             ; 1
TAG_REVISION    = 8             ; 1
TAG_NAME        = 9             ; 2: its name, ending in 0
TAG_START       = 11            ; 2: take the device; an application's init
TAG_STOP        = 13            ; 2: let it go; an application's quit
TAG_COMMON      = 15

; An extension's.
TAG_MATCHES     = 15            ; 2: the drives it is for (storage), or 0
TAG_PROBE       = 17            ; 2: is its hardware there? or 0
TAG_BEGIN_IO    = 19            ; 2: a request, or 0
TAG_IDLE        = 21            ; 2: a piece of a request's work, or 0
TAG_INTERRUPT   = 23            ; 2: called each frame, or 0
TAG_EXTENSION   = 25

; An application's and a widget's.
TAG_WIDGETS     = 15            ; 2: the names of the widgets it needs, or 0
TAG_CLASSES     = 17            ; 2: a widget's: its class tables, or 0
TAG_APPLICATION = 17
TAG_WIDGET      = 19

; Kinds: the extensions' first, then the others.
KIND_POINTER    = 1
KIND_STORAGE    = 2
KIND_MEMORY     = 3
KIND_CLOCK      = 4
KIND_PRINTER    = 5
KIND_SERIAL     = 6
KIND_APPLICATION = 16
KIND_WIDGET     = 17

; The part every file has, written out.
.macro TAG kind, version, revision, name, start, stop, priority
        .byte   $43, $36, $34, $58      ; "C64X", whatever the character set
        .byte   API_VERSION, kind
        .ifblank priority
        .byte   0
        .else
        .byte   priority
        .endif
        .byte   version, revision
        .word   name, start, stop
.endmacro
