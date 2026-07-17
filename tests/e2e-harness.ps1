param(
    [string]$ScriptPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'freewifi-skip.ps1'),
    [int]$Port = 18378
)
$ErrorActionPreference = 'Stop'
$base = "http://localhost:$Port"

$src = Get-Content -Raw -LiteralPath $ScriptPath
$tok = $null; $err = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput($src, [ref]$tok, [ref]$err)
if ($err) { throw "parse errors: $($err | ForEach-Object { $_.Message })" }

foreach ($v in '$Wi2LoginBody') {
    $a = $ast.FindAll({ param($n)
        $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $n.Left.Extent.Text -eq $v }, $true) | Select-Object -First 1
    if (-not $a) { throw "assignment $v not found" }
    Invoke-Expression $a.Extent.Text
}
foreach ($fn in 'Write-Log', 'Test-CaptivePortal', 'Invoke-Wi2Login') {
    $f = $ast.FindAll({ param($n)
        $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $n.Name -eq $fn }, $true) | Select-Object -First 1
    if (-not $f) { throw "function $fn not found" }
    Invoke-Expression $f.Extent.Text
}
$LogFile = Join-Path $env:TEMP ("freewifi-harness-{0}.log" -f $PID)

$script:fail = 0
function Check([string]$name, [bool]$cond) {
    if (-not $cond) { $script:fail++ }
    '{0}  {1}' -f $(if ($cond) { 'PASS' } else { 'FAIL' }), $name
}

$ProbeUrl = "$base/redirect302wi2"
$r = Test-CaptivePortal
Check 'probe: 302->wi2 detected as captive' ($r.IsCaptivePortal -eq $true -and $r.Location -match 'service\.wi2\.ne\.jp')

$ProbeUrl = "$base/redirect302msn"
$r = Test-CaptivePortal
Check 'probe: 302->microsoft NOT captive (online case)' ($r.IsCaptivePortal -eq $false)

$ProbeUrl = "$base/plain200"
$r = Test-CaptivePortal
Check 'probe: 200 plain NOT captive' ($r.IsCaptivePortal -eq $false)

$ProbeUrl = "$base/meta200"
$r = Test-CaptivePortal
Check 'probe: 200+meta-refresh wi2 detected as captive' ($r.IsCaptivePortal -eq $true -and $r.Location -match 'service\.wi2\.ne\.jp')

$Wi2RedirectUrl = "$base/wi2auth/redirect"
$Wi2LoginUrl    = "$base/wi2auth/xhr/login"
$ok = Invoke-Wi2Login -PortalLocation "$base/not-wi2-so-fallback"
Check 'login: cookie session + onetap POST -> success' ($ok -eq $true)

"edition=$($PSVersionTable.PSEdition) ps=$($PSVersionTable.PSVersion)"
if ($script:fail) { "FAILED=$($script:fail)"; exit 1 } else { 'ALL PASS'; exit 0 }
