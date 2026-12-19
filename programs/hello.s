; HELLO: the smallest main program (docs/plan.md, "The kernel on its
; own", step 10b), built to check a main program that is not the
; desktop: ./build.ps1 -Main HELLO. It uses the kernel alone: it clears
; the screen, says how often it has run, and ends at a key, after which
; the kernel starts it again from the disk. The count is kept in its
; zero page (MAIN_ZP), which the kernel leaves alone.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"

runs            = MAIN_ZP       ; how often run was called, from 0
ROW             = 12            ; where the text goes
WHITE           = 1
COUNT_AT        = 11            ; the digit's column in text

        .segment "TAG"

        PROGRAM 1, boot, run, room, room_end - room, "HELLO"

        .segment "ROOM"

        ; The main program's entries for the kernel (tag.inc's MAIN_NMI,
        ; MAIN_BRK): RUN/STOP+RESTORE is ignored, a BRK is a crash.
room:
        jmp     nmi
        jmp     system_crash
room_end:

        .segment "CODE"

; ------------------------------------------------------------------------
; Called once read: nothing to set up.
; ------------------------------------------------------------------------
boot:
        rts

; ------------------------------------------------------------------------
; Shows the text with the count, and returns at a key.
; ------------------------------------------------------------------------
run:
        inc     runs
        jsr     clear
        jsr     show

        ; Waits for a key.
@wait:
        jsr     queue_get
        bcs     @wait
        lda     event + EVENT_TYPE
        cmp     #EV_KEY_DOWN
        bne     @wait
        rts

; ------------------------------------------------------------------------
; Fills the screen with blanks.
; ------------------------------------------------------------------------
clear:
        ldx     #0
        lda     #' '
@page:
        sta     SCREEN,x
        sta     SCREEN + $100,x
        sta     SCREEN + $200,x
        sta     SCREEN + $2E8,x
        inx
        bne     @page
        rts

; ------------------------------------------------------------------------
; Writes the text on row ROW, white, with the count's digit in it.
; ------------------------------------------------------------------------
show:
        ldx     #0
@char:
        lda     text,x
        beq     @count
        sta     SCREEN + ROW * 40,x
        lda     #WHITE
        sta     COLOR_RAM + ROW * 40,x
        inx
        bne     @char
@count:
        lda     runs
        and     #7
        ora     #'0'
        sta     SCREEN + ROW * 40 + COUNT_AT
        rts

; ------------------------------------------------------------------------
; RUN/STOP+RESTORE: goes on.
; ------------------------------------------------------------------------
nmi:
        rti

        .segment "RODATA"

text:   .byte "HELLO, run 0. A key ends it.", 0
