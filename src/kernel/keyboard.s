; The keyboard, built from quellabs/c64's keyboard_driver: a table-driven
; scan of the 8 by 8 matrix, several keys at once, C= and CTRL as
; modifiers, ASCII codes. It keeps the state only (which keys are down,
; what a key gives); events.s makes events of it.
;
; Called from the interrupt each frame, after the mouse has read the
; paddle lines. A key's number is row * 8 + column, the row picked by a 0
; bit in CIA 1 port A and the column read as a 0 bit in port B, as in the
; KERNAL's own table.

        .include "hw.inc"
        .include "event.inc"

        .export keyboard_init, keyboard_scan, input_frame
        .export held
        .import buttons                 ; devices.s's
        .export port1_lines
        .export column_bit              ; video.s's sprites too
        .export key_down, key_char, key_matrix, key_any
        .export matrix, modifiers       ; events.s's too
        .import key_frame

; The modifier keys' numbers.
KEYNUM_LSHIFT   = 1*8 + 7
KEYNUM_RSHIFT   = 6*8 + 4
KEYNUM_CTRL     = 7*8 + 2
KEYNUM_CBM      = 7*8 + 5

        .segment "BSS"

matrix:      .res 8             ; this frame's keys, 1 = down; key_matrix
modifiers:   .res 1             ; gives both: MOD_ bits held now

        .segment "RODATA"

; A bit for each column, also each row (port A picks it by a 0 bit).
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
        sta     CIA1_DDRA               ; rows, out
        lda     #$00
        sta     CIA1_DDRB               ; columns, in

        ldx     #7
@clear:
        sta     matrix,x
        dex
        bpl     @clear
        sta     modifiers
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Scans the matrix and modifiers, each frame, then takes the devices'
; buttons (input_frame) and sends the key events (key_frame, events.s):
; the kernel's work in the frame's round, from the interrupt. Leaves port
; 1's paddle lines picked for the mouse.
;
; Reads all 8 rows into matrix, 1 for a key that is down. Control port 1
; shares port B with the columns: a mouse button held reads as that
; column down in every row. So its lines are read first with no row
; picked, and left out of every row. A button that goes down between that
; and the last row would still read as keys there, SPACE for the left one:
; the lines are read again at the end, and when they changed, so is all.
; ------------------------------------------------------------------------
keyboard_scan:
        jsr     read_port1
        sta     port1_lines
        ldx     #0
@row:
        lda     column_bit,x            ; port A picks the row by a 0 bit
        eor     #$FF
        sta     CIA1_PRA
        lda     CIA1_PRB
        ora     port1_lines
        eor     #$FF
        sta     matrix,x
        inx
        cpx     #8
        bne     @row
        jsr     read_port1
@port1:
        cmp     #0                      ; port1_lines: control port 1's lines,
                                        ; 1 = active (the mouse buttons)
        bne     keyboard_scan

        ; The last row's bit also picks control port 1's paddle lines (bits
        ; 6-7 = %01) for the mouse, a frame ahead: the SID needs 512 cycles
        ; to read them.
        lda     #%01111111
        sta     CIA1_PRA

        ; Then modifiers from the SHIFT, CTRL and C= keys in matrix:
        ; CTRL and C= first, as bits 0 and 1, then SHIFT rotated in. CTRL
        ; is bit 2 of its row and C= bit 5: adding 12 carries CTRL up to
        ; bit 4, next to C=. (C is set: the compare above was equal.)
        .assert KEYNUM_CTRL / 8 = KEYNUM_CBM / 8, error, "CTRL and C= in one row"
        .assert KEYNUM_CTRL .mod 8 = 2 && KEYNUM_CBM .mod 8 = 5, error, "CTRL and C= columns"
        .assert KEYNUM_LSHIFT .mod 8 = 7 && KEYNUM_RSHIFT .mod 8 = 4, error, "SHIFT columns"
        .assert MOD_SHIFT = 1 && MOD_CTRL = 2 && MOD_CBM = 4, error, "MOD_ bits"
        lda     matrix + KEYNUM_CTRL / 8
        and     #%00100100
        adc     #%00001100 - 1
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     modifiers
        lda     matrix + KEYNUM_RSHIFT / 8
        asl     a
        asl     a
        asl     a                       ; right SHIFT in bit 7
        ora     matrix + KEYNUM_LSHIFT / 8      ; and the left one
        asl     a                       ; either in C
        rol     modifiers
port1_lines     := @port1 + 1
                                        ; on into input_frame

; ------------------------------------------------------------------------
; Takes this frame's buttons (devices.s), after the KEXTs gave theirs.
; ------------------------------------------------------------------------
input_frame:
held            := * + 1
        lda     #0                      ; the BUTTON_ bits the devices hold
        sta     buttons                 ; this frame
        lda     #0
        sta     held
        jmp     key_frame               ; then the key events

; ------------------------------------------------------------------------
; Reads control port 1's lines, with no row of the keyboard picked. Keeps
; X and Y.
;
; @return A  the lines, 1 = active
; ------------------------------------------------------------------------
read_port1:
        lda     #$FF
        sta     CIA1_PRA
        lda     CIA1_PRB
        eor     #$FF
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
; Tells what a key gives with modifiers held (jump table): its ASCII or
; KEY_ code. Uses no zero page.
;
; @param A  the key's number
; @param X  the MOD_ bits: MOD_SHIFT picks the shifted code
; @return A  the code; Z set when it is KEY_NONE (a modifier on its own)
; ------------------------------------------------------------------------
key_char:
        tay
        txa
        lsr     a                       ; MOD_SHIFT in C
        lda     keys_normal,y
        bcc     @done
        lda     keys_shifted,y
@done:
        rts

; ------------------------------------------------------------------------
; Gives where the keyboard's state is (jump table), for a program that
; reads it each frame: the 8 rows (a bit per column, 1 = down),
; then the MOD_ bits. Read only: the interrupt writes them.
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
