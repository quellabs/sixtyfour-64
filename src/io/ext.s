; The loaded extensions (docs/plan.md, "KERNAL extensions"): the list of
; them, starting them, and their idle chain.
;
; ext_add probes an extension as it comes (a storage one later, for each
; drive) and gives it back when its hardware is not there, so it is not
; shown; it keeps the higher version of two with the same name.
; ext_start_all starts them all by priority, highest first, so an
; extension that needs another's entry table has a lower priority than it. One
; whose start fails is given back; the rest join the interrupt's
; list (frame.s) and the idle chain (called by the event loop), and
; a KEXT's entry table is registered for its kind.
;
; Devices (docs/plan.md, "The RAM disk"): a storage extension takes the
; devices it serves in its start, with device_take, which puts it in
; device_ext; once it has started, requests for a device go to its
; extension's begin_io (io.s keeps where that is, for each drive). It may
; read a drive's start-up message first (device_message) to take only
; drives it knows; IEC takes every drive that answered and is not taken,
; the RAM disk device 16, which is on no bus. A storage extension that
; took no device is given back.

        .include "memory.inc"
        .include "tag.inc"
        .include "o65.inc"

        .export ext_add, ext_start_all, ext_count, ext_tag
        .export ext_idle, ext_work, device_ext, drive_message, device_take, device_message
        .export ext_start_over, ext_has_kind
        .export idle_chain              ; for the tests
        .import kext_none
        .import io_lo, io_hi
        .import file_work               ; dos.s's

        .import o65_give_back, frame_hook
        .importzp o65_handle, o65_text
        .import mem_dispose_handle, mem_dispose_block, kext_take
        .importzp r0, r1, r2

; The jump table's last two entries of the start alone (kernel.inc).
J_ENTRY         .set 0
.macro J name
    .if .xmatch(name, device_take)
TAKE_ENTRY      = JUMP_TABLE + 3 * J_ENTRY
    .elseif .xmatch(name, device_message)
MESSAGE_ENTRY   = JUMP_TABLE + 3 * J_ENTRY
    .endif
J_ENTRY         .set J_ENTRY + 1
.endmacro
JUMP_TABLE      = $0400
        .include "kernel.inc"

DRIVE_FIRST     = 8             ; drives are devices 8 to 15 on the bus,
DRIVES          = 9             ; and 16, on none (the RAM disk)

        .segment "BSS"

idle_chain: .res 2 * EXT_MAX    ; the idle routines, in order, each its
                                ; address less 1 (ext_idle); a high
            .res 2              ; byte of 0 ends the chain

        .segment "BOOT"                 ; used only at start: not cleared

ext_count:  .res 1, 0           ; slots in use, given back ones included
ext_tag:    .res 2 * EXT_MAX, 0 ; each one's tag, or 0 once given back
device_ext: .res DRIVES         ; each drive's extension (slot), or $FF
drive_message: .res 2 * DRIVES, 0 ; each drive's start-up message, or 0
taking:     .res 1              ; the slot being started, or $FF
handle:     .res 2 * EXT_MAX    ; each one's code handle
started:    .res EXT_MAX        ; 1 once probed and started
slot:       .res 1              ; the slot being worked on (times 2)
best:       .res 1              ; the next to start or try, or $FF
best_priority: .res 1
arg:        .res 1              ; what A holds when a routine is called

; call_field's: calls the routine written into it.
call:   jmp     $0000

        .segment "BOOT"                 ; up to ext_idle

; ------------------------------------------------------------------------
; Takes the file o65_load just loaded into the list.
;
; @return C  set when refused and given back (A = LOAD_NOT_EXTENSION,
;            O65_TOO_OLD, LOAD_NOT_THERE or LOAD_TOO_MANY); clear when
;            kept, or when an equal or newer
;            copy was there already (this one is given back)
; Changes r0 and r1 (and r2, r3 when giving back).
; ------------------------------------------------------------------------
ext_add:
        lda     o65_text
        sta     r0
        lda     o65_text + 1
        sta     r0+1
        ldy     #TAG_KIND
        lda     (r0),y
        beq     @not_extension
        cmp     #KIND_APPLICATION
        bcs     @not_extension

        ; Its hardware there? No probe is yes.
        lda     #0
        sta     arg
        ldy     #TAG_PROBE
        jsr     call_field
        bcs     @not_there
        lda     o65_text
        sta     r0
        lda     o65_text + 1
        sta     r0+1
        jsr     find_same
        bcs     keep_higher
        lda     ext_count
        cmp     #EXT_MAX
        bcs     @too_many
        asl
        sta     slot
        inc     ext_count
        bne     store                   ; always

@not_extension:
        lda     #LOAD_NOT_EXTENSION
        bne     @refuse
@not_there:
        lda     #LOAD_NOT_THERE
        bne     @refuse
@too_many:
        lda     #LOAD_TOO_MANY
@refuse:
        pha
        jsr     o65_give_back
        pla
        sec
        rts

; ------------------------------------------------------------------------
; Keeps the higher version of the copy in slot and the one just loaded
; (r0); gives back the other.
;
; @return C  clear
; ------------------------------------------------------------------------
keep_higher:
        ldx     slot
        lda     ext_tag,x
        sta     r1
        lda     ext_tag + 1,x
        sta     r1+1
        ldy     #TAG_VERSION
        lda     (r1),y
        cmp     (r0),y
        bcc     @newer
        jsr     o65_give_back
        clc
        rts

@newer:
        jsr     give_back_slot
        ; fall through

; ------------------------------------------------------------------------
; Puts the file just loaded into slot.
;
; @return C  clear
; ------------------------------------------------------------------------
store:
        ldx     slot
        lda     o65_text
        sta     ext_tag,x
        lda     o65_text + 1
        sta     ext_tag + 1,x
        lda     o65_handle
        sta     handle,x
        lda     o65_handle + 1
        sta     handle + 1,x
        txa
        lsr
        tax
        lda     #0
        sta     started,x
        clc
        rts

; ------------------------------------------------------------------------
; Tells whether an extension of a kind is kept: what TAG_NEEDS asks for,
; its hardware there if it was probed.
;
; @param A  the kind
; @return C  clear when there is one. Changes A, X, Y and r0.
; ------------------------------------------------------------------------
ext_has_kind:
        sta     @kind + 1
        ldx     ext_count
@slot:
        dex
        bmi     @none
        txa
        asl
        tay
        lda     ext_tag + 1,y
        beq     @slot                   ; given back
        sta     r0+1
        lda     ext_tag,y
        sta     r0
        ldy     #TAG_KIND
        lda     (r0),y
@kind:
        cmp     #0                      ; the kind, written above
        bne     @slot
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Looks for a kept extension with the name of the one at r0.
;
; @return C  set when there is one, slot then its slot (times 2)
; Changes r1.
; ------------------------------------------------------------------------
find_same:
        ldx     #0
@slot:
        txa
        lsr
        cmp     ext_count
        bcs     @none
        lda     ext_tag + 1,x
        beq     @next                   ; given back
        sta     r1+1
        lda     ext_tag,x
        sta     r1
        ldy     #TAG_EXTENSION
@char:
        lda     (r0),y
        cmp     (r1),y
        bne     @next
        iny
        cmp     #0
        bne     @char
        stx     slot
        sec
        rts
@next:
        inx
        inx
        bne     @slot
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Starts the extensions by priority; the devices are free until then.
; ------------------------------------------------------------------------
ext_start_all:
        ldx     #DRIVES - 1
        lda     #$FF
@clear:
        sta     device_ext,x
        dex
        bpl     @clear
@next:
        jsr     next_to_start
        bcc     @done
        jsr     start_one
        jmp     @next
@done:
        lda     #$FF                    ; device_take refuses from now on
        sta     taking
        rts

; ------------------------------------------------------------------------
; Sends requests for each drive taken to its extension's begin_io from
; now on (io.s), kept as its address less 1: after each start that went
; well, so one given back has none. Changes r0.
; ------------------------------------------------------------------------
route_drives:
        ldx     #DRIVES - 1
@drive:
        lda     device_ext,x
        bmi     @free
        asl
        tay
        lda     ext_tag,y
        sta     r0
        lda     ext_tag + 1,y
        sta     r0+1
        ldy     #TAG_BEGIN_IO
        lda     (r0),y
        sec
        sbc     #1
        sta     io_lo,x
        iny
        lda     (r0),y
        sbc     #0
        sta     io_hi,x
@free:
        dex
        bpl     @drive
        rts

; ------------------------------------------------------------------------
; Finds the unstarted extension with the highest priority (first of
; equals) and marks it started.
;
; @return C  set when there is one, slot then its slot (times 2) and r0
;            its tag
; ------------------------------------------------------------------------
next_to_start:
        lda     #$FF
        sta     best
        ldx     #0
@slot:
        cpx     ext_count
        bcs     @chosen
        lda     started,x
        bne     @next
        txa
        asl
        tay
        lda     ext_tag + 1,y
        beq     @next
        sta     r0+1
        lda     ext_tag,y
        sta     r0
        ldy     #TAG_PRIORITY
        lda     (r0),y
        ldy     best
        bmi     @better                 ; none yet
        cmp     best_priority
        bcc     @next
        beq     @next
@better:
        sta     best_priority
        stx     best
@next:
        inx
        bne     @slot

@chosen:
        ldx     best
        bmi     @none
        lda     #1
        sta     started,x
        txa
        asl
        sta     slot
        tax
        lda     ext_tag,x
        sta     r0
        lda     ext_tag + 1,x
        sta     r0+1
        sec
        rts
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Gives back the extension in slot, and any devices it took; the slot
; stays, empty.
; ------------------------------------------------------------------------
give_back_slot:
        lda     slot
        lsr
        sta     best
        ldx     #DRIVES - 1
@device:
        lda     device_ext,x
        cmp     best
        bne     @other
        lda     #$FF
        sta     device_ext,x
@other:
        dex
        bpl     @device
        ldx     slot
        lda     handle,x
        pha
        lda     handle + 1,x
        tax
        pla
        jsr     mem_dispose_handle
        ldx     slot
        lda     #0
        sta     ext_tag,x
        sta     ext_tag + 1,x
        rts

; ------------------------------------------------------------------------
; Starts the extension in slot (probed as it came, ext_add) and joins its
; chains, or gives it back when it declines, or is a storage one that
; took no device.
; ------------------------------------------------------------------------
start_one:
        lda     slot
        lsr
        sta     taking
        lda     #0
        sta     arg
        ldy     #TAG_START
        jsr     call_field
        bcs     give_back_slot
        jsr     slot_tag
        ldy     #TAG_KIND
        lda     (r0),y
        cmp     #KIND_STORAGE
        bne     join_chains
        lda     taking
        ldx     #DRIVES - 1
@device:
        cmp     device_ext,x
        beq     join_chains
        dex
        bpl     @device
        bmi     give_back_slot          ; always


; ------------------------------------------------------------------------
; Adds the slot's interrupt routine, if any, to the interrupt's list (which
; has room for each extension's), its idle routine to the idle chain,
; and its entry table, if it has one, to the kernel's (kext_take).
; ------------------------------------------------------------------------
join_chains:
        jsr     route_drives
        jsr     slot_tag
        ldy     #TAG_INTERRUPT + 1
        lda     (r0),y
        beq     @idle
        tax
        dey
        lda     (r0),y
        ldy     #HOOK_BOTH
        jsr     frame_hook              ; keeps r0
@idle:
        ldy     #TAG_IDLE + 1
        lda     (r0),y
        beq     @table
        ldx     #<-2
@end:
        inx
        inx
        lda     idle_chain + 1,x
        bne     @end
        dey
        lda     (r0),y
        sec
        sbc     #1
        sta     idle_chain,x
        iny
        lda     (r0),y
        sbc     #0
        sta     idle_chain + 1,x
@table:
        ldy     #TAG_TABLE + 1
        lda     (r0),y
        beq     @no_table
        tax
        dey
        lda     (r0),y
        pha
        ldy     #TAG_KIND
        lda     (r0),y
        tay
        pla
        jmp     kext_take               ; the first of its kind
@no_table:
        rts

; ------------------------------------------------------------------------
; Points r0 at the tag of the extension in slot.
;
; @return X  slot; Z set when the slot was given back (tag 0)
; ------------------------------------------------------------------------
slot_tag:
        ldx     slot
        lda     ext_tag,x
        sta     r0
        lda     ext_tag + 1,x
        sta     r0+1
        rts

; ------------------------------------------------------------------------
; Calls the routine whose address is in the tag at r0, if it has one.
;
; @param Y    the field
; @param arg  what the routine gets in A
; @return C   what the routine gives; clear when there is none
; ------------------------------------------------------------------------
call_field:
        lda     (r0),y
        sta     call + 1
        iny
        lda     (r0),y
        sta     call + 2
        ora     call + 1
        beq     @none
        lda     arg
        jmp     call
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Takes a device for the extension being started (jump table, in its
; start): requests for it go to that extension from now on.
;
; @param A  the device: 8 to 15 (a drive on the bus) or 16
; @return C  set when it cannot: not such a number, taken already, or no
;            extension is being started
; ------------------------------------------------------------------------
device_take:
        sec
        sbc     #DRIVE_FIRST
        cmp     #DRIVES
        bcs     @no
        tax

        ; A slot number has bit 7 clear, $FF (none) set: inverted, the
        ; device's is 0 when free, else has bit 7 set. ORed with taking
        ; ($FF when none is being started), bit 7 is clear only when it
        ; can be taken, A then the slot.
        lda     device_ext,x
        eor     #$FF
        ora     taking
        cmp     #$80                    ; C set: it cannot
        bcs     @no
        sta     device_ext,x
@no:
        rts

; ------------------------------------------------------------------------
; Gives the start-up message of a drive on the bus (jump table): what it
; said when asked at start, as "73,CBM DOS V2.6 1541,00,00".
;
; @param A  the device
; @return C  set when there is none (it did not answer); else A/X the
;            text, ending in 0
; ------------------------------------------------------------------------
device_message:
        sec
        sbc     #DRIVE_FIRST
        cmp     #DRIVES
        bcs     @none
        asl
        tax
        ldy     drive_message,x
        lda     drive_message + 1,x
        beq     @none
        tax
        tya
        clc
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Ends device_take and device_message with the start, as BOOT is given
; to the heap: from now on their entries in the jump table only fail, and
; the drives' messages (kxt.s) are given back.
; ------------------------------------------------------------------------
ext_start_over:
        lda     #<kext_none
        ldx     #>kext_none
        sta     TAKE_ENTRY + 1
        stx     TAKE_ENTRY + 2
        sta     MESSAGE_ENTRY + 1
        stx     MESSAGE_ENTRY + 2

        ldy     #2 * DRIVES - 1
@message:
        ldx     drive_message,y         ; the high byte
        beq     @next
        tya
        pha
        lda     drive_message - 1,y
        jsr     mem_dispose_block
        pla
        tay
@next:
        dey
        dey
        bpl     @message
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; The idle work, from the event loop when idle (jump table): the whole
; files' (file_work: one that is done is told of, the next one begun),
; then the idle chain. do_io comes to the chain alone (ext_work), so that
; no file is begun between the requests of whoever waits there. The chain
; calls each started extension's idle routine, and keeps all it needs on
; the stack, as one may come here again. Changes r0 to r3.
;
; @return C  set (do_io counts on it)
; ------------------------------------------------------------------------
ext_idle:
        jsr     file_work
ext_work:
        ldx     #0
@link:
        ldy     idle_chain + 1,x
        beq     @done
        txa
        pha
        jsr     @call
        pla
        tax
        inx
        inx
        bne     @link                   ; always
@done:
        sec
        rts

        ; Its address less 1 on the stack: the rts goes there.
@call:
        tya
        pha
        lda     idle_chain,x
        pha
        rts
