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

# ---------------------------------------------------------------------------
# 界面语言：FONTS_LANG 可强制指定 zh / en；否则依次看 LC_ALL、LANG。
# zh*（zh_CN / zh_TW / zh_HK / ...）用中文，其余（C / POSIX / 空值 / 其他语言）用英文。
# ---------------------------------------------------------------------------
_ui_locale="${FONTS_LANG:-${LC_ALL:-${LANG:-}}}"
_ui_locale="${_ui_locale,,}"
_ui_locale="${_ui_locale//-/_}"
case "$_ui_locale" in
  zh|zh_*) UI_LANG="zh" ;;
  *)       UI_LANG="en" ;;
esac
unset _ui_locale

declare -A T
if [[ "$UI_LANG" == "zh" ]]; then
  T[usage]="$(cat <<'USAGE'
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
)"
  T[arg_local_fonts_needs_dir]="--local-fonts 需要一个目录"
  T[unknown_arg]="未知参数: %s（用 --help 查看用法）"
  T[noninteractive]="非交互模式：自动确认安装"
  T[menu_title]="请选择操作："
  T[menu_1]="  1) 完整应用（装包 + 写配置 + 刷缓存 + 验证）"
  T[menu_2]="  2) 只检查当前状态"
  T[menu_3]="  3) 预览（dry-run，不修改）"
  T[menu_4]="  4) 恢复最近一次备份"
  T[menu_5]="  5) 退出"
  T[menu_prompt]="请输入选项 [1-5]: "
  T[menu_backup]="即将备份：%s -> %s.bak.%s"
  T[menu_confirm_warn]="原配置会保留为 .bak.%s，确认后才会写入新配置。"
  T[menu_confirm_prompt]="确认应用？[y/N] "
  T[menu_cancelled]="已取消，未做任何修改。"
  T[menu_exit]="已退出。"
  T[menu_invalid]="无效选择：%s，请输入 1-5"
  T[root_die]="请用普通用户运行，不要 sudo 整个脚本；脚本会在需要时装包时调用 sudo。"
  T[fc_missing_check]="缺少 fontconfig；--check 模式不会安装"
  T[fc_installing]="缺少 fontconfig，正在安装"
  T[fc_sudo_fail]="无法获取 sudo 权限，请手动安装 fontconfig。"
  T[fc_missing_match]="安装后仍找不到 fc-match。"
  T[fc_missing_cache]="安装后仍找不到 fc-cache。"
  T[fc_missing_die]="缺少 fontconfig（fc-match / fc-cache），请先安装。"
  T[pkg_skipped]="已跳过字体包安装"
  T[nonarch]="非 Arch 系系统，未自动安装字体包。请手动确保以下字体存在："
  T[font_list]="  Noto Sans / Noto Sans CJK / Noto Color Emoji / DejaVu Sans / Noto Sans Symbols 2"
  T[pkg_complete]="字体包已齐全：%s"
  T[pkg_need]="需要安装：%s"
  T[pkg_no_sudo]="未找到 sudo，无法自动安装；请用包管理器手动安装：%s"
  T[pkg_prompt]="使用 sudo pacman -S 安装？[y/N] "
  T[pkg_skip]="已跳过安装；如果缺字体，显示会不完整。"
  T[local_dir_missing]="--local-fonts 目录不存在：%s"
  T[local_copy]="复制本地字体：%s -> %s"
  T[config_up_to_date]="fonts.conf 已是最新，无需改写"
  T[config_backed_up]="已备份旧配置：%s"
  T[config_written]="已写入：%s"
  T[cache_skipped]="已跳过 fc-cache"
  T[cache_refresh]="刷新字体缓存（字体多时可能需要几十秒）"
  T[desktop_skipped]="已跳过桌面字体设置"
  T[kde_writing]="写入 KDE 字体设置"
  T[kde_backed_up]="已备份 KDE 配置：%s"
  T[kde_done]="KDE 字体已写入（部分应用需重新登录后生效）"
  T[gtk_writing]="写入 GTK 字体设置"
  T[gtk_done]="GTK 字体已写入"
  T[check_match_empty]="<空>"
  T[check_match_fail]="%s -> %s（期望 %s）"
  T[verify_title]="验证字体匹配"
  T[symbol_ok]="符号回退：Noto Sans Symbols 2 在 sans-serif 前 6 位"
  T[symbol_fail]="符号回退：Noto Sans Symbols 2 不在 sans-serif 前 6 位"
  T[glyph_ok]="U+%s 有 Noto Sans Symbols 2 字形"
  T[glyph_fail]="U+%s 没有 Noto Sans Symbols 2 字形"
  T[vivo_ok]="vivo Sans SC L3 已安装（CJK 扩展 B–F 补字）"
  T[vivo_fail1]="未检测到 vivo Sans SC L3：CJK 扩展 B–F 的生僻字可能缺字。"
  T[vivo_fail2]="它不在官方仓库；从旧系统备份 ~/.local/share/fonts/vivo-sans/ 后运行："
  T[vivo_fail3]="  bash apply-fonts.sh --local-fonts ~/backup/fonts --no-install"
  T[check_title]="检查当前字体环境"
  T[pkg_installed]="包已安装：%s"
  T[pkg_missing]="缺少包：%s"
  T[config_exists]="配置存在：%s"
  T[config_missing]="配置不存在：%s"
  T[restore_no_backup]="没有找到 %s.bak.* 备份"
  T[restore_title]="恢复备份：%s"
  T[dryrun_notice]="dry-run：不会修改任何文件"
  T[done]="完成。建议重新登录或重启应用，让所有程序读取新配置。"

  T[conf_header]="$(cat <<'CONF_COMMENT'
 <!-- ============================================================
      Noto 全套：Sans / Serif / Mono / CJK / Emoji
      西文 Noto Sans，中文 Noto Sans CJK SC
      按 lang 分派 TC / HK / JP / KR 变体
      写法约定：<alias><prefer> 保序；一条 <match> 只做一次 family 编辑
      ============================================================ -->
CONF_COMMENT
)"
  T[conf_s1]=' <!-- ============ 1. sans-serif ============ -->'
  T[conf_s2]=' <!-- ============ 2. system-ui: Chromium / Electron ============ -->'
  T[conf_s3]=' <!-- ============ 3. monospace ============ -->'
  T[conf_s4]=' <!-- ============ 4. serif ============ -->'
  T[conf_s5]="$(cat <<'CONF_COMMENT'
 <!-- ============ 5. 西文优先：所有语言下把 Noto Sans 顶到最前 ============ -->
 <!-- 放在语言规则之后执行，因此效果为：Noto Sans 第一，各语言 CJK 变体紧随其后 -->
 <!-- 说明：qual="first" 确保仅当请求的第一个字体就是 Noto 系列时才生效，
      否则会把用户显式指定的字体（如 Caveat、杨任东竹石体）错误地替换为 Noto -->
CONF_COMMENT
)"
  T[conf_s6]=' <!-- ============ 6. 渲染调优 ============ -->'
else
  T[usage]="$(cat <<'USAGE'
apply-fonts.sh — restore current fontconfig / KDE / GTK font settings

Works on: CachyOS / Arch Linux (other distros: config only, no package install)

Usage:
  bash apply-fonts.sh                 # show a menu first; full apply asks for confirmation before writing
  bash apply-fonts.sh -y              # skip the menu and apply directly (install + config + cache + verify)
  bash apply-fonts.sh --dry-run       # only print what would be done, change nothing
  bash apply-fonts.sh --check         # only check current status, change nothing
  bash apply-fonts.sh --restore       # restore the most recent fonts.conf backup
  bash apply-fonts.sh --local-fonts ~/backup/fonts
                                   # also copy local fonts from the backup to ~/.local/share/fonts
  bash apply-fonts.sh --no-install --no-desktop --no-cache
                                   # only write fonts.conf

By default a selection menu is shown; -y or an explicit mode (--check / --dry-run / --restore) skips it.
With no TTY (piped / non-interactive) it behaves as -y and will not block.

Note: do not run the whole script with sudo; it calls sudo itself when packages need installing.

Options:
  --dry-run          print actions only, change nothing
  --check            check only, change nothing
  --restore          restore the most recent fonts.conf backup
  --local-fonts DIR  copy local fonts from DIR into ~/.local/share/fonts
  --no-install       skip font package installation
  --no-desktop       skip KDE / GTK font settings
  --no-cache         skip fc-cache -f
  -y, --yes          skip the menu and apply; do not ask before installing either
  -h, --help         show this help
USAGE
)"
  T[arg_local_fonts_needs_dir]="--local-fonts requires a directory"
  T[unknown_arg]="unknown argument: %s (use --help for usage)"
  T[noninteractive]="Non-interactive mode: auto-confirming installation"
  T[menu_title]="Please choose an action:"
  T[menu_1]="  1) Full apply (install packages + write config + refresh cache + verify)"
  T[menu_2]="  2) Check current status only"
  T[menu_3]="  3) Preview (dry-run, no changes)"
  T[menu_4]="  4) Restore the most recent backup"
  T[menu_5]="  5) Exit"
  T[menu_prompt]="Enter your choice [1-5]: "
  T[menu_backup]="About to back up: %s -> %s.bak.%s"
  T[menu_confirm_warn]="The original config will be kept as .bak.%s; nothing is written until you confirm."
  T[menu_confirm_prompt]="Apply? [y/N] "
  T[menu_cancelled]="Cancelled; no changes were made."
  T[menu_exit]="Exited."
  T[menu_invalid]="Invalid choice: %s, please enter 1-5"
  T[root_die]="Run as a normal user; do not run the whole script with sudo. It calls sudo itself when installing packages."
  T[fc_missing_check]="fontconfig is missing; --check will not install it"
  T[fc_installing]="fontconfig is missing; installing it now"
  T[fc_sudo_fail]="Could not obtain sudo privileges; install fontconfig manually."
  T[fc_missing_match]="fc-match still not found after installation."
  T[fc_missing_cache]="fc-cache still not found after installation."
  T[fc_missing_die]="fontconfig is missing (fc-match / fc-cache); please install it first."
  T[pkg_skipped]="Skipped font package installation"
  T[nonarch]="Non-Arch system: font packages were not installed automatically. Please make sure these fonts exist:"
  T[font_list]="  Noto Sans / Noto Sans CJK / Noto Color Emoji / DejaVu Sans / Noto Sans Symbols 2"
  T[pkg_complete]="Font packages already complete: %s"
  T[pkg_need]="Need to install: %s"
  T[pkg_no_sudo]="sudo not found; cannot install automatically. Please install manually: %s"
  T[pkg_prompt]="Install with sudo pacman -S? [y/N] "
  T[pkg_skip]="Installation skipped; some glyphs may be missing."
  T[local_dir_missing]="--local-fonts directory does not exist: %s"
  T[local_copy]="Copying local fonts: %s -> %s"
  T[config_up_to_date]="fonts.conf is already up to date; no rewrite needed"
  T[config_backed_up]="Backed up old config: %s"
  T[config_written]="Wrote: %s"
  T[cache_skipped]="Skipped fc-cache"
  T[cache_refresh]="Refreshing font cache (may take a while with many fonts)"
  T[desktop_skipped]="Skipped desktop font settings"
  T[kde_writing]="Writing KDE font settings"
  T[kde_backed_up]="Backed up KDE config: %s"
  T[kde_done]="KDE fonts written (some apps need a re-login to pick them up)"
  T[gtk_writing]="Writing GTK font settings"
  T[gtk_done]="GTK fonts written"
  T[check_match_empty]="<empty>"
  T[check_match_fail]="%s -> %s (expected %s)"
  T[verify_title]="Verifying font matches"
  T[symbol_ok]="Symbol fallback: Noto Sans Symbols 2 is in the top 6 of sans-serif"
  T[symbol_fail]="Symbol fallback: Noto Sans Symbols 2 is not in the top 6 of sans-serif"
  T[glyph_ok]="U+%s has a Noto Sans Symbols 2 glyph"
  T[glyph_fail]="U+%s has no Noto Sans Symbols 2 glyph"
  T[vivo_ok]="vivo Sans SC L3 is installed (CJK Extension B-F coverage)"
  T[vivo_fail1]="vivo Sans SC L3 not detected; rare characters in CJK Extensions B-F may be missing."
  T[vivo_fail2]="It is not in the official repos; back up ~/.local/share/fonts/vivo-sans/ from the old system, then run:"
  T[vivo_fail3]="  bash apply-fonts.sh --local-fonts ~/backup/fonts --no-install"
  T[check_title]="Checking current font environment"
  T[pkg_installed]="Package installed: %s"
  T[pkg_missing]="Package missing: %s"
  T[config_exists]="Config exists: %s"
  T[config_missing]="Config missing: %s"
  T[restore_no_backup]="No %s.bak.* backup found"
  T[restore_title]="Restoring backup: %s"
  T[dryrun_notice]="dry-run: no files will be modified"
  T[done]="Done. Log out or restart your apps so they pick up the new config."

  T[conf_header]="$(cat <<'CONF_COMMENT'
 <!-- ============================================================
      Full Noto set: Sans / Serif / Mono / CJK / Emoji
      Noto Sans for Western text, Noto Sans CJK SC for Chinese
      TC / HK / JP / KR variants dispatched by lang
      Convention: <alias><prefer> keeps order; one <match> edits family once
      ============================================================ -->
CONF_COMMENT
)"
  T[conf_s1]=' <!-- ============ 1. sans-serif ============ -->'
  T[conf_s2]=' <!-- ============ 2. system-ui: Chromium / Electron ============ -->'
  T[conf_s3]=' <!-- ============ 3. monospace ============ -->'
  T[conf_s4]=' <!-- ============ 4. serif ============ -->'
  T[conf_s5]="$(cat <<'CONF_COMMENT'
 <!-- ============ 5. Prefer Western fonts: put Noto Sans first for all languages ============ -->
 <!-- Runs after the language rules, so Noto Sans comes first and the CJK variants follow -->
 <!-- Note: qual="first" makes this apply only when the requested first family is a Noto font;
      otherwise explicitly requested fonts (e.g. Caveat or a decorative CJK font) would be replaced by Noto -->
CONF_COMMENT
)"
  T[conf_s6]=' <!-- ============ 6. Rendering tweaks ============ -->'
fi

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
  printf '%s\n' "${T[usage]}"
}

# ---------------------------------------------------------------------------
# 参数
# ---------------------------------------------------------------------------
while (( $# )); do
  case "$1" in
    --dry-run)      DRY_RUN=1 ;;
    --check)        MODE="check" ;;
    --restore)      MODE="restore" ;;
    --local-fonts)  LOCAL_FONTS_SRC="${2:?${T[arg_local_fonts_needs_dir]}}"; shift ;;
    --no-install)   DO_INSTALL=0 ;;
    --no-desktop)   DO_DESKTOP=0 ;;
    --no-cache)     DO_CACHE=0 ;;
    -y|--yes)       ASSUME_YES=1 ;;
    -h|--help)      usage; exit 0 ;;
    *)              die "$(printf "${T[unknown_arg]}" "$1")" ;;
  esac
  shift
done

# 管道 / 非交互运行时没有 tty 可以询问，默认按 -y 处理
if [[ ! -t 0 ]] && (( ! ASSUME_YES )); then
  ASSUME_YES=1
  warn "${T[noninteractive]}"
fi

# 交互菜单：默认运行先选模式，选"完整应用"再显示备份路径并二次确认
startup_menu() {
  local choice ans
  while true; do
    printf '\n'
    log "${T[menu_title]}"
    printf '%s\n' "${T[menu_1]}" "${T[menu_2]}" "${T[menu_3]}" "${T[menu_4]}" "${T[menu_5]}"
    read -r -p "${T[menu_prompt]}" choice || { printf '\n'; exit 0; }
    case "$choice" in
      1)
        log "$(printf "${T[menu_backup]}" "$CONFIG_FILE" "$CONFIG_FILE" "$STAMP")"
        warn "$(printf "${T[menu_confirm_warn]}" "$STAMP")"
        read -r -p "${T[menu_confirm_prompt]}" ans || ans=""
        if [[ "$ans" =~ ^[Yy]$ ]]; then
          return 0
        fi
        log "${T[menu_cancelled]}"
        exit 0
        ;;
      2) MODE="check"; return 0 ;;
      3) DRY_RUN=1; return 0 ;;
      4) MODE="restore"; return 0 ;;
      5) log "${T[menu_exit]}"; exit 0 ;;
      *) warn "$(printf "${T[menu_invalid]}" "$choice")" ;;
    esac
  done
}

if [[ "$MODE" == "apply" ]] && (( ! ASSUME_YES )) && (( ! DRY_RUN )) && [[ -t 0 ]]; then
  startup_menu
fi

if [[ $EUID -eq 0 ]]; then
  die "${T[root_die]}"
fi

# fontconfig 是硬性依赖；Arch 系缺了就自己装，不留给用户猜
ensure_fontconfig() {
  if command -v fc-match >/dev/null 2>&1 && command -v fc-cache >/dev/null 2>&1; then
    return 0
  fi
  if [[ "$MODE" == "check" ]]; then
    warn "${T[fc_missing_check]}"
    return 0
  fi
  if command -v pacman >/dev/null 2>&1 && command -v sudo >/dev/null 2>&1; then
    log "${T[fc_installing]}"
    if (( ! DRY_RUN )); then
      sudo -v || die "${T[fc_sudo_fail]}"
      run sudo pacman -S --needed --noconfirm fontconfig
      command -v fc-match >/dev/null 2>&1 || die "${T[fc_missing_match]}"
      command -v fc-cache >/dev/null 2>&1 || die "${T[fc_missing_cache]}"
    fi
    return 0
  fi
  die "${T[fc_missing_die]}"
}
ensure_fontconfig

# ---------------------------------------------------------------------------
# 字体包
# ---------------------------------------------------------------------------
# 当前 fonts.conf 使用 Noto 这套；更纱黑体（ttf-sarasa-gothic）没有启用，
# 需要的话可自行安装：sudo pacman -S ttf-sarasa-gothic
PKGS=(noto-fonts noto-fonts-cjk noto-fonts-emoji ttf-dejavu)

install_packages() {
  (( DO_INSTALL )) || { warn "${T[pkg_skipped]}"; return 0; }

  if ! command -v pacman >/dev/null 2>&1; then
    warn "${T[nonarch]}"
    warn "${T[font_list]}"
    return 0
  fi

  local missing=() p
  for p in "${PKGS[@]}"; do
    pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p")
  done

  if (( ${#missing[@]} == 0 )); then
    ok "$(printf "${T[pkg_complete]}" "${PKGS[*]}")"
    return 0
  fi

  log "$(printf "${T[pkg_need]}" "${missing[*]}")"
  if ! command -v sudo >/dev/null 2>&1; then
    warn "$(printf "${T[pkg_no_sudo]}" "${missing[*]}")"
    return 0
  fi
  if (( ! ASSUME_YES )); then
    local ans
    read -r -p "${T[pkg_prompt]}" ans || ans=""
    if [[ ! "$ans" =~ ^[Yy]$ ]]; then
      warn "${T[pkg_skip]}"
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
  [[ -d "$LOCAL_FONTS_SRC" ]] || die "$(printf "${T[local_dir_missing]}" "$LOCAL_FONTS_SRC")"
  log "$(printf "${T[local_copy]}" "$LOCAL_FONTS_SRC" "$LOCAL_FONT_DIR")"
  run mkdir -p "$LOCAL_FONT_DIR"
  run cp -a "$LOCAL_FONTS_SRC"/. "$LOCAL_FONT_DIR"/
}

# ---------------------------------------------------------------------------
# fonts.conf
# ---------------------------------------------------------------------------
write_config() {
  run mkdir -p "$CONFIG_DIR" "$LOCAL_FONT_DIR"

  TMP_CONFIG="$(mktemp)"
  cat > "$TMP_CONFIG" <<FONTCONF
<?xml version='1.0'?>
<!DOCTYPE fontconfig SYSTEM 'urn:fontconfig:fonts.dtd'>
<fontconfig>
${T[conf_header]}
${T[conf_s1]}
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
${T[conf_s2]}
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
${T[conf_s3]}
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
${T[conf_s4]}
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
${T[conf_s5]}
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
${T[conf_s6]}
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
    ok "${T[config_up_to_date]}"
  else
    if [[ -f "$CONFIG_FILE" ]]; then
      local bak="$CONFIG_FILE.bak.$STAMP"
      run cp -a "$CONFIG_FILE" "$bak"
      ok_done "$(printf "${T[config_backed_up]}" "$bak")"
    fi
    run install -Dm644 "$TMP_CONFIG" "$CONFIG_FILE"
    ok_done "$(printf "${T[config_written]}" "$CONFIG_FILE")"
  fi
}

# ---------------------------------------------------------------------------
# 缓存
# ---------------------------------------------------------------------------
refresh_cache() {
  (( DO_CACHE )) || { warn "${T[cache_skipped]}"; return 0; }
  log "${T[cache_refresh]}"
  run fc-cache -f
}

# ---------------------------------------------------------------------------
# KDE / GTK 字体
# ---------------------------------------------------------------------------
apply_desktop() {
  (( DO_DESKTOP )) || { warn "${T[desktop_skipped]}"; return 0; }

  local kw=""
  kw="$(command -v kwriteconfig6 || command -v kwriteconfig5 || true)"
  if [[ -n "$kw" ]]; then
    log "${T[kde_writing]}"
    local kdeglobals="${XDG_CONFIG_HOME:-$HOME/.config}/kdeglobals"
    if [[ -f "$kdeglobals" ]]; then
      run cp -a "$kdeglobals" "$kdeglobals.bak.$STAMP"
      ok_done "$(printf "${T[kde_backed_up]}" "$kdeglobals.bak.$STAMP")"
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
    ok_done "${T[kde_done]}"
  fi

  if command -v gsettings >/dev/null 2>&1; then
    log "${T[gtk_writing]}"
    run gsettings set org.gnome.desktop.interface font-name 'Noto Sans 10' || true
    run gsettings set org.gnome.desktop.interface document-font-name 'Noto Sans 10' || true
    run gsettings set org.gnome.desktop.interface monospace-font-name 'Noto Sans Mono 10' || true
    run gsettings set org.gnome.desktop.interface text-scaling-factor 1.0 || true
    ok_done "${T[gtk_done]}"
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
    warn "$(printf "${T[check_match_fail]}" "$pattern" "${got:-${T[check_match_empty]}}" "$expected")"
  fi
}

verify() {
  log "${T[verify_title]}"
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
    ok "${T[symbol_ok]}"
  else
    warn "${T[symbol_fail]}"
  fi

  local cp fams
  for cp in 2714 2718; do
    fams="$(fc-list ":charset=$cp" family 2>/dev/null || true)"
    if grep -qi "Noto Sans Symbols 2" <<<"$fams"; then
      ok "$(printf "${T[glyph_ok]}" "$cp")"
    else
      warn "$(printf "${T[glyph_fail]}" "$cp")"
    fi
  done
}

warn_local_fonts() {
  local fams
  fams="$(fc-list --format='%{family}\n' 2>/dev/null || true)"
  if grep -qi "vivo Sans SC L3" <<<"$fams"; then
    ok "${T[vivo_ok]}"
  else
    warn "${T[vivo_fail1]}"
    warn "${T[vivo_fail2]}"
    warn "${T[vivo_fail3]}"
  fi
}

# ---------------------------------------------------------------------------
# 模式
# ---------------------------------------------------------------------------
check_all() {
  log "${T[check_title]}"
  if command -v pacman >/dev/null 2>&1; then
    local p
    for p in "${PKGS[@]}"; do
      if pacman -Q "$p" >/dev/null 2>&1; then
        ok "$(printf "${T[pkg_installed]}" "$p")"
      else
        warn "$(printf "${T[pkg_missing]}" "$p")"
      fi
    done
  fi
  if [[ -f "$CONFIG_FILE" ]]; then
    ok "$(printf "${T[config_exists]}" "$CONFIG_FILE")"
  else
    warn "$(printf "${T[config_missing]}" "$CONFIG_FILE")"
  fi
  verify
  warn_local_fonts
}

restore_backup() {
  local latest=""
  latest="$(ls -1t "$CONFIG_FILE".bak.* 2>/dev/null | head -n1 || true)"
  [[ -n "$latest" ]] || die "$(printf "${T[restore_no_backup]}" "$CONFIG_FILE")"
  log "$(printf "${T[restore_title]}" "$latest")"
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
    (( DRY_RUN )) && warn "${T[dryrun_notice]}"
    install_packages
    copy_local_fonts
    write_config
    refresh_cache
    apply_desktop
    verify
    warn_local_fonts
    printf '\n'
    ok "${T[done]}"
    ;;
esac
