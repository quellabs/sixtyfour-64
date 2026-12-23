; The desktop's settings (sdk/settings.inc): how fast a double click is,
; the desktop's pattern and its colour, the screen's border. Read from the
; boot loader's settings while the system starts, and from a program's
; buffer when it has changed them (settings_use).

        .include "hw.inc"
        .include "settings.inc"

        .export settings_use, settings_read, settings_boot, border_set
        .export double_time

        .importzp r0, r1
        .import background, draw_view_of
        .import desk_pattern, desk_border ; shared.s

        .segment "DATA"

double_time:    .byte DEFAULT_DOUBLE
        .assert SD_PATTERN = 0 && SD_COLOR = 1 && SD_BORDER = 2 && SD_SIZE = 3, error, "shared.s has SET_DESKTOP's record"
        .assert SP_SIZE = 1, error, "SET_POINTER has more to take"

        .segment "RODATA"

default_look:   .byte DEFAULT_PATTERN, DEFAULT_COLOR, DEFAULT_BORDER

        .segment "CODE"

; ------------------------------------------------------------------------
; Takes the settings the system starts with: settings_read, over the
; defaults.
; ------------------------------------------------------------------------
settings_boot:
        ldy     #SD_SIZE - 1
@byte:
        pha
        lda     default_look,y
        sta     desk_pattern,y
        pla
        dey
        bpl     @byte
        bmi     settings_read           ; always

; ------------------------------------------------------------------------
; Uses settings from now on (jump table): the pointer's and the desktop's
; records; those that are missing or too short leave things as they are.
; Keeps self; changes target, r0 and r1.
;
; @param A  the settings as REC_READ gives them, low byte (X high byte)
; ------------------------------------------------------------------------
settings_use:
        jsr     settings_read
        lda     #<background
        ldx     #>background
        jsr     draw_view_of
        ; fall through

; ------------------------------------------------------------------------
; Gives the border its colour.
; ------------------------------------------------------------------------
border_set:
        lda     desk_border
        sta     VIC_BORDER
        rts

; ------------------------------------------------------------------------
; Takes the records into the variables: settings_use without showing it.
; ------------------------------------------------------------------------
settings_read:
        sta     r0
        stx     r0 + 1
        ldy     #3                      ; past the magic and the kind
@record:
        lda     (r0),y
        beq     @done                   ; the end
        tax                             ; its tag
        iny
        lda     (r0),y
        iny
        sta     r1                      ; its length
        sty     r1 + 1                  ; where its data is
        cpx     #SET_POINTER
        bne     @desktop
        cmp     #SP_SIZE
        bcc     @next
        lda     (r0),y
        sta     double_time
@desktop:
        cpx     #SET_DESKTOP
        bne     @next
        cmp     #SD_SIZE
        bcc     @next
        ldx     #0
@byte:
        lda     (r0),y
        sta     desk_pattern,x
        iny
        inx
        cpx     #SD_SIZE
        bne     @byte
@next:
        lda     r1 + 1
        clc
        adc     r1
        tay
        bne     @record                 ; always
@done:
        rts
