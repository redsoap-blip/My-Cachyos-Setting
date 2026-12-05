# gh-mirror-dl 2.0.1

系统级 makepkg GitHub 下载加速。安装后：

| 路径 | 作用 |
|---|---|
| `/usr/bin/gh-dl` | http/https 文件下载：并行探测、选最快、降速重探测、跨源续传 |
| `/usr/bin/gh-speedtest` | 对 `/etc/gh-mirror/sources.conf` 测速，`--set` 写运行时顺序缓存 |
| `/usr/lib/gh-mirror/bin/git` | 只给 makepkg 用的 git+https shim（按测速顺序试前缀，失败回直连） |
| `/etc/gh-mirror/sources.conf` | 源列表：`名称 前缀`，`direct -` 表示直连 |
| `/etc/makepkg.conf.d/10-gh-mirror.conf` | 覆盖 http/https DLAGENTS，并把 git shim 加进 makepkg 的 PATH |

## 安装

```bash
makepkg -si
gh-speedtest --set        # 可选：初始化 git 前缀顺序；文件下载本身每次都会探测
```

## 行为

- 文件下载：每次并行探测 3.5 秒/512KB，慢但能读到真实字节的源仍参与排序；
  HTTP 错误、空响应、HTML 错误页、连接失败、超时零字节才判坏。
- 中途降速：低于该源探测速度 30% 或 20KB/s 下限并持续 5 秒，重新探测剩余源，
  从当前断点续传切换；最终大小不符或 HTML 会清除重下。
- git+https：只影响 makepkg 的 VCS 源；按 `gh-speedtest --set` 的顺序试前缀，
  第一个源失败重试一次，再回退直连；克隆后把 `remote.origin.url` 改回原始 URL。
- 合并 `GIT_CONFIG_*`：shim 在已有 `GIT_CONFIG_COUNT` 基础上追加，不覆盖调用方配置。

## 回滚

```bash
sudo pacman -R gh-mirror-dl
```

pacman 会删除本包拥有的 `/usr/bin`、`/usr/lib/gh-mirror`、`/etc/gh-mirror`
和 drop-in；`/etc/makepkg.conf.d/10-gh-mirror.conf` 未列入 `backup=`，不会留下
`.pacsave`。用户运行时缓存（`$XDG_RUNTIME_DIR/gh-mirror-<uid>`）不是系统配置，
注销/重启后自动消失。

## 已知边界

- `git+https` 的前缀能力取决于反代是否支持 Git smart HTTP；不支持会自动回退直连。
- `git://` 和 SSH 源不做改写。
