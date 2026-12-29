; Calls of segments (docs/plan.md, "Segments"): seg_call calls an entry of a
; segment of the program it is called from, reading it when it is not in
; memory; seg_hold keeps one there, with its data, between calls. A segment
; is a library of its program's own (library.s), so one in use is one with
; users: nothing else is kept here.
;
; A program has one segment in use at a time, in a call or held: a call of
; another meanwhile stops it, as a BRK does (MAIN_BRK). The same one may be
; called again. The main program reads one that is not in memory
; (MAIN_SEGMENT), as it can tell the user of it and ask for the disk.
;
; Whose code calls is told by the return address (mem_owner_of).

        .include "memory.inc"
        .include "tag.inc"
        .include "segment.inc"

        .export seg_call, seg_hold

        .importzp r0, r1, WIDGETS_MAX   ; WIDGETS_MAX: library.s's
        .import lib_find, lib_use, let_go, slot_tag, slot_owner, users
        .import mem_owner_of, first_block, next_block ; memory.s's

        .segment "HIBSS"

; The segment asked for, as lib_use takes it (SEGMENT_NAME): its number and
; the program's tag. Each call writes them again: another program may call
; one while a message box is open.
number:     .res 1
tag:        .res 2
owner:      .res 1              ; the program's

        .segment "HICODE"

; ------------------------------------------------------------------------
; Calls an entry of a segment (jump table; the SDK's SEG_CALL): two bytes
; follow the JSR, the segment's number and the entry's. A, X, Y, the flags
; and r0 to r3 go to the entry and come back from it as they are.
;
; The entry is reached with an RTI, which gives it its flags, and returns
; to after, for which the same is kept on the stack.
; ------------------------------------------------------------------------
seg_call:
        pha                             ; room for after and the entry
        pha
        pha
        pha
        php
        clc
        bcc     save                    ; always
after:
        php
        sec
save:
        pha
        txa
        pha
        tya
        pha
        ldx     #7
@push:
        lda     r0,x
        pha
        dex
        bpl     @push

; What is on the stack then, from $0101 + S, under the flags: seg_call's
; three, or where after returns to.
S_ENTRY         = $0101 + 12
S_AFTER         = S_ENTRY + 2
S_RETURN        = S_AFTER + 2

        tsx
        bcs     ended

        lda     S_RETURN,x
        sta     r1
        adc     #3                      ; past the two bytes, for an RTI
        sta     S_RETURN,x
        lda     S_RETURN + 1,x
        sta     r1 + 1
        adc     #0
        sta     S_RETURN + 1,x
        ldy     #2
        lda     (r1),y
        sta     S_ENTRY,x               ; its number for now
        dey
        lda     (r1),y
        sta     number
        jsr     program
        jsr     take
        sta     r0
        stx     r0 + 1
        tsx
        lda     S_ENTRY,x               ; its JMP: 3 bytes each
        asl
        adc     S_ENTRY,x               ; C clear: a number below 85
        adc     r0
        sta     S_ENTRY,x
        lda     r0 + 1
        adc     #0
        sta     S_ENTRY + 1,x
        lda     #<(after - 1)           ; for the entry's RTS
        sta     S_AFTER,x
        lda     #>(after - 1)
        sta     S_AFTER + 1,x
back:
        ldx     #<-8
@pull:
        pla
        sta     <(r0 + 8),x             ; (zero page, so it wraps)
        inx
        bne     @pull
        pla
        tay
        pla
        tax
        pla
        rti

; The entry has returned: C set, X the stack.
ended:
        txa
        adc     #S_ENTRY - $0103 - 1
        tax
        jsr     program_at
        jsr     end_use
        jmp     back

; ------------------------------------------------------------------------
; Keeps a segment of the program it is called from in memory (jump table),
; reading it if need be, until let go of as often: its data stay as its
; calls leave them. Changes all registers and r0 to r3.
;
; @param A  its number; 0: lets go of the one held
; ------------------------------------------------------------------------
seg_hold:
        sta     number
        jsr     program_of_us
        lda     number
        beq     end_use
        ; fall through

; ------------------------------------------------------------------------
; Takes segment number of the program (program's tag and owner) into use,
; reading it if need be. Returns only when it could.
;
; @return A  its entry table, low byte (X high byte)
; ------------------------------------------------------------------------
take:
        jsr     used
        bmi     @free
        jsr     slot_tag
        ldy     #TAG_LIBRARY            ; its name: the number
        lda     (r0),y
        cmp     number
        bne     stop                    ; another one's in use
@free:
        lda     #<number
        ldx     #>number
        jsr     lib_find
        lda     #<number                ; (these keep C)
        ldx     #>number
        bcs     @read
        jmp     lib_use
@read:
        jmp     MAIN_SEGMENT

; Stops the program that called: MAIN_BRK gets where the JSR ends.
stop:
        lda     #0                      ; both written by program
at_lo   = * - 1
        ldx     #0
at_hi   = * - 1
        jmp     MAIN_BRK

; ------------------------------------------------------------------------
; Ends one use of the segment owner has in use, if any.
; ------------------------------------------------------------------------
end_use:
        jsr     used
        bmi     done
        lda     #0                      ; its program's use: only counted
        jmp     let_go

; ------------------------------------------------------------------------
; Finds the segment owner has in use.
;
; @return X  its slot (library.s); N set when there is none
; ------------------------------------------------------------------------
used:
        ldx     #<(WIDGETS_MAX - 1)
@slot:
        lda     slot_owner,x
        cmp     owner
        bne     @next
        lda     users,x
        bne     @found
@next:
        dex
        bpl     @slot
@found:
        txa
done:
        rts

; ------------------------------------------------------------------------
; Sets tag and owner for the program that called the routine this is
; called from (program_of_us); or whose address is on the stack where
; $0103 + X says (program_at), or in r1 (program). When that is in no
; program, MAIN_BRK gets the address.
;
; A program's code is told from its segments', which may call too, by the
; tag it starts with; what never moves is code.
; ------------------------------------------------------------------------
program_of_us:
        tsx
program_at:
        lda     $0103,x                 ; past our own return address
        sta     r1
        lda     $0104,x
        sta     r1 + 1
program:
        lda     r1
        sta     at_lo
        ldx     r1 + 1
        stx     at_hi
        jsr     mem_owner_of
        bcs     stop
        cmp     #OWNER_MAIN
        bcc     stop
        sta     owner
        jsr     first_block
@block:
        ldy     #H_OWNER
        lda     (r0),y
        cmp     owner
        bne     @next
        dey
        .assert H_FLAGS = H_OWNER - 1, error, "program's dey"
        lda     (r0),y
        and     #BF_STAYS
        beq     @next
        ldy     #HEADER + TAG_KIND
        lda     (r0),y
        cmp     #KIND_SEGMENT
        bne     @found
@next:
        jsr     next_block
        bcc     @block
@found:
        lda     r0
        clc
        adc     #HEADER
        sta     tag
        lda     r0 + 1
        adc     #0
        sta     tag + 1
        rts
