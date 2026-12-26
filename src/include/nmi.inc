; What nmi_asked (io.s) holds until MAIN_NMI is called, else 0.

; nmi_again takes it out with two shifts, whose last carry says which: set
; for the keys. Should the keys come between the two, the carry is still
; theirs, and what is left asks for one call more.

NMI_KEYS        = 3             ; RUN/STOP+RESTORE pressed
NMI_LATER       = 1             ; MAIN_NMI put it off (nmi_later)
