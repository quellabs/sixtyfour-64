; The tag every loaded file starts with (docs/plan.md, "The extension
; file"): extensions, applications and widgets alike, so one loader reads
; them all. It is the first thing in the file's text; its addresses are
; fixed by the loader with the rest.
;
; Five bytes every file has, then its kind's own fields, then its name,
; ending in 0. Write it with the EXTENSION, APPLICATION or WIDGET macro.

API_VERSION     = 1             ; the jump table's version this system has

; The part every file has.
TAG_MAGIC       = 0             ; 2: "64"
TAG_API         = 2             ; 1: the jump table's version it needs
TAG_KIND        = 3             ; 1: KIND_
TAG_VERSION     = 4             ; 1: the higher of two copies is kept
TAG_COMMON      = 5

; An extension's.
TAG_PRIORITY    = 5             ; 1: breaks ties between equal matches
TAG_START       = 6             ; 2: take the device
TAG_STOP        = 8             ; 2: let it go
TAG_MATCHES     = 10            ; 2: the drives it is for (storage), or 0
TAG_PROBE       = 12            ; 2: is its hardware there? or 0
TAG_BEGIN_IO    = 14            ; 2: a request, or 0
TAG_IDLE        = 16            ; 2: a piece of a request's work, or 0
TAG_INTERRUPT   = 18            ; 2: called each frame, or 0
TAG_EXTENSION   = 20            ; its name

; An application's.
TAG_INIT        = 5             ; 2: make its windows and menus
TAG_QUIT        = 7             ; 2: close them
TAG_WIDGETS     = 9             ; 2: the names of the widgets it needs, or 0
TAG_APPLICATION = 11            ; its name

; A widget's.
TAG_CLASSES     = 5             ; 2: its class tables
TAG_USES        = 7             ; 2: the names of the widgets it needs, or 0
TAG_WIDGET      = 9             ; its name

; Kinds: the extensions' first, then the others.
KIND_POINTER    = 1
KIND_STORAGE    = 2
KIND_MEMORY     = 3
KIND_CLOCK      = 4
KIND_PRINTER    = 5
KIND_SERIAL     = 6
KIND_APPLICATION = 16
KIND_WIDGET     = 17

; The part every file has.
.macro TAG kind, version
        .byte   $36, $34                ; "64", whatever the character set
        .byte   API_VERSION, kind, version
.endmacro

; An extension's tag; the routines it has not are 0.
.macro EXTENSION kind, version, priority, start, stop, matches, probe, begin_io, idle, interrupt, name
        TAG     kind, version
        .byte   priority
        .word   start, stop, matches, probe, begin_io, idle, interrupt
        .byte   name, 0
.endmacro

; An application's tag.
.macro APPLICATION version, init, quit, widgets, name
        TAG     KIND_APPLICATION, version
        .word   init, quit, widgets
        .byte   name, 0
.endmacro

; A widget's tag.
.macro WIDGET version, classes, uses, name
        TAG     KIND_WIDGET, version
        .word   classes, uses
        .byte   name, 0
.endmacro
