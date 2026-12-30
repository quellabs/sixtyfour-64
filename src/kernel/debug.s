; The debug build's checks (docs/plan.md, "A build that shows mistakes"):
; in the kernel only when it is assembled with DEBUG (build.ps1 -Debug).
;
; The jump table reaches each entry that changes the heap (debug.inc)
; through a wrapper here, which checks the heap before the call and after
; it. A fault stops the machine with the error page: which check failed,
; where in the heap, the address of the call, and whether the heap was
; whole before it. The allocator's own part, which moves every block at
; every allocation, is shake (memory.s).
;
; Its code and texts are not in the kernel's part of memory, which has no
; room for them: the debug build keeps the heap's top, from the pointer's
; sprite to the character set (the DEBUG segment, cfg/system.cfg), for
; them, and the heap ends there (system.s).
;
; The checks, by their numbers on the page:
;
;   1  the groups of master pointers: each a block of the system's, one
;      naming the next, to an end
;   2  the blocks: each at least a header long, one after the other up to
;      the heap's end
;   3  a block's kind and flags are known ones; a free block is no one's,
;      any other someone's
;   4  a handle's block names a master pointer of the same owner, which
;      names the block; a fixed block names one of its owner, or none
;   5  every master pointer with an address has its block
;   6  whoever has a block, beyond the system, the libraries and the main
;      program, has a program: code of its own

        .ifdef DEBUG

        .include "memory.inc"
        .include "debug.inc"

        .export heap_check, wrapped_back

        .importzp r0, r1, r2, r3
        .importzp heap_start, heap_end, groups ; memory.s's
        .import error_halt

BF_UNUSED       = %00010000     ; no block has these (shake's mark is gone
                                ; when it is done)
OWNER_BYTES     = 4             ; a bit for each owner, by its low 5 bits:
                                ; the desktop's are below 32 (app.inc)
RETURN          = 13
ANSWER          = 4             ; the page's last word: "yes." or "no. "

        .segment "DEBUG"                ; (the kernel's BSS is full)

kept_a:     .res 1              ; wrapped's: the registers round a check
kept_x:     .res 1
kept_y:     .res 1
kept_p:     .res 1
kept_r:     .res 8              ; heap_check's: r0 to r3
when:       .res 1              ; 0 before the call, ANSWER after it
rule:       .res 1              ; the check being done
at_stack:   .res 1              ; the stack as heap_check was called
left:       .res 1              ; the groups it may still pass
count:      .res 2              ; master pointers with an address, less
owners:     .res OWNER_BYTES    ; handles' blocks; then who has code
        .assert owners = count + 2, error, "heap_check clears both as one"

        .segment "DEBUG"

text:       .byte "Heap check "
text_rule:  .byte "0 failed at $"
text_where: .byte "0000,", RETURN
            .byte "at the call at $"
text_call:  .byte "0000.", RETURN
            .byte "Whole before the call: "
text_whole: .byte "yes.", 0

        .segment "DEBUG"

answers:    .byte "no. ", "yes."
        .assert * - answers = 2 * ANSWER, error, "two answers of ANSWER bytes"
bits:       .byte 1, 2, 4, 8, 16, 32, 64, 128

        .segment "DEBUG"

; ------------------------------------------------------------------------
; The wrappers: dbg_ and the entry's name, which the jump table goes to.
; ------------------------------------------------------------------------
.macro ENTRY name
        .import name
        .export .ident(.concat("dbg_", .string(name)))
.ident(.concat("dbg_", .string(name))):
        jsr     wrapped
        .word   name
.endmacro

        HEAP_ENTRIES

; ------------------------------------------------------------------------
; Calls the entry whose address follows the JSR that came here, as its
; caller would, the heap checked before and after it. The entry gets A, X
; and Y, and r0 to r3, as they were; the caller gets them, and the flags,
; as the entry left them.
;
; Nothing of a call is kept across the entry, which may come here again
; (an extension giving a block back as a program ends).
; ------------------------------------------------------------------------
wrapped:
        sta     kept_a
        stx     kept_x
        sty     kept_y
        pla                             ; where the JSR was, less 1
        sta     @read + 1
        pla
        sta     @read + 2
        ldy     #2
@read:
        lda     $FFFF,y                 ; written above
        sta     @call,y
        dey
        bne     @read
        tya                             ; 0: before the call
        jsr     heap_check
        lda     kept_a
        ldx     kept_x
        ldy     kept_y
@call:
        jsr     $FFFF                   ; the entry, written above
wrapped_back:                           ; memory.s's: mem_lock with no room
        php                             ; leaves from here
        sta     kept_a
        stx     kept_x
        sty     kept_y
        pla
        sta     kept_p
        lda     #ANSWER                 ; after the call
        jsr     heap_check
        lda     kept_p
        pha
        lda     kept_a
        ldx     kept_x
        ldy     kept_y
        plp
        rts

; ------------------------------------------------------------------------
; Checks the heap (the checks' numbers: above). When it is whole, returns
; with r0 to r3 as they were; else the machine stops with the error page.
;
; @param A  0 before a call, ANSWER after it: the page's last word
; The address after its own on the stack is the call's.
; ------------------------------------------------------------------------
heap_check:
        sta     when
        tsx
        stx     at_stack
        ldx     #7
@keep:
        lda     r0,x
        sta     kept_r,x
        dex
        bpl     @keep

        ldx     #OWNER_BYTES + 1
        lda     #0
        sta     left
@clear:
        sta     count,x
        dex
        bpl     @clear

        ; Check 1: the groups, r0 each in turn; their master pointers
        ; with an address counted (one not in use has none).
        lda     #1
        sta     rule
        lda     groups
        ldx     groups + 1
@group:
        sta     r0
        stx     r0+1
        txa
        beq     @blocks                 ; the last one's next
        lda     r0
        sec
        sbc     #HEADER
        sta     r1
        txa
        sbc     #0
        sta     r1+1
        ldy     #H_FLAGS
        lda     (r1),y
        cmp     #BK_GROUP
        bne     @bad
        iny
        lda     (r1),y
        cmp     #OWNER_SYSTEM
        bne     @bad
        dec     left
        beq     @bad                    ; 255 passed: they go round
        ldy     #GROUP_ENTRIES + MP_ADDRESS + 1
@entry:
        lda     (r0),y
        cmp     #MP_OUT + 1
        bcc     @none                   ; purged, or out
        inc     count
        bne     @none
        inc     count + 1
@none:
        .assert MP_SIZE = 4, error, "four inys"
        iny
        iny
        iny
        iny
        cpy     #MP_GROUP_SIZE + MP_ADDRESS + 1
        bne     @entry
        ldy     #GROUP_NEXT + 1
        lda     (r0),y
        tax
        dey
        lda     (r0),y
        jmp     @group
@bad:
        jmp     broken

@blocks:
        lda     heap_start
        ldx     heap_start + 1
@block:
        sta     r0
        stx     r0+1
        cmp     heap_end
        bne     @one
        cpx     heap_end + 1
        bne     @one
        jmp     @counted

        ; Check 2: its size, r3 where it ends.
@one:
        lda     #2
        sta     rule
        ldy     #H_SIZE + 1
        lda     (r0),y
        bne     @sized
        dey
        lda     (r0),y
        cmp     #HEADER
        bcc     @broken
@sized:
        ldy     #H_SIZE
        lda     (r0),y
        clc
        adc     r0
        sta     r3
        iny
        lda     (r0),y
        adc     r0+1
        sta     r3+1
        bcs     @broken                 ; past 64 KiB
        lda     heap_end
        cmp     r3
        lda     heap_end + 1
        sbc     r3+1
        bcc     @broken                 ; past the heap's end

        ; Check 3: its kind, its flags and its owner.
        inc     rule
        .assert H_FLAGS = H_SIZE + 2 && H_OWNER = H_FLAGS + 1, error, "heap_check's inys"
        iny
        lda     (r0),y
        tax
        and     #BF_UNUSED
        bne     @broken
        iny
        txa
        and     #BK_KIND
        bne     @used
        txa
        ora     (r0),y
        bne     @broken                 ; free, with a flag or an owner
        beq     @next                   ; always
@broken:
        jmp     broken
@used:
        cmp     #BK_KIND
        beq     @broken                 ; no such kind
        lda     (r0),y
        beq     @broken                 ; no one's

        ; Check 4: its master pointer, r1: of the same owner, and for a
        ; handle's block naming it.
        inc     rule
        ldy     #H_MASTER + 1
        lda     (r0),y
        sta     r1+1
        dey
        lda     (r0),y
        sta     r1
        .assert BK_FIXED = 1 && BK_HANDLE = 2, error, "heap_check tells a fixed block by bit 0"
        txa
        lsr
        bcc     @owner
        lda     r1+1                    ; a fixed block's: none (no master
        beq     @next                   ; pointer is in page 0), or its code's
@owner:
        ldy     #MP_OWNER
        lda     (r1),y
        ldy     #H_OWNER
        cmp     (r0),y
        bne     @broken
        txa
        lsr
        bcs     @next                   ; a fixed block: that is all
        .assert MP_ADDRESS = 0, error, "heap_check reads MP_ADDRESS at 0"
        ldy     #MP_ADDRESS
        lda     r0
        adc     #HEADER                 ; C clear
        eor     (r1),y                  ; (keeps C for the high byte)
        bne     @broken
        iny
        lda     r0+1
        adc     #0
        eor     (r1),y
        bne     @broken
        lda     count
        bne     @less
        dec     count + 1
@less:
        dec     count
        txa                             ; code: its owner has a program
        and     #BF_STAYS
        beq     @next
        ldy     #H_OWNER
        lda     (r0),y
        jsr     owner_bit
        ora     owners,x
        sta     owners,x
@next:
        lda     r3
        ldx     r3+1
        jmp     @block

        ; Check 5: as many handles' blocks as master pointers with an
        ; address.
@counted:
        lda     #5
        sta     rule
        lda     count
        ora     count + 1
        bne     broken

        ; Check 6: the blocks' owners.
        inc     rule
        lda     heap_start
        ldx     heap_start + 1
@owned:
        sta     r0
        stx     r0+1
        cmp     heap_end
        bne     @whose
        cpx     heap_end + 1
        beq     @whole
@whose:
        ldy     #H_OWNER
        lda     (r0),y
        cmp     #OWNER_MAIN + 1
        bcc     @has                    ; (a free block's: OWNER_NONE)
        jsr     owner_bit
        and     owners,x
        beq     broken
@has:
        ldy     #H_SIZE
        lda     (r0),y
        clc
        adc     r0
        pha
        iny
        lda     (r0),y
        adc     r0+1
        tax
        pla
        jmp     @owned

@whole:
        ldx     #7
@back:
        lda     kept_r,x
        sta     r0,x
        dex
        bpl     @back
        rts

; ------------------------------------------------------------------------
; Stops the machine with the page: the check in rule, r0 where, the call
; from the stack, the last word by when.
; ------------------------------------------------------------------------
broken:
        lda     rule
        ora     #'0'
        sta     text_rule
        lda     r0+1
        ldy     #text_where - text
        jsr     hex
        lda     r0
        jsr     hex
        ldx     at_stack                ; the call: 2 before where it
        lda     $0103,x                 ; returns to, less 1
        sec
        sbc     #2
        pha
        lda     $0104,x
        sbc     #0
        ldy     #text_call - text
        jsr     hex
        pla
        jsr     hex
        ldx     when
        ldy     #0
@word:
        lda     answers,x
        sta     text_whole,y
        inx
        iny
        cpy     #ANSWER
        bne     @word
        lda     #<text
        ldx     #>text
        jmp     error_halt

; ------------------------------------------------------------------------
; Writes a byte as two hexadecimal digits into the page's text.
;
; @param A  the byte
; @param Y  where in text
; @return Y  where the next goes
; ------------------------------------------------------------------------
hex:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr     @digit
        pla
@digit:
        and     #$0F
        cmp     #10                     ; C set: a letter
        sed                             ; $0A + $30 + 1 is $41, 'A'
        adc     #'0'
        cld
        sta     text,y
        iny
        rts

; ------------------------------------------------------------------------
; Gives an owner's byte in owners, and its bit there.
;
; @param A  the owner
; @return X  the byte; A the bit
; Changes Y.
; ------------------------------------------------------------------------
owner_bit:
        pha
        and     #7
        tay
        pla
        lsr
        lsr
        lsr
        and     #OWNER_BYTES - 1
        tax
        lda     bits,y
        rts

        .endif
