<#
.SYNOPSIS
  一键将 Orca (Smoked Prism 定制分支) 同步到最新官方 stablyai/orca 上游提交并重新构建。
.DESCRIPTION
  - 自动配置 upstream 指向 https://github.com/stablyai/orca.git。
  - 安全处理浅克隆（shallow clone），按需加深历史确保找到共同祖先后再 rebase，避免虚假冲突。
  - 若 pnpm-lock.yaml 有变更则自动安装依赖，然后重新构建生产包 out/。
  - 支持 -DryRun 无副作用演练、-ForceCss 强制刷新 ~/.orca/custom.css、-Push 推送到个人 Fork。
.EXAMPLE
  # 演练检查（不改本地文件、不改 git 状态）
  powershell -ExecutionPolicy Bypass -File .\scripts\update-smoked-prism-orca.ps1 -DryRun

  # 同步官方最新提交并重新构建本地 out/
  powershell -ExecutionPolicy Bypass -File .\scripts\update-smoked-prism-orca.ps1

  # 同步官方最新提交、重构并安全推送到自己的 Fork（方便公司/家里电脑同步）
  powershell -ExecutionPolicy Bypass -File .\scripts\update-smoked-prism-orca.ps1 -Push
#>
[CmdletBinding()]
param(
  [switch]$DryRun,
  [switch]$ForceCss,
  [switch]$Push,
  [switch]$SkipBuild,
  [string]$UpstreamBranch = 'main',
  [string]$UpstreamRemote = 'upstream',
  [string]$UpstreamUrl = 'https://github.com/stablyai/orca.git',
  [string]$OriginRemote = 'origin'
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
      throw "$FailureMessage`n命令失败 (exit $LASTEXITCODE): $cmdText"
    }
    throw "命令失败 (exit $LASTEXITCODE): $cmdText"
  }
}

function Test-MergeBase {
  param(
    [Parameter(Mandatory = $true)][string]$LeftRef,
    [Parameter(Mandatory = $true)][string]$RightRef
  )
  $prevPref = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $null = & git merge-base $LeftRef $RightRef 2>$null
    return ($LASTEXITCODE -eq 0)
  } finally {
    $ErrorActionPreference = $prevPref
  }
}

function Get-GitRemoteUrlOrNull([string]$RemoteName) {
  $prevPref = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $url = & git remote get-url $RemoteName 2>$null
    if ($LASTEXITCODE -eq 0 -and $url) {
      return ($url | Select-Object -First 1).Trim()
    }
    return $null
  } finally {
    $ErrorActionPreference = $prevPref
  }
}

function Test-GitRefExists([string]$RefName) {
  $prevPref = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $null = & git rev-parse --verify --quiet $RefName 2>$null
    return ($LASTEXITCODE -eq 0)
  } finally {
    $ErrorActionPreference = $prevPref
  }
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  throw '未检测到 Git，请先安装 Git for Windows：https://git-scm.com/download/win'
}

$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path } else { '' }
$repoRoot = if ($scriptDir) { Split-Path -Parent $scriptDir } else { '' }
if (-not $repoRoot -or -not (Test-Path (Join-Path $repoRoot '.git'))) {
  $gitTop = (& git rev-parse --show-toplevel 2>$null)
  if ($LASTEXITCODE -eq 0 -and $gitTop) {
    $repoRoot = ($gitTop | Select-Object -First 1).Trim()
  }
}
if (-not $repoRoot -or -not (Test-Path (Join-Path $repoRoot '.git'))) {
  throw '未定位到 Orca Git 仓库根目录，请在仓库内运行 scripts\update-smoked-prism-orca.ps1。'
}

$customCssDir = Join-Path $env:USERPROFILE '.orca'
$customCssTarget = Join-Path $customCssDir 'custom.css'
$cssSource = Join-Path $repoRoot 'themes\smoked-prism.css'

Push-Location $repoRoot
try {
  $currentBranch = (& git rev-parse --abbrev-ref HEAD).Trim()
  if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($currentBranch) -or $currentBranch -eq 'HEAD') {
    throw '当前处于游离 HEAD 状态，请先切换到定制分支（例如 git checkout feat/smoked-prism-custom-css）后再运行。'
  }

  $prevHead = (& git rev-parse HEAD).Trim()
  $prevHeadShort = (& git rev-parse --short HEAD).Trim()
  $isShallow = ((& git rev-parse --is-shallow-repository).Trim() -eq 'true')
  $dirtyLines = @(& git status --porcelain)
  $upstreamCurrentUrl = Get-GitRemoteUrlOrNull $UpstreamRemote
  $originCurrentUrl = Get-GitRemoteUrlOrNull $OriginRemote

  Write-Step "检查仓库状态：$repoRoot (分支 $currentBranch @ $prevHeadShort)"
  Write-Host "  • 浅克隆 (shallow)：$isShallow"
  Write-Host "  • origin 远端：$(if ($originCurrentUrl) { $originCurrentUrl } else { '<未配置>' })"
  Write-Host "  • upstream 远端：$(if ($upstreamCurrentUrl) { $upstreamCurrentUrl } else { '<未配置，将指向 ' + $UpstreamUrl + '>' })"

  if ($dirtyLines.Count -gt 0) {
    if ($DryRun) {
      Write-Host "`n[DryRun 提示] 检测到以下未提交改动（正式执行前需先提交或 git stash）：" -ForegroundColor Yellow
      $dirtyLines | Select-Object -First 15 | ForEach-Object { Write-Host "    $_" -ForegroundColor Yellow }
    } else {
      Write-Host "`n检测到工作区存在未提交改动，为保护你的修改已停止更新：" -ForegroundColor Red
      $dirtyLines | Select-Object -First 20 | ForEach-Object { Write-Host "    $_" -ForegroundColor Yellow }
      Write-Host "`n请先执行以下任一操作后再重新运行本脚本：" -ForegroundColor Cyan
      Write-Host "  1) 暂存改动：git stash push -u -m `"wip before upstream update`""
      Write-Host "  2) 或提交改动：git add -A && git commit -m `"wip`""
      exit 1
    }
  } else {
    Write-Host '  • 工作区干净，可安全执行更新。' -ForegroundColor Green
  }

  if ($DryRun) {
    Write-Step "[DryRun] 查询上游最新提交 ($UpstreamUrl -> $UpstreamBranch)"
    $lsRemoteOutput = @(& git ls-remote $UpstreamUrl "refs/heads/$UpstreamBranch")
    if ($LASTEXITCODE -ne 0 -or $lsRemoteOutput.Count -eq 0) {
      throw "无法读取上游分支 $UpstreamUrl ($UpstreamBranch)，请检查网络连接。"
    }
    $remoteSha = ($lsRemoteOutput[0] -split '\s+')[0]
    $remoteShaShort = $remoteSha.Substring(0, [Math]::Min(8, $remoteSha.Length))
    Write-Host "  • 上游最新 $UpstreamBranch：$remoteShaShort ($remoteSha)"

    $localUpstreamRef = "$UpstreamRemote/$UpstreamBranch"
    if (Test-GitRefExists $localUpstreamRef) {
      $localUpstreamSha = (& git rev-parse --short $localUpstreamRef).Trim()
      Write-Host "  • 本地缓存 $localUpstreamRef：$localUpstreamSha"
      if (Test-MergeBase 'HEAD' $localUpstreamRef) {
        $behind = (& git rev-list --count "HEAD..$localUpstreamRef").Trim()
        $ahead = (& git rev-list --count "$localUpstreamRef..HEAD").Trim()
        Write-Host "  • 相对本地 $localUpstreamRef：领先 $ahead 个定制提交，落后 $behind 个上游提交"
      }
    }

    Write-Step '[DryRun] 正式执行计划（本次不修改任何文件或 Git 状态）'
    if ($upstreamCurrentUrl -ne $UpstreamUrl) {
      Write-Host "  1. 配置远端 $UpstreamRemote -> $UpstreamUrl"
    } else {
      Write-Host "  1. 复用已配置的 $UpstreamRemote -> $UpstreamUrl"
    }
    if ($isShallow) {
      $oldestIso = (& git log --format=%cI --reverse HEAD | Select-Object -First 1).Trim()
      $sincePreview = ([DateTimeOffset]::Parse($oldestIso)).AddDays(-7).ToString('yyyy-MM-dd')
      Write-Host "  2. 浅克隆安全拉取：git fetch $UpstreamRemote $UpstreamBranch --shallow-since=$sincePreview（若无共同祖先则自动渐进加深）"
    } else {
      Write-Host "  2. 拉取上游：git fetch $UpstreamRemote $UpstreamBranch"
    }
    Write-Host "  3. 变基同步：git rebase $UpstreamRemote/$UpstreamBranch"
    Write-Host '  4. 依赖检查：若 pnpm-lock.yaml 变动则执行 pnpm@12.18.0 install'
    if ($SkipBuild) {
      Write-Host '  5. 构建步骤：已传入 -SkipBuild，将跳过 out/ 构建'
    } else {
      Write-Host '  5. 重新构建：build-workspace-packages.mjs + run-electron-vite-build.mjs'
    }
    if ($ForceCss -or -not (Test-Path $customCssTarget)) {
      Write-Host "  6. 皮肤同步：覆盖刷新 $customCssTarget"
    } else {
      Write-Host "  6. 皮肤同步：保留现有 $customCssTarget（如需覆盖可加 -ForceCss）"
    }
    if ($Push) {
      Write-Host "  7. 远端推送：git push --force-with-lease $OriginRemote $currentBranch"
    } else {
      Write-Host '  7. 远端推送：未传入 -Push，仅更新本机'
    }
    Write-Host "`n[DryRun] 演练检查完成，未产生任何本地修改。" -ForegroundColor Green
    exit 0
  }

  # 1. Ensure upstream remote points to stablyai/orca
  Write-Step "确认上游远端 $UpstreamRemote -> $UpstreamUrl"
  if (-not $upstreamCurrentUrl) {
    Invoke-Native git @('remote', 'add', $UpstreamRemote, $UpstreamUrl) '添加 upstream 远端失败。'
  } elseif ($upstreamCurrentUrl -ne $UpstreamUrl) {
    Invoke-Native git @('remote', 'set-url', $UpstreamRemote, $UpstreamUrl) '更新 upstream 远端地址失败。'
  }

  # 2. Fetch upstream safely (handling shallow clones so merge-base is guaranteed)
  $upstreamRef = "$UpstreamRemote/$UpstreamBranch"
  Write-Step "拉取官方最新上游：$upstreamRef"
  if (-not $isShallow) {
    Invoke-Native git @('fetch', $UpstreamRemote, $UpstreamBranch) '拉取 upstream 失败。'
  } else {
    $oldestIso = (& git log --format=%cI --reverse HEAD | Select-Object -First 1).Trim()
    $sinceDate = ([DateTimeOffset]::Parse($oldestIso)).AddDays(-7).ToString('yyyy-MM-dd')
    Write-Host "  • 检测到浅克隆，按 --shallow-since=$sinceDate 增量补齐共同祖先..." -ForegroundColor DarkCyan
    Invoke-Native git @('fetch', $UpstreamRemote, $UpstreamBranch, "--shallow-since=$sinceDate") '浅克隆拉取 upstream 失败。'

    if (-not (Test-MergeBase 'HEAD' $upstreamRef)) {
      foreach ($depthStep in @(50, 200)) {
        Write-Host "  • 尚未找到共同祖先，继续加深 --deepen=$depthStep..." -ForegroundColor Yellow
        Invoke-Native git @('fetch', $UpstreamRemote, $UpstreamBranch, "--deepen=$depthStep") '加深拉取 upstream 失败。'
        if (Test-MergeBase 'HEAD' $upstreamRef) {
          break
        }
      }
    }

    if (-not (Test-MergeBase 'HEAD' $upstreamRef)) {
      Write-Host '  • 仍未找到共同祖先，执行完整 --unshallow 拉取...' -ForegroundColor Yellow
      Invoke-Native git @('fetch', '--unshallow', $UpstreamRemote, $UpstreamBranch) '执行 --unshallow 拉取失败。'
    }
  }

  if (-not (Test-MergeBase 'HEAD' $upstreamRef)) {
    throw "未能找到 HEAD 与 $upstreamRef 的共同祖先，已中止 rebase 以避免破坏历史。"
  }

  # 3. Rebase onto latest upstream/main
  $prevPref = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  & git merge-base --is-ancestor $upstreamRef HEAD 2>$null
  $alreadyUpToDate = ($LASTEXITCODE -eq 0)
  $ErrorActionPreference = $prevPref

  if ($alreadyUpToDate) {
    Write-Step "当前分支 ($currentBranch) 已包含最新 $upstreamRef，无需 rebase"
  } else {
    $incomingCount = (& git rev-list --count "HEAD..$upstreamRef").Trim()
    $customCount = (& git rev-list --count "$upstreamRef..HEAD").Trim()
    Write-Step "正在将 $customCount 个 Smoked Prism 定制提交变基到最新 $upstreamRef（合入 $incomingCount 个官方新提交）"

    $prevPrefRebase = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & git rebase $upstreamRef
    $rebaseExit = $LASTEXITCODE
    $ErrorActionPreference = $prevPrefRebase

    if ($rebaseExit -ne 0) {
      $conflictFiles = @(& git diff --name-only --diff-filter=U)
      Write-Host "`n================================================================" -ForegroundColor Red
      Write-Host '  Rebase 遇到代码冲突，已安全暂停在冲突现场！' -ForegroundColor Red
      Write-Host '================================================================' -ForegroundColor Red
      if ($conflictFiles.Count -gt 0) {
        Write-Host "`n冲突文件清单：" -ForegroundColor Yellow
        $conflictFiles | ForEach-Object { Write-Host "  • $_" -ForegroundColor Yellow }
      }
      Write-Host "`n恢复 / 解决指引：" -ForegroundColor Cyan
      Write-Host '  【方案 A — 立即放弃本次更新，无损回到更新前状态】' -ForegroundColor White
      Write-Host '    git rebase --abort'
      Write-Host "`n  【方案 B — 手动解决冲突后继续】" -ForegroundColor White
      Write-Host '    1) 打开上述冲突文件，处理 <<<<<<< / ======= / >>>>>>> 标记并保存'
      Write-Host '    2) 标记已解决：git add <冲突文件>'
      Write-Host '    3) 继续变基：  git rebase --continue'
      Write-Host '    4) 变基完成后重新运行：powershell -ExecutionPolicy Bypass -File .\scripts\update-smoked-prism-orca.ps1'
      exit 1
    }
  }

  $newHead = (& git rev-parse HEAD).Trim()
  $newHeadShort = (& git rev-parse --short HEAD).Trim()

  # 4. Install dependencies if pnpm-lock.yaml changed or electron binary is missing
  $env:PNPM_MANAGE_PACKAGE_MANAGER_VERSIONS = 'false'
  $lockChanged = @(& git diff --name-only $prevHead $newHead -- pnpm-lock.yaml).Count -gt 0
  $electronExe = Join-Path $repoRoot 'node_modules\electron\dist\electron.exe'
  if ($lockChanged -or -not (Test-Path $electronExe)) {
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
      throw '未检测到 Node.js，请先安装 Node.js 22+：https://nodejs.org/'
    }
    Write-Step '检测到 pnpm-lock.yaml 变动或缺少本地依赖，运行 pnpm@12.18.0 install'
    Invoke-Native npx @('-y', 'pnpm@12.18.0', 'install', '--config.engine-strict=false', '--config.manage-package-manager-versions=false') '安装依赖失败。'
  } else {
    Write-Step 'pnpm-lock.yaml 无变化且依赖就绪，跳过 pnpm install'
  }

  # 5. Rebuild out/
  if (-not $SkipBuild) {
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
      throw '未检测到 Node.js，请先安装 Node.js 22+：https://nodejs.org/'
    }
    Write-Step '构建 workspace packages 与 Electron 生产包 (out/)'
    Invoke-Native node @('config/scripts/workspace-package-build/build-workspace-packages.mjs') '构建 workspace packages 失败。'
    Invoke-Native node @('config/scripts/desktop-build/execution/run-electron-vite-build.mjs') '构建 Electron out/ 失败。'
  } else {
    Write-Step '已传入 -SkipBuild，跳过 out/ 构建'
  }

  # 6. Refresh ~/.orca/custom.css if -ForceCss or missing
  if (Test-Path $cssSource) {
    New-Item -ItemType Directory -Path $customCssDir -Force | Out-Null
    if ($ForceCss -or -not (Test-Path $customCssTarget)) {
      Write-Step "同步 Smoked Prism 样式到 $customCssTarget"
      Copy-Item -Path $cssSource -Destination $customCssTarget -Force
      Write-Host "  • 已写入 $customCssTarget（运行中的 Orca 会自动热加载）" -ForegroundColor Green
    } else {
      $srcHash = (Get-FileHash -Algorithm SHA256 $cssSource).Hash
      $dstHash = (Get-FileHash -Algorithm SHA256 $customCssTarget).Hash
      if ($srcHash -eq $dstHash) {
        Write-Step "$customCssTarget 已与仓库 themes\smoked-prism.css 一致"
      } else {
        Write-Step "保留现有 $customCssTarget（如需强制覆盖请加 -ForceCss）"
      }
    }
  }

  # 7. Optional safe push to personal fork
  if ($Push) {
    if (-not $originCurrentUrl) {
      throw "未配置 $OriginRemote 远端，无法推送。"
    }
    if ($originCurrentUrl -match 'github\.com[:/]stablyai/orca(\.git)?$') {
      throw "安全拦截：$OriginRemote 当前指向官方上游 ($originCurrentUrl)，禁止推送！请将 origin 指向你的个人 Fork。"
    }
    Write-Step "安全推送 $currentBranch 到 $OriginRemote ($originCurrentUrl)"
    Invoke-Native git @('push', '--force-with-lease', $OriginRemote, $currentBranch) '推送分支失败（可能远端有新提交，请先核对）。'
  }

  Write-Host "`n================================================================" -ForegroundColor Green
  Write-Host "  Orca (Smoked Prism) 上游同步完成！($prevHeadShort -> $newHeadShort)" -ForegroundColor Green
  Write-Host '================================================================' -ForegroundColor Green
  Write-Host "  • 当前分支：$currentBranch"
  Write-Host "  • 上游基线：$upstreamRef"
  Write-Host "  • 构建状态：$(if ($SkipBuild) { '已跳过 (-SkipBuild)' } else { 'out/ 已更新' })"
  if ($Push) {
    Write-Host "  • Fork 推送：已通过 --force-with-lease 同步到 $OriginRemote/$currentBranch"
  }

  $runningOrca = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(electron|Orca)$' })
  if ($runningOrca.Count -gt 0 -and -not $SkipBuild) {
    Write-Host "`n[提醒] 检测到 Orca / Electron 正在运行，请退出后重新双击桌面「Orca (Smoked Prism)」快捷方式，以加载最新构建的 out/。" -ForegroundColor Yellow
  } elseif (-not $SkipBuild) {
    Write-Host "`n[提示] 若 Orca 正在运行，请重启桌面「Orca (Smoked Prism)」以生效新构建（纯样式改动自动热更新）。" -ForegroundColor Cyan
  }
} finally {
  Pop-Location
}
