# github-mirror-dl

让 **makepkg / paru** 在构建软件包时，把 GitHub 上的源码包、release 附件、codeload 归档
自动改为从镜像（默认 `gh-proxy.com`）下载；镜像失败或速度过低时自动回退直连。

- 系统级：装一次，机器上**所有用户**的 `paru -Syu` / `makepkg` 立即生效。
- 只改下载方向：不写 `~/.gitconfig`、不写 `/etc/gitconfig`，你手动 `git push` 完全不受影响。
- 不修改 pacman 拥有的 `/etc/makepkg.conf`，通过 `/etc/makepkg.conf.d/` drop-in 生效。
- 卸载即完全还原：删除本包的两个文件即可，无残留、无需恢复备份。

## 为什么卡

直连 `github.com` / `codeload.github.com` 在国内经常只有几十 KB/s 甚至长时间挂起，
AUR 包的 `source=()` 正好命中这些地址，于是 `paru -Syu` 看起来像卡死。

## 安装

在本目录执行（需要管理员权限）：

```bash
makepkg -si
```

若 `sudo` 要输密码不方便，也可以分两步：

```bash
makepkg -s
pkexec pacman -U "$PWD/github-mirror-dl-1.0.0-1-any.pkg.tar.zst"   # 图形授权；需绝对路径
```

安装后无需重启、无需重新登录。

### 装了什么

| 路径 | 作用 |
| --- | --- |
| `/usr/bin/github-mirror-dl` | 下载包装脚本（DLAGENT），镜像优先 + 直连回退 |
| `/etc/makepkg.conf.d/10-github-mirror.conf` | 覆盖 `DLAGENTS`，并给 makepkg 进程注入 git 镜像改写 |
| `/usr/share/doc/github-mirror-dl/README.md` | 本说明 |

`/etc/makepkg.conf` **没有被修改**：makepkg 会先读它，再按文件名顺序加载
`/etc/makepkg.conf.d/*.conf`，后加载的 `DLAGENTS` 覆盖先前的值。这样既能对所有用户生效，
又不会在 pacman 升级 `pacman` 包时产生 `.pacnew` 冲突。

## 验证

```bash
# 1. 看文件是否就位
pacman -Ql github-mirror-dl

# 2. 看 makepkg 实际使用的 DLAGENTS 是否指向包装脚本
bash -c 'source /etc/makepkg.conf; source /etc/makepkg.conf.d/10-github-mirror.conf; printf "%s\n" "${DLAGENTS[@]}"'

# 3. 真实构建一次：任意源的 GitHub 包（只下载，不安装）
mkdir -p /tmp/mirrortest && cd /tmp/mirrortest
paru -G yay-bin            # 取一个真实 AUR 包的 PKGBUILD
cd yay-bin && makepkg -o   # 应看到 "-> 镜像下载: https://gh-proxy.com/..."

# 4. 确认交互式 git 未被改写
git config --global --get-regexp 'url\..*insteadOf'   # 应无输出
GIT_TRACE=1 git ls-remote https://github.com/octocat/Hello-World.git 2>&1 | grep remote-https
# 输出里应是 https://github.com/... 而不是 gh-proxy.com
```

实测参考（5.0 MB 的 `yay_13.1.0_x86_64.tar.gz`）：

| | 平均速度 | 耗时 |
| --- | --- | --- |
| 直连 | 67.7 KB/s | 77 s |
| 镜像 | 4.22 MB/s | 1.2 s |

两者 sha256 一致，校验和由 makepkg 照常验证。

## 自定义镜像

镜像前缀默认 `https://gh-proxy.com/`（实测可用且最快）。可以按顺序配置多个，前者失败自动尝试后者：

```bash
GITHUB_MIRROR="https://gh-proxy.com/ https://ghproxy.net/" makepkg -o
# 对所有用户长期生效，则写进 /etc/makepkg.conf.d/10-github-mirror.conf 末尾：
# export GITHUB_MIRROR="https://gh-proxy.com/ https://ghproxy.net/"
```

## 卸载

```bash
pkexec pacman -R github-mirror-dl   # 或 sudo pacman -R github-mirror-dl
```

删除 `/usr/bin/github-mirror-dl` 和 `/etc/makepkg.conf.d/10-github-mirror.conf` 即完成还原，
`/etc/makepkg.conf` 自始至终未被改动。

## 兼容性说明

- 依赖 `makepkg` 的 `makepkg.conf.d` drop-in 支持（pacman ≥ 7，CachyOS/Arch 现行版本均满足）。
  若在更老的系统上安装，`makepkg` 不会读取该 drop-in，此时可手动在 `/etc/makepkg.conf`
  末尾追加同样的 `DLAGENTS` 与 `GIT_CONFIG_*` 行；**改前先备份**：

  ```bash
  sudo cp -a /etc/makepkg.conf /etc/makepkg.conf.bak
  # 还原：sudo cp -a /etc/makepkg.conf.bak /etc/makepkg.conf
  ```

- 只覆盖 `github.com`、`codeload.github.com`、`raw.githubusercontent.com`、
  `release-assets.githubusercontent.com`、`objects.githubusercontent.com`、`gist` 系列域名；
  其他地址（`api.github.com`、非 GitHub 站点）仍走直连。
- `paru` 自身的 AUR 仓库克隆走 `aur.archlinux.org`，不在本包处理范围内。
- 镜像返回内容错误时，makepkg 的 sha256 校验会直接失败并中止，不会静默装错文件。
