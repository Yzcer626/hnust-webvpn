[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('Encode', 'Decode', 'Login', 'Status', 'Fetch', 'Download', 'Logout')]
    [string]$Action,

    [string]$Url,

    [ValidateSet('GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD')]
    [string]$Method = 'GET',

    [string]$Body,

    [string]$ContentType,

    [hashtable]$Headers,

    [string]$OutputPath,

    [switch]$Force,

    [switch]$Raw,

    [switch]$KeepRecordVisit,

    [string]$CredentialPath,

    [int]$TimeoutSec = 30
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$WebVpnBase = 'https://webvpn.hnust.edu.cn'
$WebVpnHost = 'webvpn.hnust.edu.cn'
$DefaultKey = 'wrdvpnisthebest!'
$DefaultIV = 'wrdvpnisthebest!'
$UserAgent = 'HNUST-WebVPN-Skill/1.0'
$StateDir = Join-Path $env:LOCALAPPDATA 'HNUSTWebVPN'
$DefaultCredPath = Join-Path $StateDir 'webvpn.xml'
$SessionCachePath = Join-Path $StateDir 'session.json'

function Read-DerLength {
    param(
        [byte[]]$Bytes,
        [ref]$Offset
    )
    $b = $Bytes[$Offset.Value++]
    if (($b -band 0x80) -eq 0) {
        return [int]$b
    }
    $count = $b -band 0x7F
    $len = 0
    for ($i = 0; $i -lt $count; $i++) {
        $len = ($len -shl 8) -bor $Bytes[$Offset.Value++]
    }
    return $len
}

function ConvertFrom-SpkiPemToRsaParameters {
    param([string]$Pem)

    $b64 = ($Pem -replace '-----BEGIN PUBLIC KEY-----', '' -replace '-----END PUBLIC KEY-----', '' -replace '\s+', '')
    $der = [Convert]::FromBase64String($b64)
    $off = 0

    if ($der[$off++] -ne 0x30) { throw 'Invalid SPKI key: expected outer SEQUENCE.' }
    [void](Read-DerLength -Bytes $der -Offset ([ref]$off))

    if ($der[$off++] -ne 0x30) { throw 'Invalid SPKI key: expected AlgorithmIdentifier SEQUENCE.' }
    $algLen = Read-DerLength -Bytes $der -Offset ([ref]$off)
    $off += $algLen

    if ($der[$off++] -ne 0x03) { throw 'Invalid SPKI key: expected BIT STRING.' }
    [void](Read-DerLength -Bytes $der -Offset ([ref]$off))
    if ($der[$off++] -ne 0x00) { throw 'Invalid SPKI key: expected 0 unused bits.' }

    if ($der[$off++] -ne 0x30) { throw 'Invalid SPKI key: expected RSAPublicKey SEQUENCE.' }
    [void](Read-DerLength -Bytes $der -Offset ([ref]$off))

    if ($der[$off++] -ne 0x02) { throw 'Invalid SPKI key: expected Modulus INTEGER.' }
    $modLen = Read-DerLength -Bytes $der -Offset ([ref]$off)
    while ($modLen -gt 0 -and $der[$off] -eq 0x00) {
        $off++
        $modLen--
    }
    $mod = New-Object byte[] $modLen
    [Array]::Copy($der, $off, $mod, 0, $modLen)
    $off += $modLen

    if ($der[$off++] -ne 0x02) { throw 'Invalid SPKI key: expected Exponent INTEGER.' }
    $expLen = Read-DerLength -Bytes $der -Offset ([ref]$off)
    while ($expLen -gt 0 -and $der[$off] -eq 0x00) {
        $off++
        $expLen--
    }
    $exp = New-Object byte[] $expLen
    [Array]::Copy($der, $off, $exp, 0, $expLen)

    $rsaParams = New-Object System.Security.Cryptography.RSAParameters
    $rsaParams.Modulus = $mod
    $rsaParams.Exponent = $exp
    return $rsaParams
}

function Protect-CasPassword {
    param(
        [string]$PlainPassword,
        [string]$PublicKeyPem
    )
    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    try {
        $rsa.ImportParameters((ConvertFrom-SpkiPemToRsaParameters -Pem $PublicKeyPem))
        $plainBytes = [Text.Encoding]::UTF8.GetBytes($PlainPassword)
        $encBytes = $rsa.Encrypt($plainBytes, $false)
        return '__RSA__' + [Convert]::ToBase64String($encBytes)
    } finally {
        $rsa.Dispose()
    }
}

function ConvertFrom-HexString {
    param([string]$Hex)
    if (($Hex.Length % 2) -ne 0) { throw 'Invalid hex string length.' }
    $bytes = New-Object byte[] ($Hex.Length / 2)
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        $bytes[$i] = [Convert]::ToByte($Hex.Substring($i * 2, 2), 16)
    }
    return $bytes
}

function ConvertTo-HexString {
    param(
        [byte[]]$Bytes,
        [int]$Length = -1
    )
    if ($Length -lt 0) { $Length = $Bytes.Length }
    if ($Length -eq 0) { return '' }
    return ([BitConverter]::ToString($Bytes, 0, $Length) -replace '-', '').ToLowerInvariant()
}

function ConvertTo-WrdEncryptedHost {
    param(
        [string]$HostText,
        [string]$Key = $DefaultKey,
        [string]$InitVector = $DefaultIV
    )
    if ([string]::IsNullOrWhiteSpace($HostText)) { throw 'Target host cannot be empty.' }
    $origBytes = [Text.Encoding]::UTF8.GetBytes($HostText)
    $origLen = $origBytes.Length
    $rem = $HostText.Length % 16
    $paddedText = if ($rem -eq 0) { $HostText } else { $HostText + ('0' * (16 - $rem)) }
    $pt = [Text.Encoding]::UTF8.GetBytes($paddedText)

    $keyBytes = [Text.Encoding]::UTF8.GetBytes($Key)
    $ivBytes = [Text.Encoding]::UTF8.GetBytes($InitVector)

    $aes = [System.Security.Cryptography.Aes]::Create()
    $aes.Mode = [System.Security.Cryptography.CipherMode]::ECB
    $aes.Padding = [System.Security.Cryptography.PaddingMode]::None
    $enc = $aes.CreateEncryptor($keyBytes, $null)
    try {
        $ct = New-Object byte[] $pt.Length
        $feedback = [byte[]]$ivBytes.Clone()
        $ks = New-Object byte[] 16
        for ($off = 0; $off -lt $pt.Length; $off += 16) {
            [void]$enc.TransformBlock($feedback, 0, 16, $ks, 0)
            for ($j = 0; $j -lt 16; $j++) {
                $ct[$off + $j] = $pt[$off + $j] -bxor $ks[$j]
            }
            [Array]::Copy($ct, $off, $feedback, 0, 16)
        }
        return (ConvertTo-HexString -Bytes $ivBytes) + (ConvertTo-HexString -Bytes $ct -Length $origLen)
    } finally {
        $enc.Dispose()
        $aes.Dispose()
    }
}

function ConvertFrom-WrdEncryptedHost {
    param(
        [string]$EncryptedHex,
        [string]$Key = $DefaultKey
    )
    if ($EncryptedHex.Length -lt 34 -or (($EncryptedHex.Length % 2) -ne 0)) {
        throw 'Invalid encrypted host hex segment.'
    }
    $ivBytes = ConvertFrom-HexString -Hex ($EncryptedHex.Substring(0, 32))
    $ctBytes = ConvertFrom-HexString -Hex ($EncryptedHex.Substring(32))
    $keyBytes = [Text.Encoding]::UTF8.GetBytes($Key)

    $aes = [System.Security.Cryptography.Aes]::Create()
    $aes.Mode = [System.Security.Cryptography.CipherMode]::ECB
    $aes.Padding = [System.Security.Cryptography.PaddingMode]::None
    $enc = $aes.CreateEncryptor($keyBytes, $null)
    try {
        $pt = New-Object byte[] $ctBytes.Length
        $feedback = [byte[]]$ivBytes.Clone()
        $ks = New-Object byte[] 16
        for ($off = 0; $off -lt $ctBytes.Length; $off += 16) {
            [void]$enc.TransformBlock($feedback, 0, 16, $ks, 0)
            $blockLen = [Math]::Min(16, $ctBytes.Length - $off)
            for ($j = 0; $j -lt $blockLen; $j++) {
                $pt[$off + $j] = $ctBytes[$off + $j] -bxor $ks[$j]
            }
            if ($blockLen -eq 16) {
                [Array]::Copy($ctBytes, $off, $feedback, 0, 16)
            }
        }
        return [Text.Encoding]::UTF8.GetString($pt)
    } finally {
        $enc.Dispose()
        $aes.Dispose()
    }
}

function Get-UnixTimeMilliseconds {
    return [long][Math]::Floor(([DateTime]::UtcNow - [DateTime]'1970-01-01T00:00:00Z').TotalMilliseconds)
}

function ConvertTo-WebVpnUrl {
    param(
        [Parameter(Mandatory)][string]$TargetUrl,
        [string]$Key = $DefaultKey,
        [string]$InitVector = $DefaultIV,
        [switch]$IncludeRecordVisit,
        [switch]$StripFragment
    )
    $parsed = $null
    if (-not [uri]::TryCreate($TargetUrl, [System.UriKind]::Absolute, [ref]$parsed)) {
        throw "Invalid absolute URL: $TargetUrl"
    }
    if ($parsed.Scheme -notin @('http', 'https')) {
        throw "Only http and https URLs are supported by WebVPN (got '$($parsed.Scheme)')."
    }
    if ($parsed.Host -ieq $WebVpnHost) {
        if ($StripFragment -and $parsed.Fragment) {
            $b = New-Object System.UriBuilder($parsed)
            $b.Fragment = ''
            return $b.Uri.AbsoluteUri
        }
        return $parsed.AbsoluteUri
    }

    $hostForCrypt = if ($parsed.HostNameType -eq [System.UriHostNameType]::IPv6) {
        "[$($parsed.Host)]"
    } else {
        $parsed.Host
    }

    $encHost = ConvertTo-WrdEncryptedHost -HostText $hostForCrypt -Key $Key -InitVector $InitVector
    $prefix = if ($parsed.IsDefaultPort) {
        "/$($parsed.Scheme)/$encHost"
    } else {
        "/$($parsed.Scheme)-$($parsed.Port)/$encHost"
    }

    $pathAndQuery = $parsed.PathAndQuery
    if ($IncludeRecordVisit) {
        $ts = Get-UnixTimeMilliseconds
        $sep = if ($pathAndQuery -match '\?') { '&' } else { '?' }
        $pathAndQuery = "$pathAndQuery${sep}wrdrecordvisit=$ts"
    }

    $result = "$WebVpnBase$prefix$pathAndQuery"
    if (-not $StripFragment -and -not [string]::IsNullOrEmpty($parsed.Fragment)) {
        $result += $parsed.Fragment
    }
    return $result
}

function ConvertFrom-WebVpnUrl {
    param(
        [Parameter(Mandatory)][string]$WebVpnUrl,
        [string]$Key = $DefaultKey
    )
    $pattern = '^https?://webvpn\.hnust\.edu\.cn/(https?)(?:-(\d+))?/([0-9a-fA-F]{34,})(.*)$'
    $m = [regex]::Match($WebVpnUrl, $pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if (-not $m.Success) {
        throw "URL does not match HNUST WebVPN encrypted format: $WebVpnUrl"
    }
    $scheme = $m.Groups[1].Value.ToLowerInvariant()
    $port = $m.Groups[2].Value
    $encHost = $m.Groups[3].Value
    $rest = $m.Groups[4].Value
    if ([string]::IsNullOrEmpty($rest)) { $rest = '/' }

    $frag = ''
    $fragIdx = $rest.IndexOf('#')
    if ($fragIdx -ge 0) {
        $frag = $rest.Substring($fragIdx)
        $rest = $rest.Substring(0, $fragIdx)
    }

    $qIdx = $rest.IndexOf('?')
    if ($qIdx -ge 0) {
        $pathPart = $rest.Substring(0, $qIdx)
        $queryPart = $rest.Substring($qIdx + 1)
        $keptParams = $queryPart -split '&' | Where-Object { $_ -and ($_ -notmatch '^wrdrecordvisit=\d+$') }
        $rest = if ($keptParams) { "${pathPart}?" + ($keptParams -join '&') } else { $pathPart }
    }

    $origHost = ConvertFrom-WrdEncryptedHost -EncryptedHex $encHost -Key $Key
    $authority = if ($port) { "${origHost}:$port" } else { $origHost }
    return "${scheme}://${authority}${rest}${frag}"
}

function Get-WebVpnCredential {
    $path = if ($CredentialPath) { $CredentialPath } else { $DefaultCredPath }
    if (Test-Path -LiteralPath $path) {
        return Import-Clixml -LiteralPath $path
    }
    if ($env:HNUST_WEBVPN_USER -and $env:HNUST_WEBVPN_PASS) {
        $sec = ConvertTo-SecureString $env:HNUST_WEBVPN_PASS -AsPlainText -Force
        return New-Object System.Management.Automation.PSCredential($env:HNUST_WEBVPN_USER, $sec)
    }
    throw 'WebVPN credentials are missing. Follow the local installation guide or the README.'
}

function Read-CachedSession {
    if (-not (Test-Path -LiteralPath $SessionCachePath)) { return $null }
    try {
        $data = Get-Content -LiteralPath $SessionCachePath -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $data.TicketProtected) { return $null }
        $sec = ConvertTo-SecureString $data.TicketProtected
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        try {
            $ticket = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
        } finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
        if ([string]::IsNullOrWhiteSpace($ticket)) { return $null }

        $sess = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $cookie = New-Object System.Net.Cookie('wengine_vpn_ticketwebvpn_hnust_edu_cn', $ticket, '/', '.webvpn.hnust.edu.cn')
        $sess.Cookies.Add($cookie)
        return [pscustomobject]@{
            Session     = $sess
            Key         = if ($data.Key) { $data.Key } else { $DefaultKey }
            IV          = if ($data.IV) { $data.IV } else { $DefaultIV }
            UpdatedAt   = $data.UpdatedAt
        }
    } catch {
        return $null
    }
}

function Save-CachedSession {
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$Session,
        [string]$Key,
        [string]$InitVector
    )
    if (-not (Test-Path -LiteralPath $StateDir)) {
        [void](New-Item -ItemType Directory -Path $StateDir -Force)
    }
    $cookies = $Session.Cookies.GetCookies([uri]$WebVpnBase)
    $ticketCookie = $cookies['wengine_vpn_ticketwebvpn_hnust_edu_cn']
    if (-not $ticketCookie -or [string]::IsNullOrWhiteSpace($ticketCookie.Value)) {
        throw 'WebVPN session ticket cookie was not issued after login.'
    }
    $sec = ConvertTo-SecureString $ticketCookie.Value -AsPlainText -Force
    $payload = [ordered]@{
        TicketProtected = ($sec | ConvertFrom-SecureString)
        Key             = $Key
        IV              = $InitVector
        UpdatedAt       = [DateTime]::UtcNow.ToString('o')
    }
    $payload | ConvertTo-Json | Set-Content -LiteralPath $SessionCachePath -Encoding UTF8
}

function Test-NeedsRelogin {
    param($Response)
    if ($null -eq $Response) { return $true }
    $finalUri = ''
    if ($Response.BaseResponse -and $Response.BaseResponse.ResponseUri) {
        $finalUri = $Response.BaseResponse.ResponseUri.AbsoluteUri
    }
    if ($finalUri -match '^https?://webvpn\.hnust\.edu\.cn/(fingerprint|set-fingerprint|login(\?|$))' -or
        $finalUri -match '/cas/login(\?|$)') {
        return $true
    }
    if ($Response.Content -and ($Response.Content -match '<title>\s*登录\s*-\s*湖南科技大学统一身份认证\s*</title>')) {
        return $true
    }
    return $false
}

function Invoke-WebVpnLogin {
    $cred = Get-WebVpnCredential
    $username = $cred.UserName
    $password = $cred.GetNetworkCredential().Password

    $fpBytes = New-Object byte[] 16
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($fpBytes) } finally { $rng.Dispose() }
    $fp = ConvertTo-HexString -Bytes $fpBytes

    $sess = $null
    [void](Invoke-WebRequest -Uri "$WebVpnBase/" -SessionVariable sess -UserAgent $UserAgent -UseBasicParsing -TimeoutSec $TimeoutSec)
    $r1 = Invoke-WebRequest -Uri "$WebVpnBase/set-fingerprint?fingerprint=$fp" -WebSession $sess -UserAgent $UserAgent -UseBasicParsing -TimeoutSec $TimeoutSec
    $casUrl = $r1.BaseResponse.ResponseUri.AbsoluteUri

    if ($casUrl -match '/cas/login') {
        if (([uri]$casUrl).GetLeftPart([UriPartial]::Authority) -ne $WebVpnBase) {
            throw 'Unexpected sign-in origin. Use the official WebVPN portal in a browser.'
        }
        $html = $r1.Content
        if ($html -match 'var\s+mfaEnabled\s*=\s*"true"\s*==\s*"true"') {
            throw 'CAS requires MFA verification. Complete sign-in manually in the browser.'
        }
        if ($html -match 'var\s+captchaEnabled\s*=\s*"true"' -or $html -match 'id="captchaImg"') {
            throw 'CAS requires a CAPTCHA challenge. Complete sign-in manually in the browser.'
        }
        $fm1Match = [regex]::Match($html, '<form[^>]*id="fm1"[^>]*>(.*?)</form>', [System.Text.RegularExpressions.RegexOptions]::Singleline)
        if (-not $fm1Match.Success) {
            throw 'Failed to locate CAS login form (fm1).'
        }
        $execMatch = [regex]::Match($fm1Match.Value, 'name="execution"\s+value="([^"]+)"')
        if (-not $execMatch.Success) {
            throw 'Failed to extract CAS execution token.'
        }
        $execution = $execMatch.Groups[1].Value

        $casBase = $casUrl -replace '/cas/login.*$', ''
        $pubKeyPem = (Invoke-WebRequest -Uri "$casBase/cas/jwt/publicKey" -WebSession $sess -UserAgent $UserAgent -UseBasicParsing -TimeoutSec $TimeoutSec).Content
        $encPwd = Protect-CasPassword -PlainPassword $password -PublicKeyPem $pubKeyPem

        $formBody = @{
            username    = $username
            password    = $encPwd
            captcha     = ''
            currentMenu = '1'
            failN       = '-1'
            mfaState    = ''
            execution   = $execution
            _eventId    = 'submit'
            geolocation = ''
            fpVisitorId = $fp
            trustAgent  = ''
            submit1     = 'Login1'
        }
        $rLogin = Invoke-WebRequest -Uri $casUrl -Method Post -Body $formBody -WebSession $sess -UserAgent $UserAgent -UseBasicParsing -TimeoutSec $TimeoutSec
        $afterUrl = $rLogin.BaseResponse.ResponseUri.AbsoluteUri
        if ($afterUrl -match '/cas/login') {
            throw 'WebVPN CAS login did not complete. Check credentials and verification requirements in the official portal.'
        }
    }

    $userInfo = Invoke-RestMethod -Uri "$WebVpnBase/user/info" -WebSession $sess -UserAgent $UserAgent -TimeoutSec $TimeoutSec
    if (-not $userInfo -or -not $userInfo.username) {
        throw 'WebVPN /user/info did not return an authenticated user.'
    }

    $key = if ($userInfo.wrdvpnKey) { [string]$userInfo.wrdvpnKey } else { $DefaultKey }
    $iv = if ($userInfo.wrdvpnIV) { [string]$userInfo.wrdvpnIV } else { $DefaultIV }
    Save-CachedSession -Session $sess -Key $key -InitVector $iv

    return [pscustomobject]@{
        Session  = $sess
        Key      = $key
        IV       = $iv
        UserInfo = $userInfo
    }
}

function Get-AuthenticatedContext {
    $cached = Read-CachedSession
    if ($null -ne $cached) {
        try {
            $resp = Invoke-WebRequest -Uri "$WebVpnBase/user/info" -WebSession $cached.Session -UserAgent $UserAgent -UseBasicParsing -TimeoutSec $TimeoutSec
            if (-not (Test-NeedsRelogin -Response $resp)) {
                $info = $resp.Content | ConvertFrom-Json
                if ($info -and $info.username) {
                    return [pscustomobject]@{
                        Session  = $cached.Session
                        Key      = if ($info.wrdvpnKey) { [string]$info.wrdvpnKey } else { $cached.Key }
                        IV       = if ($info.wrdvpnIV) { [string]$info.wrdvpnIV } else { $cached.IV }
                        UserInfo = $info
                    }
                }
            }
        } catch {
            # Fall through to fresh login
        }
    }
    return Invoke-WebVpnLogin
}

function Format-StatusSummary {
    param($UserInfo)
    return [pscustomobject]@{
        LoggedIn         = $true
        SelfAccess       = $UserInfo.selfAccess
        EncryptionType   = $UserInfo.encryptionType
        CanVisitProtocol = ($UserInfo.canVisitProtocol -join ', ')
    }
}

switch ($Action) {
    'Encode' {
        if ([string]::IsNullOrWhiteSpace($Url)) { throw 'Specify -Url for Encode.' }
        $key = $DefaultKey
        $iv = $DefaultIV
        $cached = Read-CachedSession
        if ($cached) { $key = $cached.Key; $iv = $cached.IV }
        Write-Output (ConvertTo-WebVpnUrl -TargetUrl $Url -Key $key -InitVector $iv -IncludeRecordVisit:$KeepRecordVisit)
        return
    }
    'Decode' {
        if ([string]::IsNullOrWhiteSpace($Url)) { throw 'Specify -Url for Decode.' }
        $key = $DefaultKey
        $cached = Read-CachedSession
        if ($cached) { $key = $cached.Key }
        Write-Output (ConvertFrom-WebVpnUrl -WebVpnUrl $Url -Key $key)
        return
    }
    'Login' {
        $ctx = Invoke-WebVpnLogin
        Format-StatusSummary -UserInfo $ctx.UserInfo
        return
    }
    'Status' {
        $ctx = Get-AuthenticatedContext
        Format-StatusSummary -UserInfo $ctx.UserInfo
        return
    }
    'Logout' {
        $cached = Read-CachedSession
        if ($cached) {
            try {
                [void](Invoke-WebRequest -Uri "$WebVpnBase/logout" -WebSession $cached.Session -UserAgent $UserAgent -UseBasicParsing -TimeoutSec $TimeoutSec)
            } catch {
                # Ignore network errors while clearing local session
            }
        }
        if (Test-Path -LiteralPath $SessionCachePath) {
            Remove-Item -LiteralPath $SessionCachePath -Force
        }
        [pscustomobject]@{ LoggedOut = $true }
        return
    }
    'Fetch' {
        if ([string]::IsNullOrWhiteSpace($Url)) { throw 'Specify -Url for Fetch.' }
        $ctx = Get-AuthenticatedContext
        $webVpnUrl = ConvertTo-WebVpnUrl -TargetUrl $Url -Key $ctx.Key -InitVector $ctx.IV -StripFragment

        $reqParams = @{
            Uri             = $webVpnUrl
            Method          = $Method
            WebSession      = $ctx.Session
            UserAgent       = $UserAgent
            UseBasicParsing = $true
            TimeoutSec      = $TimeoutSec
        }
        if ($PSBoundParameters.ContainsKey('Body')) { $reqParams.Body = $Body }
        if ($ContentType) { $reqParams.ContentType = $ContentType }
        if ($Headers) { $reqParams.Headers = $Headers }

        $resp = Invoke-WebRequest @reqParams
        if (Test-NeedsRelogin -Response $resp) {
            $ctx = Invoke-WebVpnLogin
            $reqParams.WebSession = $ctx.Session
            $reqParams.Uri = ConvertTo-WebVpnUrl -TargetUrl $Url -Key $ctx.Key -InitVector $ctx.IV -StripFragment
            $resp = Invoke-WebRequest @reqParams
        }

        if ($Raw) {
            Write-Output $resp.Content
            return
        }
        [pscustomobject]@{
            StatusCode  = $resp.StatusCode
            TargetUrl   = $Url
            WebVpnUrl   = $reqParams.Uri
            FinalUrl    = $resp.BaseResponse.ResponseUri.AbsoluteUri
            ContentType = $resp.Headers['Content-Type']
            Content     = $resp.Content
        }
        return
    }
    'Download' {
        if ([string]::IsNullOrWhiteSpace($Url) -or [string]::IsNullOrWhiteSpace($OutputPath)) {
            throw 'Specify -Url and -OutputPath for Download.'
        }
        if ((Test-Path -LiteralPath $OutputPath) -and (-not $Force)) {
            throw "Destination already exists: $OutputPath (pass -Force to overwrite)."
        }

        $ctx = Get-AuthenticatedContext
        $webVpnUrl = ConvertTo-WebVpnUrl -TargetUrl $Url -Key $ctx.Key -InitVector $ctx.IV -StripFragment

        $destFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
        $destDir = Split-Path -Parent $destFull
        if ($destDir -and (-not (Test-Path -LiteralPath $destDir))) {
            [void](New-Item -ItemType Directory -Path $destDir -Force)
        }
        $tempFile = Join-Path ([System.IO.Path]::GetTempPath()) ("webvpn_dl_" + [Guid]::NewGuid().ToString('N'))

        try {
            $dlParams = @{
                Uri             = $webVpnUrl
                WebSession      = $ctx.Session
                UserAgent       = $UserAgent
                UseBasicParsing = $true
                OutFile         = $tempFile
                PassThru        = $true
                TimeoutSec      = $TimeoutSec
            }
            if ($Headers) { $dlParams.Headers = $Headers }

            $resp = Invoke-WebRequest @dlParams
            if (Test-NeedsRelogin -Response $resp) {
                $ctx = Invoke-WebVpnLogin
                $dlParams.WebSession = $ctx.Session
                $dlParams.Uri = ConvertTo-WebVpnUrl -TargetUrl $Url -Key $ctx.Key -InitVector $ctx.IV -StripFragment
                $resp = Invoke-WebRequest @dlParams
                if (Test-NeedsRelogin -Response $resp) {
                    throw 'Download was redirected to WebVPN login page even after re-authentication.'
                }
            }

            if (Test-Path -LiteralPath $destFull) {
                if (-not $Force -or (Test-Path -LiteralPath $destFull -PathType Container)) {
                    throw 'Destination exists. Choose a new file path or pass -Force for an existing file.'
                }
                Remove-Item -LiteralPath $destFull -Force
            }
            Move-Item -LiteralPath $tempFile -Destination $destFull
        } finally {
            if (Test-Path -LiteralPath $tempFile) {
                Remove-Item -LiteralPath $tempFile -Force
            }
        }

        $item = Get-Item -LiteralPath $destFull
        [pscustomobject]@{
            FullName  = $item.FullName
            Length    = $item.Length
            TargetUrl = $Url
            WebVpnUrl = $webVpnUrl
        }
        return
    }
}
