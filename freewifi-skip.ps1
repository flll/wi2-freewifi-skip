#Requires -Version 5.1
<#
.SYNOPSIS
    Wi2 freewifi captive portal auto-consent (SSID allowlist)

.DESCRIPTION
    When connected to an allowed Wi2 SSID, detects msftconnecttest redirect to wi2
    and POSTs onetap agreement to wi2auth API. Runs forever until Ctrl+C.
    Add another onetap partner by appending its SSID to $AllowedSsids.
#>

$ErrorActionPreference = 'Continue'

$ProbeUrl         = 'http://www.msftconnecttest.com/redirect'
$Wi2RedirectUrl   = 'https://service.wi2.ne.jp/wi2auth/redirect'
$Wi2LoginUrl      = 'https://service.wi2.ne.jp/wi2auth/xhr/login'
$Wi2LoginBody     = '{"login_method":"onetap","login_params":{"agree":"1"}}'
# SSID allowlist. Every entry is a Wi2 "onetap" partner whose captive portal POSTs the
# same {login_method:"onetap",login_params:{agree:"1"}} to /wi2auth/xhr/login, so the
# single agreement POST in Invoke-Wi2Login authenticates all of them (verified against
# each partner's freewifi/<name>/js/login*.js). Matching is case-insensitive and ignores
# a leading dot and surrounding whitespace (see ConvertTo-NormalizedSsid): Skylark is
# documented as both 'Wi2_Free_at_[SK.GROUP]' and '.Wi2_Free_at_[SK.GROUP]'
# (skylark.co.jp) and the leading dot is normalized away. 'tullys_Wi-Fi' is the current
# SSID (tullys.co.jp); 'tullys_WiFi' is the legacy spelling from Wi2's 2015 launch, kept
# in case older stores still broadcast it (a hyphen is NOT normalized away).
$AllowedSsids     = @(
    'at_STARBUCKS_Wi2'         # Starbucks
    'Wi2_Free_at_[SK.GROUP]'   # Skylark group (Gusto / Bamiyan / Jonathan's / Yumean ...)
    'DOUTOR_FREE_Wi-Fi'        # Doutor Coffee / Excelsior Caffe
    'tullys_Wi-Fi'             # Tully's Coffee (current)
    'tullys_WiFi'              # Tully's Coffee (legacy SSID spelling)
)
$IntervalSec      = 30
$LoginCooldownSec = 60
$LogFile          = Join-Path $env:LOCALAPPDATA 'freewifi-skip.log'

$script:LastLoginSuccessAt = $null

function Write-Log {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "[$timestamp] $Message"
    Write-Host $line

    # Persist to a file so field failures leave evidence even in /hidden mode.
    try {
        if ((Test-Path -LiteralPath $LogFile) -and (Get-Item -LiteralPath $LogFile).Length -gt 1MB) {
            Move-Item -LiteralPath $LogFile -Destination "$LogFile.1" -Force
        }
        Add-Content -LiteralPath $LogFile -Value $line -Encoding utf8
    }
    catch { }
}

function Get-CurrentWifiSsid {
    try {
        $output = netsh wlan show interfaces 2>$null
        if ($output) {
            $ssidLine = $output | Select-String -Pattern '^\s*SSID\s*:\s*(.+)$' | Select-Object -First 1
            if ($ssidLine) {
                return $ssidLine.Matches[0].Groups[1].Value.Trim()
            }
        }
    }
    catch {
        Write-Log "netsh SSID check failed: $($_.Exception.Message)"
    }

    # Windows 11 24H2+ hides SSID from netsh unless Location services are enabled.
    # The connection profile name of the wireless adapter equals the SSID (Windows may
    # append " 2" etc. for duplicated profiles; Test-AllowedWifiConnected strips that).
    try {
        $wifiAdapters = Get-NetAdapter -Physical -ErrorAction Stop |
            Where-Object { $_.PhysicalMediaType -match '802\.11|Wireless\s*LAN' -and $_.Status -eq 'Up' }
        foreach ($adapter in $wifiAdapters) {
            $profile = Get-NetConnectionProfile -InterfaceIndex $adapter.ifIndex -ErrorAction SilentlyContinue
            if ($profile -and $profile.Name) {
                if (-not $script:WarnedNetshHidden) {
                    $script:WarnedNetshHidden = $true
                    Write-Log "netsh returned no SSID; using connection profile '$($profile.Name)' (Win11 24H2+ hides SSID when Location is off)."
                }
                return ([string]$profile.Name).Trim()
            }
        }
    }
    catch {
        Write-Log "Wi-Fi SSID check failed: $($_.Exception.Message)"
    }

    return $null
}

function ConvertTo-NormalizedSsid {
    param([string]$Ssid)

    if ([string]::IsNullOrWhiteSpace($Ssid)) {
        return ''
    }

    # Strip surrounding whitespace and any leading dot(s), then fold case so an
    # exact-but-noisy broadcast SSID still matches the allowlist entry.
    return ($Ssid.Trim() -replace '^\.+', '').Trim().ToLowerInvariant()
}

function Test-AllowedWifiConnected {
    $ssid = Get-CurrentWifiSsid
    if (-not $ssid) {
        return [pscustomobject]@{
            IsAllowed = $false
            Ssid      = $null
        }
    }

    $normalizedSsid = ConvertTo-NormalizedSsid $ssid
    # Windows appends " 2", " 3", ... to duplicated connection profile names
    # (observed live: '.Wi2_Free_at_[SK.GROUP] 2'), so also try the base name.
    $candidates = @($normalizedSsid)
    if ($normalizedSsid -match '^(.+?)\s+\d+$') {
        $candidates += $Matches[1]
    }

    $isAllowed = $false
    foreach ($allowed in $AllowedSsids) {
        $normalizedAllowed = ConvertTo-NormalizedSsid $allowed
        foreach ($candidate in $candidates) {
            if ($normalizedAllowed -eq $candidate) {
                $isAllowed = $true
                break
            }
        }
        if ($isAllowed) { break }
    }

    return [pscustomobject]@{
        IsAllowed = $isAllowed
        Ssid      = $ssid
    }
}

function Test-CaptivePortal {
    # HttpWebRequest with AllowAutoRedirect=$false returns 3xx responses identically in
    # Windows PowerShell 5.1 and pwsh 7. Invoke-WebRequest -MaximumRedirection 0 is
    # unusable here (both confirmed by test): 5.1 throws InvalidOperationException with
    # no .Response at all, and pwsh 7 hides Location behind a typed property so the
    # string indexer silently returns nothing.
    $response = $null
    try {
        $request = [System.Net.WebRequest]::CreateHttp($ProbeUrl)
        $request.Method = 'GET'
        $request.AllowAutoRedirect = $false
        $request.Timeout = 10000
        $request.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'

        try {
            $response = $request.GetResponse()
        }
        catch [System.Net.WebException] {
            if (-not $_.Exception.Response) { throw }
            $response = $_.Exception.Response
        }

        $statusCode = [int]$response.StatusCode
        $location = [string]$response.Headers['Location']

        if ($location -and $location -match 'service\.wi2\.ne\.jp') {
            return [pscustomobject]@{
                IsCaptivePortal = $true
                Location        = $location
                Detail          = "HTTP $statusCode Location=$location"
            }
        }

        # Some gateways intercept with 200 + meta/JS redirect instead of a 3xx.
        if ($statusCode -eq 200) {
            $reader = [System.IO.StreamReader]::new($response.GetResponseStream())
            $content = $reader.ReadToEnd()
            if ($content -match '(https?://service\.wi2\.ne\.jp[^"''<>\s]*)') {
                return [pscustomobject]@{
                    IsCaptivePortal = $true
                    Location        = $Matches[1]
                    Detail          = 'HTTP 200 body contains wi2 URL'
                }
            }
        }

        return [pscustomobject]@{
            IsCaptivePortal = $false
            Location        = $location
            Detail          = "HTTP $statusCode Location=$(if ($location) { $location } else { '(none)' })"
        }
    }
    catch {
        return [pscustomobject]@{
            IsCaptivePortal = $false
            Location        = $null
            Detail          = "probe failed: $($_.Exception.Message)"
        }
    }
    finally {
        if ($response) { try { $response.Close() } catch { } }
    }
}

function Invoke-Wi2Login {
    param([string]$PortalLocation)

    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession

    # Establish the wi2auth session via the URL the gateway actually redirected to:
    # it carries the AP/SSID context the login API validates (the portal has
    # error_INVALID_ACCESS_POINT for sessions without it). Fall back to the bare
    # redirect endpoint if the captured Location is missing or not a wi2 URL.
    $sessionUrl = $Wi2RedirectUrl
    if ($PortalLocation -and $PortalLocation -match '^https?://service\.wi2\.ne\.jp/') {
        $sessionUrl = $PortalLocation
    }

    try {
        Write-Log "Fetching session cookie from $sessionUrl"
        Invoke-WebRequest `
            -Uri $sessionUrl `
            -Method Get `
            -WebSession $session `
            -MaximumRedirection 5 `
            -TimeoutSec 15 `
            -UseBasicParsing `
            -ErrorAction Stop | Out-Null

        Write-Log "Posting agreement to $Wi2LoginUrl"
        $loginResponse = Invoke-WebRequest `
            -Uri $Wi2LoginUrl `
            -Method Post `
            -WebSession $session `
            -ContentType 'application/json' `
            -Body $Wi2LoginBody `
            -TimeoutSec 15 `
            -UseBasicParsing `
            -ErrorAction Stop

        $payload = $loginResponse.Content | ConvertFrom-Json
        $success = ($payload.result -eq $true) -or ($payload.message -eq 'AUTHENTICATED')

        if ($success) {
            Write-Log "Login succeeded: $($loginResponse.Content)"
            return $true
        }

        Write-Log "Login response was not successful: $($loginResponse.Content)"
        return $false
    }
    catch {
        Write-Log "Login failed: $($_.Exception.Message)"
        return $false
    }
}

function Confirm-InternetAccess {
    # Same HttpWebRequest approach as Test-CaptivePortal (IWR redirect quirks).
    $response = $null
    try {
        $request = [System.Net.WebRequest]::CreateHttp('http://connectivitycheck.gstatic.com/generate_204')
        $request.Method = 'GET'
        $request.AllowAutoRedirect = $false
        $request.Timeout = 10000

        try {
            $response = $request.GetResponse()
        }
        catch [System.Net.WebException] {
            if (-not $_.Exception.Response) { throw }
            $response = $_.Exception.Response
        }

        return ([int]$response.StatusCode -eq 204)
    }
    catch {
        Write-Log "Internet access check failed: $($_.Exception.Message)"
        return $false
    }
    finally {
        if ($response) { try { $response.Close() } catch { } }
    }
}

function Test-LoginCooldownActive {
    if (-not $script:LastLoginSuccessAt) {
        return $false
    }

    $elapsed = (Get-Date) - $script:LastLoginSuccessAt
    return ($elapsed.TotalSeconds -lt $LoginCooldownSec)
}

$ssidList = $AllowedSsids -join ', '
Write-Log "freewifi-skip started (allowed SSIDs: $ssidList, interval: ${IntervalSec}s)"
Write-Log "PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition)); script: $PSCommandPath; log: $LogFile"
Write-Log "Press Ctrl+C to stop."

$script:LastLoopState = ''
$loopCount = 0

while ($true) {
    $loopCount++
    if ($loopCount % 20 -eq 0) {
        Write-Log "heartbeat: state=$($script:LastLoopState), loop=$loopCount"
    }

    $wifi = Test-AllowedWifiConnected
    if (-not $wifi.IsAllowed) {
        $current = if ($wifi.Ssid) { $wifi.Ssid } else { '(none)' }
        $state = "skip:$current"
        if ($state -ne $script:LastLoopState) {
            Write-Log "Not on allowed Wi2 SSID (current=$current), skipping."
        }
        $script:LastLoopState = $state
        Start-Sleep -Seconds $IntervalSec
        continue
    }

    $portal = Test-CaptivePortal

    if (-not $portal.IsCaptivePortal) {
        if ($script:LastLoopState -ne 'no-portal') {
            Write-Log "On $($wifi.Ssid), no wi2 captive redirect ($($portal.Detail)) - online or portal idle."
        }
        $script:LastLoopState = 'no-portal'
        Start-Sleep -Seconds $IntervalSec
        continue
    }

    $script:LastLoopState = 'portal'
    Write-Log "Captive portal detected on $($wifi.Ssid): $($portal.Location)"

    if (Test-LoginCooldownActive) {
        Write-Log "Login cooldown active (${LoginCooldownSec}s), waiting."
        Start-Sleep -Seconds $IntervalSec
        continue
    }

    $loginOk = Invoke-Wi2Login -PortalLocation $portal.Location
    if ($loginOk) {
        $script:LastLoginSuccessAt = Get-Date

        if (Confirm-InternetAccess) {
            Write-Log "Internet access confirmed."
        }
        else {
            Write-Log "Login succeeded but internet access is not confirmed yet."
        }
    }
    else {
        Write-Log "Login failed, will retry on next loop."
    }

    Start-Sleep -Seconds $IntervalSec
}
