# Builds SIXTYFOUR/64: assembles src (each folder in it), links the system with cfg/system.cfg,
# the boot loader in boot with cfg/boot.cfg and a splash (boot/<splash>:
# its splash.s, and its logo and icons made from its logo.txt and *.icn,
# when it has them), links each extension in ext as an o65
# file (cfg/program.cfg) with its icon (ext/<name>.icn) in its header, and
# writes build/sixtyfour64.d64: the boot loader's first stage first, so
# LOAD"*",8 finds it, then the libraries and widgets (near the
# directory, as they are read most), its second as LOADER, the system
# (packed) as SYSTEM, the system's settings as SETTINGS (SEQ), then the
# extensions as USR files named <name>, with no suffix. -Test also builds
# the programs in tests\files as o65 files (cfg/program.cfg) and runs the
# unit tests in tests under sim65. -Main names the main program the
# kernel starts (decision 1 of step 10): DESKTOP, or one of the programs
# in programs (all are written to the disk). -Splash names the boot
# loader's splash, a folder in boot: when not given, the main program's
# own (boot/<main>), else plain (boot/plain). -Debug builds the kernel
# that shows mistakes (docs/plan.md, "A build that shows mistakes"): it
# moves every block that may move at every allocation, and checks the
# heap round every call that changes it.
#
# -Programs names a folder outside this one, for a program with a
# repository of its own (docs/programs.md, "A program elsewhere"): its
# main programs (*.s), of which -Main is one, and in placed\ its placed
# files, each with a line "; place: <address>". The disk then has the
# system, the extensions and these alone: no DESKTOP, application,
# library or widget. -BuildIn names the folder to build in, build when
# not given.
#
# Tools: cc65 from $env:CC65_HOME, tools\cc65 or the PATH; VICE's c1541
# from $env:VICE_HOME, C:\GTK3VICE-3.8-win64\bin or the PATH; exomizer
# (built from its source, with its exodecrs\exodecrunch.s) from
# $env:EXOMIZER_HOME or tools\exomizer.

param(
    [switch]$Test,
    [switch]$Debug,
    [string]$Main = 'DESKTOP',
    [string]$Splash = '',
    [string]$Programs = '',
    [string]$BuildIn = ''
)

$ErrorActionPreference = 'Stop'
$root  = $PSScriptRoot
# PowerShell's own idea of the current folder, which .NET does not share.
function Get-FullPath([string]$path) {
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
}
$build = $(if ($BuildIn) { Get-FullPath $BuildIn } else { Join-Path $root 'build' })
$elsewhere = [bool]$Programs    # the main programs are not this folder's
$Programs = $(if ($elsewhere) { Get-FullPath $Programs } else { Join-Path $root 'programs' })
if ($elsewhere -and $Test) {
    throw "the unit tests need the whole system: -Test goes without -Programs"
}
$sdk   = Join-Path $root 'sdk'
$include = Join-Path $root 'src\include'   # the system's own include files

# Finds a tool's folder: the first of the candidates holding the program,
# else the folder the PATH gives.
function Find-Tool([string]$exe, [string[]]$candidates) {
    foreach ($dir in $candidates) {
        if ($dir -and (Test-Path (Join-Path $dir "$exe.exe"))) {
            return $dir
        }
    }
    $cmd = Get-Command $exe -ErrorAction SilentlyContinue
    if ($cmd) {
        return Split-Path $cmd.Source
    }
    throw "$exe not found: install it, or set the folder (see the top of build.ps1)"
}

# The o65 header options an icon and a copy of the tag ride in
# (src/boot.inc).
$O65_ICON = 0x10
$O65_TAG = 0x11
$O65_PACKED = 0x12
$O65_SEGMENTS = 0x13
$KIND_PACKED = 0x80
$KIND_NO_ICON = 0x40
$TAG_COMMON = 5
$TAG_HEAD = 7                   # an extension's: its priority and need too
$KIND_APPLICATION = 16
$KIND_SEGMENT = 20
$SEGMENTS_MAX = 8               # sdk/segment.inc
$SEGMENT_BLOCK = 254

# Reads an icon (src/boot.inc): a line "colour <n>", then 24 lines of 24
# characters, # for a pixel. Gives its colour and its nine characters,
# three rows of three, each from the top.
function Read-Icon([string]$path) {
    $lines = @(Get-Content $path)
    if ($lines.Count -ne 25 -or $lines[0] -notmatch '^colour\s+(\d+)$') {
        throw "${path}: not an icon (a colour line, then 24 lines of 24)"
    }
    $bytes = New-Object System.Collections.Generic.List[byte]
    $bytes.Add([byte][int]$Matches[1])
    for ($cellRow = 0; $cellRow -lt 3; $cellRow++) {
        for ($cellCol = 0; $cellCol -lt 3; $cellCol++) {
            for ($y = 0; $y -lt 8; $y++) {
                $line = $lines[1 + $cellRow * 8 + $y].PadRight(24)
                $byte = 0
                for ($x = 0; $x -lt 8; $x++) {
                    if ($line[$cellCol * 8 + $x] -eq '#') {
                        $byte = $byte -bor (0x80 -shr $x)
                    }
                }
                $bytes.Add([byte]$byte)
            }
        }
    }
    return ,$bytes.ToArray()
}

# Takes ld65's options out of an o65 file's header (its name, the
# assembler, the linker, the date: some 75 bytes), which the system only
# skips. For a file just linked, before the build's own options go in.
function Remove-LinkerOptions([string]$o65) {
    $data = [IO.File]::ReadAllBytes($o65)
    if ($data[7] -band 0x20) {
        throw "${o65}: a 32-bit o65 file"
    }
    $end = 26
    while ($data[$end] -ne 0) {
        $end += $data[$end]
    }
    [IO.File]::WriteAllBytes($o65, [byte[]]($data[0..25] + $data[$end..($data.Length - 1)]))
}

# Puts an icon into an o65 file's header, as the first option: its length
# (counting itself), O65_ICON, the icon. Only for 16-bit files, whose
# header ends at byte 26.
function Add-IconOption([string]$o65, [string]$iconPath) {
    $data = [IO.File]::ReadAllBytes($o65)
    if ($data[7] -band 0x20) {
        throw "${o65}: a 32-bit o65 file"
    }
    $icon = Read-Icon $iconPath
    $option = [byte[]](@([byte](2 + $icon.Length), [byte]$O65_ICON) + $icon)
    $result = [byte[]]($data[0..25] + $option + $data[26..($data.Length - 1)])
    [IO.File]::WriteAllBytes($o65, $result)
}

# The logo's characters (boot/logo.txt is drawn with these), each 4 pixels
# wide: a row of 4 bits from the top, the leftmost pixel the highest bit.
# Double lines lie on rows 2 and 5, columns 0 and 2.
$logoGlyphs = @{
    [char]0x0020 = @(0, 0, 0, 0, 0, 0, 0, 0)            # space
    [char]0x2588 = @(15, 15, 15, 15, 15, 15, 15, 15)    # full block
    [char]0x2550 = @(0, 0, 15, 0, 0, 15, 0, 0)          # double horizontal
    [char]0x2551 = @(10, 10, 10, 10, 10, 10, 10, 10)    # double vertical
    [char]0x2557 = @(0, 0, 14, 2, 2, 10, 10, 10)        # down and left
    [char]0x2554 = @(0, 0, 15, 8, 8, 11, 10, 10)        # down and right
    [char]0x255D = @(10, 10, 10, 2, 2, 14, 0, 0)        # up and left
    [char]0x255A = @(10, 10, 11, 8, 8, 15, 0, 0)        # up and right
}
$LOGO_ROWS = 6
$LOGO_COLS = 36
$LOGO_CHARS = 32

# Makes the logo's characters and screen for the boot loader: each pair of
# the art's characters is one character of the C64's. Two spaces are a
# space ($20); the other pairs get $80 on (boot/loader.s, LOGO_FIRST).
function Write-Logo([string]$art, [string]$charsFile, [string]$screenFile) {
    $rows = @(Get-Content -Encoding UTF8 $art)
    if ($rows.Count -ne $LOGO_ROWS) {
        throw "${art}: $LOGO_ROWS rows wanted"
    }
    $codes = @{}
    $chars = New-Object byte[] ($LOGO_CHARS * 8)
    $screen = New-Object System.Collections.Generic.List[byte]
    foreach ($row in $rows) {
        $row = $row.PadRight($LOGO_COLS * 2)
        if ($row.Length -gt $LOGO_COLS * 2) {
            throw "${art}: wider than $($LOGO_COLS * 2)"
        }
        for ($i = 0; $i -lt $LOGO_COLS * 2; $i += 2) {
            $pair = $row.Substring($i, 2)
            if ($pair -eq '  ') {
                $screen.Add([byte]0x20)
                continue
            }
            if (-not $codes.ContainsKey($pair)) {
                $n = $codes.Count
                if ($n -ge $LOGO_CHARS) {
                    throw "${art}: more than $LOGO_CHARS different pairs"
                }
                $left = $logoGlyphs[$pair[0]]
                $right = $logoGlyphs[$pair[1]]
                if (-not $left -or -not $right) {
                    throw "${art}: a character the logo cannot draw in '$pair'"
                }
                for ($y = 0; $y -lt 8; $y++) {
                    $chars[$n * 8 + $y] = [byte](($left[$y] -shl 4) -bor $right[$y])
                }
                $codes[$pair] = 0x80 + $n
            }
            $screen.Add([byte]$codes[$pair])
        }
    }
    [IO.File]::WriteAllBytes($charsFile, $chars)
    [IO.File]::WriteAllBytes($screenFile, $screen.ToArray())
}

# Writes an icon as a file of its bytes, for the boot loader to include.
function Write-Icon([string]$iconPath, [string]$file) {
    [IO.File]::WriteAllBytes($file, (Read-Icon $iconPath))
}

# Runs a tool and stops the build when it fails.
function Invoke-Tool([string]$exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$(Split-Path -Leaf $exe) failed ($LASTEXITCODE)"
    }
}

# Links a program as an o65 file (cfg\program.cfg), after a link at a fixed
# address (cfg\check.cfg) in which its assertions are checked: a wrong one
# stops the build there. ld65's warnings that it cannot evaluate them for
# the o65 file are left out.
function Invoke-ProgramLink([string]$out, [string]$obj, [string]$Place = '') {
    Invoke-Tool $ld65 @('-C', (Join-Path $root 'cfg\check.cfg'), '-o', $out, $obj)
    $ErrorActionPreference = 'Continue'     # here only: ld65's warnings are no errors
    $config = @('-C', (Join-Path $root 'cfg\program.cfg'))
    if ($Place) {
        $config = @('-C', (Join-Path $root 'cfg\placed.cfg'), '-D', "__PLACE__=$Place")
    }
    & $ld65 $config '-o' $out $obj 2>&1 |
        ForEach-Object { "$_" } |
        Where-Object { $_ -notmatch 'Cannot evaluate this source code assertion|Note: The assert message is' } |
        Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "ld65 failed ($LASTEXITCODE)"
    }
}

$cc65Bin = Find-Tool 'ca65' @(
    $(if ($env:CC65_HOME) { Join-Path $env:CC65_HOME 'bin' }),
    (Join-Path $root 'tools\cc65\bin'))
$viceBin = Find-Tool 'c1541' @($env:VICE_HOME, 'C:\GTK3VICE-3.8-win64\bin')
$ca65  = Join-Path $cc65Bin 'ca65.exe'
$ld65  = Join-Path $cc65Bin 'ld65.exe'
$cl65  = Join-Path $cc65Bin 'cl65.exe'
$sim65 = Join-Path $cc65Bin 'sim65.exe'
$c1541 = Join-Path $viceBin 'c1541.exe'
$exoHome = $(if ($env:EXOMIZER_HOME) { $env:EXOMIZER_HOME } else { Join-Path $root 'tools\exomizer' })
$exomizer = Join-Path $exoHome 'src\exomizer.exe'
$exodecrunch = Join-Path $exoHome 'exodecrs\exodecrunch.s'
if (-not (Test-Path $exomizer) -or -not (Test-Path $exodecrunch)) {
    throw "exomizer not found in ${exoHome}: build it there (see README.md)"
}

# The kernel's decruncher (src/io/decrunch.s): exomizer's own with its
# zero page moved to the 6 bytes from UNPACK_ZP on, but for where it
# writes, which is r0, set by the loader: so it reads only its bit buffer
# at its start, not that address.
# It asks the loader before it writes: a literal comes from get_literal,
# and take_sequence gives a sequence's length before it is copied.
# Its table is 16 bytes shorter: the high bytes of the 16 length entries,
# used only while those are made, lie where the last 16 low bytes are
# written after them.
$kernelExo = Join-Path $build 'decrunch'
New-Item -ItemType Directory -Force $kernelExo | Out-Null
$text = "; Exomizer's exodecrunch.s, its zero page addresses changed by build.ps1.`n" +
    [IO.File]::ReadAllText($exodecrunch)
$places = [ordered]@{ zp_len_lo = '$9e'; zp_len_hi = '$9f'; zp_src_lo = '$ae'
    zp_bits_hi = '$a7'; zp_bitbuf = '$fd' }
$offsets = @{ zp_len_lo = 0; zp_len_hi = 1; zp_src_lo = 2; zp_bits_hi = 4; zp_bitbuf = 5 }
foreach ($name in $places.Keys) {
    $line = '(?m)^' + $name + '\s*=\s*' + [regex]::Escape($places[$name])
    if ([regex]::Matches($text, $line).Count -ne 1) {
        throw "exodecrunch.s does not set $name as expected"
    }
    $text = [regex]::Replace($text, $line, "$name = UNPACK_ZP + $($offsets[$name])")
}
$changes = @(
    @('(?m)^zp_dest_lo = zp_bitbuf \+ 1', 'zp_dest_lo = r0'),
    @('(?m)^zp_dest_hi = zp_bitbuf \+ 2', 'zp_dest_hi = r0 + 1'),
    @('(?m)^        ldx #3\r?\n        mac_init_zp', "        jsr get_crunched_byte`n        sta zp_bitbuf"),
    @('(?m)^        jsr get_crunched_byte(\r?\n        sta \(zp_dest_lo\),y)', '        jsr get_literal$1'),
    @('(?m)^        ldx zp_len_lo(\r?\n(?:;.*\r?\n)+copy_next:)', '        jsr take_sequence$1'),
    @('(?m)^tabl_hi = decrunch_table \+ encoded_entries \* 2', 'tabl_hi = decrunch_table + encoded_entries * 2 - 16'),
    @('(?m)^        \.byte 0(?:,0){15}\r?\n(        \.byte 0(?:,0){11}\r?)$', '$1'))
foreach ($change in $changes) {
    if ([regex]::Matches($text, $change[0]).Count -ne 1) {
        throw "exodecrunch.s does not have $($change[0]) as expected"
    }
    $text = [regex]::Replace($text, $change[0], $change[1])
}
[IO.File]::WriteAllText((Join-Path $kernelExo 'exodecrunch.s'), $text)

New-Item -ItemType Directory -Force $build | Out-Null

# The main program the kernel starts, for src\kernel\mainprog.s.
$Main = $Main.ToUpper()
if (($elsewhere -or $Main -ne 'DESKTOP') -and -not (Test-Path (Join-Path $Programs "$Main.s"))) {
    throw "no main program $($Main) in $Programs"
}
# The files the start reads besides SYSTEM and the extensions (which the
# boot loader takes from the file SETTINGS on the disk), for its
# progress bar: the main program, and what it reads in its boot. They
# are the build's to know: DESKTOP's boot reads FONT and SHELL
# (src/desk/desk.s); another main program's are its own name only.
$BootFiles = @($Main)
if ($Main -eq 'DESKTOP') {
    $BootFiles += @('FONT', 'SHELL')
}
$bootNames = ($BootFiles | ForEach-Object { "`"$_`", 0" }) -join ', '
# The extensions in ext, but those in $optional: they are on the disk but
# not loaded at the start unless the user turns them on in EXTMANAGER.
# RAMDISK takes some 3.1 KB.
$optional = @('RAMDISK')
$kxtNames = (Get-ChildItem (Join-Path $root 'ext') -Filter '*.s' |
    Where-Object { $_.BaseName -notin $optional } |
    ForEach-Object { "`"$($_.BaseName.ToUpper())`", 0" }) -join ', '
[IO.File]::WriteAllText((Join-Path $build 'main.inc'),
    "; Written by build.ps1: the main program the kernel starts, and the`n" +
    "; files the start reads besides SYSTEM and the extensions.`n" +
    ".define MAIN_NAME `"$Main`"`n.define BOOT_NAMES $bootNames`n" +
    "; The extensions loaded at start unless the settings on the disk say other.`n" +
    ".define BOOT_EXTENSIONS $kxtNames`n")

# The settings on the disk, SETTINGS (disk/settings.s), which the boot
# loader has too for when that file is damaged.
$settings = Join-Path $build 'settings.seq'
Invoke-Tool $ca65 @('-I', $sdk, '-I', $build, '-o', (Join-Path $build 'settings_file.o'),
    (Join-Path $root 'disk\settings.s'))
Invoke-Tool $ld65 @('-C', (Join-Path $root 'cfg\settings.cfg'), '-o', $settings,
    (Join-Path $build 'settings_file.o'))

# Assemble every source: the kernel's (src\kernel, src\io) and the
# desktop's (src\tv, src\desk); with -Debug, DEBUG is defined for them.
$defines = @()
if ($Debug) {
    $defines = @('-D', 'DEBUG')
}
$objects = @()
$deskObjects = @()
$sources = @{}                  # each source of the system by its name, for the tests
foreach ($src in Get-ChildItem (Join-Path $root 'src') -Filter '*.s' -Recurse) {
    if ($sources.ContainsKey($src.BaseName)) {
        throw "two sources are named $($src.BaseName): their objects would clash"
    }
    $sources[$src.BaseName] = $src.FullName
    $obj = Join-Path $build ($src.BaseName + '.o')
    Invoke-Tool $ca65 (@('-g', '-I', $include, '-I', $sdk, '-I', $kernelExo,
        '-I', $build, '-o', $obj) + $defines + @($src.FullName))
    if (@('tv', 'desk') -contains $src.Directory.Name) {
        $deskObjects += $obj
    } else {
        $objects += $obj
    }
}

# Link the system, with a map and labels for VICE's monitor.
$prg = Join-Path $build 'system.prg'
Invoke-Tool $ld65 (@('-C', (Join-Path $root 'cfg\system.cfg'),
    '-m', (Join-Path $build 'system.map'),
    '-Ln', (Join-Path $build 'system.lbl'),
    '-o', $prg) + $objects)

# The system packed with exomizer (pack/unpack.s): it unpacks itself at
# its start, below the packed bytes, which end at BOOT_TABLE.
$packed = Join-Path $build 'system.packed.prg'
$exo = Join-Path $build 'system.exo'
Invoke-Tool $exomizer @('level', '-f', '-q', $prg, '-o', $exo)
if (0x0801 + (Get-Item $prg).Length - 2 -gt 0xAC00 - (Get-Item $exo).Length) {
    throw "the system is too large to unpack below its packed bytes"
}
Invoke-Tool $ca65 @('-I', $include, '-I', $sdk, '--bin-include-dir', $build,
    '-o', (Join-Path $build 'unpack.o'), (Join-Path $root 'pack/unpack.s'))
Invoke-Tool $ca65 @('-D', 'DECRUNCH_FORWARDS=1', '-D', 'INLINE_GET_BITS=1', '-o', (Join-Path $build 'exodecrunch.o'),
    $exodecrunch)
Invoke-Tool $ld65 @('-C', (Join-Path $root 'cfg/pack.cfg'), '-o', $packed,
    (Join-Path $build 'unpack.o'), (Join-Path $build 'exodecrunch.o'))

# The boot loader's mechanism and the splash, with the splash's logo and
# icons.
$bootDir = Join-Path $root 'boot'
if (-not $Splash) {
    $Splash = $Main.ToLower()
    if (-not (Test-Path (Join-Path $bootDir $Splash))) {
        $Splash = 'plain'
    }
}
$splashDir = Join-Path $bootDir $Splash.ToLower()
if (-not (Test-Path (Join-Path $splashDir 'splash.s'))) {
    throw "no splash $($Splash): it is a folder in boot with a splash.s"
}
$logo = Join-Path $splashDir 'logo.txt'
if (Test-Path $logo) {
    Write-Logo $logo (Join-Path $build 'logo_chars.bin') (Join-Path $build 'logo_screen.bin')
}
foreach ($icn in Get-ChildItem $splashDir -Filter '*.icn') {
    Write-Icon $icn.FullName (Join-Path $build ($icn.BaseName + '.icon'))
}
$bootObjects = @()
$bootSources = @(Get-ChildItem $bootDir -Filter '*.s') + @(Get-Item (Join-Path $splashDir 'splash.s'))
foreach ($src in $bootSources) {
    $obj = Join-Path $build ('boot_' + $src.BaseName + '.o')
    Invoke-Tool $ca65 @('-g', '-I', $include, '-I', $sdk, '-I', (Join-Path $root 'ext'), '-I', $build,
        '--bin-include-dir', $build, '-o', $obj, $src.FullName)
    $bootObjects += $obj
}
# Both stages in one link (cfg/boot.cfg), which writes loader.prg where
# ld65 runs.
$boot = Join-Path $build 'boot.prg'
$loader = Join-Path $build 'loader.prg'
Push-Location $build
try {
    Invoke-Tool $ld65 (@('-C', (Join-Path $root 'cfg\boot.cfg'),
        '-m', (Join-Path $build 'boot.map'),
        '-Ln', (Join-Path $build 'boot.lbl'),
        '-o', $boot) + $bootObjects)
} finally {
    Pop-Location
}

# Copies the first bytes of an o65 file's tag (the start of its text:
# "64", the jump table's version, the kind, the version) into its header,
# as the first option: O65_TAG; an extension's with its priority and the
# kind of KEXT it needs. So the system tells a file's kind, and whether it
# can be used, from its first 35 bytes, without reading on to the text.
# KIND_NO_ICON in the tag's kind goes into the copy only: the tag in memory
# never has it. A file without a tag is left as it is.
function Add-TagOption([string]$o65) {
    $data = [IO.File]::ReadAllBytes($o65)
    $text = 26
    while ($data[$text] -ne 0) {
        $text += $data[$text]
    }
    $text++
    if ($data[$text] -ne 0x36 -or $data[$text + 1] -ne 0x34) {
        return
    }
    $length = $TAG_COMMON
    if (($data[$text + 3] -band 0x3F) -lt $KIND_APPLICATION) {
        $length = $TAG_HEAD
    }
    $tag = $data[$text..($text + $length - 1)]
    $data[$text + 3] = $data[$text + 3] -band (-bnot $KIND_NO_ICON -band 0xFF)  # TAG_KIND
    $option = [byte[]](@([byte](2 + $length), [byte]$O65_TAG) + $tag)
    $result = [byte[]]($data[0..25] + $option + $data[26..($data.Length - 1)])
    [IO.File]::WriteAllBytes($o65, $result)
}

# The longest sequence a stream may copy (exomizer's -M). The kernel's
# decruncher keeps a length in one byte (src/io/decrunch.s), so it must
# stay under 256; 32 costs some 12 bytes over all the programs.
$MAX_SEQUENCE = 32

# Packs bytes with exomizer ("level -f", sequences at most $MAX_SEQUENCE
# long; no literal sequences, no offsets used again: src/io/decrunch.s
# leaves both out) as one stream, the address it starts with left off: the loader
# gives its own.
function Pack-Stream([byte[]]$bytes) {
    $plain = Join-Path $build 'pack.prg'
    $exo = Join-Path $build 'pack.exo'
    [IO.File]::WriteAllBytes($plain, [byte[]](@([byte]0, [byte]0x10) + $bytes))
    Invoke-Tool $exomizer @('level', '-f', '-q', '-c', '-P', '7', '-M', $MAX_SEQUENCE, $plain, '-o', $exo)
    $packed = [IO.File]::ReadAllBytes($exo)
    return ,[byte[]]$packed[2..($packed.Length - 1)]
}

# Packs an o65 file's text and data (src/io/o65.s), each as a stream of
# its own (none for an empty part), so the loader unpacks each straight
# into its place, and sets KIND_PACKED in the tag's copy. What follows
# them, the references and the relocation tables, stays plain, or with
# -PackRest is packed as a third stream, its size unpacked in an option
# (O65_PACKED): smaller on the disk, but unpacked into a block of its
# own while the file loads. A file packing does not make smaller is left
# as it is, unless -Always (for the tests).
function Pack-O65([string]$o65, [switch]$PackRest, [switch]$Always) {
    $data = [IO.File]::ReadAllBytes($o65)
    $textLength = $data[10] + 256 * $data[11]
    $dataLength = $data[14] + 256 * $data[15]
    $body = 26
    while ($data[$body] -ne 0) {
        $body += $data[$body]
    }
    $at = $body + 1
    $packed = [byte[]]@()
    foreach ($length in @($textLength, $dataLength)) {
        if ($length -gt 0) {
            $part = [byte[]]::new($length)
            [Array]::Copy($data, $at, $part, 0, $length)
            $packed += Pack-Stream $part
            $at += $length
        }
    }
    $rest = [byte[]]::new($data.Length - $at)
    [Array]::Copy($data, $at, $rest, 0, $rest.Length)
    $option = [byte[]]@()
    if ($PackRest) {
        $packed += Pack-Stream $rest
        $option = [byte[]]@(4, $O65_PACKED, ($rest.Length -band 0xFF), ($rest.Length -shr 8))
    } else {
        $packed += $rest
    }
    if (-not $Always -and $packed.Length + $option.Length -ge $data.Length - $body - 1) {
        return
    }
    $head = [byte[]]$data[0..($body - 1)]
    $head[26 + 2 + 3] = $head[26 + 2 + 3] -bor $KIND_PACKED    # TAG_KIND
    [IO.File]::WriteAllBytes($o65, [byte[]]($head + $option + @([byte]0) + $packed))
}

# Gives where the relocation table that starts at $at ends: its end mark.
function Find-TableEnd([byte[]]$table, [int]$at) {
    while ($table[$at] -ne 0) {
        if ($table[$at] -eq 255) {
            $at++
        } elseif (($table[$at + 1] -band 0xF0) -eq 0x40) {
            $at += 3
        } else {
            $at += 2
        }
    }
    return $at
}

# Links an o65 program, with its icon when there is an .icn of its name
# beside its source, and a copy of its tag first; packed when asked, its
# relocation tables too with -PackRest.
# -KeepOptions leaves ld65's options in its header (for the tests, as the
# loader skips them). -Place is the address a placed file's data goes to
# (cfg/placed.cfg).
function Build-Program([string]$src, [string]$obj, [string]$out, [switch]$Pack, [switch]$PackRest, [switch]$KeepOptions, [string]$Include = (Split-Path $src), [string]$Place = '') {
    Invoke-Tool $ca65 @('-I', $sdk, '-I', $Include, '-o', $obj, $src)
    Invoke-ProgramLink $out $obj $Place
    if (-not $KeepOptions) {
        Remove-LinkerOptions $out
    }
    $icon = [IO.Path]::ChangeExtension($src, '.icn')
    if (Test-Path $icon) {
        Add-IconOption $out $icon
    }
    Add-TagOption $out
    if ($Pack) {
        Pack-O65 $out -PackRest:$PackRest
    }
}

# Joins a program's file and its segments', all built and packed, to one
# (sdk/segment.inc): each starts a block of the file. The program's header
# gets the option O65_SEGMENTS with a stamp and each segment's first block,
# a segment's the stamp and its number. The stamp is worked out from the
# parts, so the same program always has the same one; its high byte is
# never 0.
function Join-Segments([string]$program, [string[]]$segments, [string]$out) {
    if ($segments.Count -gt $SEGMENTS_MAX) {
        throw "${program}: more than $SEGMENTS_MAX segments"
    }
    $parts = @()
    foreach ($file in @($program) + $segments) {
        $data = [IO.File]::ReadAllBytes($file)
        $end = 26
        $rest = $false
        while ($data[$end] -ne 0) {
            $rest = $rest -or $data[$end + 1] -eq $O65_PACKED
            $end += $data[$end]
        }
        # The loader does not read the count of exports a file with its
        # tables plain ends in: left out, or it could be all there is of a
        # block, and the place after the file one too early.
        $length = $data.Length
        if (-not $rest) {
            $length -= 2
            if ($data[$length] -ne 0 -or $data[$length + 1] -ne 0) {
                throw "${file}: it exports names"
            }
        }
        $parts += @{ Head = [byte[]]$data[0..($end - 1)]; Body = [byte[]]$data[$end..($length - 1)] }
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    $all = [byte[]]@()
    foreach ($part in $parts) {
        $all += $part.Head + $part.Body
    }
    $hash = $sha.ComputeHash($all)
    $stamp = @($hash[0], ($hash[1] -bor 1))

    # Each part's length with its option, in whole blocks.
    $sizes = @($parts | ForEach-Object { $_.Head.Length + $_.Body.Length + 5 })
    $sizes[0] += $SEGMENTS_MAX - 1
    $firsts = [byte[]]::new($SEGMENTS_MAX)
    $block = 0
    for ($n = 1; $n -lt $parts.Count; $n++) {
        $block += [Math]::Ceiling($sizes[$n - 1] / $SEGMENT_BLOCK)
        if ($block -gt 255) {
            throw "${program}: segment $n starts past block 255"
        }
        $firsts[$n - 1] = [byte]$block
    }
    $file = New-Object System.Collections.Generic.List[byte]
    for ($n = 0; $n -lt $parts.Count; $n++) {
        while ($file.Count % $SEGMENT_BLOCK) {
            $file.Add(0)
        }
        $which = $(if ($n) { [byte[]]@($n) } else { $firsts })
        $file.AddRange($parts[$n].Head)
        $file.AddRange([byte[]](@((4 + $which.Length), $O65_SEGMENTS) + $stamp + $which))
        $file.AddRange($parts[$n].Body)
    }
    [IO.File]::WriteAllBytes($out, $file.ToArray())
}

# The extensions, each as build\<name>.kxt, on the disk as a USR file
# named <name>, with no suffix: the system tells them by their tag.
$extensions = @()
foreach ($src in Get-ChildItem (Join-Path $root 'ext') -Filter '*.s') {
    $obj = Join-Path $build ('ext_' + $src.BaseName + '.o')
    $kxt = Join-Path $build ($src.BaseName.ToLower() + '.kxt')
    Build-Program $src.FullName $obj $kxt
    $extensions += '-write', $kxt, ($src.BaseName.ToLower() + ',u')
}

# The main program DESKTOP (src/desk/main.s): the desktop's objects with
# the kernel's jump table (src/desk/kernel.s), as an o65 file, on the
# disk as a USR file like the programs; its icon (src/desk/main.icn) for
# the splash screen. Packed, its relocation tables plain: unpacking them
# would take a block of their size (some 4.5 KiB) while it loads, when
# the heap is shortest, as the boot loader is in memory.
if (-not $elsewhere) {
    $desktop = Join-Path $build 'desktop.o65'
    Invoke-Tool $ld65 (@('-C', (Join-Path $root 'cfg\desktop.cfg'),
        '-m', (Join-Path $build 'desktop.map'), '-o', $desktop) + $deskObjects)
    Remove-LinkerOptions $desktop
    Add-IconOption $desktop (Join-Path $root 'src\desk\main.icn')
    Add-TagOption $desktop
    Pack-O65 $desktop
    $extensions += '-write', $desktop, 'desktop,u'
}

# The other main programs (programs), each linked like DESKTOP but on
# its own, packed (its relocation tables plain, as DESKTOP's), on the
# disk as a USR file of its name.
foreach ($src in Get-ChildItem $Programs -Filter '*.s') {
    $obj = Join-Path $build ('main_' + $src.BaseName + '.o')
    $out = Join-Path $build ($src.BaseName.ToLower() + '.o65')
    Invoke-Tool $ca65 @('-I', $sdk, '-I', $Programs, '-o', $obj, $src.FullName)
    Invoke-Tool $ld65 @('-C', (Join-Path $root 'cfg\desktop.cfg'), '-o', $out, $obj)
    Remove-LinkerOptions $out
    Add-TagOption $out
    Pack-O65 $out
    $extensions += '-write', $out, ($src.BaseName.ToLower() + ',u')
}

# The placed files of a program elsewhere, packed whole, as USR files.
foreach ($src in Get-ChildItem (Join-Path $Programs 'placed') -Filter '*.s' -ErrorAction SilentlyContinue) {
    $line = Select-String -Path $src.FullName -Pattern '^;\s*place:\s*\$([0-9A-Fa-f]{4})\s*$' | Select-Object -First 1
    if (-not $line) {
        throw "$($src.FullName) has no line `"; place: `$<address>`""
    }
    $placed = Join-Path $build ($src.BaseName.ToLower() + '.plc')
    Build-Program $src.FullName (Join-Path $build ('placed_' + $src.BaseName + '.o')) $placed -Pack -PackRest `
        -Place ('0x' + $line.Matches[0].Groups[1].Value)
    $extensions += '-write', $placed, ($src.BaseName.ToLower() + ',u')
}

# The applications, the libraries and the widgets, each on the disk as a
# USR file of its name, like the extensions; they are read by name, not
# listed. All are packed. The libraries and the widgets pack their
# relocation tables too. The applications keep them plain, as the main
# program does: an application is read while others run, and unpacking
# its tables takes a block of their size meanwhile (3 KiB for CALC64),
# which is the room that runs out first. The extensions are not packed
# (yet): the extension manager reads their kind from the header, where
# packing sets bit 7.
$apps = @()
$libraries = @()
if (-not $elsewhere) {
    $apps = @(Get-ChildItem (Join-Path $root 'apps') -Filter '*.s')
    $libraries = @(Get-ChildItem (Join-Path $root 'libraries') -Filter '*.s' -ErrorAction SilentlyContinue) +
        @(Get-ChildItem (Join-Path $root 'widgets') -Filter '*.s')
}
$shared = @()                   # the libraries and widgets, for the disk
foreach ($src in $apps + $libraries) {
    $obj = Join-Path $build ('app_' + $src.BaseName + '.o')
    $app = Join-Path $build ($src.BaseName.ToLower() + '.app')
    Build-Program $src.FullName $obj $app -Pack -PackRest:($src.DirectoryName -ne $apps[0].DirectoryName)
    # Its segments: the sources in the folder of its name, in their names'
    # order from segment 1 (1_load.s, 2_save.s), which each one's SEGMENT
    # says too. They see the application's own includes.
    $segments = @()
    foreach ($part in Get-ChildItem (Join-Path $src.DirectoryName $src.BaseName) -Filter '*.s' -ErrorAction SilentlyContinue |
            Sort-Object Name) {
        $number = $segments.Count + 1
        $name = "$($src.BaseName.ToLower())_$number"
        $segment = Join-Path $build "$name.seg"
        Build-Program $part.FullName (Join-Path $build "seg_$name.o") $segment -Include $src.DirectoryName
        $data = [IO.File]::ReadAllBytes($segment)
        $text = 26
        while ($data[$text] -ne 0) {
            $text += $data[$text]
        }
        if ($data[$text + 4] -ne $KIND_SEGMENT -or $data[$text + 10] -ne $number) {
            throw "$($part.FullName) is not SEGMENT $number"
        }
        Pack-O65 $segment -PackRest
        $segments += $segment
    }
    if ($segments) {
        Join-Segments $app $segments $app
    }
    $write = '-write', $app, ($src.BaseName.ToLower() + ',u')
    if ($src -in $libraries) {
        $shared += $write
    } else {
        $extensions += $write
    }
}

# The levels of EMBER, disk\ember.levels, which EMBEREDIT writes on the disk.
# The disk is made anew, so levels that were changed on the one there is are
# taken over first: those that are not as the last build put them there.
$d64 = Join-Path $build 'sixtyfour64.d64'
$levels = @()
if (-not $elsewhere) {
    $file = Join-Path $root 'disk\ember.levels'
    $put = Join-Path $build 'ember.levels.put'
    $found = Join-Path $build 'ember.levels.found'
    if ((Test-Path $d64) -and (Test-Path $put)) {
        Remove-Item $found -ErrorAction SilentlyContinue
        & $c1541 -attach $d64 -read 'ember.levels,s' $found | Out-Null
        if ((Test-Path $found) -and (Get-Item $found).Length -gt 5 -and
                (Get-FileHash $found).Hash -ne (Get-FileHash $put).Hash) {
            Copy-Item $file (Join-Path $build 'ember.levels.old')
            Copy-Item $found $file
            Write-Host "took the levels changed on $d64 into $file (those before: build\ember.levels.old)"
        }
    }
    Copy-Item $file $put
    $levels = '-write', $file, 'ember.levels,s'
}

# The disk: the boot loader's first stage first, so LOAD"*",8 finds it,
# then the libraries and widgets, its second, the system and the
# extensions. c1541 fills a disk from the directory outwards, and the
# libraries are read again and again: near it, and early in it, one loads
# in some 1.7 s instead of 2.4 (a 1541).
Invoke-Tool $c1541 (@('-format', 'sixtyfour 64,64', 'd64', $d64,
    '-write', $boot, 'sixtyfour/64') + $shared + @(
    '-write', $loader, 'loader',
    '-write', $packed, 'system',
    '-write', $settings, 'settings,s') + $extensions + $levels) | Out-Null
# The same files on a 1581's disk, as sixtyfour64.d81; there the libraries
# gain nothing by coming first.
$d81 = Join-Path $build 'sixtyfour64.d81'
Invoke-Tool $c1541 (@('-format', 'sixtyfour 64,64', 'd81', $d81,
    '-write', $boot, 'sixtyfour/64',
    '-write', $loader, 'loader',
    '-write', $packed, 'system',
    '-write', $settings, 'settings,s') + $extensions + $levels + $shared) | Out-Null
$what = if ($Debug) { 'the debug build, system' } else { 'system' }
Write-Host ("built $d64 ($what $((Get-Item $prg).Length) bytes, packed " +
    "$((Get-Item $packed).Length); boot loader $((Get-Item $boot).Length) + " +
    "$((Get-Item $loader).Length))")

# The unit tests: each tests\test_*.s, linked with the sources its
# "; links:" line names, under sim65; a test passes when it exits with 0.
# A "; defines:" line names symbols to assemble it and those sources with
# (DEBUG: the debug build's allocator).
if ($Test) {
    # The programs the tests load, each as build\<name>.o65, with ld65's
    # options, which the loader must skip.
    foreach ($src in Get-ChildItem (Join-Path $root 'tests\files') -Filter '*.s') {
        $obj = Join-Path $build ('file_' + $src.BaseName + '.o')
        $place = $(if ($src.BaseName -eq 'placed') { '0xC800' } else { '' })
        Build-Program $src.FullName $obj (Join-Path $build ($src.BaseName + '.o65')) -KeepOptions -Place $place
    }
    # The sample, LIBONE and BIGBSS once more, packed: the sample with its
    # relocation tables plain and packed, the others with them packed.
    foreach ($copy in @(@('sample', 'packed', $false), @('sample', 'packed_rest', $true),
            @('placed', 'placed_p', $true),
            @('libone', 'libone_p', $true), @('bigbss', 'bigbss_p', $true))) {
        $out = Join-Path $build ($copy[1] + '.o65')
        Copy-Item (Join-Path $build ($copy[0] + '.o65')) $out
        Pack-O65 $out -PackRest:$copy[2] -Always
    }
    # A program with two segments, for test_segments: its tables packed,
    # its first segment's plain.
    foreach ($copy in @(@('segcore', $true), @('segone', $false), @('segtwo', $true))) {
        Pack-O65 (Join-Path $build ($copy[0] + '.o65')) -PackRest:$copy[1] -Always
    }
    Join-Segments (Join-Path $build 'segcore.o65') @((Join-Path $build 'segone.o65'),
        (Join-Path $build 'segtwo.o65')) (Join-Path $build 'segs.o65')
    # The sample packed with its tables, spoilt for the loader to refuse
    # (build\spoilt_*.o65): a part's length in the header made shorter
    # than its stream unpacks (by 150, and by one byte; the data's by 2
    # of its 3 bytes), or longer (by 40); and the text's table garbled.
    $bytes = [IO.File]::ReadAllBytes((Join-Path $build 'packed_rest.o65'))
    $option = 26
    while ($bytes[$option + 1] -ne $O65_PACKED) {
        $option += $bytes[$option]
    }
    $body = $option
    while ($bytes[$body] -ne 0) {
        $body += $bytes[$body]
    }
    foreach ($spoil in @(@('text_long', 10, -150), @('text_one', 10, -1), @('text_short', 10, 40),
            @('data_long', 14, -2), @('data_short', 14, 40),
            @('rest_long', ($option + 2), -150), @('rest_one', ($option + 2), -1),
            @('rest_short', ($option + 2), 40),
            @('table', 0, 0))) {
        $spoilt = [byte[]]$bytes.Clone()
        $at = $spoil[1]
        if ($at) {
            $length = $spoilt[$at] + 256 * $spoilt[$at + 1] + $spoil[2]
            $spoilt[$at] = [byte]($length -band 0xFF)
            $spoilt[$at + 1] = [byte]($length -shr 8)
        } else {
            # Every length entry 15 bits long.
            for ($i = 1; $i -le 10; $i++) {
                $spoilt[$body + $i] = 0xFF
            }
        }
        [IO.File]::WriteAllBytes((Join-Path $build ('spoilt_' + $spoil[0] + '.o65')), $spoilt)
    }
    # Where its three streams start in the file, and where the last ends
    # (build\packed_rest.at, four words), for test_o65 to garble each: the
    # sample's parts packed once more for their lengths, which must end
    # at the file's end.
    $plain = [IO.File]::ReadAllBytes((Join-Path $build 'sample.o65'))
    $at = 26
    while ($plain[$at] -ne 0) {
        $at += $plain[$at]
    }
    $at++
    $starts = @($body + 1)
    foreach ($field in @(10, 14)) {
        $length = $plain[$field] + 256 * $plain[$field + 1]
        $part = [byte[]]::new($length)
        [Array]::Copy($plain, $at, $part, 0, $length)
        $starts += $starts[-1] + (Pack-Stream $part).Length
        $at += $length
    }
    $rest = [byte[]]::new($plain.Length - $at)
    [Array]::Copy($plain, $at, $rest, 0, $rest.Length)
    if ($starts[2] + (Pack-Stream $rest).Length -ne $bytes.Length) {
        throw "packed_rest.o65's streams are not where the build takes them to be"
    }
    $starts += $bytes.Length
    [IO.File]::WriteAllBytes((Join-Path $build 'packed_rest.at'),
        [byte[]]($starts | ForEach-Object { $_ -band 0xFF; $_ -shr 8 }))
    # The plain sample with another relocation table for its text, of one
    # entry (build\reloc_*.o65): the high byte of an address fixed in the
    # byte after the text (past), a word fixed on the text's last byte, so
    # its high byte after it (word), a high byte in that last byte (last),
    # and a word in the last two bytes (ends). The loader must refuse the
    # first two and take the others.
    $textLength = $plain[10] + 256 * $plain[11]
    $end = Find-TableEnd $rest 2    # the text's table, after the count of references
    foreach ($table in @(@('past', ($textLength + 1), @(0x42, 0)), @('word', $textLength, @(0x82)),
            @('last', $textLength, @(0x42, 0)), @('ends', ($textLength - 1), @(0x82)))) {
        $steps = @()
        for ($way = $table[1]; $way -gt 254; $way -= 254) {
            $steps += 255
        }
        [IO.File]::WriteAllBytes((Join-Path $build ('reloc_' + $table[0] + '.o65')),
            [byte[]]($plain[0..($at - 1)] + $rest[0..1] + $steps + @($way) + $table[2] +
                $rest[$end..($rest.Length - 1)]))
    }
    # The sample packed with its tables, the tables shorter (build\rest_*.o65):
    # up to the end mark of the data's table and no further (ends), and
    # without that mark (cut). The loader must take the first and refuse
    # the second, whatever lies after the block it unpacks the tables into.
    # In test_o65 a 0 lies there, which would do for the mark: the bss is
    # made so long that the data block is 256 bytes with its header (6
    # bytes), and that header, which starts with the size's low byte,
    # comes right after the tables' block when fixed blocks go to the
    # heap's top.
    $mark = Find-TableEnd $rest ($end + 1)
    foreach ($cut in @(@('ends', $mark), @('cut', ($mark - 1)))) {
        $short = [byte[]]$rest[0..$cut[1]]
        $file = [byte[]]$bytes[0..($starts[2] - 1)]
        $file[18] = [byte](256 - 6 - ($plain[14] + 256 * $plain[15]))
        $file[19] = 0
        $file[$option + 2] = [byte]($short.Length -band 0xFF)
        $file[$option + 3] = [byte]($short.Length -shr 8)
        [IO.File]::WriteAllBytes((Join-Path $build ('rest_' + $cut[0] + '.o65')),
            [byte[]]($file + (Pack-Stream $short)))
    }

    $failed = 0
    foreach ($testFile in Get-ChildItem (Join-Path $root 'tests') -Filter 'test_*.s') {
        $name  = $testFile.BaseName
        $exe   = Join-Path $build $name
        $links = Select-String -Path $testFile.FullName -Pattern '^; links:(.*)$' |
            Select-Object -First 1
        if (-not $links) {
            throw "$name has no '; links:' line"
        }
        # A name is a source of the system's, wherever in src it is; a path
        # (with a /) is one elsewhere, from src.
        $linked = $links.Matches[0].Groups[1].Value.Split(' ', [StringSplitOptions]::RemoveEmptyEntries) |
            ForEach-Object {
                if ($_.Contains('/')) {
                    Join-Path $root "src\$_.s"
                } elseif ($sources.ContainsKey($_)) {
                    $sources[$_]
                } else {
                    throw "$name links $_, which is no source in src"
                }
            }
        $defined = @()
        $defs = Select-String -Path $testFile.FullName -Pattern '^; defines:(.*)$' |
            Select-Object -First 1
        if ($defs) {
            $defs.Matches[0].Groups[1].Value.Split(' ', [StringSplitOptions]::RemoveEmptyEntries) |
                ForEach-Object { $defined += @('--asm-define', $_) }
        }
        Invoke-Tool $cl65 (@('-t', 'sim6502', '-C', (Join-Path $root 'cfg\test.cfg'),
            '--asm-include-dir', $include, '--asm-include-dir', $sdk,
            '--asm-include-dir', $kernelExo, '--bin-include-dir', $build) + $defined +
            @('-o', $exe, $testFile.FullName, (Join-Path $root 'tests\clear_bss.s')) + $linked)
        # At most 200 million cycles: a test that hangs (a modal loop waiting
        # for events it never gets) fails instead of running on.
        & $sim65 -x 200000000 $exe
        if ($LASTEXITCODE -eq 0) {
            Write-Host "pass $name"
        } else {
            Write-Host "FAIL $name (check $LASTEXITCODE)"
            $failed++
        }
    }
    if ($failed) {
        throw "$failed test(s) failed"
    }
}
