; Reading a segment of an application (docs/plan.md, "Segments"), when a call
; of one finds it is not in memory: the kernel's calls (src/io/segments.s)
; come here for it. The pointer is an hourglass meanwhile. When its file is
; not there, a message box asks for the disk; when there is no room, the
; application is ended.

        .include "event.inc"
        .include "view.inc"
        .include "commands.inc"
        .include "controls.inc"
        .include "hw.inc"
        .include "o65.inc"
        .include "tag.inc"
        .include "segment.inc"
        .include "app.inc"
        .include "overlay.inc"

        .export seg_read

        .importzp r0, r1, target, event, vector
        .import lib_use, mem_owner_of
        .import message_box, pointer_set, full_owner
        .import overlay                 ; overlay.s
        .import add_text, cannot, app_stop, app_break ; app.s

        .segment "RODATA"

; ask's text, the file's name between the two.
first:      .byte "Insert the disk with", KEY_RETURN, 0
second:     .byte KEY_RETURN, "in drive ", 0

        .segment "BSS"

        OVERLAY OV_SEG
        OV      name, 4                 ; the segment's (SEGMENT_NAME: 3; ask keeps 4)
        OVERLAY_END OV_TIMER

        OVERLAY OV_SHAPE
        OV      kept_shape, 63          ; the pointer's shape while one is read
        OVERLAY_END OV_ROOM_END

        .segment "HICODE"

; ------------------------------------------------------------------------
; Reads a segment and takes it into use (the kernel's to call,
; MAIN_SEGMENT). Returns only when it could: else the application is ended.
;
; @param A  its name (SEGMENT_NAME), low byte (X high byte)
; @return A  its entry table, low byte (X high byte)
; ------------------------------------------------------------------------
seg_read:
        sta     r1
        stx     r1 + 1
        ldy     #2
@name:
        lda     (r1),y
        sta     name,y
        dey
        bpl     @name

@again:
        ldx     #63 - 1
@keep:
        lda     POINTER_SPRITE,x
        sta     kept_shape,x
        dex
        bpl     @keep
        lda     #POINTER_BUSY
        jsr     pointer_set
        lda     #<name
        ldx     #>name
        jsr     lib_use
        php
        pha
        txa
        pha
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
        pla
        tax
        pla
        plp
        bcc     done

        cpy     #O65_NO_ROOM
        beq     @no_room
        jsr     ask
        beq     @again
        lda     full_owner              ; no box opens then: said after it
        bne     @no_file
        jsr     owner_to_y
        jmp     app_break
@no_room:
        lda     #STOP_NO_ROOM
        .byte   $2C                     ; bit abs: skips the lda
@no_file:
        lda     #STOP_NO_FILE
        pha
        jsr     owner_to_y
        pla
        jmp     app_stop

; ------------------------------------------------------------------------
; Gives the application whose segment it is, by its tag.
;
; @return Y  the owner
; ------------------------------------------------------------------------
owner_to_y:
        lda     name + 1
        ldx     name + 2
        jsr     mem_owner_of
        tay
done:
        rts

; ------------------------------------------------------------------------
; Asks for the disk with the application's file in a message box. Keeps
; event, target, vector and name.
;
; @return Z  set when the user chose OK
; ------------------------------------------------------------------------
ask:
        lda     name + 1
        sta     r1
        lda     name + 2
        sta     r1 + 1
        ldy     #TAG_SEGMENTS
        lda     (r1),y
        sta     r0
        iny
        lda     (r1),y
        sta     r0 + 1

        ldy     #0
        lda     #<first
        ldx     #>first
        jsr     add_text                ; keeps r0
        lda     r0
        ldx     r0 + 1
        clc
        adc     #SG_NAME
        bcc     @name
        inx
@name:
        jsr     add_text
        lda     #<second
        ldx     #>second
        jsr     add_text
        tax
        ldy     #SG_DEVICE              ; 8 to 19
        lda     (r0),y
        cmp     #10
        bcc     @digit
        sbc     #10
        pha
        lda     #'1'
        sta     cannot,x
        inx
        pla
@digit:
        ora     #'0'
        sta     cannot,x
        lda     #'.'
        sta     cannot + 1,x
        lda     #0
        sta     cannot + 2,x

        ; Kept on the stack: event, target and vector (which follows
        ; it: deskzp.s), and name, 4 bytes each.
        .assert EVENT_SIZE = 4, error
        ldx     #4 - 1
@keep:
        lda     event,x
        pha
        lda     target,x
        pha
        lda     name,x
        pha
        dex
        bpl     @keep

        lda     #<cannot
        sta     r1
        lda     #>cannot
        sta     r1 + 1
        lda     #MB_OK_CANCEL | MB_WARNING
        jsr     message_box
        tay

        ldx     #0
@back:
        pla
        sta     name,x
        pla
        sta     target,x
        pla
        sta     event,x
        inx
        cpx     #4
        bne     @back
        cpy     #CM_OK
        rts
