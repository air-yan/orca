<#
.SYNOPSIS
  一键在 Windows 电脑上安装 / 更新 Orca (Smoked Prism 定制版) 与 ~/.orca/custom.css。
.DESCRIPTION
  - 不覆盖、不破坏原版官方 Orca（独立运行在 %APPDATA%\orca-dev，自动无损复制现有工作区与设置）。
  - 自动安装 ~/.orca/custom.css（保存即热更新）。
  - 自动在桌面创建「Orca (Smoked Prism)」无黑框快捷方式。
.EXAMPLE
  # 完整一键安装（支持从 GitHub 仓库或本地目录）
  powershell -ExecutionPolicy Bypass -File .\install-smoked-prism-orca.ps1 -RepoUrl "https://github.com/air-yan/orca.git"

  # 仅更新 ~/.orca/custom.css 皮肤文件（秒级热更新）
  powershell -ExecutionPolicy Bypass -File .\install-smoked-prism-orca.ps1 -CssOnly
#>
[CmdletBinding()]
param(
  [string]$RepoUrl = 'https://github.com/air-yan/orca.git',
  [string]$Branch = 'feat/smoked-prism-custom-css',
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

$scriptPath = $MyInvocation.MyCommand.Path
$scriptDir = if ($scriptPath) { Split-Path -Parent $scriptPath } else { '' }
$localRepoCandidate = if ($scriptDir) { Split-Path -Parent $scriptDir } else { '' }
$isInsideCheckout = $localRepoCandidate -and (Test-Path (Join-Path $localRepoCandidate 'themes\smoked-prism.css'))
$customCssDir = Join-Path $env:USERPROFILE '.orca'
$customCssTarget = Join-Path $customCssDir 'custom.css'

if ($CssOnly) {
  Write-Step "仅更新 Smoked Prism 主题到 $customCssTarget"
  New-Item -ItemType Directory -Path $customCssDir -Force | Out-Null
  if ($isInsideCheckout) {
    Copy-Item -Path (Join-Path $localRepoCandidate 'themes\smoked-prism.css') -Destination $customCssTarget -Force
  } elseif (Test-Path (Join-Path $InstallDir 'themes\smoked-prism.css')) {
    Copy-Item -Path (Join-Path $InstallDir 'themes\smoked-prism.css') -Destination $customCssTarget -Force
  } else {
    throw "未找到 themes\smoked-prism.css，请先执行完整安装或从仓库目录运行。"
  }
  Write-Host "已更新 $customCssTarget（若 Orca 正在运行会自动热加载）。" -ForegroundColor Green
  exit 0
}

# 1. Determine source directory: either run directly inside an existing checkout, or clone/pull from RepoUrl
if ($isInsideCheckout -and -not $PSBoundParameters.ContainsKey('RepoUrl')) {
  $targetDir = $localRepoCandidate
  Write-Step "检测到本地源码目录，直接使用：$targetDir"
} else {
  if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
    throw "请传入 -RepoUrl（你的 GitHub Fork 地址），或在已克隆的 orca-custom 仓库内直接运行本脚本。"
  }
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "未检测到 Git，请先安装 Git for Windows：https://git-scm.com/download/win"
  }
  $targetDir = $InstallDir
  if (Test-Path (Join-Path $targetDir '.git')) {
    Write-Step "更新已有仓库：$targetDir ($Branch)"
    git -C $targetDir fetch origin $Branch --depth 1
    git -C $targetDir checkout $Branch
    git -C $targetDir pull --ff-only origin $Branch
  } else {
    Write-Step "克隆仓库到：$targetDir"
    New-Item -ItemType Directory -Path (Split-Path -Parent $targetDir) -Force | Out-Null
    git clone --depth 1 --branch $Branch $RepoUrl $targetDir
  }
}

# 2. Check Node.js
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  throw "未检测到 Node.js，请先安装 Node.js 22+：https://nodejs.org/"
}

# 3. Install dependencies & build Electron production bundle (skipped if already built and node_modules exist)
Push-Location $targetDir
try {
  $env:PNPM_MANAGE_PACKAGE_MANAGER_VERSIONS = 'false'

  if (-not (Test-Path (Join-Path $targetDir 'node_modules\electron\dist\electron.exe'))) {
    Write-Step "安装依赖并编译 Windows 原生插件（首次约 1-2 分钟）"
    npx -y pnpm@12.18.0 install --config.engine-strict=false --config.manage-package-manager-versions=false
  } else {
    Write-Step "已检测到 node_modules，跳过依赖安装"
  }

  if (-not $SkipBuild) {
    Write-Step "构建 Orca (Smoked Prism) 生产包"
    node config/scripts/workspace-package-build/build-workspace-packages.mjs
    node config/scripts/desktop-build/execution/run-electron-vite-build.mjs
  } else {
    Write-Step "跳过构建（使用已有 out/ 生产包）"
  }

  # 4. Install ~/.orca/custom.css
  Write-Step "安装 Smoked Prism 样式到 $customCssTarget"
  New-Item -ItemType Directory -Path $customCssDir -Force | Out-Null
  $cssSource = Join-Path $targetDir 'themes\smoked-prism.css'
  if (-not (Test-Path $customCssTarget) -or $ForceCss) {
    Copy-Item -Path $cssSource -Destination $customCssTarget -Force
    Write-Host "已写入 $customCssTarget" -ForegroundColor Green
  } else {
    Write-Host "检测到已有 $customCssTarget，保留你的自定义版本（如需覆盖请加 -ForceCss）。" -ForegroundColor Yellow
  }

  # 5. Profile wiring: default uses your real %APPDATA%\orca directly so all historical chats,
  #    bots, and agent settings stay in ONE unified Orca app (no split data).
  #    Pass -IsolatedProfile only if you want a separate sandboxed %APPDATA%\orca-dev copy.
  $prodProfile = Join-Path $env:APPDATA 'orca'
  $devProfile = Join-Path $env:APPDATA 'orca-dev'
  if ($IsolatedProfile -and (Test-Path $prodProfile) -and -not (Test-Path (Join-Path $devProfile 'orca-profile-index.json'))) {
    Write-Step "从现有官方 Orca 无损导入工作区与配置到独立测试目录 (%APPDATA%\orca-dev)"
    node config/scripts/development/profile-seeding/dev-profile-seed.mjs --from="$prodProfile" --to="$devProfile"
  }

  # 6. Create Desktop shortcut (.lnk) pointing directly to Electron GUI binary (no console window)
  $electronExe = Join-Path $targetDir 'node_modules\electron\dist\electron.exe'
  $oldLauncherVbs = Join-Path $devProfile 'launch-smoked-prism-orca.vbs'
  Remove-Item -Path $oldLauncherVbs -Force -ErrorAction SilentlyContinue
  $launchArgs = if ($IsolatedProfile) { "`"$targetDir`"" } else { "`"$targetDir`" --use-main-profile" }

  if (-not $SkipShortcut) {
    Write-Step "在桌面创建快捷方式：Orca (Smoked Prism)"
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
    $sc.Description = 'Orca (Smoked Prism) — 复用当前 Orca 数据并热加载 ~/.orca/custom.css'
    $sc.Save()
    Write-Host "快捷方式已创建：$shortcutPath" -ForegroundColor Green
  }

  Write-Host "`n安装完成！" -ForegroundColor Green
  Write-Host "  • 启动方式：先退出原版 Orca，然后双击桌面「Orca (Smoked Prism)」快捷方式"
  Write-Host "  • 数据说明：直接复用当前 %APPDATA%\orca（保留全部历史对话、Bots 与 Agent 设置）"
  Write-Host "  • 实时调色：编辑 $customCssTarget 保存即可热更新，无需重启"

  if ($Launch) {
    Start-Process -FilePath $electronExe -ArgumentList $launchArgs -WorkingDirectory $targetDir
  }
} finally {
  Pop-Location
}
