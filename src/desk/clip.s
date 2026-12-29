; The clipboard (docs/plan.md, "The clipboard"; sdk/clipboard.inc): one
; block of the desktop's, so it outlives the application it came from.
; Copy asks for a new one (clip_new), writes the data in it and hands it
; over (clip_done); only then does the old one go. Paste reads it where it
; lies (clip_open, clip_close).
;
; With a memory KEXT it waits in expansion memory, and is in the heap only
; while it is open. Without one it waits in the RAM under the I/O chips
; (under.inc). Where there is no room for it, it stays in the heap.
;
; clip_type is 0 while clip_done is at work, so an application stopped in
; the middle of it (RUN/STOP+RESTORE) leaves an empty clipboard, not half
; a one.

        .include "tag.inc"
        .include "memory.inc"
        .include "xmem.inc"
        .include "app.inc"
        .include "clipboard.inc"
        .include "under.inc"

        .export clip_start, clip_new, clip_done, clip_open, clip_close
        .export clip_forget

        .importzp r0, r1, r2, r3
        .import mem_new_handle, mem_dispose_handle, mem_lock, mem_unlock
        .import under_copy
        .import kext_find, active_owner, slot_name_to_r1
        .import clip_type               ; shared.s

        .segment "DATA"

; The KEXT's entries, their addresses written by clip_start. Without one
; these do the same with the RAM under the I/O chips.
        .assert XM_FREE = XM_ALLOC + 1 && XM_STASH = XM_ALLOC + 2 && XM_FETCH = XM_ALLOC + 3, error, "clip_start's order"
xm_alloc:   jmp under_alloc
xm_free:    jmp no_room                 ; nothing to do: an rts
xm_stash:   jmp under_stash
xm_fetch:   jmp under_fetch
XM_END      = * - xm_alloc

; Handles: a high byte of 0 is none.
block:      .word 0             ; the clipboard's while it is in the heap
fresh:      .word 0             ; the new one's, from clip_new to clip_done
place:      .word 0             ; its block in expansion memory, or not
                                ; 0 under the I/O chips; 0: none

        .segment "BSS"

size:       .res 2              ; the clipboard's bytes, header and all
fresh_size: .res 2              ; and the new one's
length:     .res 4              ; clip_new's arguments, the sizes in the
own         = length + 2        ; header's order
type:       .res 1

        .segment "ONCE"

; ------------------------------------------------------------------------
; Finds the memory KEXT, if there is one. The clipboard is empty. Called
; as the desktop starts; changes r0.
; ------------------------------------------------------------------------
clip_start:
        lda     #CLIP_NONE
        sta     clip_type
        lda     #KIND_MEMORY
        jsr     kext_find
        bcs     @found
        cpy     #XM_VERSION
        bcc     @found
        stx     r0 + 1
        ldx     #0
        adc     #3 * XM_ALLOC - 1       ; C set
@entry:
        sta     xm_alloc + 1,x
        tay
        lda     r0 + 1
        adc     #0                      ; the address's carry
        sta     xm_alloc + 2,x
        sta     r0 + 1
        inx
        inx
        inx
        cpx     #XM_END
        beq     @found
        tya
        clc
        adc     #3
        jmp     @entry
@found:
        rts

        .segment "CODE"

; ------------------------------------------------------------------------
; The KEXT's entries without one (xmem.inc), for the one block of size
; bytes that fits under the I/O chips.
; ------------------------------------------------------------------------
        .assert <UNDER_CLIP = 0 && <UNDER_CLIP_SIZE = 0, error, "whole pages"
under_alloc:
        lda     size + 1
        cmp     #>UNDER_CLIP_SIZE       ; C set: too large
        ldx     #1                      ; a place that is not 0
        rts
under_stash:
        ldy     #>UNDER_CLIP
        sty     r1 + 1
        ldy     #0
        sty     r1
        jmp     under_copy
under_fetch:
        ldy     r0
        sty     r1
        ldy     r0 + 1
        sty     r1 + 1
        ldy     #>UNDER_CLIP
        sty     r0 + 1
        ldy     #0
        sty     r0
        jmp     under_copy

no_room:                                ; clip_new's way out, C set
        rts

; ------------------------------------------------------------------------
; Makes a new clipboard (jump table), its header filled in: the caller
; writes the data after that (CL_DATA), then calls clip_done. The old one
; stays until then. Keeps self; changes r0 to r3.
;
; @param A   the text's bytes, low byte (X high byte)
; @param r0  the own part's bytes, 0 for none
; @param Y   the type: CLIP_
; @return A  the header, low byte (X high byte); C set when there is no
;            room, the old one then still there
; ------------------------------------------------------------------------
clip_new:
        sta     length
        stx     length + 1
        sty     type
        lda     r0
        sta     own
        lda     r0 + 1
        sta     own + 1
        jsr     drop_fresh              ; one never handed over

        ; The size; as much as the whole heap is no room at once.
        lda     length
        clc
        adc     own
        tay
        lda     length + 1
        adc     own + 1
        bcs     no_room
        cmp     #>HEAP_END
        bcs     no_room
        tax
        tya
        adc     #CL_DATA                ; C clear
        bcc     @sized
        inx
@sized:
        sta     fresh_size
        stx     fresh_size + 1
        jsr     new_block
        bcs     no_room
        sta     fresh
        stx     fresh + 1
        jsr     mem_lock
        sta     r2
        stx     r2 + 1

        .assert CL_TYPE = 0 && CL_LENGTH = 1 && CL_OWN = 3, error, "the header's order"
        ldy     #CL_TYPE
        lda     type
        sta     (r2),y
@field:
        lda     length,y
        iny
        sta     (r2),y
        cpy     #CL_FROM - 1
        bne     @field

        ; The active application's name, or an empty one when none is.
        iny
        lda     #0
        sta     (r2),y
        jsr     active_owner
        beq     @named
        and     #OWNER_FIRST_APP - 1    ; its slot
        tax
        jsr     slot_name_to_r1
        lda     r1                      ; r1 so that Y goes for both
        sec
        sbc     #CL_FROM
        sta     r1
        bcs     @copy
        dec     r1 + 1
@copy:
        ldy     #CL_FROM
@char:
        lda     (r1),y
        sta     (r2),y
        beq     @named
        iny
        cpy     #CL_DATA - 1
        bne     @char
        lda     #0
        sta     (r2),y
@named:
        lda     r2
        ldx     r2 + 1
        clc
        rts

; ------------------------------------------------------------------------
; Puts the new clipboard in the old one's place (jump table), and out of
; the heap when there is room. Without a new one it does nothing.
; Keeps self; changes r0 to r3.
; ------------------------------------------------------------------------
clip_done:
        lda     fresh + 1
        beq     done
        lda     #CLIP_NONE
        sta     clip_type
        jsr     drop_block
        lda     place
        ora     place + 1
        beq     @take
        lda     place
        ldx     place + 1
        jsr     xm_free
        lda     #0
        sta     place
        sta     place + 1
@take:
        lda     fresh_size
        sta     size
        lda     fresh_size + 1
        sta     size + 1
        lda     fresh
        ldx     fresh + 1
        ldy     #0                      ; first: never both have it
        sty     fresh + 1
        sta     block
        stx     block + 1

        ; Its units of expansion memory: size / XM_UNIT, rounded up.
        .assert XM_UNIT = $1000, error, "clip_done's units"
        lda     size
        cmp     #1                      ; C set when not 0
        lda     size + 1
        adc     #$0F
        ror
        lsr
        lsr
        lsr
        ldx     #0
        ldy     #OWNER_MAIN
        jsr     xm_alloc
        bcs     @stays
        sta     place
        stx     place + 1
        jsr     copy_arguments
        jsr     xm_stash
        jsr     drop_block
        jmp     @filled
@stays:
        jsr     unlock
@filled:
        lda     type
        sta     clip_type
done:
        rts

no_clip:
        sec
        rts

; ------------------------------------------------------------------------
; Opens the clipboard for reading (jump table), back in the heap first. It stays where it is until clip_close. Keeps self; changes r0 to
; r3.
;
; @return A  the header, low byte (X high byte); C set when it is empty,
;            or when it has no room to come back (it is kept then)
; ------------------------------------------------------------------------
clip_open:
        lda     clip_type
        beq     no_clip
        lda     block + 1
        bne     @there                  ; it stayed, or is open already
        lda     size
        ldx     size + 1
        jsr     new_block
        bcs     no_clip
        sta     block
        stx     block + 1
        jsr     copy_arguments
        jsr     xm_fetch
@there:
        jsr     lock
        clc
        rts

; ------------------------------------------------------------------------
; Lets go of what an application that ended (app.s) had still going on: a
; new clipboard not handed over, the clipboard open.
; ------------------------------------------------------------------------
clip_forget:
        jsr     drop_fresh
        ; fall through

; ------------------------------------------------------------------------
; Closes the clipboard again (jump table): its block may move from now on,
; or goes when the clipboard has a place elsewhere. Keeps self; changes
; r0 to r3.
; ------------------------------------------------------------------------
clip_close:
        lda     place
        ora     place + 1
        bne     drop_block
unlock:
        lda     block
        ldx     block + 1
        beq     done
        jmp     mem_unlock

; ------------------------------------------------------------------------
; Gives the clipboard's block in the heap back, if there is one.
; ------------------------------------------------------------------------
drop_block:
        ldx     #block - block
        .byte   $2C                     ; BIT abs: skips the LDX below

; ------------------------------------------------------------------------
; Gives back a new clipboard not handed over, if there is one.
; ------------------------------------------------------------------------
drop_fresh:
        ldx     #fresh - block
        ldy     block + 1,x
        beq     done
        lda     #0
        sta     block + 1,x
        lda     block,x
        pha
        tya
        tax
        pla
        jmp     mem_dispose_handle

; ------------------------------------------------------------------------
; Takes a block of the desktop's that may move.
;
; @param A  its size, low byte (X high byte)
; @return A  its handle, low byte (X high byte); C set when there is no room
; ------------------------------------------------------------------------
new_block:
        ldy     #OWNER_MAIN
        jmp     mem_new_handle

; ------------------------------------------------------------------------
; Locks the clipboard's block.
;
; @return A  its address, low byte (X high byte)
; ------------------------------------------------------------------------
lock:
        lda     block
        ldx     block + 1
        jmp     mem_lock

; ------------------------------------------------------------------------
; Gives xm_stash and xm_fetch their arguments: all of the clipboard's
; block, locked, and its place.
; ------------------------------------------------------------------------
copy_arguments:
        jsr     lock
        sta     r0
        stx     r0 + 1
        lda     place
        sta     r1
        lda     place + 1
        sta     r1 + 1
        lda     #0
        sta     r2
        sta     r2 + 1
        sta     r3
        lda     size
        ldx     size + 1
        rts
