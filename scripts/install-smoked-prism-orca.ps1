<#
.SYNOPSIS
  Install or update Orca (Smoked Prism edition) and ~/.orca/custom.css on Windows.
.DESCRIPTION
  - Reuses your existing %APPDATA%\orca profile by default (--use-main-profile) so all
    chats, bots, and agent settings stay unified. Pass -IsolatedProfile for %APPDATA%\orca-dev.
  - Installs ~/.orca/custom.css (hot-reloads automatically on save).
  - Wires the upstream remote (stablyai/orca) and creates a Desktop shortcut:
    "Orca (Smoked Prism).lnk" (GUI Electron launch, no console window).
.EXAMPLE
  # One-liner remote install on any Windows PC (PowerShell 5.1 or PowerShell 7):
  irm https://raw.githubusercontent.com/air-yan/orca/feat/smoked-prism-custom-css/scripts/install-smoked-prism-orca.ps1 | iex

  # Refresh only ~/.orca/custom.css (instant hot-reload):
  powershell -ExecutionPolicy Bypass -File .\scripts\install-smoked-prism-orca.ps1 -CssOnly
#>
[CmdletBinding()]
param(
  [string]$RepoUrl = 'https://github.com/air-yan/orca.git',
  [string]$Branch = 'feat/smoked-prism-custom-css',
  [string]$UpstreamUrl = 'https://github.com/stablyai/orca.git',
  [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'orca-smoked-prism'),
  [switch]$CssOnly,
  [switch]$ForceCss,
  [switch]$IsolatedProfile,
  [switch]$SkipBuild,
  [switch]$SkipShortcut,
  [switch]$Launch
)

$ErrorActionPreference = 'Stop'

function Write-Step([string]$Message) {
  Write-Host "`n==> $Message" -ForegroundColor Cyan
}

function Invoke-Native {
  param(
    [Parameter(Mandatory = $true)][string]$FilePath,
    [Parameter(Mandatory = $true)][string[]]$Arguments,
    [string]$FailureMessage = ''
  )
  & $FilePath @Arguments
  if ($LASTEXITCODE -ne 0) {
    $cmdText = "$FilePath $($Arguments -join ' ')"
    if ($FailureMessage) {
      throw "$FailureMessage`nCommand failed (exit $LASTEXITCODE): $cmdText"
    }
    throw "Command failed (exit $LASTEXITCODE): $cmdText"
  }
}

$scriptPath = $MyInvocation.MyCommand.Path
$scriptDir = if ($scriptPath) { Split-Path -Parent $scriptPath } else { '' }
$localRepoCandidate = if ($scriptDir) { Split-Path -Parent $scriptDir } else { '' }
$isInsideCheckout = $localRepoCandidate -and (Test-Path (Join-Path $localRepoCandidate 'themes\smoked-prism.css'))
$customCssDir = Join-Path $env:USERPROFILE '.orca'
$customCssTarget = Join-Path $customCssDir 'custom.css'

if ($CssOnly) {
  Write-Step "Updating Smoked Prism stylesheet at $customCssTarget"
  New-Item -ItemType Directory -Path $customCssDir -Force | Out-Null
  if ($isInsideCheckout) {
    Copy-Item -Path (Join-Path $localRepoCandidate 'themes\smoked-prism.css') -Destination $customCssTarget -Force
  } elseif (Test-Path (Join-Path $InstallDir 'themes\smoked-prism.css')) {
    Copy-Item -Path (Join-Path $InstallDir 'themes\smoked-prism.css') -Destination $customCssTarget -Force
  } else {
    throw 'themes\smoked-prism.css not found. Run a full install first or invoke from the repo checkout.'
  }
  Write-Host "Updated $customCssTarget (running Orca hot-reloads automatically)." -ForegroundColor Green
  exit 0
}

$lockChanged = $false

# 1. Determine source directory: reuse local checkout if invoked from inside it, else clone/sync RepoUrl
if ($isInsideCheckout -and -not $PSBoundParameters.ContainsKey('RepoUrl')) {
  $targetDir = $localRepoCandidate
  Write-Step "Using existing local checkout: $targetDir"
} else {
  if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
    throw 'Provide -RepoUrl (your GitHub fork URL) or run this script from inside an existing checkout.'
  }
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw 'Git not found. Please install Git for Windows first: https://git-scm.com/download/win'
  }
  $targetDir = $InstallDir
  if (Test-Path (Join-Path $targetDir '.git')) {
    Write-Step "Syncing existing installation: $targetDir ($Branch)"
    $dirty = @(& git -C $targetDir status --porcelain)
    if ($dirty.Count -gt 0) {
      throw "Uncommitted changes detected in $targetDir. Commit or stash them before updating."
    }
    $lockFile = Join-Path $targetDir 'pnpm-lock.yaml'
    $oldLockHash = if (Test-Path $lockFile) { (Get-FileHash -Algorithm SHA256 $lockFile).Hash } else { '' }
    Invoke-Native git @('-C', $targetDir, 'remote', 'set-url', 'origin', $RepoUrl) 'Failed to update origin remote.'
    Invoke-Native git @('-C', $targetDir, 'fetch', 'origin', $Branch, '--depth', '20') "Failed to fetch $Branch."
    # Handles rebased / force-pushed fork branches cleanly when working tree is clean.
    Invoke-Native git @('-C', $targetDir, 'checkout', '-B', $Branch, 'FETCH_HEAD') "Failed to check out latest $Branch."
    $newLockHash = if (Test-Path $lockFile) { (Get-FileHash -Algorithm SHA256 $lockFile).Hash } else { '' }
    $lockChanged = ($oldLockHash -ne $newLockHash)
  } else {
    Write-Step "Cloning repository into: $targetDir"
    New-Item -ItemType Directory -Path (Split-Path -Parent $targetDir) -Force | Out-Null
    Invoke-Native git @('clone', '--filter=blob:none', '--depth', '20', '--branch', $Branch, $RepoUrl, $targetDir) 'Git clone failed.'
  }

  # Wire upstream remote so the 1-click upstream update script works out of the box
  $prevPref = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $existingUpstream = & git -C $targetDir remote get-url upstream 2>$null
  $hasUpstream = ($LASTEXITCODE -eq 0 -and $existingUpstream)
  $ErrorActionPreference = $prevPref
  if (-not $hasUpstream) {
    Invoke-Native git @('-C', $targetDir, 'remote', 'add', 'upstream', $UpstreamUrl) 'Failed to add upstream remote.'
  }
}

# 2. Check Node.js
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  throw 'Node.js not found. Please install Node.js 22+ first: https://nodejs.org/'
}

# 3. Install dependencies & build Electron production bundle
Push-Location $targetDir
try {
  $env:PNPM_MANAGE_PACKAGE_MANAGER_VERSIONS = 'false'

  if ($lockChanged -or -not (Test-Path (Join-Path $targetDir 'node_modules\electron\dist\electron.exe'))) {
    Write-Step 'Installing dependencies and native modules (first run takes ~1-2 min)'
    Invoke-Native npx @('-y', 'pnpm@12.18.0', 'install', '--config.engine-strict=false', '--config.manage-package-manager-versions=false') 'Dependency installation failed.'
  } else {
    Write-Step 'node_modules up to date; skipping pnpm install'
  }

  if (-not $SkipBuild) {
    Write-Step 'Building Orca (Smoked Prism) production bundle (out/)'
    Invoke-Native node @('config/scripts/workspace-package-build/build-workspace-packages.mjs') 'Workspace package build failed.'
    Invoke-Native node @('config/scripts/desktop-build/execution/run-electron-vite-build.mjs') 'Electron Vite build failed.'
  } else {
    Write-Step 'Skipping build (-SkipBuild)'
  }

  # 4. Install ~/.orca/custom.css
  Write-Step "Installing Smoked Prism theme to $customCssTarget"
  New-Item -ItemType Directory -Path $customCssDir -Force | Out-Null
  $cssSource = Join-Path $targetDir 'themes\smoked-prism.css'
  if (-not (Test-Path $customCssTarget) -or $ForceCss) {
    Copy-Item -Path $cssSource -Destination $customCssTarget -Force
    Write-Host "Wrote $customCssTarget" -ForegroundColor Green
  } else {
    Write-Host "Kept existing $customCssTarget (pass -ForceCss to overwrite)." -ForegroundColor Yellow
  }

  # 5. Profile wiring: default uses real %APPDATA%\orca directly (--use-main-profile) so all
  #    historical chats, bots, and agent settings stay in one unified Orca profile.
  $prodProfile = Join-Path $env:APPDATA 'orca'
  $devProfile = Join-Path $env:APPDATA 'orca-dev'
  if ($IsolatedProfile -and (Test-Path $prodProfile) -and -not (Test-Path (Join-Path $devProfile 'orca-profile-index.json'))) {
    Write-Step 'Seeding isolated dev profile (%APPDATA%\orca-dev) from %APPDATA%\orca'
    Invoke-Native node @('config/scripts/development/profile-seeding/dev-profile-seed.mjs', "--from=$prodProfile", "--to=$devProfile") 'Profile seeding failed.'
  }

  # 6. Create Desktop shortcut (.lnk) pointing directly to Electron GUI binary (no console window)
  $electronExe = Join-Path $targetDir 'node_modules\electron\dist\electron.exe'
  $oldLauncherVbs = Join-Path $devProfile 'launch-smoked-prism-orca.vbs'
  Remove-Item -Path $oldLauncherVbs -Force -ErrorAction SilentlyContinue
  $launchArgs = if ($IsolatedProfile) { "`"$targetDir`"" } else { "`"$targetDir`" --use-main-profile" }

  if (-not $SkipShortcut) {
    Write-Step 'Creating Desktop shortcut: Orca (Smoked Prism).lnk'
    $desktopDir = [Environment]::GetFolderPath('Desktop')
    $shortcutPath = Join-Path $desktopDir 'Orca (Smoked Prism).lnk'
    $wsh = New-Object -ComObject WScript.Shell
    $sc = $wsh.CreateShortcut($shortcutPath)
    $sc.TargetPath = $electronExe
    $sc.Arguments = $launchArgs
    $sc.WorkingDirectory = $targetDir
    $iconPath = Join-Path $targetDir 'resources\build\icon.ico'
    if (Test-Path $iconPath) {
      $sc.IconLocation = "$iconPath,0"
    }
    $sc.Description = 'Orca (Smoked Prism) - uses main profile with ~/.orca/custom.css hot-reload'
    $sc.Save()
    Write-Host "Shortcut created: $shortcutPath" -ForegroundColor Green
  }

  $updateScriptPath = Join-Path $targetDir 'scripts\update-smoked-prism-orca.ps1'
  Write-Host "`nInstallation complete!" -ForegroundColor Green
  Write-Host '  - Launch: quit stock Orca first, then open Desktop shortcut "Orca (Smoked Prism)"'
  Write-Host '  - Profile: reuses your real %APPDATA%\orca (all chats, bots, and settings preserved)'
  Write-Host "  - Live styling: edit $customCssTarget and save for instant hot-reload"
  Write-Host "  - 1-click upstream update (sync latest stablyai/orca + rebuild):"
  Write-Host "      powershell -ExecutionPolicy Bypass -File `"$updateScriptPath`""
  Write-Host "    (add -Push to sync the rebased branch back to your GitHub fork for other PCs)"

  if ($Launch) {
    Start-Process -FilePath $electronExe -ArgumentList $launchArgs -WorkingDirectory $targetDir
  }
} finally {
  Pop-Location
}
