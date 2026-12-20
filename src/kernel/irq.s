; The interrupts (docs/plan.md, "Memory" and "Step 1"). With the KERNAL
; banked out, the 6510 takes its vectors from the RAM at $FFFA, which are
; the system's own.
;
; The IRQ comes from the VIC-II's raster, twice a frame: below the text
; area for the whole round (the extensions' interrupt chain, the
; keyboard, the devices' buttons, the frame hooks), and half a frame
; later for the chain and the hooks of both rounds. The 1351 gives its position modulo 64, so
; a mouse moved more than 31 steps between two readings seems to move the
; other way; calling the chain twice a frame halves the steps.
;
; The NMI comes from the RESTORE key: with RUN/STOP held, it goes to the
; main program's entry for it (MAIN_NMI: the desktop ends the active
; window's application, app.s); otherwise it is ignored.
;
; A BRK comes through the IRQ's vector too, told apart by the B bit of
; the status pushed: code run where there is none (memory that is 0 is
; BRKs) gets there. It goes to the main program's entry for it (MAIN_BRK:
; the desktop's shows the error page). Both handlers clear decimal mode
; first: the 6510 keeps it on in an interrupt, and rti brings back the
; caller's.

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
booting: .res 1                 ; 1 until boot_end: the splash's frame only
nmi_keys: .res 1                ; the NMI's: the keyboard's row with RUN/STOP
brk_at: .res 2                  ; brk_found's: where the BRK was

        .segment "BOOT"                 ; only at start

; ------------------------------------------------------------------------
; Turns every source of interrupts off: the CIAs' (the KERNAL's 60 Hz
; timer among them) and the VIC-II's. The KERNAL's serial routines turn
; interrupts on (CLI) while the extensions load, so there must be none to
; take. Its serial timing reads the CIA's flags, which are set all the same.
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
        sta     VIC_IRQ                 ; and the VIC-II's
        rts

; ------------------------------------------------------------------------
; Keeps the boot loader's raster interrupt going while the system starts,
; the others off: each frame the IRQ calls the splash (BOOT_FRAME) and
; does nothing else, until irq_off (boot_end).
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
; The IRQ. At FRAME_LINE: the interrupt chain first, while port 1's
; paddle lines are still picked for the 1351, then the keyboard, the
; devices' buttons (devices.s), then the frame hooks (frame.s). At
; MOUSE_LINE: the chain and the hooks of both rounds. Each sets the line
; of the other. The chain and the hooks get the round in A: 0 for the
; frame's, 1 for the half-way one.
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
        jsr     BOOT_FRAME              ; the splash's, while the boot goes on
        jmp     @done

@system:
        lda     phase
        beq     @frame

        ; Half way: the mouse, and the hooks of both rounds.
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
; The NMI (RESTORE): with RUN/STOP held (row 7, column 7 of the keyboard),
; on to the main program's entry for it; otherwise ignored. The keyboard's row is put back, as the
; IRQ may have been scanning it.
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
; A BRK (irq): code was run where there is none. The stack is started
; again, and the main program's entry for it gets where the BRK was (the
; address pushed is the one after its second byte); until a main program
; is there, the kernel's own (error.s's system_crash) stops the machine.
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
; Reset: the reset line banks the ROMs back in by itself, so this only
; runs on a jump through $FFFC. It banks them in and starts the C64 again.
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
