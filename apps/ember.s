; Ember: a puzzle, a full-screen application (screen_take) with characters
; of its own.
;
; A burning stone is moved a step at a time to an empty place beside it. A
; cold one that touches it along a side catches fire, and lights those that
; it touches. All are to burn within the level's number of moves. Bricks
; stay as they are, in the way. Those that touch at the start turn then.
;
; It is played with the joystick in port 2, or the cursor keys and SPACE: a
; frame goes from place to place, fire picks up the burning stone in it, and
; a direction pushes that one step. It stays picked up until fire puts it
; down; when fire was held for the push, until that is let go. U takes a
; move back, R starts the level again, N and P go to the next level and the
; one before; Q quits. The pointer is shown when the mouse is moved, and not
; while the joystick or the keys play.
;
; The levels are in the file EMBER.LEVELS, which EMBEREDIT makes.

.define NAME_TAG "EMBER"
KEYS_ROW        = 14

        .include "ember_table.inc"

; What goes on.
PLAYING         = 0
SPREADING       = 1             ; cold stones turn, one step after another
SOLVED          = 2
SLIDING         = 3             ; a stone is on its way
NO_LEVELS       = 5             ; there is no file with levels

SPREAD_FRAMES   = 7
START_FRAMES    = 40            ; until the first turn, at the start
SLIDE_STEPS     = 8             ; of 2 pixels, one a frame
        .segment "RODATA"

t_name:     .byte "E M B E R", 0
t_keys:     .byte "Fire: take or", NEXT_LINE, "leave a stone", NEXT_LINE, NEXT_LINE
            .byte "U undo", NEXT_LINE, "R again", NEXT_LINE
            .byte "N next level", NEXT_LINE, "P previous", NEXT_LINE, "Q quit", 0
; The messages are all three lines of the same width, so that one covers another.
t_goal:     .byte "Light all the", NEXT_LINE, "cold stones  ", NEXT_LINE, "             ", 0
t_solved:   .byte "Solved! Fire ", NEXT_LINE, "for the next ", NEXT_LINE, "level        ", 0
t_all:      .byte "Solved! That ", NEXT_LINE, "was the last ", NEXT_LINE, "level        ", 0
t_over:     .byte "No moves left", NEXT_LINE, "U takes one  ", NEXT_LINE, "back         ", 0
t_none:     .byte "No levels on ", NEXT_LINE, "this disk yet", NEXT_LINE, "Use EMBEREDIT", 0

s_step:         EFFECT  20, $03, $00, 0, 0
                STEP    3, WAVE_TRIANGLE, NOTE_G4, 0
                EFFECT_END
s_pick:         EFFECT  15, $02, $00, 0, 0
                STEP    2, WAVE_TRIANGLE, NOTE_C5, 0
                EFFECT_END
; A stone catches fire: a note for each step of the chain, the last one again.
s_turn_0:       EFFECT  30, $07, $00, $40, 0
                STEP    2, WAVE_NOISE, NOTE_C6, 0
                STEP    7, WAVE_PULSE, NOTE_E4, 0
                EFFECT_END
s_turn_1:       EFFECT  30, $07, $00, $40, 0
                STEP    2, WAVE_NOISE, NOTE_C6, 0
                STEP    7, WAVE_PULSE, NOTE_G4, 0
                EFFECT_END
s_turn_2:       EFFECT  30, $07, $00, $40, 0
                STEP    2, WAVE_NOISE, NOTE_C6, 0
                STEP    7, WAVE_PULSE, NOTE_B4, 0
                EFFECT_END
s_turn_3:       EFFECT  30, $07, $00, $40, 0
                STEP    2, WAVE_NOISE, NOTE_C6, 0
                STEP    7, WAVE_PULSE, NOTE_D5, 0
                EFFECT_END
s_turn_4:       EFFECT  30, $07, $00, $40, 0
                STEP    2, WAVE_NOISE, NOTE_C6, 0
                STEP    7, WAVE_PULSE, NOTE_E5, 0
                EFFECT_END
s_turn_5:       EFFECT  30, $07, $00, $40, 0
                STEP    2, WAVE_NOISE, NOTE_C6, 0
                STEP    7, WAVE_PULSE, NOTE_G5, 0
                EFFECT_END
CATCHES         = 6
catch_low:      .byte <s_turn_0, <s_turn_1, <s_turn_2, <s_turn_3, <s_turn_4, <s_turn_5
catch_high:     .byte >s_turn_0, >s_turn_1, >s_turn_2, >s_turn_3, >s_turn_4, >s_turn_5
s_over:         EFFECT  40, $08, $00, 0, 0
                STEP    8, WAVE_TRIANGLE, NOTE_E4, 0
                STEP    14, WAVE_TRIANGLE, NOTE_C4, 0
                EFFECT_END
s_solved:       EFFECT  50, $09, $00, $40, 12
                STEP    6, WAVE_PULSE, NOTE_G4, 0
                STEP    6, WAVE_PULSE, NOTE_C5, 0
                STEP    6, WAVE_PULSE, NOTE_E5, 0
                STEP    30, WAVE_PULSE, NOTE_G5, 0
                EFFECT_END

        .segment "BSS"

limit:      .res 1              ; the level's moves
free:       .res 1              ; not 0: it has as many as one likes
moves:      .res 1              ; made
from:       .res MOVES_MAX      ; each of them
to:         .res MOVES_MAX
chosen:     .res 1              ; the place of the stone that moves
held_push:  .res 1              ; not 0: the stone was pushed with fire held
slide:      .res 1              ; steps it has to go yet
slide_way:  .res 1
chain:      .res 1              ; how far the fire has gone, for its note
wait:       .res 1              ; frames until more stones turn

        .segment "CODE"

        SOUND_PLAYER

started         = sound_find

; It may always end.
valid           = view_valid

; Nothing else to draw, and no clicks.
draw_more:
mouse:
        rts

; ------------------------------------------------------------------------
; The levels were read: the first one, or there are none.
; ------------------------------------------------------------------------
file_done:
        jsr     levels_read
        bcs     @none
        lda     #PLAYING
        sta     state
        lda     #0
        .assert PLAYING = 0, error
        jmp     start_level
@none:
        jsr     empty_store
        lda     #NO_LEVELS
        sta     state
        jsr     draw_state
        lda     #<t_none
        ldx     #>t_none
        jmp     say

; ------------------------------------------------------------------------
; Starts level A, or (restart) the same again, and draws it.
; ------------------------------------------------------------------------
start_level:
        pha
        jsr     finish
        pla
        sta     level
restart:
        jsr     load_level
        jsr     level_at
        lda     #0
        sta     free
        ldy     #LEVEL_MOVES
        lda     (ptr),y
        bne     @limited
        inc     free
        lda     #MOVES_MAX
@limited:
        sta     limit
        lda     #0
        sta     moves
        sta     chain
        sta     picked
        ldx     #LINE + 1               ; the frame on the first burning stone
@look:
        lda     board,x
        cmp     #LIT
        beq     @there
        inx
        cpx     #CELLS - LINE
        bne     @look
        ldx     #LINE + 1               ; there is none
@there:
        stx     chosen
        jsr     frame_to_chosen
        lda     spot_x
        bne     @begin
        jsr     jump_frame              ; the first time it is just there
@begin:
        jsr     touch                   ; some may touch already
        bcc     play_on
        lda     #START_FRAMES
        sta     wait
        lda     #SPREADING
        sta     state
        lda     #0
        sta     picked
        lda     #<t_goal
        ldx     #>t_goal
        sta     message
        stx     message + 1
        jmp     draw_state

; ------------------------------------------------------------------------
; The player's turn: says what there is to do, and draws it all.
; ------------------------------------------------------------------------
play_on:
        lda     #PLAYING
        sta     state
        lda     #<t_goal
        ldx     #>t_goal
        ldy     moves
        cpy     limit
        bcc     @say
        lda     #0                      ; nothing to be pushed any more
        sta     picked
        lda     #<t_over
        ldx     #>t_over
@say:
        sta     message
        stx     message + 1
        jmp     draw_state

draw_moves:
        lda     #LEFT_ROW
        jsr     point_at_row
        ldy     #TEXT_X + 6
        lda     free
        bne     @so_far
        lda     limit
        sec
        sbc     moves
        jmp     put_number
@so_far:
        lda     moves
        jmp     put_number

; ------------------------------------------------------------------------
; U takes a move back, R starts the level again. While there is no level
; only Q counts.
; ------------------------------------------------------------------------
key_last:
        cmp     #'u'
        bne     @no_undo
        jsr     finish
        jmp     undo
@no_undo:
        cmp     #'r'
        bne     @none
        jsr     finish
        jmp     restart
@none:
        rts
        .assert LOADING > NO_LEVELS, error

key_first:
        pha
        lda     state
        cmp     #NO_LEVELS
        pla
        bcc     @done
        cmp     #'q'
        beq     @quit
        cmp     #'Q'
        beq     @quit
        sec
@done:
        rts
@quit:
        clc
        rts

; ------------------------------------------------------------------------
; Fire: after a level the next one; else the burning stone in the frame is
; picked up, or put down again.
; ------------------------------------------------------------------------
fire:
        lda     #0
        sta     held_push
        lda     state
        cmp     #SOLVED
        beq     @next
        jsr     finish
        lda     state
        bne     @none                   ; solved by that
        jsr     in_frame
        cmp     #LIT
        bne     @none
        stx     chosen
        lda     picked
        eor     #1
        sta     picked
        PLAY_EFFECT s_pick
@none:
        rts
@next:
        jmp     next_level

; Fire was let go: a stone that was pushed meanwhile is put down.
let_go:
        lda     held_push
        beq     @none
        lda     #0
        sta     held_push
        sta     picked
@none:
        rts

; ------------------------------------------------------------------------
; Goes way Y: the frame, or the stone it has picked up, if there is an empty
; place and a move left.
; ------------------------------------------------------------------------
go:
        sty     pressed
        jsr     finish
        lda     state
        bne     @none                   ; solved, or no levels yet
        ldy     pressed
        lda     picked
        bne     @push
        jmp     move_frame
@none:
        rts
@push:
        lda     chosen
        clc
        adc     ways,y
        tax
        lda     board,x
        bne     @no
        .assert EMPTY = 0, error
        ldy     moves
        cpy     limit
        bcc     @can
@no:
        PLAY_EFFECT s_over
        rts
@can:
        txa
        sta     to,y
        lda     chosen
        sta     from,y
        inc     moves
        lda     #0
        sta     chain

        ; It slides: off the board, and its sprite from there.
        ldx     chosen
        lda     #EMPTY
        sta     board,x
        lda     frame_x
        sta     column
        jsr     times_16
        adc     #BLOCK_X                ; C clear
        sta     VIC_SPR0_X + 2 * S_BLOCK
        lda     frame_y
        sta     row
        jsr     times_16
        adc     #BLOCK_Y
        sta     VIC_SPR0_Y + 2 * S_BLOCK
        ldy     pressed
        sty     slide_way
        clc
        lda     frame_x
        adc     way_x,y
        sta     frame_x
        clc
        lda     frame_y
        adc     way_y,y
        sta     frame_y
        lda     #SLIDE_STEPS
        sta     slide
        lda     #SLIDING
        sta     state
        lda     joy
        and     #JOY_FIRE
        sta     held_push
        lda     #0
        sta     joy_wait                ; the joystick once let go
        lda     #1 << S_BLOCK
        ora     VIC_SPR_ENABLE
        sta     VIC_SPR_ENABLE
        PLAY_EFFECT s_step
        lda     #EMPTY
        jsr     draw_tile
        jmp     draw_moves

; The frame to the chosen place.
frame_to_chosen:
        lda     chosen
        sec
        sbc     #LINE + 1
        ldx     #0
@row:
        cmp     #LINE
        bcc     @there
        sbc     #LINE
        inx
        bne     @row                    ; always
@there:
        sta     frame_x
        stx     frame_y
        rts

; ------------------------------------------------------------------------
; A frame of the screen: a stone that slides, those that turn.
; ------------------------------------------------------------------------
step:
        lda     state
        cmp     #SLIDING
        beq     @slides
        cmp     #SPREADING
        bne     @still
        dec     wait
        bne     @still
        jmp     spread
@still:
        rts
@slides:
        ldy     slide_way
        lda     way_x,y
        asl     a                       ; 2 pixels
        clc
        adc     VIC_SPR0_X + 2 * S_BLOCK
        sta     VIC_SPR0_X + 2 * S_BLOCK
        lda     way_y,y
        asl     a
        clc
        adc     VIC_SPR0_Y + 2 * S_BLOCK
        sta     VIC_SPR0_Y + 2 * S_BLOCK
        dec     slide
        bne     @done
        jmp     landed
@done:
        rts

; ------------------------------------------------------------------------
; The stone has arrived: the cold ones it touches begin to turn.
; ------------------------------------------------------------------------
landed:
        jsr     land
        jsr     touch
        bcc     moved                   ; it touches none
        lda     #SPREADING
        sta     state
        lda     #SPREAD_FRAMES
        sta     wait
        jmp     draw_board

; On the board again, in place of its sprite.
land:
        ldx     frame_x
        stx     column
        ldx     frame_y
        stx     row
        lda     #LIT
        jsr     draw_tile
        lda     #<~(1 << S_BLOCK)
        and     VIC_SPR_ENABLE
        sta     VIC_SPR_ENABLE
        ldy     moves
        dey
        ; fall through

; Move Y of the list, on the board: its stone is the chosen one then.
make_move:
        ldx     from,y
        lda     #EMPTY
        sta     board,x
        ldx     to,y
        stx     chosen
        lda     #LIT
        sta     board,x
        rts

; Those that were touched are burning now, and touch others.
spread:
        ldx     chain
        lda     catch_high,x
        pha
        lda     catch_low,x
        tay
        cpx     #CATCHES - 1
        bcs     @highest
        inc     chain
@highest:
        pla
        tax
        tya
        jsr     play_effect
        jsr     turn
        lda     #SPREAD_FRAMES
        sta     wait
        jsr     touch
        bcc     moved
        jmp     draw_board

; No more turn: the level is solved, or the player goes on.
moved:
        ldx     #CELLS - 1
@place:
        lda     board,x
        cmp     #COLD
        beq     @cold
        dex
        bne     @place
        lda     #SOLVED
        sta     state
        PLAY_EFFECT s_solved
        lda     #<t_solved
        ldx     #>t_solved
        ldy     level
        iny
        cpy     store + MARK
        bne     @say
        lda     #<t_all
        ldx     #>t_all
@say:
        sta     message
        stx     message + 1
        jmp     draw_state
@cold:
        lda     moves
        cmp     limit
        bcc     @on
        PLAY_EFFECT s_over
@on:
        jmp     play_on

; ------------------------------------------------------------------------
; Has what is on its way arrive, and all that are touched turn, at once.
; ------------------------------------------------------------------------
finish:
        lda     state
        cmp     #SLIDING
        beq     @slides
        cmp     #SPREADING
        bne     @done
        jsr     turn_all
        jmp     moved
@slides:
        jsr     land
        jsr     touch
        bcc     @still
        jsr     turn_all
@still:
        jmp     moved
@done:
        rts

turn_all:
        jsr     turn
        jsr     touch
        bcs     turn_all
        rts

; ------------------------------------------------------------------------
; Makes the stones that are turning burning.
; ------------------------------------------------------------------------
turn:
        ldx     #CELLS - 1
@place:
        lda     board,x
        cmp     #TURNING
        bne     @next
        lda     #LIT
        sta     board,x
@next:
        dex
        bne     @place
        rts

; ------------------------------------------------------------------------
; Finds the cold stones beside a burning one: they are turning.
;
; @return C  set when there are any
; ------------------------------------------------------------------------
touch:
        lda     #0
        sta     count
        ldx     #CELLS - LINE - 1
@place:
        lda     board,x
        cmp     #COLD
        bne     @next
        lda     #LIT
        cmp     board - 1,x
        beq     @touched
        cmp     board + 1,x
        beq     @touched
        cmp     board - LINE,x
        beq     @touched
        cmp     board + LINE,x
        bne     @next
@touched:
        lda     #TURNING
        sta     board,x
        inc     count
@next:
        dex
        cpx     #LINE
        bne     @place
        lda     count
        cmp     #1
        rts

; ------------------------------------------------------------------------
; Takes the last move back: the level from its start, with the others.
; ------------------------------------------------------------------------
undo:
        lda     moves
        beq     @none
        dec     moves
        jsr     load_level
        jsr     touch
        bcc     @replay
        jsr     turn_all
@replay:
        ldy     #0
@move:
        cpy     moves
        beq     @there
        sty     saved
        jsr     make_move
        jsr     touch
        bcc     @next
        jsr     turn_all
@next:
        ldy     saved
        iny
        bne     @move                   ; always
@there:
        lda     from,y                  ; the frame on the stone that was moved
        sta     chosen
        jsr     frame_to_chosen
        jmp     play_on
@none:
        rts
