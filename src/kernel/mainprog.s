; The main program: the one KIND_PROGRAM the kernel runs, named by the
; build (MAIN_NAME in build/main.inc): DESKTOP, or a game.
;
; At start it is read with the extensions through the boot loader; its
; room is copied to MAIN_ROOM, its libraries taken, and its boot entry
; called while the loader still reads fast. Once everything is started,
; main_run calls its run entry.
;
; When run returns, everything from OWNER_LIBRARY on is given back, the
; screen is set up as at start, and the main program is read again
; through requests, booted and run. One that cannot be read stops the
; machine with the error page.

        .include "memory.inc"
        .include "tag.inc"
        .include "main.inc"
        .include "o65.inc"

        .export main_load, main_run

        .import load_file, start_load, kxt_load, skip_name, use_list
        .import mem_dispose_from, lib_forget, io_forget, screen_reset
        .import error_halt, nmi_ignore, system_crash, hooks_forget, sprites_forget
        .importzp r0, r1, r2, r3

        .segment "KERNELZP": zeropage

main_tag:   .res 2              ; the main program's tag, or 0
main_why:   .res 1              ; why it could not be read (load_file's A)

        .segment "RODATA"

; The error page's texts, one the end of the other, and the name the end
; of both.
no_room:    .byte "Not enough memory.", 13
no_main:    .byte "Could not read the main program", 13
main_name:  .byte MAIN_NAME, 0

        .segment "BOOT"

; ------------------------------------------------------------------------
; Reads the main program at start through the boot loader, as kxt.s reads
; the extensions, and calls its boot entry. When it cannot be read,
; main_tag stays 0 (main_run says so).
; ------------------------------------------------------------------------
main_load:
        lda     #$4C                    ; JMP kxt_load
        sta     start_load
        lda     #<kxt_load
        sta     start_load + 1
        lda     #>kxt_load
        sta     start_load + 2
        jsr     prepare
        lda     #0
        sta     start_load + 2          ; requests from now on
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Calls the main program's run entry on a new stack. Never returns: when
; run does (the stack as it was), the ended main program's memory and
; its libraries' (from OWNER_LIBRARY on) are given back, they, their
; hooks and sprites forgotten, MAIN_NMI and MAIN_BRK pointed back at the
; kernel's own, and the main program started again.
; ------------------------------------------------------------------------
main_run:
        ldx     #$FF
        txs
        lda     main_tag + 1
        beq     @cannot
        ldy     #TAG_RUN
        jsr     main_entry

        jsr     hooks_forget            ; first: they may be in its memory
        jsr     sprites_forget
        lda     #<nmi_ignore
        sta     MAIN_NMI + 1
        lda     #>nmi_ignore
        sta     MAIN_NMI + 2
        lda     #<system_crash
        sta     MAIN_BRK + 1
        lda     #>system_crash
        sta     MAIN_BRK + 2
        jsr     lib_forget
        jsr     io_forget
        ldy     #OWNER_LIBRARY
        jsr     mem_dispose_from
        jsr     screen_reset
        jsr     prepare                 ; main_tag anew
        jmp     main_run
@cannot:
        lda     #<no_main
        ldx     #>no_main
        ldy     main_why
        cpy     #O65_NO_ROOM
        bne     @halt
        lda     #<no_room
        ldx     #>no_room
@halt:
        jmp     error_halt

; ------------------------------------------------------------------------
; Reads the main program from the system drive, puts its room in place,
; takes the libraries it needs, and calls its boot entry. When it cannot
; be read, main_tag is 0.
; ------------------------------------------------------------------------
prepare:
        lda     #<main_name
        sta     r1
        lda     #>main_name
        sta     r1 + 1
        lda     #KIND_PROGRAM
        ldx     SYSTEM_DRIVE
        ldy     #OWNER_MAIN
        jsr     load_file
        sta     main_why
        bcs     @failed
        sta     main_tag
        stx     main_tag + 1
        jsr     copy_room               ; r1 the tag
        ldy     #TAG_PROGRAM
        jsr     skip_name
        ldx     SYSTEM_DRIVE
        jsr     use_list
        sty     main_why                ; a library's: why
        bcs     @failed
        ldy     #TAG_BOOT
        jmp     main_entry
@failed:
        lda     #0
        sta     main_tag + 1
        rts

; ------------------------------------------------------------------------
; Copies the main program's room (TAG_ROOM, TAG_ROOM_SIZE bytes) to
; MAIN_ROOM, then points r1 at the tag again. Changes r2 and r3.
; ------------------------------------------------------------------------
copy_room:
        jsr     tag_to_r1
        .assert TAG_ROOM_SIZE = TAG_ROOM + 2, error, "copy_room reads TAG_ROOM and its size as one"
        ldy     #TAG_ROOM + 3
        ldx     #3
@field:
        lda     (r1),y                  ; r2 the room, r3 its size
        sta     r2,x
        dey
        dex
        bpl     @field
        lda     #<MAIN_ROOM
        sta     r1
        lda     #>MAIN_ROOM
        sta     r1 + 1

        ldy     #0
        ldx     r3 + 1                  ; its pages
        beq     @tail
@page:
        lda     (r2),y
        sta     (r1),y
        iny
        bne     @page
        inc     r2 + 1
        inc     r1 + 1
        dex
        bne     @page
@tail:
        ldx     r3                      ; then the rest
        beq     @done
@byte:
        lda     (r2),y
        sta     (r1),y
        iny
        dex
        bne     @byte
@done:
                                        ; on into tag_to_r1

; ------------------------------------------------------------------------
; Points r1 at the main program's tag.
; ------------------------------------------------------------------------
tag_to_r1:
        lda     main_tag
        sta     r1
        lda     main_tag + 1
        sta     r1 + 1
        rts

; ------------------------------------------------------------------------
; Calls an entry of the main program's tag, r1 pointing at the tag.
;
; @param Y  TAG_BOOT or TAG_RUN
; ------------------------------------------------------------------------
main_entry:
        jsr     tag_to_r1
        lda     (r1),y
        pha
        iny
        lda     (r1),y
        sta     r0 + 1
        pla
        sta     r0
        jmp     (r0)

