; The screen's mode (src/kernel/video.s, docs/plan.md, "The screen is the
; program's"): video_mode sets the VIC-II's bank, mode and where in the
; bank the screen and the characters or the bitmap are.

; The modes, for A.
VM_TEXT         = 0             ; 40 by 25 characters, a colour each
VM_MULTI_TEXT   = 1             ; multicolour characters
VM_BITMAP       = 2             ; 320 by 200, two colours a cell
VM_MULTI_BITMAP = 3             ; 160 by 200, four colours a cell
VM_EXTENDED     = 4             ; 64 characters, four background colours
VM_COUNT        = 5

; The VIC-II's memory value for Y: the screen's offset in the bank (a
; multiple of $0400) and the characters' or the bitmap's (a multiple of
; $0800; a bitmap's is $0000 or $2000).
.define VIDEO_MEMORY(screen, graphics) ((((screen) / $0400) << 4) | (((graphics) / $0800) << 1))

; The kernel's own text screen (the desktop's): bank 3, the screen at
; $C000, its characters at $C800.
VIDEO_KERNEL_BANK = 3
VIDEO_KERNEL_MEMORY = VIDEO_MEMORY($0000, $0800)

; sprite_take's: any sprite free.
SPRITE_ANY      = $FF
