; Where programs were read from (docs/plan.md, "Reading by place"): the
; places of the last few files load_file read, so that one read again (a
; library purged, an application started again) is opened without the
; directory search. Only drives whose extension tells places have any.
;
; A file is known by its drive and a sum of its name. Its place holds the
; disk's ID, so the drive refuses it on another disk; and every write to a
; drive, a file's or a command's (begin_io), makes its places forgotten, as
; the file may have been replaced. A disk changed for one with the same ID
; (a copy) is not noticed.

        .include "request.inc"

        .export place_find, place_keep, place_drop, place_forget

        .importzp r0, r1

PLACES      = 8
        .assert PLACES * PLACE_SIZE <= 256, error, "a place's index is a byte"

        .segment "HIBSS"

; Each slot's file.
drive:      .res PLACES         ; the drive it is on, or 0: an empty slot
sum1:       .res PLACES         ; its name's sums
sum2:       .res PLACES
places:     .res PLACES * PLACE_SIZE
next_slot:  .res 1              ; the slot the next one goes in
slot:       .res 1              ; place_find's: where it was found
want_drive: .res 1              ; and what it looked for
want1:      .res 1
want2:      .res 1

        .segment "HICODE"

; ------------------------------------------------------------------------
; Looks for a file's place, and remembers which file it was for place_keep
; and place_drop.
;
; @param A   its drive
; @param r0  the request whose RQ_PLACE gets the place
; @param r1  its name, ending in 0
; @return C  set when it is not known
; ------------------------------------------------------------------------
place_find:
        sta     want_drive
        ; Two sums, as Fletcher's: of the characters, and of the sums so
        ; far, so that their order counts.
        ldy     #0
        sty     want1
        sty     want2
@char:
        lda     (r1),y
        beq     @summed
        clc
        adc     want1
        adc     #0
        sta     want1
        clc
        adc     want2
        adc     #0
        sta     want2
        iny
        bne     @char
@summed:
        ldx     #PLACES - 1
@slot:
        lda     drive,x
        cmp     want_drive
        bne     @next
        lda     sum1,x
        cmp     want1
        bne     @next
        lda     sum2,x
        cmp     want2
        beq     @found
@next:
        dex
        bpl     @slot
        sec
        rts
@found:
        stx     slot
        jsr     index
@byte:
        lda     places,x
        sta     (r0),y
        inx
        iny
        cpy     #RQ_PLACE + PLACE_SIZE
        bne     @byte
        clc
        rts

; ------------------------------------------------------------------------
; Keeps the place of the file place_find did not find, over the oldest.
;
; @param r0  the request with it in RQ_PLACE; 0 is none, and not kept
; ------------------------------------------------------------------------
place_keep:
        ldy     #RQ_PLACE
        lda     (r0),y
        beq     done
        ldx     next_slot
        dex
        bpl     @slot
        ldx     #PLACES - 1
@slot:
        stx     next_slot
        lda     want_drive
        sta     drive,x
        lda     want1
        sta     sum1,x
        lda     want2
        sta     sum2,x
        jsr     index
@byte:
        lda     (r0),y
        sta     places,x
        inx
        iny
        cpy     #RQ_PLACE + PLACE_SIZE
        bne     @byte
done:
        rts

; ------------------------------------------------------------------------
; Gives slot X's place's index in places in X, and RQ_PLACE in Y.
; ------------------------------------------------------------------------
index:
        txa
        asl
        asl
        tax
        .assert PLACE_SIZE = 4, error, "index multiplies by 4"
        ldy     #RQ_PLACE
        rts

; ------------------------------------------------------------------------
; Forgets the place place_find found: the file is not there.
; ------------------------------------------------------------------------
place_drop:
        ldx     slot
        lda     #0
        sta     drive,x
        rts

; ------------------------------------------------------------------------
; Forgets the places on a drive: it is written to.
;
; @param A  the drive; kept, as is Y
; ------------------------------------------------------------------------
place_forget:
        ldx     #PLACES - 1
@slot:
        cmp     drive,x
        bne     @next
        pha
        lda     #0
        sta     drive,x
        pla
@next:
        dex
        bpl     @slot
        rts
