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
        .include "hw.inc"

        .export main_load, main_run

        .import load_file, start_load, kxt_load, skip_name, use_list
        .import owners_end, screen_reset
        .import __MAINBSS_RUN__, __MAINBSS_SIZE__
        .import copy_down, set_r1, word_at_r1 ; memory.s's
        .importzp block_size
        .import error_halt, nmi_ignore, system_crash, hooks_forget
        .importzp r0, r1, r2, r3

        .segment "RODATA"

; The error page's texts, one the end of the other, and the name the end
; of both.
no_room:    .byte "Not enough memory.", 13
no_main:    .byte "Could not read the main program", 13
main_name:  .byte MAIN_NAME, 0

; What goes to MAIN_NMI and MAIN_BRK when a main program ends.
handlers:   jmp     nmi_ignore
            jmp     system_crash

        .segment "BOOT"

; ------------------------------------------------------------------------
; Reads the main program at start through the boot loader, as kxt.s reads
; the extensions, and calls its boot entry. When it cannot be read,
; main_tag stays 0 (main_run says so).
; ------------------------------------------------------------------------
main_load:
        lda     #$4C                    ; jmp kxt_load
        sta     start_load
        lda     #<kxt_load
        sta     start_load + 1
        lda     #>kxt_load
        sta     start_load + 2
        jsr     prepare
        lda     #$2C                    ; a bit again: requests from now on
        sta     start_load
        rts

        .segment "HICODE"

; ------------------------------------------------------------------------
; Calls the main program's run entry on a new stack. Never returns: when
; run does (the stack as it was), the ended main program's memory and
; its libraries' (from OWNER_LIBRARY on) are given back, they, their
; hooks and sprites forgotten, MAIN_NMI and MAIN_BRK pointed back at the
; kernel's own, and the main program started again.
;
; What the kernel knows of a main program's is in MAINBSS, cleared here:
; the libraries read, the replies waiting, the sprites taken. With that
; gone, owners_end has no library to give back, only the requests the
; extensions hold, and the memory.
; ------------------------------------------------------------------------
main_run:
        ldx     #$FF
        txs
        lda     main_tag_hi
        beq     @cannot
        ldy     #TAG_RUN + 1
        jsr     main_entry

        jsr     hooks_forget            ; first: they may be in its memory
        ldx     #<__MAINBSS_SIZE__
        lda     #0
@forget:
        sta     __MAINBSS_RUN__ - 1,x
        dex
        bne     @forget
        sta     VIC_SPR_ENABLE          ; its sprites off
        ldx     #5
@handler:
        lda     handlers,x
        sta     MAIN_NMI,x
        dex
        bpl     @handler
        .assert MAIN_BRK = MAIN_NMI + 3, error, "the handlers are copied as one"
        ldy     #OWNER_LIBRARY
        lda     #$FF
        jsr     owners_end
        jsr     screen_reset
        jsr     prepare                 ; main_tag anew
        jmp     main_run
@cannot:
        lda     #<no_main
        ldx     #>no_main
@main_why:
        ldy     #0                      ; main_why, written elsewhere
        cpy     #O65_NO_ROOM
        bne     @halt
        lda     #<no_room
        ldx     #>no_room
@halt:
        jmp     error_halt

main_why = @main_why + 1                ; why it could not be read

; ------------------------------------------------------------------------
; Reads the main program from the system drive, puts its room in place,
; takes the libraries it needs, and calls its boot entry. When it cannot
; be read, main_tag is 0.
; ------------------------------------------------------------------------
prepare:
        lda     #<main_name
        ldx     #>main_name
        jsr     set_r1
        lda     #KIND_PROGRAM
        ldx     SYSTEM_DRIVE
        ldy     #OWNER_MAIN
        jsr     load_file
        sta     main_why
        bcs     @failed
        sta     main_tag_lo
        stx     main_tag_hi
        jsr     copy_room               ; r1 the tag
        ldy     #TAG_PROGRAM
        jsr     skip_name
        ldx     SYSTEM_DRIVE
        jsr     use_list
        sty     main_why                ; a library's: why
        bcs     @failed
        ldy     #TAG_BOOT + 1
        bne     main_entry              ; always
@failed:
        lda     #0
        sta     main_tag_hi
        rts

; ------------------------------------------------------------------------
; Copies the main program's room (TAG_ROOM, TAG_ROOM_SIZE bytes) to
; MAIN_ROOM, then points r1 at the tag again. Changes r2 and r3.
; ------------------------------------------------------------------------
copy_room:
        jsr     tag_to_r1
        .assert TAG_ROOM_SIZE = TAG_ROOM + 2, error, "copy_room reads TAG_ROOM and its size as one"
        .assert block_size = r3, error, "copy_room reads copy_down's r2 and size as one"
        ldy     #TAG_ROOM + 3
        ldx     #3
@field:
        lda     (r1),y                  ; r2 the room, r3 (block_size) its size
        sta     r2,x
        dey
        dex
        bpl     @field
        lda     #<MAIN_ROOM
        ldx     #>MAIN_ROOM
        jsr     set_r1
        jsr     copy_down
                                        ; on into tag_to_r1

; ------------------------------------------------------------------------
; Points r1 at the main program's tag. Keeps Y; changes X.
; ------------------------------------------------------------------------
tag_to_r1:
@main_tag_lo:
        lda     #0                      ; main_tag_lo, written elsewhere
        ldx     #0                      ; main_tag_hi, written elsewhere
        jmp     set_r1

main_tag_lo = @main_tag_lo + 1          ; the tag; high byte 0: none
main_tag_hi = main_tag_lo + 2

; ------------------------------------------------------------------------
; Calls an entry of the main program's tag, r1 pointing at the tag.
;
; @param Y  TAG_BOOT + 1 or TAG_RUN + 1: its high byte
; ------------------------------------------------------------------------
main_entry:
        jsr     tag_to_r1
        jsr     word_at_r1
        sta     r0
        stx     r0 + 1
        jmp     (r0)

