<#
.SYNOPSIS
  Zero-Mac Windows helper to create Apple Distribution certificates (.csr -> .p12)
  and single-line Base64 strings for GitHub Actions iOS App Store builds.

.EXAMPLE
  # Step 1: Generate private key + CSR (upload ios_dist.csr to Apple Developer Portal -> Certificates -> + -> Apple Distribution)
  .\scripts\ios_cert_helper.ps1 -Step csr -Email "admin@multicoin.cloud" -CommonName "MultiCoin Distribution"

.EXAMPLE
  # Step 2: Convert downloaded distribution.cer -> macOS-compatible ios_dist.p12 + Base64 text file
  .\scripts\ios_cert_helper.ps1 -Step p12 -CerPath "C:\Users\HP\Downloads\distribution.cer" -Password "YourStrongP12Password"

.EXAMPLE
  # Step 3: Base64-encode .mobileprovision, GoogleService-Info.plist, or AuthKey_XXXX.p8 for GitHub Secrets
  .\scripts\ios_cert_helper.ps1 -Step encode -FilePath "C:\Users\HP\Downloads\MultiCoin_AppStore.mobileprovision"
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('csr', 'p12', 'encode')]
  [string]$Step,

  [string]$Email = 'admin@multicoin.cloud',
  [string]$CommonName = 'MultiCoin iOS Distribution',
  [string]$CerPath = '',
  [string]$Password = '',
  [string]$FilePath = ''
)

$ErrorActionPreference = 'Stop'

function Resolve-OpenSsl {
  $candidates = @(
    'C:\Program Files\Git\usr\bin\openssl.exe',
    'C:\Program Files (x86)\Git\usr\bin\openssl.exe'
  )
  foreach ($c in $candidates) {
    if (Test-Path $c) { return $c }
  }
  $cmd = Get-Command openssl -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  throw 'OpenSSL not found. Install Git for Windows (which bundles openssl.exe) and retry.'
}

$RepoRoot = Split-Path -Parent $PSScriptRoot
$OutDir = Join-Path $RepoRoot 'ios_signing_local'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

if ($Step -eq 'csr') {
  $openssl = Resolve-OpenSsl
  $keyPath = Join-Path $OutDir 'ios_dist.key'
  $csrPath = Join-Path $OutDir 'ios_dist.csr'

  if (Test-Path $keyPath) {
    throw "Private key already exists at $keyPath. Move or back it up before regenerating so you do not lose access to an existing certificate."
  }

  & $openssl genrsa -out $keyPath 2048
  if ($LASTEXITCODE -ne 0) { throw 'Failed to generate RSA 2048 private key.' }

  & $openssl req -new -key $keyPath -out $csrPath -subj "/emailAddress=$Email/CN=$CommonName/C=US"
  if ($LASTEXITCODE -ne 0) { throw 'Failed to generate CSR.' }

  Write-Host ''
  Write-Host 'SUCCESS! Created:' -ForegroundColor Green
  Write-Host "  Private Key (KEEP SECRET): $keyPath"
  Write-Host "  CSR (upload to Apple):     $csrPath"
  Write-Host ''
  Write-Host 'Next:' -ForegroundColor Cyan
  Write-Host '  1. Open https://developer.apple.com/account/resources/certificates/add'
  Write-Host '  2. Choose "Apple Distribution" -> upload ios_dist.csr -> download distribution.cer'
  Write-Host '  3. Run: .\scripts\ios_cert_helper.ps1 -Step p12 -CerPath "<path-to-distribution.cer>" -Password "<choose-password>"'
  exit 0
}

if ($Step -eq 'p12') {
  if ([string]::IsNullOrWhiteSpace($CerPath) -or -not (Test-Path $CerPath)) {
    throw 'Pass -CerPath pointing to the distribution.cer file downloaded from Apple Developer Portal.'
  }
  if ([string]::IsNullOrWhiteSpace($Password)) {
    throw 'Pass -Password "<your-p12-password>" (you will store this exact password in GitHub Secret IOS_DIST_CERT_PASSWORD).'
  }

  $openssl = Resolve-OpenSsl
  $keyPath = Join-Path $OutDir 'ios_dist.key'
  if (-not (Test-Path $keyPath)) {
    throw "Missing private key at $keyPath. Run -Step csr first."
  }

  $pemPath = Join-Path $OutDir 'ios_dist.pem'
  $p12Path = Join-Path $OutDir 'ios_dist.p12'
  $b64Path = Join-Path $OutDir 'IOS_DIST_CERT_P12_BASE64.txt'

  # Convert Apple DER .cer to PEM
  & $openssl x509 -inform DER -in $CerPath -out $pemPath
  if ($LASTEXITCODE -ne 0) { throw 'Failed to convert distribution.cer to PEM. Verify it is a valid Apple DER .cer file.' }

  # Detect OpenSSL 3.x and use -legacy so macOS security import accepts the PKCS12 cleanly
  $ver = (& $openssl version) -join ' '
  $exportArgs = @('pkcs12', '-export', '-inkey', $keyPath, '-in', $pemPath, '-out', $p12Path, '-passout', "pass:$Password")
  if ($ver -match 'OpenSSL 3\.') {
    $exportArgs += '-legacy'
  }
  & $openssl @exportArgs
  if ($LASTEXITCODE -ne 0) { throw 'Failed to build .p12 certificate.' }

  $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($p12Path))
  [IO.File]::WriteAllText($b64Path, $b64)
  Set-Clipboard -Value $b64

  Write-Host ''
  Write-Host 'SUCCESS! Created macOS-compatible Apple Distribution .p12:' -ForegroundColor Green
  Write-Host "  P12 file:    $p12Path"
  Write-Host "  Base64 text: $b64Path (copied to clipboard!)"
  Write-Host ''
  Write-Host 'Paste clipboard into GitHub Secret: IOS_DIST_CERT_P12_BASE64' -ForegroundColor Cyan
  Write-Host 'And save your chosen password into: IOS_DIST_CERT_PASSWORD' -ForegroundColor Cyan
  exit 0
}

if ($Step -eq 'encode') {
  if ([string]::IsNullOrWhiteSpace($FilePath) -or -not (Test-Path $FilePath)) {
    throw 'Pass -FilePath pointing to the file (.mobileprovision, GoogleService-Info.plist, or AuthKey_*.p8) to Base64-encode.'
  }

  $leaf = Split-Path -Leaf $FilePath
  $b64Path = Join-Path $OutDir "$leaf.base64.txt"
  $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($FilePath))
  [IO.File]::WriteAllText($b64Path, $b64)
  Set-Clipboard -Value $b64

  Write-Host ''
  Write-Host "SUCCESS! Base64-encoded $leaf ($($b64.Length) chars):" -ForegroundColor Green
  Write-Host "  Saved to: $b64Path"
  Write-Host '  Copied to Windows clipboard — paste directly into GitHub Actions Secrets!' -ForegroundColor Cyan
  exit 0
}
