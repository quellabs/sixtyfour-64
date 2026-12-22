; Unit test of the directory library's DIR_SORT (libraries/directory.s,
; assembled in whole), run under sim65: tables of names as DIR_READ gives
; them, sorted by name, by type, by size and back to the disk's order, for 0 to 128 files.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../libraries/directory.s"

        .export _main
        .import _exit

        .segment "RODATA"

; A directory: names with their types and blocks, as on the disk; then the order each
; DIR_BY_ gives, as numbers in it.
.macro NAMED text, letter, size
        .byte   text, 0, letter
        .word   size
.endmacro
t_names:
        NAMED   "ZEBRA", 'U', 5            ; 0
        NAMED   "note", 'S', 700             ; 1: as if in capitals
        NAMED   "NOTEPAD", 'U', 5          ; 2
        NAMED   "NOTE", 'S', 256             ; 3: as 1, later on the disk
        NAMED   "ABCDEFGHIJKLMNOP", 'P', 255 ; 4
        NAMED   "10", 'S', 0               ; 5
        NAMED   "", 'P', 1                 ; 6
        NAMED   "ABCDEFGHIJKLMNOO", 'U', 700 ; 7
        NAMED   "2", 'S', 65535                ; 8
        .byte   $CE, $CF, $D4, 'E', 0, 'U', 6, 0 ; 9: NOTE, shifted letters
T_NAMES         = 10
t_by_name:  .byte 6, 5, 8, 7, 4, 1, 3, 9, 2, 0
t_by_type:  .byte 6, 4, 5, 8, 1, 3, 7, 9, 2, 0
t_by_size:  .byte 8, 7, 1, 3, 4, 9, 2, 0, 6, 5
t_by_disk:  .byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9

        .segment "BSS"

t_check:    .res 1
t_n:        .res 1              ; many's files
t_count:    .res 1              ; the files sorted
t_seed:     .res 1
t_table:    .res 256            ; the table sorted
            .res 1              ; and the bytes after it, left alone
t_guard:    .res 1
t_disk:     .res 256            ; the names' addresses, in the disk's order
t_block:    .res 128 * 4        ; many's names: two characters, 0, a type

        .segment "CODE"

; Sorts the names and fails unless they are in the order expected.
.macro SORTED how, expected
        ldy     #how
        jsr     t_sort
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
        lda     #0
        sta     t_check

        ; 1-7: each order, from another each time.
        jsr     t_fill
        SORTED  DIR_BY_NAME, t_by_name
        SORTED  DIR_BY_DISK, t_by_disk
        SORTED  DIR_BY_TYPE, t_by_type
        SORTED  DIR_BY_NAME, t_by_name
        SORTED  DIR_BY_TYPE, t_by_type
        SORTED  DIR_BY_SIZE, t_by_size
        SORTED  DIR_BY_DISK, t_by_disk

        ; 8-136: 0 to 128 files, by name, then in the disk's order again;
        ; nothing written past the table.
        lda     #0
        sta     t_n
@many:
        inc     t_check
        jsr     t_make
        ldy     #DIR_BY_NAME
        jsr     t_sort
        jsr     t_rising
        ldy     #DIR_BY_DISK
        jsr     t_sort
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
        tya                             ; past its 0, type and blocks
        clc
        adc     #4
        adc     r0
        sta     r0
        bcc     :+
        inc     r0 + 1
:       cpx     #T_NAMES * 2
        bcc     @name
        lda     #T_NAMES
        sta     t_count
        rts

; DIR_SORT on the table, by the order Y.
t_sort:
        lda     #<t_table
        sta     r1
        lda     #>t_table
        sta     r1 + 1
        lda     t_count
        jmp     entries + 3 * DIR_SORT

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
        sta     t_count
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
