# My-Cachyos-Setting

个人 CachyOS / Arch 设置合集，按子目录分发，每个子目录是一份独立的安装方案或脚本。

| 子目录 | 作用 |
| --- | --- |
| [`gh-mirror-dl/`](gh-mirror-dl/) | 2.0.1：文件下载并行探测选源 + git+https 前缀回退，解决 GitHub 直连慢/卡死 |
| [`fonts/`](fonts/) | `install.sh` 一行命令引导器 + `apply-fonts.sh`：一键配置 fontconfig / KDE / GTK 的 Noto 字体方案，含中日韩分派与符号回退 |
| [`fluxdown/`](fluxdown/) | FluxDown 下载管理器的安装指引：AUR 一行命令、便携 tar.gz 手动安装、依赖清单 |

---

## gh-mirror-dl

系统级 makepkg GitHub 下载加速（2.0.1）：文件下载并行探测选源，`git+https` 走前缀回退。所有用户生效，不影响手动 `git push`。

### 它解决什么

CachyOS / Arch 的 AUR 包常把源码或 release 包指向 `github.com` / `codeload.github.com`，国内直连往往只有几十 KB/s。安装后，makepkg 发起的 GitHub 下载会对所有候选源做并行短探测、选实测最快者；中途明显降速时重新探测并从断点续传。`git+https` 的 VCS 源也只拦截 makepkg 进程，按测速顺序试前缀，失败回退直连。

### 要求

- CachyOS 或 Arch Linux（`makepkg` 需支持 `/etc/makepkg.conf.d/` drop-in，即 pacman ≥ 7，现行版本均满足）
- 依赖：`bash`、`curl`、`gawk`、`git`

### 安装

```bash
git clone https://github.com/redsoap-blip/My-Cachyos-Setting.git
cd My-Cachyos-Setting/gh-mirror-dl && makepkg -si
gh-speedtest --set        # 可选：初始化 git 前缀顺序；文件下载本身每次都会探测
```

若旧包 `github-mirror-dl` 仍在，先 `sudo pacman -R github-mirror-dl` 再装，避免两层 DLAGENTS。安装后立即生效，无需重启或重新登录。

安装内容：

| 路径 | 作用 |
| --- | --- |
| `/usr/bin/gh-dl` | http/https 文件下载：并行探测、选最快、降速重探测、跨源续传 |
| `/usr/bin/gh-speedtest` | 对 `/etc/gh-mirror/sources.conf` 测速，`--set` 写运行时顺序缓存 |
| `/usr/lib/gh-mirror/bin/git` | 只给 makepkg 用的 git+https shim（按测速顺序试前缀，失败回退直连） |
| `/etc/gh-mirror/sources.conf` | 源列表：`名称 前缀`，`direct -` 表示直连 |
| `/etc/makepkg.conf.d/10-gh-mirror.conf` | 覆盖 http/https DLAGENTS，并把 git shim 加进 makepkg 的 PATH |

> `/etc/makepkg.conf` 不会被修改。makepkg 先读它，再按文件名顺序加载 `/etc/makepkg.conf.d/*.conf`，后加载的 `DLAGENTS` 覆盖先前的值，升级 `pacman` 时不会产生 `.pacnew` 冲突。

### 行为要点

- 文件下载：每次并行探测 3.5 秒 / 512KB，慢但能读到真实字节的源仍参与排序；HTTP 错误、空响应、HTML 错误页、连接失败、超时零字节才判坏。
- 中途降速：低于该源探测速度 30% 或 20KB/s 下限并持续 5 秒，重新探测剩余源，从当前断点续传切换；最终大小不符或 HTML 会清除重下。
- git shim 只影响 makepkg：VCS 源不走 DLAGENTS，drop-in 把 shim 目录放到 makepkg 进程的 PATH 最前面，用户手动 git 不受影响；克隆成功后把 `remote.origin.url` 改回原始 URL。
- 合并 `GIT_CONFIG_*`：shim 在已有 `GIT_CONFIG_COUNT` 基础上追加，不覆盖调用方注入的 git 配置。

### 安全策略

- 只有「https 源码 + 有校验值（非 SKIP）」才允许走镜像；镜像内容校验失败会清理，并只用直连重试一次。
- 校验值为 `SKIP`、无校验信息、明文 `http://` 源码、URL 或参数带凭据（token / 签名等）都只走直连，并在日志写明原因，日志中的凭据会脱敏。
- git shim 同样只对「钉死 commit（pinned）」的 VCS 源启用镜像；未钉 commit、明文 http、带凭据一律直连。
- `git://` 与 SSH 源不做改写。

### 验证

```bash
# 1. 文件就位
pacman -Ql gh-mirror-dl

# 2. 查看 makepkg 实际生效的 DLAGENTS
bash -c 'source /etc/makepkg.conf; source /etc/makepkg.conf.d/10-gh-mirror.conf; printf "%s\n" "${DLAGENTS[@]}"'
# 应包含: https::/usr/bin/gh-dl -o %o %u

# 3. 真实下载验证：任取一个 GitHub 源的 AUR 包
mkdir -p /tmp/mirrortest && cd /tmp/mirrortest && paru -G yay-bin
cd yay-bin && makepkg -o
# 日志应出现并行探测结果、选中的源与下载进度

# 4. 确认没有污染交互式 git
git config --global --get-regexp 'url\..*insteadOf'   # 应无输出
GIT_TRACE=1 git ls-remote https://github.com/octocat/Hello-World.git 2>&1 | grep remote-https
# 应显示 https://github.com/...，而不是反代前缀
```

### 卸载

```bash
sudo pacman -R gh-mirror-dl
```

pacman 会删除本包拥有的 `/usr/bin`、`/usr/lib/gh-mirror`、`/etc/gh-mirror` 和 drop-in；该 drop-in 未列入 `backup=`，不会留下 `.pacsave`。用户运行时缓存（`$XDG_RUNTIME_DIR/gh-mirror-<uid>`）不是系统配置，注销/重启后自动消失。

### 已知边界

- `git+https` 的前缀能力取决于反代是否支持 Git smart HTTP；不支持会自动回退直连。
- `git://` 和 SSH 源不做改写。
- `paru` 自身克隆 AUR 仓库走 `aur.archlinux.org`，不在处理范围。
- 镜像返回错误内容时，makepkg 的 sha256 校验会直接失败并中止，不会静默装错包。

---

## fonts/apply-fonts.sh

### 一键安装（新系统）

在普通用户终端里粘贴即可（**不要加 sudo**）。

**安装方法一**（直接下载脚本）：

```bash
curl -fsSL https://raw.githubusercontent.com/redsoap-blip/My-Cachyos-Setting/main/fonts/apply-fonts.sh -o /tmp/apply-fonts.sh && bash /tmp/apply-fonts.sh
```

**安装方法二**（国内 raw 不通时用，带镜像回退）：

```bash
curl -fsSL https://raw.githubusercontent.com/redsoap-blip/My-Cachyos-Setting/main/fonts/install.sh | bash
```

运行后会先出现菜单，选"完整应用"会显示备份路径并二次确认；想跳过菜单直接应用，在命令末尾加 `-y`。
脚本会按需自动安装 `fontconfig` 和缺失字体包，没有 `--install` 开关。

引导器支持参数转发：

```bash
curl -fsSL .../install.sh | bash -s -- --check
curl -fsSL .../install.sh | bash -s -- --dry-run
curl -fsSL .../install.sh | bash -s -- --local-fonts ~/backup/fonts
curl -fsSL .../install.sh | bash -s -- --no-install
curl -fsSL .../install.sh | FONTS_REF=<commit> bash
```

> `FONTS_REF` 只固定引导器下载的脚本；短命令想固定版本，把 URL 里的 `main` 换成同一个 commit。

### 它做什么

把当前用户的 fontconfig 字体方案一键设为「Noto 全家桶 + 中日韩分派」：

- 西文 `Noto Sans` / `Noto Serif` / `Noto Sans Mono`；
- 中文按 `lang` 自动分派 `Noto Sans CJK SC / TC / HK / JP / KR`（含 `zh-tw`、`zh-hk`、`zh-mo`、`ja`、`ko`）；
- 缺字形时回退 `Noto Sans Symbols 2`（✔ ✘ 等符号）与 `DejaVu`；
- 附带 `hinting` / `hintstyle` / `lcdfilter` / `rgba` 渲染参数；
- 可选地同步 KDE（`kdeglobals`）与 GTK（`gsettings`）字体，并执行 `fc-cache -f`。

所有改动都在当前用户目录（`~/.config`），不碰系统文件；改前自动备份为 `*.bak.<时间戳>`。

### 依赖

| 类型 | 组件 | 用途 |
| --- | --- | --- |
| 必需 | fontconfig（`fc-match` / `fc-cache` / `fc-list`） | 写配置、刷缓存、验证；Arch 系缺失时自动安装 |
| 可选 | `pacman` + `sudo` | Arch 系自动安装缺失字体包 |
| 可选 | `gsettings` | 写入 GTK 字体 |
| 可选 | `kwriteconfig6` / `kwriteconfig5` | 写入 KDE 字体 |
| 可选 | `dbus-send` | 通知 KDE 配置变更 |

非 Arch 系统也能运行，只是不会自动装包：请自行确认系统里有
`Noto Sans`、`Noto Sans CJK`、`Noto Color Emoji`、`DejaVu Sans`、`Noto Sans Symbols 2`。

### 用法（已下载脚本）

从 GitHub 点 **Download raw file** 保存后直接运行即可，无需 clone，也无需 `chmod +x`：

```bash
bash ~/Downloads/apply-fonts.sh                  # 先显示菜单，选完整应用后确认再执行
bash ~/Downloads/apply-fonts.sh --dry-run        # 只打印将要做什么，不修改任何东西
bash ~/Downloads/apply-fonts.sh --check          # 只检查当前状态
bash ~/Downloads/apply-fonts.sh --restore        # 回滚到最近一次 fonts.conf 备份
bash ~/Downloads/apply-fonts.sh --local-fonts ~/backup/fonts   # 额外导入本地字体到 ~/.local/share/fonts
bash ~/Downloads/apply-fonts.sh --no-install --no-desktop --no-cache   # 只写 fonts.conf
```

加 `-y` 可跳过菜单直接应用。不要 `sudo` 整个脚本；需要装包时会自动调用 `sudo`（`-y` 同时免询问）。

### 注意

- 改前备份：`fonts.conf`、`kdeglobals` 都会生成 `*.bak.<时间戳>`，`--restore` 可一键回滚 `fonts.conf`。
- KDE 字号固定为 10（最小可读字号 8），属于作者偏好；要改字号编辑脚本里的 `sans` / `mono` / `small` 变量即可。
- 脚本会提示缺少 `vivo Sans SC L3`（CJK 扩展 B–F 生僻字，不在官方仓库），只影响生僻字，不影响常规显示。
- 字体目录取自 `XDG_DATA_HOME`（默认 `~/.local/share/fonts`），自定义过该变量的环境也能正确写入。
- 生效方式：重新登录，或重启正在运行的应用。

---

## fluxdown/ —— FluxDown 安装指引

FluxDown 是多协议下载管理器（HTTP/FTP/BitTorrent）。CachyOS / Arch 上推荐用 AUR：

```bash
paru -S --needed zerx-lab-fluxdown-bin
```

非 Arch 系统或想手动部署，可以下载官方 `FluxDown-<版本>-linux-x64.tar.gz`，把四个二进制和
启动脚本放进 `/opt/fluxdown`，再建 `/usr/bin` 软链、安装 desktop 与图标并刷新缓存。

完整步骤、依赖清单、浏览器扩展的 Native Messaging 配置，以及
**为什么 Arch 系不建议用 tar.gz 覆盖安装（会丢自启与桌面集成）**，见
[`fluxdown/README.md`](fluxdown/README.md)。

---

## 许可

MIT，见 [LICENSE](LICENSE)。
