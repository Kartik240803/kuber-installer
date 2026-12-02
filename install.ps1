<#
.SYNOPSIS
  Kuber installer for Windows.
.DESCRIPTION
  Checks Docker Desktop and Docker Compose, asks for what it needs, writes the
  settings with fresh random secrets, signs in to the image registry and starts
  Kuber. No source code is downloaded - Kuber runs from a prebuilt image.
.EXAMPLE
  irm https://raw.githubusercontent.com/Kartik240803/kuber-installer/main/install.ps1 | iex
.EXAMPLE
  .\install.ps1 [-Check] [-Dir C:\Kuber] [-Port 8010] [-Version 1.0.0] [-Lan] [-Yes]
#>
param(
  [switch]$Check, [switch]$Yes, [switch]$Lan,
  [string]$Dir, [string]$Port, [string]$Version
)
$ErrorActionPreference = 'Stop'
$Base = if ($env:KUBER_INSTALLER_BASE) { $env:KUBER_INSTALLER_BASE } else { 'https://raw.githubusercontent.com/Kartik240803/kuber-installer/main' }
$Registry = if ($env:KUBER_REGISTRY) { $env:KUBER_REGISTRY } else { 'ghcr.io' }
$LicenseUrl = if ($env:KUBER_LICENSE_SERVER_URL) { $env:KUBER_LICENSE_SERVER_URL } else { 'https://license.tecverse.tech' }
$GatewayUrl = if ($env:KUBER_GATEWAY_URL) { $env:KUBER_GATEWAY_URL } else { 'https://connect.tecverse.tech' }

# Windows PowerShell 5.1 turns any stderr output from a native command into a
# terminating error under 'Stop', even when redirected. Run native probes here.
function Test-Native([scriptblock]$Block) {
  $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { & $Block *> $null; return ($LASTEXITCODE -eq 0) } catch { return $false } finally { $ErrorActionPreference = $old }
}
function Ok($m)   { Write-Host "[ok] $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[!] $m" -ForegroundColor Yellow }
function Die($m)  { Write-Host "[x] $m" -ForegroundColor Red; exit 1 }
function Ask($q, $default) {
  if ($Yes) { return $default }
  $r = Read-Host "$q [$default]"; if ([string]::IsNullOrWhiteSpace($r)) { return $default } else { return $r }
}
function YesNo($q, $default) {
  if ($Yes) { return ($default -eq 'y') }
  return ((Ask "$q (y/n)" $default) -match '^(y|yes)$')
}
function AskSecret($q, $envName) {
  $s = Read-Host $q -AsSecureString
  $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
  try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}
function New-Secret {
  $bytes = New-Object byte[] 32
  $rng = [Security.Cryptography.RandomNumberGenerator]::Create(); $rng.GetBytes($bytes); $rng.Dispose()
  return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
}

Write-Host 'Kuber installer' -ForegroundColor Cyan
if ($PSVersionTable.PSVersion.Major -lt 5) { Die 'PowerShell 5 or newer is needed.' }
if ($env:OS -ne 'Windows_NT') { Die 'This script is for Windows. On Linux or macOS use install.sh.' }
Ok "Windows ($env:PROCESSOR_ARCHITECTURE)"

# ---- docker ----------------------------------------------------------------
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
  Warn 'Docker is not installed.'
  if (-not $Check -and (Get-Command winget -ErrorAction SilentlyContinue) -and (YesNo 'Install Docker Desktop with winget?' 'n')) {
    winget install -e --id Docker.DockerDesktop
    Die 'Start Docker Desktop once (accept its terms, wait until it says it is running), then run this installer again. A restart may be needed.'
  }
  Die 'Install Docker Desktop (https://www.docker.com/products/docker-desktop/), start it, then run this installer again.'
}
Ok ("Docker found: " + (docker --version))
if (-not (Test-Native { docker info })) { Die 'Docker is installed but not running. Start Docker Desktop, wait until it says it is running, then try again.' }
Ok 'Docker is running'
if (-not (Test-Native { docker compose version })) { Die "Docker Compose v2 is missing. Update Docker Desktop (it includes 'docker compose')." }
$cv = (docker compose version --short).TrimStart('v')
$cvParts = $cv.Split('.')
if ([int]$cvParts[0] -lt 2 -or ([int]$cvParts[0] -eq 2 -and [int]$cvParts[1] -lt 17)) { Die "Docker Compose $cv is too old; 2.17 or newer is needed. Update Docker Desktop." }
Ok "Docker Compose $cv"
$os = (docker info --format '{{.OSType}}')
if ($os -ne 'linux') { Die "Docker is set to run Windows containers. Switch Docker Desktop to Linux containers (tray icon > Switch to Linux containers)." }

# ---- questions -------------------------------------------------------------
if (-not $Dir) { $Dir = Ask 'Install folder' (Join-Path $env:USERPROFILE 'kuber') }
if (Test-Path (Join-Path $Dir '.env')) { Die "$Dir already contains a Kuber install. To change versions use: cd $Dir; .\kuber.ps1 upgrade <version>" }
if (-not $Port) { $Port = Ask 'Port to open Kuber on' '8010' }
if ($Port -notmatch '^\d+$') { Die 'Port must be a number' }
if (Get-NetTCPConnection -LocalPort ([int]$Port) -State Listen -ErrorAction SilentlyContinue) { Die "Port $Port is already in use. Choose another with -Port." }

$bind = '127.0.0.1'
if ($Lan -or (-not $Yes -and (YesNo 'Should other computers on your network be able to open Kuber? (No = only this computer)' 'n'))) {
  $bind = '0.0.0.0'; Warn 'Kuber will accept connections from your network over plain http. Put it behind HTTPS before real use (docs\INSTALL.md).'
}
if (-not $Version) {
  $local = Join-Path $PSScriptRoot 'VERSION'
  if ($PSScriptRoot -and (Test-Path $local)) { $Version = (Get-Content $local -Raw).Trim() }
  else { try { $Version = (Invoke-RestMethod "$Base/VERSION").ToString().Trim() } catch { Die 'Could not determine the latest version. Pass -Version X.Y.Z' } }
  $Version = Ask 'Kuber version' $Version
}
$Version = $Version.TrimStart('v')
if ($Version -notmatch '^[A-Za-z0-9._-]+$') { Die "bad version '$Version'" }

$regUser = $env:KUBER_REGISTRY_USER; $regToken = $env:KUBER_REGISTRY_TOKEN
if (-not $Check) {
  Write-Host ''; Write-Host 'Tecverse gives you a registry user name and access token that allow downloading the Kuber image.'
  if (-not $regUser) { $regUser = Ask 'Registry user name' '' }
  if (-not $regUser) { Die 'A registry user name is needed.' }
  if (-not $regToken) { $regToken = AskSecret 'Registry access token (hidden)' 'KUBER_REGISTRY_TOKEN' }
  if (-not $regToken) { Die 'A registry token is needed.' }
}
$smtp = @{ Host = ''; Port = '587'; User = ''; Password = ''; From = '' }
if (-not $Check -and -not $Yes -and (YesNo 'Set up outgoing email now (password resets, reminders)? You can do it later.' 'n')) {
  $smtp.Host = Ask 'SMTP host' ''; $smtp.Port = Ask 'SMTP port' '587'; $smtp.User = Ask 'SMTP user' ''
  $smtp.Password = AskSecret 'SMTP password (hidden)' 'SMTP_PASSWORD'; $smtp.From = Ask 'Send mail from' $smtp.User
  if (($smtp.Values -join '') -match "'") { Die "Single quotes aren't supported in these values; set them in .env afterwards." }
}
if ($Check) { Ok 'All checks passed. Nothing was installed (-Check).'; exit 0 }

Write-Host ''; Write-Host 'Summary' -ForegroundColor Cyan
Write-Host "  Folder:   $Dir"; Write-Host "  Version:  $Version"
Write-Host ("  Address:  http://localhost:$Port  (" + $(if ($bind -eq '0.0.0.0') { 'open to your network' } else { 'this computer only' }) + ')')
Write-Host ("  Email:    " + $(if ($smtp.Host) { $smtp.Host } else { 'not set up' }))
if (-not (YesNo 'Install now?' 'y')) { Die 'Cancelled.' }

# ---- install ---------------------------------------------------------------
function Get-InstallerFile($name, $dest) {
  $local = if ($PSScriptRoot) { Join-Path $PSScriptRoot $name } else { $null }
  if ($local -and (Test-Path $local)) { Copy-Item $local $dest -Force }
  else { try { Invoke-WebRequest -UseBasicParsing "$Base/$($name -replace '\\','/')" -OutFile $dest } catch { Die "Could not download $name from $Base" } }
}
New-Item -ItemType Directory -Force -Path (Join-Path $Dir 'data') | Out-Null
Get-InstallerFile 'compose/docker-compose.yml' (Join-Path $Dir 'docker-compose.yml')
Get-InstallerFile 'kuber.ps1' (Join-Path $Dir 'kuber.ps1')

$envText = @"
# Kuber settings - written by the installer. Keep a copy off this machine:
# SECRETS_ENCRYPTION_KEY can't be recovered if lost.
KUBER_VERSION=$Version
KUBER_BIND=$bind
KUBER_PORT=$Port

POSTGRES_PASSWORD=$(New-Secret)
JWT_SECRET=$(New-Secret)
SECRETS_ENCRYPTION_KEY=$(New-Secret)

LICENSE_SERVER_URL=$LicenseUrl
AI_VIA_GATEWAY=true
GATEWAY_URL=$GatewayUrl
GST_APIS_VIA_GATEWAY=true
GSTIN_AUTO_LOOKUP=true

SMTP_HOST='$($smtp.Host)'
SMTP_PORT='$($smtp.Port)'
SMTP_USER='$($smtp.User)'
SMTP_PASSWORD='$($smtp.Password)'
SMTP_FROM_EMAIL='$($smtp.From)'
"@
$envPath = Join-Path $Dir '.env'
[IO.File]::WriteAllText($envPath, ($envText -replace "`r`n", "`n"), (New-Object Text.UTF8Encoding($false)))
[void](Test-Native { icacls $envPath /inheritance:r /grant:r "$($env:USERNAME):(R,W)" })
Ok "Settings written to $envPath (random secrets generated)"

if (-not (Test-Native { $regToken | docker login $Registry -u $regUser --password-stdin })) { Die 'Registry sign-in failed. Check the user name and token with Tecverse.' }
Ok "Signed in to $Registry"

Set-Location -LiteralPath $Dir
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Dir 'kuber.ps1') upgrade $Version
if ($LASTEXITCODE -ne 0) { Die 'The install did not complete; see the messages above.' }

Write-Host ''; Ok "Kuber $Version is running"; Write-Host ''
Write-Host 'Next' -ForegroundColor Cyan
Write-Host "  1. Open http://localhost:$Port and create the first Owner account (an authenticator app is required)."
Write-Host '  2. Settings > License: enter the licence key from Tecverse.'
Write-Host "  3. Copy $envPath somewhere safe, away from this machine. Back up $Dir\data regularly."
Write-Host "  Manage it with:  cd $Dir; .\kuber.ps1 status | upgrade <version> | rollback | backup | logs"
