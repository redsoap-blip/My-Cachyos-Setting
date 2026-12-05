#!/usr/bin/env bash
# =============================================================================
# install.sh — 全新系统上的一行命令引导器
#
# 粘贴到终端即可完成设置：
#   curl -fsSL https://raw.githubusercontent.com/redsoap-blip/My-Cachyos-Setting/main/fonts/install.sh | bash
#
# 参数会原样转发给 apply-fonts.sh，例如：
#   curl -fsSL .../install.sh | bash -s -- --check
#   curl -fsSL .../install.sh | bash -s -- --local-fonts ~/backup/fonts
#
# 可用 FONTS_REF 指定分支 / tag / commit，默认 main：
#   curl -fsSL .../install.sh | FONTS_REF=<commit> bash
#
# 注意：不要用 sudo 运行；需要权限时脚本自己调用 sudo。
# =============================================================================
set -euo pipefail

REPO="redsoap-blip/My-Cachyos-Setting"
REF="${FONTS_REF:-main}"
SCRIPT_PATH="fonts/apply-fonts.sh"
TMP="$(mktemp /tmp/apply-fonts.XXXXXX.sh)"
trap 'rm -f "$TMP"' EXIT

die() { printf '  ✗ %s\n' "$*" >&2; exit 1; }
log() { printf '==> %s\n' "$*"; }

(( EUID == 0 )) && die "请用普通用户运行，不要 sudo 整个命令。"

command -v curl >/dev/null 2>&1 || die "缺少 curl，请先安装。"

# fontconfig 与字体包的安装由 apply-fonts.sh 自己处理。
# 依次尝试：GitHub raw -> jsDelivr -> gh-proxy
log "下载 apply-fonts.sh（REF=$REF）"
for url in \
  "https://raw.githubusercontent.com/$REPO/$REF/$SCRIPT_PATH" \
  "https://cdn.jsdelivr.net/gh/$REPO@$REF/$SCRIPT_PATH" \
  "https://gh-proxy.com/https://raw.githubusercontent.com/$REPO/$REF/$SCRIPT_PATH"; do
  if curl -fsSL --connect-timeout 8 --max-time 60 "$url" -o "$TMP" \
     && [[ $(wc -c <"$TMP") -gt 1000 ]] \
     && head -n1 "$TMP" | grep -q '^#!/usr/bin/env bash'; then
    break
  fi
done
head -n1 "$TMP" | grep -q '^#!/usr/bin/env bash' || die "三条下载线路都失败了，请检查网络或 FONTS_REF。"

# 必须用「文件」而不是管道执行：这样内层脚本的 stdin 仍是终端，
# 交互与 sudo 都正常；默认会先显示菜单，想跳过菜单可自行传 -y，其余参数原样转发。
bash "$TMP" "$@"
