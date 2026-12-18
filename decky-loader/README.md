# Decky Loader 更新脚本（CachyOS / Arch）

`decky-loader-update` 用来更新 SteamDeckHomebrew/decky-loader（Steam 的 `plugin_loader` 服务）。
自动查询 GitHub 最新 release，经 FluxDown 本地 aria2 兼容 JSON-RPC 下载 `PluginLoader`，
校验 size 与 sha256 后安装；启动失败自动回滚到原版本。也可以手动指定已下载的文件离线安装。

| 模式 | 说明 |
| --- | --- |
| 自动（默认） | 取 latest release 元数据，投递下载任务到 FluxDown，完成后校验并安装 |
| 手动（`--manual`） | 自己用 FluxDown / 浏览器下好文件，脚本自动发现或按路径指定，校验后安装 |

## 安装

```bash
install -Dm755 decky-loader-update ~/.local/bin/decky-loader-update
```

## 用法

```bash
decky-loader-update                  # 自动模式：检查更新并安装
decky-loader-update --check          # 只查询版本/更新状态，不改动任何东西
decky-loader-update --manual         # 手动模式：自动发现 ~/Downloads 里最新的 PluginLoader*
decky-loader-update --manual FILE    # 手动模式：指定文件
decky-loader-update --dry-run        # 只下载+校验，不碰服务（可与自动/手动模式组合）
decky-loader-update --force          # 版本相同也重新安装
decky-loader-update --help           # 显示帮助
```

普通用户运行即可，脚本内部按需调用 `sudo`；**不要直接用 root 运行**。

### 环境变量

| 变量 | 默认值 | 作用 |
| --- | --- | --- |
| `FLUXDOWN_RPC` | `http://127.0.0.1:17800/jsonrpc` | FluxDown 本地 JSON-RPC 地址 |
| `FLUXDOWN_WAIT_SECS` | `900` | 自动模式等待下载完成的超时秒数 |

## 依赖

| 类型 | 组件 | 用途 |
| --- | --- | --- |
| 必需 | `bash`、`curl`、`python3`、`sha256sum`、`stat`、`systemctl` | 解析 release 元数据、校验、控制服务 |
| 必需 | `sudo` | 写入二进制、systemd 单元与启停服务 |
| 可选 | FluxDown 本地 JSON-RPC | 自动模式投递下载任务；不可用时退回打印直链 + `xdg-open` |
| 可选 | `xdg-open` | 交互终端里唤起下载 |

## 安装逻辑

1. 校验下载文件：size 与 sha256 必须与官方 release 元数据一致，否则拒绝安装；
2. 备份当前二进制、`.loader.version` 与 systemd 单元到 `~/homebrew/backups/<时间戳>/`；
3. 停 `plugin_loader` 服务，写入新二进制与版本号；
4. systemd 单元优先取官方 `dist/plugin_loader-release.service`，下载失败或内容无效（空文件 / 缺 `ExecStart`）时使用内置兜底单元；
5. `daemon-reload`、`enable`、`start`，并做健康检查；任一步失败自动回滚到备份版本并尝试恢复服务；
6. 需要时创建 `~/.steam/steam/.cef-enable-remote-debugging`（Decky 注入 CEF 调试端口用）。

## 涉及路径

| 路径 | 作用 |
| --- | --- |
| `~/homebrew/services/PluginLoader` | 被更新的二进制 |
| `~/homebrew/services/.loader.version` | 已安装版本记录 |
| `/etc/systemd/system/plugin_loader.service` | systemd 单元 |
| `~/homebrew/backups/<时间戳>/` | 每次安装前的备份（二进制、版本、单元） |
| `~/Downloads/PluginLoader*` | 手动模式查找下载文件的目录 |

`~/homebrew/plugins/` 里的插件目录不会被改动。

## 说明

- 自动模式经 FluxDown 下载时，文件名会变成 `PluginLoader-<版本>` 之类的形式，
  避免 FluxDown 把文件名中的点当成扩展名而在重名时追加 ` (1)`。
- 自动模式若 FluxDown RPC 不可用或投递/下载失败，会打印直链与校验值并以退出码 3 结束，不会改动现有服务；
  下载完成后执行 `decky-loader-update --manual` 即可继续安装。
- 手动模式仍会联网获取最新 release 元数据用于核对 size 与 digest，网络不可用时无法校验，脚本会直接退出。
- 回滚不会删除备份目录，确认新版本正常后可自行清理 `~/homebrew/backups/`。
