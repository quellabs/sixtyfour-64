; Full-screen applications (docs/plan.md, "Full-screen applications"): one
; application at a time may have the screen but the menu bar, and make its
; own shapes for the characters the bar does not need.
;
; Its window covers the others, which stay as they are, and drawing leaves
; covered cells alone. While it has the screen (full_owner) the bar has
; only Quit (menu.s), no dialog opens (dialog.s), no other window comes
; forward (desktop.s), no application is started (app.s) and the others'
; timers stop (timer.s).
;
; However it ends, full_end puts the desktop's characters and colours back
; before anything is drawn: screen_take kept the characters in the RAM under
; the I/O chips, so neither a disk nor room in the heap is needed.

        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "view.inc"
        .include "overlay.inc"

        .export screen_take, full_end, full_owner

        .importzp r0, r1
        .import nmi_hold, nmi_free, sprite_give
        .import open_window, app_quit, look_set
        .import enable_all_commands
        .import overlay                 ; overlay.s

KEPT_CHARS      = $D000         ; 1 KB of the RAM under the I/O chips

        .segment "DATA"

full_owner: .byte 0             ; the application that has the screen, or 0

        .segment "BSS"

        OVERLAY OV_FULL
        OV      window, 2               ; screen_take's
        OV      owner, 1
        OVERLAY_END OV_END

        .segment "CODE"

; ------------------------------------------------------------------------
; Gives an application the whole screen but the menu bar (jump table), in
; place of open_window: its window (FULL_WINDOW) in front. The screen is
; blank then, so that it can change the characters before its views are
; drawn. When another has it the application ends: init has only to
; return.
;
; @param A  the window, low byte (X high byte)
; @param Y  its application's owner, as init got it
; @return C  set when the screen could not be had
; ------------------------------------------------------------------------
screen_take:
        sta     window
        stx     window + 1
        sty     owner
        lda     full_owner
        bne     @not                    ; one has it
        lda     #>CHARSET
        ldx     #>KEPT_CHARS
        ldy     #0
        jsr     chars_copy              ; before full_owner: from then on
        lda     owner                   ; full_end puts them back
        sta     full_owner
        jsr     blank
        lda     window
        ldx     window + 1
        ldy     owner
        jsr     open_window
        jsr     enable_all_commands     ; Quit, if the window before had it off
        clc
        rts

@not:
        ldy     owner
        jsr     app_quit
        sec
        rts

; ------------------------------------------------------------------------
; Takes the screen back from an application that ends, if it had it: the
; characters, the desktop's pattern, the border, the paper and the
; pointer's colour as they were, its sprites given back. Changes A, X, Y, r0 and r1.
;
; @param A  the application's owner
; ------------------------------------------------------------------------
full_end:
        cmp     full_owner
        bne     @done                   ; never 0: an owner
        jsr     blank
        jsr     chars_back
        jsr     look_set                ; for the border
        lda     #COLOR_BLUE
        sta     VIC_PAPER
        lda     #COLOR_WHITE
        sta     VIC_SPR0_COLOR          ; the pointer's
        lda     #0                      ; the sprites as at the start
        sta     VIC_SPR_TALL
        sta     VIC_SPR_WIDE
        sta     VIC_SPR_MULTI
        sta     VIC_SPR_BEHIND
        ldx     #7                      ; all but the pointer's, 0
@sprite:
        txa
        pha
        jsr     sprite_give
        pla
        tax
        dex
        bne     @sprite
        stx     full_owner
@done:
        rts

; ------------------------------------------------------------------------
; Puts the desktop's characters back, and reversed in the upper half.
; ------------------------------------------------------------------------
chars_back:
        lda     #>KEPT_CHARS
        ldx     #>CHARSET
        ldy     #0
        jsr     chars_copy
        lda     #>KEPT_CHARS
        ldx     #>(CHARSET + 8 * REVERSED)
        ldy     #$FF
        ; fall through

; ------------------------------------------------------------------------
; Copies half a character set, to or from the RAM under the I/O chips. An
; interrupt needs the chips, so they are out for a byte at a time (some 30
; cycles), with interrupts off; the caller's may be off already and stay
; so, as a hook of the application's may be what broke. sei does not stop
; the NMI, whose handler would take that RAM for the CIAs: it is held off
; for the whole copy, some 40 ms. Changes A, X, Y, r0 and r1.
;
; @param A  the page it is at
; @param X  the page it goes to
; @param Y  0, or $FF to reverse each character
; ------------------------------------------------------------------------
chars_copy:
        sta     r0 + 1
        stx     r1 + 1
        sty     @flip + 1
        jsr     nmi_hold
        ldy     #<CHARSET
        sty     r0
        sty     r1
        ldx     #>(8 * REVERSED)        ; its pages
@byte:
        php
        sei
        dec     CPU_PORT                ; BANK_IO to BANK_RAM
        lda     (r0),y
@flip:
        eor     #0                      ; written above
        sta     (r1),y
        inc     CPU_PORT
        plp
        iny
        bne     @byte
        inc     r0 + 1
        inc     r1 + 1
        dex
        bne     @byte
        jmp     nmi_free

        .assert <CHARSET = 0 && <KEPT_CHARS = 0, error, "whole pages are copied"

; ------------------------------------------------------------------------
; Blanks the screen under the menu bar, so that no cell shows a character
; whose shape changes. What is there must be drawn again.
; ------------------------------------------------------------------------
blank:
        ldx     #240
        lda     #' '
@cell:
        .repeat 4, n
        sta     SCREEN + 40 + 240 * n - 1,x
        .endrepeat
        dex
        bne     @cell
        rts
