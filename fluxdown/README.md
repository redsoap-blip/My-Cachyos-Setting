# FluxDown 安装指引（CachyOS / Arch）

FluxDown 是 Rust 写的多协议下载管理器（HTTP/FTP/BitTorrent），官方发布包为
`FluxDown-<版本>-linux-x64.tar.gz`。这里记录两种安装方式与本机实测的目录布局。

| 方式 | 适合 | 特点 |
| --- | --- | --- |
| AUR（推荐） | CachyOS / Arch | 由 pacman 记录文件归属，升级卸载干净，desktop / 图标 / 浏览器 Native Messaging / 自启迁移都配好 |
| 便携 tar.gz | 其他发行版、想手动控制 | 需要自己放二进制、建软链、装 desktop 与图标 |

## 方式一：AUR（推荐）

```bash
paru -S --needed zerx-lab-fluxdown-bin
```

装完后应用菜单里会出现 FluxDown，命令行可用 `fluxdown-desktop`、`flux_down`。

## 方式二：便携 tar.gz 手动安装

以下命令按官方发布包的实际文件布局编写，四个二进制**必须放在同一目录**
（程序按 `current_exe` 查找兄弟进程），目录约定为 `/opt/fluxdown`。

```bash
# 1. 解压
tar -xzf FluxDown-<版本>-linux-x64.tar.gz
cd FluxDown-<版本>-linux-x64

# 2. 四个二进制放入 /opt/fluxdown
sudo install -d -m 755 /opt/fluxdown
sudo install -m 755 fluxdown-desktop fluxdown-agent fluxdownd fluxdown_nmh /opt/fluxdown/

# 3. 启动脚本（与 AUR 包一致，--silentStart 用于开机自启转交 agent）
sudo tee /opt/fluxdown/flux_down >/dev/null <<'EOF'
#!/bin/sh
if [ "$1" = "--silentStart" ]; then
    shift
    exec /opt/fluxdown/fluxdown-agent --autostart "$@"
fi
exec /opt/fluxdown/fluxdown-desktop "$@"
EOF
sudo chmod 755 /opt/fluxdown/flux_down

# 4. 在 /usr/bin 建软链
sudo ln -sf /opt/fluxdown/flux_down          /usr/bin/flux_down
sudo ln -sf /opt/fluxdown/fluxdown-desktop   /usr/bin/fluxdown-desktop
sudo ln -sf /opt/fluxdown/fluxdown-agent     /usr/bin/fluxdown-agent

# 5. desktop 文件与图标
sudo install -Dm644 com.fluxdown.app.desktop /usr/share/applications/com.fluxdown.app.desktop
sudo install -Dm644 com.fluxdown.app.png     /usr/share/icons/hicolor/256x256/apps/com.fluxdown.app.png

# 6. 刷新桌面 / 图标 / MIME 缓存
sudo update-desktop-database /usr/share/applications
sudo gtk-update-icon-cache -f /usr/share/icons/hicolor
sudo update-mime-database /usr/share/mime
```

### 可选：浏览器扩展的 Native Messaging

发布包里不带清单文件，AUR 包会额外安装。若要用浏览器扩展接管下载，按需补上：

```bash
sudo install -d /etc/chromium/native-messaging-hosts /etc/opt/chrome/native-messaging-hosts
sudo tee /etc/chromium/native-messaging-hosts/com.fluxdown.nmh.json >/dev/null <<'EOF'
{"name":"com.fluxdown.nmh","description":"FluxDown Native Messaging Host","path":"/opt/fluxdown/fluxdown_nmh","type":"stdio","allowed_origins":["chrome-extension://meleenglfggcmcajknpeeeiobnpfmahc/"]}
EOF
sudo cp /etc/chromium/native-messaging-hosts/com.fluxdown.nmh.json /etc/opt/chrome/native-messaging-hosts/

sudo install -d /usr/lib/mozilla/native-messaging-hosts
sudo tee /usr/lib/mozilla/native-messaging-hosts/com.fluxdown.nmh.json >/dev/null <<'EOF'
{"name":"com.fluxdown.nmh","description":"FluxDown Native Messaging Host","path":"/opt/fluxdown/fluxdown_nmh","type":"stdio","allowed_extensions":["fluxdown@fluxdown.app"]}
EOF
```

### 卸载

```bash
sudo rm -rf /opt/fluxdown
sudo rm -f /usr/bin/flux_down /usr/bin/fluxdown-desktop /usr/bin/fluxdown-agent
sudo rm -f /usr/share/applications/com.fluxdown.app.desktop
sudo rm -f /usr/share/icons/hicolor/256x256/apps/com.fluxdown.app.png
sudo rm -f /etc/chromium/native-messaging-hosts/com.fluxdown.nmh.json \
           /etc/opt/chrome/native-messaging-hosts/com.fluxdown.nmh.json \
           /usr/lib/mozilla/native-messaging-hosts/com.fluxdown.nmh.json
sudo update-desktop-database /usr/share/applications
sudo gtk-update-icon-cache -f /usr/share/icons/hicolor
```

## 依赖

```text
alsa-lib dbus fontconfig freetype2 glibc gtk3 hicolor-icon-theme
libayatana-appindicator libgcc libstdc++ libx11 libxkbcommon
libxkbcommon-x11 vulkan-icd-loader wayland xdotool xdg-utils
```

Arch 系可一次性补齐：

```bash
sudo pacman -S --needed alsa-lib dbus fontconfig freetype2 glibc gtk3 \
  hicolor-icon-theme libayatana-appindicator libgcc libstdc++ libx11 \
  libxkbcommon libxkbcommon-x11 vulkan-icd-loader wayland xdotool xdg-utils
```

## 为什么 Arch 系建议用 AUR 或 .pkg.tar.zst，而不是 tar.gz 覆盖

- **文件归属**：pacman 知道 `/opt/fluxdown/*`、desktop、图标、Native Messaging 清单属于哪个包，
  `pacman -Qo`、升级、`-Rns` 卸载都干净。tar.gz 直接覆盖出来的文件不属于任何包，
  后续 AUR 升级会与手动文件混在一起，出问题难以排查。
- **桌面集成会丢**：tar.gz 只替换二进制时，`com.fluxdown.app.desktop` 的 `Exec`、图标缓存、
  `x-scheme-handler/fluxdown`、`magnet`/`ed2k` 关联不会自动更新，表现为菜单图标丢失、点磁力链接没反应。
- **自启兼容会丢**：旧版自启项用的是 `flux_down --silentStart`，AUR 包通过启动脚本把它转交给
  `fluxdown-agent --autostart`。手动覆盖二进制但没同步这个脚本，开机自启就会静默失效或起成前台窗口。
- **浏览器扩展会断**：NMH 清单里写的是 `/opt/fluxdown/fluxdown_nmh` 绝对路径和扩展 ID，
  手动安装若漏装清单，扩展会提示“未检测到客户端”。
- 若确实想要便携包，也可以在 Arch 上自己打包：把发布包作为 `source=`，生成
  `.pkg.tar.zst` 后用 `sudo pacman -U` 安装，同样能获得上述好处。
