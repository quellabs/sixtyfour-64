; The memory map: shows the heap, all the memory the allocator gives out
; (memory.inc), as it is now. Each cell is 128 bytes, a row 4 KiB, in the
; colour of whose block it is; what is not the heap's is left open: the
; zero page and the stack before it, the character set after it. A block that starts beside
; another of the same colour is parted from it by a line. Under the map are
; the colours' meanings, how much is free, what is in expansion memory,
; and the block picked: a library's with how many users it has, and what
; its owner has in expansion memory.
;
; A click picks a block, and so do the cursor keys: LEFT and RIGHT the one
; before and after, UP and DOWN the one a row away. The map follows the
; heap by itself, as programs come and go.
;
; The heap is read, never changed, by going from header to header. Only
; the main loop allocates, so it does not change meanwhile. A program's
; code starts with its tag, so the blocks tell their programs' names
; themselves. The handles whose blocks are out in expansion memory are in
; the groups of master pointers, blocks of the heap too.

        .include "sixtyfour.inc"
        .include "hw.inc"
        .include "event.inc"
        .include "commands.inc"
        .include "view.inc"
        .include "window.inc"
        .include "controls.inc"
        .include "charset.inc"
        .include "xmem.inc"

COLUMNS         = 32            ; the map's cells, 128 bytes each
ROWS            = (>HEAP_END + 15) / 16
MAP_X           = 5             ; its first column, after the addresses
WIDTH           = MAP_X + COLUMNS
INFO_ROWS       = 9             ; the first empty: all the desktop's rows
REFRESH         = 25            ; frames between two looks at the heap

COLOR_PURPLE    = 4             ; on the desktop's blue paper
COLOR_GREEN     = 5
COLOR_YELLOW    = 7
COLOR_LIGHTRED  = 10

; What a cell shows: whose it is, and these bits.
C_FREE          = 0
C_SYSTEM        = 1
C_LIBRARY       = 2
C_MAIN          = 3
C_APPLICATION   = 4
C_NONE          = 5             ; not in the heap
C_WHOSE         = %00000111
C_STARTS        = %01000000     ; its block starts beside one of the same
C_PICKED        = %10000000

NO_LIBRARY      = $FF           ; now_users: the block is no library's code

; Zero page, within one call only.
block           = PROGRAM_ZP            ; 2: the block's header
block_end       = PROGRAM_ZP + 2        ; 2: the first byte after it
where           = PROGRAM_ZP + 4        ; 2: the address looked for
cell            = PROGRAM_ZP + 6        ; 2: the cell being made, or a row's first
tag             = PROGRAM_ZP + 8        ; 2: a block's data: its program's tag?
number          = PROGRAM_ZP + 10       ; 2: put_number's

; Puts a text in the draw buffer.
.macro PUT text
        lda     #<(text)
        ldy     #>(text)
        jsr     put_text
.endmacro

        .segment "TAG"

        APPLICATION 1, init, quit, "MEMMAP"

        .segment "DATA"

window:     WINDOW 0, 0, WIDTH + 2, ROWS + INFO_ROWS + 2, title, 0, WF_MOVE | WF_CLOSE
map:        VIEW map_class, 1, 1, WIDTH, ROWS, SF_VISIBLE, CONTROL_OPTIONS, EV_MOUSE_DOWN | EV_KEY_DOWN | EV_BROADCAST
info:       VIEW info_class, 1, ROWS + 1, WIDTH, INFO_ROWS, SF_VISIBLE, 0, 0

picked:     .word HEAP_LOW      ; the block picked: its header
xm_there:   .byte 0             ; not 0: there is expansion memory, and these
xm_size:    jmp $0000           ; are its KEXT's entries
xm_owned:   jmp $0000

        .segment "RODATA"

map_class:
        .word   draw_map, map_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown
info_class:
        .word   draw_info, view_handle_event, view_set_state
        .word   view_change_bounds, view_valid, view_shutdown

title:      .byte " Memory map ", 0

; Each C_'s character and colour.
shapes:     .byte CH_TRACK, ' ' | REVERSED, ' ' | REVERSED, ' ' | REVERSED, ' ' | REVERSED, ' '
colors:     .byte COLOR_GREY, COLOR_LIGHTRED, COLOR_PURPLE, COLOR_YELLOW, COLOR_GREEN, COLOR_GREY

; Their names, for the legend, and where each is in it.
free_text:  .byte "Free", 0
system_text: .byte "System", 0
library_text: .byte "Libraries", 0
main_text:  .byte "Desktop", 0
application_text: .byte "Applications", 0
names_low:  .byte <free_text, <system_text, <library_text, <main_text, <application_text
names_high: .byte >free_text, >system_text, >library_text, >main_text, >application_text
legend_x:   .byte 1, 14, 24, 1, 14

free_label: .byte "Free ", 0
largest_label: .byte ", largest block ", 0
reu_label:  .byte "REU ", 0
of_text:    .byte " of ", 0
kb_free_text: .byte " KB free", 0
out_text:   .byte " out", 0
no_reu_text: .byte "No expansion memory", 0
in_reu_text: .byte "In the REU: ", 0
taken_text: .byte " KB taken", 0
comma_text: .byte ", ", 0
users_text: .byte " users", 0
user_text:  .byte " user", 0
bytes_text: .byte " bytes", 0
code_text:  .byte ", its program", 0
data_text:  .byte ", its data", 0
memory_text: .byte ", its memory", 0
fixed_text: .byte "Fixed", 0
stays_text: .byte "Stays", 0
moves_text: .byte "Moves", 0
locked_text: .byte ", locked", 0
purge_text: .byte ", purgeable", 0
swap_text:  .byte ", swappable", 0

; Where the name is in a tag, by its kind: of the extensions', and from
; KIND_APPLICATION on. A segment's is only its number.
name_at:    .byte TAG_APPLICATION, TAG_LIBRARY, TAG_LIBRARY, TAG_PROGRAM
        .assert KIND_WIDGET = KIND_APPLICATION + 1 && KIND_LIBRARY = KIND_APPLICATION + 2 && KIND_PROGRAM = KIND_APPLICATION + 3, error, "name_at is in the kinds' order"

tens_low:   .byte <10000, <1000, <100, <10
tens_high:  .byte >10000, >1000, >100, >10
hex_digits: .byte "0123456789ABCDEF"

        .segment "BSS"

cells:      .res ROWS * COLUMNS
last_start: .res 2              ; make_map's: the block of the cell before
whose:      .res 1              ; and its C_
seen:       .res 1              ; not 0 once a cell shows the block picked
changed:    .res 1              ; not 0 when something looks different
now:                            ; what is under the map:
now_block:  .res 2              ; the block picked,
now_end:    .res 2
now_flags:  .res 1
now_owner:  .res 1
free:       .res 2              ; the bytes free
largest:    .res 2              ; and in the largest free block
out_all:    .res 2              ; the handles whose blocks are out,
out:        .res 2              ; those of the picked block's owner too
xm_free:    .res 2              ; expansion memory's units free, and all
xm_all:     .res 2
now_users:  .res 1              ; the picked library's users, or NO_LIBRARY
NOW_SIZE    = * - now
was:        .res NOW_SIZE       ; and what it was
units:      .res 2              ; what the picked block's owner has of them
line:       .res 1              ; the drawing's
item:       .res 1

        .segment "CODE"

; ------------------------------------------------------------------------
; Starts it: opens the window, and looks at the heap every REFRESH frames.
;
; @param A  its owner
; ------------------------------------------------------------------------
init:
        pha
        jsr     find_memory
        lda     #<window
        sta     self
        lda     #>window
        sta     self + 1
        jsr     window_init
        lda     #<info
        ldx     #>info
        jsr     put_in
        lda     #<map
        ldx     #>map
        jsr     put_in
        lda     #0
        jsr     select_next
        jsr     make_map
        pla
        tay
        lda     #<window
        ldx     #>window
        jsr     open_window
        lda     #<map
        ldx     #>map
        ldy     #REFRESH
        jmp     timer_set

; ------------------------------------------------------------------------
; Finds expansion memory's KEXT, if there is one, and the entries used.
; ------------------------------------------------------------------------
find_memory:
        lda     #KIND_MEMORY
        jsr     kext_find
        bcs     @none
        cpy     #XM_VERSION
        bcc     @none
        sta     r2
        stx     r2 + 1
        LIB_ENTRY xm_size, XM_SIZE
        LIB_ENTRY xm_owned, XM_OWNED
        inc     xm_there
@none:
        rts

put_in:
        sta     target
        stx     target + 1
        jmp     insert

; ------------------------------------------------------------------------
; Ends it: the system does all there is to do.
; ------------------------------------------------------------------------
quit:
        rts

; ------------------------------------------------------------------------
; The map's events: the timer, a click, the cursor keys.
; ------------------------------------------------------------------------
map_handle_event:
        jsr     view_handle_event
        lda     event + EVENT_TYPE
        cmp     #EV_MOUSE_DOWN
        beq     @click
        cmp     #EV_KEY_DOWN
        beq     @key
        cmp     #EV_BROADCAST
        bne     @done
        lda     event + EVENT_COMMAND
        cmp     #CM_TIMER
        bne     @done
        jmp     refresh
@done:
        rts

        ; The middle of the cell under the pointer, whose block it shows.
@click:
        jsr     mouse_rel
        lda     rel_x
        sec
        sbc     #MAP_X
        bcc     @done                   ; the addresses
        lsr     a                       ; two cells a page
        sta     where + 1
        lda     #$80                    ; $40 or $C0 in the page
        ror     a
        sta     where
        lda     rel_y
        asl     a
        asl     a
        asl     a
        asl     a
        ora     where + 1
        sta     where + 1
        jmp     @pick

@key:
        lda     event + EVENT_MODS
        and     #MOD_CBM
        bne     @done
        jsr     find_picked
        lda     event + EVENT_CODE
        cmp     #KEY_RIGHT
        beq     @after
        cmp     #KEY_LEFT
        beq     @before
        ldx     block
        stx     where
        cmp     #KEY_DOWN
        beq     @down
        cmp     #KEY_UP
        bne     @done
        lda     block + 1
        sec
        sbc     #$10
        bcc     @taken
        sta     where + 1
        bcs     @pick                   ; always
@down:
        lda     block + 1
        clc
        adc     #$10
        cmp     #>HEAP_END
        bcs     @taken
        sta     where + 1
        jsr     holds                   ; a large block: the one after it
        bcs     @pick
@after:
        lda     block_end
        sta     where
        lda     block_end + 1
        sta     where + 1
        cmp     #>HEAP_END
        bcs     @taken
        bcc     @pick                   ; always
@before:
        lda     block                   ; the byte before it
        sec
        sbc     #1
        sta     where
        lda     block + 1
        sbc     #0
        sta     where + 1
@pick:
        lda     where + 1
        cmp     #>HEAP_LOW
        bcc     @taken
        cmp     #>HEAP_END
        bcs     @taken
        jsr     find
        lda     block
        sta     picked
        lda     block + 1
        sta     picked + 1
        jsr     refresh
@taken:
        jmp     clear_event

; ------------------------------------------------------------------------
; Looks at the heap again, and shows it when something changed. Keeps self.
; ------------------------------------------------------------------------
refresh:
        jsr     make_map
        lda     changed
        beq     @done
        lda     #<map
        ldx     #>map
        jsr     draw_view_of
        lda     #<info
        ldx     #>info
        jmp     draw_view_of
@done:
        rts

; ------------------------------------------------------------------------
; Goes to the heap's first block.
;
; @return block, block_end
; ------------------------------------------------------------------------
first_block:
        lda     #<HEAP_LOW
        sta     block
        lda     #>HEAP_LOW
        sta     block + 1
        bne     measure                 ; always

; ------------------------------------------------------------------------
; Goes to the block after this one.
;
; @return block, block_end
; ------------------------------------------------------------------------
next_block:
        lda     block_end
        sta     block
        lda     block_end + 1
        sta     block + 1
        ; fall through

; ------------------------------------------------------------------------
; Finds where the block ends. Free blocks side by side, which the
; allocator joins only when it needs them, count as one. A header that
; cannot be right, or one whose block passes the heap's end, makes the
; block the last one.
;
; @param block
; @return block_end
; ------------------------------------------------------------------------
measure:
        lda     block
        sta     block_end
        lda     block + 1
        sta     block_end + 1
@add:
        ldy     #H_SIZE + 1
        lda     (block_end),y
        tax
        bne     @size
        dey
        lda     (block_end),y
        cmp     #HEADER
        bcc     @last
@size:
        ldy     #H_SIZE
        lda     (block_end),y
        clc
        adc     block_end
        pha
        txa
        adc     block_end + 1
        tax
        pla
        bcs     @last
        cpx     #>HEAP_END
        bcs     @last
        sta     block_end
        stx     block_end + 1

        ldy     #H_FLAGS
        lda     (block),y
        and     #BK_KIND
        bne     @done                   ; BK_FREE is 0
        lda     (block_end),y
        and     #BK_KIND
        beq     @add
@done:
        rts
@last:
        lda     #<HEAP_END
        sta     block_end
        lda     #>HEAP_END
        sta     block_end + 1
        rts
        .assert <HEAP_END = 0 && BK_FREE = 0 && H_SIZE = 0, error

; ------------------------------------------------------------------------
; Finds the block an address is in.
;
; @param where  the address, in the heap
; @return block, block_end
; ------------------------------------------------------------------------
find_picked:
        lda     picked
        sta     where
        lda     picked + 1
        sta     where + 1
find:
        jsr     first_block
@look:
        jsr     holds
        bcc     @done
        jsr     next_block
        jmp     @look
@done:
        rts

; ------------------------------------------------------------------------
; Tells whether where is before the block's end.
;
; @return C  clear when it is
; ------------------------------------------------------------------------
holds:
        lda     where
        cmp     block_end
        lda     where + 1
        sbc     block_end + 1
        rts

; ------------------------------------------------------------------------
; Tells whose the block is.
;
; @return A  its C_
; ------------------------------------------------------------------------
whose_block:
        ldy     #H_FLAGS
        lda     (block),y
        and     #BK_KIND
        beq     @done                   ; C_FREE
        ldy     #H_OWNER
        lda     (block),y
        cmp     #C_APPLICATION
        bcc     @done
        lda     #C_APPLICATION
@done:
        rts
        .assert C_FREE = 0 && C_SYSTEM = OWNER_SYSTEM && C_LIBRARY = OWNER_LIBRARY && C_MAIN = OWNER_MAIN && C_APPLICATION = OWNER_MAIN + 1, error

; ------------------------------------------------------------------------
; Makes the map anew, and what is under it. Each cell shows the block its
; middle is in; the one picked, when it lies in no cell's middle, the cell
; it starts in. When the block picked is gone, the one there now is picked.
;
; @return changed  not 0 when it looks different
; ------------------------------------------------------------------------
make_map:
        jsr     find_picked
        lda     block
        sta     picked
        lda     block + 1
        sta     picked + 1

        jsr     add_up
        lda     #0
        sta     seen
        sta     where + 1
        sta     last_start + 1
        lda     #C_NONE
        sta     whose
        lda     #$40
        sta     where
        lda     #<cells
        sta     cell
        lda     #>cells
        sta     cell + 1
        jsr     first_block
@cell:
        lda     where + 1
        cmp     #>HEAP_LOW
        bcc     @none
        cmp     #>HEAP_END
        bcc     @block
@none:
        lda     #C_NONE
        bne     @put                    ; always
@block:
        jsr     holds
        bcc     @here
        jsr     next_block
        jmp     @block
@here:
        jsr     whose_block
        tax
        lda     block                   ; the block of the cell before?
        cmp     last_start
        bne     @other
        lda     block + 1
        cmp     last_start + 1
        beq     @same
@other:
        cpx     whose
        bne     @same                   ; the colours part them
        txa
        ora     #C_STARTS
        tax
@same:
        txa
        and     #C_WHOSE
        sta     whose
        lda     block
        sta     last_start
        lda     block + 1
        sta     last_start + 1
        cmp     picked + 1
        bne     @plain
        lda     block
        cmp     picked
        bne     @plain
        lda     #1
        sta     seen
        txa
        ora     #C_PICKED
        tax
@plain:
        txa
@put:
        jsr     put_cell
        inc     cell
        bne     @next
        inc     cell + 1
@next:
        lda     where
        eor     #$80
        sta     where
        bmi     @cell
        inc     where + 1
        lda     where + 1
        cmp     #ROWS * 16
        bne     @cell

        lda     seen
        bne     @units
        jsr     picked_cell
        ldy     #0
        lda     (cell),y
        ora     #C_PICKED
        sta     (cell),y

        ; What its owner has in expansion memory: going through a large
        ; one takes some frames, so only when something else changed.
@units:
        lda     changed
        beq     @done
        lda     #0
        tax
        ldy     now_owner
        beq     @put_units
        ldy     xm_there
        beq     @put_units
        ldy     now_owner
        jsr     xm_owned
@put_units:
        sta     units
        stx     units + 1
@done:
        rts

; ------------------------------------------------------------------------
; Puts a cell in the map. The cell of a small block picked would seem
; changed each time (its C_PICKED is put in after), so that bit does not count: add_up sees when
; another block is picked.
;
; @param A  what it shows
; ------------------------------------------------------------------------
put_cell:
        ldy     #0
        tax
        eor     (cell),y
        and     #<~C_PICKED
        beq     @put
        lda     #1
        sta     changed
@put:
        txa
        sta     (cell),y
        rts

; ------------------------------------------------------------------------
; Points cell at the cell the block picked starts in.
; ------------------------------------------------------------------------
picked_cell:
        lda     picked
        asl     a                       ; two cells a page
        lda     picked + 1
        rol     a
        tax
        lda     #0
        rol     a
        tay
        txa
        clc
        adc     #<cells
        sta     cell
        tya
        adc     #>cells
        sta     cell + 1
        rts

; ------------------------------------------------------------------------
; Adds up what is free and finds the largest free block; and sees whether
; that, or the block picked, is not what it was.
;
; @param block, block_end  the block picked
; @return changed          not 0 when so
; ------------------------------------------------------------------------
add_up:
        ldx     #NOW_SIZE - 1
@old:
        lda     now,x                   ; what was shown
        sta     was,x
        dex
        bpl     @old
        lda     block
        sta     now_block
        lda     block + 1
        sta     now_block + 1
        lda     block_end
        sta     now_end
        lda     block_end + 1
        sta     now_end + 1
        ldy     #H_FLAGS
        lda     (block),y
        sta     now_flags
        and     #BK_KIND
        beq     @owner                  ; free: no one's (OWNER_NONE)
        iny
        lda     (block),y
@owner:
        sta     now_owner
        .assert BK_FREE = OWNER_NONE, error

        ldx     #now_users - free - 1
        lda     #0
@clear:
        sta     free,x
        dex
        bpl     @clear
        jsr     count_users
        lda     xm_there
        beq     @blocks
        jsr     xm_size
        sta     xm_free
        stx     xm_free + 1
        lda     r0
        sta     xm_all
        lda     r0 + 1
        sta     xm_all + 1
@blocks:
        jsr     first_block
@block:
        ldy     #H_FLAGS
        lda     (block),y
        and     #BK_KIND
        beq     @free
        jsr     count_out
        jmp     @next
@free:
        jsr     size_of_block           ; A low, X high
        tay
        clc
        adc     free
        sta     free
        txa
        adc     free + 1
        sta     free + 1
        cpy     largest
        txa
        sbc     largest + 1
        bcc     @next
        sty     largest
        stx     largest + 1
@next:
        lda     block_end + 1
        cmp     #>HEAP_END
        bcs     @compare
        jsr     next_block
        jmp     @block

@compare:
        lda     #0
        sta     changed
        ldx     #NOW_SIZE - 1
@byte:
        lda     now,x
        eor     was,x
        ora     changed
        sta     changed
        dex
        bpl     @byte
        rts

; ------------------------------------------------------------------------
; Counts the handles of a group of master pointers whose blocks are out in
; expansion memory: all, and those of the picked block's owner.
;
; @param block  any block: one that is no group has none
; ------------------------------------------------------------------------
count_out:
        ldy     #H_FLAGS
        lda     (block),y
        cmp     #BK_GROUP
        bne     @done
        iny                             ; H_OWNER
        lda     (block),y
        cmp     #OWNER_SYSTEM
        bne     @done
        ldy     #HEADER + GROUP_ENTRIES + MP_OWNER
@entry:
        lda     (block),y
        tax
        beq     @next                   ; not in use
        dey
        lda     (block),y
        iny
        cmp     #MP_OUT
        bne     @next
        inc     out_all
        bne     @whose
        inc     out_all + 1
@whose:
        cpx     now_owner
        bne     @next
        inc     out
        bne     @next
        inc     out + 1
@next:
        iny
        iny
        iny
        iny
        cpy     #HEADER + MP_GROUP_SIZE + MP_OWNER
        bne     @entry
@done:
        rts
        .assert MP_OWNER = MP_ADDRESS + 2 && MP_SIZE = 4 && OWNER_NONE = 0 && H_OWNER = H_FLAGS + 1, error

; ------------------------------------------------------------------------
; Asks how many users the picked block's library has.
;
; @param block  the block picked
; @return now_users  how many; NO_LIBRARY when it is no library's code
; ------------------------------------------------------------------------
count_users:
        lda     #NO_LIBRARY
        sta     now_users
        lda     now_owner
        cmp     #OWNER_LIBRARY
        bne     @done
        jsr     tag_of_block
        bcs     @done
        tya
        ldx     tag + 1
        adc     tag                     ; C clear
        bcc     @ask
        inx
@ask:
        jsr     lib_users
        bcs     @done
        sta     now_users
@done:
        rts

; ------------------------------------------------------------------------
; Gives the block's size, its header included. Keeps Y.
;
; @return A  its low byte (X high byte)
; ------------------------------------------------------------------------
size_of_block:
        lda     block_end + 1
        sec
        sbc     block + 1
        tax
        lda     block_end
        sec
        sbc     block
        bcs     @done
        dex
@done:
        rts

; ------------------------------------------------------------------------
; Draws the map: a row's first address, then its cells.
; ------------------------------------------------------------------------
draw_map:
        lda     #<cells
        sta     cell
        lda     #>cells
        sta     cell + 1
        lda     #0
        sta     line
@row:
        ldy     #0
        sty     buf_at
        lda     line
        asl     a
        asl     a
        asl     a
        asl     a
        jsr     put_hex
        lda     #0
        jsr     put_hex
        jsr     put_space
@cell:
        lda     (cell),y                ; Y 0 to COLUMNS - 1
        pha
        and     #C_WHOSE
        tax
        lda     colors,x
        sta     buf_color + MAP_X,y
        lda     shapes,x
        sta     buf_code + MAP_X,y
        pla
        pha
        and     #C_STARTS
        beq     @no_line
        lda     #CH_VLINE               ; as the free ones' dots, else
        cpx     #C_FREE                 ; reversed as they are
        beq     @line
        ora     #REVERSED
@line:
        sta     buf_code + MAP_X,y
@no_line:
        pla
        bpl     @next                   ; C_PICKED
        lda     #COLOR_WHITE
        sta     buf_color + MAP_X,y
@next:
        iny
        cpy     #COLUMNS
        bne     @cell
        tya
        clc
        adc     cell
        sta     cell
        bcc     @write
        inc     cell + 1
@write:
        lda     #0
        ldx     line
        ldy     #WIDTH
        jsr     write_row
        inc     line
        lda     line
        cmp     #ROWS
        bne     @row
        rts

; ------------------------------------------------------------------------
; Draws what is under the map: the legend, what is free, and the block
; picked: where it is, whose, and what may happen to it.
; ------------------------------------------------------------------------
draw_info:
        lda     #0
        sta     line
        jsr     start_line
        jsr     write_line

        ; The legend, over two lines.
        jsr     start_line
        ldx     #0
@item:
        stx     item
        cpx     #C_MAIN
        bne     @same
        jsr     write_line
        jsr     start_line
@same:
        ldx     item
        lda     legend_x,x
        sta     buf_at
        ldy     buf_at
        lda     shapes,x
        jsr     put_char
        lda     colors,x
        sta     buf_color,y
        jsr     put_space
        ldx     item
        jsr     put_owner
        ldx     item
        inx
        cpx     #C_NONE
        bne     @item
        jsr     write_line

        jsr     start_line
        PUT     free_label
        lda     free
        ldx     free + 1
        jsr     put_number
        PUT     largest_label
        lda     largest
        ldx     largest + 1
        jsr     put_number
        jsr     write_line

        ; Expansion memory.
        jsr     start_line
        lda     xm_there
        bne     @reu
        PUT     no_reu_text
        jmp     @reu_done
@reu:
        PUT     reu_label
        lda     xm_free
        ldx     xm_free + 1
        jsr     put_kb
        PUT     of_text
        lda     xm_all
        ldx     xm_all + 1
        jsr     put_kb
        PUT     kb_free_text
        lda     out_all
        ldx     out_all + 1
        jsr     put_out
@reu_done:
        jsr     write_line

        ; Where it is: its first and its last byte.
        jsr     start_line
        jsr     find_picked
        lda     #'$'
        jsr     put_char
        lda     block + 1
        jsr     put_hex
        lda     block
        jsr     put_hex
        lda     #'-'
        jsr     put_char
        lda     #'$'
        jsr     put_char
        lda     block_end
        sec
        sbc     #1
        pha
        lda     block_end + 1
        sbc     #0
        jsr     put_hex
        pla
        jsr     put_hex
        lda     #','
        jsr     put_char
        jsr     put_space
        jsr     size_of_block
        jsr     put_number
        PUT     bytes_text
        jsr     write_line

        jsr     start_line
        jsr     put_block_name
        jsr     write_line

        jsr     start_line
        jsr     find_picked             ; put_block_name went on from it
        ldy     #H_FLAGS
        lda     (block),y
        and     #BK_KIND
        bne     @used
        jmp     @write                  ; free: nothing more
@used:
        cmp     #BK_FIXED
        bne     @handle
        PUT     fixed_text
        jmp     @write
@handle:
        lda     (block),y
        and     #BF_STAYS
        beq     @moves
        PUT     stays_text
        jmp     @flags
@moves:
        PUT     moves_text
@flags:
        lda     #BF_LOCKED
        jsr     has_flag
        beq     @not_locked
        PUT     locked_text
@not_locked:
        lda     #BF_PURGEABLE
        jsr     has_flag
        beq     @not_purgeable
        PUT     purge_text
@not_purgeable:
        lda     #BF_SWAP
        jsr     has_flag
        beq     @users
        PUT     swap_text
@users:
        lda     now_users
        cmp     #NO_LIBRARY
        beq     @write
        PUT     comma_text
        lda     now_users
        ldx     #0
        jsr     put_number
        ldx     now_users
        dex
        beq     @one
        PUT     users_text
        jmp     @write
@one:
        PUT     user_text
@write:
        jsr     write_line

        ; What its owner has in expansion memory.
        jsr     start_line
        lda     units
        ora     units + 1
        ora     out
        ora     out + 1
        beq     write_line
        PUT     in_reu_text
        lda     units
        ldx     units + 1
        jsr     put_kb
        PUT     taken_text
        lda     out
        ldx     out + 1
        jsr     put_out
        ; fall through

; ------------------------------------------------------------------------
; Writes the draw buffer as the next line under the map.
; ------------------------------------------------------------------------
write_line:
        lda     #0
        ldx     line
        ldy     #WIDTH
        jsr     write_row
        inc     line
        rts

; ------------------------------------------------------------------------
; Empties the draw buffer, for a line from its second column on.
; ------------------------------------------------------------------------
start_line:
        lda     #0
        sta     buf_at
        lda     #' '
        ldx     #COLOR_LIGHTBLUE
        ldy     #WIDTH
        jsr     buf_fill
        lda     #1
        sta     buf_at
        rts

; ------------------------------------------------------------------------
; Tells whether the block has a flag.
;
; @param A  the BF_ bit
; @return Z  clear when it has
; ------------------------------------------------------------------------
has_flag:
        ldy     #H_FLAGS
        and     (block),y
        rts

; ------------------------------------------------------------------------
; Puts whose the block is in the draw buffer: a program's name, from its
; tag. Changes block.
; ------------------------------------------------------------------------
put_block_name:
        jsr     whose_block
        bne     @used
        jmp     @owner

        ; The program itself?
@used:
        jsr     tag_of_block
        bcs     @data
        jsr     put_name
        PUT     code_text
        rts

        ; Its data: the block names the handle of its code.
@data:
        ldy     #H_FLAGS
        lda     (block),y
        and     #BK_KIND
        cmp     #BK_FIXED
        bne     @memory
        ldy     #H_MASTER
        lda     (block),y
        sta     tag
        iny
        lda     (block),y
        beq     @memory
        sta     tag + 1
        ldy     #MP_ADDRESS
        lda     (tag),y
        tax
        iny
        lda     (tag),y
        cmp     #MP_OUT + 1
        bcc     @memory                 ; purged, or out
        stx     tag
        sta     tag + 1
        jsr     name_in_tag
        bcs     @memory
        jsr     put_name
        PUT     data_text
        rts

        ; Another of an application's: the application is the one of the
        ; same owner.
@memory:
        jsr     whose_block
        cmp     #C_APPLICATION
        bne     @owner
        ldy     #H_OWNER
        lda     (block),y
        sta     item
        jsr     first_block
@look:
        ldy     #H_OWNER
        lda     (block),y
        cmp     item
        bne     @next
        jsr     tag_of_block
        bcs     @next
        cpy     #TAG_APPLICATION
        bne     @next
        jsr     put_name
        PUT     memory_text
        rts
@next:
        jsr     next_block
        lda     block + 1
        cmp     #>HEAP_END
        bcc     @look
        lda     #C_APPLICATION          ; none: only that it is one's
@owner:
        tax
        ; fall through

; ------------------------------------------------------------------------
; Puts a C_'s name in the draw buffer.
;
; @param X  the C_
; ------------------------------------------------------------------------
put_owner:
        lda     names_low,x
        ldy     names_high,x
        ; fall through

; ------------------------------------------------------------------------
; Puts a text in the draw buffer.
;
; @param A  the text, low byte (Y high byte)
; ------------------------------------------------------------------------
put_text:
        sta     r0
        sty     r0 + 1
        lda     #0
        ldx     #COLOR_LIGHTBLUE
        jmp     buf_text

; ------------------------------------------------------------------------
; Finds the name in the tag the block starts with, or in the one at tag.
;
; @return Y  where it is in tag; C set when it is no tag, or one without a
;            name (a segment's)
; ------------------------------------------------------------------------
tag_of_block:
        lda     block
        clc
        adc     #HEADER
        sta     tag
        lda     block + 1
        adc     #0
        sta     tag + 1
name_in_tag:
        ldy     #TAG_MAGIC
        lda     (tag),y
        cmp     #$36
        bne     @none
        iny
        lda     (tag),y
        cmp     #$34
        bne     @none
        ldy     #TAG_KIND
        lda     (tag),y
        ldy     #TAG_EXTENSION
        cmp     #KIND_APPLICATION
        bcc     @done
        sbc     #KIND_APPLICATION       ; C set
        cmp     #KIND_PROGRAM - KIND_APPLICATION + 1
        bcs     @done
        tax
        ldy     name_at,x
@done:
        rts
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Puts the name at Y in tag in the draw buffer.
; ------------------------------------------------------------------------
put_name:
        tya
        clc
        adc     tag
        ldy     tag + 1
        bcc     put_text
        iny
        bne     put_text                ; always

; ------------------------------------------------------------------------
; Puts how many blocks are out in the draw buffer, when there are any.
;
; @param A  how many, low byte (X high byte)
; ------------------------------------------------------------------------
put_out:
        sta     number
        stx     number + 1
        ora     number + 1
        beq     @done
        PUT     comma_text              ; (keeps number)
        lda     number
        ldx     number + 1
        jsr     put_number
        PUT     out_text
@done:
        rts

; ------------------------------------------------------------------------
; Puts units of expansion memory in the draw buffer, in KB (4 a unit).
;
; @param A  how many, low byte (X high byte)
; ------------------------------------------------------------------------
put_kb:
        stx     number + 1
        asl     a
        rol     number + 1
        asl     a
        rol     number + 1
        ldx     number + 1
        .assert XM_UNIT = 4096, error
        ; fall through

; ------------------------------------------------------------------------
; Puts a number in the draw buffer, without zeros before it.
;
; @param A  its low byte (X high byte)
; ------------------------------------------------------------------------
put_number:
        sta     number
        stx     number + 1
        ldx     #0
        stx     item                    ; not 0 once a digit is put
@ten:
        ldy     #'0'
@less:
        lda     number
        sec
        sbc     tens_low,x
        pha
        lda     number + 1
        sbc     tens_high,x
        bcc     @digit
        sta     number + 1
        pla
        sta     number
        iny
        bne     @less                   ; always
@digit:
        pla
        tya
        cmp     #'0'
        bne     @put
        ldy     item
        beq     @next
@put:
        inc     item
        jsr     put_char                ; keeps X
@next:
        inx
        cpx     #tens_high - tens_low
        bne     @ten
        lda     number
        ora     #'0'
        bne     put_char                ; always

; ------------------------------------------------------------------------
; Puts a byte in the draw buffer as two hexadecimal digits. Keeps Y.
;
; @param A  the byte
; ------------------------------------------------------------------------
put_hex:
        pha
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tax
        lda     hex_digits,x
        jsr     put_char
        pla
        and     #$0F
        tax
        lda     hex_digits,x
        bne     put_char                ; always

put_space:
        lda     #' '
        ; fall through

; ------------------------------------------------------------------------
; Puts a character in the draw buffer. Keeps X and Y.
;
; @param A  the character
; ------------------------------------------------------------------------
put_char:
        sty     @keep + 1
        ldy     buf_at
        sta     buf_code,y
        lda     #COLOR_LIGHTBLUE
        sta     buf_color,y
        inc     buf_at
@keep:
        ldy     #0                      ; Y, written above
        rts
