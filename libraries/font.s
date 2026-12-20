; The FONT library: builds the desktop's character set at $C800
; (docs/plan.md, "Step 1"), over the kernel's (video.s's video_font).
; The font is the desktop's, not the kernel's (step 10g); and a library,
; so that its code and shapes, used once when the desktop starts, are
; given back after: DESKTOP takes it in its boot, calls its one entry in
; desk_start and releases it, and its memory is purgeable from then on.
;
; Letters, digits and punctuation come from the character ROM's second
; set, mapped to their ASCII codes; the frame lines, scroll bar parts,
; marks and the few ASCII characters PETSCII lacks are drawn here. The
; upper half is the lower half reversed, which is how a cell is reversed
; in text mode (docs/plan.md, "Colours").

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "charset.inc"

NO_ICON = 1                             ; none on the splash screen

        .segment "TAG"

        LIBRARY 1, entries, "FONT"

        .segment "CODE"

; The one entry: FONT_BUILD (0).
entries:
        jmp     charset_build

NONE = $FF                      ; no shape in the ROM: drawn below, or blank

        .segment "RODATA"

; The ROM screen code for each ASCII code from 0 to 127.
rom_code:
        .repeat 32
        .byte   NONE            ; 0-31: our own shapes
        .endrepeat
        .repeat 32, i
        .byte   32 + i          ; space to "?": the same in both
        .endrepeat
        .byte   0               ; @
        .repeat 26, i
        .byte   65 + i          ; A-Z: the second set's capitals
        .endrepeat
        .byte   27, NONE, 29, NONE, NONE   ; [ \ ] ^ _
        .byte   NONE            ; `
        .repeat 26, i
        .byte   1 + i           ; a-z: the second set's small letters
        .endrepeat
        .byte   NONE, NONE, NONE, NONE, NONE   ; { | } ~ and 127

; Our own shapes: an ASCII code, then 8 rows, the top first and the left
; pixel in bit 7. Lines are 2 pixels wide, as the ROM's.
own_shapes:
        .byte   CH_HLINE,        $00,$00,$00,$FF,$FF,$00,$00,$00
        .byte   CH_VLINE,        $18,$18,$18,$18,$18,$18,$18,$18
        .byte   CH_TOPLEFT,      $00,$00,$00,$1F,$1F,$18,$18,$18
        .byte   CH_TOPRIGHT,     $00,$00,$00,$F8,$F8,$18,$18,$18
        .byte   CH_BOTTOMLEFT,   $18,$18,$18,$1F,$1F,$00,$00,$00
        .byte   CH_BOTTOMRIGHT,  $18,$18,$18,$F8,$F8,$00,$00,$00
        .byte   CH_TEELEFT,      $18,$18,$18,$1F,$1F,$18,$18,$18
        .byte   CH_TEERIGHT,     $18,$18,$18,$F8,$F8,$18,$18,$18
        .byte   CH_DHLINE,       $00,$00,$FF,$00,$00,$FF,$00,$00
        .byte   CH_DVLINE,       $24,$24,$24,$24,$24,$24,$24,$24
        .byte   CH_DTOPLEFT,     $00,$00,$3F,$20,$20,$27,$24,$24
        .byte   CH_DTOPRIGHT,    $00,$00,$FC,$04,$04,$E4,$24,$24
        .byte   CH_DBOTTOMLEFT,  $24,$24,$27,$20,$20,$3F,$00,$00
        .byte   CH_DBOTTOMRIGHT, $24,$24,$E4,$04,$04,$FC,$00,$00
        .byte   CH_ARROWUP,      $00,$00,$18,$3C,$7E,$FF,$00,$00
        .byte   CH_ARROWDOWN,    $00,$00,$FF,$7E,$3C,$18,$00,$00
        .byte   CH_ARROWLEFT,    $00,$06,$1E,$7E,$7E,$1E,$06,$00
        .byte   CH_ARROWRIGHT,   $00,$60,$78,$7E,$7E,$78,$60,$00
        .byte   CH_TRACK,        $22,$88,$22,$88,$22,$88,$22,$88
        .byte   CH_THUMB,        $00,$7E,$7E,$7E,$7E,$7E,$7E,$00
        .byte   CH_CHECK,        $00,$01,$03,$06,$8C,$D8,$70,$20
        .byte   CH_BULLET,       $00,$00,$18,$3C,$3C,$18,$00,$00
        .byte   CH_SYSTEM,       $00,$7E,$00,$7E,$00,$7E,$00,$00
        .byte   CH_CLOSE,        $00,$00,$3C,$3C,$3C,$3C,$00,$00
        .byte   CH_ZOOM,         $18,$3C,$7E,$18,$18,$18,$18,$00
        .byte   CH_UNZOOM,       $18,$3C,$7E,$18,$18,$7E,$3C,$18
        .byte   CH_DESKTOP,      $88,$00,$22,$00,$88,$00,$22,$00
        .byte   CH_DRIVE_TL,     $FF,$9F,$9F,$9F,$9F,$80,$80,$BF   ; a floppy
        .byte   CH_DRIVE_TR,     $FC,$CA,$C9,$C9,$F9,$01,$01,$FD
        .byte   CH_DRIVE_BL,     $A0,$A0,$A0,$A0,$A0,$A0,$FF,$00
        .byte   CH_CBM,          $38,$6F,$CE,$C0,$CE,$6F,$38,$00
        .byte   '\',             $00,$60,$30,$18,$0C,$06,$00,$00
        .byte   '^',             $00,$18,$3C,$66,$00,$00,$00,$00
        .byte   '_',             $00,$00,$00,$00,$00,$00,$00,$FF
        .byte   '`',             $00,$30,$18,$0C,$00,$00,$00,$00
        .byte   '{',             $0E,$18,$18,$70,$18,$18,$0E,$00
        .byte   '|',             $18,$18,$18,$18,$18,$18,$18,$00
        .byte   '}',             $70,$18,$18,$0E,$18,$18,$70,$00
        .byte   '~',             $00,$00,$3B,$6E,$00,$00,$00,$00
        .byte   CH_DRIVE_BR,     $05,$05,$05,$05,$05,$05,$FF,$00
        .byte   NONE

        .segment "CODE"

; ------------------------------------------------------------------------
; Builds the whole character set: the ROM's shapes, our own over them,
; then the reversed half. Reads the character ROM, so it banks the I/O
; chips out for a moment, with interrupts off.
; ------------------------------------------------------------------------
charset_build:
        php
        sei
        lda     #BANK_CHARROM
        sta     CPU_PORT
        jsr     copy_rom_shapes
        lda     #BANK_IO
        sta     CPU_PORT
        plp

        jsr     draw_own_shapes
        jmp     reverse_upper_half

; ------------------------------------------------------------------------
; Copies each ASCII code's shape from the ROM, or clears it when the ROM
; has none.
; ------------------------------------------------------------------------
copy_rom_shapes:
        lda     #<CHARSET
        sta     r1
        lda     #>CHARSET
        sta     r1+1
        ldx     #0

@char:
        ; r0 = the ROM shape: the second set plus the screen code * 8.
        lda     rom_code,x
        cmp     #NONE
        beq     @blank
        jsr     rom_shape_address

        ldy     #7
@row:
        lda     (r0),y
        sta     (r1),y
        dey
        bpl     @row
        bmi     @next

@blank:
        ldy     #7
        lda     #0
@clear:
        sta     (r1),y
        dey
        bpl     @clear

@next:
        jsr     next_shape
        inx
        bpl     @char
        rts

; ------------------------------------------------------------------------
; Points r0 at a shape in the ROM's second set.
;
; @param A  the ROM screen code, 0 to 127
; ------------------------------------------------------------------------
rom_shape_address:
        sta     r0
        lda     #0
        asl     r0
        rol     a
        asl     r0
        rol     a
        asl     r0
        rol     a
        adc     #>CHARROM_SET2
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; Moves r1 on to the next shape, 8 bytes on.
; ------------------------------------------------------------------------
next_shape:
        lda     r1
        clc
        adc     #8
        sta     r1
        bcc     @done
        inc     r1+1
@done:
        rts

; ------------------------------------------------------------------------
; Writes our own shapes over their ASCII codes, from the list.
; ------------------------------------------------------------------------
draw_own_shapes:
        lda     #<own_shapes
        sta     r0
        lda     #>own_shapes
        sta     r0+1

@shape:
        ; r1 = the shape's place in the set: CHARSET + code * 8.
        ldy     #0
        lda     (r0),y
        cmp     #NONE
        beq     @done
        sta     r1
        lda     #0
        asl     r1
        rol     a
        asl     r1
        rol     a
        asl     r1
        rol     a
        adc     #>CHARSET
        sta     r1+1

        ; Copy its 8 rows, which follow the code.
        ldy     #8
@row:
        lda     (r0),y
        dey
        sta     (r1),y
        bne     @row

        ; On to the next entry, 9 bytes on.
        lda     r0
        clc
        adc     #9
        sta     r0
        bcc     @shape
        inc     r0+1
        bne     @shape
@done:
        rts

; ------------------------------------------------------------------------
; Fills codes 128 to 255 with 0 to 127 reversed.
; ------------------------------------------------------------------------
reverse_upper_half:
        ldx     #0
@byte:
        .repeat 4, page
        lda     CHARSET + page * $100,x
        eor     #$FF
        sta     CHARSET + $400 + page * $100,x
        .endrepeat
        inx
        bne     @byte
        rts
