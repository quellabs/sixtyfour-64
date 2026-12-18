; Menus (docs/plan.md, "The menu bar, Lisa and Mac style"), as data:
;
;   a menu list: the number of menus, then a pointer to each menu;
;   a menu:      its title (text ended by 0), the number of items, the items;
;   an item:     its command (0 for a separator line), the letter of its
;                C= shortcut (lower case) or 0, and its text.
;
; The system menu (menu.s) always comes first on the bar, before the active
; window's list.

MENU_TITLE      = 0             ; 2: the title
MENU_COUNT      = 2             ; 1: how many items
MENU_ITEMS      = 3             ; the items

ITEM_COMMAND    = 0             ; 1: the command, or 0 for a separator
ITEM_KEY        = 1             ; 1: the shortcut's letter, or 0
ITEM_TEXT       = 2             ; 2: the text
ITEM_SIZE       = 4

MENUS_MAX       = 6             ; on the bar, the system menu included
ITEMS_MAX       = 12            ; in a menu

; An item.
.macro ITEM command, key, text
        .byte   command, key
        .word   text
.endmacro

; A separator line.
.macro SEPARATOR
        .byte   0, 0
        .word   0
.endmacro
