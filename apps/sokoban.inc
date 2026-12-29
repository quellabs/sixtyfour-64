; Sokoban's shapes (sokoban.s): set pixels have the cell's colour, the
; others are the paper, black. The characters are SHAPE_FIRST on, all of
; them reversed ones the menu bar does not need.

SHAPE_FIRST     = 161
SHAPES          = 30

shapes:
        ; floor, from character 161 on
        .byte   $00, $00, $00, $00, $00, $00, $00, $01
        ; brick, from character 162 on
        .byte   $FE, $FE, $FE, $00, $EF, $EF, $EF, $00
        ; crate, from character 163 on
        .byte   $7F, $FF, $C0, $DE, $DC, $D9, $D3, $C7
        .byte   $FE, $FF, $03, $7B, $F3, $E7, $CF, $9B
        .byte   $CF, $DE, $DC, $D9, $C1, $C0, $FF, $7F
        .byte   $33, $63, $CB, $9B, $3B, $03, $FF, $FE
        ; home, from character 167 on
        .byte   $7F, $FF, $FF, $E0, $EF, $EF, $EF, $EF
        .byte   $FE, $FF, $FF, $07, $F7, $E7, $CF, $97
        .byte   $E9, $EC, $EE, $EF, $E0, $FF, $FF, $7F
        .byte   $37, $77, $F7, $F7, $07, $FF, $FF, $FE
        ; goal, from character 171 on
        .byte   $00, $00, $00, $00, $01, $03, $06, $0C
        .byte   $00, $00, $00, $00, $80, $C0, $60, $30
        .byte   $0C, $06, $03, $01, $00, $00, $00, $00
        .byte   $30, $60, $C0, $80, $00, $00, $00, $00
        ; right, from character 175 on
        .byte   $03, $07, $0F, $07, $07, $07, $03, $00
        .byte   $C0, $E0, $F0, $60, $F0, $E0, $C0, $00
        .byte   $07, $0F, $0F, $0F, $07, $06, $0C, $0E
        .byte   $C0, $F0, $F8, $F0, $C0, $E0, $30, $38
        ; left, from character 179 on
        .byte   $03, $07, $0F, $06, $0F, $07, $03, $00
        .byte   $C0, $E0, $F0, $E0, $E0, $E0, $C0, $00
        .byte   $03, $0F, $1F, $0F, $03, $07, $0C, $1C
        .byte   $E0, $F0, $F0, $F0, $E0, $60, $30, $70
        ; down, from character 183 on
        .byte   $03, $07, $0F, $0D, $0F, $06, $03, $00
        .byte   $C0, $E0, $F0, $B0, $F0, $60, $C0, $00
        .byte   $0F, $1F, $37, $37, $07, $06, $06, $0E
        .byte   $F0, $F8, $EC, $EC, $E0, $60, $60, $70
        ; up, from character 187 on
        .byte   $03, $07, $0F, $0F, $0F, $07, $03, $00
        .byte   $C0, $E0, $F0, $F0, $F0, $E0, $C0, $00
        .byte   $37, $3F, $1F, $07, $07, $06, $06, $0E
        .byte   $EC, $FC, $F8, $E0, $E0, $60, $60, $70

; A tile's characters: the top two, the bottom two.

tile_chars:
        .byte   32, 32, 32, 32          ; outside
        .byte   161, 161, 161, 161      ; floor
        .byte   162, 162, 162, 162      ; wall
        .byte   163, 164, 165, 166      ; crate
        .byte   167, 168, 169, 170      ; home
        .byte   171, 172, 173, 174      ; goal
        .byte   175, 176, 177, 178      ; right
        .byte   179, 180, 181, 182      ; left
        .byte   183, 184, 185, 186      ; down
        .byte   187, 188, 189, 190      ; up
