# My-Cachyos-Setting

个人 CachyOS / Arch 设置合集，按子目录分发，每个子目录是一份独立的安装方案或脚本。

| 子目录 | 作用 |
| --- | --- |
| [`github-mirror-dl/`](github-mirror-dl/) | 让 `paru` / `makepkg` 构建时从 GitHub 下载源码和发布包走镜像，解决直连只有几十 KB/s 甚至卡死的问题 |
| [`fonts/`](fonts/) | `install.sh` 一行命令引导器 + `apply-fonts.sh`：一键配置 fontconfig / KDE / GTK 的 Noto 字体方案，含中日韩分派与符号回退 |
| [`fluxdown/`](fluxdown/) | FluxDown 下载管理器的安装指引：AUR 一行命令、便携 tar.gz 手动安装、依赖清单 |

---

## github-mirror-dl

### 它解决什么

CachyOS / Arch 的 AUR 包（比如 FluxDown 这类）常把源码或 release 包指向 `github.com` / `codeload.github.com`。
国内直连这些地址经常只有几十 KB/s，`paru -Syu` 看起来就像卡住了。

安装本包后，`makepkg` 发起的 GitHub 下载会优先走镜像（默认 `https://gh-proxy.com/`），
镜像失败或持续过慢时自动回退直连。**所有用户**生效，且不影响你手动 `git push`。

### 要求

- CachyOS 或 Arch Linux（`makepkg` 需支持 `/etc/makepkg.conf.d/` drop-in，即 pacman ≥ 7，现行版本均满足）
- `curl`（基础系统自带）

### 安装

```bash
git clone https://github.com/redsoap-blip/My-Cachyos-Setting.git
cd My-Cachyos-Setting/github-mirror-dl
makepkg -si
```

如果 `sudo` 输密码不方便，可以分两步（`pkexec` 图形授权，注意用绝对路径）：

```bash
makepkg -s
pkexec pacman -U "$PWD"/github-mirror-dl-*.pkg.tar.zst
```

安装后立即生效，**不需要重启或重新登录**。

安装内容：

| 路径 | 作用 |
| --- | --- |
| `/usr/bin/github-mirror-dl` | 下载包装脚本：GitHub 域名走镜像，失败回退直连 |
| `/etc/makepkg.conf.d/10-github-mirror.conf` | 覆盖 `DLAGENTS`；给 makepkg 进程注入 git 源改写 |
| `/usr/share/doc/github-mirror-dl/README.md` | 详细说明 |

> `/etc/makepkg.conf` 不会被修改。makepkg 先读它，再按文件名顺序加载 `/etc/makepkg.conf.d/*.conf`，
> 后加载的 `DLAGENTS` 覆盖先前的值。这样既对所有用户生效，又不会在升级 `pacman` 包时产生 `.pacnew` 冲突。

### 验证

```bash
# 1. 文件就位
pacman -Ql github-mirror-dl

# 2. 查看 makepkg 实际生效的 DLAGENTS
bash -c 'source /etc/makepkg.conf; source /etc/makepkg.conf.d/10-github-mirror.conf; printf "%s\n" "${DLAGENTS[@]}"'
# 应包含: https::/usr/bin/github-mirror-dl %o %u

# 3. 真实下载验证：任取一个 GitHub 源的 AUR 包
mkdir -p /tmp/mirrortest && cd /tmp/mirrortest && paru -G yay-bin
cd yay-bin && makepkg -o
# 输出应出现:  -> 镜像下载: https://gh-proxy.com/https://github.com/...

# 4. 确认没有污染交互式 git
git config --global --get-regexp 'url\..*insteadOf'   # 应无输出
GIT_TRACE=1 git ls-remote https://github.com/octocat/Hello-World.git 2>&1 | grep remote-https
# 应显示 https://github.com/...，而不是 gh-proxy.com
```

参考数据（5.0 MB 的 `yay_13.1.0_x86_64.tar.gz`）：

| | 平均速度 | 耗时 |
| --- | --- | --- |
| 直连 | 67.7 KB/s | 77 s |
| 镜像 | 4.22 MB/s | 1.2 s |

两者 sha256 一致，makepkg 的校验和检查照常执行。

### 自定义镜像

默认只用一个镜像，可配置多个（按顺序尝试，前面的失败自动换下一个）：

```bash
GITHUB_MIRROR="https://gh-proxy.com/ https://ghproxy.net/" makepkg -o
```

想对所有用户长期生效，把下面这行追加到 `/etc/makepkg.conf.d/10-github-mirror.conf` 末尾：

```bash
sudo tee -a /etc/makepkg.conf.d/10-github-mirror.conf >/dev/null <<'EOF'
export GITHUB_MIRROR="https://gh-proxy.com/ https://ghproxy.net/"
EOF
```

### 卸载

```bash
pkexec pacman -R github-mirror-dl   # 或 sudo pacman -R github-mirror-dl
```

会删除 `/usr/bin/github-mirror-dl` 与 `/etc/makepkg.conf.d/10-github-mirror.conf`。
`/etc/makepkg.conf` 自始至终未被改动，删除后 makepkg 自动回到直连，无需还原任何备份。

### 不适用的情况

- 只处理 `github.com`、`codeload.github.com`、`raw.githubusercontent.com`、`release-assets.githubusercontent.com`、`objects.githubusercontent.com`、`gist` 系列；`api.github.com` 与其他站点仍直连。
- `paru` 自身克隆 AUR 仓库走 `aur.archlinux.org`，不在处理范围。
- 镜像返回错误内容时，makepkg 的 sha256 校验会直接失败并中止，不会静默装错包。

---

## fonts/apply-fonts.sh

### 一键安装（新系统）

在普通用户终端里粘贴这一行即可（**不要加 sudo**）：

```bash
curl -fsSL https://raw.githubusercontent.com/redsoap-blip/My-Cachyos-Setting/main/fonts/install.sh | bash
```

引导器会先补上 `fontconfig`，再依次从 GitHub raw / jsDelivr / gh-proxy 下载 `apply-fonts.sh` 到临时文件后执行。
它不会占用 stdin，也不需要你手动 `chmod +x`。

不带任何参数就是完整安装（装缺失字体包 + 写配置 + 刷缓存 + 验证），无需 `--install` 开关。
参数会原样转发给 `apply-fonts.sh`：

```bash
curl -fsSL .../install.sh | bash                        # 完整安装（默认，就是上面那行）
curl -fsSL .../install.sh | bash -s -- --check          # 只检查
curl -fsSL .../install.sh | bash -s -- --dry-run        # 只预览
curl -fsSL .../install.sh | bash -s -- --local-fonts ~/backup/fonts
curl -fsSL .../install.sh | bash -s -- --no-install     # 只写配置，不装包
curl -fsSL .../install.sh | FONTS_REF=<commit> bash     # 固定版本，结果可复现
```

> 想先审阅再执行，可以拆成两步（仍然只粘贴一次）：
> `curl -fsSL .../install.sh -o /tmp/install-fonts.sh && bash /tmp/install-fonts.sh`
>
> `FONTS_REF` 只固定被下载的 `apply-fonts.sh`；要连引导器本身也锁定，请把第一条命令里的 `main` 一并换成同一个 commit。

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
| 必需 | fontconfig（`fc-match` / `fc-cache` / `fc-list`） | 写配置、刷缓存、验证 |
| 可选 | `pacman` + `sudo` | Arch 系自动安装缺失字体包 |
| 可选 | `gsettings` | 写入 GTK 字体 |
| 可选 | `kwriteconfig6` / `kwriteconfig5` | 写入 KDE 字体 |
| 可选 | `dbus-send` | 通知 KDE 配置变更 |

非 Arch 系统也能运行，只是不会自动装包：请自行确认系统里有
`Noto Sans`、`Noto Sans CJK`、`Noto Color Emoji`、`DejaVu Sans`、`Noto Sans Symbols 2`。

### 用法

```bash
cd fonts
chmod +x apply-fonts.sh

./apply-fonts.sh                  # 安装缺失字体包 + 写配置 + 刷缓存 + 验证
./apply-fonts.sh --dry-run        # 只打印将要做什么，不修改任何东西
./apply-fonts.sh --check          # 只检查当前状态
./apply-fonts.sh --restore        # 回滚到最近一次 fonts.conf 备份
./apply-fonts.sh --local-fonts ~/backup/fonts   # 额外导入本地字体到 ~/.local/share/fonts
./apply-fonts.sh --no-install --no-desktop --no-cache   # 只写 fonts.conf
```

不要 `sudo` 整个脚本；需要装包时会自动调用 `sudo`（可用 `-y` 免询问）。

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
