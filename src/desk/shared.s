; Variables applications share with the desktop: an application that
; draws its own views fills the draw buffer and reads the mouse in its
; view. They sit at fixed addresses in the main program's room, after the
; class tables, as sdk/sixtyfour.inc gives them.

        .include "tag.inc"
        .include "settings.inc"

SCREEN_COLUMNS  = 40            ; draw.s's

        .export buf_code, buf_color, buf_at, rel_x, rel_y, cursor_on
        .export desk_pattern, desk_color, desk_border, clip_type, doc_name

buf_code        = MAIN_ROOM + $01C0     ; the draw buffer: screen codes,
buf_color       = buf_code + SCREEN_COLUMNS ; and their colours
buf_at          = buf_color + SCREEN_COLUMNS ; where buf_fill and buf_text write next
rel_x           = buf_at + 1            ; mouse_rel's: the mouse in self
rel_y           = buf_at + 2
cursor_on       = buf_at + 3            ; 1 while the blinking cursor is shown
desk_pattern    = buf_at + 4            ; SET_DESKTOP's record (settings.s): the shape
desk_color      = desk_pattern + SD_COLOR  ; of the desktop's character, its colour
desk_border     = desk_pattern + SD_BORDER ; and the border's
clip_type       = desk_border + 1       ; what the clipboard has (clip.s): CLIP_
doc_name        = clip_type + 1         ; 17: a document's name (sdk/document.inc)

        .assert buf_code = $06C0 && buf_color = $06E8, error, "the draw buffer moved"
        .assert buf_at = $0710 && rel_x = $0711 && rel_y = $0712, error, "buf_at moved"
        .assert cursor_on = $0713, error, "cursor_on moved"
        .assert desk_pattern = $0714 && desk_color = $071C && desk_border = $071D, error, "desk_pattern moved"
        .assert clip_type = $071E, error, "clip_type moved"
        .assert doc_name = $071F, error, "doc_name moved"
