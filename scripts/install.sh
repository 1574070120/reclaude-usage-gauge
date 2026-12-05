#!/bin/bash
# One-step install of Reclaude Gauge: build, copy into Applications, launch.
# Safe to re-run (upgrades in place). Non-interactive, so AI agents can run it as-is.
#
#   scripts/install.sh                 # from a checkout
#   curl -fsSL https://raw.githubusercontent.com/follow-light/reclaude-usage-gauge/main/scripts/install.sh | bash
#
# Options: --no-open (don't launch)   Env: RECLAUDE_GAUGE_SRC (where to clone when piped)
set -euo pipefail

REPO="https://github.com/follow-light/reclaude-usage-gauge.git"
OPEN=1
for arg in "$@"; do
  case "$arg" in
    --no-open) OPEN=0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

step() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

# 1. Requirements
[ "$(uname -s)" = Darwin ] || fail "仅支持 macOS"
[ "$(uname -m)" = arm64 ] || fail "仅支持 Apple Silicon (arm64)"
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 14 ] || fail "需要 macOS 14 或更新版本"
command -v swift >/dev/null 2>&1 || fail "没找到 swift：先运行 xcode-select --install 安装 Command Line Tools"
command -v git >/dev/null 2>&1 || fail "没找到 git"

# 2. Source: this checkout, or clone / update one
here=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi
if [ -n "$here" ] && [ -f "$here/Package.swift" ]; then
  SRC="$here"
else
  SRC="${RECLAUDE_GAUGE_SRC:-$HOME/.local/src/reclaude-usage-gauge}"
  if [ -d "$SRC/.git" ]; then
    step "更新源码 $SRC"
    git -C "$SRC" pull --ff-only --quiet
  else
    step "下载源码到 $SRC"
    mkdir -p "$(dirname "$SRC")"
    git clone --depth 1 --quiet "$REPO" "$SRC"
  fi
fi

# 3. Build the .app
step "编译（首次约 1 分钟）"
"$SRC/scripts/bundle.sh" >/dev/null
BUILT="$SRC/dist/ReclaudeGauge.app"
[ -d "$BUILT" ] || fail "编译失败：没有生成 $BUILT"

# 4. Install: /Applications if writable, else ~/Applications (no sudo)
DEST_DIR=/Applications
[ -w "$DEST_DIR" ] || { DEST_DIR="$HOME/Applications"; mkdir -p "$DEST_DIR"; }
APP="$DEST_DIR/ReclaudeGauge.app"
osascript -e 'tell application id "local.reclaude-gauge" to quit' >/dev/null 2>&1 || true
pkill -x ReclaudeGauge >/dev/null 2>&1 || true
step "安装到 $APP"
rm -rf "$APP"
cp -R "$BUILT" "$APP"

# 5. Check the data source and launch
if [ -d "${RECLAUDE_HOME:-$HOME/.rec/claude}" ]; then
  step "读取 reclaude 当前账号用量"
  "$APP/Contents/MacOS/ReclaudeGauge" --parse-usage || true
else
  echo "提示：没找到 reclaude 数据目录（~/.rec/claude），装好 reclaude 并 rec login 后仪表会自动显示数据。"
fi
if [ "$OPEN" = 1 ]; then
  open "$APP"
  step "已启动：仪表在屏幕右上角，菜单栏有仪表图标"
fi
echo "完成。卸载：rm -rf \"$APP\" \"$HOME/Library/Application Support/ReclaudeGauge\""
