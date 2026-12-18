; Test of the extensions (src/ext.s) with the real 1351.KXT and JOY.KXT,
; under sim65, where the chips' registers are plain memory the test sets:
; loading them, the higher version kept, starting by priority, the
; interrupt chain, and the pointer they move.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: ext o65 memory pointer keyboard queue zp

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"
        .include "hw.inc"
        .include "event.inc"

        .export _main
        .import _exit
        .import o65_load, ext_add, ext_start_all, ext_interrupt
        .import ext_count, ext_tag, chain
        .import mem_init, mem_largest
        .import pointer_init, pointer_update, mouse_x, mouse_y
        .import queue_init, queue_get
        .importzp r0, r1, event

TEST_HEAP = $8003
TEST_END  = TEST_HEAP + 4096
MOUSE_THERE = $40               ; a paddle reading: a 1351 is there

        .segment "ZEROPAGE"

src:    .res 2                  ; the reading routine's place in the file
p:      .res 2

        .segment "BSS"

check:  .res 1
left:   .res 2
save_y: .res 1
free:   .res 2

        .segment "RODATA"

joy:    .incbin "joy.kxt"
joy_end:
mouse:  .incbin "1351.kxt"
mouse_end:
oldjoy: .incbin "oldjoy.o65"
oldjoy_end:
sample: .incbin "sample.o65"
sample_end:

; The jump table's routines, in its order, for make_jump_table.
.macro J name
        .import name
        .word   name
.endmacro
routines:
        .include "jumptab.inc"
routines_end:

        .segment "CODE"

; Fails unless A is the value.
.macro EXPECT_A value
        inc     check
        cmp     #value
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless A (low) and X (high) are the value of a variable.
.macro EXPECT_AX_VAR var
        inc     check
        cmp     var
        beq     :+
        jmp     fail
:       cpx     var + 1
        beq     :+
        jmp     fail
:
.endmacro

; Fails unless C is clear (or set).
.macro EXPECT_CC
        inc     check
        bcc     :+
        jmp     fail
:
.endmacro
.macro EXPECT_CS
        inc     check
        bcs     :+
        jmp     fail
:
.endmacro

; Loads a file held from first to last and adds it to the extensions.
.macro ADD first, last
        lda     #<first
        sta     src
        lda     #>first
        sta     src + 1
        lda     #<(last - first)
        sta     left
        lda     #>(last - first)
        sta     left + 1
        lda     #<read_file
        ldx     #>read_file
        ldy     #OWNER_SYSTEM
        jsr     o65_load
        bcs     :+
        jsr     ext_add
:
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
;
; @return A  0 (X = 0)
; ------------------------------------------------------------------------
_main:
        lda     #0
        sta     check
        jsr     make_jump_table
        lda     #<TEST_HEAP
        sta     r0
        lda     #>TEST_HEAP
        sta     r0+1
        lda     #<TEST_END
        sta     r1
        lda     #>TEST_END
        sta     r1+1
        jsr     mem_init
        jsr     queue_init
        jsr     pointer_init
        lda     #MOUSE_THERE
        sta     SID_POT_X
        sta     SID_POT_Y

        jsr     version_checks
        jsr     start_checks
        jsr     move_checks

        lda     #0
        tax
        rts

; ------------------------------------------------------------------------
; Loading: of two JOYs the higher version stays, whichever came first; a
; program is refused.
; ------------------------------------------------------------------------
version_checks:
        ; 1-3: the old JOY, then the real one in its place.
        ADD     oldjoy, oldjoy_end
        ADD     joy, joy_end
        EXPECT_CC
        lda     ext_count
        EXPECT_A 1
        jsr     slot0_version
        EXPECT_A 1

        ; 4-7: the old one again: kept out, and nothing of it kept.
        jsr     mem_largest
        sta     free
        stx     free + 1
        ADD     oldjoy, oldjoy_end
        EXPECT_CC
        lda     ext_count
        EXPECT_A 1
        jsr     slot0_version
        EXPECT_A 1
        jsr     mem_largest
        EXPECT_AX_VAR free

        ; 8-10: the 1351 joins; a program does not.
        ADD     mouse, mouse_end
        lda     ext_count
        EXPECT_A 2
        ADD     sample, sample_end
        EXPECT_CS
        EXPECT_A LOAD_NOT_EXTENSION
        rts

; ------------------------------------------------------------------------
; Starting: both are there (the paddle lines read a mouse), the 1351
; first in the chain, as its priority is higher.
; ------------------------------------------------------------------------
start_checks:
        jsr     ext_start_all

        ; 11: the 1351's interrupt routine first.
        ldx     #2
        jsr     interrupt_of
        inc     check
        lda     chain
        cmp     p
        bne     @fail
        lda     chain + 1
        cmp     p + 1
        bne     @fail

        ; 12: then JOY's.
        ldx     #0
        jsr     interrupt_of
        inc     check
        lda     chain + 2
        cmp     p
        bne     @fail
        lda     chain + 3
        cmp     p + 1
        bne     @fail
        rts
@fail:
        jmp     fail

; ------------------------------------------------------------------------
; The pointer moved by both: the mouse's readings, the stick's lines; and
; the fire button as the left button.
; ------------------------------------------------------------------------
move_checks:
        lda     #100
        sta     mouse_x
        sta     mouse_y
        lda     #0
        sta     mouse_x + 1

        ; 13: the mouse's X reading up by 4 steps of 2: 2 pixels right
        ; (the stick not pushed: the 1351's start left port A at $7F).
        lda     #MOUSE_THERE + 4
        sta     SID_POT_X
        lda     #1
        jsr     ext_interrupt
        lda     mouse_x
        EXPECT_A 102

        ; 14: the stick right: a pixel.
        lda     #%01110111
        sta     CIA1_PRA
        lda     #1
        jsr     ext_interrupt
        lda     mouse_x
        EXPECT_A 103

        ; 15-16: up and left.
        lda     #%01111010
        sta     CIA1_PRA
        lda     #1
        jsr     ext_interrupt
        lda     mouse_x
        EXPECT_A 102
        lda     mouse_y
        EXPECT_A 99

        ; 17: fire, in the frame's round: a left button press.
        lda     #%01101111
        sta     CIA1_PRA
        lda     #0
        jsr     ext_interrupt
        lda     #0
        jsr     pointer_update
@event:
        inc     check
        jsr     queue_get
        bcc     @got
        jmp     fail
@got:
        dec     check
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        bne     @event
        lda     event + EVENT_BUTTONS
        EXPECT_A BUTTON_LEFT
        rts

; ------------------------------------------------------------------------
; The version of the extension in slot 0.
;
; @return A  its version
; ------------------------------------------------------------------------
slot0_version:
        lda     ext_tag
        sta     p
        lda     ext_tag + 1
        sta     p + 1
        ldy     #TAG_VERSION
        lda     (p),y
        rts

; ------------------------------------------------------------------------
; Points p at the interrupt routine of an extension.
;
; @param X  its slot, times 2
; ------------------------------------------------------------------------
interrupt_of:
        lda     ext_tag,x
        sta     r0
        lda     ext_tag + 1,x
        sta     r0+1
        ldy     #TAG_INTERRUPT
        lda     (r0),y
        sta     p
        iny
        lda     (r0),y
        sta     p + 1
        rts

; ------------------------------------------------------------------------
; Puts the jump table at $0400, as the system has it: a JMP to each
; routine.
; ------------------------------------------------------------------------
make_jump_table:
        ldx     #0
        ldy     #0
@entry:
        lda     #$4C                    ; JMP
        sta     $0400,y
        lda     routines,x
        sta     $0401,y
        lda     routines + 1,x
        sta     $0402,y
        iny
        iny
        iny
        inx
        inx
        cpx     #routines_end - routines
        bne     @entry
        rts

; ------------------------------------------------------------------------
; The loader's reading routine: the next byte at src, left counting down.
;
; @return A  the byte; C set when there is none. Keeps X and Y.
; ------------------------------------------------------------------------
read_file:
        lda     left
        ora     left + 1
        bne     @byte
        sec
        rts
@byte:
        lda     left
        bne     @low
        dec     left + 1
@low:
        dec     left
        sty     save_y
        ldy     #0
        lda     (src),y
        inc     src
        bne     @done
        inc     src + 1
@done:
        ldy     save_y
        clc
        rts

; ------------------------------------------------------------------------
; Ends the program with the failed check's number.
; ------------------------------------------------------------------------
fail:
        lda     check
        ldx     #0
        jmp     _exit
