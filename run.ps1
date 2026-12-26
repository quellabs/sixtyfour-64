# Builds SIXTYFOUR/64 and starts it in VICE (x64sc), with a 1351 mouse in
# control port 1 and the sound on, whatever VICE's saved settings say. In
# VICE, ALT+M (or the mouse menu) grabs the PC's mouse for the 1351 and
# lets it go again. -Main names the main program, as build.ps1 takes it
# (DESKTOP when not given); -Debug builds the kernel that shows mistakes,
# as build.ps1's; -NoBuild starts the disk as it is.

param(
    [switch]$NoBuild,
    [switch]$Debug,
    [string]$Main = 'DESKTOP'
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

if (-not $NoBuild) {
    & (Join-Path $root 'build.ps1') -Main $Main -Debug:$Debug
}

$viceBin = $env:VICE_HOME
if (-not $viceBin) {
    $viceBin = 'C:\GTK3VICE-3.8-win64\bin'
}
$x64sc = Join-Path $viceBin 'x64sc.exe'

& $x64sc -controlport1device 3 -sound -autostart-warp `
    -autostart (Join-Path $root 'build\sixtyfour64.d64')
