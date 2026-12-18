; The loaded extensions (docs/plan.md, "KERNAL extensions"): the list of
; them, starting them, and their interrupt chain.
;
; ext_add takes each file the loader read; of two with the same name the
; higher version is kept. ext_start_all then gives each drive a storage
; extension (start_drives), and goes through the others by priority, the
; highest first: an extension whose probe does not find its hardware, or
; whose start fails, is given back, as is a storage extension no drive
; took; the others' interrupt routines join the chain, which the IRQ
; calls each round, and their idle routines the idle chain, which the
; event loop calls while there is no event.
;
; Matching a drive (docs/plan.md, "Matching"): its start-up message
; (drive_message, read at start by kxt.s) is searched for each storage
; extension's match texts. One whose text is in it comes before one for
; any drive (no texts), then the higher priority, then the higher version.
; Its probe, given the device, may still decline: then the next gets it.

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"

        .export ext_add, ext_start_all, ext_interrupt, ext_count, ext_tag
        .export ext_idle, device_ext, drive_message
        .export chain                   ; for the tests

        .import o65_handle, o65_text, o65_data
        .import mem_dispose_handle, mem_dispose_block
        .importzp r0, r1, r2

EXT_MAX         = 8             ; extensions loaded at once
DRIVE_FIRST     = 8             ; drives are devices 8 to 15
DRIVES          = 8

        .segment "BSS"

ext_count:  .res 1              ; slots in use, given back ones included
ext_tag:    .res 2 * EXT_MAX    ; each one's tag, or 0 once given back
handle:     .res 2 * EXT_MAX    ; its code handle
data:       .res 2 * EXT_MAX    ; its data block
started:    .res EXT_MAX        ; 1 once probed and started
chain:      .res 2 * EXT_MAX    ; the interrupt routines, in order
chain_count: .res 1
slot:       .res 1              ; the slot being worked on (times 2)
best:       .res 1              ; ext_start_all's: the next to start
best_priority: .res 1
round:      .res 1              ; ext_interrupt's
link:       .res 1
idle_chain: .res 2 * EXT_MAX    ; the idle routines
idle_count: .res 1
idle_link:  .res 1              ; ext_idle's
device_ext: .res DRIVES         ; each drive's extension (slot), or $FF
drive_message: .res 2 * DRIVES  ; each drive's start-up message, or 0
served:     .res EXT_MAX        ; 1 when a storage extension took a drive
tried:      .res EXT_MAX        ; for the drive being matched
drive:      .res 1              ; it, less DRIVE_FIRST
arg:        .res 1              ; what A holds when a routine is called
score:      .res 1              ; best_storage's
best_score: .res 1
best_version: .res 1

        .segment "DATA"

; Calls the routine written into it.
call:   jmp     $0000

        .segment "HICODE"

; ------------------------------------------------------------------------
; Takes the file o65_load just loaded into the list.
;
; @return C  set when it is refused and given back (A = LOAD_NOT_EXTENSION
;            or LOAD_TOO_MANY); clear when it is kept, or when a copy of it
;            with a version as high was there already (it is given back)
; Changes r0 and r1 (and r2, r3 when giving back).
; ------------------------------------------------------------------------
ext_add:
        ; An extension's kind, and a tag long enough for its name.
        lda     o65_text
        sta     r0
        lda     o65_text + 1
        sta     r0+1
        ldy     #TAG_KIND
        lda     (r0),y
        beq     @not_extension
        cmp     #KIND_APPLICATION
        bcs     @not_extension

        jsr     find_same
        bcc     @new
        jmp     keep_higher
@new:
        lda     ext_count
        cmp     #EXT_MAX
        bcs     @too_many
        asl
        sta     slot
        inc     ext_count
        jmp     store

@not_extension:
        lda     #LOAD_NOT_EXTENSION
        bne     @refuse
@too_many:
        lda     #LOAD_TOO_MANY
@refuse:
        pha
        jsr     give_back_loaded
        pla
        sec
        rts

; ------------------------------------------------------------------------
; Of the copy in slot and the one just loaded (r0), keeps the one with the
; higher version; the other is given back.
;
; @return C  clear
; ------------------------------------------------------------------------
keep_higher:
        ldx     slot
        lda     ext_tag,x
        sta     r1
        lda     ext_tag + 1,x
        sta     r1+1
        ldy     #TAG_VERSION
        lda     (r1),y
        cmp     (r0),y
        bcc     @newer

        ; The one there is as new: the loaded one goes.
        jsr     give_back_loaded
        clc
        rts

@newer:
        jsr     give_back_slot
        ; fall through

; ------------------------------------------------------------------------
; Puts the file just loaded into slot.
;
; @return C  clear
; ------------------------------------------------------------------------
store:
        ldx     slot
        lda     o65_text
        sta     ext_tag,x
        lda     o65_text + 1
        sta     ext_tag + 1,x
        lda     o65_handle
        sta     handle,x
        lda     o65_handle + 1
        sta     handle + 1,x
        lda     o65_data
        sta     data,x
        lda     o65_data + 1
        sta     data + 1,x
        txa
        lsr
        tax
        lda     #0
        sta     started,x
        clc
        rts

; ------------------------------------------------------------------------
; Looks for a kept extension with the name of the one at r0.
;
; @return C  set when there is one, slot then its slot (times 2)
; Changes r1.
; ------------------------------------------------------------------------
find_same:
        ldx     #0
@slot:
        txa
        lsr
        cmp     ext_count
        bcs     @none
        lda     ext_tag + 1,x
        beq     @next                   ; given back
        sta     r1+1
        lda     ext_tag,x
        sta     r1

        ; The names, to their ends.
        ldy     #TAG_EXTENSION
@char:
        lda     (r0),y
        cmp     (r1),y
        bne     @next
        iny
        cmp     #0
        bne     @char
        stx     slot
        sec
        rts
@next:
        inx
        inx
        bne     @slot
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Gives back the file o65_load just loaded.
; ------------------------------------------------------------------------
give_back_loaded:
        lda     o65_handle
        ldx     o65_handle + 1
        jsr     mem_dispose_handle
        lda     o65_data
        ldx     o65_data + 1
        jmp     mem_dispose_block

; ------------------------------------------------------------------------
; Gives back the extension in slot; the slot stays, empty.
; ------------------------------------------------------------------------
give_back_slot:
        ldx     slot
        lda     handle,x
        pha
        lda     handle + 1,x
        tax
        pla
        jsr     mem_dispose_handle
        ldx     slot
        lda     data,x
        pha
        lda     data + 1,x
        tax
        pla
        jsr     mem_dispose_block
        ldx     slot
        lda     #0
        sta     ext_tag,x
        sta     ext_tag + 1,x
        rts

; ------------------------------------------------------------------------
; Starts the extensions, the highest priority first: each is probed and
; started, or given back when its hardware is not there or its start
; fails; the interrupt routines of those started join the chain.
; ------------------------------------------------------------------------
ext_start_all:
        jsr     start_drives
@next:
        jsr     next_to_start
        bcc     @done
        jsr     start_one
        jmp     @next
@done:
        rts

; ------------------------------------------------------------------------
; Finds the extension not started yet with the highest priority (the
; first of equals), and marks it started.
;
; @return C  set when there is one, slot then its slot (times 2) and r0
;            its tag
; ------------------------------------------------------------------------
next_to_start:
        lda     #$FF
        sta     best
        ldx     #0
@slot:
        cpx     ext_count
        bcs     @chosen
        lda     started,x
        bne     @next
        txa
        asl
        tay
        lda     ext_tag + 1,y
        beq     @next
        sta     r0+1
        lda     ext_tag,y
        sta     r0
        ldy     #TAG_PRIORITY
        lda     (r0),y
        ldy     best
        cpy     #$FF
        beq     @better
        cmp     best_priority
        bcc     @next
        beq     @next
@better:
        sta     best_priority
        stx     best
@next:
        inx
        bne     @slot

@chosen:
        ldx     best
        cpx     #$FF
        beq     @none
        lda     #1
        sta     started,x
        txa
        asl
        sta     slot
        tax
        lda     ext_tag,x
        sta     r0
        lda     ext_tag + 1,x
        sta     r0+1
        sec
        rts
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Probes the extension in slot, starts it, and adds its interrupt routine
; to the chain; gives it back when its probe or its start says no.
; ------------------------------------------------------------------------
start_one:
        lda     #0
        sta     arg
        ldy     #TAG_PROBE
        jsr     call_field
        bcs     @give_back
        jsr     slot_tag
        ldy     #TAG_START
        jsr     call_field
        bcs     @give_back
        jmp     join_chains
@give_back:
        jmp     give_back_slot

; ------------------------------------------------------------------------
; Adds the interrupt and idle routines of the extension in slot, those it
; has, to their chains.
; ------------------------------------------------------------------------
join_chains:
        jsr     slot_tag
        ldy     #TAG_INTERRUPT + 1
        lda     (r0),y
        beq     @idle
        ldx     chain_count
        sta     chain + 1,x
        dey
        lda     (r0),y
        sta     chain,x
        inx
        inx
        stx     chain_count
@idle:
        ldy     #TAG_IDLE + 1
        lda     (r0),y
        beq     @done
        ldx     idle_count
        sta     idle_chain + 1,x
        dey
        lda     (r0),y
        sta     idle_chain,x
        inx
        inx
        stx     idle_count
@done:
        rts

; ------------------------------------------------------------------------
; Points r0 at the tag of the extension in slot.
; ------------------------------------------------------------------------
slot_tag:
        ldx     slot
        lda     ext_tag,x
        sta     r0
        lda     ext_tag + 1,x
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; Calls the routine whose address is in the tag at r0, if it has one.
;
; @param Y    the field
; @param arg  what the routine gets in A
; @return C   what the routine gives; clear when there is none
; ------------------------------------------------------------------------
call_field:
        lda     (r0),y
        sta     call + 1
        iny
        lda     (r0),y
        sta     call + 2
        ora     call + 1
        beq     @none
        lda     arg
        jmp     call
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Gives each drive that answered at start a storage extension, as the
; matching rule says; storage extensions no drive took are given back.
; All storage extensions count as started afterwards.
; ------------------------------------------------------------------------
start_drives:
        ldx     #DRIVES - 1
        lda     #$FF
@clear:
        sta     device_ext,x
        dex
        bpl     @clear
        ldx     #EXT_MAX - 1
        lda     #0
@served:
        sta     served,x
        dex
        bpl     @served

        lda     #0
        sta     drive
@drive:
        jsr     match_drive
        inc     drive
        lda     drive
        cmp     #DRIVES
        bcc     @drive
        ; fall through

; ------------------------------------------------------------------------
; Marks every storage extension started; gives back those no drive took
; and adds the others' routines to the chains.
; ------------------------------------------------------------------------
settle_storage:
        ldx     #0
@slot:
        cpx     ext_count
        bcs     @done
        txa
        asl
        sta     slot
        jsr     storage_at
        bcc     @next
        ldx     slot
        txa
        lsr
        tax
        lda     #1
        sta     started,x
        lda     served,x
        beq     @unused
        jsr     join_chains
        jmp     @next
@unused:
        jsr     give_back_slot
@next:
        lda     slot
        lsr
        tax
        inx
        bne     @slot
@done:
        rts

; ------------------------------------------------------------------------
; Gives the drive number drive a storage extension, if it answered: the
; best match first, the next when one's probe or start declines.
; ------------------------------------------------------------------------
match_drive:
        lda     drive
        asl
        tax
        lda     drive_message + 1,x
        beq     @done
        ldx     #EXT_MAX - 1
        lda     #0
@clear:
        sta     tried,x
        dex
        bpl     @clear

@choose:
        jsr     best_storage
        bcc     @done
        ldx     best
        lda     #1
        sta     tried,x
        txa
        asl
        sta     slot

        ; Probed and started with the device in A.
        lda     drive
        clc
        adc     #DRIVE_FIRST
        sta     arg
        jsr     slot_tag
        ldy     #TAG_PROBE
        jsr     call_field
        bcs     @choose
        jsr     slot_tag
        ldy     #TAG_START
        jsr     call_field
        bcs     @choose

        ldx     drive
        lda     best
        sta     device_ext,x
        tax
        lda     #1
        sta     served,x
@done:
        rts

; ------------------------------------------------------------------------
; Finds the best storage extension for drive not tried yet.
;
; @return C  set when there is one, best then its slot
; ------------------------------------------------------------------------
best_storage:
        lda     #$FF
        sta     best
        ldx     #0
@slot:
        cpx     ext_count
        bcs     @chosen
        txa
        asl
        sta     slot
        lda     tried,x
        bne     @next
        jsr     storage_at
        bcc     @next
        jsr     match_score
        beq     @next

        ; Better: a higher score, then priority, then version.
        ldx     best
        cpx     #$FF
        beq     @better
        cmp     best_score
        bcc     @next
        bne     @better
        ldy     #TAG_PRIORITY
        lda     (r0),y
        cmp     best_priority
        bcc     @next
        bne     @better
        ldy     #TAG_VERSION
        lda     (r0),y
        cmp     best_version
        bcc     @next
        beq     @next
@better:
        lda     score
        sta     best_score
        ldy     #TAG_PRIORITY
        lda     (r0),y
        sta     best_priority
        ldy     #TAG_VERSION
        lda     (r0),y
        sta     best_version
        lda     slot
        lsr
        sta     best
@next:
        lda     slot
        lsr
        tax
        inx
        bne     @slot

@chosen:
        lda     best
        cmp     #$FF
        beq     @none
        sec
        rts
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Tells whether the slot holds a storage extension, and points r0 at its
; tag.
;
; @return C  set when it does
; ------------------------------------------------------------------------
storage_at:
        ldx     slot
        lda     ext_tag + 1,x
        beq     @no
        jsr     slot_tag
        ldy     #TAG_KIND
        lda     (r0),y
        cmp     #KIND_STORAGE
        bne     @no
        sec
        rts
@no:
        clc
        rts

; ------------------------------------------------------------------------
; How well the storage extension at r0 matches drive: 2 when one of its
; texts is in the drive's message, 1 when it is for any drive, else 0.
;
; @return A  the score, also in score (Z set when 0)
; Changes r1 to r3.
; ------------------------------------------------------------------------
match_score:
        ldy     #TAG_MATCHES
        lda     (r0),y
        sta     r2
        iny
        lda     (r0),y
        sta     r2+1
        ora     r2
        bne     @texts
        lda     #1
        bne     @score

@texts:
        ; Each text, ending in 0; the list ends with an empty one.
        ldy     #0
        lda     (r2),y
        beq     @none
        jsr     in_message
        bcs     @found
@skip:
        ldy     #0
        lda     (r2),y
        inc     r2
        bne     @carry
        inc     r2+1
@carry:
        cmp     #0
        bne     @skip
        beq     @texts
@found:
        lda     #2
        bne     @score
@none:
        lda     #0
@score:
        sta     score
        rts

; ------------------------------------------------------------------------
; Tells whether the text at r2 is in drive's message.
;
; @return C  set when it is
; Changes r1 and r3.
; ------------------------------------------------------------------------
in_message:
        lda     drive
        asl
        tax
        lda     drive_message,x
        sta     r1
        lda     drive_message + 1,x
        sta     r1+1
@start:
        ldy     #0
@char:
        lda     (r2),y
        beq     @found
        cmp     (r1),y
        bne     @on
        iny
        bne     @char
@on:
        ldy     #0
        lda     (r1),y
        beq     @not_found
        inc     r1
        bne     @start
        inc     r1+1
        bne     @start
@found:
        sec
        rts
@not_found:
        clc
        rts

; ------------------------------------------------------------------------
; The idle chain, from the event loop while there is no event and from
; do_io: calls each started extension's idle routine, which does a piece
; of its work. Changes r0 to r3.
; ------------------------------------------------------------------------
ext_idle:
        ldx     #0
@link:
        cpx     idle_count
        bcs     @done
        stx     idle_link
        lda     idle_chain,x
        sta     call + 1
        lda     idle_chain + 1,x
        sta     call + 2
        jsr     call
        ldx     idle_link
        inx
        inx
        bne     @link
@done:
        rts

; ------------------------------------------------------------------------
; The interrupt chain, from the IRQ: calls each started extension's
; interrupt routine. Uses no zero page.
;
; @param A  the round: 0 for the frame's, 1 for the half-way one; each
;           routine gets it in A
; ------------------------------------------------------------------------
ext_interrupt:
        sta     round
        ldx     #0
@link:
        cpx     chain_count
        bcs     @done
        stx     link
        lda     chain,x
        sta     irq_call + 1
        lda     chain + 1,x
        sta     irq_call + 2
        lda     round
        jsr     irq_call
        ldx     link
        inx
        inx
        bne     @link
@done:
        rts

        .segment "DATA"

; The IRQ's own call: the main program's (call) may be half written.
irq_call:
        jmp     $0000
