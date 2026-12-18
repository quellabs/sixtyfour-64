# Builds SIXTYFOUR/64: assembles src, links the system with cfg/system.cfg,
# links each extension in ext as an o65 file (cfg/program.cfg), and writes
# build/sixtyfour64.d64 with the system as the first file and the
# extensions after it, as USR files named <name>.KXT. -Test also
# builds the programs in tests\files as o65 files (cfg/program.cfg) and
# runs the unit tests in tests under sim65.
#
# Tools: cc65 from $env:CC65_HOME, tools\cc65 or the PATH; VICE's c1541
# from $env:VICE_HOME, C:\GTK3VICE-3.8-win64\bin or the PATH.

param(
    [switch]$Test
)

$ErrorActionPreference = 'Stop'
$root  = $PSScriptRoot
$build = Join-Path $root 'build'
$sdk   = Join-Path $root 'sdk'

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

# Runs a tool and stops the build when it fails.
function Invoke-Tool([string]$exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$(Split-Path -Leaf $exe) failed ($LASTEXITCODE)"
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

New-Item -ItemType Directory -Force $build | Out-Null

# Assemble every source.
$objects = @()
foreach ($src in Get-ChildItem (Join-Path $root 'src') -Filter '*.s') {
    $obj = Join-Path $build ($src.BaseName + '.o')
    Invoke-Tool $ca65 @('-g', '-I', (Join-Path $root 'src'), '-I', $sdk, '-o', $obj, $src.FullName)
    $objects += $obj
}

# Link the system, with a map and labels for VICE's monitor.
$prg = Join-Path $build 'system.prg'
Invoke-Tool $ld65 (@('-C', (Join-Path $root 'cfg\system.cfg'),
    '-m', (Join-Path $build 'system.map'),
    '-Ln', (Join-Path $build 'system.lbl'),
    '-o', $prg) + $objects)

# The extensions, each as build\<name>.kxt.
$extensions = @()
foreach ($src in Get-ChildItem (Join-Path $root 'ext') -Filter '*.s') {
    $obj = Join-Path $build ('ext_' + $src.BaseName + '.o')
    $kxt = Join-Path $build ($src.BaseName.ToLower() + '.kxt')
    Invoke-Tool $ca65 @('-I', $sdk, '-o', $obj, $src.FullName)
    Invoke-Tool $ld65 @('-C', (Join-Path $root 'cfg\program.cfg'), '-o', $kxt, $obj)
    $extensions += '-write', $kxt, ((Split-Path -Leaf $kxt) + ',u')
}

# The disk: the system first, so LOAD"*",8 finds it, then the extensions.
$d64 = Join-Path $build 'sixtyfour64.d64'
Invoke-Tool $c1541 (@('-format', 'sixtyfour 64,64', 'd64', $d64,
    '-write', $prg, 'sixtyfour64') + $extensions) | Out-Null
Write-Host "built $d64 ($((Get-Item $prg).Length) bytes)"

# The unit tests: each tests\test_*.s, linked with the sources its
# "; links:" line names, under sim65; a test passes when it exits with 0.
if ($Test) {
    # The programs the tests load, each as build\<name>.o65.
    foreach ($src in Get-ChildItem (Join-Path $root 'tests\files') -Filter '*.s') {
        $obj = Join-Path $build ('file_' + $src.BaseName + '.o')
        Invoke-Tool $ca65 @('-I', $sdk, '-o', $obj, $src.FullName)
        Invoke-Tool $ld65 @('-C', (Join-Path $root 'cfg\program.cfg'),
            '-o', (Join-Path $build ($src.BaseName + '.o65')), $obj)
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
        $sources = $links.Matches[0].Groups[1].Value.Split(' ', [StringSplitOptions]::RemoveEmptyEntries) |
            ForEach-Object { Join-Path $root "src\$_.s" }
        Invoke-Tool $cl65 (@('-t', 'sim6502', '-C', (Join-Path $root 'cfg\test.cfg'),
            '--asm-include-dir', (Join-Path $root 'src'), '--asm-include-dir', $sdk,
            '--bin-include-dir', $build,
            '-o', $exe, $testFile.FullName) + $sources)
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
