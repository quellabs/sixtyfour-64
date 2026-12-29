; The applications running (src/desk/app.s, timer.s; libraries/segments.s).

APPS_MAX        = 6             ; at once
OWNER_FIRST_APP = 16            ; an application's owner: this, plus its slot

; Why app_stop ends an application.
STOP_FAULT      = 0             ; as on a BRK: the error page, with where it was
STOP_NO_ROOM    = 1
STOP_NO_FILE    = 2             ; its file could not be read

; An owner is made with ORA and its slot taken back with AND.
.if OWNER_FIRST_APP <> 16 || APPS_MAX > 16
        .error "owners need OWNER_FIRST_APP = 16 and APPS_MAX <= 16"
.endif
