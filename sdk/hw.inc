; The C64's hardware registers the system uses, and where the system puts
; the screen, the pointer sprite and the character set in VIC bank 3
; (docs/plan.md, "Memory").

; The 6510's own port: which ROMs and I/O are banked in.
CPU_PORT        = $01
BANK_IO         = $35           ; RAM, I/O at $D000 (BASIC and KERNAL out)
BANK_CHARROM    = $31           ; RAM, character ROM at $D000
BANK_RAM        = $34           ; RAM alone: what is under the I/O chips
        .assert BANK_IO = BANK_RAM + 1, error, "dec and inc of CPU_PORT go from one to the other"

; VIC-II.
VIC_SPR0_X      = $D000
VIC_SPR0_Y      = $D001
VIC_SPR_XHI     = $D010         ; bit 8 of each sprite's X
VIC_CTRL1       = $D011
VIC_RASTER      = $D012
VIC_SPR_ENABLE  = $D015
VIC_CTRL2       = $D016         ; multicolour (bit 4), 38/40 columns, X scroll
VIC_MEMPTR      = $D018
VIC_SPR_TALL    = $D017         ; sprites of double height,
VIC_SPR_BEHIND  = $D01B         ; behind the characters,
VIC_SPR_MULTI   = $D01C         ; multicolour,
VIC_SPR_WIDE    = $D01D         ; and of double width: a bit each
VIC_IRQ         = $D019
VIC_IRQ_ENABLE  = $D01A
VIC_BORDER      = $D020
VIC_PAPER       = $D021
VIC_SPR0_COLOR  = $D027

; SID: three voices of SID_VOICE registers each, then the filter's and the
; volume (ext/sound.s); the paddle lines, which the 1351 mouse drives.
SID             = $D400
SID_FREQ        = SID           ; 2: a voice's pitch,
SID_PULSE       = SID + 2       ; 2: pulse width (12 bits),
SID_CONTROL     = SID + 4       ; 1: waveform, and bit 0 the gate,
SID_AD          = SID + 5       ; 1: attack and decay,
SID_SR          = SID + 6       ; 1: sustain and release
SID_VOICE       = 7
SID_VOLUME      = $D418         ; bits 0 to 3; the filter's kind above
SID_POT_X       = $D419
SID_POT_Y       = $D41A

COLOR_RAM       = $D800

; CIA 1: the keyboard matrix and the control ports.
CIA1_PRA        = $DC00         ; keyboard rows out; bits 6-7 pick the paddle port
CIA1_PRB        = $DC01         ; keyboard columns in; control port 1
CIA1_DDRA       = $DC02
CIA1_DDRB       = $DC03
CIA1_ICR        = $DC0D

; CIA 2: the VIC bank, and the NMI.
CIA2_PRA        = $DD00
CIA2_DDRA       = $DD02
CIA2_TIMER_A    = $DD04         ; 2: the kernel's nmi_hold's
CIA2_CRA        = $DD0E         ; and its control: not 0 while the NMI is held
CIA2_ICR        = $DD0D

; The character ROM's second set (lower and upper case), with the KERNAL
; out and CPU_PORT = BANK_CHARROM.
CHARROM_SET2    = $D800

; VIC bank 3.
SCREEN          = $C000
SPRITE_POINTERS = $C3F8
POINTER_SPRITE  = $C400         ; sprite block 16 of the bank
CHARSET         = $C800

; Colours.
COLOR_BLACK     = 0
COLOR_WHITE     = 1
COLOR_BLUE      = 6
COLOR_LIGHTBLUE = 14
COLOR_GREY      = 12            ; disabled menu items
