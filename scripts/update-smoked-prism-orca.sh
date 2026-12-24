#!/usr/bin/env bash
set -euo pipefail

# 一键将 macOS 上的 Orca (Smoked Prism 定制分支) 同步到最新官方 stablyai/orca 上游并重新构建
# 用法：
#   bash ./scripts/update-smoked-prism-orca.sh [--dry-run] [--force-css] [--push] [--skip-build] [--upstream-branch main]

DRY_RUN=0
FORCE_CSS=0
PUSH=0
SKIP_BUILD=0
UPSTREAM_BRANCH="main"
UPSTREAM_REMOTE="upstream"
UPSTREAM_URL="https://github.com/stablyai/orca.git"
ORIGIN_REMOTE="origin"

usage() {
  cat <<'EOF'
用法：
  bash ./scripts/update-smoked-prism-orca.sh [选项]

选项：
  --dry-run                  演练模式：只检查上游最新提交与执行计划，不改任何本地文件或 Git 状态
  --force-css                强制将仓库 themes/smoked-prism.css 覆盖同步到 ~/.orca/custom.css
  --push                     变基构建完成后，通过 --force-with-lease 推送到个人 Fork (origin)
  --skip-build               跳过重新构建 out/
  --upstream-branch <name>   上游分支名（默认 main）
  -h, --help                 显示此帮助
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --force-css)
      FORCE_CSS=1
      shift
      ;;
    --push)
      PUSH=1
      shift
      ;;
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --upstream-branch)
      UPSTREAM_BRANCH="${2:?--upstream-branch 需要参数}"
      shift 2
      ;;
    --upstream-branch=*)
      UPSTREAM_BRANCH="${1#*=}"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf '未知参数：%s\n' "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -t 1 ]]; then
  C_CYAN=$'\033[36m'
  C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'
  C_RED=$'\033[31m'
  C_RESET=$'\033[0m'
else
  C_CYAN=''
  C_GREEN=''
  C_YELLOW=''
  C_RED=''
  C_RESET=''
fi

step() {
  printf '\n%s==> %s%s\n' "$C_CYAN" "$1" "$C_RESET"
}

ok() {
  printf '%s%s%s\n' "$C_GREEN" "$1" "$C_RESET"
}

warn() {
  printf '%s%s%s\n' "$C_YELLOW" "$1" "$C_RESET"
}

die() {
  printf '%s错误：%s%s\n' "$C_RED" "$1" "$C_RESET" >&2
  exit 1
}

export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/local/sbin:$PATH"

if ! command -v git >/dev/null 2>&1; then
  die "未检测到 git，请先安装 Xcode Command Line Tools（xcode-select --install）或 brew install git。"
fi

# 定位仓库根目录
SCRIPT_SOURCE="${BASH_SOURCE[0]:-}"
REPO_ROOT=""
if [[ -n "$SCRIPT_SOURCE" && -f "$SCRIPT_SOURCE" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_SOURCE")" && pwd)"
  CANDIDATE="$(cd "$SCRIPT_DIR/.." && pwd)"
  if [[ -e "$CANDIDATE/.git" ]]; then
    REPO_ROOT="$CANDIDATE"
  fi
fi
if [[ -z "$REPO_ROOT" ]]; then
  REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || true)"
fi
if [[ -z "$REPO_ROOT" || ! -e "$REPO_ROOT/.git" ]]; then
  die "未定位到 Orca Git 仓库根目录，请在仓库内运行 scripts/update-smoked-prism-orca.sh。"
fi

cd "$REPO_ROOT"

CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [[ -z "$CURRENT_BRANCH" || "$CURRENT_BRANCH" == "HEAD" ]]; then
  die "当前处于游离 HEAD 状态，请先切换到定制分支（例如 git checkout feat/smoked-prism-custom-css）后再运行。"
fi

PREV_HEAD="$(git rev-parse HEAD)"
PREV_HEAD_SHORT="$(git rev-parse --short HEAD)"
IS_SHALLOW="$(git rev-parse --is-shallow-repository)"
UPSTREAM_CURRENT_URL="$(git remote get-url "$UPSTREAM_REMOTE" 2>/dev/null || true)"
ORIGIN_CURRENT_URL="$(git remote get-url "$ORIGIN_REMOTE" 2>/dev/null || true)"
DIRTY_STATUS="$(git status --porcelain)"

CUSTOM_CSS_DIR="$HOME/.orca"
CUSTOM_CSS_TARGET="$CUSTOM_CSS_DIR/custom.css"
CSS_SOURCE="$REPO_ROOT/themes/smoked-prism.css"

hash_file() {
  if [[ -f "$1" ]]; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    printf ''
  fi
}

compute_since_date() {
  local oldest_iso="$1"
  if command -v node >/dev/null 2>&1; then
    node -e "const d = new Date(process.argv[1]); d.setUTCDate(d.getUTCDate() - 7); console.log(d.toISOString().slice(0, 10))" "$oldest_iso"
  else
    # 纯 POSIX / macOS BSD date 兜底
    date -u -v-7d -jf "%Y-%m-%d" "${oldest_iso:0:10}" "+%Y-%m-%d" 2>/dev/null || printf '%s\n' "${oldest_iso:0:10}"
  fi
}

step "检查仓库状态：$REPO_ROOT (分支 $CURRENT_BRANCH @ $PREV_HEAD_SHORT)"
printf '  • 浅克隆 (shallow)：%s\n' "$IS_SHALLOW"
printf '  • origin 远端：%s\n' "${ORIGIN_CURRENT_URL:-<未配置>}"
printf '  • upstream 远端：%s\n' "${UPSTREAM_CURRENT_URL:-<未配置，将指向 $UPSTREAM_URL>}"

if [[ -n "$DIRTY_STATUS" ]]; then
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '\n'
    warn "[DryRun 提示] 检测到以下未提交改动（正式执行前需先提交或 git stash）："
    printf '%s\n' "$DIRTY_STATUS" | head -n 15 | sed 's/^/    /'
  else
    printf '\n'
    printf '%s检测到工作区存在未提交改动，为保护你的修改已停止更新：%s\n' "$C_RED" "$C_RESET" >&2
    printf '%s\n' "$DIRTY_STATUS" | head -n 20 | sed 's/^/    /' >&2
    printf '\n%s请先执行以下任一操作后再重新运行本脚本：%s\n' "$C_CYAN" "$C_RESET" >&2
    printf '  1) 暂存改动：git stash push -u -m "wip before upstream update"\n' >&2
    printf '  2) 或提交改动：git add -A && git commit -m "wip"\n' >&2
    exit 1
  fi
else
  ok "  • 工作区干净，可安全执行更新。"
fi

UPSTREAM_REF="$UPSTREAM_REMOTE/$UPSTREAM_BRANCH"

if [[ "$DRY_RUN" -eq 1 ]]; then
  step "[DryRun] 查询上游最新提交 ($UPSTREAM_URL -> $UPSTREAM_BRANCH)"
  REMOTE_LINE="$(git ls-remote "$UPSTREAM_URL" "refs/heads/$UPSTREAM_BRANCH" | head -n 1 || true)"
  if [[ -z "$REMOTE_LINE" ]]; then
    die "无法读取上游分支 $UPSTREAM_URL ($UPSTREAM_BRANCH)，请检查网络连接。"
  fi
  REMOTE_SHA="$(printf '%s' "$REMOTE_LINE" | awk '{print $1}')"
  printf '  • 上游最新 %s：%s (%s)\n' "$UPSTREAM_BRANCH" "${REMOTE_SHA:0:8}" "$REMOTE_SHA"

  if git rev-parse --verify --quiet "$UPSTREAM_REF" >/dev/null 2>&1; then
    LOCAL_UPSTREAM_SHA="$(git rev-parse --short "$UPSTREAM_REF")"
    printf '  • 本地缓存 %s：%s\n' "$UPSTREAM_REF" "$LOCAL_UPSTREAM_SHA"
    if git merge-base HEAD "$UPSTREAM_REF" >/dev/null 2>&1; then
      BEHIND="$(git rev-list --count "HEAD..$UPSTREAM_REF")"
      AHEAD="$(git rev-list --count "$UPSTREAM_REF..HEAD")"
      printf '  • 相对本地 %s：领先 %s 个定制提交，落后 %s 个上游提交\n' "$UPSTREAM_REF" "$AHEAD" "$BEHIND"
    fi
  fi

  step "[DryRun] 正式执行计划（本次不修改任何文件或 Git 状态）"
  if [[ "$UPSTREAM_CURRENT_URL" != "$UPSTREAM_URL" ]]; then
    printf '  1. 配置远端 %s -> %s\n' "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
  else
    printf '  1. 复用已配置的 %s -> %s\n' "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
  fi
  if [[ "$IS_SHALLOW" == "true" ]]; then
    OLDEST_ISO="$(git log --format=%cI --reverse HEAD | head -n 1)"
    SINCE_PREVIEW="$(compute_since_date "$OLDEST_ISO")"
    printf '  2. 浅克隆安全拉取：git fetch %s %s --shallow-since=%s（若无共同祖先则自动渐进加深）\n' "$UPSTREAM_REMOTE" "$UPSTREAM_BRANCH" "$SINCE_PREVIEW"
  else
    printf '  2. 拉取上游：git fetch %s %s\n' "$UPSTREAM_REMOTE" "$UPSTREAM_BRANCH"
  fi
  printf '  3. 变基同步：git rebase %s\n' "$UPSTREAM_REF"
  printf '  4. 依赖检查：若 pnpm-lock.yaml 变动则执行 pnpm@12.18.0 install\n'
  if [[ "$SKIP_BUILD" -eq 1 ]]; then
    printf '  5. 构建步骤：已传入 --skip-build，将跳过 out/ 构建\n'
  else
    printf '  5. 重新构建：build-workspace-packages.mjs + ensure-native-runtime.mjs --runtime=electron + run-electron-vite-build.mjs\n'
  fi
  if [[ "$FORCE_CSS" -eq 1 || ! -f "$CUSTOM_CSS_TARGET" ]]; then
    printf '  6. 皮肤同步：覆盖刷新 %s\n' "$CUSTOM_CSS_TARGET"
  else
    printf '  6. 皮肤同步：保留现有 %s（如需覆盖可加 --force-css）\n' "$CUSTOM_CSS_TARGET"
  fi
  if [[ "$PUSH" -eq 1 ]]; then
    printf '  7. 远端推送：git push --force-with-lease %s %s\n' "$ORIGIN_REMOTE" "$CURRENT_BRANCH"
  else
    printf '  7. 远端推送：未传入 --push，仅更新本机\n'
  fi
  printf '\n'
  ok "[DryRun] 演练检查完成，未产生任何本地修改。"
  exit 0
fi

# 1. 确保 upstream 远端指向 stablyai/orca
step "确认上游远端 $UPSTREAM_REMOTE -> $UPSTREAM_URL"
if [[ -z "$UPSTREAM_CURRENT_URL" ]]; then
  git remote add "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
elif [[ "$UPSTREAM_CURRENT_URL" != "$UPSTREAM_URL" ]]; then
  git remote set-url "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
fi

# 2. 安全拉取上游（兼容浅克隆，保证找到共同祖先）
step "拉取官方最新上游：$UPSTREAM_REF"
if [[ "$IS_SHALLOW" != "true" ]]; then
  git fetch "$UPSTREAM_REMOTE" "$UPSTREAM_BRANCH"
else
  OLDEST_ISO="$(git log --format=%cI --reverse HEAD | head -n 1)"
  SINCE_DATE="$(compute_since_date "$OLDEST_ISO")"
  printf '  • 检测到浅克隆，按 --shallow-since=%s 增量补齐共同祖先...\n' "$SINCE_DATE"
  git fetch "$UPSTREAM_REMOTE" "$UPSTREAM_BRANCH" --shallow-since="$SINCE_DATE"

  if ! git merge-base HEAD "$UPSTREAM_REF" >/dev/null 2>&1; then
    for DEPTH_STEP in 50 200; do
      warn "  • 尚未找到共同祖先，继续加深 --deepen=$DEPTH_STEP..."
      git fetch "$UPSTREAM_REMOTE" "$UPSTREAM_BRANCH" --deepen="$DEPTH_STEP"
      if git merge-base HEAD "$UPSTREAM_REF" >/dev/null 2>&1; then
        break
      fi
    done
  fi

  if ! git merge-base HEAD "$UPSTREAM_REF" >/dev/null 2>&1; then
    warn "  • 仍未找到共同祖先，执行完整 --unshallow 拉取..."
    git fetch --unshallow "$UPSTREAM_REMOTE" "$UPSTREAM_BRANCH"
  fi
fi

if ! git merge-base HEAD "$UPSTREAM_REF" >/dev/null 2>&1; then
  die "未能找到 HEAD 与 $UPSTREAM_REF 的共同祖先，已中止 rebase 以避免破坏历史。"
fi

# 3. 变基到最新 upstream/main
if git merge-base --is-ancestor "$UPSTREAM_REF" HEAD 2>/dev/null; then
  step "当前分支 ($CURRENT_BRANCH) 已包含最新 $UPSTREAM_REF，无需 rebase"
else
  INCOMING_COUNT="$(git rev-list --count "HEAD..$UPSTREAM_REF")"
  CUSTOM_COUNT="$(git rev-list --count "$UPSTREAM_REF..HEAD")"
  step "正在将 $CUSTOM_COUNT 个 Smoked Prism 定制提交变基到最新 $UPSTREAM_REF（合入 $INCOMING_COUNT 个官方新提交）"

  if ! git rebase "$UPSTREAM_REF"; then
    CONFLICT_FILES="$(git diff --name-only --diff-filter=U || true)"
    printf '\n%s================================================================%s\n' "$C_RED" "$C_RESET" >&2
    printf '%s  Rebase 遇到代码冲突，已安全暂停在冲突现场！%s\n' "$C_RED" "$C_RESET" >&2
    printf '%s================================================================%s\n' "$C_RED" "$C_RESET" >&2
    if [[ -n "$CONFLICT_FILES" ]]; then
      printf '\n%s冲突文件清单：%s\n' "$C_YELLOW" "$C_RESET" >&2
      printf '%s\n' "$CONFLICT_FILES" | sed 's/^/  • /' >&2
    fi
    printf '\n%s恢复 / 解决指引：%s\n' "$C_CYAN" "$C_RESET" >&2
    printf '  【方案 A — 立即放弃本次更新，无损回到更新前状态】\n' >&2
    printf '    git rebase --abort\n' >&2
    printf '\n  【方案 B — 手动解决冲突后继续】\n' >&2
    printf '    1) 打开上述冲突文件，处理 <<<<<<< / ======= / >>>>>>> 标记并保存\n' >&2
    printf '    2) 标记已解决：git add <冲突文件>\n' >&2
    printf '    3) 继续变基：  git rebase --continue\n' >&2
    printf '    4) 变基完成后重新运行：bash ./scripts/update-smoked-prism-orca.sh\n' >&2
    exit 1
  fi
fi

NEW_HEAD="$(git rev-parse HEAD)"
NEW_HEAD_SHORT="$(git rev-parse --short HEAD)"

# 4. 仅在 pnpm-lock.yaml 变化或 Electron 缺失时安装依赖
export PNPM_MANAGE_PACKAGE_MANAGER_VERSIONS=false
LOCK_DIFF="$(git diff --name-only "$PREV_HEAD" "$NEW_HEAD" -- pnpm-lock.yaml || true)"
ELECTRON_BIN="$REPO_ROOT/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron"

if [[ -n "$LOCK_DIFF" || ! -x "$ELECTRON_BIN" ]]; then
  if ! command -v node >/dev/null 2>&1; then
    die "未检测到 Node.js，请先安装 Node.js 22+：brew install node@22 或访问 https://nodejs.org/"
  fi
  step "检测到 pnpm-lock.yaml 变动或缺少本地依赖，运行 pnpm@12.18.0 install"
  npx -y pnpm@12.18.0 install --config.engine-strict=false --config.manage-package-manager-versions=false
else
  step "pnpm-lock.yaml 无变化且依赖就绪，跳过 pnpm install"
fi

# 5. 重新构建 out/
if [[ "$SKIP_BUILD" -eq 0 ]]; then
  if ! command -v node >/dev/null 2>&1; then
    die "未检测到 Node.js，请先安装 Node.js 22+：brew install node@22 或访问 https://nodejs.org/"
  fi
  step "构建 workspace packages、校验 Electron 原生运行库并打包 out/"
  node config/scripts/workspace-package-build/build-workspace-packages.mjs
  node config/scripts/native-build/node-addons/ensure-native-runtime.mjs --runtime=electron
  node config/scripts/desktop-build/execution/run-electron-vite-build.mjs
else
  step "已传入 --skip-build，跳过 out/ 构建"
fi

# 6. 同步 ~/.orca/custom.css
if [[ -f "$CSS_SOURCE" ]]; then
  mkdir -p "$CUSTOM_CSS_DIR"
  if [[ "$FORCE_CSS" -eq 1 || ! -f "$CUSTOM_CSS_TARGET" ]]; then
    step "同步 Smoked Prism 样式到 $CUSTOM_CSS_TARGET"
    cp "$CSS_SOURCE" "$CUSTOM_CSS_TARGET"
    ok "  • 已写入 $CUSTOM_CSS_TARGET（运行中的 Orca 会自动热加载）"
  else
    if [[ "$(hash_file "$CSS_SOURCE")" == "$(hash_file "$CUSTOM_CSS_TARGET")" ]]; then
      step "$CUSTOM_CSS_TARGET 已与仓库 themes/smoked-prism.css 一致"
    else
      step "保留现有 $CUSTOM_CSS_TARGET（如需强制覆盖请加 --force-css）"
    fi
  fi
fi

# 7. 可选安全推送到个人 Fork
if [[ "$PUSH" -eq 1 ]]; then
  if [[ -z "$ORIGIN_CURRENT_URL" ]]; then
    die "未配置 $ORIGIN_REMOTE 远端，无法推送。"
  fi
  if [[ "$ORIGIN_CURRENT_URL" =~ github\.com[:/]stablyai/orca(\.git)?$ ]]; then
    die "安全拦截：$ORIGIN_REMOTE 当前指向官方上游 ($ORIGIN_CURRENT_URL)，禁止推送！请将 origin 指向你的个人 Fork。"
  fi
  step "安全推送 $CURRENT_BRANCH 到 $ORIGIN_REMOTE ($ORIGIN_CURRENT_URL)"
  git push --force-with-lease "$ORIGIN_REMOTE" "$CURRENT_BRANCH"
fi

printf '\n'
ok "================================================================"
ok "  Orca (Smoked Prism) macOS 上游同步完成！($PREV_HEAD_SHORT -> $NEW_HEAD_SHORT)"
ok "================================================================"
printf '  • 当前分支：%s\n' "$CURRENT_BRANCH"
printf '  • 上游基线：%s\n' "$UPSTREAM_REF"
if [[ "$SKIP_BUILD" -eq 1 ]]; then
  printf '  • 构建状态：已跳过 (--skip-build)\n'
else
  printf '  • 构建状态：out/ 已更新\n'
fi
if [[ "$PUSH" -eq 1 ]]; then
  printf '  • Fork 推送：已通过 --force-with-lease 同步到 %s/%s\n' "$ORIGIN_REMOTE" "$CURRENT_BRANCH"
fi

if [[ "$SKIP_BUILD" -eq 0 ]]; then
  if pgrep -f "Electron\.app/Contents/MacOS/Electron.*$(basename "$REPO_ROOT")" >/dev/null 2>&1 || pgrep -x "Orca" >/dev/null 2>&1; then
    printf '\n'
    warn "[提醒] 检测到 Orca / Electron 正在运行，请 Cmd+Q 退出后重新打开「Orca (Smoked Prism).app」，以加载最新构建的 out/。"
  else
    printf '\n%s[提示] 若 Orca 正在运行，请 Cmd+Q 重启「Orca (Smoked Prism).app」以生效新构建（纯样式改动自动热更新）。%s\n' "$C_CYAN" "$C_RESET"
  fi
fi
