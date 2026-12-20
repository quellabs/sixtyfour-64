; The main program (docs/plan.md, "The kernel on its own", step 10b): the
; one program the kernel runs, of KIND_PROGRAM, which the build names
; (decision 1; MAIN_NAME in build/main.inc): DESKTOP in the desktop's
; build, a game in its own.
;
; At start it is read with the extensions, through the boot loader
; (main_load); its room is copied to MAIN_ROOM, the libraries it needs
; are taken, and its boot entry is called while the boot loader still
; reads fast (the desktop reads the shell then). Once everything is
; started, main_run calls its run entry.
;
; When run returns, the main program is started again from the disk:
; all the memory from OWNER_LIBRARY on is given back (its own, its
; libraries' and whatever it gave out), the replies waiting are
; forgotten, the screen is set up as at start, and it is read through
; requests, booted and run. One that cannot be read is said so on the
; error page, and the machine stops.

        .include "memory.inc"
        .include "tag.inc"
        .include "main.inc"
        .include "o65.inc"

        .export main_load, main_run

        .import load_file, start_load, kxt_load, skip_name, use_list
        .import mem_dispose_from, lib_forget, io_forget, screen_reset
        .import error_halt, nmi_ignore, system_crash, hooks_forget, sprites_forget
        .importzp r0, r1, r2

        .segment "BSS"

main_tag:   .res 2              ; the main program's tag, or 0
main_why:   .res 1              ; why it could not be read (load_file's A)

        .segment "DATA"

main_call:  jmp     $0000       ; to an entry of the main program's tag

        .segment "RODATA"

main_name:  .byte MAIN_NAME, 0
no_main:    .byte "The main program ", MAIN_NAME, 13
            .byte "could not be read.", 0
no_room:    .byte "There is not enough memory for the", 13
            .byte "main program ", MAIN_NAME, ".", 0

        .segment "BOOT"

; ------------------------------------------------------------------------
; Reads the main program at start, with the extensions (kxt.s), so that
; the boot loader reads it fast with its splash screen still on, and
; calls its boot entry while it still does. When it cannot be read,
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
; Runs the main program read (prepare): its run entry, on a new stack.
; Never returns: when run does, the main program is started again.
; ------------------------------------------------------------------------
main_run:
        ldx     #$FF
        txs
        lda     main_tag + 1
        beq     @cannot
        ldy     #TAG_RUN
        jsr     main_entry

        ; It ended: again, from the disk.
        ldx     #$FF
        txs
        jsr     end_main
        jsr     screen_reset
        jsr     prepare
        jmp     main_run
@cannot:
        lda     main_why
        cmp     #O65_NO_ROOM
        beq     @no_room
        lda     #<no_main
        ldx     #>no_main
        jmp     error_halt
@no_room:
        lda     #<no_room
        ldx     #>no_room
        jmp     error_halt

; ------------------------------------------------------------------------
; Gives back all the memory of the main program that ended, its
; libraries' and what it gave out (OWNER_LIBRARY on), and forgets them,
; their frame hooks and the sprites they took;
; its entries for the kernel go back to the kernel's own until it is
; there again.
; ------------------------------------------------------------------------
end_main:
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
        lda     #0
        sta     main_tag + 1
        jsr     lib_forget
        jsr     io_forget
        ldy     #OWNER_LIBRARY
        jmp     mem_dispose_from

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
        jsr     copy_room
        jsr     tag_to_r1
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
; MAIN_ROOM. Changes r0 to r2.
; ------------------------------------------------------------------------
copy_room:
        jsr     tag_to_r1
        ldy     #TAG_ROOM
        lda     (r1),y
        sta     r0
        iny
        lda     (r1),y
        sta     r0 + 1
        iny
        lda     (r1),y                  ; TAG_ROOM_SIZE
        sta     r2
        iny
        lda     (r1),y
        sta     r2 + 1
        lda     #<MAIN_ROOM
        sta     r1
        lda     #>MAIN_ROOM
        sta     r1 + 1

        ; A byte at a time: it is short, and done once.
        ldy     #0
@byte:
        lda     r2
        ora     r2 + 1
        beq     @done
        lda     (r0),y
        sta     (r1),y
        inc     r0
        bne     @to
        inc     r0 + 1
@to:
        inc     r1
        bne     @count
        inc     r1 + 1
@count:
        lda     r2
        bne     @low
        dec     r2 + 1
@low:
        dec     r2
        jmp     @byte
@done:
        rts

; ------------------------------------------------------------------------
; Calls an entry of the main program's tag.
;
; @param Y  TAG_BOOT or TAG_RUN
; ------------------------------------------------------------------------
main_entry:
        jsr     tag_to_r1
        lda     (r1),y
        sta     main_call + 1
        iny
        lda     (r1),y
        sta     main_call + 2
        jmp     main_call

; ------------------------------------------------------------------------
; Points r1 at the main program's tag.
; ------------------------------------------------------------------------
tag_to_r1:
        lda     main_tag
        sta     r1
        lda     main_tag + 1
        sta     r1 + 1
        rts

