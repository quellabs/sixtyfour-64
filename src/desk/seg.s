; Segments of applications (docs/plan.md, "Segments"): seg_call calls an
; entry of a segment of the application it is called from, reading it when
; it is not in memory (lib_use, as a library, src/io/library.s); seg_hold
; and seg_let_go keep one there, with its data, between calls.
;
; An application has one segment in use at a time, in a call or held: a
; call of another meanwhile stops it, as a BRK does. The same one may be
; called again (from a dialog it opened). One that cannot be read for want
; of room ends the application; when its file is not there, a message box
; asks for the disk.
;
; Whose code calls is told by the return address (mem_owner_of).

        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"
        .include "controls.inc"
        .include "hw.inc"
        .include "o65.inc"
        .include "tag.inc"
        .include "segment.inc"
        .include "app.inc"

        .export seg_call, seg_hold, seg_let_go, seg_forget

        .importzp r0, r1, target, event, vector
        .import lib_find, lib_use, lib_release, mem_owner_of
        .import message_box, pointer_set, full_owner
        .import app_tag_lo, app_tag_hi, app_brk, app_stop, app_break, crash_at

NAME_MAX        = 16

        .segment "RODATA"

; ask's text, the file's name between them and the drive's number after.
first:      .byte "Insert the disk with", KEY_RETURN
FIRST_SIZE  = * - first
second:     .byte KEY_RETURN, "in drive "
SECOND_SIZE = * - second

        .segment "BSS"

current:    .res APPS_MAX       ; each slot's segment in use, or 0
count:      .res APPS_MAX       ; its calls under way, and seg_holds
; The call being worked on; kept round ask's message box, as another
; application may call one meanwhile.
number:     .res 1              ; the segment
slot:       .res 1              ; the application's
return:     .res 2              ; where it was called: the JSR's last byte
CALL        = * - number
entries:    .res 2              ; the segment's entry table, once taken
name:       .res 3              ; the segment's name (SEGMENT_NAME)
kept_a:     .res 1              ; after's
kept_p:     .res 1
kept_shape: .res 63             ; the pointer's shape while one is read
text:       .res FIRST_SIZE + NAME_MAX + SECOND_SIZE + 4 ; ask's

        .segment "CODE"

; Puts r0 to r3 on the stack, and takes them back. Change A and X.
.macro PUSH_REGISTERS
        .local  byte
        ldx     #7
byte:
        lda     r0,x
        pha
        dex
        bpl     byte
.endmacro

; ------------------------------------------------------------------------
; Calls an entry of a segment (jump table; the SDK's SEG_CALL): two bytes
; follow the JSR, the segment's number and the entry's. A, X, Y, the flags
; and r0 to r3 go to the entry and come back from it as they are.
; ------------------------------------------------------------------------
seg_call:
        ; Room under the registers for what is returned to: the entry,
        ; then after, then the slot for that.
        pha
        pha
        pha
        pha
        pha
        php
        pha
        txa
        pha
        tya
        pha
        PUSH_REGISTERS

; What is on the stack then, from $0101 + S.
S_ENTRY         = $0101 + 12
S_AFTER         = S_ENTRY + 2
S_SLOT          = S_AFTER + 2
S_RETURN        = S_SLOT + 1

        tsx
        lda     S_RETURN,x
        sta     return
        sta     r0
        clc
        adc     #2                      ; it returns past the two bytes
        sta     S_RETURN,x
        lda     S_RETURN + 1,x
        sta     return + 1
        sta     r0 + 1
        adc     #0
        sta     S_RETURN + 1,x
        ldy     #1
        lda     (r0),y
        sta     number
        iny
        lda     (r0),y
        sta     S_ENTRY,x               ; its number for now
        jsr     caller
        tsx
        lda     slot
        sta     S_SLOT,x
        jsr     take

        ; The entry's JMP and after, each less 1 for an RTS.
        tsx
        lda     S_ENTRY,x
        asl
        adc     S_ENTRY,x               ; C clear: a number below 85
        adc     entries
        sta     S_ENTRY,x
        lda     entries + 1
        adc     #0
        sta     S_ENTRY + 1,x
        lda     S_ENTRY,x
        bne     @low
        dec     S_ENTRY + 1,x
@low:
        dec     S_ENTRY,x
        lda     #<(after - 1)
        sta     S_AFTER,x
        lda     #>(after - 1)
        sta     S_AFTER + 1,x
back:
        ldx     #0
@byte:
        pla
        sta     r0,x
        inx
        cpx     #8
        bne     @byte
        pla
        tay
        pla
        tax
        pla
        plp
        rts

; The entry returns here, the slot on the stack above where seg_call does.
after:
        sta     kept_a
        php
        pla
        sta     kept_p
        pla
        sta     slot
        lda     kept_p
        pha
        lda     kept_a
        pha
        txa
        pha
        tya
        pha
        PUSH_REGISTERS
        jsr     let_go
        jmp     back

; ------------------------------------------------------------------------
; Keeps a segment of the application it is called from in memory (jump
; table), reading it if need be, until seg_let_go is called as often: its
; data stay as its calls leave them. Changes all registers and r0 to r3.
;
; @param A  its number
; ------------------------------------------------------------------------
seg_hold:
        sta     number
        jsr     caller_of_us
        jmp     take

; ------------------------------------------------------------------------
; Lets go of the segment the application it is called from holds (jump
; table). Changes all registers and r0 to r3.
; ------------------------------------------------------------------------
seg_let_go:
        jsr     caller_of_us
        ; fall through

; ------------------------------------------------------------------------
; Ends one use of the segment slot has in use, if any.
; ------------------------------------------------------------------------
let_go:
        ldx     slot
        ldy     current,x
        beq     @done
        sty     number
        dec     count,x
        bne     @still
        lda     #0
        sta     current,x
@still:
        jsr     which
        jmp     lib_release
@done:
        rts

; ------------------------------------------------------------------------
; Forgets the segment an application that ends has in use.
;
; @param X  its slot
; ------------------------------------------------------------------------
seg_forget:
        lda     #0
        sta     current,x
        sta     count,x
        rts

; ------------------------------------------------------------------------
; Sets return and slot for the application that called the routine this is
; called from; or for the address in return (caller). When that is in no
; application, the system stops.
; ------------------------------------------------------------------------
caller_of_us:
        tsx
        lda     $0103,x                 ; past our own return address
        sta     return
        lda     $0104,x
        sta     return + 1
caller:
        lda     return
        ldx     return + 1
        jsr     mem_owner_of
        bcs     @not
        sbc     #OWNER_FIRST_APP - 1    ; C clear: one more
        cmp     #APPS_MAX
        bcs     @not
        sta     slot
        rts
@not:
        lda     return
        ldx     return + 1
        jmp     app_brk

; ------------------------------------------------------------------------
; Takes segment number of the application in slot into use, reading it if
; need be, and sets entries. Returns only when it could: else the
; application is ended.
; ------------------------------------------------------------------------
take:
        ldx     slot
        lda     current,x
        beq     @free
        cmp     number
        bne     @another
@free:
        jsr     which
        jsr     lib_find
        bcc     @use

        ; To be read: the hourglass meanwhile, then the shape there was.
        ldx     #63 - 1
@keep:
        lda     POINTER_SPRITE,x
        sta     kept_shape,x
        dex
        bpl     @keep
        lda     #POINTER_BUSY
        jsr     pointer_set
        jsr     use
        php
        tya
        pha
        lda     #<kept_shape
        sta     r1
        lda     #>kept_shape
        sta     r1 + 1
        lda     #POINTER_OWN
        jsr     pointer_set
        pla
        tay
        plp
        jmp     @used
@use:
        jsr     use
@used:
        bcs     @failed
        ldx     slot
        lda     number
        sta     current,x
        inc     count,x
        rts

@failed:
        cpy     #O65_NO_ROOM
        beq     @no_room
        jsr     ask
        beq     take
        ldy     full_owner              ; no box opens then: said after it
        bne     @no_file
        jsr     owner_to_y
        jmp     app_break

@another:
        lda     #STOP_FAULT
        .byte   $2C                     ; bit abs: skips the lda
@no_room:
        lda     #STOP_NO_ROOM
        .byte   $2C
@no_file:
        lda     #STOP_NO_FILE
        pha
        lda     return                  ; where the JSR is
        sec
        sbc     #2
        sta     crash_at
        lda     return + 1
        sbc     #0
        sta     crash_at + 1
        jsr     owner_to_y
        pla
        jmp     app_stop

; ------------------------------------------------------------------------
; Has the kernel take the segment into use.
;
; @return entries  its entry table; C and Y as lib_use gives them
; ------------------------------------------------------------------------
use:
        jsr     which
        jsr     lib_use
        sta     entries
        stx     entries + 1
        rts

; ------------------------------------------------------------------------
; Gives the segment's name, as the kernel's calls take it.
;
; @return A  the name, low byte (X high byte)
; ------------------------------------------------------------------------
which:
        ldx     slot
        lda     app_tag_lo,x
        sta     name + 1
        lda     app_tag_hi,x
        sta     name + 2
        lda     number
        sta     name
        lda     #<name
        ldx     #>name
        rts

; ------------------------------------------------------------------------
; Gives the owner in slot. Keeps X.
;
; @return Y  the owner
; ------------------------------------------------------------------------
owner_to_y:
        lda     slot
        ora     #OWNER_FIRST_APP
        tay
        rts

; ------------------------------------------------------------------------
; Asks for the disk with the application's file in a message box. Keeps
; event, target, vector and the call worked on.
;
; @return Z  set when the user chose OK
; ------------------------------------------------------------------------
ask:
        ldx     slot
        lda     app_tag_lo,x
        sta     r1
        lda     app_tag_hi,x
        sta     r1 + 1
        ldy     #TAG_SEGMENTS
        lda     (r1),y
        sta     r0
        iny
        lda     (r1),y
        sta     r0 + 1

        ldx     #0
@first:
        lda     first,x
        sta     text,x
        inx
        cpx     #FIRST_SIZE
        bne     @first
        ldy     #SG_NAME
@name:
        lda     (r0),y
        beq     @named
        sta     text,x
        iny
        inx
        bne     @name                   ; always
@named:
        tay                             ; 0
@second:
        lda     second,y
        sta     text,x
        iny
        inx
        cpy     #SECOND_SIZE
        bne     @second
        ldy     #SG_DEVICE              ; 8 to 19
        lda     (r0),y
        cmp     #10
        bcc     @digit
        sbc     #10
        pha
        lda     #'1'
        sta     text,x
        inx
        pla
@digit:
        ora     #'0'
        sta     text,x
        lda     #'.'
        sta     text + 1,x
        lda     #0
        sta     text + 2,x

        ldx     #EVENT_SIZE - 1
@event:
        lda     event,x
        pha
        dex
        bpl     @event
        lda     target
        pha
        lda     target + 1
        pha
        lda     vector
        pha
        lda     vector + 1
        pha
        ldx     #CALL - 1
@call:
        lda     number,x
        pha
        dex
        bpl     @call

        lda     #<text
        sta     r1
        lda     #>text
        sta     r1 + 1
        lda     #MB_OK_CANCEL | MB_WARNING
        jsr     message_box
        tay

        ldx     #0
@call_back:
        pla
        sta     number,x
        inx
        cpx     #CALL
        bne     @call_back
        pla
        sta     vector + 1
        pla
        sta     vector
        pla
        sta     target + 1
        pla
        sta     target
        ldx     #0
@event_back:
        pla
        sta     event,x
        inx
        cpx     #EVENT_SIZE
        bne     @event_back
        cpy     #CM_OK
        rts
