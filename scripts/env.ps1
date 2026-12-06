# =============================================================================
#  env.ps1 — add the portable OSS CAD Suite to the current PowerShell session.
#
#  Usage:
#    . scripts\env.ps1
#
#  Provides: iverilog, vvp, yosys, verilator, gtkwave.
#  Edit $suite if you installed it somewhere other than E:\tools.
# =============================================================================

$suite = "E:\tools\oss-cad-suite"

if (-not (Test-Path $suite)) {
    Write-Host "OSS CAD Suite not found at $suite" -ForegroundColor Red
    Write-Host "Download: https://github.com/YosysHQ/oss-cad-suite-build/releases" -ForegroundColor White
    return
}

$env:PATH = "$suite\bin;$suite\lib;$env:PATH"
$env:VERILATOR_ROOT = Join-Path $suite "share\verilator"

Write-Host "OSS CAD Suite ready: $suite" -ForegroundColor Green
