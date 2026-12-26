; The interrupts. With the KERNAL banked out, the 6510 takes its vectors
; from the RAM at $FFFA, which are the system's own.
;
; The IRQ comes from the VIC-II's raster twice a frame: below the text
; area for the frame's round, and half a frame later for the routines of
; both rounds (frame.s). The 1351 gives its position modulo 64, so a mouse
; moved more than 31 steps between readings seems to move the other way;
; reading it twice a frame halves the steps.
;
; The NMI (RESTORE) with RUN/STOP held has the next interrupt go to
; MAIN_NMI when it ends (nmi_asked, io.s); else it is ignored. It may come
; between the bits of the serial bus, so it takes few cycles itself.
; A BRK (code run where there is none: zeroed memory is BRKs) comes
; through the IRQ's vector, told apart by the pushed B bit, and goes to
; MAIN_BRK. Both handlers clear decimal mode first: the 6510 keeps it on
; in an interrupt, and rti brings back the caller's.

        .include "boot.inc"
        .include "hw.inc"
        .include "tag.inc"
        .include "nmi.inc"

        .export irq_init, irq_off, irq_boot
        .importzp ticks
        .import brk_at, nmi_asked, nmi_again

        .import keyboard_scan
        .import frame_hook, hooks_run, hook_count, hooks_kept
        .export nmi_ignore, nmi_hold, nmi_free, reset

STATUS_B   = %00010000          ; the B bit of the status a BRK pushes
CRA_ONCE   = %00011001          ; a CIA's timer A: loaded, once, started
FRAME_LINE = 251                ; the first line below the text area

IRQ_VECTOR = $FFFE
MOUSE_LINE = 95                 ; half a PAL frame (312 lines) later

        .segment "BOOT"                 ; only at start

; ------------------------------------------------------------------------
; Turns every source of interrupts off: the CIAs' (the KERNAL's 60 Hz
; timer among them) and the VIC-II's.
; ------------------------------------------------------------------------
irq_off:
        sei
        lda     #0
        sta     VIC_IRQ_ENABLE
        ldx     #%00001111
        stx     VIC_IRQ
        ; fall through

; ------------------------------------------------------------------------
; Turns the CIAs' interrupts off, with interrupts off. All but one: CIA
; 2's timer A is nmi_hold's from here on. It counts 1, stopped, and may
; cause an NMI, so that starting it is all nmi_hold has to do. Its control
; register is 0 while the NMI is not held: no variable says so.
; ------------------------------------------------------------------------
cias_off:
        lda     #%01111111
        sta     CIA1_ICR
        sta     CIA2_ICR
        ldx     #0
        stx     CIA2_CRA                ; stopped: not held
        stx     CIA2_TIMER_A + 1
        inx
        stx     CIA2_TIMER_A
        lda     CIA1_ICR                ; reading clears what was pending
        lda     CIA2_ICR
        lda     #%10000001              ; timer A may cause an NMI
        sta     CIA2_ICR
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
; work in the frame's round (keyboard_scan: the keyboard, the devices'
; buttons, the key events) put after the extensions' (started before): these
; stay.
; ------------------------------------------------------------------------
irq_init:
        jsr     irq_off
        lda     #<keyboard_scan
        ldx     #>keyboard_scan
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
        cli
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; The IRQ, at FRAME_LINE and MOUSE_LINE in turn, each setting the other's
; line: calls the routines of its round (frame.s), 0 the frame's and 1 the
; half-way one. The extensions' come first, while port 1's paddle lines
; are still picked for the 1351, then the kernel's keyboard_scan, then the
; hooks of programs. The frame's round counts the frame first, so its
; routines see ticks already moved on.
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
        lda     #FRAME_LINE             ; this round's line, written below
        eor     #FRAME_LINE ^ MOUSE_LINE ; the other's, which comes next
        sta     VIC_RASTER
        sta     this_round + 1
        .assert FRAME_LINE > 127 && MOUSE_LINE < 128, error, "the rounds are told by their lines' bit 7"
        asl     a                       ; the frame's line next: this is the
        lda     #0                      ; half-way round, 1
        rol     a
        bne     @half                   ; which counts no frame
        inc     ticks
        bne     @half
        inc     ticks+1
@half:
        jsr     hooks_run
irq_done:
        pla
        tay
        pla
        tax
        lda     nmi_asked
        bne     asked
        pla
        rti
        ; Not while an extension holds the NMI off (CIA 2's timer A's
        ; control register is not 0 then): its work is then to be finished,
        ; however often the keys are pressed.
asked:
        lda     CIA2_CRA
        bne     nmi_none
asked_now:
        pla                             ; the stack as an NMI leaves it
        jmp     nmi_again

; ------------------------------------------------------------------------
; The NMI (RESTORE): with RUN/STOP held (row 7, column 7), noted for the
; next interrupt's end; otherwise ignored. When it still stands noted, no
; interrupt came since (a program that hangs with them off): on to
; MAIN_NMI from here. The keyboard's row is put back, as the IRQ may have
; been scanning it. While the NMI is held off, the one that comes is the
; timer's own (nmi_hold): nothing, RUN/STOP held or not. That is looked at
; last, so RESTORE alone takes no cycle more for it.
; ------------------------------------------------------------------------
nmi_ignore:
        rti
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
        bcs     nmi_none
        lda     CIA2_CRA
        bne     nmi_none                ; held off
        lda     #NMI_KEYS
        cmp     nmi_asked
        beq     asked_now
        sta     nmi_asked
nmi_none:
        pla
        rti

; ------------------------------------------------------------------------
; Holds the NMI off (jump table): RESTORE does nothing until nmi_free, and
; keys noted before wait until then. For an extension whose timing is to
; the cycle, where the few of an ignored NMI are too many and sei does not
; help. An NMI comes when its line falls: CIA 2's timer A pulls it here,
; and it stays down until then. Presses meanwhile are lost, so for some
; milliseconds at most. Changes A.
;
; The timer counts 1 and may cause an NMI since the start (cias_off), so
; starting it is all. Its control register, read back, is not 0 from then
; on (once: bit 3), which is how the NMI's and the interrupt's end know of
; the hold; the timer's own NMI comes within the 12 cycles of a call that
; only returns, and finds nothing to do.
; ------------------------------------------------------------------------
        .assert CRA_ONCE & %00001000 <> 0, error, "a held NMI is told by the timer's once bit"
nmi_hold:
        lda     #CRA_ONCE               ; loaded, once, started
        sta     CIA2_CRA
        jsr     @done                   ; it comes in here
@done:
        rts

; ------------------------------------------------------------------------
; Ends nmi_hold (jump table). Harmless without. Changes A.
; ------------------------------------------------------------------------
nmi_free:
        lda     #0
        sta     CIA2_CRA                ; no longer held
        lda     CIA2_ICR                ; the line goes up again
        rts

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
