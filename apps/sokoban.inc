; Sokoban's shapes (sokoban.s): set pixels have the cell's colour, the
; others are the paper, black. Copied where the menu bar and the texts need
; no characters (make_shapes). First four shadows on the floor, SHADE_TOP
; and on; then each look a tile has (the T_ numbers, in their order), four
; characters, the upper two and the lower two. The player's are for
; sprites: his cap, face, shirt and trousers, four rows each, first the
; upper halves of him going right, left, down and up, then the lower ones,
; where up is as down.

shapes:
        ; shadows: of a wall above, to the left, both, only at the corner
        .byte   $CC, $33, $CC, $33, $00, $00, $00, $00
        .byte   $C0, $30, $C0, $30, $C0, $30, $C0, $30
        .byte   $CC, $33, $CC, $33, $C0, $30, $C0, $30
        .byte   $C0, $30, $C0, $30, $00, $00, $00, $00
        ; goal
        .byte   $00, $00, $00, $01, $03, $06, $0C, $18
        .byte   $00, $00, $00, $80, $C0, $60, $30, $18
        .byte   $18, $0C, $06, $03, $01, $00, $00, $00
        .byte   $18, $30, $60, $C0, $80, $00, $00, $00
        ; crate
        .byte   $00, $7F, $7F, $78, $6C, $66, $63, $61
        .byte   $00, $FE, $FE, $1E, $36, $66, $C6, $86
        .byte   $61, $63, $66, $6C, $78, $7F, $7F, $00
        .byte   $86, $C6, $66, $36, $1E, $FE, $FE, $00
        ; home
        .byte   $00, $7F, $7F, $77, $7B, $7D, $7E, $7E
        .byte   $00, $FE, $FE, $EE, $DE, $BE, $7E, $7E
        .byte   $7E, $7E, $7D, $7B, $77, $7F, $7F, $00
        .byte   $7E, $7E, $BE, $DE, $EE, $FE, $FE, $00
        ; wall
        .byte   $FF, $FF, $FF, $FF, $00, $F2, $FE, $FE
        .byte   $FE, $FE, $FE, $CE, $00, $FF, $FF, $FF
        .byte   $FE, $00, $EF, $EF, $EF, $EF, $EF, $00
        .byte   $FF, $00, $FF, $FF, $FF, $FF, $BF, $00
        ; right, the upper half
        .byte   $00, $07, $0F, $0F, $0F, $0F, $0F, $07
        .byte   $00, $E0, $F0, $FC, $F0, $B0, $FC, $E0
        ; left, the upper half
        .byte   $00, $07, $0F, $3F, $0F, $0D, $3F, $07
        .byte   $00, $E0, $F0, $F0, $F0, $F0, $F0, $E0
        ; down, the upper half
        .byte   $00, $07, $0F, $1F, $0F, $0D, $0F, $06
        .byte   $00, $E0, $F0, $F8, $F0, $B0, $F0, $60
        ; up, the upper half
        .byte   $00, $07, $0F, $0F, $0F, $0F, $1F, $07
        .byte   $00, $E0, $F0, $F0, $F0, $F0, $F8, $E0
        ; right, the lower half
        .byte   $07, $0F, $0D, $0D, $07, $06, $0C, $0E
        .byte   $E0, $F0, $F8, $C0, $E0, $C0, $60, $70
        ; left, the lower half
        .byte   $07, $0F, $1F, $03, $07, $03, $06, $0E
        .byte   $E0, $F0, $B0, $B0, $E0, $60, $30, $70
        ; down, the lower half
        .byte   $0F, $3F, $37, $37, $07, $06, $06, $0E
        .byte   $F0, $FC, $EC, $EC, $E0, $60, $60, $70
