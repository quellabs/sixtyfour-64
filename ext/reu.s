; A RAM Expansion Unit as expansion memory (docs/plan.md, "The REU
; itself"): the 1700, 1764 and 1750 and the larger ones up to 16 MiB. A
; KEXT of KIND_MEMORY (tag.inc, "Entry tables"), its entry table
; (sdk/xmem.inc) in its tag; with no REU its probe declines and it is
; given back.
;
; The REU is lent in units of XM_UNIT (4 KiB) bytes. Its first unit holds
; the table of owners, a byte a unit: OWNER_NONE free, an owner (POOL for
; the pool's) for a block's first unit, MORE for the units after it; the
; table's own unit is the system's. The table is read only when
; allocating and freeing, TABLE_PIECE bytes at a time, into buf. The
; count of free units is kept here.
;
; For the kernel's allocator (XM_OUT to XM_DROP) a handle's block that
; goes out lies at a place as large, its header first; the kernel keeps
; the place in the handle's master pointer.
;
; Pages (XM_TAKE, XM_GIVE) are the system's: a place of up to a unit's
; pages lies in a unit of the pool, whose pages in use are bits in its
; word of the map, which follows the table in the REU (a word a unit); a
; larger one has units of its own, as a block. The table and the map take
; the first units.
;
; Copying holds the processor while the REU works, interrupts included,
; so it goes in pieces of PIECE bytes, between which the raster
; interrupt can come in time. Every copy is given at dma, where a unit
; test calls a stand-in in plain memory. The addresses are kept in the
; REU's own registers, which stand past what was copied after it.

        .include "sixtyfour.inc"
        .include "xmem.inc"

        .export units, init_table, dma, entries ; for the tests

; The REU's registers.
REU_STATUS      = $DF00
REU_COMMAND     = $DF01         ; CMD_: what to do, now
REU_C64         = $DF02         ; 2: the C64 address
REU_REU         = $DF04         ; 3: the REU's: low, high, bank
REU_LENGTH      = $DF07         ; 2: how many bytes (0: 65536)
REU_CONTROL     = $DF0A         ; FIX_C64: the C64 address stays
CMD_STASH       = %10010000     ; execute now, the C64 to the REU
CMD_FETCH       = %10010001     ; the REU to the C64
FIX_C64         = %10000000

PIECE           = 512           ; bytes copied at a time
        .assert <PIECE = 0, error, "transfer counts pages"
TABLE_PIECE     = 128           ; and of the table read at a time
MORE            = $FF           ; in the table: a block's unit after its first
POOL            = $80 | OWNER_SYSTEM    ; a unit of the pool
UNIT_PAGES      = XM_UNIT / XM_PAGE
PROBE_LEN       = 4             ; bytes the probe copies there and back

        .segment "TAG"

        EXTENSION KIND_MEMORY, 1, 20, 0, start, 0, probe, 0, 0, 0, entries, "REU"

        .segment "BSS"

units:      .res 2              ; the REU's units, the table's included
free:       .res 2              ; the free ones
want:       .res 2              ; x_alloc's units; x_owned's count
run:        .res 2              ; x_alloc's: free units still to be found;
                                ; else the unit worked on
mask:       .res 2              ; x_take's and x_give's: the pages' bits
place:      .res 2              ; the place worked on
        .assert * - units >= 2 * PROBE_LEN, error, "the probe's bytes"
unit:       .res 2              ; the unit the piece of the table in buf is from
length:     .res 2              ; transfer's: how many bytes,
command:    .res 1              ; and the command
word:       .res 2              ; a pool unit's word of the map; a byte
                                ; copied alone
owner:      .res 1              ; the owner
inside:     .res 1              ; x_owned's: not 0 in a block of the owner's
pages:      .res 1              ; x_take's and x_give's: how many,
first:      .res 1              ; and the first of them in the unit

; Over the code of probe and start, each done once.
buf         = probe             ; TABLE_PIECE: a piece of the table

        .segment "CODE"

; The entry table (sdk/xmem.inc).
        KEXT_TABLE XM_VERSION
entries:
        jmp     x_ended                 ; XM_ENDED
        jmp     x_size                  ; XM_SIZE
        jmp     x_alloc                 ; XM_ALLOC
        jmp     x_free                  ; XM_FREE
        jmp     x_stash                 ; XM_STASH
        jmp     x_fetch                 ; XM_FETCH
        jmp     x_take                  ; XM_TAKE
        jmp     x_give                  ; XM_GIVE
        jmp     x_out                   ; XM_OUT
        jmp     x_look                  ; XM_LOOK
        jmp     x_in                    ; XM_IN
        jmp     x_drop                  ; XM_DROP
        jmp     x_owned                 ; XM_OWNED

; ------------------------------------------------------------------------
; Is an REU there? Reading it is not enough (with nothing there a read
; gives what the VIC-II fetched last): its address registers must hold
; what is written, and bytes copied there and back must come back; what
; was there is put back.
;
; @return C  clear when it is there
; ------------------------------------------------------------------------
probe:
        ldx     #3
@register:
        lda     pattern,x
        sta     REU_C64,x
        dex
        bpl     @register
        ldx     #3
@check:
        lda     REU_C64,x
        cmp     pattern,x
        bne     @none
        dex
        bpl     @check

        ; Its first bytes kept, the pattern there and back, then put back.
        lda     #<units
        ldy     #>units
        ldx     #CMD_FETCH
        jsr     probe_io                ; units: what was there
        lda     #<pattern
        ldy     #>pattern
        ldx     #CMD_STASH
        jsr     probe_io
        lda     #<(units + PROBE_LEN)
        ldy     #>(units + PROBE_LEN)
        ldx     #CMD_FETCH
        jsr     probe_io                ; after it: what came back
        ldx     #PROBE_LEN - 1
@byte:
        lda     units + PROBE_LEN,x
        cmp     pattern,x
        bne     @put_back
        dex
        bpl     @byte
        jsr     @put_back
        clc
        rts
@put_back:
        lda     #<units
        ldy     #>units
        ldx     #CMD_STASH
        jsr     probe_io
@none:
        sec
        rts

; What the probe copies there and back.
pattern: .byte  $55, $AA, $0F, $F0
        .assert * - pattern = PROBE_LEN, error

; Copies PROBE_LEN bytes between A/Y and the REU's first, command X.
probe_io:
        stx     command
        ldx     #0
        stx     REU_REU
        stx     REU_REU + 1
        stx     REU_REU + 2
        ldx     #PROBE_LEN
        jmp     short

; ------------------------------------------------------------------------
; Takes the REU: its size, the table cleared. The kernel then takes its
; entry table (TAG_TABLE).
;
; How many units it has: 0 is marked in bank 0, then each bank 1, 2, 4 and
; on gets its own number until bank 0 changes, the addresses having
; wrapped round, or one does not hold it: a 1764 (256 KiB) has no banks 4
; to 7, and does not wrap.
;
; @return C  clear
; ------------------------------------------------------------------------
start:
        lda     #0
        jsr     mark
        lda     #1
        sta     units
@bank:
        lda     units
        jsr     mark
        lda     #0
        jsr     bank_at
        jsr     peek
        bne     @wrapped                ; units is how many banks
        lda     units                   ; after the 0, as a bank that is not
        jsr     bank_at                 ; there may give the last byte moved
        jsr     peek
        cmp     units
        bne     @wrapped
        asl     units
        bne     @bank                   ; (0: 256)
@wrapped:
        lda     units                   ; 16 units a bank
        ldx     #0
        jsr     times_16
        sta     units
        stx     units + 1
        ora     units + 1
        bne     @done
        lda     #>4096
        sta     units + 1
@done:
        jmp     init_table

; Writes A in bank A's first byte.
mark:
        jsr     bank_at
        jmp     poke

; Has the REU's address at bank A. Keeps A.
bank_at:
        ldx     #0
        stx     REU_REU
        stx     REU_REU + 1
        sta     REU_REU + 2
        rts
        .assert * - buf >= TABLE_PIECE, error, "probe and start are too short for the buffer over them"

; ------------------------------------------------------------------------
; Makes every unit free but those the table and the pool's map fill
; (3 bytes a unit), which are the system's.
;
; @return C  clear
; ------------------------------------------------------------------------
init_table:
        lda     units
        sta     free
        lda     units + 1
        sta     free + 1
        lda     #0                      ; the longest table, and a 0 after it
        tax                             ; that ends its last block
        jsr     table_at
        ldx     #>(4096 + XM_PAGE)
        tay                             ; (A 0)
        jsr     fill
        .assert OWNER_NONE = 0, error

        ; (3 * units + XM_UNIT - 1) / XM_UNIT units, units a power of two.
        lda     units + 1
        lsr
        lsr
        lsr
        clc
        adc     #1
        ldx     #0
        ldy     #OWNER_SYSTEM
        ; fall through

; ------------------------------------------------------------------------
; Takes units for an owner (XM_ALLOC): the first free ones together.
;
; @param A  how many, low byte (X high byte)
; @param Y  the owner
; @return A  the handle, its first unit, low byte (X high byte); C set
;            when there is no room
; ------------------------------------------------------------------------
x_alloc:
        sta     want
        stx     want + 1
        sty     owner
        lda     free                    ; more than are free: at once
        cmp     want
        lda     free + 1
        sbc     want + 1
        bcc     @no_room
        jsr     run_again
        lda     #<alloc_visit
        ldx     #>alloc_visit
        jsr     walk
        bcs     @found
@no_room:
        lda     #0
        tax
        sec
        rts

@found:
        txa                             ; the unit after the last (C set),
        adc     unit
        sta     run
        lda     unit + 1
        adc     #0
        sta     run + 1
        lda     run                     ; less want
        sec
        sbc     want
        sta     run
        lda     run + 1
        sbc     want + 1
        sta     run + 1

        ; Its first unit the owner's, the others MORE.
        jsr     run_at
        lda     want
        ldx     want + 1
        ldy     #MORE
        jsr     fill
        jsr     run_at
        lda     owner
        jsr     poke
        lda     free
        sec
        sbc     want
        sta     free
        lda     free + 1
        sbc     want + 1
        sta     free + 1
        lda     run
        ldx     run + 1
        clc
        rts

; Counts free units together, stopping once there are want of them (0:
; never).
alloc_visit:
        bne     run_again               ; not OWNER_NONE
        lda     run
        bne     @low
        dec     run + 1
@low:
        dec     run
        bne     go_on
        lda     run + 1
        bne     go_on
        sec
        rts
run_again:
        lda     want
        sta     run
        lda     want + 1
        sta     run + 1
go_on:
        clc
        rts

; ------------------------------------------------------------------------
; The free units (XM_SIZE).
;
; @return A  their count, low byte (X high byte); C clear
; ------------------------------------------------------------------------
x_size:
        lda     units
        sta     r0
        lda     units + 1
        sta     r0+1
        lda     free
        ldx     free + 1
        clc
        rts

; ------------------------------------------------------------------------
; Gives back every block of the owners whose memory went (XM_ENDED, the
; kernel's).
;
; @param Y  the first owner
; @param A  the last ($FF: all from the first on)
; ------------------------------------------------------------------------
x_ended:
        sty     ended_first + 1
        sta     ended_last + 1
        lda     #<ended_visit
        ldx     #>ended_visit
        ; fall through

; ------------------------------------------------------------------------
; Calls a routine for each unit's byte in the table, in order.
;
; @param A  the routine, low byte (X high byte): A the byte, with its Z
;           and N; the unit unit + X; it keeps X; C set stops the walk
; @return C  set when it was stopped, X as it was then
; ------------------------------------------------------------------------
walk:
        sta     @visit + 1
        stx     @visit + 2
        jsr     first_piece
@unit:
        lda     buf,x
@visit:
        jsr     $FFFF                   ; (written above)
        bcs     walked
        inx
        bmi     @next
        cpx     units                   ; the end of a table shorter than a
        bne     @unit                   ; piece; larger ones are whole pieces
@next:
        jsr     next_piece
        bcs     @unit
walked:
        rts
        .assert TABLE_PIECE = 128, error, "X is negative past a piece"

; Frees a unit that is the first of a block of those owners.
ended_visit:
        bmi     go_on                   ; MORE or POOL
ended_first:
        cmp     #0                      ; (written by x_ended)
        bcc     walked
ended_last:
        cmp     #0
        beq     @free
        bcs     go_on
@free:
        txa
        pha
        ora     unit
        ldx     unit + 1
        jsr     x_free
        pla
        tax
        rts

; ------------------------------------------------------------------------
; Reads the first or the next piece of the table into buf.
;
; @return C  clear when there is none
; @return X  0
; ------------------------------------------------------------------------
first_piece:
        lda     #0
        sta     unit
        beq     piece_at                ; always
next_piece:
        lda     unit
        clc
        adc     #TABLE_PIECE
        sta     unit
        lda     unit + 1
        adc     #0
        cmp     units + 1               ; (units 2, 4 or more pieces, or it
        bcs     go_on                   ; was the only one)
piece_at:
        sta     unit + 1
        tax
        lda     unit
        jsr     table_at
        lda     #CMD_FETCH
        ldx     #TABLE_PIECE
        jsr     buf_io
        ldx     #0
        sec
        rts

; ------------------------------------------------------------------------
; Gives a block back (XM_FREE); a handle that is none is ignored.
;
; @param A  the handle, low byte (X high byte)
; @return C  clear
; ------------------------------------------------------------------------
x_free:
        sta     run
        stx     run + 1
        ora     run + 1
        beq     @none                   ; never the table's
        lda     run
        cmp     units
        txa
        sbc     units + 1
        bcs     @none
        jsr     run_at
        jsr     peek
        beq     @none                   ; free
        cmp     #MORE
        beq     @none                   ; no block's first
@unit:
        jsr     run_at
        lda     #OWNER_NONE
        jsr     poke
        inc     free
        bne     @counted
        inc     free + 1
@counted:
        jsr     peek                    ; the one after it
        inc     run
        bne     @next
        inc     run + 1
@next:
        cmp     #MORE
        beq     @unit
@none:
        clc
        rts

; ------------------------------------------------------------------------
; Counts the units an owner has (XM_OWNED): a loop of its own, as walk
; takes longer for the 4096 units of 16 MiB.
;
; @param Y  the owner
; @return A  how many, low byte (X high byte); C clear
; ------------------------------------------------------------------------
x_owned:
        sty     @owner + 1
        jsr     first_piece
        stx     want
        stx     want + 1
@piece:
        ldy     inside                  ; (the first unit is a block's first)
@unit:
        lda     buf,x
        beq     @not                    ; OWNER_NONE
        cmp     #MORE
        beq     @more
        and     #<~($80)                ; the pool's units the system's
@owner:
        cmp     #0                      ; (written above)
        bne     @not
        ldy     #1
@more:
        tya
        beq     @next
        inc     want
        bne     @next
        inc     want + 1
        bne     @next                   ; always
@not:
        ldy     #0
@next:
        inx
        bmi     @end
        cpx     units                   ; as in walk
        bne     @unit
@end:
        sty     inside
        jsr     next_piece
        bcs     @piece
        lda     want
        ldx     want + 1
        rts
        .assert POOL & <~($80) = OWNER_SYSTEM, error

; ------------------------------------------------------------------------
; Points the REU at a byte of its first bank: run_at at unit run's in the
; table, map_at at its word in the map (after the table, two bytes a
; unit), table_at at A (X high byte). Changes A.
; ------------------------------------------------------------------------
map_at:
        lda     run
        asl
        tay
        lda     run + 1
        rol
        tax
        tya
        clc
        adc     units
        tay
        txa
        adc     units + 1
        tax
        tya
        jmp     table_at
run_at:
        lda     run
        ldx     run + 1
table_at:
        sta     REU_REU
        stx     REU_REU + 1
        lda     #0
        sta     REU_REU + 2
        rts

; ------------------------------------------------------------------------
; Takes a place of pages for the system (XM_TAKE): up to a unit's in a
; pool unit, the first that has them together, a new pool unit when none
; has; more as units.
;
; @param A  how many pages, 1 to 255
; @return A  the place, its first page, low byte (X high byte); C set
;            when there is no room
; ------------------------------------------------------------------------
x_take:
        sta     pages
        ldy     #OWNER_SYSTEM
        cmp     #UNIT_PAGES + 1
        bcc     @small
        adc     #UNIT_PAGES - 2         ; C set: + UNIT_PAGES - 1, rounded up
        ror                             ; the carry back in: 9 bits / 16
        lsr
        lsr
        lsr
        ldx     #0
        jsr     x_alloc
        bcc     times_16
        rts

@small:
        lda     #<take_visit
        ldx     #>take_visit
        jsr     walk
        bcs     @found
        lda     #1                      ; none has them: a new pool unit
        ldx     #0
        ldy     #POOL
        jsr     x_alloc
        bcs     taken
        lda     #0
        sta     word
        sta     word + 1
        sta     first
@found:
        jsr     toggle
        lda     run                     ; the unit's first page, plus first
        ldx     run + 1
        jsr     times_16
        ora     first
        rts

; Stops at a pool unit with the pages free together, the lowest first: run
; it, first the first of them.
take_visit:
        cmp     #POOL
        clc
        bne     taken
        txa
        pha
        ora     unit
        ldx     unit + 1
        jsr     get_word
        lda     word + 1
        sta     mask + 1
        lda     word
        ldx     #0                      ; the bits looked at
@again:
        ldy     pages                   ; so many 0s are still to come
@bit:
        cpx     #UNIT_PAGES
        beq     @none
        inx
        lsr     mask + 1
        ror
        bcs     @again
        dey
        bne     @bit
        txa
        sec
        sbc     pages
        sta     first
        .byte   $24                     ; BIT: skips the next (C set)
@none:
        clc
        pla
        tax
taken:
        rts

; ------------------------------------------------------------------------
; A unit (12 bits) times 16: its first page.
;
; @param A  the unit, low byte (X high byte)
; @return A  the page, low byte (X high byte), in place too; C clear
; ------------------------------------------------------------------------
times_16:
        stx     place + 1
        ldx     #4
@times:
        asl
        rol     place + 1
        dex
        bne     @times
        sta     place
        ldx     place + 1
        rts

; ------------------------------------------------------------------------
; Reads unit A/X's word of the map into word; the unit is run from then
; on. toggle changes the bits of pages pages from first on in it, and
; writes it back.
; ------------------------------------------------------------------------
get_word:
        sta     run
        stx     run + 1
        lda     #CMD_FETCH
        bne     word_io                 ; always
toggle:
        lda     #0
        sta     mask
        sta     mask + 1
        ldy     pages
@bit:
        sec
        rol     mask
        rol     mask + 1
        dey
        bne     @bit
        ldy     first
        beq     @placed
@shift:
        asl     mask
        rol     mask + 1
        dey
        bne     @shift
@placed:
        lda     word
        eor     mask
        sta     word
        lda     word + 1
        eor     mask + 1
        sta     word + 1
        lda     #CMD_STASH
word_io:
        sta     command
        jsr     map_at
        ldx     #2
        bne     word_short              ; always

; ------------------------------------------------------------------------
; Gives the byte the REU stands at (Z as it is).
; ------------------------------------------------------------------------
peek:
        lda     #CMD_FETCH
        jsr     byte_io
        lda     word
        rts

; ------------------------------------------------------------------------
; Writes A there.
; ------------------------------------------------------------------------
poke:
        sta     word
        lda     #CMD_STASH
byte_io:
        sta     command
        ldx     #1
word_short:
        lda     #<word
        ldy     #>word
        bne     short                   ; always
        .assert >word <> 0, warning

; ------------------------------------------------------------------------
; Copies X bytes between buf and the REU; short with the address in A (Y
; high byte) and the command in command.
;
; @param A  the command
; ------------------------------------------------------------------------
buf_io:
        sta     command
        lda     #<buf
        ldy     #>buf
short:
        sta     REU_C64
        sty     REU_C64 + 1
        stx     length
        lda     #0
        sta     length + 1
        ; fall through

; ------------------------------------------------------------------------
; Copies length bytes between REU_C64 and REU_REU, command command, in
; pieces of PIECE bytes; transfer with Y for REU_CONTROL.
;
; @return C  clear
; ------------------------------------------------------------------------
copy:
        ldy     #0
transfer:
        sty     REU_CONTROL
copy_piece:
        ldx     #<PIECE
        lda     length + 1
        cmp     #>PIECE
        bcc     @last
        sbc     #>PIECE
        sta     length + 1
        lda     #>PIECE
        bne     @copy                   ; always, C set: more
@last:
        ldx     length
        bne     @copy
        tay
        beq     copied
@copy:
        stx     REU_LENGTH
        sta     REU_LENGTH + 1
        php
        lda     command
dma:
        sta     REU_COMMAND             ; it holds the processor until done;
        plp                             ; the addresses move on
        bcs     copy_piece
copied:
        rts

; ------------------------------------------------------------------------
; Fills A/X bytes from where the REU stands with Y.
; ------------------------------------------------------------------------
fill:
        sta     length
        stx     length + 1
        sty     word
        lda     #<word
        sta     REU_C64
        lda     #>word
        sta     REU_C64 + 1
        lda     #CMD_STASH
        sta     command
        ldy     #FIX_C64
        bne     transfer                ; always

; ------------------------------------------------------------------------
; Gives a place back (XM_GIVE): its pages in a pool unit, the unit too
; when that was its last; a larger one's units.
;
; @param A  the place, low byte (X high byte)
; @param Y  its pages, as taken
; @return C  clear
; ------------------------------------------------------------------------
x_give:
        sty     pages
        sta     run
        stx     run + 1
        and     #UNIT_PAGES - 1
        sta     first
        ldx     #4                      ; its unit: the place / 16
@unit:
        lsr     run + 1
        ror     run
        dex
        bne     @unit
        lda     run
        ldx     run + 1
        cpy     #UNIT_PAGES + 1
        bcs     @free
        jsr     get_word
        jsr     toggle
        lda     word
        ora     word + 1
        bne     @done                   ; (C clear)
        lda     run                     ; its last pages: the unit goes
        ldx     run + 1
@free:
        jmp     x_free
@done:
        rts

; ------------------------------------------------------------------------
; Sends a handle's block out (XM_OUT): a place as large taken, the block
; copied there, header and all.
;
; @param r0  the block (its header)
; @return A  the place, low byte (X high byte); C set when there is no
;            room
; ------------------------------------------------------------------------
x_out:
        ldy     #H_SIZE + 1
        lda     (r0),y
        tax
        dey
        lda     (r0),y
        jsr     size_pages
        jsr     x_take
        bcs     @done
        jsr     place_at
        jsr     c64_r0                  ; (A 0)
        ldy     #H_SIZE
        lda     (r0),y
        sta     length
        iny
        lda     (r0),y
        sta     length + 1
        lda     #CMD_STASH
        sta     command
        jsr     copy
        lda     place
        ldx     place + 1
@done:
        rts

; The pages of A/X bytes, rounded up.
size_pages:
        cmp     #1
        txa
        adc     #0
        rts

; ------------------------------------------------------------------------
; Reads the header of a block out (XM_LOOK), into buf; the REU then stands
; after it.
;
; @param A  its place, low byte (X high byte)
; @return A  its size, low byte (X high byte); Y its flags; C clear
; ------------------------------------------------------------------------
x_look:
        jsr     place_at
        lda     #CMD_FETCH
        ldx     #HEADER
        jsr     buf_io
        ldy     buf + H_FLAGS
looked:
        lda     buf + H_SIZE
        ldx     buf + H_SIZE + 1
        rts

; ------------------------------------------------------------------------
; Brings a block's data back (XM_IN), after the header of the block r0,
; and gives its place back.
;
; @param A   the place, low byte (X high byte)
; @param r0  a block as large (its header)
; @return C  clear
; ------------------------------------------------------------------------
x_in:
        jsr     x_look                  ; the size it had
        sec
        sbc     #HEADER
        sta     length
        txa
        sbc     #0
        sta     length + 1
        lda     #HEADER
        jsr     c64_r0
        jsr     copy                    ; (CMD_FETCH still)
        jsr     looked
        jmp     give_looked

; ------------------------------------------------------------------------
; Gives a block's place back (XM_DROP).
;
; @param A  the place, low byte (X high byte)
; @return C  clear
; ------------------------------------------------------------------------
x_drop:
        jsr     x_look
give_looked:
        jsr     size_pages
        tay
        lda     place
        ldx     place + 1
        jmp     x_give

; ------------------------------------------------------------------------
; Sets place, and has the REU at its first byte.
;
; @param A  the place, low byte (X high byte)
; @return A  0
; ------------------------------------------------------------------------
place_at:
        sta     place
        stx     place + 1
        sta     REU_REU + 1
        stx     REU_REU + 2
        lda     #0
        sta     REU_REU
        rts

; Has REU_C64 at r0 plus A.
c64_r0:
        clc
        adc     r0
        sta     REU_C64
        lda     r0+1
        adc     #0
        sta     REU_C64 + 1
        rts

; ------------------------------------------------------------------------
; Copies between the C64 and a block (XM_STASH, XM_FETCH).
;
; @param r0  the C64 address
; @param r1  the handle
; @param r2  the offset into the block, with r3's low byte its bits 16-23
; @param A   how many bytes, low byte (X high byte)
; @return C  clear
; ------------------------------------------------------------------------
x_stash:
        ldy     #CMD_STASH
        bne     block_io                ; always
x_fetch:
        ldy     #CMD_FETCH
block_io:
        sta     length
        stx     length + 1
        sty     command
        lda     #0
        jsr     c64_r0
        lda     r1                      ; its first page, plus the offset
        ldx     r1+1
        jsr     times_16
        adc     r2+1                    ; (C clear)
        sta     REU_REU + 1
        txa
        adc     r3
        sta     REU_REU + 2
        lda     r2
        sta     REU_REU
        jmp     copy
