#Requires -Version 5.1
# Orchestrates the mock-gateway e2e: starts mock-wi2-server.ps1 with the SAME
# PowerShell engine that runs this script, waits for warmup, runs e2e-harness.ps1,
# then shuts the server down. Exit code = harness exit code.
param([int]$Port = 18378)

$ErrorActionPreference = 'Stop'

$engine = (Get-Process -Id $PID).Path
$server = Start-Process -FilePath $engine -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass',
    '-File', (Join-Path $PSScriptRoot 'mock-wi2-server.ps1'),
    '-Port', $Port
) -PassThru -WindowStyle Hidden

$ready = $false
foreach ($i in 1..20) {
    try {
        Invoke-WebRequest -Uri "http://localhost:$Port/plain200" -UseBasicParsing -TimeoutSec 2 -ErrorAction Stop | Out-Null
        $ready = $true
        break
    }
    catch { Start-Sleep -Milliseconds 500 }
}

$code = 1
try {
    if (-not $ready) { throw "mock server did not start on port $Port" }
    & (Join-Path $PSScriptRoot 'e2e-harness.ps1') -Port $Port
    $code = $LASTEXITCODE
}
finally {
    try { Invoke-WebRequest -Uri "http://localhost:$Port/quit" -UseBasicParsing -TimeoutSec 2 | Out-Null } catch { }
    Start-Sleep -Milliseconds 300
    if ($server -and -not $server.HasExited) {
        Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue
    }
}

exit $code
