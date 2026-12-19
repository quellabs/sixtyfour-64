; The keyboard (docs/plan.md, "Step 1"), built from quellabs/c64's
; keyboard_driver: the same table-driven scan of the 8 by 8 matrix, now
; with several keys at once, key-up events, auto-repeat, C= and CTRL as
; modifiers, and ASCII codes.
;
; Called from the interrupt each frame, after the mouse has read the
; paddle lines (mouse.s). A key's number is row * 8 + column, the row
; picked by a 0 bit in CIA 1 port A and the column read as a 0 bit in
; port B, as in the KERNAL's own table.

        .include "hw.inc"
        .include "event.inc"

        .export keyboard_init, keyboard_scan, port1_lines

        .import queue_put, irq_event

; Keys that are modifiers: their numbers in the matrix.
KEYNUM_LSHIFT   = 1*8 + 7
KEYNUM_RSHIFT   = 6*8 + 4
KEYNUM_CTRL     = 7*8 + 2
KEYNUM_CBM      = 7*8 + 5

REPEAT_DELAY    = 24            ; frames before a held key repeats (PAL: 0.5 s)
REPEAT_RATE     = 3             ; frames between repeats
NO_KEY          = $FF

        .segment "BSS"

matrix:      .res 8             ; this frame's keys, 1 = down
previous:    .res 8             ; last frame's
port1_lines: .res 1             ; control port 1's lines, 1 = active (the mouse buttons)
port1_idle:  .res 1             ; the same, 1 = not in use
modifiers:   .res 1             ; MOD_ bits held now
repeat_key:  .res 1             ; the key that repeats, or NO_KEY
repeat_wait: .res 1             ; frames until it repeats
changed:     .res 1             ; scratch: the bits of a row that changed
row:         .res 1             ; scratch: the row being compared

        .segment "RODATA"

; Port A values that pick one row: a 0 bit in the row's place.
row_select:
        .byte   %11111110, %11111101, %11111011, %11110111
        .byte   %11101111, %11011111, %10111111, %01111111

; The column bits, by column number.
column_bit:
        .byte   $01, $02, $04, $08, $10, $20, $40, $80

; What each key gives, without SHIFT and with it.
; Row 0: DEL RETURN CRSR-right F7 F1 F3 F5 CRSR-down
; Row 1: 3 W A 4 Z S E LSHIFT
; Row 2: 5 R D 6 C F T X
; Row 3: 7 Y G 8 B H U V
; Row 4: 9 I J 0 M K O N
; Row 5: + P L - . : @ ,
; Row 6: pound * ; HOME RSHIFT = up-arrow /
; Row 7: 1 left-arrow CTRL 2 SPACE C= Q RUN/STOP
keys_normal:
        .byte   KEY_DELETE, KEY_RETURN, KEY_RIGHT, KEY_F7, KEY_F1, KEY_F3, KEY_F5, KEY_DOWN
        .byte   '3', 'w', 'a', '4', 'z', 's', 'e', KEY_NONE
        .byte   '5', 'r', 'd', '6', 'c', 'f', 't', 'x'
        .byte   '7', 'y', 'g', '8', 'b', 'h', 'u', 'v'
        .byte   '9', 'i', 'j', '0', 'm', 'k', 'o', 'n'
        .byte   '+', 'p', 'l', '-', '.', ':', '@', ','
        .byte   '\', '*', ';', KEY_HOME, KEY_NONE, '=', '^', '/'
        .byte   '1', KEY_ARROW, KEY_NONE, '2', ' ', KEY_NONE, 'q', KEY_STOP
keys_shifted:
        .byte   KEY_INSERT, KEY_RETURN, KEY_LEFT, KEY_F8, KEY_F2, KEY_F4, KEY_F6, KEY_UP
        .byte   '#', 'W', 'A', '$', 'Z', 'S', 'E', KEY_NONE
        .byte   '%', 'R', 'D', '&', 'C', 'F', 'T', 'X'
        .byte   $27, 'Y', 'G', '(', 'B', 'H', 'U', 'V'
        .byte   ')', 'I', 'J', '0', 'M', 'K', 'O', 'N'
        .byte   '{', 'P', 'L', '_', '>', '[', '`', '<'
        .byte   '|', '}', ']', KEY_CLEAR, KEY_NONE, '=', '~', '?'
        .byte   '!', KEY_ARROW, KEY_NONE, '"', ' ', KEY_NONE, 'Q', KEY_RUN

        .segment "HICODE"

; ------------------------------------------------------------------------
; Sets CIA 1's ports for scanning and forgets every key.
; ------------------------------------------------------------------------
keyboard_init:
        lda     #$FF
        sta     CIA1_DDRA               ; port A: rows, out
        lda     #$00
        sta     CIA1_DDRB               ; port B: columns, in

        ldx     #7
@clear:
        sta     matrix,x
        sta     previous,x
        dex
        bpl     @clear
        sta     modifiers
        lda     #NO_KEY
        sta     repeat_key
        rts

; ------------------------------------------------------------------------
; Scans the matrix, sends an event for each key that went down or up, and
; repeats a held key. Leaves port 1's paddle lines picked for the mouse.
; ------------------------------------------------------------------------
keyboard_scan:
        jsr     read_matrix
        jsr     read_modifiers

        ; Compare each row with last frame's.
        ldx     #7
@row:
        stx     row
        lda     matrix,x
        eor     previous,x
        beq     @same
        jsr     row_changed
        ldx     row
@same:
        lda     matrix,x
        sta     previous,x
        dex
        bpl     @row

        jmp     auto_repeat

; ------------------------------------------------------------------------
; Reads all 8 rows into matrix, 1 for a key that is down.
;
; Control port 1 shares port B with the columns: a mouse button held
; there reads as that column down in every row. So its lines are read
; first with no row picked, and left out of every row.
; ------------------------------------------------------------------------
read_matrix:
        lda     #$FF
        sta     CIA1_PRA
        lda     CIA1_PRB
        sta     port1_idle              ; 1 = a line not in use
        eor     #$FF
        sta     port1_lines

        ; A row's keys are its 0 bits, less port 1's lines in use.
        ldx     #7
@row:
        lda     row_select,x
        sta     CIA1_PRA
        lda     CIA1_PRB
        eor     #$FF
        and     port1_idle
        sta     matrix,x
        dex
        bpl     @row

        ; Pick control port 1's paddle lines (bits 6-7 = %01) for the
        ; mouse, a frame ahead: the SID needs 512 cycles to read them.
        lda     #%01111111
        sta     CIA1_PRA
        rts

; ------------------------------------------------------------------------
; Sets modifiers from the SHIFT, CTRL and C= keys in matrix.
; ------------------------------------------------------------------------
read_modifiers:
        lda     #0
        sta     modifiers

        lda     matrix + KEYNUM_LSHIFT / 8
        and     #1 << (KEYNUM_LSHIFT .mod 8)
        bne     @shift
        lda     matrix + KEYNUM_RSHIFT / 8
        and     #1 << (KEYNUM_RSHIFT .mod 8)
        beq     @ctrl
@shift:
        lda     #MOD_SHIFT
        sta     modifiers

@ctrl:
        lda     matrix + KEYNUM_CTRL / 8
        and     #1 << (KEYNUM_CTRL .mod 8)
        beq     @cbm
        lda     modifiers
        ora     #MOD_CTRL
        sta     modifiers

@cbm:
        lda     matrix + KEYNUM_CBM / 8
        and     #1 << (KEYNUM_CBM .mod 8)
        beq     @done
        lda     modifiers
        ora     #MOD_CBM
        sta     modifiers
@done:
        rts

; ------------------------------------------------------------------------
; Sends an event for each column of a row that went down or up.
;
; @param A  the row's changed bits
; @param X  the row
; ------------------------------------------------------------------------
row_changed:
        sta     changed
        ldy     #7
@column:
        lda     changed
        and     column_bit,y
        beq     @next

        ; The key's number: row * 8 + column.
        lda     row
        asl     a
        asl     a
        asl     a
        sty     irq_event + EVENT_KEY
        ora     irq_event + EVENT_KEY
        sta     irq_event + EVENT_KEY

        ; Down or up, by its bit in this frame's matrix.
        ldx     row
        lda     matrix,x
        and     column_bit,y
        beq     @up
        jsr     key_down
        jmp     @next
@up:
        jsr     key_up
@next:
        dey
        bpl     @column
        rts

; ------------------------------------------------------------------------
; Sends a key-down event for the key in irq_event, and makes it the one
; that repeats. Modifiers on their own send nothing.
; ------------------------------------------------------------------------
key_down:
        jsr     translate
        beq     @done
        lda     #EV_KEY_DOWN
        sta     irq_event + EVENT_TYPE
        tya
        pha
        jsr     queue_put
        pla
        tay

        lda     irq_event + EVENT_KEY
        sta     repeat_key
        lda     #REPEAT_DELAY
        sta     repeat_wait
@done:
        rts

; ------------------------------------------------------------------------
; Sends a key-up event for the key in irq_event, and stops it repeating.
; ------------------------------------------------------------------------
key_up:
        lda     irq_event + EVENT_KEY
        cmp     repeat_key
        bne     @send
        lda     #NO_KEY
        sta     repeat_key
@send:
        jsr     translate
        beq     @done
        lda     #EV_KEY_UP
        sta     irq_event + EVENT_TYPE
        tya
        pha
        jsr     queue_put
        pla
        tay
@done:
        rts

; ------------------------------------------------------------------------
; Fills in the code and modifiers of the key in irq_event.
;
; @return Z  set when the key is a modifier on its own (KEY_NONE)
; ------------------------------------------------------------------------
translate:
        ldx     irq_event + EVENT_KEY
        lda     modifiers
        sta     irq_event + EVENT_MODS
        and     #MOD_SHIFT
        bne     @shifted
        lda     keys_normal,x
        jmp     @store
@shifted:
        lda     keys_shifted,x
@store:
        sta     irq_event + EVENT_CODE
        rts

; ------------------------------------------------------------------------
; Sends the held key again: after REPEAT_DELAY frames, then every
; REPEAT_RATE frames, while it stays down.
; ------------------------------------------------------------------------
auto_repeat:
        lda     repeat_key
        cmp     #NO_KEY
        beq     @done
        dec     repeat_wait
        bne     @done

        lda     #REPEAT_RATE
        sta     repeat_wait
        lda     repeat_key
        sta     irq_event + EVENT_KEY
        jsr     translate
        lda     #EV_KEY_DOWN
        sta     irq_event + EVENT_TYPE
        jsr     queue_put
@done:
        rts
