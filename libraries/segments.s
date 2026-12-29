; Segments of applications (docs/plan.md, "Segments"), the library SEGMENTS,
; which an application with segments names among those it needs: seg_call
; calls an entry of a segment of the application it is called from, reading
; it when it is not in memory (lib_use, as a library, src/io/library.s);
; seg_hold and seg_let_go keep one there, with its data, between calls.
;
; Those three are entries of the desktop's jump table. The desktop calls
; start for each application that has started with this library in memory
; (app.s), which points them here: the library stays where it is as long as
; one uses it.
;
; An application has one segment in use at a time, in a call or held: a
; call of another meanwhile stops it, as a BRK does. The same one may be
; called again (from a dialog it opened). One that cannot be read for want
; of room ends the application; when its file is not there, a message box
; asks for the disk.
;
; Whose code calls is told by the return address (mem_owner_of).

        .include "sixtyfour.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "controls.inc"
        .include "hw.inc"
        .include "o65.inc"
        .include "segment.inc"
        .include "app.inc"

        .export entries                 ; for the tests

        .segment "TAG"

        LIBRARY 1, entries, "SEGMENTS"

        .segment "RODATA"

; ask's text, the file's name between the two.
first:      .byte "Insert the disk with", KEY_RETURN, 0
second:     .byte KEY_RETURN, "in drive ", 0
FIRST       = second - first - 1
SECOND      = * - second - 1

        .segment "BSS"

; Each slot's application, by start; not cleared when it ends.
tag_lo:     .res APPS_MAX       ; its tag
tag_hi:     .res APPS_MAX
current:    .res APPS_MAX       ; its segment in use, or 0
count:      .res APPS_MAX       ; its calls under way, and seg_holds

; The call being worked on; kept round ask's message box, as another
; application may call one meanwhile.
number:     .res 1              ; the segment
slot:       .res 1              ; the application's
return:     .res 2              ; where it was called: the JSR's last byte
CALL        = * - number
table:      .res 2              ; the segment's entry table, once taken
name:       .res 3              ; the segment's name (SEGMENT_NAME)

kept_shape: .res 63             ; the pointer's shape while one is read
text:       .res FIRST + 16 + SECOND + 4 ; ask's

        .segment "CODE"

entries:
        jmp     start

; What start puts in the desktop's jump table.
jumps:
        jmp     call
        jmp     hold
        jmp     release
JUMPS       = * - jumps
        .assert seg_hold = seg_call + 3 && seg_let_go = seg_hold + 3, error, "start writes the three together"

; ------------------------------------------------------------------------
; Entry 0, the desktop's to call: an application has started. None of its
; segments is in use, whatever the slot's last one left.
;
; @param A   its tag, low byte (Y high byte)
; @param X   its slot
; @param r1  the byte that is not 0 while an application has the screen
; ------------------------------------------------------------------------
start:
        sta     tag_lo,x
        tya
        sta     tag_hi,x
        lda     #0
        sta     current,x
        sta     count,x
        lda     r1
        sta     full_owner
        lda     r1 + 1
        sta     full_owner + 1
        ldx     #JUMPS - 1
@jump:
        lda     jumps,x
        sta     seg_call,x
        dex
        bpl     @jump
        rts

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
; Calls an entry of a segment (seg_call; the SDK's SEG_CALL): two bytes
; follow the JSR, the segment's number and the entry's. A, X, Y, the flags
; and r0 to r3 go to the entry and come back from it as they are.
; ------------------------------------------------------------------------
call:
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
        adc     table
        sta     S_ENTRY,x
        lda     table + 1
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
kept_p = * + 1                          ; and its flags
        lda     #0
        pha
kept_a = * + 1                          ; after's
        lda     #0
        pha
        txa
        pha
        tya
        pha
        PUSH_REGISTERS
        jsr     let_go
        jmp     back

; ------------------------------------------------------------------------
; Keeps a segment of the application it is called from in memory
; (seg_hold), reading it if need be, until seg_let_go is called as often: its
; data stay as its calls leave them. Changes all registers and r0 to r3.
;
; @param A  its number
; ------------------------------------------------------------------------
hold:
        sta     number
        jsr     caller_of_us            ; leaves C clear
        bcc     take                    ; always

; ------------------------------------------------------------------------
; Lets go of the segment the application it is called from holds (seg_let_go).
; Changes all registers and r0 to r3.
; ------------------------------------------------------------------------
release:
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
; need be, and sets table. Returns only when it could: else the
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
@full:
        ldy     $FFFF                   ; full_owner, written by start: no
                                        ; box opens then, said after it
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
        sta     r1
        lda     return + 1
        sbc     #0
        sta     r1 + 1
        jsr     owner_to_y
        pla
        jmp     app_stop

full_owner  = @full + 1

; ------------------------------------------------------------------------
; Has the kernel take the segment into use.
;
; @return table  its entry table; C and Y as lib_use gives them
; ------------------------------------------------------------------------
use:
        jsr     which
        jsr     lib_use
        sta     table
        stx     table + 1
        rts

; ------------------------------------------------------------------------
; Gives the segment's name, as the kernel's calls take it.
;
; @return A  the name, low byte (X high byte)
; ------------------------------------------------------------------------
which:
        ldx     slot
        lda     tag_lo,x
        sta     name + 1
        lda     tag_hi,x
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
        lda     tag_lo,x
        sta     r1
        lda     tag_hi,x
        sta     r1 + 1
        ldy     #TAG_SEGMENTS
        lda     (r1),y
        sta     r0
        iny
        lda     (r1),y
        sta     r0 + 1

        ldx     #0
        ldy     #first - first
        jsr     add_ours
        ldy     #SG_NAME
@char:
        lda     (r0),y
        beq     @named
        sta     text,x
        inx
        iny
        bne     @char                   ; always
@named:
        ldy     #second - first
        jsr     add_ours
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

        ; Kept on the stack: event, target and vector (which follows
        ; it: deskzp.s), and the call, 4 bytes each.
        .assert EVENT_SIZE = 4 && CALL = 4, error
        ldx     #4 - 1
@keep:
        lda     event,x
        pha
        lda     target,x
        pha
        lda     number,x
        pha
        dex
        bpl     @keep

        lda     #<text
        sta     r1
        lda     #>text
        sta     r1 + 1
        lda     #MB_OK_CANCEL | MB_WARNING
        jsr     message_box
        tay

        ldx     #0
@back:
        pla
        sta     number,x
        pla
        sta     target,x
        pla
        sta     event,x
        inx
        cpx     #4
        bne     @back
        cpy     #CM_OK
        rts

; ------------------------------------------------------------------------
; Adds first or second to text.
;
; @param Y  where it starts, from first
; @param X  where it goes
; @return X  where the next goes
; ------------------------------------------------------------------------
add_char:
        sta     text,x
        inx
        iny
add_ours:
        lda     first,y
        bne     add_char
        rts
