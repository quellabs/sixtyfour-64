; Unit test of the library SEGMENTS (libraries/segments.s) under sim65,
; with stand-ins in the jump tables for the kernel and the desktop: what goes
; to an entry and comes back, one segment in use at a time, and what
; happens when one cannot be read.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ../libraries/segments zp

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "o65.inc"
        .include "segment.inc"
        .include "app.inc"

        .export _main
        .import _exit, entries

SLOT            = 2

; Puts a JMP to a stand-in at a jump table's entry.
.macro STAND_IN entry, routine
        lda     #$4C
        sta     entry
        lda     #<routine
        sta     entry + 1
        lda     #>routine
        sta     entry + 2
.endmacro

        .segment "BSS"

check:      .res 1
got:        .res 5              ; A, X, Y, the flags, r3 + 1
crash_at:   .res 2              ; app_stop's r1
stack:      .res 1
users:      .res 4              ; by the segment's number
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

a_tag:      .res TAG_SEGMENTS
            .word a_table
a_table:    .res SG_DEVICE
            .byte 11, OWNER_FIRST_APP + SLOT
            .byte "PAINT", 0

expected:   .byte "Insert the disk with", KEY_RETURN, "PAINT", KEY_RETURN
            .byte "in drive 11.", 0

entries_1:  jmp     swap
            jmp     again
entries_2:  jmp     swap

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
        STAND_IN lib_find, t_find
        STAND_IN lib_use, t_use
        STAND_IN lib_release, t_release
        STAND_IN mem_owner_of, t_owner_of
        STAND_IN message_box, t_box
        STAND_IN pointer_set, t_pointer
        STAND_IN app_stop, t_stop
        STAND_IN app_break, t_break
        STAND_IN app_brk, t_brk
        jsr     start                   ; writes seg_call's and the others'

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
        jsr     seg_let_go
        EXPECT  users + 2, 0
        jsr     seg_let_go              ; once too often: nothing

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
        jsr     start                   ; as the next one starts in its slot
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

; Tells the library that the application has started, as the desktop does.
start:
        lda     #<full_owner
        sta     r1
        lda     #>full_owner
        sta     r1 + 1
        lda     #<a_tag
        ldy     #>a_tag
        ldx     #SLOT
        jmp     entries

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
t_owner_of:                           ; all is the application's
        jsr     spoil
        lda     #OWNER_FIRST_APP + SLOT
        clc
        rts

t_find:                                 ; read each time but when in use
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

t_use:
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

t_release:
        jsr     check_name
        dec     users,x
        jmp     spoil

; The name must have the application's tag; gives its number in X.
check_name:
        sta     r1
        stx     r1 + 1
        ldy     #1
        lda     (r1),y
        cmp     #<a_tag
        bne     @bad
        iny
        lda     (r1),y
        cmp     #>a_tag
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

t_box:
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

t_pointer:
        inc     shapes
        rts

t_stop:
        sta     stopped
        sty     stopped + 1
        lda     r1
        sta     crash_at
        lda     r1 + 1
        sta     crash_at + 1
        ldx     stack
        txs
        rts
t_break:
        sty     broken
        ldx     stack
        txs
        rts
t_brk:
        lda     #$EC
        sta     check
        jmp     fail
