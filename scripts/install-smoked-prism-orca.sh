#!/usr/bin/env bash
set -euo pipefail

# 一键在 macOS 上安装 / 更新 Orca (Smoked Prism 定制版) 与 ~/.orca/custom.css
# 远程一键安装：
#   curl -fsSL https://raw.githubusercontent.com/air-yan/orca/feat/smoked-prism-custom-css/scripts/install-smoked-prism-orca.sh | bash
# 本地参数运行：
#   bash ./scripts/install-smoked-prism-orca.sh [--css-only] [--force-css] [--isolated-profile] [--skip-build] [--skip-app] [--launch]

REPO_URL="${REPO_URL:-https://github.com/air-yan/orca.git}"
BRANCH="${BRANCH:-feat/smoked-prism-custom-css}"
UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/stablyai/orca.git}"
INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/share/orca-smoked-prism}"

REPO_URL_EXPLICIT=0
CSS_ONLY=0
FORCE_CSS=0
ISOLATED_PROFILE=0
SKIP_BUILD=0
SKIP_APP=0
LAUNCH=0

usage() {
  cat <<'EOF'
用法：
  bash ./scripts/install-smoked-prism-orca.sh [选项]

选项：
  --repo-url <url>      Fork 仓库地址（默认 https://github.com/air-yan/orca.git）
  --branch <name>       分支名（默认 feat/smoked-prism-custom-css）
  --install-dir <dir>   安装目录（默认 ~/.local/share/orca-smoked-prism）
  --css-only            仅更新 ~/.orca/custom.css 皮肤文件（秒级热更新）
  --force-css           强制覆盖已有的 ~/.orca/custom.css
  --isolated-profile    使用独立测试目录 (~/Library/Application Support/orca-dev)，不共用主数据
  --skip-build          跳过构建（复用已有 out/）
  --skip-app            跳过创建 ~/Applications/Orca (Smoked Prism).app
  --launch              安装完成后直接启动
  -h, --help            显示此帮助
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo-url)
      REPO_URL="${2:?--repo-url 需要参数}"
      REPO_URL_EXPLICIT=1
      shift 2
      ;;
    --repo-url=*)
      REPO_URL="${1#*=}"
      REPO_URL_EXPLICIT=1
      shift
      ;;
    --branch)
      BRANCH="${2:?--branch 需要参数}"
      shift 2
      ;;
    --branch=*)
      BRANCH="${1#*=}"
      shift
      ;;
    --install-dir)
      INSTALL_DIR="${2:?--install-dir 需要参数}"
      shift 2
      ;;
    --install-dir=*)
      INSTALL_DIR="${1#*=}"
      shift
      ;;
    --css-only)
      CSS_ONLY=1
      shift
      ;;
    --force-css)
      FORCE_CSS=1
      shift
      ;;
    --isolated-profile)
      ISOLATED_PROFILE=1
      shift
      ;;
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --skip-app)
      SKIP_APP=1
      shift
      ;;
    --launch)
      LAUNCH=1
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

# 颜色输出（非 TTY 时自动退化为纯文本）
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

# 优先纳入 Homebrew 路径，避免非登录 Shell 找不到 git / node
export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/local/sbin:$PATH"

if [[ "$(uname -s)" != "Darwin" ]]; then
  die "本脚本仅用于 macOS（检测到 $(uname -s)）。Windows 用户请使用 scripts/install-smoked-prism-orca.ps1。"
fi

# 判断是否直接在本地仓库内运行（通过 curl | bash 运行时 BASH_SOURCE[0] 为空）
SCRIPT_SOURCE="${BASH_SOURCE[0]:-}"
LOCAL_REPO_CANDIDATE=""
IS_INSIDE_CHECKOUT=0
if [[ -n "$SCRIPT_SOURCE" && -f "$SCRIPT_SOURCE" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_SOURCE")" && pwd)"
  LOCAL_REPO_CANDIDATE="$(cd "$SCRIPT_DIR/.." && pwd)"
  if [[ -f "$LOCAL_REPO_CANDIDATE/themes/smoked-prism.css" ]]; then
    IS_INSIDE_CHECKOUT=1
  fi
fi

CUSTOM_CSS_DIR="$HOME/.orca"
CUSTOM_CSS_TARGET="$CUSTOM_CSS_DIR/custom.css"

if [[ "$CSS_ONLY" -eq 1 ]]; then
  step "仅更新 Smoked Prism 样式到 $CUSTOM_CSS_TARGET"
  mkdir -p "$CUSTOM_CSS_DIR"
  if [[ "$IS_INSIDE_CHECKOUT" -eq 1 ]]; then
    cp "$LOCAL_REPO_CANDIDATE/themes/smoked-prism.css" "$CUSTOM_CSS_TARGET"
  elif [[ -f "$INSTALL_DIR/themes/smoked-prism.css" ]]; then
    cp "$INSTALL_DIR/themes/smoked-prism.css" "$CUSTOM_CSS_TARGET"
  else
    die "未找到 themes/smoked-prism.css，请先执行完整安装或在源码仓库内运行。"
  fi
  ok "已更新 $CUSTOM_CSS_TARGET（若 Orca 正在运行会自动热加载）。"
  exit 0
fi

# 1. 检查基础依赖（git / node / Xcode Command Line Tools）
if ! command -v git >/dev/null 2>&1; then
  die "未检测到 git。请先安装 Xcode 命令行工具（xcode-select --install）或通过 Homebrew 安装：brew install git"
fi

if ! command -v node >/dev/null 2>&1; then
  die "未检测到 Node.js。请先安装 Node.js 22+：brew install node@22 或访问 https://nodejs.org/"
fi

NODE_MAJOR="$(node -p "Number(process.versions.node.split('.')[0])" 2>/dev/null || echo 0)"
if [[ "$NODE_MAJOR" -lt 22 ]]; then
  warn "检测到当前 Node.js 版本为 $(node -v)，推荐使用 Node.js 22+（可通过 brew install node@22 升级）。"
fi

hash_file() {
  if [[ -f "$1" ]]; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    printf ''
  fi
}

# 2. 确定源码目录：在本地仓库内运行则直接复用，否则克隆/更新到 INSTALL_DIR
LOCK_CHANGED=0
if [[ "$IS_INSIDE_CHECKOUT" -eq 1 && "$REPO_URL_EXPLICIT" -eq 0 ]]; then
  TARGET_DIR="$LOCAL_REPO_CANDIDATE"
  step "检测到本地源码目录，直接使用：$TARGET_DIR"
else
  TARGET_DIR="$INSTALL_DIR"
  if [[ -d "$TARGET_DIR/.git" ]]; then
    step "同步已有安装目录：$TARGET_DIR ($BRANCH)"
    if [[ -n "$(git -C "$TARGET_DIR" status --porcelain)" ]]; then
      die "检测到 $TARGET_DIR 存在未提交的本地改动，请先提交或 git stash 后再更新。"
    fi
    OLD_LOCK_HASH="$(hash_file "$TARGET_DIR/pnpm-lock.yaml")"
    git -C "$TARGET_DIR" remote set-url origin "$REPO_URL"
    git -C "$TARGET_DIR" fetch origin "$BRANCH" --depth 20
    git -C "$TARGET_DIR" checkout -B "$BRANCH" FETCH_HEAD
    NEW_LOCK_HASH="$(hash_file "$TARGET_DIR/pnpm-lock.yaml")"
    if [[ "$OLD_LOCK_HASH" != "$NEW_LOCK_HASH" ]]; then
      LOCK_CHANGED=1
    fi
  else
    step "克隆定制分支到：$TARGET_DIR"
    mkdir -p "$(dirname "$TARGET_DIR")"
    git clone --filter=blob:none --depth 20 --branch "$BRANCH" "$REPO_URL" "$TARGET_DIR"
  fi

  # 自动配置官方 upstream，确保后续一键同步上游脚本开箱可用
  if ! git -C "$TARGET_DIR" remote get-url upstream >/dev/null 2>&1; then
    git -C "$TARGET_DIR" remote add upstream "$UPSTREAM_URL"
  fi
fi

# 3. 检查 Xcode Command Line Tools（原生插件 node-pty 与 macOS 辅助编译需要 clang）
ELECTRON_BIN="$TARGET_DIR/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron"
if [[ "$LOCK_CHANGED" -eq 1 || ! -x "$ELECTRON_BIN" || "$SKIP_BUILD" -eq 0 ]]; then
  if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find clang >/dev/null 2>&1; then
    die "未检测到 Xcode Command Line Tools（编译 node-pty 等 macOS 原生模块必需）。请先在终端执行：xcode-select --install，安装完成后重新运行本脚本。"
  fi
fi

# 4. 安装依赖并构建 Electron 生产包 (out/)
cd "$TARGET_DIR"
export PNPM_MANAGE_PACKAGE_MANAGER_VERSIONS=false

if [[ "$LOCK_CHANGED" -eq 1 || ! -x "$ELECTRON_BIN" ]]; then
  step "安装依赖并编译 macOS 原生模块（首次约 1-2 分钟）"
  npx -y pnpm@12.18.0 install --config.engine-strict=false --config.manage-package-manager-versions=false
else
  step "已检测到 Electron 与依赖且 lockfile 未变化，跳过 pnpm install"
fi

if [[ "$SKIP_BUILD" -eq 0 ]]; then
  step "构建 workspace packages、校验 macOS Electron 原生运行库并打包 out/"
  node config/scripts/workspace-package-build/build-workspace-packages.mjs
  node config/scripts/native-build/node-addons/ensure-native-runtime.mjs --runtime=electron
  node config/scripts/desktop-build/execution/run-electron-vite-build.mjs
else
  step "已传入 --skip-build，跳过 out/ 构建"
fi

# 5. 安装 ~/.orca/custom.css
step "安装 Smoked Prism 样式到 $CUSTOM_CSS_TARGET"
mkdir -p "$CUSTOM_CSS_DIR"
CSS_SOURCE="$TARGET_DIR/themes/smoked-prism.css"
if [[ ! -f "$CUSTOM_CSS_TARGET" || "$FORCE_CSS" -eq 1 ]]; then
  cp "$CSS_SOURCE" "$CUSTOM_CSS_TARGET"
  ok "已写入 $CUSTOM_CSS_TARGET"
else
  if [[ "$(hash_file "$CSS_SOURCE")" == "$(hash_file "$CUSTOM_CSS_TARGET")" ]]; then
    ok "$CUSTOM_CSS_TARGET 已是最新版本。"
  else
    warn "检测到已有自定义 $CUSTOM_CSS_TARGET，已为你保留（如需覆盖请加 --force-css）。"
  fi
fi

# 6. 可选：仅在传入 --isolated-profile 时将官方配置无损复制到 ~/Library/Application Support/orca-dev
PROD_PROFILE="$HOME/Library/Application Support/Orca"
if [[ ! -d "$PROD_PROFILE" && -d "$HOME/Library/Application Support/orca" ]]; then
  PROD_PROFILE="$HOME/Library/Application Support/orca"
fi
DEV_PROFILE="$HOME/Library/Application Support/orca-dev"
if [[ "$ISOLATED_PROFILE" -eq 1 && -d "$PROD_PROFILE" && ! -f "$DEV_PROFILE/orca-profile-index.json" ]]; then
  step "从现有官方 Orca 无损导入工作区与配置到独立目录 ($DEV_PROFILE)"
  node config/scripts/development/profile-seeding/dev-profile-seed.mjs --from="$PROD_PROFILE" --to="$DEV_PROFILE"
fi

# 7. 创建可点击的 macOS App Bundle：~/Applications/Orca (Smoked Prism).app（支持 Spotlight / Dock，无终端黑框）
APP_BUNDLE="$HOME/Applications/Orca (Smoked Prism).app"
if [[ "$SKIP_APP" -eq 0 ]]; then
  step "创建 macOS 应用入口：$APP_BUNDLE"
  mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

  ICON_SOURCE="$TARGET_DIR/resources/build/icon.icns"
  ICON_PLIST_ENTRY=""
  if [[ -f "$ICON_SOURCE" ]]; then
    cp "$ICON_SOURCE" "$APP_BUNDLE/Contents/Resources/icon.icns"
    ICON_PLIST_ENTRY=$'  <key>CFBundleIconFile</key>\n  <string>icon</string>'
  fi

  cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>Orca (Smoked Prism)</string>
  <key>CFBundleExecutable</key>
  <string>launch</string>
  <key>CFBundleIdentifier</key>
  <string>com.airyan.orca.smoked-prism</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Orca (Smoked Prism)</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
${ICON_PLIST_ENTRY}
</dict>
</plist>
EOF

  # 对 TARGET_DIR 做安全单引号转义，避免路径含空格或特殊字符时出错
  ESCAPED_TARGET_DIR="${TARGET_DIR//\'/\'\\\'\'}"
  PROFILE_FLAG_ARGS=""
  if [[ "$ISOLATED_PROFILE" -eq 0 ]]; then
    PROFILE_FLAG_ARGS=" --use-main-profile"
  fi

  cat > "$APP_BUNDLE/Contents/MacOS/launch" <<EOF
#!/usr/bin/env bash
set -euo pipefail
export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/local/sbin:\${PATH:-/usr/bin:/bin:/usr/sbin:/sbin}:\$HOME/.local/bin:\$HOME/bin"
unset ELECTRON_RUN_AS_NODE
TARGET_DIR='${ESCAPED_TARGET_DIR}'
cd "\$TARGET_DIR"
exec "\$TARGET_DIR/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron" "\$TARGET_DIR"${PROFILE_FLAG_ARGS} "\$@"
EOF
  chmod +x "$APP_BUNDLE/Contents/MacOS/launch"
  touch "$APP_BUNDLE"
  ok "已创建应用入口：$APP_BUNDLE"
fi

UPDATE_SCRIPT_PATH="$TARGET_DIR/scripts/update-smoked-prism-orca.sh"

printf '\n'
ok "安装完成！"
printf '  • 启动方式：先完全退出官方原版 Orca（Cmd+Q），然后打开「%s」（也可在 Spotlight 搜索或拖到程序坞 Dock）\n' "$APP_BUNDLE"
if [[ "$ISOLATED_PROFILE" -eq 0 ]]; then
  printf '  • 数据说明：默认直接复用当前 ~/Library/Application Support/Orca（历史对话、Bots、Keychain 与 ~/.orca/settings.json 全部保留）\n'
else
  printf '  • 数据说明：已启用独立目录 ~/Library/Application Support/orca-dev（不影响官方 Orca 主数据）\n'
fi
printf '  • 实时调色：编辑 %s 保存即可热更新，无需重启\n' "$CUSTOM_CSS_TARGET"
printf '  • 一键同步官方最新 Orca：\n'
printf '      bash "%s"\n' "$UPDATE_SCRIPT_PATH"
printf '    （加 --push 可推回个人 Fork，方便公司 Mac / 家里 Windows 同步跟进）\n'

if [[ "$LAUNCH" -eq 1 ]]; then
  step "正在启动 Orca (Smoked Prism)..."
  if [[ "$SKIP_APP" -eq 0 && -d "$APP_BUNDLE" ]]; then
    open "$APP_BUNDLE"
  else
    unset ELECTRON_RUN_AS_NODE || true
    if [[ "$ISOLATED_PROFILE" -eq 0 ]]; then
      nohup "$ELECTRON_BIN" "$TARGET_DIR" --use-main-profile >/dev/null 2>&1 &
    else
      nohup "$ELECTRON_BIN" "$TARGET_DIR" >/dev/null 2>&1 &
    fi
  fi
fi
