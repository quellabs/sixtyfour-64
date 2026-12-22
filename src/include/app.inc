; The applications running (app.s, timer.s).

APPS_MAX        = 6             ; at once
OWNER_FIRST_APP = 16            ; an application's owner: this, plus its slot

; An owner is made with ORA and its slot taken back with AND.
.if OWNER_FIRST_APP <> 16 || APPS_MAX > 16
        .error "owners need OWNER_FIRST_APP = 16 and APPS_MAX <= 16"
.endif
