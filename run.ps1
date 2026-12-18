# Builds SIXTYFOUR/64 and starts it in VICE (x64sc), with a 1351 mouse in
# control port 1. In VICE, ALT+M (or the mouse menu) grabs the PC's mouse
# for the 1351 and lets it go again.

param(
    [switch]$NoBuild
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

if (-not $NoBuild) {
    & (Join-Path $root 'build.ps1')
}

$viceBin = $env:VICE_HOME
if (-not $viceBin) {
    $viceBin = 'C:\GTK3VICE-3.8-win64\bin'
}
$x64sc = Join-Path $viceBin 'x64sc.exe'

& $x64sc -controlport1device 3 -autostart-warp `
    -autostart (Join-Path $root 'build\sixtyfour64.d64')
