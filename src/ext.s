; The loaded extensions (docs/plan.md, "KERNAL extensions"): the list of
; them, starting them, and their interrupt chain.
;
; ext_add takes each file the loader read; of two with the same name the
; higher version is kept. ext_start_all then goes through them by
; priority, the highest first: an extension whose probe does not find its
; hardware, or whose start fails, is given back; the others' interrupt
; routines join the chain, which the IRQ calls each round.

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"

        .export ext_add, ext_start_all, ext_interrupt, ext_count, ext_tag
        .export chain                   ; for the tests

        .import o65_handle, o65_text, o65_data
        .import mem_dispose_handle, mem_dispose_block
        .importzp r0, r1

EXT_MAX         = 8             ; extensions loaded at once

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
        jsr     next_to_start
        bcc     @done
        jsr     start_one
        jmp     ext_start_all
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
        ldy     #TAG_PROBE
        jsr     call_field
        bcs     @give_back
        jsr     slot_tag
        ldy     #TAG_START
        jsr     call_field
        bcs     @give_back

        ; Its interrupt routine, if it has one, joins the chain.
        jsr     slot_tag
        ldy     #TAG_INTERRUPT + 1
        lda     (r0),y
        beq     @done
        ldx     chain_count
        cpx     #EXT_MAX * 2
        bcs     @done
        sta     chain + 1,x
        dey
        lda     (r0),y
        sta     chain,x
        inx
        inx
        stx     chain_count
@done:
        rts
@give_back:
        jmp     give_back_slot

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
; @param Y  the field
; @return C  what the routine gives; clear when there is none
; ------------------------------------------------------------------------
call_field:
        lda     (r0),y
        sta     call + 1
        iny
        lda     (r0),y
        sta     call + 2
        ora     call + 1
        beq     @none
        jmp     call
@none:
        clc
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
