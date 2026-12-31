# Builds the bus test (bustest.s tells what it does): bustest.d64 and
# bustest.d81 in the folder -BuildIn names (build when not given), each with
# the program first, so LOAD"*",8 and RUN start it, and TESTDATA.
#
# Tools as for the system's build.ps1: cc65 and VICE's c1541.

param([string]$BuildIn = '')

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$root = Split-Path (Split-Path $here)
$build = $(if ($BuildIn) { $BuildIn } else { Join-Path $root 'build' })
New-Item -ItemType Directory -Force $build | Out-Null
$build = (Resolve-Path $build).Path

function Find-Tool([string]$exe, [string[]]$folders) {
    foreach ($folder in $folders) {
        if ($folder -and (Test-Path (Join-Path $folder "$exe.exe"))) {
            return Join-Path $folder "$exe.exe"
        }
    }
    return (Get-Command $exe).Source
}
function Invoke-Tool([string]$exe, [string[]]$options) {
    & $exe @options
    if ($LASTEXITCODE -ne 0) {
        throw "$exe failed ($LASTEXITCODE)"
    }
}
$cc65 = @($(if ($env:CC65_HOME) { Join-Path $env:CC65_HOME 'bin' }), (Join-Path $root 'tools\cc65\bin'))
$ca65 = Find-Tool 'ca65' $cc65
$ld65 = Find-Tool 'ld65' $cc65
$c1541 = Find-Tool 'c1541' @($env:VICE_HOME, 'C:\GTK3VICE-3.8-win64\bin')

$sdk = Join-Path $root 'sdk'
$ext = Join-Path $root 'ext'
$objects = 'bustest', 'bus_new', 'bus_beta' | ForEach-Object { Join-Path $build "$_.o" }
Invoke-Tool $ca65 @('-I', $sdk, '-I', $ext, '-o', $objects[0], (Join-Path $here 'bustest.s'))
Invoke-Tool $ca65 @('-I', $sdk, '-I', $ext, '-o', $objects[1], (Join-Path $here 'busmod.s'))
Invoke-Tool $ca65 @('-D', 'BETA', '-I', $sdk, '-I', (Join-Path $here 'beta'), '-o', $objects[2],
    (Join-Path $here 'busmod.s'))
$prg = Join-Path $build 'bustest.prg'
Invoke-Tool $ld65 (@('-C', (Join-Path $here 'bustest.cfg'), '-Ln', (Join-Path $build 'bustest.lbl'),
    '-o', $prg) + $objects)

# TESTDATA: 32 full blocks from the shift register bustest.s has too.
$data = [byte[]]::new(32 * 254)
$value = 0xACE1
for ($i = 0; $i -lt $data.Length; $i++) {
    $out = $value -band 1
    $value = $value -shr 1
    if ($out) {
        $value = $value -bxor 0xB400
    }
    $data[$i] = $value -band 0xFF
}
$file = Join-Path $build 'testdata.seq'
[IO.File]::WriteAllBytes($file, $data)
foreach ($type in 'd64', 'd81') {
    $disk = Join-Path $build "bustest.$type"
    Invoke-Tool $c1541 @('-format', 'bus test,64', $type, $disk,
        '-write', $prg, 'bus test', '-write', $file, 'testdata,s') | Out-Null
    Write-Host "built $disk"
}
