; What nmi_asked (io.s) holds until MAIN_NMI is called, else 0.

NMI_KEYS        = $01           ; RUN/STOP+RESTORE pressed
NMI_LATER       = $80           ; MAIN_NMI put it off (nmi_later)
