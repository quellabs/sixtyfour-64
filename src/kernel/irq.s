; The interrupts. With the KERNAL banked out, the 6510 takes its vectors
; from the RAM at $FFFA, which are the system's own.
;
; The IRQ comes from the VIC-II's raster twice a frame: below the text
; area for the frame's round, and half a frame later for the routines of
; both rounds (frame.s). The 1351 gives its position modulo 64, so a mouse
; moved more than 31 steps between readings seems to move the other way;
; reading it twice a frame halves the steps.
;
; The NMI (RESTORE) goes to MAIN_NMI with RUN/STOP held, else is ignored.
; A BRK (code run where there is none: zeroed memory is BRKs) comes
; through the IRQ's vector, told apart by the pushed B bit, and goes to
; MAIN_BRK. Both handlers clear decimal mode first: the 6510 keeps it on
; in an interrupt, and rti brings back the caller's.

        .include "boot.inc"
        .include "hw.inc"
        .include "tag.inc"

        .export irq_init, irq_off, irq_boot
        .importzp ticks
        .import brk_at

        .import input_frame, keyboard_scan
        .import frame_hook, hooks_run, hook_count, hooks_kept
        .export nmi_ignore, reset

STATUS_B   = %00010000          ; the B bit of the status a BRK pushes
FRAME_LINE = 251                ; the first line below the text area
IRQ_VECTOR = $FFFE
MOUSE_LINE = 95                 ; half a PAL frame (312 lines) later

        .segment "RODATA"

; The next round's line, by the round.
next_line: .byte MOUSE_LINE, FRAME_LINE

        .segment "BOOT"                 ; only at start

; ------------------------------------------------------------------------
; Turns every source of interrupts off: the CIAs' (the KERNAL's 60 Hz
; timer among them) and the VIC-II's. The KERNAL's serial routines CLI
; while the extensions load, so there must be none to take; its serial
; timing reads the CIA's flags, which are set all the same.
; ------------------------------------------------------------------------
irq_off:
        sei
        lda     #0
        sta     VIC_IRQ_ENABLE
        ldx     #%00001111
        stx     VIC_IRQ
        ; fall through

; ------------------------------------------------------------------------
; Turns the CIAs' interrupts off, with interrupts off.
; ------------------------------------------------------------------------
cias_off:
        lda     #%01111111
        sta     CIA1_ICR
        sta     CIA2_ICR
        lda     CIA1_ICR                ; reading clears what was pending
        lda     CIA2_ICR
        rts

; ------------------------------------------------------------------------
; Keeps the boot loader's raster interrupt going, the others off: each
; frame the IRQ only calls the splash (BOOT_FRAME), until irq_off.
; ------------------------------------------------------------------------
irq_boot:
        sei
        jsr     cias_off
        lda     #<start_irq
        ldx     #>start_irq
        jsr     set_irq
        cli
        rts

set_irq:
        sta     IRQ_VECTOR
        stx     IRQ_VECTOR + 1
        rts

; ------------------------------------------------------------------------
; The IRQ of the start: the splash alone; a BRK as ever.
; ------------------------------------------------------------------------
start_irq:
        pha
        txa
        pha
        tya
        pha
        cld
        tsx
        lda     $0104,x
        and     #STATUS_B
        beq     @frame
        jmp     brk_at
@frame:
        lda     #%00000001
        sta     VIC_IRQ                 ; acknowledge the raster interrupt
        jsr     BOOT_FRAME
        jmp     irq_done

; ------------------------------------------------------------------------
; Turns the raster interrupt on, the others off, with the kernel's own
; round put after the extensions' (started before): these stay.
; ------------------------------------------------------------------------
irq_init:
        jsr     irq_off
        lda     #<input_round
        ldx     #>input_round
        ldy     #HOOK_FRAME
        jsr     frame_hook
        lda     hook_count
        sta     hooks_kept
        lda     #<irq
        ldx     #>irq
        jsr     set_irq

        lda     #FRAME_LINE
        sta     VIC_RASTER
        lda     VIC_CTRL1
        and     #%01111111              ; bit 8 of the line
        sta     VIC_CTRL1
        lda     #%00000001
        sta     VIC_IRQ_ENABLE
        sta     VIC_IRQ

        lda     #0
        sta     ticks
        sta     ticks+1
        sta     phase
        cli
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; The IRQ, at FRAME_LINE and MOUSE_LINE in turn, each setting the other's
; line: calls the routines of its round (frame.s), 0 the frame's and 1 the
; half-way one. The extensions' come first, while port 1's paddle lines
; are still picked for the 1351, then the kernel's input_round, then the
; hooks of programs.
; ------------------------------------------------------------------------
irq:
        pha
        txa
        pha
        tya
        pha
        cld

        ; A BRK: the status the 6510 pushed, under A, X and Y, has B set.
        tsx
        lda     $0104,x
        and     #STATUS_B
        beq     @raster
        jmp     brk_at                  ; MAIN_BRK gets where it was; until a
                                        ; main program is there, system_crash
@raster:
        asl     VIC_IRQ                 ; acknowledge the raster interrupt: the
                                        ; 6510 first writes back what it read
this_round:
phase       = this_round + 1            ; 0 at FRAME_LINE, 1 at MOUSE_LINE
        ldx     #0                      ; phase, written below
        lda     next_line,x
        sta     VIC_RASTER
        txa
        eor     #1
        sta     phase
        txa
        jsr     hooks_run
        lda     phase
        beq     irq_done                ; the half-way round's end
        inc     ticks                   ; the frame's round
        bne     irq_done
        inc     ticks+1
irq_done:
        pla
        tay
        pla
        tax
        pla
        rti

; ------------------------------------------------------------------------
; The kernel's own work in the frame's round: the keyboard and the
; devices' buttons.
; ------------------------------------------------------------------------
input_round:
        jsr     keyboard_scan
        jmp     input_frame

; ------------------------------------------------------------------------
; The NMI (RESTORE): with RUN/STOP held (row 7, column 7), on to
; MAIN_NMI; otherwise ignored. The keyboard's row is put back, as the IRQ
; may have been scanning it.
; ------------------------------------------------------------------------
nmi:
        cld
        pha
        lda     CIA1_PRA
        pha
        lda     #%01111111
        sta     CIA1_PRA
        lda     CIA1_PRB
        asl     a                       ; bit 7 to C, set: RUN/STOP not held
        pla
        sta     CIA1_PRA
        pla
        bcs     nmi_ignore
        jmp     MAIN_NMI
nmi_ignore:
        rti

; ------------------------------------------------------------------------
; Reset: the reset line banks the ROMs in by itself, so this only runs on
; a jump through $FFFC. Banks them in and starts the C64 again.
; ------------------------------------------------------------------------
reset:
        sei
        lda     #$37
        sta     CPU_PORT
        jmp     ($FFFC)                 ; now the KERNAL ROM's vector

        .segment "VECTORS"
        .word   nmi
        .word   reset
irq_vector:
        .word   irq
        .assert irq_vector = IRQ_VECTOR, error, "the vectors moved"
