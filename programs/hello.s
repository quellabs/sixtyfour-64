; HELLO: the smallest main program (docs/plan.md, "The kernel on its own",
; steps 10b and 10c), built to check a main program that is not the
; desktop: ./build.ps1 -Main HELLO. It uses the kernel alone, and no
; event queue (it does not take EVENTS).
;
; It takes $8000 to $87FF (mem_reserve) and shows a screen of its own
; there (video_mode): bank 2, the screen at $8400, the ROM's characters
; (which the VIC-II sees at $9000 in bank 2), a sprite at $8000 (taken
; with sprite_take) moved by the mouse or the joystick (input_read). It
; says how often it has run, and ends when a key goes down (after none
; was held), after which the kernel starts it again from the disk; the
; count is kept in its zero page (MAIN_ZP), which the kernel leaves
; alone. Two characters change: one each frame from a frame hook, in the
; interrupt; one each frame from its own loop, after frame_wait.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "video.inc"

; Its memory, in bank 2.
MEMORY          = $8000
PAGES           = 8
SPRITE_DATA     = $8000         ; sprite block 0 of the bank
MY_SCREEN       = $8400
SPRITE_PTRS     = MY_SCREEN + $03F8
BANK            = 2

ROW             = 12            ; where the text goes
SPIN_ROW        = 14            ; where the two changing characters go
WHITE           = 1
COUNT_AT        = 11            ; the digit's column in text
SPRITE_START_X  = 172
SPRITE_START_Y  = 150

runs            = MAIN_ZP       ; how often run was called, from 0
matrix          = MAIN_ZP + 1   ; the keyboard's state (key_matrix)
let_go          = MAIN_ZP + 3   ; 1 once no key was held
sprite          = MAIN_ZP + 4   ; the sprite taken
sprite_x        = MAIN_ZP + 5   ; its place (bit 8 of X left out)
sprite_y        = MAIN_ZP + 6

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
; Takes its memory and screen, shows the text with the count, and runs a
; frame at a time until a key goes down.
; ------------------------------------------------------------------------
run:
        inc     runs
        lda     #<MEMORY
        ldx     #>MEMORY
        ldy     #PAGES
        jsr     mem_reserve
        bcs     no_memory
        jsr     clear
        jsr     show
        jsr     sprite_on
        lda     #VM_TEXT
        ldx     #BANK
        ldy     #VIDEO_MEMORY(MY_SCREEN - MEMORY, $1000)
        jsr     video_mode
        lda     #<spin
        ldx     #>spin
        ldy     #HOOK_FRAME
        jsr     frame_hook
        jsr     key_matrix
        sta     matrix
        stx     matrix + 1
        lda     #0
        sta     let_go

        ; Each frame: the loop's character, the sprite moved; until a key
        ; goes down (the one that ended the last run let go first).
@frame:
        jsr     frame_wait
        inc     MY_SCREEN + SPIN_ROW * 40 + 2
        jsr     move_sprite
        jsr     any_key
        bne     @held
        lda     #1
        sta     let_go
        bne     @frame
@held:
        lda     let_go
        beq     @frame
        rts

; ------------------------------------------------------------------------
; Says that $8000 could not be taken, and ends.
; ------------------------------------------------------------------------
no_memory:
        lda     #<no_room
        ldx     #>no_room
        jmp     error_page

; ------------------------------------------------------------------------
; Fills its screen with blanks.
; ------------------------------------------------------------------------
clear:
        ldx     #0
        lda     #' '
@page:
        sta     MY_SCREEN,x
        sta     MY_SCREEN + $100,x
        sta     MY_SCREEN + $200,x
        sta     MY_SCREEN + $2E8,x
        inx
        bne     @page
        rts

; ------------------------------------------------------------------------
; Writes the text on row ROW, white, with the count's digit in it. The
; ROM's characters are screen codes: a capital letter is its ASCII code
; less 64; the rest of the text (digits, space, comma, full stop) is the
; same in both.
; ------------------------------------------------------------------------
show:
        ldx     #0
@char:
        lda     text,x
        beq     @count
        cmp     #'A'
        bcc     @store
        sbc     #64
@store:
        sta     MY_SCREEN + ROW * 40,x
        lda     #WHITE
        sta     COLOR_RAM + ROW * 40,x
        inx
        bne     @char
@count:
        lda     runs
        and     #7
        ora     #'0'
        sta     MY_SCREEN + ROW * 40 + COUNT_AT
        rts

; ------------------------------------------------------------------------
; Takes a sprite, draws a square in it, and shows it.
; ------------------------------------------------------------------------
sprite_on:
        lda     #SPRITE_ANY
        jsr     sprite_take
        bcs     @done
        sta     sprite

        ; A square of 8 by 8 at its top left: the first byte of its first
        ; 8 rows, the rest empty.
        ldx     #63 - 1
@byte:
        lda     #0
        cpx     #8 * 3
        bcs     @store
        txa
@third:
        cmp     #3
        bcc     @column
        sbc     #3
        jmp     @third
@column:
        tay
        lda     #0
        cpy     #0
        bne     @store
        lda     #$FF
@store:
        sta     SPRITE_DATA,x
        dex
        bpl     @byte

        ; Its block, colour and place; on.
        ldx     sprite
        lda     #(SPRITE_DATA - MEMORY) / 64
        sta     SPRITE_PTRS,x
        lda     #WHITE
        sta     $D027,x
        lda     #SPRITE_START_X
        sta     sprite_x
        lda     #SPRITE_START_Y
        sta     sprite_y
        jsr     place
        ldx     sprite
        lda     bit_of,x
        ora     VIC_SPR_ENABLE
        sta     VIC_SPR_ENABLE
@done:
        rts

; ------------------------------------------------------------------------
; Moves the sprite by what the mouse or the joystick did since the last
; frame.
; ------------------------------------------------------------------------
move_sprite:
        jsr     input_read
        clc
        adc     sprite_x
        sta     sprite_x
        tya
        clc
        adc     sprite_y
        sta     sprite_y
        ; fall through

; ------------------------------------------------------------------------
; Puts the sprite at sprite_x, sprite_y.
; ------------------------------------------------------------------------
place:
        lda     sprite
        asl     a
        tax
        lda     sprite_x
        sta     VIC_SPR0_X,x
        lda     sprite_y
        sta     VIC_SPR0_Y,x
        rts

; ------------------------------------------------------------------------
; Tells whether any key is down, from the keyboard's state.
;
; @return Z  clear when one is
; ------------------------------------------------------------------------
any_key:
        ldy     #7
        lda     #0
@row:
        ora     (matrix),y
        dey
        bpl     @row
        tax
        rts

; ------------------------------------------------------------------------
; The frame hook: changes its character each frame, in the interrupt.
; ------------------------------------------------------------------------
spin:
        inc     MY_SCREEN + SPIN_ROW * 40
        rts

; ------------------------------------------------------------------------
; RUN/STOP+RESTORE: goes on.
; ------------------------------------------------------------------------
nmi:
        rti

        .segment "RODATA"

text:       .byte "HELLO, RUN 0. A KEY ENDS IT.", 0
no_room:    .byte "HELLO could not take $8000.", 13, 0
bit_of:     .byte $01, $02, $04, $08, $10, $20, $40, $80
