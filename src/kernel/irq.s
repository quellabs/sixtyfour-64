; The interrupts. With the KERNAL banked out, the 6510 takes its vectors
; from the RAM at $FFFA, which are the system's own.
;
; The IRQ comes from the VIC-II's raster twice a frame: below the text
; area for the whole round, and half a frame later for the extensions'
; chain and the hooks. The 1351 gives its position modulo 64, so a mouse
; moved more than 31 steps between readings seems to move the other way;
; calling the chain twice a frame halves the steps.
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

        .import ext_interrupt, input_frame, keyboard_scan, hooks_run
        .export nmi_ignore, reset

STATUS_B   = %00010000          ; the B bit of the status a BRK pushes
FRAME_LINE = 251                ; the first line below the text area
MOUSE_LINE = 95                 ; half a PAL frame (312 lines) later

        .segment "BSS"

phase:  .res 1                  ; 0 at FRAME_LINE, 1 at MOUSE_LINE
booting: .res 1                 ; 1 until boot_end
nmi_keys: .res 1                ; the keyboard's row with RUN/STOP
brk_at: .res 2                  ; where the BRK was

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
        sta     booting
        lda     #%01111111
        sta     CIA1_ICR
        sta     CIA2_ICR
        lda     CIA1_ICR                ; reading clears what was pending
        lda     CIA2_ICR
        lda     #0
        sta     VIC_IRQ_ENABLE
        lda     #%00001111
        sta     VIC_IRQ
        rts

; ------------------------------------------------------------------------
; Keeps the boot loader's raster interrupt going, the others off: each
; frame the IRQ only calls the splash (BOOT_FRAME), until irq_off.
; ------------------------------------------------------------------------
irq_boot:
        sei
        lda     #%01111111
        sta     CIA1_ICR
        sta     CIA2_ICR
        lda     CIA1_ICR                ; reading clears what was pending
        lda     CIA2_ICR
        lda     #1
        sta     booting
        cli
        rts

; ------------------------------------------------------------------------
; Turns the raster interrupt on, the others off.
; ------------------------------------------------------------------------
irq_init:
        jsr     irq_off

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
; The IRQ. At FRAME_LINE: the chain first, while port 1's paddle lines
; are still picked for the 1351, then keyboard, buttons and hooks. At
; MOUSE_LINE: chain and hooks. Each sets the other's line. The chain and
; hooks get the round in A: 0 for the frame's, 1 for the half-way one.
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
        jmp     brk_found

@raster:
        lda     #%00000001
        sta     VIC_IRQ                 ; acknowledge the raster interrupt
        lda     booting
        beq     @system
        jsr     BOOT_FRAME
        jmp     @done

@system:
        lda     phase
        beq     @frame

        ; Half way.
        lda     #0
        sta     phase
        lda     #FRAME_LINE
        sta     VIC_RASTER
        lda     #1
        jsr     ext_interrupt
        lda     #1
        jsr     hooks_run
        jmp     @done

@frame:
        lda     #1
        sta     phase
        lda     #MOUSE_LINE
        sta     VIC_RASTER
        lda     #0
        jsr     ext_interrupt
        jsr     keyboard_scan
        jsr     input_frame
        lda     #0
        jsr     hooks_run

        inc     ticks
        bne     @done
        inc     ticks+1
@done:
        pla
        tay
        pla
        tax
        pla
        rti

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
        sta     nmi_keys
        pla
        sta     CIA1_PRA
        lda     nmi_keys
        bmi     @ignored                ; bit 7 set: RUN/STOP not held
        pla
        jmp     MAIN_NMI
@ignored:
        pla
nmi_ignore:
        rti

; ------------------------------------------------------------------------
; A BRK: the stack is started again and MAIN_BRK gets where the BRK was
; (the address pushed is the one after its second byte). Until a main
; program is there, error.s's system_crash stops the machine.
; ------------------------------------------------------------------------
brk_found:
        tsx
        lda     $0105,x
        sec
        sbc     #2
        sta     brk_at
        lda     $0106,x
        sbc     #0
        sta     brk_at + 1
        ldx     #$FF
        txs
        lda     brk_at
        ldx     brk_at + 1
        jmp     MAIN_BRK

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
        .word   irq
