; Unit test of the memory map (apps/memmap.s, assembled in whole), run
; under sim65, with stand-ins for the desktop's routines and a heap made
; here: the system's block is this program itself, the others come after it.
; What each cell shows; free blocks side by side as one; the block picked
; by the keys and by clicks, a small one too; the texts under the map; the
; map drawn again only when something changed; a broken header.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../apps/memmap.s"

        .export _main
        .import _exit

T_LIBRARY   = $8000             ; the heap's blocks after the system's
T_CODE      = $9000
T_DATA      = $9800
T_FREE      = $A000
T_FREE_2    = $A400
T_SMALL     = $B000
T_REST      = $B040
T_GROUP     = T_FREE_2          ; at the end: a group of master pointers

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "BSS"

t_check:    .res 1
t_draws:    .res 1
t_units:    .res 1              ; expansion memory's free units
t_count:    .res 1              ; the library's users
t_asked:    .res 1              ; times XM_OWNED was asked
t_master:   .res MP_SIZE
t_lines:    .res INFO_ROWS * 40         ; what write_row wrote
t_end:

        .segment "CODE"

.macro EXPECT address, value
        inc     t_check
        lda     address
        cmp     #<(value)
        beq     :+
        jmp     t_fail
:
.endmacro

.macro EXPECT_WORD address, value
        EXPECT  address, <(value)
        EXPECT  address + 1, >(value)
.endmacro

.macro CELL address, value
        EXPECT  cells + (address) / 128, value
.endmacro

.macro STAND_IN entry, routine
        lda     #$4C
        sta     entry
        lda     #<(routine)
        sta     entry + 1
        lda     #>(routine)
        sta     entry + 2
.endmacro

.macro KEY code
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
        lda     #code
        sta     event + EVENT_CODE
        lda     #0
        sta     event + EVENT_MODS
        jsr     map_handle_event
.endmacro

.macro CLICK column, line_
        lda     #EV_MOUSE_DOWN
        sta     event + EVENT_TYPE
        lda     #MAP_X + (column)
        sta     rel_x
        lda     #line_
        sta     rel_y
        jsr     map_handle_event
.endmacro

; A header at an address.
.macro BLOCK_AT address, next, flags, whose, master
        .word   address, (next) - (address)
        .byte   flags, whose
        .word   master
.endmacro

; A line under the map, from its second column on, and a space after it.
.macro LINE n, text
        .local  text_
        ldx     #0
:
        lda     t_lines + 40 * (n) + 1,x
        cmp     text_,x
        bne     :+
        inx
        cpx     #.strlen(text) + 1
        bne     :-
:
        inc     t_check
        cpx     #.strlen(text) + 1
        beq     :+
        jmp     t_fail
:
        jmp     :+
text_:  .byte   text, " "
:
.endmacro

_main:
        lda     #0
        sta     t_check
        STAND_IN view_handle_event, t_nothing
        STAND_IN clear_event, t_nothing
        STAND_IN mouse_rel, t_nothing
        STAND_IN draw_view_of, t_draw
        STAND_IN buf_fill, t_fill
        STAND_IN buf_text, t_text
        STAND_IN write_row, t_write
        STAND_IN kext_find, t_find
        STAND_IN lib_users, t_users
        lda     #200
        sta     t_units
        lda     #1
        sta     t_count
        lsr     a
        sta     t_asked

        ; The heap.
        ldx     #0
@block:
        lda     t_heap,x
        sta     r0
        inx
        lda     t_heap,x
        sta     r0 + 1
        inx
        ldy     #0
@header:
        lda     t_heap,x
        sta     (r0),y
        inx
        iny
        cpy     #HEADER
        bne     @header
        cpx     #t_heap_end - t_heap
        bne     @block
        ldx     #t_tags_end - t_code_tag - 1
@tag:
        lda     t_library_tag,x
        sta     T_LIBRARY + HEADER,x
        lda     t_code_tag,x
        sta     T_CODE + HEADER,x
        dex
        bpl     @tag
        lda     #<(T_CODE + HEADER)
        sta     t_master + MP_ADDRESS
        lda     #>(T_CODE + HEADER)
        sta     t_master + MP_ADDRESS + 1

        ; The cells, the system's block picked at first.
        jsr     find_memory
        jsr     make_map
        CELL    $0000, C_NONE
        CELL    $0180, C_NONE
        CELL    HEAP_LOW, C_SYSTEM | C_PICKED
        CELL    T_LIBRARY - 128, C_SYSTEM | C_PICKED
        CELL    T_LIBRARY, C_LIBRARY
        CELL    T_CODE, C_APPLICATION
        CELL    T_DATA - 128, C_APPLICATION
        CELL    T_DATA, C_APPLICATION | C_STARTS
        CELL    T_DATA + 128, C_APPLICATION
        CELL    T_FREE, C_FREE
        CELL    T_FREE_2, C_FREE
        CELL    T_SMALL, C_FREE | C_STARTS      ; too small to show
        CELL    HEAP_END - 128, C_FREE
        CELL    HEAP_END, C_NONE
        CELL    HEAP_END + $780, C_NONE
        EXPECT_WORD free, $1000 + HEAP_END - T_REST
        EXPECT_WORD largest, HEAP_END - T_REST
        jsr     draw_info
        LINE    3, "Free 10176, largest block 6080"
        LINE    4, "REU 800 of 16000 KB free"
        LINE    5, "$0200-$7FFF, 32256 bytes"
        LINE    8, "In the REU: 4 KB taken"
        EXPECT  t_asked, 1
        LINE    6, "System"
        LINE    7, "Fixed"

        ; The same again: nothing to draw.
        lda     #0
        sta     t_draws
        jsr     refresh
        EXPECT  t_draws, 0
        EXPECT  t_asked, 1              ; nor to ask the REU's KEXT

        ; The blocks one by one.
        KEY     KEY_RIGHT
        EXPECT  t_draws, 2
        EXPECT_WORD picked, T_LIBRARY
        CELL    HEAP_LOW, C_SYSTEM
        CELL    T_LIBRARY, C_LIBRARY | C_PICKED
        LINE    6, "SHELF, its program"
        LINE    7, "Stays, purgeable, 1 user"
        LINE    8, "In the REU: 8 KB taken"
        lda     #0                      ; its users change: seen
        sta     t_draws
        sta     t_count
        jsr     refresh
        EXPECT  t_draws, 2
        LINE    7, "Stays, purgeable, 0 users"
        KEY     KEY_RIGHT
        LINE    6, "TESTER, its program"
        LINE    7, "Stays, locked"
        LINE    8, "In the REU: 64 KB taken"
        KEY     KEY_RIGHT
        LINE    6, "TESTER, its data"
        LINE    7, "Fixed"
        KEY     KEY_RIGHT
        EXPECT_WORD picked, T_FREE
        LINE    5, "$A000-$AFFF, 4096 bytes"
        LINE    6, "Free"
        LINE    7, " "
        LINE    8, " "
        KEY     KEY_RIGHT
        EXPECT_WORD picked, T_SMALL
        CELL    T_SMALL, C_FREE | C_STARTS | C_PICKED
        LINE    5, "$B000-$B03F, 64 bytes"
        LINE    6, "TESTER, its memory"
        LINE    7, "Moves, locked, purgeable, swappable"
        lda     #0
        sta     t_draws
        jsr     refresh                 ; its cell is no change
        EXPECT  t_draws, 0
        KEY     KEY_RIGHT
        EXPECT_WORD picked, T_REST
        KEY     KEY_RIGHT               ; the last
        EXPECT_WORD picked, T_REST
        KEY     KEY_LEFT
        EXPECT_WORD picked, T_SMALL

        ; A row up and down; out of a large block the next one.
        KEY     KEY_UP
        EXPECT_WORD picked, T_FREE
        KEY     KEY_DOWN
        EXPECT_WORD picked, T_SMALL
        KEY     KEY_DOWN
        EXPECT_WORD picked, T_REST
        KEY     KEY_DOWN                ; nothing under it
        EXPECT_WORD picked, T_REST
        CLICK   4, 0
        EXPECT_WORD picked, HEAP_LOW
        KEY     KEY_LEFT                ; the first
        EXPECT_WORD picked, HEAP_LOW
        KEY     KEY_UP
        EXPECT_WORD picked, HEAP_LOW
        KEY     KEY_DOWN
        EXPECT_WORD picked, T_LIBRARY

        ; Clicks: each half of a page, beside the heap, the last cell.
        CLICK   15, 9
        EXPECT_WORD picked, T_CODE
        CLICK   16, 9
        EXPECT_WORD picked, T_DATA
        CLICK   3, 0
        EXPECT_WORD picked, T_DATA
        CLICK   -1, 0
        EXPECT_WORD picked, T_DATA
        CLICK   16, 12                  ; past the heap
        EXPECT_WORD picked, T_DATA
        CLICK   15, 12
        EXPECT_WORD picked, T_REST

        ; The application gone: seen, and the block that is there picked.
        CLICK   16, 9
        lda     #BK_FREE
        sta     T_CODE + H_FLAGS
        sta     T_DATA + H_FLAGS
        lda     #0
        sta     t_draws
        jsr     refresh
        EXPECT  t_draws, 2
        EXPECT_WORD picked, T_CODE
        EXPECT_WORD largest, $2000

        ; A block of no size ends the heap there.
        lda     #0
        sta     T_SMALL
        sta     T_SMALL + 1
        jsr     refresh
        CELL    HEAP_END - 128, C_APPLICATION

        ; Handles out in expansion memory: two of the picked block's owner,
        ; one of the library's; one not in use does not count, nor does one
        ; whose block is in the heap.
        lda     #<(T_REST - T_SMALL)
        sta     T_SMALL
        ldx     #t_group_end - t_group - 1
@group:
        lda     t_group,x
        sta     T_GROUP,x
        dex
        bpl     @group
        CLICK   1, 11
        KEY     KEY_LEFT
        EXPECT_WORD picked, T_SMALL
        EXPECT_WORD out_all, 3
        EXPECT_WORD out, 2
        LINE    4, "REU 800 of 16000 KB free, 3 out"
        LINE    8, "In the REU: 64 KB taken, 2 out"
        lda     #0
        sta     t_draws
        sta     T_GROUP + HEADER + GROUP_ENTRIES + MP_ADDRESS + 1
        jsr     refresh                 ; one back: seen
        EXPECT  t_draws, 2
        EXPECT_WORD out_all, 2
        EXPECT_WORD out, 1
        lda     #199                    ; units taken: seen
        sta     t_units
        jsr     refresh
        EXPECT  t_draws, 4
        LINE    4, "REU 796 of 16000 KB free, 2 out"

        ; Without expansion memory.
        lda     #0
        sta     xm_there
        sta     t_asked
        KEY     KEY_LEFT
        LINE    4, "No expansion memory"
        EXPECT  t_asked, 0

        lda     #0
        tax
        rts

t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

t_nothing:
        rts

; The kernel's: the memory KEXT's entries, and a library's users.
t_find:
        lda     #<t_entries
        ldx     #>t_entries
        ldy     #XM_VERSION
        clc
        rts
t_entries:
        .res    3 * XM_SIZE
        jmp     t_size
        .res    3 * (XM_OWNED - XM_SIZE - 1)
        jmp     t_owned
t_size:
        lda     #<4000
        sta     r0
        lda     #>4000
        sta     r0 + 1
        lda     t_units
        ldx     #0
        rts
t_owned:
        inc     t_asked
        ldx     #0
        tya                             ; owner 16 has 16 units
        rts
t_users:
        sta     r0                      ; the name asked for is SHELF
        stx     r0 + 1
        ldy     #4
        lda     (r0),y
        cmp     #'F'
        bne     @none
        lda     t_count
        clc
        rts
@none:
        sec
        rts

; draw_view_of: draws what is under the map, and counts.
t_draw:
        inc     t_draws
        cmp     #<info
        bne     @done
        cpx     #>info
        bne     @done
        jmp     draw_info
@done:
        rts

t_fill:
        stx     t_keep
        ldx     buf_at
@cell:
        sta     buf_code,x
        inx
        dey
        bne     @cell
        stx     buf_at
        rts

t_text:
        ldx     buf_at
        ldy     #0
@char:
        lda     (r0),y
        beq     @done
        sta     buf_code,x
        inx
        iny
        bne     @char
@done:
        stx     buf_at
        rts

; write_row: keeps the line, a space after it.
t_write:
        lda     #<t_lines
        sta     r0
        lda     #>t_lines
        sta     r0 + 1
@line:
        dex
        bmi     @copy
        lda     r0
        clc
        adc     #40
        sta     r0
        bcc     @line
        inc     r0 + 1
        bne     @line
@copy:
        lda     #' '
        sta     (r0),y
        dey
@cell:
        lda     buf_code,y
        sta     (r0),y
        dey
        bpl     @cell
        rts

        .segment "BSS"
t_keep: .res 1

        .segment "RODATA"

t_heap:
        BLOCK_AT HEAP_LOW, T_LIBRARY, BK_FIXED, OWNER_SYSTEM, 0
        BLOCK_AT T_LIBRARY, T_CODE, BK_HANDLE | BF_STAYS | BF_PURGEABLE, OWNER_LIBRARY, t_master
        BLOCK_AT T_CODE, T_DATA, BK_HANDLE | BF_STAYS | BF_LOCKED, 16, t_master
        BLOCK_AT T_DATA, T_FREE, BK_FIXED, 16, t_master
        BLOCK_AT T_FREE, T_FREE_2, BK_FREE, 0, 0
        BLOCK_AT T_FREE_2, T_SMALL, BK_FREE, 0, 0
        BLOCK_AT T_SMALL, T_REST, BK_HANDLE | BF_LOCKED | BF_PURGEABLE | BF_SWAP, 16, t_master
        BLOCK_AT T_REST, HEAP_END, BK_FREE, 0, 0
t_heap_end:

; A group of master pointers, the first five in use or once in use, and a
; free block to where the one before it ended.
t_group:
        .word   HEADER + MP_GROUP_SIZE
        .byte   BK_GROUP, OWNER_SYSTEM
        .word   0, 0
        .byte   5, MP_OUT, 16, 0
        .byte   0, MP_OUT, OWNER_LIBRARY, 1
        .byte   6, MP_OUT, OWNER_NONE, 0
        .byte   0, >T_SMALL, 16, 0
        .byte   7, MP_OUT, 16, 0
        .res    MP_GROUP_SIZE - GROUP_ENTRIES - 5 * MP_SIZE
        .word   T_SMALL - T_GROUP - HEADER - MP_GROUP_SIZE
        .byte   BK_FREE, OWNER_NONE
        .word   0
t_group_end:

t_library_tag:
        .byte   "64", API_VERSION, KIND_LIBRARY, 1
        .word   0, 0
        .byte   "SHELF", 0, 0
t_code_tag:
        .byte   "64", API_VERSION, KIND_APPLICATION, 1
        .word   0, 0, 0
        .byte   "TESTER", 0, 0
t_tags_end:

        .assert t_end < T_LIBRARY, lderror, "the test is in its own heap's way"
