#!/usr/bin/env bash
# =============================================================================
# apply-fonts.sh — 一键恢复当前 fontconfig / KDE / GTK 字体设置
#
# 适用：CachyOS / Arch Linux（其他发行版只写配置，不自动装包）
# 保存为任意文件后直接运行，无需 clone 仓库，也无需 chmod +x：
#   bash apply-fonts.sh                 # 先显示菜单；选"完整应用"后显示备份路径并二次确认
#   bash apply-fonts.sh -y              # 跳过菜单，直接应用（装包 + 写配置 + 刷缓存 + 验证）
#   bash apply-fonts.sh --dry-run       # 只打印将要做什么，不修改任何东西
#   bash apply-fonts.sh --check         # 只检查当前状态，不修改
#   bash apply-fonts.sh --restore       # 恢复最近一次备份的 fonts.conf
#   bash apply-fonts.sh --local-fonts ~/backup/fonts
#                                    # 顺便把备份的本地字体复制到 ~/.local/share/fonts
#   bash apply-fonts.sh --no-install --no-desktop --no-cache
#                                    # 只写 fonts.conf
#
# 默认运行会进入选择菜单，避免粘贴命令就直接改动配置；-y 或显式模式参数会跳过菜单。
# 管道 / 非交互运行没有 tty 时同样跳过菜单，按 -y 处理。
#
# 注意：不要用 sudo 运行整个脚本；需要装包时脚本会自己调用 sudo。
#
# 依赖：
#   必需  fontconfig（fc-match / fc-cache / fc-list）—— Arch 系缺失时自动安装
#   可选  pacman + sudo   —— Arch 系用来自动安装 fontconfig 和缺失字体包
#   可选  gsettings        —— 写入 GTK 字体
#   可选  kwriteconfig6/5  —— 写入 KDE 字体
#   可选  dbus-send        —— 通知 KDE 配置变更
# =============================================================================
set -euo pipefail

VERSION="1.0.0"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fontconfig"
CONFIG_FILE="$CONFIG_DIR/fonts.conf"
LOCAL_FONT_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/fonts"
STAMP="$(date +%Y%m%d-%H%M%S)"

DRY_RUN=0
ASSUME_YES=0
DO_INSTALL=1
DO_DESKTOP=1
DO_CACHE=1
LOCAL_FONTS_SRC=""
MODE="apply"          # apply | check | restore

TMP_CONFIG=""
cleanup() {
  if [[ -n "${TMP_CONFIG:-}" ]]; then rm -f "$TMP_CONFIG"; fi
  return 0
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
# 输出
# ---------------------------------------------------------------------------
if [[ -t 1 ]]; then
  C_BLUE=$'\033[1;34m'; C_GREEN=$'\033[1;32m'; C_YELLOW=$'\033[1;33m'
  C_RED=$'\033[1;31m'; C_RESET=$'\033[0m'
else
  C_BLUE=""; C_GREEN=""; C_YELLOW=""; C_RED=""; C_RESET=""
fi
log()  { printf '%s==>%s %s\n' "$C_BLUE" "$C_RESET" "$*"; }
ok()   { printf '%s  ✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
ok_done() { (( DRY_RUN )) || ok "$@"; }
warn() { printf '%s  !%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
die()  { printf '%s  ✗%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; exit 1; }

run() {
  if (( DRY_RUN )); then
    printf '  [dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

usage() {
  cat <<'USAGE'
apply-fonts.sh — 一键恢复当前 fontconfig / KDE / GTK 字体设置

适用：CachyOS / Arch Linux（其他发行版只写配置，不自动装包）

用法：
  bash apply-fonts.sh                 # 先显示菜单；选"完整应用"后显示备份路径并二次确认
  bash apply-fonts.sh -y              # 跳过菜单，直接应用（装包 + 写配置 + 刷缓存 + 验证）
  bash apply-fonts.sh --dry-run       # 只打印将要做什么，不修改任何东西
  bash apply-fonts.sh --check         # 只检查当前状态，不修改
  bash apply-fonts.sh --restore       # 恢复最近一次备份的 fonts.conf
  bash apply-fonts.sh --local-fonts ~/backup/fonts
                                   # 顺便把备份的本地字体复制到 ~/.local/share/fonts
  bash apply-fonts.sh --no-install --no-desktop --no-cache
                                   # 只写 fonts.conf

默认运行会先进入选择菜单；-y 或显式模式参数（--check / --dry-run / --restore）会跳过菜单。
管道 / 非交互运行没有 tty 时自动按 -y 处理，不会卡住。

注意：不要用 sudo 运行整个脚本；需要装包时脚本会自己调用 sudo。

选项：
  --dry-run          只打印动作，不修改
  --check            只检查，不修改
  --restore          恢复最近一次 fonts.conf 备份
  --local-fonts DIR  复制 DIR 下的本地字体到 ~/.local/share/fonts
  --no-install       跳过字体包安装
  --no-desktop       跳过 KDE / GTK 字体设置
  --no-cache         跳过 fc-cache -f
  -y, --yes          跳过菜单直接应用，安装时也不再询问
  -h, --help         显示帮助
USAGE
}

# ---------------------------------------------------------------------------
# 参数
# ---------------------------------------------------------------------------
while (( $# )); do
  case "$1" in
    --dry-run)      DRY_RUN=1 ;;
    --check)        MODE="check" ;;
    --restore)      MODE="restore" ;;
    --local-fonts)  LOCAL_FONTS_SRC="${2:?--local-fonts 需要一个目录}"; shift ;;
    --no-install)   DO_INSTALL=0 ;;
    --no-desktop)   DO_DESKTOP=0 ;;
    --no-cache)     DO_CACHE=0 ;;
    -y|--yes)       ASSUME_YES=1 ;;
    -h|--help)      usage; exit 0 ;;
    *)              die "未知参数: $1（用 --help 查看用法）" ;;
  esac
  shift
done

# 管道 / 非交互运行时没有 tty 可以询问，默认按 -y 处理
if [[ ! -t 0 ]] && (( ! ASSUME_YES )); then
  ASSUME_YES=1
  warn "非交互模式：自动确认安装"
fi

# 交互菜单：默认运行先选模式，选"完整应用"再显示备份路径并二次确认
startup_menu() {
  local choice ans
  while true; do
    printf '\n'
    log "请选择操作："
    printf '  1) 完整应用（装包 + 写配置 + 刷缓存 + 验证）\n'
    printf '  2) 只检查当前状态\n'
    printf '  3) 预览（dry-run，不修改）\n'
    printf '  4) 恢复最近一次备份\n'
    printf '  5) 退出\n'
    read -r -p "请输入选项 [1-5]: " choice || { printf '\n'; exit 0; }
    case "$choice" in
      1)
        log "即将备份：$CONFIG_FILE -> $CONFIG_FILE.bak.$STAMP"
        warn "原配置会保留为 .bak.$STAMP，确认后才会写入新配置。"
        read -r -p "确认应用？[y/N] " ans || ans=""
        if [[ "$ans" =~ ^[Yy]$ ]]; then
          return 0
        fi
        log "已取消，未做任何修改。"
        exit 0
        ;;
      2) MODE="check"; return 0 ;;
      3) DRY_RUN=1; return 0 ;;
      4) MODE="restore"; return 0 ;;
      5) log "已退出。"; exit 0 ;;
      *) warn "无效选择：$choice，请输入 1-5" ;;
    esac
  done
}

if [[ "$MODE" == "apply" ]] && (( ! ASSUME_YES )) && (( ! DRY_RUN )) && [[ -t 0 ]]; then
  startup_menu
fi

if [[ $EUID -eq 0 ]]; then
  die "请用普通用户运行，不要 sudo 整个脚本；脚本会在需要时装包时调用 sudo。"
fi

# fontconfig 是硬性依赖；Arch 系缺了就自己装，不留给用户猜
ensure_fontconfig() {
  if command -v fc-match >/dev/null 2>&1 && command -v fc-cache >/dev/null 2>&1; then
    return 0
  fi
  if [[ "$MODE" == "check" ]]; then
    warn "缺少 fontconfig；--check 模式不会安装"
    return 0
  fi
  if command -v pacman >/dev/null 2>&1 && command -v sudo >/dev/null 2>&1; then
    log "缺少 fontconfig，正在安装"
    if (( ! DRY_RUN )); then
      sudo -v || die "无法获取 sudo 权限，请手动安装 fontconfig。"
      run sudo pacman -S --needed --noconfirm fontconfig
      command -v fc-match >/dev/null 2>&1 || die "安装后仍找不到 fc-match。"
      command -v fc-cache >/dev/null 2>&1 || die "安装后仍找不到 fc-cache。"
    fi
    return 0
  fi
  die "缺少 fontconfig（fc-match / fc-cache），请先安装。"
}
ensure_fontconfig

# ---------------------------------------------------------------------------
# 字体包
# ---------------------------------------------------------------------------
# 当前 fonts.conf 使用 Noto 这套；更纱黑体（ttf-sarasa-gothic）没有启用，
# 需要的话可自行安装：sudo pacman -S ttf-sarasa-gothic
PKGS=(noto-fonts noto-fonts-cjk noto-fonts-emoji ttf-dejavu)

install_packages() {
  (( DO_INSTALL )) || { warn "已跳过字体包安装"; return 0; }

  if ! command -v pacman >/dev/null 2>&1; then
    warn "非 Arch 系系统，未自动安装字体包。请手动确保以下字体存在："
    warn "  Noto Sans / Noto Sans CJK / Noto Color Emoji / DejaVu Sans / Noto Sans Symbols 2"
    return 0
  fi

  local missing=() p
  for p in "${PKGS[@]}"; do
    pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p")
  done

  if (( ${#missing[@]} == 0 )); then
    ok "字体包已齐全：${PKGS[*]}"
    return 0
  fi

  log "需要安装：${missing[*]}"
  if ! command -v sudo >/dev/null 2>&1; then
    warn "未找到 sudo，无法自动安装；请用包管理器手动安装：${missing[*]}"
    return 0
  fi
  if (( ! ASSUME_YES )); then
    local ans
    read -r -p "使用 sudo pacman -S 安装？[y/N] " ans || ans=""
    if [[ ! "$ans" =~ ^[Yy]$ ]]; then
      warn "已跳过安装；如果缺字体，显示会不完整。"
      return 0
    fi
  fi
  run sudo pacman -S --needed --noconfirm "${missing[@]}"
}

# ---------------------------------------------------------------------------
# 本地字体（可选）
# ---------------------------------------------------------------------------
copy_local_fonts() {
  [[ -n "$LOCAL_FONTS_SRC" ]] || return 0
  [[ -d "$LOCAL_FONTS_SRC" ]] || die "--local-fonts 目录不存在：$LOCAL_FONTS_SRC"
  log "复制本地字体：$LOCAL_FONTS_SRC -> $LOCAL_FONT_DIR"
  run mkdir -p "$LOCAL_FONT_DIR"
  run cp -a "$LOCAL_FONTS_SRC"/. "$LOCAL_FONT_DIR"/
}

# ---------------------------------------------------------------------------
# fonts.conf
# ---------------------------------------------------------------------------
write_config() {
  run mkdir -p "$CONFIG_DIR" "$LOCAL_FONT_DIR"

  TMP_CONFIG="$(mktemp)"
  cat > "$TMP_CONFIG" <<'FONTCONF'
<?xml version='1.0'?>
<!DOCTYPE fontconfig SYSTEM 'urn:fontconfig:fonts.dtd'>
<fontconfig>
 <!-- ============================================================
      Noto 全套：Sans / Serif / Mono / CJK / Emoji
      西文 Noto Sans，中文 Noto Sans CJK SC
      按 lang 分派 TC / HK / JP / KR 变体
      写法约定：<alias><prefer> 保序；一条 <match> 只做一次 family 编辑
      ============================================================ -->
 <!-- ============ 1. sans-serif ============ -->
 <alias binding="strong">
  <family>sans-serif</family>
  <prefer>
   <family>Noto Sans</family>
   <family>Noto Sans CJK SC</family>
   <family>Noto Sans CJK TC</family>
   <family>Noto Sans CJK JP</family>
   <family>Noto Sans CJK KR</family>
   <family>Noto Sans Symbols 2</family>
   <family>DejaVu Sans</family>
   <family>Noto Color Emoji</family>
  </prefer>
 </alias>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-tw</string>
  </test>
  <test name="family" qual="any">
   <string>sans-serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK TC</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-hk</string>
  </test>
  <test name="family" qual="any">
   <string>sans-serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK HK</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-mo</string>
  </test>
  <test name="family" qual="any">
   <string>sans-serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK HK</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>ja</string>
  </test>
  <test name="family" qual="any">
   <string>sans-serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK JP</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>ko</string>
  </test>
  <test name="family" qual="any">
   <string>sans-serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK KR</string>
  </edit>
 </match>
 <!-- ============ 2. system-ui: Chromium / Electron ============ -->
 <alias binding="strong">
  <family>system-ui</family>
  <prefer>
   <family>Noto Sans</family>
   <family>Noto Sans CJK SC</family>
   <family>Noto Sans CJK TC</family>
   <family>Noto Sans CJK JP</family>
   <family>Noto Sans CJK KR</family>
   <family>Noto Sans Symbols 2</family>
   <family>DejaVu Sans</family>
   <family>Noto Color Emoji</family>
  </prefer>
 </alias>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-tw</string>
  </test>
  <test name="family" qual="any">
   <string>system-ui</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK TC</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-hk</string>
  </test>
  <test name="family" qual="any">
   <string>system-ui</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK HK</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-mo</string>
  </test>
  <test name="family" qual="any">
   <string>system-ui</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK HK</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>ja</string>
  </test>
  <test name="family" qual="any">
   <string>system-ui</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK JP</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>ko</string>
  </test>
  <test name="family" qual="any">
   <string>system-ui</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans CJK KR</string>
  </edit>
 </match>
 <!-- ============ 3. monospace ============ -->
 <alias binding="strong">
  <family>monospace</family>
  <prefer>
   <family>Noto Sans Mono</family>
   <family>Noto Sans Mono CJK SC</family>
   <family>Noto Sans Mono CJK TC</family>
   <family>Noto Sans Mono CJK JP</family>
   <family>Noto Sans Mono CJK KR</family>
   <family>Noto Sans Symbols 2</family>
   <family>DejaVu Sans Mono</family>
   <family>Noto Color Emoji</family>
  </prefer>
 </alias>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-tw</string>
  </test>
  <test name="family" qual="any">
   <string>monospace</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans Mono CJK TC</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-hk</string>
  </test>
  <test name="family" qual="any">
   <string>monospace</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans Mono CJK HK</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-mo</string>
  </test>
  <test name="family" qual="any">
   <string>monospace</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans Mono CJK HK</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>ja</string>
  </test>
  <test name="family" qual="any">
   <string>monospace</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans Mono CJK JP</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>ko</string>
  </test>
  <test name="family" qual="any">
   <string>monospace</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans Mono CJK KR</string>
  </edit>
 </match>
 <!-- ============ 4. serif ============ -->
 <alias binding="strong">
  <family>serif</family>
  <prefer>
   <family>Noto Serif</family>
   <family>Noto Serif CJK SC</family>
   <family>Noto Serif CJK TC</family>
   <family>Noto Serif CJK JP</family>
   <family>Noto Serif CJK KR</family>
   <family>Noto Sans Symbols 2</family>
   <family>DejaVu Sans</family>
  </prefer>
 </alias>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-tw</string>
  </test>
  <test name="family" qual="any">
   <string>serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Serif CJK TC</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-hk</string>
  </test>
  <test name="family" qual="any">
   <string>serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Serif CJK HK</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>zh-mo</string>
  </test>
  <test name="family" qual="any">
   <string>serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Serif CJK HK</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>ja</string>
  </test>
  <test name="family" qual="any">
   <string>serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Serif CJK JP</string>
  </edit>
 </match>
 <match target="pattern">
  <test compare="contains" name="lang">
   <string>ko</string>
  </test>
  <test name="family" qual="any">
   <string>serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Serif CJK KR</string>
  </edit>
 </match>
 <!-- ============ 5. 西文优先：所有语言下把 Noto Sans 顶到最前 ============ -->
 <!-- 放在语言规则之后执行，因此效果为：Noto Sans 第一，各语言 CJK 变体紧随其后 -->
 <!-- 说明：qual="first" 确保仅当请求的第一个字体就是 Noto 系列时才生效，
      否则会把用户显式指定的字体（如 Caveat、杨任东竹石体）错误地替换为 Noto -->
 <match target="pattern">
  <test name="family" qual="first">
   <string>Noto Sans</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans</string>
  </edit>
 </match>
 <match target="pattern">
  <test name="family" qual="first">
   <string>Noto Serif</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Serif</string>
  </edit>
 </match>
 <match target="pattern">
  <test name="family" qual="first">
   <string>Noto Sans Mono</string>
  </test>
  <edit binding="strong" mode="prepend_first" name="family">
   <string>Noto Sans Mono</string>
  </edit>
 </match>
 <!-- ============ 6. 渲染调优 ============ -->
 <match target="pattern">
  <edit mode="assign" name="hinting">
   <bool>true</bool>
  </edit>
 </match>
 <match target="pattern">
  <edit mode="assign" name="hintstyle">
   <const>hintslight</const>
  </edit>
 </match>
 <match target="pattern">
  <edit mode="assign" name="lcdfilter">
   <const>lcddefault</const>
  </edit>
 </match>
 <match target="pattern">
  <edit mode="assign" name="rgba">
   <const>rgb</const>
  </edit>
 </match>
 <dir>@FONT_DIR@</dir>
 <match target="pattern">
  <edit mode="assign" name="antialias">
   <bool>true</bool>
  </edit>
 </match>
</fontconfig>
FONTCONF

  # 把占位符换成实际字体目录，尊重 XDG_DATA_HOME
  sed -i "s|@FONT_DIR@|$LOCAL_FONT_DIR|" "$TMP_CONFIG"

  if [[ -f "$CONFIG_FILE" ]] && cmp -s "$TMP_CONFIG" "$CONFIG_FILE"; then
    ok "fonts.conf 已是最新，无需改写"
  else
    if [[ -f "$CONFIG_FILE" ]]; then
      local bak="$CONFIG_FILE.bak.$STAMP"
      run cp -a "$CONFIG_FILE" "$bak"
      ok_done "已备份旧配置：$bak"
    fi
    run install -Dm644 "$TMP_CONFIG" "$CONFIG_FILE"
    ok_done "已写入：$CONFIG_FILE"
  fi
}

# ---------------------------------------------------------------------------
# 缓存
# ---------------------------------------------------------------------------
refresh_cache() {
  (( DO_CACHE )) || { warn "已跳过 fc-cache"; return 0; }
  log "刷新字体缓存（字体多时可能需要几十秒）"
  run fc-cache -f
}

# ---------------------------------------------------------------------------
# KDE / GTK 字体
# ---------------------------------------------------------------------------
apply_desktop() {
  (( DO_DESKTOP )) || { warn "已跳过桌面字体设置"; return 0; }

  local kw=""
  kw="$(command -v kwriteconfig6 || command -v kwriteconfig5 || true)"
  if [[ -n "$kw" ]]; then
    log "写入 KDE 字体设置"
    local kdeglobals="${XDG_CONFIG_HOME:-$HOME/.config}/kdeglobals"
    if [[ -f "$kdeglobals" ]]; then
      run cp -a "$kdeglobals" "$kdeglobals.bak.$STAMP"
      ok_done "已备份 KDE 配置：$kdeglobals.bak.$STAMP"
    fi
    local sans='Noto Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1,,0,0'
    local mono='Noto Sans Mono,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1,,0,0'
    local small='Noto Sans,8,-1,5,400,0,0,0,0,0,0,0,0,0,0,1,,0,0'
    local k
    for k in font menuFont toolBarFont activeFont; do
      run "$kw" --file kdeglobals --group General --key "$k" "$sans"
    done
    run "$kw" --file kdeglobals --group General --key fixed "$mono"
    run "$kw" --file kdeglobals --group General --key smallestReadableFont "$small"
    run "$kw" --file kdeglobals --group General --key XftHintStyle hintslight
    run "$kw" --file kdeglobals --group General --key XftSubPixel rgb
    run "$kw" --file kdeglobals --group General --key XftAntialias true

    if (( ! DRY_RUN )) && command -v dbus-send >/dev/null 2>&1; then
      dbus-send --session --type=signal /KGlobalSettings \
        org.kde.KGlobalSettings.notifyChange int32:0 >/dev/null 2>&1 || true
    fi
    ok_done "KDE 字体已写入（部分应用需重新登录后生效）"
  fi

  if command -v gsettings >/dev/null 2>&1; then
    log "写入 GTK 字体设置"
    run gsettings set org.gnome.desktop.interface font-name 'Noto Sans 10' || true
    run gsettings set org.gnome.desktop.interface document-font-name 'Noto Sans 10' || true
    run gsettings set org.gnome.desktop.interface monospace-font-name 'Noto Sans Mono 10' || true
    run gsettings set org.gnome.desktop.interface text-scaling-factor 1.0 || true
    ok_done "GTK 字体已写入"
  fi
}

# ---------------------------------------------------------------------------
# 验证
# ---------------------------------------------------------------------------
check_match() {
  local pattern="$1" expected="$2" got
  got="$(fc-match "$pattern" --format='%{family[0]}' 2>/dev/null || true)"
  if [[ "$got" == "$expected" ]]; then
    ok "$pattern -> $got"
  else
    warn "$pattern -> ${got:-<空>}（期望 $expected）"
  fi
}

verify() {
  log "验证字体匹配"
  check_match "sans-serif" "Noto Sans"
  check_match "sans-serif:lang=zh-cn" "Noto Sans"
  check_match "sans-serif:lang=zh-tw" "Noto Sans CJK TC"
  check_match "sans-serif:lang=zh-hk" "Noto Sans CJK HK"
  check_match "sans-serif:lang=ja" "Noto Sans CJK JP"
  check_match "sans-serif:lang=ko" "Noto Sans CJK KR"
  check_match "serif" "Noto Serif"
  check_match "serif:lang=ja" "Noto Serif CJK JP"
  check_match "monospace" "Noto Sans Mono"
  check_match "system-ui" "Noto Sans"

  local order
  order="$(fc-match -s "sans-serif:lang=zh-cn" --format='%{family[0]}\n' 2>/dev/null | sed -n '1,6p' || true)"
  if grep -qx "Noto Sans Symbols 2" <<<"$order"; then
    ok "符号回退：Noto Sans Symbols 2 在 sans-serif 前 6 位"
  else
    warn "符号回退：Noto Sans Symbols 2 不在 sans-serif 前 6 位"
  fi

  local cp fams
  for cp in 2714 2718; do
    fams="$(fc-list ":charset=$cp" family 2>/dev/null || true)"
    if grep -qi "Noto Sans Symbols 2" <<<"$fams"; then
      ok "U+$cp 有 Noto Sans Symbols 2 字形"
    else
      warn "U+$cp 没有 Noto Sans Symbols 2 字形"
    fi
  done
}

warn_local_fonts() {
  local fams
  fams="$(fc-list --format='%{family}\n' 2>/dev/null || true)"
  if grep -qi "vivo Sans SC L3" <<<"$fams"; then
    ok "vivo Sans SC L3 已安装（CJK 扩展 B–F 补字）"
  else
    warn "未检测到 vivo Sans SC L3：CJK 扩展 B–F 的生僻字可能缺字。"
    warn "它不在官方仓库；从旧系统备份 ~/.local/share/fonts/vivo-sans/ 后运行："
    warn "  bash apply-fonts.sh --local-fonts ~/backup/fonts --no-install"
  fi
}

# ---------------------------------------------------------------------------
# 模式
# ---------------------------------------------------------------------------
check_all() {
  log "检查当前字体环境"
  if command -v pacman >/dev/null 2>&1; then
    local p
    for p in "${PKGS[@]}"; do
      if pacman -Q "$p" >/dev/null 2>&1; then ok "包已安装：$p"; else warn "缺少包：$p"; fi
    done
  fi
  if [[ -f "$CONFIG_FILE" ]]; then
    ok "配置存在：$CONFIG_FILE"
  else
    warn "配置不存在：$CONFIG_FILE"
  fi
  verify
  warn_local_fonts
}

restore_backup() {
  local latest=""
  latest="$(ls -1t "$CONFIG_FILE".bak.* 2>/dev/null | head -n1 || true)"
  [[ -n "$latest" ]] || die "没有找到 $CONFIG_FILE.bak.* 备份"
  log "恢复备份：$latest"
  run install -Dm644 "$latest" "$CONFIG_FILE"
  refresh_cache
  verify
}

# ---------------------------------------------------------------------------
# 主流程
# ---------------------------------------------------------------------------
case "$MODE" in
  check)
    check_all
    ;;
  restore)
    restore_backup
    ;;
  apply)
    log "apply-fonts.sh v$VERSION"
    (( DRY_RUN )) && warn "dry-run：不会修改任何文件"
    install_packages
    copy_local_fonts
    write_config
    refresh_cache
    apply_desktop
    verify
    warn_local_fonts
    printf '\n'
    ok "完成。建议重新登录或重启应用，让所有程序读取新配置。"
    ;;
esac
