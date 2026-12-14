# SparkFlow Zero-Cost Windows Laptop Execution Host Setup
# Usage:
#   powershell -ExecutionPolicy Bypass -File .\cloud-worker\scripts\setup-windows-host.ps1
#   Optional named Cloudflare tunnel (fixed hostname, still Rs 0):
#   powershell -ExecutionPolicy Bypass -File .\cloud-worker\scripts\setup-windows-host.ps1 -CloudflareTunnelToken "<token>" -PublicUrl "https://worker.yourdomain.com"

[CmdletBinding()]
param(
  [string]$CloudflareTunnelToken = "",
  [string]$PublicUrl = "",
  [switch]$SkipPowerConfig,
  [switch]$SkipTaskRegistration,
  [switch]$StartNow
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$workerDir = (Resolve-Path (Join-Path $scriptDir "..")).Path
$dataDir = Join-Path $env:LOCALAPPDATA "SparkFlow"
$binDir = Join-Path $dataDir "bin"
$workspacesDir = Join-Path $dataDir "workspaces"
$logsDir = Join-Path $dataDir "logs"
$envFile = Join-Path $dataDir "worker.env"
$cloudflaredExe = Join-Path $binDir "cloudflared.exe"

Write-Host "[SparkFlow] Initializing zero-cost Windows host directories in $dataDir..." -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $dataDir, $binDir, $workspacesDir, $logsDir | Out-Null

# 1. Verify Node.js and Antigravity CLI
$nodeCmd = Get-Command node -ErrorAction SilentlyContinue
if (-not $nodeCmd) {
  throw "Node.js 20+ is required on PATH. Install Node.js LTS first."
}
Write-Host "[SparkFlow] Node.js: $(& $nodeCmd.Source --version)"

$agyCmd = Get-Command agy -ErrorAction SilentlyContinue
if (-not $agyCmd) {
  $candidateAgy = Join-Path $env:LOCALAPPDATA "agy\bin\agy.exe"
  if (Test-Path $candidateAgy) {
    $agyCmd = Get-Command $candidateAgy
  }
}
if (-not $agyCmd) {
  throw "Antigravity CLI ('agy') was not found. Install Antigravity and sign in first."
}

$agyStatus = & $agyCmd.Source login --status 2>&1
if ($LASTEXITCODE -ne 0) {
  Write-Warning "Antigravity CLI is not currently logged in: $agyStatus"
  Write-Host "Run 'agy login' in this Windows user session before starting the host." -ForegroundColor Yellow
} else {
  Write-Host "[SparkFlow] Antigravity auth: $agyStatus" -ForegroundColor Green
}

# 2. Ensure cloudflared.exe exists (Free Cloudflare Tunnel binary, zero router port forwarding)
$systemCloudflared = Get-Command cloudflared -ErrorAction SilentlyContinue
if (-not $systemCloudflared -and -not (Test-Path $cloudflaredExe)) {
  Write-Host "[SparkFlow] Downloading official cloudflared-windows-amd64.exe into $cloudflaredExe..." -ForegroundColor Cyan
  Invoke-WebRequest -Uri "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe" -OutFile $cloudflaredExe
}
$resolvedCloudflared = if ($systemCloudflared) { $systemCloudflared.Source } else { $cloudflaredExe }
Write-Host "[SparkFlow] cloudflared: $(& $resolvedCloudflared --version)"

# 3. Install Node dependencies in cloud-worker
Write-Host "[SparkFlow] Installing cloud-worker production dependencies..."
Push-Location $workerDir
try {
  & npm install --omit=dev
  if ($LASTEXITCODE -ne 0) {
    throw "npm install --omit=dev failed with exit code $LASTEXITCODE"
  }
} finally {
  Pop-Location
}

# 4. Create worker.env template OUTSIDE the git repo with strict user-only permissions
if (-not (Test-Path $envFile)) {
  $generatedCallbackInfo = "# Set AGENTHUB_WORKER_CALLBACK_SECRET to match your Supabase Edge Function secret AGENTHUB_WORKER_CALLBACK_SECRET"
  $template = @"
# SparkFlow Windows Execution Host Environment (NEVER commit this file)
SUPABASE_URL=https://asdxewvyyhwpysjdpphi.supabase.co
SUPABASE_SERVICE_ROLE_KEY=
AGENTHUB_WORKER_CALLBACK_SECRET=

# Loopback-only worker binding (exposed only through encrypted Cloudflare Tunnel)
HOST=127.0.0.1
PORT=8080
AGENTHUB_WORKER_KIND=persistent_vm
AGENTHUB_WORKER_NAME=win-$($env:COMPUTERNAME.ToLowerInvariant())
AGENTHUB_WORKSPACE_ROOT=$workspacesDir
AGENTHUB_PERSIST_WORKSPACES=true
ANTIGRAVITY_RUNNER=acp
AGENTHUB_IDLE_SHUTDOWN_MINUTES=0

# Optional: Free Cloudflare Named Tunnel token (leave blank to use free TryCloudflare Quick Tunnel automatically)
CLOUDFLARE_TUNNEL_TOKEN=$CloudflareTunnelToken
AGENTHUB_WORKER_PUBLIC_URL=$PublicUrl
"@
  Set-Content -Path $envFile -Value $template -Encoding UTF8
  # Restrict ACL to current Windows user only
  & icacls $envFile /inheritance:r /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):(R,W)" | Out-Null
  Write-Host "[SparkFlow] Created private env file: $envFile" -ForegroundColor Yellow
  Write-Host "[SparkFlow] IMPORTANT: Fill in SUPABASE_SERVICE_ROLE_KEY and AGENTHUB_WORKER_CALLBACK_SECRET in $envFile before starting." -ForegroundColor Yellow
} else {
  Write-Host "[SparkFlow] Preserving existing private env file: $envFile"
}

# 5. Prevent AC sleep while plugged in so iPhone can reach laptop remotely (battery sleep untouched)
if (-not $SkipPowerConfig) {
  Write-Host "[SparkFlow] Configuring AC power profile (standby-timeout-ac = 0 so plugged-in laptop stays reachable)..."
  & powercfg /change standby-timeout-ac 0
}

# 6. Register interactive-logon Scheduled Task (CRITICAL: runs in user session so Windows Credential Manager 'agy login' works!)
if (-not $SkipTaskRegistration) {
  $taskName = "SparkFlowAntigravityWorker"
  $runnerCmd = Join-Path $dataDir "start-worker.cmd"
  $hostScript = Join-Path $workerDir "src\windows-host.mjs"
  $logFile = Join-Path $logsDir "worker.log"
  $cmdBody = @"
@echo off
cd /d "$workerDir"
"$($nodeCmd.Source)" "$hostScript" >> "$logFile" 2>&1
"@
  Set-Content -Path $runnerCmd -Value $cmdBody -Encoding ASCII

  $action = New-ScheduledTaskAction -Execute "cmd.exe" -Argument "/c `"$runnerCmd`""
  $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$($env:USERDOMAIN)\$($env:USERNAME)"
  $settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -RestartCount 5 `
    -RestartInterval (New-TimeSpan -Minutes 1) `
    -ExecutionTimeLimit (New-TimeSpan -Days 365)

  Register-ScheduledTask `
    -TaskName $taskName `
    -Action $action `
    -Trigger $trigger `
    -Settings $settings `
    -Description "SparkFlow zero-cost Windows host running official Google Antigravity (agy acp) behind Cloudflare Tunnel" `
    -Force | Out-Null

  Write-Host "[SparkFlow] Registered Scheduled Task '$taskName' (runs in interactive logon session for Windows Credential Manager access)." -ForegroundColor Green
}

if ($StartNow) {
  Write-Host "[SparkFlow] Starting SparkFlow Windows Host..."
  Start-ScheduledTask -TaskName "SparkFlowAntigravityWorker"
}

Write-Host ""
Write-Host "Setup complete." -ForegroundColor Green
Write-Host "1. Edit $envFile and add SUPABASE_SERVICE_ROLE_KEY + AGENTHUB_WORKER_CALLBACK_SECRET."
Write-Host "2. Start the host manually to test: node `"$workerDir\src\windows-host.mjs`""
Write-Host "   Or start via Task Scheduler: Start-ScheduledTask -TaskName SparkFlowAntigravityWorker"
