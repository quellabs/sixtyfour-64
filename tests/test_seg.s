; Unit test of the calls of segments: the kernel's part (src/io/segments.s)
; and the desktop's (src/desk/seg.s) under sim65, with stand-ins for the
; libraries, the heap and the rest of the desktop: what goes
; to an entry and comes back, one segment in use at a time, and what
; happens when one cannot be read.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: segments seg zp ../tests/overlay

        .include "event.inc"
        .include "commands.inc"
        .include "o65.inc"
        .include "memory.inc"
        .include "tag.inc"
        .include "segment.inc"
        .include "app.inc"

        .export _main
        .export lib_find, lib_use, let_go, slot_tag, slot_owner, users
        .export mem_owner_of, first_block, next_block, data_of_r0
        .export message_box, pointer_set, full_owner
        .export app_stop, app_break
        .exportzp WIDGETS_MAX
        .export add_text, cannot
        .exportzp target, vector
        .import _exit, seg_call, seg_hold, seg_read
        .importzp r0, r1, r2, r3, event

SLOT            = 2
WIDGETS_MAX     = 4

.macro SEG_CALL segment, n
        jsr     seg_call
        .byte   segment, n
.endmacro

        .segment "ROOM"                 ; what the kernel calls of the desktop

        .res    MAIN_BRK - MAIN_ROOM
        jmp     app_brk
        jmp     seg_read

        .segment "ZEROPAGE"

target:     .res 2
vector:     .res 2

        .segment "BSS"

check:      .res 1
got:        .res 5              ; A, X, Y, the flags, r3 + 1
crash_at:   .res 2
cannot:     .res 80             ; the message (app.s)
stack:      .res 1
users:      .res WIDGETS_MAX    ; by the segment's number, which is its slot
finds:      .res 1
boxes:      .res 1
shapes:     .res 1
stopped:    .res 2              ; app_stop's A and Y, or app_break's
broken:     .res 1
depth:      .res 1

        .segment "DATA"

full_owner: .byte 0
absent:     .byte 0             ; lib_use fails so often
why:        .byte 0             ; with this
answer:     .byte CM_OK

        .segment "RODATA"

; The heap: a block of another's, a segment's code, a fixed block of the
; program's, then its code.
heap:       .word   HEADER
            .byte   BK_HANDLE | BF_STAYS, OWNER_LIBRARY
            .word   0
            .word   BLOCK
            .byte   BK_HANDLE | BF_STAYS, OWNER_FIRST_APP + SLOT
            .word   0
            .byte   "64", API_VERSION, KIND_SEGMENT
BLOCK       = HEADER + 4
            .word   HEADER
            .byte   BK_FIXED, OWNER_FIRST_APP + SLOT
            .word   0
            .word   HEADER + 100
            .byte   BK_HANDLE | BF_STAYS, OWNER_FIRST_APP + SLOT
            .word   0
tag:        .byte   "64", API_VERSION, KIND_APPLICATION, 1
            .word   table
table:      .res SG_DEVICE
            .byte 11, OWNER_FIRST_APP + SLOT
            .byte "PAINT", 0

expected:   .byte "Insert the disk with", KEY_RETURN, "PAINT", KEY_RETURN
            .byte "in drive 11.", 0

entries_1:  jmp     swap
            jmp     again
entries_2:  jmp     swap

; Each slot's: whose, and its segment's tag as far as its number.
slot_owner: .byte   0, OWNER_FIRST_APP + SLOT, OWNER_FIRST_APP + SLOT, OWNER_FIRST_APP
tags:       .res    TAG_LIBRARY
            .byte   0, 1, 2, 3

        .segment "CODE"

.macro EXPECT address, value
        inc     check
        lda     address
        cmp     #<(value)
        beq     :+
        jmp     fail
:
.endmacro

_main:
        lda     #0
        ldx     #depth - check
@clear:
        sta     check,x
        dex
        bpl     @clear
        inc     users + 3               ; another program's, in use: no matter

        ; 1-8: the registers, the carry and r3 there and back; the segment
        ; taken and given back; it was read, so the pointer changed twice.
        lda     #$87
        sta     r3 + 1
        lda     #1
        ldx     #2
        ldy     #3
        clv
        sec
        SEG_CALL 1, 0
        jsr     keep
        EXPECT  got, 2                  ; A and X the other way round
        EXPECT  got + 1, 1
        EXPECT  got + 2, 4
        lda     got + 3
        and     #%11000011              ; N, V, Z, C
        sta     got + 3
        EXPECT  got + 3, %00000000      ; swap's: the carry turned over
        EXPECT  got + 4, $88
        EXPECT  users + 1, 0
        EXPECT  shapes, 2
        EXPECT  finds, 1

        ; 9-12: called again from itself, by its second entry.
        SEG_CALL 1, 1
        jsr     keep
        EXPECT  got, 3
        EXPECT  depth, 3
        EXPECT  users + 1, 0
        SEG_CALL 2, 0                   ; and it is free for another
        EXPECT  users + 2, 0

        ; 13-15: held, it stays; calls of it leave it held.
        lda     #2
        jsr     seg_hold
        EXPECT  users + 2, 1
        SEG_CALL 2, 0
        EXPECT  users + 2, 1
        lda     #0
        jsr     seg_hold
        EXPECT  users + 2, 0
        lda     #0
        jsr     seg_hold                ; once too often: nothing

        ; 16-18: another called meanwhile: stopped, at the JSR.
        lda     #2
        jsr     seg_hold
        jsr     try
        EXPECT  stopped, STOP_FAULT
        EXPECT  stopped + 1, OWNER_FIRST_APP + SLOT
        lda     crash_at
        cmp     #<try_call
        bne     @wrong
        lda     crash_at + 1
        cmp     #>try_call
@wrong:
        php
        pla
        and     #%00000010
        sta     got
        EXPECT  got, %00000010

        ; 19-20: forgotten, as its application ends: free for another.
        lda     #0
        sta     users + 2
        jsr     try
        EXPECT  stopped, $FF
        EXPECT  users + 1, 0

        ; 21-26: its file not there: asked for, twice, then read; event and
        ; target as they were.
        lda     #2
        sta     absent
        lda     #$12
        sta     event
        sta     target + 1
        jsr     try
        EXPECT  stopped, $FF
        EXPECT  boxes, 2
        EXPECT  event, $12
        EXPECT  target + 1, $12
        EXPECT  broken, 0
        EXPECT  users + 1, 0

        ; 27-28: Cancel: ended, nothing more said.
        inc     absent
        lda     #CM_CANCEL
        sta     answer
        jsr     try
        EXPECT  broken, OWNER_FIRST_APP + SLOT
        EXPECT  stopped, $FF

        ; 29: with the screen its own no box opens: said after.
        inc     absent
        inc     full_owner
        jsr     try
        EXPECT  stopped, STOP_NO_FILE

        ; 30-31: no room: no box.
        lda     #0
        sta     boxes
        inc     absent
        lda     #O65_NO_ROOM
        sta     why
        jsr     try
        EXPECT  stopped, STOP_NO_ROOM
        EXPECT  boxes, 0

        lda     #0
        tax
        jmp     _exit

fail:
        lda     check
        ldx     #0
        jmp     _exit

; Calls segment 1; comes back when it did, or the application was stopped.
try:
        lda     #$FF
        sta     stopped
        tsx
        stx     stack
try_call:
        SEG_CALL 1, 0
        rts

; Keeps what a call gave in got.
keep:
        sta     got
        stx     got + 1
        sty     got + 2
        php
        pla
        sta     got + 3
        lda     r3 + 1
        sta     got + 4
        rts

; ------------------------------------------------------------------------
; The segments' entries.
; ------------------------------------------------------------------------

; Swaps A and X, adds one to Y and r3 + 1, turns the carry over.
swap:
        inc     r3 + 1
        pha
        txa
        tay
        pla
        tax
        tya
        ldy     #4
        bcc     @set
        clc
        rts
@set:
        sec
        rts

; Calls itself until it is 3 deep; gives the depth.
again:
        inc     depth
        lda     depth
        cmp     #3
        bcs     @done
        cmp     users + 1
        beq     :+
        jmp     fail
:
        SEG_CALL 1, 1
@done:
        rts

; ------------------------------------------------------------------------
; The stand-ins; those that are calls into the system spoil r0 to r3.
; ------------------------------------------------------------------------
mem_owner_of:                           ; all is the application's
        jsr     spoil
        lda     #OWNER_FIRST_APP + SLOT
        clc
        rts

lib_find:                               ; read each time but when in use
        inc     finds
        jsr     check_name
        lda     users,x
        cmp     #1                      ; C set when it is
        bcs     @there
        sec
        rts
@there:
        clc
        rts

lib_use:
        jsr     check_name
        lda     absent
        beq     @there
        dec     absent
        ldy     why
        sec
        rts
@there:
        inc     users,x
        jsr     spoil
        cpx     #2
        beq     @two
        lda     #<entries_1
        ldx     #>entries_1
        clc
        rts
@two:
        lda     #<entries_2
        ldx     #>entries_2
        clc
        rts

let_go:                                 ; the segment in slot X, A 0
        cmp     #0
        bne     @bad
        dec     users,x
        jmp     spoil
@bad:
        jmp     fail

slot_tag:
        txa
        clc
        adc     #<tags
        sta     r0
        lda     #>tags
        adc     #0
        sta     r0 + 1
        lda     #$DD
        sta     r1
        clc
        rts

first_block:
        lda     #<heap
        sta     r0
        lda     #>heap
        sta     r0 + 1
        rts
data_of_r0:
        lda     r0
        clc
        adc     #HEADER
        ldx     r0 + 1
        bcc     @done
        inx
        clc
@done:
        rts
next_block:
        ldy     #0
        lda     (r0),y
        clc
        adc     r0
        sta     r0
        bcc     @done
        inc     r0 + 1
@done:
        clc
        rts

; The name must have the application's tag; gives its number in X.
check_name:
        sta     r1
        stx     r1 + 1
        ldy     #1
        lda     (r1),y
        cmp     #<tag
        bne     @bad
        iny
        lda     (r1),y
        cmp     #>tag
        bne     @bad
        ldy     #0
        lda     (r1),y
        tax
        rts
@bad:
        lda     #$EE
        sta     check
        jmp     fail

spoil:
        pha
        txa
        pha
        lda     #$DD
        ldx     #7
:       sta     r0,x
        dex
        bpl     :-
        pla
        tax
        pla
        rts

message_box:
        inc     boxes
        ldy     #0
@char:
        lda     (r1),y
        cmp     expected,y
        bne     wrong_text
        iny
        cmp     #0
        bne     @char
        lda     #$AA                    ; as the event loop leaves them
        sta     event
        sta     target
        sta     target + 1
        sta     vector
        jsr     spoil
        lda     answer
        rts
wrong_text:
        lda     #$ED
        sta     check
        jmp     fail

pointer_set:
        inc     shapes
        rts

; app.s's: a text, up to its 0, to where Y says in cannot.
add_text:
        sta     r2
        stx     r2 + 1
        tya
        tax
        ldy     #0
@char:
        lda     (r2),y
        sta     cannot,x
        beq     @done
        inx
        iny
        bne     @char                   ; always
@done:
        txa
        tay
        rts

app_stop:
        sta     stopped
        sty     stopped + 1
        ldx     stack
        txs
        rts
app_break:
        sty     broken
        ldx     stack
        txs
        rts
app_brk:                                ; a fault: where the JSR ends
        sec
        sbc     #2
        sta     crash_at
        txa
        sbc     #0
        sta     crash_at + 1
        lda     #STOP_FAULT
        ldy     #OWNER_FIRST_APP + SLOT
        jmp     app_stop
