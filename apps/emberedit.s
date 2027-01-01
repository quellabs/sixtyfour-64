; Emberedit: draws the levels of EMBER, in the file EMBER.LEVELS.
;
; Fire, or SPACE, changes what is in the frame, as a click does in a place;
; fire held draws on. The keys 0 to 3 put a thing there. With the mirror (M)
; the other side is drawn too. A names the level, + and - set its number of
; moves (none: as many as the player likes), I puts a new one after it, C
; clears it, X twice deletes it, N and P go to the next and the one before.
; S saves all levels; Q quits.

.define NAME_TAG "EMBEREDIT"
KEYS_ROW        = 13

        .include "ember_table.inc"

; What goes on.
EDITING         = 0
NAMING          = 1             ; the keys are the name's
SAVING          = 7             ; the file is being written

MIRROR_ROW      = KEYS_ROW + 3  ; whether it is on

        .segment "RODATA"

t_name:     .byte "E D I T O R", 0
t_keys:     .byte "Fire: change", NEXT_LINE, "1 cold 2 burn", NEXT_LINE
            .byte "3 brick 0 off", NEXT_LINE, "M mirror", NEXT_LINE, "A name", NEXT_LINE
            .byte "+ - moves", NEXT_LINE, "I new C clear", NEXT_LINE
            .byte "X delete", NEXT_LINE, "N P level", NEXT_LINE
            .byte "S save", NEXT_LINE, "Q quit", 0
t_on:       .byte " on "
t_off:      .byte " off"
; The messages are all three lines of the same width, so that one covers another.
t_draw:     .byte "Draw a level ", NEXT_LINE, "             ", NEXT_LINE, "             ", 0
t_changed:  .byte "Changed, not ", NEXT_LINE, "saved yet    ", NEXT_LINE, "             ", 0
t_type:     .byte "Type a name, ", NEXT_LINE, "then RETURN  ", NEXT_LINE, "             ", 0
t_sure:     .byte "X again      ", NEXT_LINE, "deletes this ", NEXT_LINE, "level        ", 0
t_full:     .byte "No room for  ", NEXT_LINE, "more levels  ", NEXT_LINE, "             ", 0
t_saving:   .byte "Saving the   ", NEXT_LINE, "levels...    ", NEXT_LINE, "             ", 0
t_saved:    .byte "Saved in     ", NEXT_LINE, "EMBER.LEVELS ", NEXT_LINE, "             ", 0
t_failed:   .byte "Not saved: is", NEXT_LINE, "the disk full", NEXT_LINE, "or protected?", 0
t_unsaved:  .byte "Not saved: S ", NEXT_LINE, "saves. Quit  ", NEXT_LINE, "again to drop", 0
t_unread:   .byte "EMBER.LEVELS ", NEXT_LINE, "is there, but", NEXT_LINE, "unreadable   ", 0

        .segment "BSS"

after_io:   .res 1              ; the state before the file was written
changed:    .res 1              ; not 0: not in the file yet
warned:     .res 1              ; not 0: quitting was asked for since
sure:       .res 1              ; not 0: X was the last key
mirror:     .res 1              ; not 0: both sides are drawn
brush:      .res 1              ; what fire held draws
letters:    .res 1              ; of the name so far

        .segment "CODE"

; Nothing to be done before the file is read, in a frame, or when fire is let
; go.
started:
step:
let_go:
        rts

; Asked before it ends (CLASS_VALID): not while the file is written, and
; only the second time with levels that were not saved.
valid:
        cmp     #CM_QUIT
        bne     @yes
        lda     state
        cmp     #SAVING
        beq     @no
        lda     changed
        beq     @yes
        lda     warned
        bne     @yes
        inc     warned
        lda     #<t_unsaved
        ldx     #>t_unsaved
        jsr     say
@no:
        sec
        rts
@yes:
        clc
        rts

; ------------------------------------------------------------------------
; The file was read or written. Without one there is a new level.
; ------------------------------------------------------------------------
file_done:
        lda     state
        cmp     #SAVING
        beq     @written
        lda     #EDITING
        sta     state
        jsr     jump_frame
        jsr     levels_read
        bcs     @none
        lda     #0
        jmp     start_level
@none:
        jsr     empty_store
        jsr     name_new
        lda     #0
        jsr     start_level
        lda     file + RQ_ERROR
        cmp     #IO_NO_FILE
        beq     @done
        lda     #<t_unread
        ldx     #>t_unread
        jmp     say
@written:
        lda     after_io
        sta     state
        lda     #<t_failed
        ldx     #>t_failed
        ldy     file + RQ_ERROR
        bne     @say
        .assert IO_OK = 0, error
        sty     changed
        lda     #<t_saved
        ldx     #>t_saved
@say:
        jmp     say
@done:
        rts

; ------------------------------------------------------------------------
; Level A, as it is at the start.
; ------------------------------------------------------------------------
start_level:
        sta     level
edit_level:
        jsr     load_level
        jsr     edit_message
        jmp     draw_state

edit_message:
        lda     #<t_draw
        ldx     #>t_draw
        ldy     changed
        beq     @is
        lda     #<t_changed
        ldx     #>t_changed
@is:
        sta     message
        stx     message + 1
        rts

; The levels are not as in the file any more.
is_changed:
        lda     #1
        sta     changed
        lda     #0
        sta     warned
        rts

; What else changes: the mirror, and where the name's next letter goes.
draw_more:
        jsr     draw_mirror
draw_cursor:
        lda     #NAME_ROW
        jsr     point_at_row
        lda     state
        cmp     #NAMING
        bne     @done
        lda     letters                 ; where the next goes
        cmp     #NAME
        beq     @done
        adc     #TEXT_X                 ; C clear
        tay
        lda     #'_'
        sta     (screen_ptr),y
@done:
        rts

; Whether the mirror is on, after its name among the keys.
draw_mirror:
        lda     #MIRROR_ROW
        jsr     point_at_row
        ldx     #0
        lda     mirror
        bne     @from
        ldx     #4
@from:
        ldy     #TEXT_X + 8
@char:
        lda     t_on,x
        sta     (screen_ptr),y
        inx
        iny
        cpy     #TEXT_X + 12
        bne     @char
        rts
        .assert t_off = t_on + 4, error

; The level's own number of moves.
draw_moves:
        lda     #LEFT_ROW
        jsr     point_at_row
        jsr     level_at
        ldy     #LEVEL_MOVES
        lda     (ptr),y
        ldy     #TEXT_X + 6
        cmp     #0
        bne     @is
        lda     #'-'
        sta     (screen_ptr),y
        iny
        sta     (screen_ptr),y
        rts
@is:
        jmp     put_number

; ------------------------------------------------------------------------
; The keys. While the name is typed all are its; while the file is read or
; written none counts.
; ------------------------------------------------------------------------
key_first:
        ldx     state
        cpx     #LOADING
        bcs     @none                   ; C set
        .assert SAVING > LOADING, error
        cpx     #NAMING
        beq     @name
        cmp     #'x'
        beq     @sure
        cmp     #'X'
        beq     @sure
        ldx     #0                      ; X is not sure any more
        stx     sure
@sure:
        clc
@none:
        rts
@name:
        jsr     name_key
        sec
        rts

key_last:
        sec
        sbc     #'0' | $20
        cmp     #4
        bcs     @no_piece
        tax
        lda     kinds,x
        sta     brush
        jmp     paint
@no_piece:
        adc     #('0' | $20) - 1        ; C set
        ldx     #EDIT_KEYS - 1
@find:
        cmp     edit_keys,x
        beq     @found
        dex
        bpl     @find
        rts
@found:
        lda     edit_high,x
        pha
        lda     edit_low,x
        pha
        rts                             ; to the routine

.define EDITS e_mirror - 1, e_name - 1, e_more - 1, e_fewer - 1, e_new - 1, e_clear - 1, e_delete - 1, save - 1
edit_keys:  .byte 'm', 'a', '+', '-', 'i', 'c', 'x', 's'
EDIT_KEYS       = * - edit_keys
edit_low:   .lobytes EDITS
edit_high:  .hibytes EDITS

e_mirror:
        lda     mirror
        eor     #1
        sta     mirror
        jmp     draw_mirror

e_name:
        lda     #NAMING
        sta     state
        lda     #0
        sta     letters
        jsr     level_at
        ldy     #LEVEL_NAME + NAME - 1
        lda     #' '
@clear:
        sta     (ptr),y
        dey
        bne     @clear
        .assert LEVEL_NAME = 1, error
        jsr     is_changed
        jsr     draw_name
        jsr     draw_cursor
        lda     #<t_type
        ldx     #>t_type
        jmp     say

; A key while the name is typed.
name_key:
        cmp     #KEY_RETURN
        beq     @ready
        cmp     #KEY_DELETE
        beq     @back
        jsr     upper
        cmp     #' '
        bcc     @done
        cmp     #'Z' + 1
        bcs     @done
        ldx     letters
        cpx     #NAME
        beq     @done
        inc     letters
@put:
        pha
        txa
        pha
        jsr     level_at
        pla
        tay
        iny                             ; LEVEL_NAME on
        pla
        sta     (ptr),y
        jsr     draw_name
        jmp     draw_cursor
@back:
        ldx     letters
        beq     @done
        dex
        stx     letters
        lda     #' '
        bne     @put                    ; always
@ready:
        lda     #EDITING
        sta     state
        jsr     draw_name
        jsr     edit_message
        jmp     draw_message
@done:
        rts

; Its number of moves, one more or less.
e_more:
        jsr     level_at
        ldy     #LEVEL_MOVES
        lda     (ptr),y
        cmp     #MOVES_MAX
        bcs     @done
        adc     #1                      ; C clear
        bne     e_moves                 ; always
@done:
        rts
e_fewer:
        jsr     level_at
        ldy     #LEVEL_MOVES
        lda     (ptr),y
        beq     @none
        sec
        sbc     #1
        bcs     e_moves                 ; always
@none:
        rts
e_moves:
        sta     (ptr),y
        jsr     is_changed
        jsr     draw_moves
        jsr     edit_message
        jmp     draw_message

; A new one after it, empty.
e_new:
        lda     store + MARK
        cmp     #LEVELS_MAX
        bcc     @room
        lda     #<t_full
        ldx     #>t_full
        jmp     say
@room:
        inc     store + MARK
        inc     level
        lda     level                   ; those after it one on, the last first
        pha
        ldx     store + MARK
        dex
        stx     level
@move:
        pla
        pha
        cmp     level
        beq     @there
        jsr     level_at
        lda     ptr
        sec
        sbc     #LEVEL_SIZE
        sta     ptr2
        lda     ptr + 1
        sbc     #0
        sta     ptr2 + 1
        jsr     copy_level
        dec     level
        bpl     @move                   ; always
@there:
        pla
        jsr     name_new
        jmp     e_clear

; The name of a new level, which has no number of moves.
name_new:
        jsr     level_at
        ldy     #LEVEL_NAME + NAME - 1
@name:
        lda     t_new,y
        sta     (ptr),y
        dey
        bpl     @name
        rts
        .assert LEVEL_MOVES = 0 && LEVEL_NAME = 1, error
t_new:      .byte 0, "NEW     "

; Nothing on the board.
e_clear:
        ldx     #CELLS - LINE - 1
@place:
        lda     board,x
        cmp     #BRICK
        bne     @empty                  ; those round it stay
        jsr     is_round
        bcs     @next
@empty:
        lda     #EMPTY
        sta     board,x
@next:
        dex
        cpx     #LINE
        bne     @place
        jsr     put_level
        jmp     edit_level

; Gives C set when place X is at the side, outside the board. Keeps X.
is_round:
        txa
@row:
        cmp     #LINE
        bcc     @in_row
        sbc     #LINE
        bcs     @row                    ; always
@in_row:
        beq     @round                  ; the first of the line
        cmp     #WIDTH + 1              ; or past the board
        rts
@round:
        sec
        rts

; A level from ptr2 to ptr.
copy_level:
        ldy     #LEVEL_SIZE - 1
@byte:
        lda     (ptr2),y
        sta     (ptr),y
        dey
        bpl     @byte
        rts

; The level away, the second time.
e_delete:
        lda     store + MARK
        cmp     #1
        beq     e_clear                 ; the only one
        lda     sure
        bne     @away
        inc     sure
        lda     #<t_sure
        ldx     #>t_sure
        jmp     say
@away:
        lda     #0
        sta     sure
        jsr     is_changed
        lda     level
        pha
@move:
        ldx     level
        inx
        cpx     store + MARK
        beq     @moved
        jsr     level_at
        clc
        lda     ptr
        adc     #LEVEL_SIZE
        sta     ptr2
        lda     ptr + 1
        adc     #0
        sta     ptr2 + 1
        jsr     copy_level
        inc     level
        bne     @move                   ; always
@moved:
        dec     store + MARK
        pla
        cmp     store + MARK
        bcc     @is
        lda     store + MARK            ; it was the last
        sbc     #1                      ; C set
@is:
        sta     level
        jmp     edit_level

; Fire: the next thing in the frame.
fire:
        lda     state
        .assert EDITING = 0, error
        bne     go_none
edit_fire:
        jsr     in_frame
        ldy     #3
@kind:
        cmp     kinds,y
        beq     @is
        dey
        bne     @kind
@is:
        iny
        tya
        and     #3
        tay
        lda     kinds,y
        sta     brush
        ; fall through

; The brush in the frame, and on the other side with the mirror on.
paint:
        ldx     frame_x
        jsr     @one
        lda     mirror
        beq     @done
        lda     #WIDTH - 1
        sec
        sbc     frame_x
        tax
        jsr     @one
@done:
        jsr     put_level
        jsr     draw_moves
        jsr     edit_message
        jmp     draw_message
@one:
        stx     column
        lda     frame_x
        pha
        stx     frame_x
        jsr     in_frame                ; X its place
        pla
        sta     frame_x
        lda     frame_y
        sta     row
        lda     brush
        sta     board,x
        jmp     draw_tile

; A way: the frame goes there, and draws while fire is held.
go:
        sty     pressed
        lda     state
        bne     go_none
        jsr     move_frame
        bcs     go_none
        lda     joy
        and     #JOY_FIRE
        bne     paint
go_none:
        rts

; The board in the store: two bits a place, the first lowest.
put_level:
        jsr     is_changed
        jsr     level_at
        jsr     at_board
        ldx     #LINE + 1
        ldy     #0
        lda     #WIDTH
        sta     count
@byte:
        sty     cell
        ldy     #4
@place:
        tya
        pha
        lda     board,x
        ldy     #3
@kind:
        cmp     kinds,y
        beq     @is
        dey
        bne     @kind
@is:
        tya                             ; its two bits in from the top
        lsr     a
        ror     saved
        lsr     a
        ror     saved
        inx
        dec     count
        bne     @on
        inx
        inx
        lda     #WIDTH
        sta     count
@on:
        pla
        tay
        dey
        bne     @place
        ldy     cell
        lda     saved
        sta     (ptr),y
        iny
        cpy     #BOARD_SIZE
        bne     @byte
        rts

; ------------------------------------------------------------------------
; A click: the frame goes there, and what is in it changes.
; ------------------------------------------------------------------------
mouse:
        lda     state
        bne     @none
        lda     event + EVENT_COLUMN
        sec
        sbc     #BOARD_X
        lsr     a
        cmp     #WIDTH
        bcs     @none
        tax
        lda     event + EVENT_ROW
        sec
        sbc     #BOARD_Y + 1            ; the table is under the menu bar
        bcc     @none
        lsr     a
        cmp     #HEIGHT
        bcs     @none
        stx     frame_x
        sta     frame_y
        jsr     clear_event
        jmp     edit_fire
@none:
        rts

; ------------------------------------------------------------------------
; Writes the levels: as many as there are.
; ------------------------------------------------------------------------
save:
        lda     state
        sta     after_io
        lda     #SAVING
        sta     state
        lda     #<t_saving
        ldx     #>t_saving
        jsr     say
        lda     level
        pha
        lda     store + MARK            ; the end is where the next would be
        sta     level
        jsr     level_at
        pla
        sta     level
        sec
        lda     ptr
        sbc     #<store
        sta     file + RQ_LENGTH
        lda     ptr + 1
        sbc     #>store
        sta     file + RQ_LENGTH + 1
        lda     #<file
        ldx     #>file
        jmp     write_file
