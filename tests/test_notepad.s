; Unit test of NOTEPAD's text (apps/notepad.s with memo.inc, whole), run
; under sim65 on the real allocator, with a heap of HEAP bytes: typing
; makes the text's handle grow, and is refused with a box, the text kept,
; when there is no memory; a file is read whatever its length, up to
; TEXT_SIZE; one that is longer, does not fit or cannot be read leaves
; the text without a name; Save writes what was read.
;
; The desktop's jump table is a stand-in, every entry doing nothing but
; error_box (counted), message_box (answers No: changes are not saved),
; target_call (the routine called), draw_view (draws the memo) and
; write_row (checks that the text is locked while it is drawn). fd_run
; chooses t_name; do_io plays a drive with one file of t_size bytes, byte
; n being n + its high byte.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed (98: before the first).
;
; links: ../tests/memtable memory kext zp

        .include "../apps/notepad.s"

        .export _main
        .import _exit
        .import mem_table, mem_init

HEAP            = 6144
T_OWNER         = 20
T_ERROR         = 99            ; do_io's failure

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "ZEROPAGE"

t_to:       .res 2

        .segment "RODATA"

t_name:     .byte "LETTER", 0

        .segment "BSS"

t_check:    .res 1
t_errors:   .res 1              ; the boxes shown
t_size:     .res 2              ; the file's bytes
t_at:       .res 2              ; the next one read or written
t_left:     .res 2              ; the request's bytes to go
t_broken:   .res 1              ; not 0: reading fails after the first piece
t_wrong:    .res 1              ; the bytes written that were not the file's
t_count:    .res 2
t_block:    .res 2
t_first:    .res 1              ; the first cell drawn last
t_heap:     .res HEAP

        .segment "CODE"

; Fails unless the byte at address holds value.
.macro EXPECT address, value
        inc     t_check
        lda     address
        cmp     #value
        beq     :+
        jmp     t_fail
:
.endmacro

.macro EXPECT_WORD address, value
        EXPECT  address, <(value)
        EXPECT  address + 1, >(value)
.endmacro

.macro OPEN_FILE length
        lda     #<(length)
        sta     t_size
        lda     #>(length)
        sta     t_size + 1
        lda     #0
        sta     t_errors
        jsr     open_file
.endmacro

.macro POKE_JMP entry, to
        lda     #$4C
        sta     entry
        lda     #<to
        sta     entry + 1
        lda     #>to
        sta     entry + 2
.endmacro

_main:
        jsr     mem_table
        lda     #<t_heap
        sta     r0
        lda     #>t_heap
        sta     r0 + 1
        lda     #<(t_heap + HEAP)
        sta     r1
        lda     #>(t_heap + HEAP)
        sta     r1 + 1
        jsr     mem_init
        ldx     #0
        lda     #$60                    ; rts everywhere
@room:
        sta     MAIN_ROOM,x
        inx
        bne     @room
        POKE_JMP error_box, t_box
        POKE_JMP dos_status, t_status
        POKE_JMP do_io, t_do_io
        POKE_JMP fd_run, t_fd_run
        POKE_JMP bar_set, t_done
        POKE_JMP draw_view, t_draw_view
        POKE_JMP message_box, t_no
        POKE_JMP target_call, t_target
        POKE_JMP write_row, t_row
        lda     #<memo
        sta     self
        lda     #>memo
        sta     self + 1
        lda     #T_OWNER
        sta     owner
        lda     #0
        sta     t_check
        sta     t_errors
        sta     t_broken

        ; 1-6: 600 characters typed: the text three pages, all there.
        lda     #<600
        ldx     #>600
        jsr     type
        EXPECT_WORD memo + M_LENGTH, 600
        EXPECT_WORD memo + M_SIZE, 768
        EXPECT  t_errors, 0
        inc     t_check
        jsr     text_right

        ; 7-12: no memory left: once the pages are full, a box for a
        ; character, and the text stays.
        jsr     fill_heap
        lda     #<169
        ldx     #>169
        jsr     type
        EXPECT_WORD memo + M_LENGTH, 768
        EXPECT_WORD memo + M_SIZE, 768
        EXPECT  t_errors, 1
        inc     t_check
        jsr     text_right

        ; 13-15: memory again: typing goes on.
        lda     t_block
        ldx     t_block + 1
        jsr     mem_dispose_block
        lda     #1
        ldx     #0
        jsr     type
        EXPECT_WORD memo + M_LENGTH, 769
        inc     t_check
        jsr     text_right

        ; 16-21: a short file takes the long text's place, and its name.
        OPEN_FILE 300
        EXPECT_WORD memo + M_LENGTH, 300
        EXPECT  memo + M_SIZE + 1, 2
        EXPECT  named, 6
        EXPECT  t_errors, 0
        inc     t_check
        jsr     file_right

        ; 22-24: saved: all of it, nothing else.
        lda     #0
        sta     t_wrong
        jsr     save_file
        EXPECT  t_wrong, 0
        EXPECT_WORD t_at, 300

        ; 25-29: a file of just TEXT_SIZE: all of it.
        OPEN_FILE TEXT_SIZE
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE
        EXPECT  named, 6
        EXPECT  t_errors, 0
        inc     t_check
        jsr     file_right

        ; 30-34: a byte longer: its start, a box, no name.
        OPEN_FILE TEXT_SIZE + 1
        EXPECT_WORD memo + M_LENGTH, TEXT_SIZE
        EXPECT  named, 0
        EXPECT  t_errors, 1
        inc     t_check
        jsr     file_right

        ; 35-38: reading fails on the way: a box, no name.
        inc     t_broken
        OPEN_FILE 1000
        EXPECT_WORD memo + M_LENGTH, 256
        EXPECT  named, 0
        EXPECT  t_errors, 1
        dec     t_broken

        ; 39-41: no memory at all: nothing read, a box, no name.
        jsr     drop_text
        jsr     fill_heap
        OPEN_FILE 300
        EXPECT  t_errors, 1
        EXPECT  named, 0
        EXPECT  memo + M_LENGTH, 0
        lda     t_block
        ldx     t_block + 1
        jsr     mem_dispose_block

        ; 42-44: an empty file is no failure.
        OPEN_FILE 0
        EXPECT  t_errors, 0
        EXPECT  named, 6
        EXPECT  held, 0
        ; 45-47: a shifted letter shows as its capital, reversed only by the
        ; cursor on it, and stays as it is in the text.
        OPEN_FILE 300
        jsr     hold
        lda     memo + M_TEXT
        sta     t_to
        lda     memo + M_TEXT + 1
        sta     t_to + 1
        ldy     #0
        lda     #'A' | REVERSED
        sta     (t_to),y
        jsr     let_go
        lda     #0
        sta     cursor_on
        jsr     draw_text
        EXPECT  t_first, 'A'
        lda     #1
        sta     cursor_on
        lda     memo + V_STATE
        ora     #SF_FOCUSED
        sta     memo + V_STATE
        jsr     draw_text
        EXPECT  t_first, 'A' | REVERSED
        ldy     #0
        lda     (t_to),y
        sta     t_first
        EXPECT  t_first, 'A' | REVERSED

        lda     #0
        tax
        jmp     _exit

t_fail:
        lda     t_check
        bne     :+
        lda     #98                     ; while typing, before the first
:       ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Types A/X (low, high) characters: 'A' plus the length's low 4 bits.
; ------------------------------------------------------------------------
type:
        sta     t_count
        stx     t_count + 1
@key:
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
        lda     #0
        sta     event + EVENT_MODS
        lda     memo + M_LENGTH
        and     #$0F
        ora     #'A'
        sta     event + EVENT_CODE
        jsr     text_event
        lda     t_count
        bne     :+
        dec     t_count + 1
:       dec     t_count
        lda     t_count
        ora     t_count + 1
        bne     @key
        rts

; ------------------------------------------------------------------------
; Takes all of the heap's largest room, in t_block.
; ------------------------------------------------------------------------
fill_heap:
        jsr     mem_largest
        ldy     #T_OWNER + 1
        jsr     mem_new_block
        bcs     @no
        sta     t_block
        stx     t_block + 1
        rts
@no:
        jmp     t_fail

; ------------------------------------------------------------------------
; Fails unless the text is as type (text_right) or the file (file_right)
; has it, and unlocked after.
; ------------------------------------------------------------------------
text_right:
        lda     #0
        beq     right
file_right:
        lda     #1
right:
        sta     t_wrong
        jsr     hold
        jsr     t_locked
        lda     memo + M_TEXT
        sta     t_to
        lda     memo + M_TEXT + 1
        sta     t_to + 1
        lda     #0
        sta     t_count
        sta     t_count + 1
@byte:
        lda     t_count
        ldx     t_wrong
        bne     @file
        and     #$0F
        ora     #'A'
        bne     @compare
@file:
        clc
        adc     t_count + 1
@compare:
        ldy     #0
        cmp     (t_to),y
        bne     @no
        inc     t_to
        bne     :+
        inc     t_to + 1
:       inc     t_count
        bne     :+
        inc     t_count + 1
:       lda     t_count
        cmp     memo + M_LENGTH
        bne     @byte
        lda     t_count + 1
        cmp     memo + M_LENGTH + 1
        bne     @byte
        jsr     let_go
        lda     held
        bne     @no
        jsr     t_flags
        and     #BF_LOCKED
        bne     @no
        rts
@no:
        jmp     t_fail

; ------------------------------------------------------------------------
; @return A  the text's block's flags
; ------------------------------------------------------------------------
t_flags:
        lda     block
        sta     r0
        lda     block + 1
        sta     r0 + 1
        ldy     #0
        lda     (r0),y
        sec
        sbc     #HEADER
        sta     r1
        iny
        lda     (r0),y
        sbc     #0
        sta     r1 + 1
        ldy     #H_FLAGS
        lda     (r1),y
        rts

; Keeps the first row's first cell; the text must be locked.
t_row:
        txa
        bne     t_locked
        lda     buf_code
        sta     t_first
t_locked:
        jsr     t_flags
        and     #BF_LOCKED
        beq     :+
        rts
:       jmp     t_fail

; ------------------------------------------------------------------------
; Draws self when it is the memo; inside an event, that unlocks nothing.
; ------------------------------------------------------------------------
t_draw_view:
        lda     self
        cmp     #<memo
        bne     t_done
        lda     self + 1
        cmp     #>memo
        bne     t_done
        ldx     block + 1
        beq     t_done                  ; no text: nothing to lock
        jsr     draw_text
        lda     held
        bne     t_locked
t_done:
        rts

t_no:
        lda     #CM_NO
        rts

; self is the memo throughout, and only it is ever the target.
t_target:
        sta     t_call + 1
        stx     t_call + 2
t_call: jmp     $0000

t_box:
        inc     t_errors
        sec
        rts

t_status:
        clc
        rts

t_fd_run:
        ldy     #$FF
@char:
        iny
        lda     t_name,y
        sta     chosen,y
        bne     @char
        lda     #8
        sta     r2
        lda     #CM_OK
        rts

; ------------------------------------------------------------------------
; The drive: at most RQ_LENGTH bytes to or from RQ_DATA.
; ------------------------------------------------------------------------
t_do_io:
        sta     r0
        stx     r0 + 1
        ldy     #RQ_COMMAND
        lda     (r0),y
        cmp     #IO_OPEN
        bne     @not_open
        lda     #0
        sta     t_at
        sta     t_at + 1
@ok:
        lda     #IO_OK
        rts
@not_open:
        cmp     #IO_CLOSE
        beq     @ok
        sta     t_count                 ; the command
        ldy     #RQ_DATA
        lda     (r0),y
        sta     t_to
        iny
        lda     (r0),y
        sta     t_to + 1
        ldy     #RQ_LENGTH
        lda     (r0),y
        sta     t_left
        iny
        lda     (r0),y
        sta     t_left + 1
        ldy     #RQ_ACTUAL
        lda     #0
        sta     (r0),y
        iny
        sta     (r0),y
        lda     t_broken
        beq     @byte
        lda     t_at
        ora     t_at + 1
        beq     @byte
        lda     #T_ERROR
        rts
@byte:
        lda     t_left
        ora     t_left + 1
        beq     @ok
        lda     t_count
        cmp     #IO_WRITE
        beq     @write
        lda     t_at
        cmp     t_size
        lda     t_at + 1
        sbc     t_size + 1
        bcc     @read
        lda     #IO_END
        rts
@read:
        jsr     t_byte
        ldy     #0
        sta     (t_to),y
        jmp     @next
@write:
        jsr     t_byte
        ldy     #0
        cmp     (t_to),y
        beq     @next
        inc     t_wrong
@next:
        inc     t_to
        bne     :+
        inc     t_to + 1
:       inc     t_at
        bne     :+
        inc     t_at + 1
:       ldy     #RQ_ACTUAL
        lda     (r0),y
        clc
        adc     #1
        sta     (r0),y
        iny
        lda     (r0),y
        adc     #0
        sta     (r0),y
        lda     t_left
        bne     :+
        dec     t_left + 1
:       dec     t_left
        jmp     @byte

t_byte:
        lda     t_at
        clc
        adc     t_at + 1
        rts
