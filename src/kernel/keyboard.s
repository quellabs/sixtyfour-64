; The keyboard (docs/plan.md, "Step 1"), built from quellabs/c64's
; keyboard_driver: the same table-driven scan of the 8 by 8 matrix, with
; several keys at once, C= and CTRL as modifiers, and ASCII codes.
;
; Since step 10c it keeps the keyboard's state only (docs/plan.md, "Events,
; a library"): which keys are down (key_down, key_matrix) and what a key
; gives (key_char). Events (keys going down and up, repeat) are made of
; that state by the EVENTS library, for the programs that want them.
;
; Called from the interrupt each frame, after the mouse has read the
; paddle lines (mouse.s). A key's number is row * 8 + column, the row
; picked by a 0 bit in CIA 1 port A and the column read as a 0 bit in
; port B, as in the KERNAL's own table.

        .include "hw.inc"
        .include "event.inc"

        .export keyboard_init, keyboard_scan, port1_lines
        .export key_down, key_char, key_matrix, key_any

; Keys that are modifiers: their numbers in the matrix.
KEYNUM_LSHIFT   = 1*8 + 7
KEYNUM_RSHIFT   = 6*8 + 4
KEYNUM_CTRL     = 7*8 + 2
KEYNUM_CBM      = 7*8 + 5

        .segment "BSS"

matrix:      .res 8             ; this frame's keys, 1 = down; key_matrix
modifiers:   .res 1             ; gives both: MOD_ bits held now
port1_lines: .res 1             ; control port 1's lines, 1 = active (the mouse buttons)
port1_idle:  .res 1             ; the same, 1 = not in use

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

        .segment "BOOT"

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
        dex
        bpl     @clear
        sta     modifiers
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Scans the matrix and the modifiers, from the interrupt each frame.
; Leaves port 1's paddle lines picked for the mouse.
; ------------------------------------------------------------------------
keyboard_scan:
        jsr     read_matrix
        jmp     read_modifiers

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
; Tells whether a key is down (jump table), as the last scan found it.
;
; @param A  the key: its number in the matrix, row * 8 + column
; @return Z  clear when it is down (A not 0)
; ------------------------------------------------------------------------
key_down:
        pha
        and     #7
        tax
        pla
        lsr     a
        lsr     a
        lsr     a
        tay
        lda     matrix,y
        and     column_bit,x
        rts

; ------------------------------------------------------------------------
; Tells what a key gives with modifiers held (jump table): its ASCII
; code or KEY_ code, from the tables above. Uses no zero page.
;
; @param A  the key's number
; @param X  the MOD_ bits: MOD_SHIFT picks the shifted code
; @return A  the code; Z set when it is KEY_NONE (a modifier on its own)
; ------------------------------------------------------------------------
key_char:
        tay
        txa
        and     #MOD_SHIFT
        bne     @shifted
        lda     keys_normal,y
        rts
@shifted:
        lda     keys_shifted,y
        rts

; ------------------------------------------------------------------------
; Gives where the keyboard's state is (jump table), for a program that
; reads it all each frame (EVENTS): the 8 rows of the matrix (a bit for
; each column, 1 = down; the key row * 8 + column), then the MOD_ bits.
; The interrupt writes them; read, never write.
;
; @return A  the address, low byte (X high byte)
; ------------------------------------------------------------------------
key_matrix:
        lda     #<matrix
        ldx     #>matrix
        rts

; ------------------------------------------------------------------------
; Tells whether any key is down.
;
; @return Z  clear when one is
; ------------------------------------------------------------------------
key_any:
        lda     #0
        ldx     #7
@row:
        ora     matrix,x
        dex
        bpl     @row
        tax
        rts
