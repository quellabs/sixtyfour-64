; Variables applications share with the desktop (docs/plan.md, "Widgets"):
; a widget or application that draws its own views fills the draw buffer
; and reads where the mouse is in its view, as the desktop's controls do.
; Like the zero page (deskzp.s), they sit at fixed addresses: in the main
; program's room (tag.inc), after the class tables, as sdk/sixtyfour.inc
; gives them.

        .include "tag.inc"

SCREEN_COLUMNS  = 40            ; draw.s's

        .export buf_code, buf_color, buf_at, rel_x, rel_y, cursor_on

buf_code        = MAIN_ROOM + $01C0     ; the draw buffer: screen codes,
buf_color       = buf_code + SCREEN_COLUMNS ; and their colours
buf_at          = buf_color + SCREEN_COLUMNS ; where buf_fill and buf_text write next
rel_x           = buf_at + 1            ; mouse_rel's: the mouse in self
rel_y           = buf_at + 2
cursor_on       = buf_at + 3            ; 1 while the blinking cursor is shown

        .assert buf_code = $06C0 && buf_color = $06E8, error, "the draw buffer moved"
        .assert buf_at = $0710 && rel_x = $0711 && rel_y = $0712, error, "buf_at moved"
        .assert cursor_on = $0713, error, "cursor_on moved"
