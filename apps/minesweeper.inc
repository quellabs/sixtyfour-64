; Minesweeper's shapes (minesweeper.s): set pixels have the cell's colour,
; the others are the paper, light grey. Drawn as pictures, each different
; character once; the tables tell which each picture is made of.

SHAPE_BLOCK     = 15            ; characters copied to each of
SHAPE_0         = 33
SHAPE_1         = 48
SHAPE_2         = 82
SHAPE_3         = 128
SHAPE_4         = 161
SHAPE_5         = 176
SHAPE_6         = 210

shapes:
        ; from character 33 on
        .byte   $00, $00, $01, $03, $07, $01, $01, $01
        .byte   $00, $00, $C0, $C0, $C0, $C0, $C0, $C0
        .byte   $01, $01, $01, $01, $07, $07, $00, $00
        .byte   $C0, $C0, $C0, $C0, $F0, $F0, $00, $00
        .byte   $00, $00, $0F, $1F, $1C, $00, $00, $01
        .byte   $00, $00, $E0, $F0, $70, $70, $E0, $C0
        .byte   $03, $07, $0E, $1C, $1F, $1F, $00, $00
        .byte   $80, $00, $00, $00, $F0, $F0, $00, $00
        .byte   $00, $00, $0F, $1F, $1C, $00, $00, $07
        .byte   $00, $00, $E0, $F0, $70, $70, $70, $E0
        .byte   $07, $00, $00, $1C, $1F, $0F, $00, $00
        .byte   $E0, $70, $70, $70, $F0, $E0, $00, $00
        .byte   $00, $00, $00, $01, $03, $07, $0E, $1C
        .byte   $00, $00, $E0, $E0, $E0, $E0, $E0, $E0
        .byte   $1C, $1F, $1F, $00, $00, $00, $00, $00
        ; from character 48 on
        .byte   $E0, $F0, $F0, $E0, $E0, $E0, $00, $00
        .byte   $00, $00, $1F, $1F, $1C, $1C, $1F, $1F
        .byte   $00, $00, $F0, $F0, $00, $00, $E0, $F0
        .byte   $00, $00, $00, $1C, $1F, $0F, $00, $00
        .byte   $70, $70, $70, $70, $F0, $E0, $00, $00
        .byte   $00, $00, $07, $0F, $1C, $1C, $1F, $1F
        .byte   $00, $00, $E0, $E0, $00, $00, $E0, $F0
        .byte   $1C, $1C, $1C, $1C, $1F, $0F, $00, $00
        .byte   $00, $00, $1F, $1F, $00, $00, $00, $00
        .byte   $00, $00, $F0, $F0, $70, $70, $E0, $E0
        .byte   $01, $01, $03, $03, $07, $07, $00, $00
        .byte   $C0, $C0, $80, $80, $00, $00, $00, $00
        .byte   $00, $00, $0F, $1F, $1C, $1C, $1C, $0F
        .byte   $1F, $1C, $1C, $1C, $1F, $0F, $00, $00
        .byte   $F0, $70, $70, $70, $F0, $E0, $00, $00
        ; from character 82 on
        .byte   $FF, $FF, $C0, $C0, $C0, $C0, $C0, $C0
        .byte   $01, $03, $03, $03, $03, $03, $03, $03
        .byte   $00, $00, $00, $00, $00, $00, $7F, $FF
        .byte   $03, $03, $03, $03, $03, $03, $FF, $FF
        .byte   $00, $00, $03, $0F, $3F, $3F, $0F, $03
        .byte   $01, $03, $C3, $C3, $C3, $C3, $C3, $C3
        .byte   $00, $00, $03, $0F, $0F, $00, $7F, $FF
        .byte   $C3, $C3, $E3, $FB, $FB, $03, $FF, $FF
        .byte   $00, $01, $01, $1B, $1F, $0F, $19, $79
        .byte   $00, $80, $80, $D8, $F8, $F0, $F8, $FE
        .byte   $7F, $1F, $0F, $1F, $1B, $01, $01, $00
        .byte   $FE, $F8, $F0, $F8, $D8, $80, $80, $00
        .byte   $FF, $FE, $FE, $E4, $E0, $F0, $E6, $86
        .byte   $FF, $7F, $7F, $27, $07, $0F, $07, $01
        .byte   $80, $E0, $F0, $E0, $E4, $FE, $FE, $FF
        ; from character 128 on
        .byte   $01, $07, $0F, $07, $27, $7F, $7F, $FF
        .byte   $00, $30, $78, $3C, $1E, $0F, $07, $03
        .byte   $00, $0C, $1E, $3C, $78, $F0, $E0, $C0
        .byte   $03, $07, $0F, $1E, $3C, $78, $30, $00
        .byte   $C0, $E0, $F0, $78, $3C, $1E, $0C, $00
        .byte   $00, $00, $00, $00, $01, $03, $03, $07
        .byte   $03, $1F, $7F, $F0, $C0, $80, $00, $00
        .byte   $C0, $F8, $FE, $0F, $03, $01, $00, $00
        .byte   $00, $00, $00, $00, $80, $C0, $C0, $E0
        .byte   $06, $06, $0E, $0E, $0E, $0E, $06, $06
        .byte   $0C, $0C, $0C, $00, $00, $00, $20, $30
        .byte   $30, $30, $30, $00, $00, $00, $04, $0C
        .byte   $60, $60, $70, $70, $70, $70, $60, $60
        .byte   $07, $03, $03, $01, $00, $00, $00, $00
        .byte   $1C, $0F, $83, $C0, $F0, $7F, $1F, $03
        ; from character 161 on
        .byte   $38, $F0, $C1, $03, $0F, $FE, $F8, $C0
        .byte   $E0, $C0, $C0, $80, $00, $00, $00, $00
        .byte   $03, $1F, $7F, $F0, $C0, $80, $00, $FF
        .byte   $C0, $F8, $FE, $0F, $03, $01, $00, $FF
        .byte   $FE, $7C, $7C, $38, $00, $00, $20, $30
        .byte   $7F, $3E, $3E, $1C, $00, $00, $04, $0C
        .byte   $03, $1F, $7F, $F0, $C0, $80, $00, $24
        .byte   $C0, $F8, $FE, $0F, $03, $01, $00, $24
        .byte   $18, $18, $24, $00, $00, $00, $03, $0F
        .byte   $18, $18, $24, $00, $00, $00, $C0, $F0
        .byte   $1C, $30, $A0, $C0, $F0, $7F, $1F, $03
        .byte   $38, $0C, $05, $03, $0F, $FE, $F8, $C0
        .byte   $FF, $FF, $FF, $FF, $C3, $81, $99, $99
        .byte   $99, $99, $99, $99, $99, $99, $99, $99
        .byte   $99, $99, $81, $C3, $FF, $FF, $FF, $FF
        ; from character 176 on
        .byte   $FF, $FF, $FF, $FF, $FF, $F9, $F9, $F9
        .byte   $F9, $F9, $F9, $F9, $F9, $F9, $F9, $F9
        .byte   $F9, $F9, $F9, $FF, $FF, $FF, $FF, $FF
        .byte   $FF, $FF, $FF, $FF, $C3, $C1, $F9, $F9
        .byte   $F9, $F9, $F9, $C1, $83, $9F, $9F, $9F
        .byte   $9F, $9F, $83, $C3, $FF, $FF, $FF, $FF
        .byte   $F9, $F9, $F9, $C1, $C1, $F9, $F9, $F9
        .byte   $F9, $F9, $C1, $C3, $FF, $FF, $FF, $FF
        .byte   $FF, $FF, $FF, $FF, $FF, $99, $99, $99
        .byte   $99, $99, $99, $81, $C1, $F9, $F9, $F9
        .byte   $FF, $FF, $FF, $FF, $C3, $83, $9F, $9F
        .byte   $9F, $9F, $9F, $83, $C1, $F9, $F9, $F9
        .byte   $9F, $9F, $9F, $83, $81, $99, $99, $99
        .byte   $99, $99, $99, $81, $81, $99, $99, $99
        .res    128              ; none in the rest of the last

; A field's characters: the top two, the bottom two.

field_chars:
        .byte   32, 32, 32, 32          ; an open field
        .byte   33, 34, 35, 36          ; 1
        .byte   37, 38, 39, 40          ; 2
        .byte   41, 42, 43, 44          ; 3
        .byte   45, 46, 47, 48          ; 4
        .byte   49, 50, 51, 52          ; 5
        .byte   53, 54, 55, 52          ; 6
        .byte   56, 57, 58, 59          ; 7
        .byte   60, 42, 61, 62          ; 8
        .byte   82, 83, 84, 85          ; covered
        .byte   86, 87, 88, 89          ; a flag
        .byte   90, 91, 92, 93          ; a mine
        .byte   94, 95, 96, 128         ; the mine that went off
        .byte   129, 130, 131, 132      ; a flag with no mine

; A face's: three rows of four.

face_chars:
        .byte   133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 161, 162; playing
        .byte   133, 163, 164, 136, 137, 165, 166, 140, 141, 142, 161, 162; won
        .byte   133, 167, 168, 136, 137, 169, 170, 140, 141, 171, 172, 162; lost

; A digit's, from the top down.

led_chars:
        .byte   173, 174, 175           ; 0
        .byte   176, 177, 178           ; 1
        .byte   179, 180, 181           ; 2
        .byte   179, 182, 183           ; 3
        .byte   184, 185, 178           ; 4
        .byte   186, 187, 183           ; 5
        .byte   186, 188, 175           ; 6
        .byte   179, 177, 178           ; 7
        .byte   173, 189, 175           ; 8
        .byte   173, 185, 183           ; 9
