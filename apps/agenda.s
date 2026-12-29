; The agenda: a month, and under it the entries of the day chosen. There
; is one agenda, the file AGENDA_NAME on the system's drive, which it reads
; as it starts; without that file it begins an empty one.
;
; The cursor keys move a day or a week, + and - a month, a click chooses a
; day. RETURN or a double click on a day adds an entry, on an entry changes
; it; DEL deletes the entry. An entry has a date, a time or none, a text,
; and may come back every week, month or year from its date on.
;
; The window is a document window (docwindow.inc): the desktop reads and
; saves the file, asks to save the changes and says what went wrong. Its
; name never changes, so the menu has no New, Open or Save as. An agenda
; that could not be read is not changed and not saved: what is on the disk
; stays (may_change).
;
; In memory the agenda is its file's text, in one handle that is as long
; as the text: a line that names it, the day to open on, and an entry a
; line, in the order they were added:
;
;       64:AGENDA 1
;       2026-12-29
;       1978-12-29 --:-- Y Anna's birthday
;       2026-12-29 10:30 - Dentist
;
; -, W, M and Y say how an entry comes back. So it is saved as it is,
; without room for a copy. All entries are looked at when the month or the
; agenda changes (look), which marks the month's days that have some; a
; day without any is then shown without looking.
;
; Dates: the year counts from 1900, 1 to 199 (2099); every fourth year is a
; leap year in that time, 2000 too.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "charset.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "request.inc"
        .include "view.inc"
        .include "window.inc"
        .include "menu.inc"
        .include "controls.inc"
        .include "scrollbar.inc"
        .include "listbox.inc"
        .include "document.inc"
        .include "docwindow.inc"

; An entry, a line of the file.
E_TIME          = 11            ; 5: "10:30" or "--:--", after the date
E_REPEAT        = 17            ; 1: - W M Y
E_TEXT          = 19            ; the text, ending in RETURN
TEXT_MAX        = 30            ; its characters
ENTRY_MAX       = E_TEXT + TEXT_MAX + 1

DATE_LEN        = 10            ; 2026-12-29
TIME_LEN        = 5
HEAD_DATE       = 12            ; where the day to open on is
HEAD            = HEAD_DATE + DATE_LEN + 1 ; the first two lines
PAGES_MAX       = 48            ; the most an agenda is long, in pages

LIST_MAX        = 32            ; the entries of a day that are listed
NO_TIME         = $FF           ; after any time

; The month's view: its rows and columns.
VIEW_W          = 38
WEEKS_AT        = 2             ; the first week's row, after the month's
                                ; name and the days'
WEEKS           = 6
NOTE_AT         = WEEKS_AT + WEEKS
DAY_AT          = NOTE_AT + 1   ; the day chosen, in words
MONTH_H         = DAY_AT + 1
CELL_W          = 5             ; a day's cells, from column 1 on
BACK_AT         = 2             ; the arrows beside the month's name
FORTH_AT        = VIEW_W - 3

; Its own commands, in the order of routines.
CM_ADD          = CM_USER
CM_CHANGE       = CM_USER + 1
CM_REMOVE       = CM_USER + 2
CM_BACK         = CM_USER + 3   ; the month before
CM_FORTH        = CM_USER + 4   ; and after
CM_GO_TO        = CM_USER + 5
CM_AGAIN        = CM_USER + 6   ; read the file again
COMMANDS        = 7

MARK            = $4741         ; in the window's V_HELP: an agenda's (init)

        .segment "TAG"

        APPLICATION 1, init, quit, "AGENDA", "LISTBOX", "SCROLLBAR"
list_name       = need_1        ; the tag's names
bar_name        = need_2

        .segment "DATA"

        DOCUMENT_WINDOW window, 0, 1, 40, 22, menu_list, commands, for_file, changed
file        = window + D_FILE
busy        = window + D_BUSY   ; not 0 while the file is read or written
month:      VIEW month_class, 1, 1, VIEW_W, MONTH_H, SF_VISIBLE, CONTROL_OPTIONS | OF_POST_PROCESS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_COMMAND | EV_BROADCAST
list:       LIST_BOX 1, MONTH_H + 1, VIEW_W - 1, 20 - MONTH_H, bar, GF_GROW_SIZE, draw_entry
bar:        SCROLL_BAR VIEW_W, MONTH_H + 1, 1, 20 - MONTH_H, GF_GROW_LO_X | GF_GROW_HI_X | GF_GROW_HI_Y

new_list:   jmp $0000           ; LISTBOX's LB_NEW_LIST, found at init

; The dialog that adds an entry or changes one.
entry_dialog: DIALOG 1, 4, 38, 14, add_title
text_label: LABEL 1, 2, 5, text_text, text_input
text_input: INPUT_LINE 6, 2, 31, TEXT_MAX
date_label: LABEL 1, 4, 5, date_text, date_input
date_input: INPUT_LINE 6, 4, 11, DATE_LEN
time_label: LABEL 19, 4, 5, time_text, time_input
time_input: INPUT_LINE 24, 4, 6, TIME_LEN
often_label: LABEL 1, 6, 7, often_text, often
often:      RADIO_BUTTONS 9, 6, 16, 4, often_items
entry_ok:   BUTTON 8, 11, 9, ok_text, CM_OK, BF_DEFAULT
entry_cancel: BUTTON 20, 11, 9, cancel_text, CM_CANCEL, 0

; The dialog that asks for a day.
day_dialog: DIALOG 8, 7, 24, 8, go_to_title
day_label:  LABEL 2, 2, 5, date_text, day_input
day_input:  INPUT_LINE 8, 2, 11, DATE_LEN
day_ok:     BUTTON 2, 5, 9, ok_text, CM_OK, BF_DEFAULT
day_cancel: BUTTON 12, 5, 9, cancel_text, CM_CANCEL, 0

year:       .byte 127           ; the day chosen: 2027-01-01 in an agenda
month_no:   .byte 1             ; that is new; the month and the day from 1
day:        .byte 1

wrong_line: .byte "Line "
line_digits: .byte "000 of the agenda", KEY_RETURN
            .byte "is not as it should be.", 0

        .segment "RODATA"

agenda_name:    .byte "MY AGENDA", 0
AGENDA_NAME_LEN = * - agenda_name

for_file:                       ; the document window's (DE_)
        .word   read_agenda, write_agenda, file_done, no_agenda
month_class:
        .word   draw_month, month_event, month_set_state
        .word   view_change_bounds, view_valid, view_shutdown

; The windows, each with its views in the order that the arrow key goes
; from one to the next, up to a 0.
views:      .word window, list, bar, month, 0
            .word entry_dialog, text_label, text_input, date_label, date_input
            .word time_label, time_input, often_label, often
            .word entry_ok, entry_cancel, 0
            .word day_dialog, day_label, day_input, day_ok, day_cancel, 0
VIEWS       = * - views

routines:   .word add_entry - 1, change_entry - 1, remove_entry - 1
            .word month_back - 1, month_forth - 1, go_to - 1, read_again - 1
        .assert * - routines = 2 * COMMANDS, error, "routines follow the commands"

; The keys that choose a day, and how.
keys:       .byte KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, '-', '+', KEY_RETURN, KEY_DELETE
KEYS        = * - keys
key_routines: .word day_back - 1, day_forth - 1, week_back - 1, week_forth - 1
            .word month_back - 1, month_forth - 1, key_return - 1, key_delete - 1

menu_list:  .byte 2
            .word file_menu, entry_menu
file_menu:  .word file_title
            .byte 4
            ITEM  CM_SAVE, 's', save_text
            ITEM  CM_AGAIN, 0, again_text
            SEPARATOR
            ITEM  CM_DOC_QUIT, 0, quit_text
entry_menu: .word entry_title
            .byte 7
            ITEM  CM_ADD, 'a', add_text
            ITEM  CM_CHANGE, 'e', change_text
            ITEM  CM_REMOVE, 'd', remove_text
            SEPARATOR
            ITEM  CM_BACK, 'p', back_text
            ITEM  CM_FORTH, 'n', forth_text
            ITEM  CM_GO_TO, 'g', go_to_text

file_title:     .byte "File", 0
save_text:      .byte "Save", 0
again_text:     .byte "Read again", 0
quit_text:      .byte "Quit Agenda", 0
entry_title:    .byte "Entry", 0
add_text:       .byte "Add...", 0
change_text:    .byte "Change...", 0
remove_text:    .byte "Delete...", 0
back_text:      .byte "Previous month", 0
forth_text:     .byte "Next month", 0
go_to_text:     .byte "Go to...", 0
add_title:      .byte " Add ", 0
change_title:   .byte " Change ", 0
go_to_title:    .byte " Go to ", 0
text_text:      .byte "Te~x~t", 0
date_text:      .byte "~D~ate", 0
time_text:      .byte "~T~ime", 0
often_text:     .byte "~R~epeat", 0
once_text:      .byte "Once", 0
week_text:      .byte "Every week", 0
month_text:     .byte "Every month", 0
year_text:      .byte "Every year", 0
ok_text:        .byte "O~K~", 0
cancel_text:    .byte "Cancel", 0
often_items:    .word once_text, week_text, month_text, year_text
often_codes:    .byte "-WMY"
often_end:

no_memory:      .byte "There is not enough memory.", 0
no_whole:       .byte "There is not enough memory", KEY_RETURN
                .byte "for the whole agenda.", 0
no_agenda_text: .byte "The file is not an agenda.", 0
not_read_yet:   .byte "The agenda was not read. Use", KEY_RETURN
                .byte "Read again in the File menu.", 0
no_text:        .byte "The entry needs a text.", 0
wrong_date:     .byte "Type the date as 2027-01-31,", KEY_RETURN
                .byte "from 1901 to 2099.", 0
wrong_time:     .byte "Type the time as 09:30,", KEY_RETURN
                .byte "or leave it empty.", 0
day_full:       .byte "This day has no room for more.", 0
remove_ask:     .byte "Delete this entry?", 0
remove_all_ask: .byte "Delete this entry, on all", KEY_RETURN
                .byte "the days it comes back?", 0
new_text:       .byte "No agenda on the disk: a new one", 0

mark_line:      .byte "64:AGENDA 1", KEY_RETURN
        .assert * - mark_line = HEAD_DATE, error, "the date after the first line"

day_names:      .byte "Mo   Tu   We   Th   Fr   Sa   Su", 0

; The names, each at its place in the texts.
.define DAYS mon, tue, wed, thu, fri, sat, sun
.define MONTHS jan, feb, mar, apr, may, jun, jul, aug, sep, oct, nov, dec_
days_lo:    .lobytes DAYS
days_hi:    .hibytes DAYS
months_lo:  .lobytes MONTHS
months_hi:  .hibytes MONTHS
mon:        .byte "Monday", 0
tue:        .byte "Tuesday", 0
wed:        .byte "Wednesday", 0
thu:        .byte "Thursday", 0
fri:        .byte "Friday", 0
sat:        .byte "Saturday", 0
sun:        .byte "Sunday", 0
jan:        .byte "January", 0
feb:        .byte "February", 0
mar:        .byte "March", 0
apr:        .byte "April", 0
may:        .byte "May", 0
jun:        .byte "June", 0
jul:        .byte "July", 0
aug:        .byte "August", 0
sep:        .byte "September", 0
oct:        .byte "October", 0
nov:        .byte "November", 0
dec_:       .byte "December", 0

month_days: .byte 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31
; What a month adds to a day's place in the week (weekday).
month_adds: .byte 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4

; The day's entries for LISTBOX: each one's text is empty, and its address
; tells which one it is; draw_entry puts it in the row.
entries:
        .repeat LIST_MAX, i
        .word   empty + i
        .endrepeat

        .segment "BSS"

empty:      .res LIST_MAX       ; always 0
owner:      .res 1
changed:    .res 1              ; not 0: not saved
is_new:     .res 1              ; not 0: there was no file
block:      .res 2              ; the text's handle; high byte 0: none
length:     .res 2              ; and its length; 0 while it is read
pinned:     .res 1              ; not 0 while the drive reads or writes it
end_day:    .res 1              ; the month's last day
first_at:   .res 1              ; the weekday of its first, 0 Monday
marks:      .res 32             ; by day: not 0 when it has entries

; The day's entries, in the order of their times.
count:      .res 1
off_lo:     .res LIST_MAX       ; where each is in the text
off_hi:     .res LIST_MAX
hours:      .res LIST_MAX       ; its time, or NO_TIME
minutes:    .res LIST_MAX

; The entry looked at.
e_year:     .res 1
e_month:    .res 1
e_day:      .res 1
start:      .res 1              ; the first day it is on this month, or 0
step:       .res 1              ; 7 when it is on others a week on, or 0
hour:       .res 1
minute:     .res 1

entry:      .res ENTRY_MAX      ; an entry put together from the dialog
entry_len:  .res 1
at:         .res 2              ; the one changed or deleted, in the text
changing:   .res 1              ; not 0: the dialog changes the one at at
number:     .res 1
row:        .res 1
column:     .res 1
cell_day:   .res 1

; Over the code of init, which is done once.
commands    = init              ; 32: the window's command set, which the
                                ; desktop fills as it opens the window

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts the agenda: builds its window and dialogs, opens the window and
; has the file read. When an agenda runs already that one comes forward and
; this one ends: two of them would save over each other.
;
; @param A  its owner
; @param X  the drive of an agenda FILER opens, its name in doc_name; 0:
;           none, and it is the user's own
; ------------------------------------------------------------------------
init:
        sta     owner
        txa
        bne     @drive
        ldx     #AGENDA_NAME_LEN - 1
@name:
        lda     agenda_name,x
        sta     doc_name,x
        dex
        bpl     @name
        lda     SYSTEM_DRIVE
@drive:
        pha
        ldx     #DOC_NAME_MAX           ; kept: doc_name is another's soon
@keep:
        lda     doc_name,x
        sta     window + D_CHOSEN,x
        dex
        bpl     @keep

        lda     #<list_name
        ldx     #>list_name
        jsr     widget_find
        sta     r2
        stx     r2 + 1
        WIDGET_CLASS list + V_CLASS, LISTBOX_CLASS
        WIDGET_ENTRY new_list, LB_NEW_LIST
        lda     #<bar_name
        ldx     #>bar_name
        jsr     widget_find
        WIDGET_CLASS bar + V_CLASS, SCROLLBAR_CLASS
        lda     #$FF                    ; no row of an empty list is focused
        sta     list + LB_FOCUSED
        sta     list + LB_FOCUSED + 1
        lda     #<MARK
        sta     window + V_HELP
        lda     #>MARK
        sta     window + V_HELP + 1
        jmp     build
        .assert * - init >= 32, error, "init is too short for the variables over it"

; ------------------------------------------------------------------------
; The rest of init: the windows put together from their views (views), and
; the agenda's opened. D_DRIVE stays 0 for doc_open, which would read the
; file before it is known that no other agenda runs.
; ------------------------------------------------------------------------
build:
        ldx     #0
@window:
        jsr     next_view
        sta     self
        lda     views - 1,x
        sta     self + 1
        txa
        pha
        jsr     window_init
        pla
        tax
@view:
        lda     views + 1,x             ; (none is in page 0)
        beq     @last
        jsr     next_view
        sta     target
        lda     views - 1,x
        sta     target + 1
        txa
        pha
        jsr     insert
        pla
        tax
        bne     @view                   ; always
@last:
        inx
        inx
        cpx     #VIEWS
        bne     @window

        lda     #<month
        ldx     #>month
        jsr     select_view
        jsr     on_window
        jsr     look
        ldy     owner
        jsr     doc_open
        jsr     other_agenda
        bcc     @only
        pla
        lda     #<select
        ldx     #>select
        jsr     target_call
        ldy     owner
        jmp     app_quit
@only:
        pla
        sta     window + D_DRIVE
        lda     #EV_COMMAND
        ldx     #CM_DOCUMENT
        jmp     send_message            ; self is the window

next_view:                              ; A its low byte, X past it
        lda     views,x
        inx
        inx
        rts

on_window:
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        rts

; ------------------------------------------------------------------------
; Looks for the window of another agenda that runs.
;
; @param self   the window, on the desktop
; @return C     set when there is one: target
; ------------------------------------------------------------------------
other_agenda:
        lda     window + V_OWNER
        sta     r0
        lda     window + V_OWNER + 1
        sta     r0 + 1
        ldy     #G_FIRST + 1
@next:
        lda     (r0),y                  ; the first, then each one's V_NEXT
        beq     @none
        tax
        dey
        lda     (r0),y
        sta     r0
        stx     r0 + 1
        cmp     #<window
        bne     @other
        cpx     #>window
        beq     @behind
@other:
        ldy     #V_HELP
        lda     (r0),y
        cmp     #<MARK
        bne     @behind
        iny
        lda     (r0),y
        cmp     #>MARK
        bne     @behind
        lda     r0
        sta     target
        stx     target + 1
        sec
        rts
@behind:
        ldy     #V_NEXT + 1
        bne     @next                   ; always
@none:
        clc
        rts

; ========================================================================
; Dates.
; ========================================================================

; ------------------------------------------------------------------------
; Gives the weekday of a date.
;
; @param A  the year, from 1900
; @param X  the month, from 1
; @param Y  the day
; @return A  0 for Monday to 6
; ------------------------------------------------------------------------
weekday:
        sty     number
        cpx     #3                      ; January and February count with
        bcs     @year                   ; the year before, so that the leap
        sbc     #0                      ; day is at its end (C clear: 1 less)
@year:
        pha
        lsr     a
        lsr     a
        sta     cell_day
        pla
        clc
        adc     cell_day
        adc     month_adds - 1,x        ; at most 199 + 49 + 6
        jsr     @modulo
        clc
        adc     number
@modulo:
        sec
@less:
        sbc     #7
        bcs     @less
        adc     #7
        rts

; ------------------------------------------------------------------------
; Gives a month's last day.
;
; @param A  the year, from 1900
; @param X  the month, from 1; kept
; @return A
; ------------------------------------------------------------------------
last_day:
        cpx     #2
        bne     @table
        and     #3
        bne     @table
        lda     #29
        rts
@table:
        lda     month_days - 1,x
        rts

; ------------------------------------------------------------------------
; Reads a date, 2026-12-29, into e_year, e_month and e_day.
;
; @param r3  the text
; @return C  set when it is no date; else Y is after it
; ------------------------------------------------------------------------
read_date:
        ldy     #0
        jsr     two_digits
        bcs     no_date
        cmp     #19
        beq     @before
        cmp     #20
        bne     no_date_c
        lda     #100
        .byte   $2C                     ; bit abs: skips the lda
@before:
        lda     #0
        sta     e_year
        jsr     two_digits
        bcs     no_date
        adc     e_year
        beq     no_date_c               ; 1900
        sta     e_year
        jsr     dash
        bne     no_date_c
        jsr     two_digits
        bcs     no_date
        beq     no_date_c
        cmp     #13
        bcs     no_date
        sta     e_month
        jsr     dash
        bne     no_date_c
        jsr     two_digits
        bcs     no_date
        beq     no_date_c
        sta     e_day
        lda     e_year
        ldx     e_month
        jsr     last_day
        cmp     e_day
        bcc     no_date_c
        clc
        rts
no_date_c:
        sec
no_date:
        rts

dash:
        lda     (r3),y
        iny
        cmp     #'-'
        rts

; ------------------------------------------------------------------------
; Reads a number of two digits.
;
; @param r3  the text, Y the number's place
; @return A  the number, Z for it; C set when it is none. Y after it
; ------------------------------------------------------------------------
two_digits:
        jsr     @digit
        bcs     @none
        sta     number
        asl     a
        asl     a
        adc     number                  ; (C clear)
        asl     a
        sta     number
        jsr     @digit
        bcs     @none
        adc     number
        cmp     #100                    ; C clear, and Z not for it
        ora     #0
@none:
        rts
@digit:
        lda     (r3),y
        iny
        sec
        sbc     #'0'
        cmp     #10
        rts

; ------------------------------------------------------------------------
; Writes the day chosen, 2026-12-29.
;
; @param r3  where to
; ------------------------------------------------------------------------
write_date:
        ldy     #0
        lda     #19
        ldx     year
        cpx     #100
        bcc     @century
        lda     #20
@century:
        jsr     put_two
        lda     year
        cmp     #100
        bcc     @year
        sbc     #100
@year:
        jsr     put_two
        jsr     put_dash
        lda     month_no
        jsr     put_two
        jsr     put_dash
        lda     day
put_two:
        jsr     tens
        pha
        txa
        jsr     @put
        pla
@put:
        ora     #'0'
        .byte   $2C                     ; bit abs: skips the lda
put_dash:
        lda     #'-'
        sta     (r3),y
        iny
        rts

; ------------------------------------------------------------------------
; Parts a number under 100: X its tens, A its ones.
; ------------------------------------------------------------------------
tens:
        ldx     #$FF
        sec
@ten:
        inx
        sbc     #10
        bcs     @ten
        adc     #10
        rts

; ========================================================================
; The entries.
; ========================================================================

; ------------------------------------------------------------------------
; Locks the text, r2 then its address (changes r0 to r3); let_go unlocks
; it, but not while the drive reads into it or writes from it (pinned).
; Both do nothing while there is none.
; ------------------------------------------------------------------------
hold:
        ldx     block + 1
        beq     @none
        lda     block
        jsr     mem_lock
        sta     r2
        stx     r2 + 1
@none:
        rts

unpin:                                  ; the drive is done with it
        lda     #0
        sta     pinned
let_go:
        lda     pinned
        bne     @none
        ldx     block + 1
        beq     @none
        lda     block
        jmp     mem_unlock
@none:
        rts

; ------------------------------------------------------------------------
; Checks a line that is to be an entry.
;
; @param r3  the line
; @return C  set when it is not one; else Y is its length, its RETURN too
; ------------------------------------------------------------------------
check_entry:
        jsr     read_date
        bcs     @wrong
        jsr     @space
        bne     @bad
        jsr     check_time
        bcs     @wrong
        jsr     @space
        bne     @bad
        lda     (r3),y
        iny
        ldx     #often_end - often_codes - 1
@often:
        cmp     often_codes,x
        beq     @known
        dex
        bpl     @often
        bmi     @bad                    ; always
@known:
        jsr     @space
        bne     @bad
        .assert E_TEXT = E_REPEAT + 2, error, "check_entry's Y"
        lda     (r3),y                  ; a text of 1 to TEXT_MAX
        cmp     #KEY_RETURN
        beq     @bad
@char:
        lda     (r3),y
        iny
        cmp     #KEY_RETURN
        beq     @good
        cpy     #ENTRY_MAX
        bcc     @char
@bad:
        sec
@wrong:
        rts
@good:
        clc
        rts
@space:
        lda     (r3),y
        iny
        cmp     #' '
        rts

; ------------------------------------------------------------------------
; Reads a time, 10:30 or --:--, into hour and minute.
;
; @param r3  the text, Y the time's place
; @return C  set when it is none; else Y is after it
; ------------------------------------------------------------------------
check_time:
        lda     (r3),y
        cmp     #'-'
        beq     @without
        jsr     two_digits
        bcs     @wrong
        cmp     #24
        bcs     @wrong
        sta     hour
        lda     (r3),y
        iny
        cmp     #':'
        bne     @bad
        jsr     two_digits
        bcs     @wrong
        sta     minute
        cmp     #60                     ; C set when it is none
@wrong:
        rts
@without:
        lda     #NO_TIME
        sta     hour
        sta     minute
        ldx     #TIME_LEN - 1
@char:
        lda     (r3),y
        iny
        cmp     none_text,x
        bne     @bad
        dex
        bpl     @char
        clc
        rts
@bad:
        sec
        rts

        .segment "RODATA"
none_text:      .byte "--:--"           ; the same from its end
        .segment "CODE"

; ------------------------------------------------------------------------
; Looks at all entries: marks the days of the month chosen that have some,
; and lists those of the day chosen. look_day does so for another day of
; the same month, and only when it is marked.
; ------------------------------------------------------------------------
look_day:
        lda     #0
        sta     count
        ldx     day
        lda     marks,x
        bne     look
        rts
look:
        lda     year
        ldx     month_no
        jsr     last_day
        sta     end_day
        lda     year
        ldy     #1
        jsr     weekday
        sta     first_at
        lda     #0
        sta     count
        ldx     #31
@clear:
        sta     marks,x
        dex
        bpl     @clear
        lda     length + 1
        ora     length
        beq     @done                   ; none, or it is being read
        jsr     hold
        jsr     to_entries
@entry:
        jsr     at_end
        bcs     @end
        jsr     on_days
        jsr     mark_days
        jsr     past_entry
        jmp     @entry
@end:
        jmp     let_go
@done:
        rts

; ------------------------------------------------------------------------
; r3 at the first entry, r1 at the text's end (r2 the text); at_end tells
; whether there r3 is; past_entry has it at the entry after this one.
; ------------------------------------------------------------------------
to_entries:
        lda     r2
        clc
        adc     length
        sta     r1
        lda     r2 + 1
        adc     length + 1
        sta     r1 + 1
        lda     #HEAD
to_byte:                                ; r3 at the text's byte A
        ldx     #0
to_offset:                              ; or A, X its high byte
        clc
        adc     r2
        sta     r3
        txa
        adc     r2 + 1
        sta     r3 + 1
        rts

at_end:                                 ; C set at the end
        lda     r3
        cmp     r1
        lda     r3 + 1
        sbc     r1 + 1
        rts

past_entry:
        jsr     entry_length
add_y:                                  ; r3 Y bytes on
        tya
        clc
        adc     r3
        sta     r3
        bcc     @done
        inc     r3 + 1
@done:
        rts

entry_length:                           ; Y the entry's at r3, its RETURN too
        ldy     #E_TEXT
@char:
        lda     (r3),y
        iny
        cmp     #KEY_RETURN
        bne     @char
        rts

; ------------------------------------------------------------------------
; Works out on which days of the month chosen an entry is.
;
; @param r3      the entry
; @return start  the first, or 0 for none
; @return step   7 when it is on every seventh from there, or 0
; ------------------------------------------------------------------------
on_days:
        jsr     read_date
        ldy     #0
        sty     start
        sty     step
        lda     e_year                  ; its month against the one chosen
        cmp     year
        bne     @compared
        lda     e_month
        cmp     month_no
@compared:
        beq     @same
        bcs     @done                   ; it begins later
        ldy     #1                      ; Y: it began in an earlier one
@same:
        tya
        pha
        ldy     #E_REPEAT
        lda     (r3),y
        tax
        pla
        tay
        cpx     #'M'
        beq     @on_day
        bcs     @year                   ; Y, or W
        tya                             ; once: only in its own month
        bne     @done
@on_day:
        lda     end_day                 ; a month without that day has none
        cmp     e_day
        bcc     @done
        lda     e_day
@start:
        sta     start
@done:
        rts
@year:
        cpx     #'W'
        beq     @week
        lda     e_month
        cmp     month_no
        beq     @on_day
        rts
@week:
        lda     #7
        sta     step
        lda     e_day
        cpy     #0
        beq     @start
        tay                             ; since earlier: its weekday's first
        lda     e_year
        ldx     e_month
        jsr     weekday
        sec
        sbc     first_at
        bcs     @first
        adc     #7
@first:
        adc     #0                      ; 1 more: C is set either way
        sta     start
        rts

; ------------------------------------------------------------------------
; Marks the days an entry is on, and lists it when the day chosen is one.
;
; @param r3  the entry; start and step
; ------------------------------------------------------------------------
mark_days:
        ldx     start
        beq     @done
@day:
        lda     #1
        sta     marks,x
        cpx     day
        bne     @next
        txa
        pha
        jsr     list_entry
        pla
        tax
@next:
        lda     step
        beq     @done
        txa
        clc
        adc     #7
        tax
        cmp     end_day
        bcc     @day
        beq     @day
@done:
        rts

; ------------------------------------------------------------------------
; Puts an entry in the day's list, after those of an earlier time or the
; same. A list that is full stays as it is.
;
; @param r3  the entry
; ------------------------------------------------------------------------
list_entry:
        ldy     #E_TIME
        jsr     check_time
        ldx     count
        cpx     #LIST_MAX
        bcs     @done
        inc     count
@place:                                 ; X: the place that is free
        cpx     #0
        beq     @here
        lda     minutes - 1,x
        cmp     minute
        lda     hours - 1,x
        sbc     hour
        bcc     @here
        lda     minutes - 1,x           ; the same time: after it
        eor     minute
        bne     @later
        lda     hours - 1,x
        cmp     hour
        beq     @here
@later:
        lda     minutes - 1,x
        sta     minutes,x
        lda     hours - 1,x
        sta     hours,x
        lda     off_lo - 1,x
        sta     off_lo,x
        lda     off_hi - 1,x
        sta     off_hi,x
        dex
        bpl     @place                  ; always
@here:
        lda     minute
        sta     minutes,x
        lda     hour
        sta     hours,x
        lda     r3
        sec
        sbc     r2
        sta     off_lo,x
        lda     r3 + 1
        sbc     r2 + 1
        sta     off_hi,x
@done:
        rts

; ------------------------------------------------------------------------
; Puts entry (entry_len) at the text's end.
;
; @return C  set when there is no memory for it: the text is as it was
; ------------------------------------------------------------------------
put_entry:
        lda     block + 1
        sta     r1 + 1
        lda     block
        sta     r1
        lda     length
        clc
        adc     entry_len
        tay
        lda     length + 1
        adc     #0
        tax
        cpx     #PAGES_MAX              ; what can be read again
        bcs     @done
        tya
        jsr     mem_set_size
        bcs     @done
        jsr     hold
        jsr     to_entries              ; r1: the end until now
        ldy     #0
@char:
        lda     entry,y
        sta     (r1),y
        iny
        cpy     entry_len
        bne     @char
        tya
        clc
        adc     length
        sta     length
        bcc     @let_go
        inc     length + 1
@let_go:
        jsr     let_go
        lda     #1
        sta     changed
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Takes the entry at at out of the text.
; ------------------------------------------------------------------------
take_entry:
        jsr     hold
        jsr     to_entries
        lda     at                      ; r3: the entry, r0: the next one
        ldx     at + 1
        jsr     to_offset
        jsr     entry_length
        sty     entry_len
        tya
        clc
        adc     r3
        sta     r0
        lda     r3 + 1
        adc     #0
        sta     r0 + 1
        ldy     #0
@char:
        lda     r0
        cmp     r1
        lda     r0 + 1
        sbc     r1 + 1
        bcs     @moved
        lda     (r0),y
        sta     (r3),y
        inc     r0
        bne     @to
        inc     r0 + 1
@to:
        inc     r3
        bne     @char
        inc     r3 + 1
        bne     @char                   ; always
@moved:
        jsr     let_go
        lda     length
        sec
        sbc     entry_len
        sta     length
        bcs     @length
        dec     length + 1
@length:
        lda     #1
        sta     changed
        ; fall through

; ------------------------------------------------------------------------
; Makes the handle as large as the text; that does not fail, but for one
; more byte (C).
; ------------------------------------------------------------------------
fit_block:
        lda     block
        sta     r1
        lda     block + 1
        sta     r1 + 1
        lda     length
        ldx     length + 1
        jmp     mem_set_size

; ========================================================================
; The file (DE_).
; ========================================================================

; ------------------------------------------------------------------------
; The agenda goes, and its memory: one is to be read, or its reading was
; stopped.
; ------------------------------------------------------------------------
no_agenda:
        jsr     drop_text
        jmp     refresh

drop_text:
        ldx     block + 1
        beq     @none
        lda     block
        jsr     mem_dispose_handle
@none:
        lda     #0
        sta     block + 1
        sta     length
        sta     length + 1
        sta     changed
        sta     is_new
        sta     pinned
        rts

; ------------------------------------------------------------------------
; The file is to be read: into a handle as large as the memory that is
; free allows, held until it is done. It is not shown meanwhile (length 0).
;
; @return C  set when there is no memory, A/X a text that says so
; ------------------------------------------------------------------------
read_agenda:
        jsr     drop_text
        jsr     refresh
        jsr     mem_largest             ; X: the pages to be had as it is
        cpx     #PAGES_MAX
        bcc     @pages
        ldx     #PAGES_MAX
@pages:
        stx     number
        txa
        bne     @take
        inc     number                  ; a page at least
@take:
        lda     #0
        ldx     number
        ldy     owner
        jsr     mem_new_handle
        bcc     @room
        dec     number
        bne     @take
        lda     #<no_memory
        ldx     #>no_memory
        rts                             ; (C set)
@room:
        sta     block
        stx     block + 1
        lda     #0
        ldx     number
give_text:
        sta     file + RQ_LENGTH
        stx     file + RQ_LENGTH + 1
        jsr     hold
        lda     r2
        sta     file + RQ_DATA
        lda     r2 + 1
        sta     file + RQ_DATA + 1
        lda     #1
        sta     pinned
        clc
        rts

; ------------------------------------------------------------------------
; The agenda is to be written: the text as it is, with the day chosen as
; the one to open on, held until it is done.
; ------------------------------------------------------------------------
write_agenda:
        jsr     hold
        jsr     head_date
        jsr     write_date
        jsr     let_go
        lda     length
        ldx     length + 1
        jmp     give_text

head_date:                              ; r3 at the day to open on
        lda     #HEAD_DATE
        jmp     to_byte

; ------------------------------------------------------------------------
; The file is read or written, or could not be. One that is not there is a
; new agenda; one that does not read in every line is no agenda, and it is
; said which line: nothing of it is kept, so it is not saved over.
;
; @return C    clear: there are no parts
; @return A/X  what is wrong with the file, or X 0
; ------------------------------------------------------------------------
file_done:
        lda     busy
        cmp     #IO_READ
        beq     @read
        lda     file + RQ_ERROR
        bne     @failed
        sta     is_new
@failed:
        jsr     unpin
        jmp     @right
@read:
        lda     file + RQ_ERROR
        beq     @whole
        cmp     #IO_NO_FILE
        beq     new_agenda
        cmp     #IO_TOO_LONG
        beq     @too_long
        jsr     drop_text               ; the window says why
@right:
        ldx     #0
        clc
        rts
@too_long:
        lda     #<no_whole
        ldx     #>no_whole
@wrong:
        pha
        txa
        pha
        jsr     drop_text
        pla
        tax
        pla
        clc
        rts

@whole:
        lda     file + RQ_ACTUAL
        sta     length
        lda     file + RQ_ACTUAL + 1
        sta     length + 1
        jsr     unpin
        jsr     fit_block
        jsr     end_line
        lda     #<no_memory
        ldx     #>no_memory
        bcs     @wrong
        jsr     check_text
        bcs     @wrong
        jsr     refresh
        jmp     @right

; ------------------------------------------------------------------------
; There is no file yet: the two first lines.
; ------------------------------------------------------------------------
new_agenda:
        lda     #HEAD
        sta     length
        jsr     unpin
        jsr     fit_block
        jsr     hold
        ldy     #HEAD_DATE - 1
@char:
        lda     mark_line,y
        sta     (r2),y
        dey
        bpl     @char
        ldy     #HEAD - 1
        lda     #KEY_RETURN
        sta     (r2),y
        jsr     let_go                  ; (the day is put in as it is saved)
        lda     #1
        sta     is_new
        lda     #0
        sta     file + RQ_ERROR         ; the window: it is read
        jsr     refresh
        ldx     #0
        clc
        rts

; ------------------------------------------------------------------------
; Puts a RETURN at the text's end if there is none (a file from NOTEPAD).
;
; @return C  set when there is no memory for it
; ------------------------------------------------------------------------
end_line:
        lda     length
        ora     length + 1
        beq     @done                   ; empty: check_text says so
        jsr     hold_last
        lda     (r1),y
        pha
        jsr     let_go
        pla
        cmp     #KEY_RETURN
        beq     @done
        inc     length
        bne     @more
        inc     length + 1
@more:
        jsr     fit_block
        bcs     @full
        jsr     hold_last
        lda     #KEY_RETURN
        sta     (r1),y
        jsr     let_go
@done:
        clc
@full:
        rts

hold_last:                              ; the text held, r1 at its last byte,
        jsr     hold                    ; Y 0
        jsr     to_entries
        ldy     #0
        lda     r1
        bne     @low
        dec     r1 + 1
@low:
        dec     r1
        rts

; ------------------------------------------------------------------------
; Checks a text that was read, in every line, and chooses its day.
;
; @return C  set when it is no agenda: A/X a text that says so
; ------------------------------------------------------------------------
check_text:
        lda     length + 1
        bne     @long
        lda     length
        cmp     #HEAD
        bcc     @none
@long:
        jsr     hold
        ldy     #HEAD_DATE - 1
@char:
        lda     (r2),y
        cmp     mark_line,y
        bne     @no_mark
        dey
        bpl     @char
        jsr     first_line
        jsr     next_line
        jsr     head_date
        jsr     read_date
        bcs     @line
        lda     (r3),y
        cmp     #KEY_RETURN
        bne     @line
        lda     e_year
        sta     year
        lda     e_month
        sta     month_no
        lda     e_day
        sta     day
        jsr     to_entries
@entry:
        jsr     at_end
        bcs     @right
        jsr     next_line
        jsr     check_entry
        bcs     @line
        jsr     add_y
        jmp     @entry
@right:
        jsr     let_go
        clc
        rts
@line:
        jsr     let_go
        lda     #<wrong_line
        ldx     #>wrong_line
        sec
        rts
@no_mark:
        jsr     let_go
@none:
        lda     #<no_agenda_text
        ldx     #>no_agenda_text
        sec
        rts

; ------------------------------------------------------------------------
; Counts lines, in digits: first_line is at the first, next_line at the
; next.
; ------------------------------------------------------------------------
first_line:
        ldx     #2
        lda     #'0'
@digit:
        sta     line_digits,x
        dex
        bpl     @digit
        ; fall through
next_line:
        ldx     #2
@digit:
        inc     line_digits,x
        lda     line_digits,x
        cmp     #'9' + 1
        bne     @done
        lda     #'0'
        sta     line_digits,x
        dex
        bpl     @digit
@done:
        rts

; ========================================================================
; The window.
; ========================================================================

; ------------------------------------------------------------------------
; Shows the month and the day's entries, all looked at again; show_day for
; another day of the same month.
; ------------------------------------------------------------------------
refresh:
        jsr     look
        jmp     show
show_day:
        jsr     look_day
show:
        lda     #<month
        ldx     #>month
        jsr     draw_view_of
        lda     count                   ; empty as it was: nothing to draw
        ora     list + LB_COUNT
        beq     @done
        lda     #<list
        sta     target
        lda     #>list
        sta     target + 1
        lda     #<@list
        ldx     #>@list
        jmp     target_call
@list:
        lda     #<entries
        sta     r1
        lda     #>entries
        sta     r1 + 1
        lda     count
        ldx     #0
        jsr     new_list
        lda     count
        bne     @done
        lda     #$FF                    ; no row is focused
        sta     list + LB_FOCUSED
        sta     list + LB_FOCUSED + 1
        jmp     draw_view
@done:
        rts

; ------------------------------------------------------------------------
; A row of the list (LB_DETAIL): the entry's time, if it has one, and its
; text.
;
; @param r0  the item's text, in empty
; @param A   what to add to the codes
; ------------------------------------------------------------------------
draw_entry:
        sta     number
        lda     r0
        sec
        sbc     #<empty
        tax
        lda     off_lo,x
        pha
        lda     off_hi,x
        pha
        jsr     hold
        pla
        tax
        pla
        jsr     to_offset
        ldx     buf_at
        ldy     #E_TIME
        lda     (r3),y
        cmp     #'-'
        beq     @text
@time:
        lda     (r3),y
        jsr     @put
        cpy     #E_TIME + TIME_LEN
        bne     @time
@text:
        lda     buf_at
        clc
        adc     #TIME_LEN + 1
        tax
        ldy     #E_TEXT
@char:
        lda     (r3),y
        cmp     #KEY_RETURN
        beq     @end
        jsr     @put
        bne     @char                   ; always
@end:
        jmp     let_go
@put:
        ora     number
        sta     buf_code,x
        inx
        iny
        rts

; ------------------------------------------------------------------------
; Draws the month: its name between the arrows, the days' names, six
; weeks, a line that says when the agenda is new, and the day chosen.
; ------------------------------------------------------------------------
draw_month:
        lda     #0
        sta     row
@row:
        lda     #0
        sta     buf_at
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
        ldy     #VIEW_W
        jsr     buf_fill
        jsr     @fill
        lda     #0
        ldx     row
        ldy     #VIEW_W
        jsr     write_row
        inc     row
        lda     row
        cmp     #MONTH_H
        bne     @row
        rts

@fill:
        ldx     row
        beq     @name
        dex
        beq     @names
        cpx     #NOTE_AT - 1
        beq     @note
        bcs     @day
        jmp     draw_week
@day:
        jmp     draw_day

@names:
        lda     #2
        sta     buf_at
        lda     #<day_names
        ldx     #>day_names
        jmp     put_light

@note:
        lda     is_new
        beq     @none
        lda     #1
        sta     buf_at
        lda     #<new_text
        ldx     #>new_text
        jmp     put_light
@none:
        rts

@name:
        lda     #CH_ARROWLEFT
        sta     buf_code + BACK_AT
        lda     #CH_ARROWRIGHT
        sta     buf_code + FORTH_AT
        lda     #COLOR_WHITE
        sta     buf_color + BACK_AT
        sta     buf_color + FORTH_AT
        jsr     month_name
        sta     r1
        stx     r1 + 1
        jsr     strlen
        eor     #$FF                    ; in the middle, 5 for the year
        sec
        adc     #VIEW_W - 5
        lsr     a
        sta     buf_at
        jsr     month_name
        jsr     put_white
        inc     buf_at
        lda     #<e_text
        sta     r3
        lda     #>e_text
        sta     r3 + 1
        jsr     write_date              ; the year is its start
        lda     #0
        sta     e_text + 4
        lda     #<e_text
        ldx     #>e_text
put_white:
        ldy     #COLOR_WHITE
        .byte   $2C                     ; bit abs: skips the ldy
put_light:
        ldy     #COLOR_LIGHTBLUE
        sta     r0
        stx     r0 + 1
        tya
        tax
        lda     #0
        jmp     buf_text

month_name:
        ldx     month_no
        lda     months_lo - 1,x
        pha
        lda     months_hi - 1,x
        tax
        pla
        rts

e_text      = entry             ; no dialog is open while it is used, as
                                ; the entry is put together after it

; ------------------------------------------------------------------------
; A week: X its number and WEEKS_AT - 1.
; ------------------------------------------------------------------------
draw_week:
        dex                             ; its first day: 7 for each before,
        txa                             ; less those of the month before
        sta     cell_day
        asl     a
        asl     a
        asl     a
        sec
        sbc     cell_day
        sec
        sbc     first_at
        sta     cell_day
        ldx     #1                      ; the cell's column
@day:
        inc     cell_day
        lda     cell_day
        beq     @next
        bmi     @next
        cmp     end_day
        beq     @in
        bcs     @done
@in:
        stx     column
        ldy     #COLOR_LIGHTBLUE        ; with entries: white
        tax
        lda     marks,x
        beq     @color
        ldy     #COLOR_WHITE
@color:
        txa
        jsr     tens
        sty     number
        ldy     column
        ora     #'0'
        sta     buf_code + 2,y
        txa
        beq     @ones
        ora     #'0'
        sta     buf_code + 1,y
@ones:
        lda     number
        sta     buf_color + 1,y
        sta     buf_color + 2,y
        lda     cell_day
        cmp     day
        bne     @drawn
        jsr     @chosen
@drawn:
        ldx     column
@next:
        txa
        clc
        adc     #CELL_W
        tax
        cpx     #1 + 7 * CELL_W
        bne     @day
@done:
        rts

        ; The day chosen: four cells reversed, white while the month has
        ; the focus.
@chosen:
        lda     month + V_STATE
        and     #SF_FOCUSED
        beq     @light
        lda     #COLOR_WHITE
        .byte   $2C                     ; bit abs: skips the lda
@light:
        lda     #COLOR_LIGHTBLUE
        sta     number
        ldx     #4
@cell:
        lda     buf_code,y
        ora     #REVERSED
        sta     buf_code,y
        lda     number
        sta     buf_color,y
        iny
        dex
        bne     @cell
        rts

; ------------------------------------------------------------------------
; The day chosen: Tuesday 29 December.
; ------------------------------------------------------------------------
draw_day:
        lda     #1
        sta     buf_at
        lda     year
        ldx     month_no
        ldy     day
        jsr     weekday
        tay
        lda     days_lo,y
        ldx     days_hi,y
        jsr     put_white
        inc     buf_at
        lda     day
        jsr     tens
        ldy     buf_at
        pha
        txa
        beq     @ones
        jsr     @put
@ones:
        pla
        jsr     @put
        iny
        sty     buf_at
        jsr     month_name
        jmp     put_white
@put:
        ora     #'0'
        sta     buf_code,y
        lda     #COLOR_WHITE
        sta     buf_color,y
        iny
        rts

; ------------------------------------------------------------------------
; The month gets or loses the focus: the day chosen shows it.
; ------------------------------------------------------------------------
month_set_state:
        pha
        jsr     view_set_state
        pla
        cmp     #SF_FOCUSED
        bne     @done
        jmp     draw_view
@done:
        rts

; ------------------------------------------------------------------------
; The month's events. It takes what the list leaves as well
; (OF_POST_PROCESS): the commands, and the keys that choose a day.
; ------------------------------------------------------------------------
month_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     click
        cmp     #EV_KEY_DOWN
        beq     @key
        cmp     #EV_COMMAND
        beq     @command
        cmp     #EV_BROADCAST
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_LIST_ITEM_SELECTED
        bne     @done
        jmp     change_entry

@key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        lda     event + EVENT_CODE
        ldx     #KEYS - 1
@find:
        cmp     keys,x
        beq     @found
        dex
        bpl     @find
@done:
        rts
@found:
        txa
        asl     a
        tax
        lda     key_routines + 1,x
        pha
        lda     key_routines,x
        pha
        jmp     clear_event

@command:
        lda     event + EVENT_COMMAND
        cmp     #CM_SAVE
        beq     @save
        sec
        sbc     #CM_ADD
        cmp     #COMMANDS
        bcs     @done
        asl     a
        tax
        lda     routines + 1,x
        pha
        lda     routines,x
        pha
        cpx     #2 * (CM_AGAIN - CM_ADD)
        beq     @done                   ; its event goes on to the window
        jmp     clear_event
        ; An agenda that was not read is not saved, and without a name the
        ; window would ask for one.
@save:
        jsr     may_change
        bcc     @done
        jmp     clear_event

; ------------------------------------------------------------------------
; A click: on an arrow the month before or after, on a day that day; a
; double click adds an entry to it.
; ------------------------------------------------------------------------
click:
        jsr     mouse_rel
        jsr     clear_kept
        lda     rel_y
        beq     @arrows
        sec
        sbc     #WEEKS_AT
        bcc     @done
        cmp     #WEEKS
        bcs     @done
        sta     number                  ; 7 days for each week before
        asl     a
        asl     a
        asl     a
        sbc     number                  ; (C clear: 1 less,
        clc
        adc     #1                      ; and put back)
        sec
        sbc     first_at
        sta     number
        lda     rel_x                   ; and the column's
        beq     @first
        sec
        sbc     #1
@first:
        ldx     #0
@column:
        inx
        sec
        sbc     #CELL_W
        bcs     @column
        cpx     #8
        bcs     @done
        txa
        clc
        adc     number
        beq     @done
        bmi     @done
        cmp     end_day
        beq     @day
        bcs     @done
@day:
        sta     day
        jsr     show_day
        lda     buttons
        and     #BUTTON_DOUBLE
        beq     @done
        jmp     add_entry
@arrows:
        lda     rel_x
        cmp     #BACK_AT + 3
        bcc     @back
        cmp     #FORTH_AT - 2
        bcc     @done
        jmp     month_forth
@back:
        jmp     month_back
@done:
        rts

clear_kept:                             ; the event taken, its buttons kept
        lda     event + EVENT_BUTTONS
        sta     buttons
        jmp     clear_event

        .segment "BSS"
buttons:    .res 1
        .segment "CODE"

; ------------------------------------------------------------------------
; The day before or after, or a week.
; ------------------------------------------------------------------------
day_back:
        lda     #1
        .byte   $2C                     ; bit abs: skips the lda
week_back:
        lda     #7
        sta     number
        lda     day
        sec
        sbc     number
        beq     @before
        bcs     to_day
@before:
        pha                             ; 0 or less: from the end of the
        jsr     month_before            ; month before
        pla
        bcs     stay
        adc     end_day                 ; (C clear)
        jmp     new_month

day_forth:
        lda     #1
        .byte   $2C                     ; bit abs: skips the lda
week_forth:
        lda     #7
        clc
        adc     day
        cmp     end_day
        beq     to_day
        bcc     to_day
        sbc     end_day                 ; (C set)
        pha
        jsr     month_after
        pla
        bcs     stay
new_month:
        sta     day
        jmp     refresh
to_day:
        sta     day
        jmp     show_day

; ------------------------------------------------------------------------
; The month before or after, on the same day, or its last.
; ------------------------------------------------------------------------
month_back:
        jsr     month_before
        jmp     moved
month_forth:
        jsr     month_after
moved:
        bcs     stay
        lda     end_day
        cmp     day
        bcs     @same
        sta     day
@same:
        jmp     refresh
stay:
        rts

; ------------------------------------------------------------------------
; Chooses the month before, or after, and gives its end_day.
;
; @return C  set when there is none: 1901 to 2099
; ------------------------------------------------------------------------
month_before:
        ldx     month_no
        ldy     year
        dex
        bne     month_is
        ldx     #12
        dey
        bne     month_is
        sec
        rts
month_after:
        ldx     month_no
        ldy     year
        inx
        cpx     #13
        bcc     month_is
        ldx     #1
        iny
        cpy     #200
        bcs     stay
month_is:
        stx     month_no
        sty     year
        tya
        jsr     last_day
        sta     end_day
        clc
        rts

; ------------------------------------------------------------------------
; Go to: asks for a date and chooses it.
; ------------------------------------------------------------------------
go_to:
        lda     #<(day_input + VIEW_SIZE)
        ldx     #>(day_input + VIEW_SIZE)
        jsr     date_to_line
@again:
        lda     #<day_input
        ldx     #>day_input
        jsr     select_view
        lda     #<day_dialog
        ldx     #>day_dialog
        jsr     dialog_run
        cmp     #CM_OK
        bne     stay
        lda     #<(day_input + VIEW_SIZE)
        ldx     #>(day_input + VIEW_SIZE)
        jsr     line_to_date
        bcs     @again
to_date:                                ; to the date read last
        lda     e_year
        sta     year
        lda     e_month
        sta     month_no
        lda     e_day
        jmp     new_month

; ------------------------------------------------------------------------
; Makes a view the one that has the focus in its window or dialog, as that
; opens.
;
; @param A  the view, low byte (X high byte)
; ------------------------------------------------------------------------
select_view:
        sta     target
        stx     target + 1
        lda     #<select
        ldx     #>select
        jmp     target_call

; ------------------------------------------------------------------------
; Puts the day chosen in an input line.
;
; @param A  its fields (IL_MAX), low byte (X high byte)
; ------------------------------------------------------------------------
date_to_line:
        jsr     line_fields
        lda     #DATE_LEN
        jsr     line_length
        jsr     line_text
        jmp     write_date

line_fields:                            ; r3 at IL_MAX
        sta     r3
        stx     r3 + 1
        rts
line_length:                            ; A characters, the cursor after them
        ldy     #IL_LEN - VIEW_SIZE
        sta     (r3),y
        iny
        sta     (r3),y
        iny
        lda     #0
        sta     (r3),y
        rts
line_text:                              ; r3 at the characters
        ldy     #IL_DATA - VIEW_SIZE
        jmp     add_y

; ------------------------------------------------------------------------
; Reads the date in an input line, and says so when it is none.
;
; @param A  its fields (IL_MAX), low byte (X high byte)
; @return C  set when it is none; else e_year, e_month and e_day, and r3 at
;            its characters
; ------------------------------------------------------------------------
line_to_date:
        jsr     line_fields
        ldy     #IL_LEN - VIEW_SIZE
        lda     (r3),y
        eor     #DATE_LEN
        bne     @wrong
        jsr     line_text
        jsr     read_date
        bcc     @done
@wrong:
        lda     #<wrong_date
        ldx     #>wrong_date
        jmp     error_box               ; (C set)
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether the agenda may be changed: not while the file is read or
; written, nor when it was not read, which a box says.
;
; @return C  set when it may not
; ------------------------------------------------------------------------
may_change:
        lda     busy
        bne     @not
        lda     window + D_NAMED
        bne     @may
        lda     #<not_read_yet
        ldx     #>not_read_yet
        jmp     error_box               ; (C set)
@not:
        sec
        rts
@may:
        clc
        rts

; ------------------------------------------------------------------------
; File, Read again: the window reads its file, when it was not read or
; not there.
; ------------------------------------------------------------------------
read_again:
        lda     busy
        bne     @no
        ldx     window + D_NAMED
        beq     @read
        lda     is_new                  ; a new one: perhaps another disk is
        beq     @no                     ; in the drive now
        lda     changed
        bne     @no
@read:
        lda     #CM_DOCUMENT            ; the event goes on to the window
        sta     event + EVENT_COMMAND
        rts
@no:
        jmp     clear_event

; ------------------------------------------------------------------------
; RETURN: adds an entry from the month, changes it from the list; DEL
; deletes it there.
; ------------------------------------------------------------------------
key_return:
        jsr     on_list
        beq     add_entry
        jmp     change_entry
key_delete:
        jsr     on_list
        bne     @remove
        rts
@remove:
        jmp     remove_entry
on_list:                                ; Z clear: the list has the focus,
        lda     count                   ; and an entry
        beq     @none
        lda     list + V_STATE
        and     #SF_FOCUSED
@none:
        rts

; ------------------------------------------------------------------------
; Entry, Add: the dialog, empty but for the day chosen.
; ------------------------------------------------------------------------
add_entry:
        jsr     may_change
        bcs     not_added
        lda     count
        cmp     #LIST_MAX
        bcc     @room
        lda     #<day_full
        ldx     #>day_full
        jmp     error_box
@room:
        lda     #<(date_input + VIEW_SIZE)
        ldx     #>(date_input + VIEW_SIZE)
        jsr     date_to_line
        lda     #0
        sta     changing
        sta     text_input + IL_LEN
        sta     text_input + IL_POS
        sta     text_input + IL_FIRST
        sta     time_input + IL_LEN
        sta     time_input + IL_POS
        sta     time_input + IL_FIRST
        sta     often + CL_VALUE
        sta     often + CL_SEL
        lda     #<add_title
        ldx     #>add_title
        ; fall through

; ------------------------------------------------------------------------
; Runs the dialog until what is typed is right, then puts the entry in the
; agenda; the one that was changed goes then.
;
; @param A  the dialog's title, low byte (X high byte)
; ------------------------------------------------------------------------
ask_entry:
        sta     entry_dialog + W_TITLE
        stx     entry_dialog + W_TITLE + 1
@again:
        lda     #<text_input
        ldx     #>text_input
        jsr     select_view
        lda     #<entry_dialog
        ldx     #>entry_dialog
        jsr     dialog_run
        cmp     #CM_OK
        bne     not_added
        jsr     make_entry
        bcs     @again
        jsr     put_entry
        lda     #<no_memory
        ldx     #>no_memory
        bcc     @added
        jmp     error_box
@added:
        lda     changing
        beq     @one
        jsr     take_entry
        jmp     refresh
@one:
        jmp     to_date                 ; where it is
not_added:
        rts

; ------------------------------------------------------------------------
; Puts entry together from what is typed in the dialog.
;
; @return C  set when it is not right, which a box has said
; ------------------------------------------------------------------------
make_entry:
        lda     #<(date_input + VIEW_SIZE)
        ldx     #>(date_input + VIEW_SIZE)
        jsr     line_to_date
        bcc     @right
        rts
@right:
        ldy     #DATE_LEN - 1
@date:
        lda     (r3),y
        sta     entry,y
        dey
        bpl     @date
        lda     #' '
        sta     entry + DATE_LEN
        sta     entry + E_REPEAT - 1
        sta     entry + E_REPEAT + 1
        ldx     often + CL_VALUE
        lda     often_codes,x
        sta     entry + E_REPEAT

        ; The time: none, or 9:30 as 09:30.
        lda     #<entry
        sta     r3
        lda     #>entry
        sta     r3 + 1
        ldx     #TIME_LEN - 1
        ldy     time_input + IL_LEN
        bne     @typed
@without:
        lda     none_text,x
        sta     entry + E_TIME,x
        dex
        bpl     @without
        bmi     @text                   ; always
@typed:
        lda     #'0'
        sta     entry + E_TIME
@time:
        lda     time_input + IL_DATA - 1,y
        sta     entry + E_TIME,x
        dex
        dey
        bne     @time
        txa                             ; -1: five typed, 0: four
        beq     @check
        bpl     @no_time
@check:
        ldy     #E_TIME
        jsr     check_time
        bcc     @text
@no_time:
        lda     #<wrong_time
        ldx     #>wrong_time
        jmp     error_box               ; (C set)

@text:
        ldx     text_input + IL_LEN
        beq     @no_text
        lda     #KEY_RETURN
        sta     entry + E_TEXT,x
        txa
        clc
        adc     #E_TEXT + 1
        sta     entry_len
@char:
        lda     text_input + IL_DATA - 1,x
        sta     entry + E_TEXT - 1,x
        dex
        bne     @char
        clc
        rts
@no_text:
        lda     #<no_text
        ldx     #>no_text
        jmp     error_box               ; (C set)

; ------------------------------------------------------------------------
; Has at be the entry focused in the list.
;
; @return C  set when there is none, or the agenda may not be changed; else
;            r2 the text and r3 the entry, held
; ------------------------------------------------------------------------
focused_entry:
        jsr     may_change
        bcs     @none
        ldx     count
        cpx     #1
        bcc     @empty
        ldx     list + LB_FOCUSED
        lda     off_lo,x
        sta     at
        lda     off_hi,x
        sta     at + 1
        jsr     hold
        lda     at
        ldx     at + 1
        jsr     to_offset
        clc
        rts
@empty:
        sec
@none:
        rts

; ------------------------------------------------------------------------
; Entry, Change: the dialog with what the entry has.
; ------------------------------------------------------------------------
change_entry:
        jsr     focused_entry
        bcs     @no
        ldy     #DATE_LEN - 1
@date:
        lda     (r3),y
        sta     date_input + IL_DATA,y
        dey
        bpl     @date
        ldy     #E_REPEAT
        lda     (r3),y
        ldx     #often_end - often_codes
@often:
        dex
        cmp     often_codes,x
        bne     @often
        stx     often + CL_VALUE
        stx     often + CL_SEL
        ldx     #0
        ldy     #E_TIME
        lda     (r3),y
        cmp     #'-'
        beq     @timed
@time:
        lda     (r3),y
        sta     time_input + IL_DATA,x
        iny
        inx
        cpx     #TIME_LEN
        bne     @time
@timed:
        stx     time_input + IL_LEN
        stx     time_input + IL_POS
        ldx     #0
        ldy     #E_TEXT
@char:
        lda     (r3),y
        cmp     #KEY_RETURN
        beq     @end
        sta     text_input + IL_DATA,x
        iny
        inx
        bne     @char                   ; always
@end:
        stx     text_input + IL_LEN
        stx     text_input + IL_POS
        lda     #0
        sta     date_input + IL_FIRST
        sta     time_input + IL_FIRST
        sta     text_input + IL_FIRST
        lda     #DATE_LEN
        sta     date_input + IL_LEN
        sta     date_input + IL_POS
        sta     changing
        jsr     let_go
        lda     #<change_title
        ldx     #>change_title
        jmp     ask_entry
@no:
        rts

; ------------------------------------------------------------------------
; Entry, Delete: the entry goes, on all its days, once that is confirmed.
; ------------------------------------------------------------------------
remove_entry:
        jsr     focused_entry
        bcs     @no
        ldy     #E_REPEAT
        lda     (r3),y
        pha
        jsr     let_go
        lda     #<remove_ask
        ldx     #>remove_ask
        tay
        pla
        cmp     #'-'
        beq     @once
        ldy     #<remove_all_ask
        ldx     #>remove_all_ask
@once:
        sty     r1
        stx     r1 + 1
        lda     #MB_YES_NO | MB_CONFIRMATION
        jsr     message_box
        cmp     #CM_YES
        bne     @no
        jsr     take_entry
        jmp     refresh
@no:
        rts

; ------------------------------------------------------------------------
; Ends the agenda: nothing to do.
; ------------------------------------------------------------------------
quit:
        rts
