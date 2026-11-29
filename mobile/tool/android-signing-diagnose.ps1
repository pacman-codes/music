# Read-only inspection of installed LAIN and optional candidate APK.
# Requires Android SDK platform-tools/build-tools and authorized USB debugging.
param(
    [string]$Serial,
    [string]$CandidateApk,
    [string]$Keystore,
    [string]$KeyAlias
)
$ErrorActionPreference = 'Stop'
$root = @($env:ANDROID_SDK_ROOT,$env:ANDROID_HOME,"$env:LOCALAPPDATA\Android\Sdk") |
    Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $root) { throw 'Android SDK not found. Set ANDROID_SDK_ROOT.' }
$adb = Join-Path $root 'platform-tools\adb.exe'
$signer = Get-ChildItem (Join-Path $root 'build-tools') -Directory |
    Where-Object { Test-Path (Join-Path $_.FullName 'apksigner.bat') } |
    Sort-Object Name -Descending | Select-Object -First 1
if (-not (Test-Path $adb) -or -not $signer) { throw 'ADB or apksigner missing.' }
$apksigner = Join-Path $signer.FullName 'apksigner.bat'
$adbArgs = @()
if ($Serial) { $adbArgs = @('-s',$Serial) }
function Get-Fingerprint([string]$Path) {
    $out = & $apksigner verify --print-certs $Path 2>&1
    if ($LASTEXITCODE -ne 0) { throw 'APK verification failed.' }
    $fingerprints = @($out | ForEach-Object {
        $line = [string]$_
        if ($line -match '^\s*Source Stamp Signer') { return }
        if ($line -match 'certificate SHA-256 digest:') {
            if ($line -notmatch '^\s*(?:Signer #[0-9]+|Signer \(minSdkVersion=[^)]*\)|V[1-4](?:\.[0-9]+)? Signer(?: #[0-9]+)?):?\s*certificate SHA-256 digest:\s*([a-fA-F0-9:]+)\s*$') {
                throw 'Unrecognized APK signer label.'
            }
            $fp = $Matches[1].Replace(':','').ToLowerInvariant()
            if ($fp -notmatch '^[a-f0-9]{64}$') { throw 'Malformed signer fingerprint.' }
            $fp
        }
    })
    $unique = @($fingerprints | Sort-Object -Unique)
    if ($unique.Count -ne 1 -or ($out | Select-String '^Number of signers:\s*(?!1\s*$)\d+')) {
        throw 'Expected one signing certificate.'
    }
    return $unique[0]
}
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ('lain-signing-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    $paths = & $adb @adbArgs shell pm path ink.soodoo.lain
    if ($LASTEXITCODE -ne 0) { throw 'ADB failed; connect and authorize the device.' }
    $base = @($paths | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^package:.*/base\.apk$' })
    if ($base.Count -ne 1) { throw 'Installed LAIN base APK not found.' }
    $installed = Join-Path $temp 'installed.apk'
    & $adb @adbArgs pull ($base[0].Substring(8)) $installed | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Unable to read installed APK.' }
    $fingerprint = Get-Fingerprint $installed
    Write-Output "INSTALLED_SIGNER_SHA256=$fingerprint"
    $packageInfo = & $adb @adbArgs shell dumpsys package ink.soodoo.lain
    $packageInfo | Select-String '^\s*(versionCode|versionName)=' | ForEach-Object { $_.Line.Trim() }
    if ($Keystore) {
        if (-not $KeyAlias) { throw 'Specify -KeyAlias with -Keystore.' }
        $keytool = Get-Command keytool -ErrorAction Stop
        $cert = Join-Path $temp 'local-cert.der'
        # keytool requests the password interactively; never print or pass it as an argument.
        & $keytool.Source -exportcert -keystore ((Resolve-Path $Keystore).Path) -alias $KeyAlias -file $cert
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $cert)) { throw 'Unable to export certificate.' }
        $local = (Get-FileHash -LiteralPath $cert -Algorithm SHA256).Hash.ToLowerInvariant()
        Write-Output "LOCAL_KEYSTORE_CERT_SHA256=$local"
        if ($local -eq $fingerprint) { Write-Output 'LOCAL_KEYSTORE_SIGNER_MATCH=yes' }
        else { Write-Output 'LOCAL_KEYSTORE_SIGNER_MATCH=no' }
        Write-Output 'Certificate comparison alone does not prove that the private signing key is available.'
    }
    if ($CandidateApk) {
        $candidate = Get-Fingerprint ((Resolve-Path $CandidateApk).Path)
        Write-Output "CANDIDATE_SIGNER_SHA256=$candidate"
        if ($candidate -eq $fingerprint) { Write-Output 'SIGNER_MATCH=yes' }
        else { Write-Output 'SIGNER_MATCH=no' }
    }
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}
