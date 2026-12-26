; A RAM Expansion Unit as expansion memory (docs/plan.md, "The REU
; itself"): the 1700, 1764 and 1750 and the larger ones up to 16 MiB. A
; KEXT of KIND_MEMORY (tag.inc, "Entry tables"), its entry table
; (sdk/xmem.inc) in its tag; with no REU its probe declines and it is
; given back.
;
; The REU is lent in units of XM_UNIT (4 KiB) bytes. Its first unit holds
; the table of owners, a byte a unit: OWNER_NONE free, an owner for a
; block's first unit, MORE for the units after it; the table's own unit
; is the system's. The table is read only when allocating and freeing,
; 256 bytes at a time, into buf. The count of free units is kept here.
;
; For the kernel's allocator (XM_OUT to XM_DROP) a handle's block that
; goes out lies at a place as large, its header first; the kernel keeps
; the place in the handle's master pointer.
;
; Pages (XM_TAKE, XM_GIVE) are the system's: a place of up to a unit's
; pages lies in a unit of the pool, whose pages in use are bits in its
; word of the map, which follows the table in the REU (a word a unit,
; $FFFF for a unit not the pool's, or full); a larger one has units of
; its own, as a block. The table and the map take the first units.
;
; Copying holds the processor while the REU works, interrupts included,
; so it goes in pieces of PIECE bytes, between which the raster
; interrupt can come in time. Every copy goes through dma, which a unit
; test points at a stand-in in plain memory.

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
MORE            = $FF           ; in the table: a block's unit after its first
UNIT_PAGES      = XM_UNIT / XM_PAGE
PROBE_LEN       = 8             ; bytes the probe copies there and back

        .segment "TAG"

        EXTENSION KIND_MEMORY, 1, 20, 0, start, 0, probe, 0, 0, 0, entries, "REU"

        .segment "DATA"

; The copy itself: the REU's, or a test's stand-in.
dma:    jmp     reu_dma

; Calls the visit routine walk is given.
visit:  jmp     $0000

        .segment "RODATA"

; What the probe copies there and back.
pattern: .byte  $55, $AA, $0F, $F0, $01, $80, $3C, $C3

        .segment "BSS"

units:      .res 2              ; the REU's units, the table's included
free:       .res 2              ; the free ones
buf:        .res 256            ; a piece of the table; the probe's bytes
c64:        .res 2              ; transfer's: the C64 address,
reu:        .res 3              ; the REU's, how many bytes, the command,
length:     .res 2              ; and whether the C64 address stays
command:    .res 1
fixed:      .res 1
byte:       .res 1              ; a byte copied alone
unit:       .res 2              ; walk's: the unit visited,
chunk:      .res 1              ; the table's page in buf,
dirty:      .res 1              ; not 0: buf changed
want:       .res 2              ; x_alloc's units; x_free's handle; x_owned's count
owner:      .res 1              ; the owner
run_start:  .res 2              ; x_alloc's: the free units found
run_len:    .res 2
mode:       .res 1              ; free_visit's: MODE_
clearing:   .res 1              ; not 0: in a block being freed, or counted
saves:      .res 9              ; probe_size's: the bytes it wrote over,
banks:      .res 1              ; the bank it tries, and the one it puts
undo:       .res 1              ; back (counted as saves are)

last:       .res 1              ; x_ended's last owner (owner the first)

pages:      .res 1              ; x_take's and x_give's
mask:       .res 2              ; those pages' bits, where tried
first:      .res 1              ; the first of them in the unit
place:      .res 2              ; the place worked on
word:       .res 2              ; a pool unit's word of the map
at:         .res 1              ; x_take's: the word's offset in buf

MODE_UNIT       = 0             ; free_visit frees the block at want,
MODE_OWNERS     = 1             ; every block of owner to last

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
        lda     #0
        sta     reu
        sta     reu + 1
        sta     reu + 2
        lda     #CMD_FETCH
        ldx     #PROBE_LEN
        jsr     buf_io                  ; buf: what was there
        lda     #<pattern
        ldx     #>pattern
        jsr     set_c64
        lda     #CMD_STASH
        jsr     reu_short
        lda     #CMD_FETCH
        ldx     #PROBE_LEN
        jsr     buf_at_end              ; buf + 128: what came back
        ldx     #PROBE_LEN - 1
@byte:
        lda     buf + 128,x
        cmp     pattern,x
        bne     @put_back
        dex
        bpl     @byte
        jsr     @put_back
        clc
        rts
@put_back:
        lda     #CMD_STASH
        ldx     #PROBE_LEN
        jsr     buf_io
@none:
        sec
        rts

; ------------------------------------------------------------------------
; Takes the REU: its size, the table cleared. The kernel then takes its
; entry table (TAG_TABLE).
;
; @return C  clear
; ------------------------------------------------------------------------
start:
        jsr     probe_size
        jsr     init_table
        clc
        rts

; ------------------------------------------------------------------------
; Finds how many units the REU has: 0 is marked in bank 0, then each bank
; 1, 2, 4 and on gets its own number until bank 0 changes, the addresses
; having wrapped round. The bytes written over are kept and put back.
; ------------------------------------------------------------------------
probe_size:
        lda     #0
        sta     reu
        sta     reu + 1
        sta     reu + 2
        jsr     peek
        sta     saves                   ; bank 0's
        lda     #0
        jsr     poke
        lda     #1                      ; (peek and poke change X and Y)
        sta     banks
        lda     #0
        sta     undo
@bank:
        lda     banks
        sta     reu + 2
        jsr     peek
        ldx     undo
        sta     saves + 1,x
        lda     banks
        jsr     poke
        lda     #0
        sta     reu + 2
        jsr     peek
        bne     @back                   ; wrapped: banks is the size
        inc     undo
        asl     banks
        bne     @bank
        dec     undo                    ; 256 banks: none wrapped, bank 128
                                        ; the last written

        ; Put back, the last first.
@back:
        lda     #1
        ldy     undo
        beq     @first
@shift:
        asl
        dey
        bne     @shift
@first:
        sta     reu + 2
        ldx     undo
        lda     saves + 1,x
        jsr     poke                    ; (changes byte)
        dec     undo
        bpl     @back
        lda     #0
        sta     reu + 2
        lda     saves
        jsr     poke

        ; The units: 16 a bank (banks 0 standing for 256).
        lda     banks
        sta     units
        lda     #0
        sta     units + 1
        ldx     #4
@times:
        asl     units
        rol     units + 1
        dex
        bne     @times
        lda     units
        ora     units + 1
        bne     @done
        lda     #>4096
        sta     units + 1
@done:
        rts

; ------------------------------------------------------------------------
; Makes every unit free but those the table and the pool's map fill
; (3 bytes a unit), which are the system's; no unit the pool's.
; ------------------------------------------------------------------------
init_table:
        lda     #0
        sta     reu
        sta     reu + 1
        sta     reu + 2
        lda     units
        ldx     units + 1
        ldy     #OWNER_NONE
        jsr     fill
        lda     units                   ; the map, after the table
        sta     reu
        lda     units + 1
        sta     reu + 1
        lda     units                   ; 2 * units bytes
        asl
        sta     word
        lda     units + 1
        rol
        sta     word + 1
        lda     word
        ldx     word + 1
        ldy     #$FF
        jsr     fill

        ; The units they fill: (3 * units + XM_UNIT - 1) / XM_UNIT.
        lda     word
        clc
        adc     units
        sta     word
        lda     word + 1
        adc     units + 1
        sta     word + 1
        lda     word
        clc
        adc     #<(XM_UNIT - 1)
        lda     word + 1
        adc     #>(XM_UNIT - 1)
        lsr
        lsr
        lsr
        lsr
        sta     pages
        lda     #0
        sta     reu
        sta     reu + 1
        lda     pages
        ldx     #0
        ldy     #OWNER_SYSTEM
        jsr     fill
        lda     units
        sec
        sbc     pages
        sta     free
        lda     units + 1
        sbc     #0
        sta     free + 1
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

; Says there is no room.
no_room:
        lda     #0
        tax
        sec
        rts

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
        ora     want + 1
        beq     no_room
        lda     free                    ; more than are free: at once
        cmp     want
        lda     free + 1
        sbc     want + 1
        bcc     no_room
        lda     #0
        sta     run_len
        sta     run_len + 1
        lda     #<alloc_visit
        ldx     #>alloc_visit
        jsr     walk
        lda     run_len                 ; found when the run is long enough
        cmp     want
        bne     no_room
        lda     run_len + 1
        cmp     want + 1
        bne     no_room

        ; Its first unit the owner's, the others MORE.
        lda     run_start
        sta     reu
        lda     run_start + 1
        sta     reu + 1
        lda     #0
        sta     reu + 2
        lda     owner
        jsr     poke
        jsr     next_reu
        lda     want
        sec
        sbc     #1
        tax
        lda     want + 1
        sbc     #0
        tay
        txa
        stx     length
        sty     length + 1
        ora     length + 1
        beq     @taken
        lda     length
        ldx     length + 1
        ldy     #MORE
        jsr     fill
@taken:
        lda     free
        sec
        sbc     want
        sta     free
        lda     free + 1
        sbc     want + 1
        sta     free + 1
        lda     run_start
        ldx     run_start + 1
        clc
        rts

; Counts free units together, stopping once there are want of them.
alloc_visit:
        cmp     #OWNER_NONE
        beq     @free
        lda     #0
        sta     run_len
        sta     run_len + 1
        clc
        rts
@free:
        lda     run_len
        ora     run_len + 1
        bne     @on
        lda     unit
        sta     run_start
        lda     unit + 1
        sta     run_start + 1
@on:
        inc     run_len
        bne     @enough
        inc     run_len + 1
@enough:
        lda     run_len
        cmp     want
        bne     @go_on
        lda     run_len + 1
        cmp     want + 1
        beq     @stop
@go_on:
        clc
        rts
@stop:
        sec
        rts

; ------------------------------------------------------------------------
; Gives a block back (XM_FREE); a handle that is none is ignored.
;
; @param A  the handle, low byte (X high byte)
; ------------------------------------------------------------------------
x_free:
        sta     want
        stx     want + 1
        lda     #MODE_UNIT
        beq     free_walk               ; always

; ------------------------------------------------------------------------
; Gives back every block of the owners whose memory went (XM_ENDED, the
; kernel's).
;
; @param Y  the first owner
; @param A  the last ($FF: all from the first on)
; ------------------------------------------------------------------------
x_ended:
        sty     owner
        sta     last
        lda     #MODE_OWNERS
free_walk:
        sta     mode
        lda     #0
        sta     clearing
        lda     #<free_visit
        ldx     #>free_visit
        jsr     walk
        clc
        rts

; Frees a unit that is one of those wanted, and the units after it.
free_visit:
        cmp     #MORE
        bne     @first
        lda     clearing
        beq     @keep
        bne     @clear                  ; always
@first:
        ldy     #0
        sty     clearing
        cmp     #OWNER_NONE
        beq     @keep
        ldy     unit                    ; never the table's
        bne     @test
        ldy     unit + 1
        beq     @keep
@test:
        ldy     mode
        beq     @unit
        cmp     owner
        bcc     @keep                   ; below the first
        cmp     last
        beq     @found
        bcc     @found                  ; not past the last
@keep:
        clc
        rts
@unit:
        lda     unit                    ; the block's first unit?
        cmp     want
        bne     @past
        lda     unit + 1
        cmp     want + 1
        beq     @found
@past:
        lda     unit + 1                ; past it: done
        cmp     want + 1
        bne     @compared
        lda     unit
        cmp     want
@compared:
        rts                             ; C set past it: stop
@found:
        inc     clearing
@clear:
        lda     #OWNER_NONE
        sta     buf,x
        lda     #1
        sta     dirty
        inc     free
        bne     @kept
        inc     free + 1
@kept:
        clc
        rts

; ------------------------------------------------------------------------
; Counts the units an owner has (XM_OWNED): a loop of its own, as walk
; takes half a second for the 4096 units of 16 MiB.
;
; @param Y  the owner
; @return A  how many, low byte (X high byte); C clear
; ------------------------------------------------------------------------
x_owned:
        sty     owner
        lda     #0
        sta     want
        sta     want + 1
        sta     clearing
        sta     chunk
@chunk:
        lda     #CMD_FETCH
        jsr     table_io
        ldy     clearing                ; Y not 0: in a block of the owner's
        ldx     #0
@unit:
        lda     buf,x
        beq     @not                    ; OWNER_NONE
        cmp     #MORE
        beq     @more
        cmp     owner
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
        cpx     units                   ; the low byte: 0 from 256 units on,
        bne     @unit                   ; which are whole pages
        sty     clearing
        inc     chunk
        lda     chunk
        cmp     units + 1
        bcc     @chunk
        lda     want
        ldx     want + 1
        clc
        rts
        .assert OWNER_NONE = 0, error

; ------------------------------------------------------------------------
; Calls a routine for each unit's byte in the table, in order, a piece of
; it in buf at a time, put back when the routine changed it.
;
; @param A  the routine, low byte (X high byte): A the byte (buf,x), unit
;           the unit; it may change buf,x (setting dirty), and keeps X;
;           C set stops the walk
; ------------------------------------------------------------------------
walk:
        sta     visit + 1
        stx     visit + 2
        lda     #0
        sta     unit
        sta     unit + 1
@chunk:
        lda     unit + 1
        sta     chunk
        lda     #CMD_FETCH
        jsr     table_io
        lda     #0
        sta     dirty
        tax
@unit:
        lda     unit
        cmp     units
        lda     unit + 1
        sbc     units + 1
        bcs     @end
        lda     buf,x
        jsr     visit
        bcs     @end
        inc     unit
        bne     @next
        inc     unit + 1
@next:
        inx
        bne     @unit
        jsr     flush
        jmp     @chunk
@end:
        ; fall through

; Puts buf back in the table if it changed.
flush:
        lda     dirty
        beq     @done
        lda     #CMD_STASH
        jmp     table_io
@done:
        rts

; ------------------------------------------------------------------------
; Copies the table's page chunk to or from buf.
;
; @param A  CMD_FETCH or CMD_STASH
; ------------------------------------------------------------------------
table_io:
        ldx     #0
        stx     reu
        stx     reu + 2
        ldx     chunk
        stx     reu + 1
        ldx     #0                      ; 256 bytes
        ; fall through

; ------------------------------------------------------------------------
; Copies X bytes (0: 256) between buf and reu.
;
; @param A  the command
; ------------------------------------------------------------------------
buf_io:
        pha
        lda     #<buf
        ldy     #>buf
        bne     short_at                ; always
buf_at_end:
        pha
        lda     #<(buf + 128)
        ldy     #>(buf + 128)
short_at:
        sta     c64
        sty     c64 + 1
        pla
        ; fall through

; Copies X bytes (0: 256) between c64 and reu.
reu_short:
        sta     command
        txa
        sta     length
        lda     #0
        cpx     #0
        bne     @low
        lda     #1                      ; 256
@low:
        sta     length + 1
        lda     #0
        sta     fixed
        lda     command
        jmp     transfer

; Sets c64 to A/X.
set_c64:
        sta     c64
        stx     c64 + 1
        ldx     #PROBE_LEN
        rts

; ------------------------------------------------------------------------
; Gives the byte at reu.
; ------------------------------------------------------------------------
peek:
        lda     #CMD_FETCH
        jsr     byte_io
        lda     byte
        rts

; ------------------------------------------------------------------------
; Writes A at reu.
; ------------------------------------------------------------------------
poke:
        sta     byte
        lda     #CMD_STASH
        ; fall through
byte_io:
        pha
        lda     #<byte
        ldy     #>byte
        ldx     #1
        bne     short_at                ; always

; ------------------------------------------------------------------------
; Fills A/X bytes at reu with Y.
; ------------------------------------------------------------------------
fill:
        sta     length
        stx     length + 1
        sty     byte
        lda     #<byte
        sta     c64
        lda     #>byte
        sta     c64 + 1
        lda     #FIX_C64
        sta     fixed
        lda     #CMD_STASH
        jmp     transfer

; Moves reu on by one.
next_reu:
        inc     reu
        bne     @done
        inc     reu + 1
        bne     @done
        inc     reu + 2
@done:
        rts

; ------------------------------------------------------------------------
; Takes a place of pages for the system (XM_TAKE): up to a unit's in a
; pool unit, the first that has them together (the map's words read a
; piece at a time), a new pool unit when none has; more as units.
;
; @param A  how many pages, 1 to 255
; @return A  the place, its first page, low byte (X high byte); C set
;            when there is no room
; ------------------------------------------------------------------------
x_take:
        sta     pages
        cmp     #UNIT_PAGES + 1
        bcc     @small
        adc     #UNIT_PAGES - 2         ; C set: + UNIT_PAGES - 1, rounded up
        ror                             ; the carry back in: 9 bits / 16
        lsr
        lsr
        lsr
        ldx     #0
        ldy     #OWNER_SYSTEM
        jsr     x_alloc
        bcs     @done
        sta     place
        stx     place + 1
        ldx     #4                      ; a unit's first page: times 16
@times:
        asl     place
        rol     place + 1
        dex
        bne     @times
        lda     place
        ldx     place + 1
        clc
@done:
        rts

@small:
        lda     #0
        sta     unit
        sta     unit + 1
@chunk:
        jsr     map_reu                 ; the words from unit's on, in buf
        lda     #CMD_FETCH
        ldx     #0
        jsr     buf_io
        lda     #0
        sta     at
@word:
        lda     unit
        cmp     units
        lda     unit + 1
        sbc     units + 1
        bcs     @new                    ; past the last unit: none has them
        ldy     at
        lda     buf + 1,y
        sta     word + 1
        lda     buf,y
        sta     word
        and     word + 1
        cmp     #$FF
        beq     @next                   ; full, or not the pool's
        jsr     fit
        bcc     found
@next:
        inc     unit
        bne     @on
        inc     unit + 1
@on:
        inc     at
        inc     at
        bne     @word
        beq     @chunk                  ; always

        ; None has them: a new pool unit.
@new:
        lda     #1
        ldx     #0
        ldy     #OWNER_SYSTEM
        jsr     x_alloc
        bcs     @done
        sta     unit
        stx     unit + 1
        lda     #0
        sta     word
        sta     word + 1
        jsr     fit                     ; always, at its first page
        ; fall through

; ------------------------------------------------------------------------
; Takes the pages fit found in pool unit unit, whose word is in word.
;
; @return A  the place, low byte (X high byte); C clear
; ------------------------------------------------------------------------
found:
        lda     word
        ora     mask
        sta     word
        lda     word + 1
        ora     mask + 1
        sta     word + 1
        jsr     map_reu
        lda     #CMD_STASH
        jsr     word_io
        lda     unit                    ; the unit's first page, plus first
        sta     place
        lda     unit + 1
        sta     place + 1
        ldx     #4
@times:
        asl     place
        rol     place + 1
        dex
        bne     @times
        lda     place
        ora     first
        ldx     place + 1
        clc
        rts

; ------------------------------------------------------------------------
; Finds pages free together in word, the lowest first.
;
; @param pages  how many, 1 to UNIT_PAGES
; @return C  clear when found: mask their bits, first the first's number
; ------------------------------------------------------------------------
fit:
        jsr     make_mask
        lda     #0
        sta     first
@try:
        lda     mask
        and     word
        bne     @on
        lda     mask + 1
        and     word + 1
        beq     @done                   ; C clear (from make_mask, asl)
@on:
        inc     first
        asl     mask
        rol     mask + 1
        bcc     @try                    ; past the unit's last page: none
@done:
        rts

; ------------------------------------------------------------------------
; Sets mask to pages bits from the lowest (UNIT_PAGES at most).
;
; @return C  clear
; ------------------------------------------------------------------------
make_mask:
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
        clc
        rts

; ------------------------------------------------------------------------
; Points reu at the map's word of unit: after the table, two bytes a
; unit.
; ------------------------------------------------------------------------
map_reu:
        lda     unit
        asl
        sta     reu
        lda     unit + 1
        rol
        sta     reu + 1
        lda     reu
        clc
        adc     units
        sta     reu
        lda     reu + 1
        adc     units + 1
        sta     reu + 1
        lda     #0
        sta     reu + 2
        rts

; ------------------------------------------------------------------------
; Copies word to or from reu.
;
; @param A  the command
; ------------------------------------------------------------------------
word_io:
        pha
        lda     #<word
        ldy     #>word
        ldx     #2
        jmp     short_at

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
        sta     place
        sta     unit
        stx     place + 1
        stx     unit + 1
        and     #UNIT_PAGES - 1
        sta     first
        ldx     #4                      ; its unit: the place / 16
@unit:
        lsr     unit + 1
        ror     unit
        dex
        bne     @unit
        lda     pages
        cmp     #UNIT_PAGES + 1
        bcc     @small
        lda     unit
        ldx     unit + 1
        jmp     x_free

@small:
        jsr     map_reu
        lda     #CMD_FETCH
        jsr     word_io
        jsr     make_mask
        ldy     first
        beq     @placed
@shift:
        asl     mask
        rol     mask + 1
        dey
        bne     @shift
@placed:
        lda     mask
        eor     #$FF
        and     word
        sta     word
        lda     mask + 1
        eor     #$FF
        and     word + 1
        sta     word + 1
        ora     word
        bne     @put
        lda     #$FF                    ; its last pages: the unit goes, and
        sta     word                    ; is no longer the pool's
        sta     word + 1
        jsr     @put
        lda     unit
        ldx     unit + 1
        jmp     x_free
@put:
        lda     #CMD_STASH
        jsr     word_io
        clc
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
        ldy     #H_SIZE                 ; its pages, rounded up
        lda     (r0),y
        cmp     #1
        iny
        lda     (r0),y
        adc     #0
        jsr     x_take
        bcs     @done
        jsr     place_at
        lda     r0
        sta     c64
        lda     r0+1
        sta     c64 + 1
        ldy     #H_SIZE
        lda     (r0),y
        sta     length
        iny
        lda     (r0),y
        sta     length + 1
        lda     #CMD_STASH
        jsr     copy
        lda     place
        ldx     place + 1
        clc
@done:
        rts

; ------------------------------------------------------------------------
; Reads the header of a block out (XM_LOOK), into buf.
;
; @param A  its place, low byte (X high byte)
; @return A  its size, low byte (X high byte); Y its flags; C clear
; ------------------------------------------------------------------------
x_look:
        jsr     place_at
        lda     #CMD_FETCH
        ldx     #HEADER
        jsr     buf_io
        lda     buf + H_SIZE
        ldx     buf + H_SIZE + 1
        ldy     buf + H_FLAGS
        clc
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
        sta     reu
        clc
        adc     r0
        sta     c64
        lda     r0+1
        adc     #0
        sta     c64 + 1
        lda     #CMD_FETCH
        jsr     copy
        jmp     give_looked

; ------------------------------------------------------------------------
; Gives a block's place back (XM_DROP).
;
; @param A  the place, low byte (X high byte)
; @return C  clear
; ------------------------------------------------------------------------
x_drop:
        jsr     x_look
        ; fall through

; Gives back place, the block's header in buf.
give_looked:
        lda     buf + H_SIZE            ; its pages, rounded up
        cmp     #1
        lda     buf + H_SIZE + 1
        adc     #0
        tay
        lda     place
        ldx     place + 1
        jmp     x_give

; ------------------------------------------------------------------------
; Sets place, and reu to its first byte.
;
; @param A  the place, low byte (X high byte)
; ------------------------------------------------------------------------
place_at:
        sta     place
        stx     place + 1
        sta     reu + 1
        stx     reu + 2
        lda     #0
        sta     reu
        rts

; Copies length bytes between c64 and reu, command A.
copy:
        ldy     #0
        sty     fixed
        jmp     transfer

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
        lda     r0
        sta     c64
        lda     r0+1
        sta     c64 + 1

        ; The block's start: its unit times XM_UNIT (the bank its high
        ; 8 of 12 bits, the page its low 4 times 16); then the offset.
        lda     r1
        asl
        asl
        asl
        asl
        sta     reu + 1
        lda     r1
        lsr
        lsr
        lsr
        lsr
        sta     byte
        lda     r1+1
        asl
        asl
        asl
        asl
        ora     byte
        sta     reu + 2
        lda     r2
        sta     reu
        lda     reu + 1
        clc
        adc     r2+1
        sta     reu + 1
        lda     reu + 2
        adc     r3
        sta     reu + 2
        lda     #0
        sta     fixed
        lda     command
        jsr     transfer
        clc
        rts

; ------------------------------------------------------------------------
; Copies length bytes between c64 and reu, in pieces of PIECE bytes;
; with fixed (FIX_C64), from the one byte at c64.
;
; @param A  the command
; ------------------------------------------------------------------------
transfer:
        sta     command
        lda     c64
        sta     REU_C64
        lda     c64 + 1
        sta     REU_C64 + 1
        lda     reu
        sta     REU_REU
        lda     reu + 1
        sta     REU_REU + 1
        lda     reu + 2
        sta     REU_REU + 2
        lda     fixed
        sta     REU_CONTROL
@piece:
        lda     length
        ora     length + 1
        beq     @done
        ldx     length
        ldy     length + 1
        cpy     #>PIECE
        bcc     @rest
        ldx     #<PIECE
        ldy     #>PIECE
@rest:
        stx     REU_LENGTH
        sty     REU_LENGTH + 1
        txa
        eor     #$FF
        sec
        adc     length
        sta     length
        tya
        eor     #$FF
        adc     length + 1
        sta     length + 1
        lda     command
        jsr     dma                     ; the addresses move on after it
        jmp     @piece
@done:
        lda     #0
        sta     REU_CONTROL
        rts

; ------------------------------------------------------------------------
; The REU's copy: the command given, it holds the processor until done.
;
; @param A  the command
; ------------------------------------------------------------------------
reu_dma:
        sta     REU_COMMAND
        rts
