; Unit test of the filer's size column (apps/filer.s, assembled in whole),
; run under sim65: draw_size puts a file's blocks into the draw buffer, up
; to the column before the row's last, and leaves the row alone when they
; would touch the name.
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

ROW             = 24            ; the cells looked at

        .segment "BSS"

t_check:    .res 1
t_view:     .res LISTBOX_SIZE
t_file:     .res 8              ; "AB", 0, its type, its blocks

        .segment "RODATA"

; Each case: the blocks, the row's width, buf_at, the bits, the row then.
.macro CASE blocks, width, name_end, look, row
        .word   blocks
        .byte   width, name_end, look, row
        .assert .strlen(row) = ROW, error, "a row is as long as ROW"
.endmacro
t_cases:
        CASE    0, 23, 3, 0, ".....................0.."
        CASE    7, 23, 3, 0, ".....................7.."
        CASE    10, 23, 17, 0, "....................10.."
        CASE    664, 23, 17, 0, "...................664.."
        CASE    3160, 23, 17, 0, "..................3160.."
        CASE    3160, 23, 18, 0, "........................"
        CASE    12345, 23, 17, 0, "........................"
        CASE    65535, 23, 3, 0, ".................65535.."
        CASE    100, 23, 3, 128, "...................100.."
        CASE    256, 10, 3, 0, "......256..............."
        CASE    256, 10, 6, 0, "........................"
        CASE    1, 5, 1, 0, "........................" ; under 6 cells: none
        CASE    20000, 7, 0, 0, ".20000.................."
t_cases_end:
T_CASE          = 5 + ROW

        .segment "CODE"

_main:
        lda     #<t_view
        sta     self
        lda     #>t_view
        sta     self + 1
        lda     #<t_cases
        sta     r1
        lda     #>t_cases
        sta     r1 + 1
        ldx     #3
@name:
        lda     t_name,x
        sta     t_file,x
        dex
        bpl     @name
        lda     #0
        sta     t_check

@case:
        inc     t_check
        lda     #'.'
        ldx     #ROW - 1
@clear:
        sta     buf_code,x
        dex
        bpl     @clear
        ldy     #0
        lda     (r1),y
        sta     t_file + 4
        iny
        lda     (r1),y
        sta     t_file + 5
        iny
        lda     (r1),y
        sta     t_view + V_W
        iny
        lda     (r1),y
        sta     buf_at
        lda     #<t_file
        sta     r0
        lda     #>t_file
        sta     r0 + 1
        iny
        lda     (r1),y
        jsr     draw_size

        ldy     #4                      ; a code that is not '.' has the bits
        lda     (r1),y
        sta     r2
        ldx     #0
@cell:
        iny
        lda     (r1),y
        cmp     #'.'
        beq     @compare
        ora     r2
@compare:
        cmp     buf_code,x
        bne     @fail
        inx
        cpx     #ROW
        bcc     @cell

        lda     r1
        clc
        adc     #T_CASE
        sta     r1
        bcc     :+
        inc     r1 + 1
:       cmp     #<t_cases_end
        bne     @case
        lda     r1 + 1
        cmp     #>t_cases_end
        bne     @case
        lda     #0
        tax
        jmp     _exit
@fail:
        lda     t_check
        ldx     #0
        jmp     _exit

t_name:     .byte "AB", 0, 'U'
