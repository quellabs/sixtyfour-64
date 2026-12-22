; Unit test of the file dialog's drives (widgets/filedlg.s, assembled in
; whole), run under sim65: FD_RUN takes the drive to show first in r2
; and gives the one chosen back there; choosing another drive in the
; radio buttons reads it; one that did not answer at start is not read,
; its label saying so.
;
; The kernel's and the desktop's jump tables are stand-ins at their
; addresses, every entry doing nothing but those the dialog's drives go
; through: drive_known (drives 8, 9 and 16 answered), lib_find, DIRECTORY's
; DIR_READ and DIR_SORT, and LISTBOX's LB_NEW_LIST (each noting what it was given),
; and dialog_run, which plays the case's part of the dialog: it may
; choose a radio button and pass an event to the dialog's handler, as
; the dialog would, then ends it with OK or Cancel.
;
; Exits with 0 when every check passes, or with the number of the first
; check that failed.
;
; links: zp

        .include "../widgets/filedlg.s"

        .export _main
        .import _exit

T_KERNEL        = 55            ; the jump tables' entries (kernel.inc,
T_DESKTOP       = 57            ; desktop.inc)
T_BLOCK         = $C000         ; a directory block, as DIR_READ gives it
T_COUNT         = 3             ; and its names

        .segment "ROOM"         ; MAIN_ROOM: the desktop's jump table, then
        .res    CLASS_TABLE + 12 * 16 - MAIN_ROOM       ; the classes

        .segment "RODATA"

t_name:     .byte "BIG", 0
t_names:    .word t_name, t_name, t_name

        .segment "BSS"

t_check:    .res 1
t_scene:    .res 2              ; dialog_run's part of the case
t_read:     .res 1              ; the drive DIR_READ was given last, or 0
t_reads:    .res 1              ; how many times it was called
t_listed:   .res 1              ; the count LB_NEW_LIST was given last
t_given:    .res 1              ; blocks given back
t_entries:  .res 3 * 2          ; LISTBOX's and DIRECTORY's entry tables
t_dir:      .res 3 * (DIR_SORT + 1)
t_sorted:   .res 2              ; the count and order DIR_SORT was given last
t_chosen:   .res FD_NAME_MAX + 1

        .segment "CODE"

; Fails unless A is the value.
.macro EXPECT value
        inc     t_check
        cmp     #value
        beq     :+
        jmp     t_fail
:
.endmacro

; Runs the dialog with the drive first, scene playing its part.
.macro RUN drive, scene
        lda     #<scene
        sta     t_scene
        lda     #>scene
        sta     t_scene + 1
        lda     #drive
        jsr     t_run
.endmacro

; Points a jump table entry at a routine of the test's.
.macro STAND_IN entry, routine
        lda     #<routine
        sta     entry + 1
        lda     #>routine
        sta     entry + 2
.endmacro

; ------------------------------------------------------------------------
; Runs the checks.
; ------------------------------------------------------------------------
_main:
        jsr     t_tables
        lda     #0
        sta     t_check

        ; 1-4: drive 9 first: read, its button chosen, given back on OK.
        RUN     9, t_ok
        EXPECT  CM_OK
        lda     t_read
        EXPECT  9
        lda     drives + CL_VALUE
        EXPECT  1
        lda     r2
        EXPECT  9

        ; 5-6: none asked for (0): drive 8.
        RUN     0, t_ok
        lda     t_read
        EXPECT  8
        lda     r2
        EXPECT  8

        ; 7-8: drive 12 has no button: drive 8.
        RUN     12, t_ok
        lda     t_read
        EXPECT  8
        lda     r2
        EXPECT  8

        ; 9-12: the RAM disk chosen in the dialog: read, the old block
        ; given back, its names listed, and it is the drive chosen.
        RUN     8, t_to_ram
        lda     t_read
        EXPECT  16
        lda     t_given
        EXPECT  2                       ; drive 8's, then the RAM disk's
        lda     t_listed
        EXPECT  T_COUNT
        lda     r2
        EXPECT  16

        ; 13-17: drive 10, which did not answer: not read, nothing listed,
        ; the label saying so; then drive 8 again, read, the label as it was.
        RUN     8, t_to_10
        lda     t_reads10
        EXPECT  1                       ; drive 8 at the start only
        lda     t_listed10
        EXPECT  0
        lda     t_label
        EXPECT  <absent_text
        lda     t_label + 1
        EXPECT  >absent_text
        lda     t_back
        EXPECT  8

        ; 18-19: the event leaves the drive alone: no reading again.
        RUN     9, t_same
        lda     t_reads
        EXPECT  1
        lda     r2
        EXPECT  9

        ; 20: Cancel.
        RUN     9, t_cancel
        EXPECT  CM_CANCEL

        ; 21-22: what was read was sorted by name.
        lda     t_sorted
        EXPECT  T_COUNT
        lda     t_sorted + 1
        EXPECT  DIR_BY_NAME

        lda     #0
        tax
        jmp     _exit

t_fail:
        lda     t_check
        ldx     #0
        jmp     _exit

; ------------------------------------------------------------------------
; Runs FD_RUN with the drive A first and t_name as the name.
;
; @return A  as FD_RUN returns it
; ------------------------------------------------------------------------
t_run:
        sta     r2
        lda     #0
        sta     t_read
        sta     t_reads
        sta     t_given
        lda     #$FF
        sta     t_listed
        ldx     #FD_NAME_MAX
@copy:
        lda     t_name,x
        sta     t_chosen,x
        dex
        bpl     @copy
        lda     #<t_chosen
        sta     r1
        lda     #>t_chosen
        sta     r1 + 1
        lda     #<t_name                ; a title
        ldx     #>t_name
        ldy     #FD_SEQ
        jmp     entries                 ; FD_RUN

; ------------------------------------------------------------------------
; The cases' parts of the dialog (dialog_run's): each returns the
; command that ends it.
; ------------------------------------------------------------------------
t_ok:
        lda     #CM_OK
        rts

t_cancel:
        lda     #CM_CANCEL
        rts

t_to_ram:
        lda     #RAM_ITEM
        jsr     t_choose
        lda     #CM_OK
        rts

t_to_10:
        lda     #2
        jsr     t_choose
        lda     t_reads                 ; what was read and listed then
        sta     t_reads10
        lda     t_listed
        sta     t_listed10
        lda     files_label + LB_TEXT   ; and its label
        sta     t_label
        lda     files_label + LB_TEXT + 1
        sta     t_label + 1
        lda     #0                      ; back to drive 8
        jsr     t_choose
        lda     t_read
        sta     t_back
        lda     #CM_OK
        rts

t_same:
        lda     drives + CL_VALUE
        jsr     t_choose
        lda     #CM_OK
        rts

; Chooses radio button A and passes a key to the dialog's handler, as
; the dialog does after each event.
t_choose:
        sta     drives + CL_VALUE
        lda     #EV_KEY_DOWN
        sta     event + EVENT_TYPE
        lda     #<dialog
        sta     self
        lda     #>dialog
        sta     self + 1
        jmp     fd_handle_event

        .segment "BSS"
t_label:    .res 2
t_back:     .res 1
t_reads10:  .res 1
t_listed10: .res 1
        .segment "CODE"

; ------------------------------------------------------------------------
; The stand-ins.
; ------------------------------------------------------------------------
t_dialog_run:
        jmp     (t_scene)

; drive_known: 8, 9 and 16 answered.
t_drive_known:
        cmp     #8
        beq     @yes
        cmp     #9
        beq     @yes
        cmp     #16
        beq     @yes
        sec
        rts
@yes:
        clc
        rts

; lib_find (widget_find is its other name): DIRECTORY's entry table for
; the name DIRECTORY, else LISTBOX's (SCROLLBAR's too), and r1 some
; classes.
t_lib_find:
        sta     r0
        stx     r0 + 1
        lda     #<t_entries
        sta     r1
        lda     #>t_entries
        sta     r1 + 1
        ldy     #0
        lda     (r0),y
        cmp     #'D'
        beq     @directory
        lda     #<t_entries
        ldx     #>t_entries
        clc
        rts
@directory:
        lda     #<t_dir
        ldx     #>t_dir
        clc
        rts

; DIR_SORT: notes the count and the order.
t_dir_sort:
        sta     t_sorted
        sty     t_sorted + 1
        rts

; DIR_READ: notes the drive; gives T_COUNT names.
t_dir_read:
        sta     t_read
        inc     t_reads
        lda     #<t_names
        sta     r1
        lda     #>t_names
        sta     r1 + 1
        lda     #<T_BLOCK
        ldx     #>T_BLOCK
        ldy     #T_COUNT
        clc
        rts

; LB_NEW_LIST: notes the count.
t_new_list:
        sta     t_listed
        rts

; mem_dispose_block: counts.
t_dispose:
        inc     t_given
        rts

t_nothing:
        clc
        rts

; ------------------------------------------------------------------------
; Puts the jump tables in place: each entry a JMP to t_nothing, then the
; stand-ins; the dialog class's handler t_nothing too.
; ------------------------------------------------------------------------
t_tables:
        ldx     #0
@kernel:
        lda     #$4C
        sta     JUMP_TABLE,x
        lda     #<t_nothing
        sta     JUMP_TABLE + 1,x
        lda     #>t_nothing
        sta     JUMP_TABLE + 2,x
        inx
        inx
        inx
        cpx     #3 * T_KERNEL
        bcc     @kernel
        ldx     #0
@desktop:
        lda     #$4C
        sta     DESKTOP_TABLE,x
        lda     #<t_nothing
        sta     DESKTOP_TABLE + 1,x
        lda     #>t_nothing
        sta     DESKTOP_TABLE + 2,x
        inx
        inx
        inx
        cpx     #3 * T_DESKTOP
        bcc     @desktop
        lda     #<t_nothing
        sta     dialog_class + CLASS_HANDLE_EVENT
        lda     #>t_nothing
        sta     dialog_class + CLASS_HANDLE_EVENT + 1

        STAND_IN dialog_run, t_dialog_run
        STAND_IN drive_known, t_drive_known
        STAND_IN lib_find, t_lib_find
        STAND_IN mem_dispose_block, t_dispose

        lda     #$4C                    ; the libraries' entries
        sta     t_entries + 3 * LB_NEW_LIST
        lda     #<t_new_list
        sta     t_entries + 3 * LB_NEW_LIST + 1
        lda     #>t_new_list
        sta     t_entries + 3 * LB_NEW_LIST + 2
        lda     #$4C
        sta     t_dir + 3 * DIR_READ
        lda     #<t_dir_read
        sta     t_dir + 3 * DIR_READ + 1
        lda     #>t_dir_read
        sta     t_dir + 3 * DIR_READ + 2
        lda     #$4C
        sta     t_dir + 3 * DIR_SORT
        lda     #<t_dir_sort
        sta     t_dir + 3 * DIR_SORT + 1
        lda     #>t_dir_sort
        sta     t_dir + 3 * DIR_SORT + 2
        rts
