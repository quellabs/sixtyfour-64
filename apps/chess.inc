; Chess's shapes (chess.s), 16 by 16 pixels each, from which make_shapes
; makes the characters. A half is 16 rows, the outer column first; the
; right one of those that have two is stored mirrored, before the left one.
; In a row $80, a column always free, tells that the pixels that are white
; in a black piece, and drawn in one of white's, follow.
halves:
        ; the dot
        .byte   $00, $00, $00, $00, $03, $07, $0F, $0F, $0F, $0F, $07, $03
        .byte   $00, $00, $00, $00
        ; a pawn
        .byte   $00, $00, $00, $03, $07, $07, $07, $03, $0F, $03, $03, $07
        .byte   $0F, $1F, $1F, $00
        ; a knight, right
        .byte   $00, $02, $06, $0F, $1F, $3F, $3F, $3F, $3F, $3F, $1F, $0F
        .byte   $8F, $07, $1F, $1F, $00
        ; a knight, left
        .byte   $00, $02, $03, $07, $0F, $9F, $04, $3F, $7F, $79, $63, $07
        .byte   $0F, $8F, $07, $1F, $1F, $00
        ; a bishop, right
        .byte   $00, $01, $01, $03, $87, $01, $8F, $01, $0F, $0F, $07, $03
        .byte   $87, $03, $03, $0F, $3F, $3F, $00
        ; a bishop, left
        .byte   $00, $01, $01, $03, $07, $8F, $01, $8F, $03, $0F, $07, $03
        .byte   $87, $03, $03, $0F, $3F, $3F, $00
        ; a rook
        .byte   $00, $00, $1B, $1F, $1F, $8F, $07, $07, $07, $07, $07, $07
        .byte   $8F, $07, $1F, $3F, $3F, $00
        ; a queen
        .byte   $00, $01, $61, $6D, $2D, $37, $3F, $3F, $1F, $1F, $8F, $07
        .byte   $0F, $8F, $07, $1F, $1F, $00
        ; a king
        .byte   $01, $07, $01, $3D, $FF, $01, $FF, $01, $FF, $01, $FF, $01
        .byte   $BF, $01, $9F, $01, $0F, $8F, $07, $0F, $1F, $1F, $00
HALVES_SIZE     = * - halves    ; one index reaches them

; The characters they go to, clear of the menu bar's, the letters and the
; coordinates' (C_COORDS): from, and up to. And the one of a dark square's
; empty parts.
C_HATCH         = 0
C_COORDS        = 161           ; 32
run_first:  .byte 7, 24, 29, 128, 152, 157, 193, 210, 234, 246
RUNS            = * - run_first
run_end:    .byte 23, 28, 32, 151, 156, 160, 209, 233, 244, 0
