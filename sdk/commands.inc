; Commands (docs/plan.md, "What stays from Turbo Vision"): 8-bit numbers,
; Turbo Vision's own where it has one. Each can be enabled or disabled in
; the command set (program.s).

CM_VALID        = 0             ; asked of valid when a view is made
CM_QUIT         = 1
CM_ERROR        = 2
CM_MENU         = 3
CM_CLOSE        = 4
CM_ZOOM         = 5
CM_RESIZE       = 6
CM_NEXT         = 7             ; the next window
CM_PREV         = 8
CM_HELP         = 9
CM_OK           = 10            ; dialogs
CM_CANCEL       = 11
CM_YES          = 12
CM_NO           = 13
CM_DEFAULT      = 14
CM_ABOUT        = 20            ; the system menu's About
CM_APP_QUIT     = 21            ; info: an application's owner, to be quit
CM_APP_ENDED    = 22            ; info: an owner whose window closed
CM_APP_OPEN     = 23            ; broadcast: info an owner, then app_open's argument
CM_CUT          = 24            ; the Edit menu's, for the view with the focus:
CM_COPY         = 25            ; it enables those that would do something
CM_PASTE        = 26
CM_APP_FIRST    = 30            ; 30 to 35: bring a running application
                                ; forward (the system menu's list)

; Broadcasts.
CM_RECEIVED_FOCUS       = 50
CM_RELEASED_FOCUS       = 51
CM_COMMAND_SET_CHANGED  = 52
CM_SELECT_WINDOW_NUM    = 55    ; info: the number; that window comes forward
CM_IO_DONE              = 56    ; info: the request done (request.inc)
CM_SCROLLBAR_CHANGED    = 53    ; info: the scroll bar (widget SCROLLBAR)
CM_LIST_ITEM_SELECTED   = 54    ; info: the list box (widget LISTBOX)
CM_LIST_ITEM_FOCUSED    = 57    ; info: the list box
CM_TIMER                = 58    ; info: the frames since the last (timer_set)

; The first command free for applications.
CM_USER         = 100
