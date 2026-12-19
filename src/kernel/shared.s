; Variables programs share with the system (docs/plan.md, "Widgets"): a
; widget or application that draws its own views fills the draw buffer
; and reads where the mouse is in its view, as the system's controls do.
; Like the zero page (zp.s), they sit at fixed addresses, the first of
; the variables at $C440, as sdk/sixtyfour.inc gives them.

SCREEN_COLUMNS  = 40            ; draw.s's

        .export buf_code, buf_color, buf_at, rel_x, rel_y, cursor_on

        .segment "SHARED"

buf_code:   .res SCREEN_COLUMNS ; the draw buffer: screen codes,
buf_color:  .res SCREEN_COLUMNS ; and their colours
buf_at:     .res 1              ; where buf_fill and buf_text write next
rel_x:      .res 1              ; mouse_rel's: the mouse in self
rel_y:      .res 1
cursor_on:  .res 1              ; 1 while the blinking cursor is shown

        .assert buf_code = $C440 && buf_color = $C468, error, "the draw buffer moved"
        .assert buf_at = $C490 && rel_x = $C491 && rel_y = $C492, error, "buf_at moved"
        .assert cursor_on = $C493, error, "cursor_on moved"
