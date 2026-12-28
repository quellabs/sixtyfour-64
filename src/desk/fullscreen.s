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
; before anything is drawn: with FONT, kept in memory meanwhile, so that
; no disk is needed.

        .include "hw.inc"
        .include "event.inc"
        .include "view.inc"
        .include "overlay.inc"

        .export screen_take, full_end, full_owner, font_take, font_build

        .importzp self
        .import lib_use, lib_release, sprite_give
        .import open_window, app_quit, error_box, pointer_set, look_set
        .import enable_all_commands
        .import arrow_again             ; app.s
        .import overlay                 ; overlay.s

        .segment "DATA"

full_owner: .byte 0             ; the application that has the screen, or 0
font_call:  jmp     $0000       ; FONT's entry, once font_take took it
font_name:  .byte "FONT", 0

        .segment "RODATA"

no_font:    .byte "The screen cannot be used:", KEY_RETURN
            .byte "FONT could not be read.", 0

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
; drawn. When it fails it says why and the application ends: init has
; only to return.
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
        lda     #POINTER_BUSY
        jsr     pointer_set
        jsr     font_take
        jsr     arrow_again             ; keeps C
        bcs     @no_font

        lda     owner
        sta     full_owner
        jsr     blank
        lda     window
        ldx     window + 1
        ldy     owner
        jsr     open_window
        jsr     enable_all_commands     ; Quit, if the window before had it off
        clc
        rts

@no_font:
        lda     #<no_font
        ldx     #>no_font
        jsr     error_box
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
        jsr     font_build
        jsr     look_set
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
; Takes the library FONT into use, for font_build.
;
; @return C  set when it could not be read
; ------------------------------------------------------------------------
font_take:
        lda     #<font_name
        ldx     #>font_name
        jsr     lib_use
        bcs     @done
        sta     font_call + 1
        stx     font_call + 2
@done:
        rts

; ------------------------------------------------------------------------
; Builds the desktop's characters with FONT, if font_take got it, and
; gives it back. The pattern's is look_set's.
; ------------------------------------------------------------------------
font_build:
        lda     font_call + 2
        beq     @done
        jsr     font_call
        lda     #<font_name
        ldx     #>font_name
        jmp     lib_release
@done:
        rts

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
