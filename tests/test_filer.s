; Unit test of the filer's sorting (apps/filer.s, assembled in whole), run
; under sim65: lists of names in blocks as DIRECTORY gives them, sorted by
; name, by type and back to the disk's order, for 0 to 128 files.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/filer.s"

        .export _main
        .import _exit

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "RODATA"

; A directory: names with their types, as on the disk; then the order each
; SORT_ gives, as numbers in it.
.macro NAMED text, letter
        .byte   text, 0, letter
.endmacro
t_names:
        NAMED   "ZEBRA", 'U'            ; 0
        NAMED   "note", 'S'             ; 1: as if in capitals
        NAMED   "NOTEPAD", 'U'          ; 2
        NAMED   "NOTE", 'S'             ; 3: as 1, later on the disk
        NAMED   "ABCDEFGHIJKLMNOP", 'P' ; 4
        NAMED   "10", 'S'               ; 5
        NAMED   "", 'P'                 ; 6
        NAMED   "ABCDEFGHIJKLMNOO", 'U' ; 7
        NAMED   "2", 'S'                ; 8
        .byte   $CE, $CF, $D4, 'E', 0, 'U'      ; 9: NOTE, shifted letters
T_NAMES         = 10
t_by_name:  .byte 6, 5, 8, 7, 4, 1, 3, 9, 2, 0
t_by_type:  .byte 6, 4, 5, 8, 1, 3, 7, 9, 2, 0
t_by_disk:  .byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9

        .segment "BSS"

t_check:    .res 1
t_n:        .res 1              ; many's files
t_seed:     .res 1
t_table:    .res 256            ; the table sorted
            .res 1              ; and the bytes after it, left alone
t_guard:    .res 1
t_disk:     .res 256            ; the names' addresses, in the disk's order
t_block:    .res 128 * 4        ; many's names: two characters, 0, a type

        .segment "CODE"

; Sorts the names and fails unless they are in the order expected.
.macro SORTED how, expected
        lda     #how
        sta     order
        jsr     sort
        lda     #<expected
        sta     r0
        lda     #>expected
        sta     r0 + 1
        jsr     t_in_order
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
; ------------------------------------------------------------------------
_main:
        lda     #$4C                    ; the desktop's upper
        sta     upper
        lda     #<t_upper
        sta     upper + 1
        lda     #>t_upper
        sta     upper + 2
        lda     #<t_table
        sta     table_lo
        lda     #>t_table
        sta     table_hi
        lda     #0
        sta     index
        sta     t_check

        ; 1-6: each order, from another each time.
        jsr     t_fill
        SORTED  SORT_NAME, t_by_name
        SORTED  SORT_DISK, t_by_disk
        SORTED  SORT_TYPE, t_by_type
        SORTED  SORT_NAME, t_by_name
        SORTED  SORT_TYPE, t_by_type
        SORTED  SORT_DISK, t_by_disk

        ; 7-135: 0 to 128 files, by name, then in the disk's order again;
        ; nothing written past the table.
        lda     #0
        sta     t_n
@many:
        inc     t_check
        jsr     t_make
        lda     #SORT_NAME
        sta     order
        jsr     sort
        jsr     t_rising
        lda     #SORT_DISK
        sta     order
        jsr     sort
        lda     t_n
        asl     a
        tay
        beq     @whole
@entry:
        dey
        lda     t_table,y
        cmp     t_disk,y
        bne     t_fail
        tya
        bne     @entry
@next:
        inc     t_n
        lda     t_n
        cmp     #129
        bcc     @many
        lda     #0
        tax
        jmp     _exit
@whole:                                 ; 128 (all 256 bytes), or none
        lda     t_n
        beq     @next
@byte:
        lda     t_table,y
        cmp     t_disk,y
        bne     t_fail
        iny
        bne     @byte
        beq     @next

t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Points t_table at t_names, in the disk's order.
; ------------------------------------------------------------------------
t_fill:
        lda     #<t_names
        sta     r0
        lda     #>t_names
        sta     r0 + 1
        ldx     #0
@name:
        lda     r0
        sta     t_table,x
        sta     t_disk,x
        inx
        lda     r0 + 1
        sta     t_table,x
        sta     t_disk,x
        inx
        ldy     #$FF
@end:
        iny
        lda     (r0),y
        bne     @end
        tya                             ; past its 0 and its type
        clc
        adc     #2
        adc     r0
        sta     r0
        bcc     :+
        inc     r0 + 1
:       cpx     #T_NAMES * 2
        bcc     @name
        lda     #T_NAMES
        sta     count
        rts

; Fails unless the table has the names in the order at r0.
t_in_order:
        inc     t_check
        ldy     #0
@name:
        lda     (r0),y
        asl     a
        tax
        lda     t_disk,x
        pha
        inx
        lda     t_disk,x
        pha
        tya
        asl     a
        tax
        pla
        cmp     t_table + 1,x
        bne     @wrong
        pla
        cmp     t_table,x
        bne     @wrong
        iny
        cpy     #T_NAMES
        bcc     @name
        rts
@wrong:
        jmp     t_fail

; ------------------------------------------------------------------------
; Makes t_n names of two letters each from A to P, many of them alike.
; ------------------------------------------------------------------------
t_make:
        lda     #<t_block
        sta     r0
        lda     #>t_block
        sta     r0 + 1
        lda     t_n
        sta     count
        sta     t_seed
        lda     #$5A
        sta     t_table + 256
        sta     t_guard
        ldx     #0
        lda     t_n
        beq     @done
        sta     r1
@name:
        lda     r0
        sta     t_table,x
        sta     t_disk,x
        inx
        lda     r0 + 1
        sta     t_table,x
        sta     t_disk,x
        inx
        ldy     #0
        jsr     t_letter
        jsr     t_letter
        lda     #0
        sta     (r0),y
        iny
        lda     #'S'
        sta     (r0),y
        lda     r0
        clc
        adc     #4
        sta     r0
        bcc     :+
        inc     r0 + 1
:       dec     r1
        bne     @name
@done:
        rts

t_letter:
        lda     t_seed                  ; times 5, plus 17
        asl     a
        asl     a
        clc
        adc     t_seed
        clc
        adc     #17
        sta     t_seed
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        ora     #$40
        clc
        adc     #1
        sta     (r0),y
        iny
        rts

; Fails unless each name of the table comes after the one before it, those
; alike in the disk's order; and unless the bytes after it are as they were.
t_rising:
        lda     t_table + 256
        cmp     #$5A
        bne     @wrong
        lda     t_n
        cmp     #2
        bcc     @done
        sbc     #1
        sta     r2                      ; the pairs to look at
        ldx     #0
@pair:
        lda     t_table,x
        sta     r0
        lda     t_table + 1,x
        sta     r0 + 1
        lda     t_table + 2,x
        sta     r1
        lda     t_table + 3,x
        sta     r1 + 1
        ldy     #0
        lda     (r0),y
        cmp     (r1),y
        bne     @differ
        iny
        lda     (r0),y
        cmp     (r1),y
        bne     @differ
        lda     r0                      ; alike
        cmp     r1
        lda     r0 + 1
        sbc     r1 + 1
@differ:
        bcs     @wrong
        inx
        inx
        dec     r2
        bne     @pair
@done:
        rts
@wrong:
        jmp     t_fail

; The desktop's upper (src/tv/controls.s).
t_upper:
        cmp     #'a'
        bcc     @done
        cmp     #'z' + 1
        bcs     @done
        and     #$DF
@done:
        rts
