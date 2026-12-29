; Sokoban's shapes (sokoban.s): set pixels have the cell's colour, the
; others are the paper, black. Each look a tile has (the T_ numbers, in
; their order) is four characters, the upper two and the lower two, from
; SHAPE_FIRST on: reversed ones the menu bar does not need.

SHAPE_FIRST     = 161
SHAPES          = 36

shapes:
        ; floor, a dot in each
        .byte   $00, $00, $00, $00, $00, $00, $00, $01
        .byte   $00, $00, $00, $00, $00, $00, $00, $01
        .byte   $00, $00, $00, $00, $00, $00, $00, $01
        .byte   $00, $00, $00, $00, $00, $00, $00, $01
        ; goal
        .byte   $00, $00, $00, $00, $01, $03, $06, $0C
        .byte   $00, $00, $00, $00, $80, $C0, $60, $30
        .byte   $0C, $06, $03, $01, $00, $00, $00, $00
        .byte   $30, $60, $C0, $80, $00, $00, $00, $00
        ; crate
        .byte   $7F, $FF, $C0, $DE, $DC, $D9, $D3, $C7
        .byte   $FE, $FF, $03, $7B, $F3, $E7, $CF, $9B
        .byte   $CF, $DE, $DC, $D9, $C1, $C0, $FF, $7F
        .byte   $33, $63, $CB, $9B, $3B, $03, $FF, $FE
        ; home
        .byte   $7F, $FF, $FF, $E0, $EF, $EF, $EF, $EF
        .byte   $FE, $FF, $FF, $07, $F7, $E7, $CF, $97
        .byte   $E9, $EC, $EE, $EF, $E0, $FF, $FF, $7F
        .byte   $37, $77, $F7, $F7, $07, $FF, $FF, $FE
        ; wall
        .byte   $FE, $FE, $FE, $00, $EF, $EF, $EF, $00
        .byte   $FE, $FE, $FE, $00, $EF, $EF, $EF, $00
        .byte   $FE, $FE, $FE, $00, $EF, $EF, $EF, $00
        .byte   $FE, $FE, $FE, $00, $EF, $EF, $EF, $00
        ; right
        .byte   $03, $07, $0F, $07, $07, $07, $03, $00
        .byte   $C0, $E0, $F0, $60, $F0, $E0, $C0, $00
        .byte   $07, $0F, $0F, $0F, $07, $06, $0C, $0E
        .byte   $C0, $F0, $F8, $F0, $C0, $E0, $30, $38
        ; left
        .byte   $03, $07, $0F, $06, $0F, $07, $03, $00
        .byte   $C0, $E0, $F0, $E0, $E0, $E0, $C0, $00
        .byte   $03, $0F, $1F, $0F, $03, $07, $0C, $1C
        .byte   $E0, $F0, $F0, $F0, $E0, $60, $30, $70
        ; down
        .byte   $03, $07, $0F, $0D, $0F, $06, $03, $00
        .byte   $C0, $E0, $F0, $B0, $F0, $60, $C0, $00
        .byte   $0F, $1F, $37, $37, $07, $06, $06, $0E
        .byte   $F0, $F8, $EC, $EC, $E0, $60, $60, $70
        ; up
        .byte   $03, $07, $0F, $0F, $0F, $07, $03, $00
        .byte   $C0, $E0, $F0, $F0, $F0, $E0, $C0, $00
        .byte   $37, $3F, $1F, $07, $07, $06, $06, $0E
        .byte   $EC, $FC, $F8, $E0, $E0, $60, $60, $70
