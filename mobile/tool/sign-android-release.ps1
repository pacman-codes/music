# Locally sign a trusted release candidate without uploading private keys.
param(
    [Parameter(Mandatory=$true)][string]$CandidateApk,
    [Parameter(Mandatory=$true)][string]$Keystore,
    [Parameter(Mandatory=$true)][string]$KeyAlias,
    [Parameter(Mandatory=$true)][string]$CertificateSha256,
    [Parameter(Mandatory=$true)][string]$Version,
    [Parameter(Mandatory=$true)][int]$VersionCode,
    [Parameter(Mandatory=$true)][string]$OutputDirectory,
    [string]$Notes = '',
    [string]$Python = 'python'
)
$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$' -or
    $VersionCode -lt 2 -or $VersionCode -gt 2100000000 -or $Notes.Length -gt 2000) {
    throw 'Invalid release metadata.'
}
$expected = $CertificateSha256.Replace(':','').ToLowerInvariant()
if ($expected -notmatch '^[a-f0-9]{64}$') { throw 'Invalid certificate fingerprint.' }
$candidate = (Resolve-Path -LiteralPath $CandidateApk).Path
$key = (Resolve-Path -LiteralPath $Keystore).Path
$destination = [System.IO.Path]::GetFullPath($OutputDirectory)
if (Test-Path -LiteralPath $destination) { throw 'Output directory must not already exist.' }
$parent = Split-Path -Parent $destination
if (-not (Test-Path -LiteralPath $parent -PathType Container)) { throw 'Output parent directory missing.' }
$root = @($env:ANDROID_SDK_ROOT,$env:ANDROID_HOME,"$env:LOCALAPPDATA\Android\Sdk") |
    Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $root) { throw 'Android SDK not found.' }
$buildTools = Get-ChildItem (Join-Path $root 'build-tools') -Directory |
    Where-Object { Test-Path (Join-Path $_.FullName 'apksigner.bat') } |
    Sort-Object Name -Descending | Select-Object -First 1
if (-not $buildTools) { throw 'apksigner missing.' }
$signer = Join-Path $buildTools.FullName 'apksigner.bat'
$keytool = (Get-Command keytool -ErrorAction Stop).Source
$stage = Join-Path $parent ('.lain-release-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    $cert = Join-Path $stage 'certificate.der'
    & $keytool -exportcert -keystore $key -alias $KeyAlias -file $cert
    if ($LASTEXITCODE -ne 0) { throw 'Cannot read local key certificate.' }
    $actual = (Get-FileHash -LiteralPath $cert -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) { throw 'Local key differs from the trusted signing certificate.' }
    Remove-Item -LiteralPath $cert
    $apk = Join-Path $stage 'LAIN.apk'
    # Android SDK prompts interactively for passwords. No passwords in command arguments.
    & $signer sign --ks $key --ks-key-alias $KeyAlias --out $apk $candidate
    if ($LASTEXITCODE -ne 0) { throw 'APK signing failed.' }
    $manifest = Join-Path $stage 'android.json'
    & $Python (Join-Path $PSScriptRoot 'release_artifact.py') --apk $apk --apksigner $signer --version $Version --version-code $VersionCode --certificate $expected "--notes=$Notes" --output $manifest
    if ($LASTEXITCODE -ne 0) { throw 'Signed APK verification failed.' }
    Move-Item -LiteralPath $stage -Destination $destination -ErrorAction Stop
    Write-Output "RELEASE_VERIFIED=$destination"
} finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
