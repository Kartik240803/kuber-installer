<#
.SYNOPSIS
  Day-to-day control of a Kuber install (Windows).
.EXAMPLE
  .\kuber.ps1 upgrade 1.0.0      back up, pull, migrate, start, verify (auto-rollback if unhealthy)
  .\kuber.ps1 upgrade -Check 1.0.0
  .\kuber.ps1 rollback
  .\kuber.ps1 status | logs | backup | version
#>
param(
  [Parameter(Position = 0)][string]$Command = 'help',
  [Parameter(Position = 1)][string]$Arg,
  [switch]$Check
)
# 'Continue': Windows PowerShell 5.1 treats native stderr as a terminating error under 'Stop'.
# Every docker call below checks $LASTEXITCODE itself.
$ErrorActionPreference = 'Continue'
Set-Location -LiteralPath $PSScriptRoot

function Die($m) { Write-Host "ERROR: $m" -ForegroundColor Red; exit 1 }
if (-not (Test-Path .env)) { Die 'missing .env - run install.ps1 first' }
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Die 'docker not found' }
docker compose version *> $null; if ($LASTEXITCODE -ne 0) { Die "'docker compose' (v2) not found" }

function Get-EnvValue($key) {
  $line = Get-Content .env | Where-Object { $_ -match "^$key=" } | Select-Object -Last 1
  if (-not $line) { return '' }
  return ($line -replace "^$key=", '').Trim("'", '"')
}
function Set-EnvValue($key, $value) {
  $lines = @(Get-Content .env | Where-Object { $_ -notmatch "^$key=" }) + "$key=$value"
  [IO.File]::WriteAllText((Join-Path $PSScriptRoot '.env'), (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))
}
function Test-EnvFile {
  foreach ($k in 'POSTGRES_PASSWORD', 'SECRETS_ENCRYPTION_KEY') {
    $v = Get-EnvValue $k
    if (-not $v) { Die "$k is empty in .env" }
    if ($v -like 'replace-with-*') { Die "$k still has its placeholder value in .env" }
  }
}
function Invoke-Compose { & docker compose @args; return $LASTEXITCODE }

function New-Backup($label) {
  $dir = Join-Path $PSScriptRoot 'data\backups\pre-migration'
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $out = Join-Path $dir ("kuber-{0}-{1}.dump" -f (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ'), $label)
  $tmp = "/tmp/kuber-backup-$PID.dump"
  docker compose exec -T postgres pg_dump -U kuber -d kuber -Fc -f $tmp; if ($LASTEXITCODE -ne 0) { return $null }
  docker compose cp "postgres:$tmp" $out *> $null; if ($LASTEXITCODE -ne 0) { return $null }
  docker compose exec -T postgres pg_restore -l $tmp *> $null
  if ($LASTEXITCODE -ne 0) { Remove-Item $out -ErrorAction SilentlyContinue; return $null }
  docker compose exec -T postgres rm -f $tmp *> $null
  if (-not (Test-Path $out) -or (Get-Item $out).Length -eq 0) { return $null }
  return $out
}

function Invoke-Upgrade {
  if (-not $Arg) { Die 'usage: .\kuber.ps1 upgrade [-Check] <version>' }
  $version = $Arg.TrimStart('v')
  if ($version -notmatch '^[A-Za-z0-9._-]+$') { Die "bad version '$version'" }
  Test-EnvFile
  $current = Get-EnvValue 'KUBER_VERSION'
  $env:KUBER_VERSION = $version
  docker compose config --quiet; if ($LASTEXITCODE -ne 0) { Die 'compose file did not validate' }
  if ($Check) {
    $cur = if ($current) { $current } else { 'not installed' }
    Write-Host "OK: settings are valid for $version (currently: $cur). Nothing was changed."; return
  }
  docker compose up -d --wait postgres; if ($LASTEXITCODE -ne 0) { Die 'database did not start' }
  $backup = New-Backup "to-$version"
  if (-not $backup) { Die 'database backup failed - nothing was changed' }
  Write-Host "Backup verified: $backup"

  docker compose pull backend
  if ($LASTEXITCODE -ne 0) { Die "could not pull $version (wrong version, or run 'docker login ghcr.io' again) - nothing was changed" }

  if ($current -and $current -ne $version) {
    New-Item -ItemType Directory -Force -Path data | Out-Null
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'data\.previous_version'), $current)
    # The database revision the old version expects; restored on rollback.
    $rev = (& docker compose exec -T postgres psql -U kuber -d kuber -tAc "select version_num from alembic_version" 2>$null) -join ''
    $rev = $rev.Trim()
    if ($LASTEXITCODE -eq 0 -and $rev -match '^[0-9a-f]+$') { [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'data\.previous_revision'), $rev) }
    else { Remove-Item (Join-Path $PSScriptRoot 'data\.previous_revision') -ErrorAction SilentlyContinue }
  }
  Set-EnvValue 'KUBER_VERSION' $version
  docker compose up -d --wait backend backup
  if ($LASTEXITCODE -eq 0) { Write-Host "Kuber $version is running. Backup kept at $backup"; return }

  Write-Host "Version $version did not become healthy." -ForegroundColor Red
  if ($current) {
    Set-EnvValue 'KUBER_VERSION' $current
    docker compose up -d --wait backend backup
    if ($LASTEXITCODE -eq 0) { Write-Host "Returned to $current. Check: .\kuber.ps1 logs" -ForegroundColor Yellow }
    else { Write-Host "Could not restart $current either. Restore from $backup (docs\OPERATIONS.md)." -ForegroundColor Red }
  }
  exit 1
}

switch ($Command) {
  'upgrade' { Invoke-Upgrade }
  'rollback' {
    $f = Join-Path $PSScriptRoot 'data\.previous_version'
    if (-not (Test-Path $f)) { Die 'no previous version recorded' }
    $prev = (Get-Content $f -Raw).Trim()
    Write-Host "Rolling back to $prev. Your data is kept: releases only add to the database."
    $revFile = Join-Path $PSScriptRoot 'data\.previous_revision'
    if (Test-Path $revFile) {
      $rev = (Get-Content $revFile -Raw).Trim()
      if ($rev -notmatch '^[0-9a-f]+$') { Die 'recorded database revision is not valid' }
      docker compose up -d --wait postgres
      docker compose exec -T postgres psql -U kuber -d kuber -v ON_ERROR_STOP=1 -c "update alembic_version set version_num='$rev'" | Out-Null
      if ($LASTEXITCODE -ne 0) { Die 'could not reset the database revision - nothing was changed' }
    }
    Set-EnvValue 'KUBER_VERSION' $prev
    docker compose up -d --wait backend backup
    Write-Host "Now running $prev"
  }
  'status' {
    Write-Host "Version: $(Get-EnvValue 'KUBER_VERSION')"
    docker compose ps
    $port = Get-EnvValue 'KUBER_PORT'; if (-not $port) { $port = '8010' }
    try { Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$port/health" -TimeoutSec 5 | Out-Null; Write-Host "Health: OK (http://localhost:$port)" }
    catch { Write-Host "Health: NOT responding on port $port" }
  }
  'logs' { $svc = if ($Arg) { $Arg } else { 'backend' }; docker compose logs -f --tail 100 $svc }
  'backup' {
    docker compose up -d --wait postgres
    $out = New-Backup 'manual'; if (-not $out) { Die 'backup failed' }
    Write-Host "Backup verified: $out"; Write-Host 'Copy it (and data\uploads and .env) somewhere off this machine.'
  }
  'version' { Get-EnvValue 'KUBER_VERSION' }
  default { Get-Help $PSCommandPath }
}
