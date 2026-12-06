# =============================================================================
#  sim.ps1 — compile and run the UART testbench with Icarus Verilog on Windows
#
#  Usage:
#    powershell -ExecutionPolicy Bypass -File scripts\sim.ps1
#    powershell -ExecutionPolicy Bypass -File scripts\sim.ps1 -Wave
# =============================================================================
param(
    [switch]$Wave
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not (Get-Command iverilog -ErrorAction SilentlyContinue)) {
    $envScript = Join-Path $PSScriptRoot "env.ps1"
    if (Test-Path $envScript) { . $envScript }
}

if (-not (Get-Command iverilog -ErrorAction SilentlyContinue)) {
    Write-Host "iverilog not found. Run  . scripts\env.ps1  or install OSS CAD Suite." -ForegroundColor Red
    exit 1
}

$rtl = @("rtl/uart_top.v", "rtl/uart_tx.v", "rtl/uart_rx.v")

Write-Host "Compiling..." -ForegroundColor Cyan
iverilog -g2012 -Wall -o sim.out -s tb_uart @rtl "tb/tb_uart.v"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Running simulation..." -ForegroundColor Cyan
vvp sim.out
$code = $LASTEXITCODE

if ($Wave -and (Get-Command gtkwave -ErrorAction SilentlyContinue)) {
    Start-Process gtkwave -ArgumentList "tb_uart.vcd"
}

if ($code -ne 0) { exit $code }
