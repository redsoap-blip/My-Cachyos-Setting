# CachyOS 整盘迁移后的旧 SATA 格式化与 NVMe 扩容

本文记录一次真实环境下的收尾操作：

- 系统已从 119.2 GiB SATA SSD 克隆到 238.5 GiB NVMe。
- 确认 NVMe 启动、Btrfs 子卷、快照和引导均正常。
- 将旧 SATA SSD 格式化为独立 ext4 数据盘。
- 将 NVMe 尾部未分配空间扩展进 GPT 分区和 Btrfs。
- 为旧 SATA 配置 `nofail` 自动挂载。

> 本文中的设备名、UUID、型号和序列号来自实际环境。你在自己的机器上操作时，必须重新核对，不要直接照抄设备名。

## 适用环境

- CachyOS / Arch Linux
- GPT 分区表
- Btrfs 多子卷系统
- Limine 引导
- 旧系统盘为 SATA SSD
- 新系统盘为 NVMe SSD
- 另有 Windows 盘或其他数据盘

## 重要提醒

1. **执行 `wipefs`、`mkfs`、`parted resizepart`、`btrfs resize` 前，必须确认设备名。**
2. 旧 SATA 和 NVMe 是整盘克隆关系，因此可能具有相同的：
   - 文件系统 UUID
   - GPT PARTUUID
   - EFI 分区 GUID
   - Btrfs 子卷结构
3. 仅看 UUID、PARTUUID 或启动项名称，不能可靠区分两块盘。必须同时核对：
   - 设备名
   - 型号
   - 容量
   - 序列号
   - 分区结构
   - 挂载结果
4. 如果磁盘上有重要数据，先备份。
5. 扩容 Btrfs 本身通常不需要卸载文件系统，但在 Live USB 中操作更稳妥。
6. 不要对 Windows 数据盘、Live USB 或其他无关磁盘执行格式化。

## 实际磁盘布局

操作前，系统中的磁盘大致如下。

| 设备 | 型号 | 容量 | 用途 |
|---|---|---:|---|
| `/dev/sda` | ADATA SP900 | 119.2G | 旧 SATA 系统盘 |
| `/dev/nvme0n1` | HYV256X3_HXY | 238.5G | 新 NVMe 系统盘 |
| `/dev/nvme1n1` | KIOXIA Windows 盘 | 931.5G | Windows / 数据盘 |
| `/dev/sdb` | USB Disk | 28.9G | CachyOS Live USB |

旧 SATA 的原始分区：

```text
/dev/sda1  4G    FAT32  EFI
/dev/sda2  115.2G Btrfs root
```

NVMe 克隆后的初始分区：

```text
/dev/nvme0n1p1  4G    FAT32  EFI
/dev/nvme0n1p2  115.2G Btrfs root
```

两个系统盘的 EFI 和 Btrfs UUID 相同，这是整盘克隆造成的。

## 一、进入 Live USB 并识别磁盘

### 1. 关机并接好旧 SATA

1. 正常关机。
2. 断电后连接旧 SATA 数据线和电源线。
3. 插入 CachyOS Live USB。
4. 开机并从 Live USB 启动。

普通 SATA 硬盘不支持运行时热插拔。不要在系统运行时直接插拔 SATA 数据线或电源线。

### 2. 查看磁盘

```bash
lsblk -o NAME,SIZE,TYPE,MODEL,SERIAL,FSTYPE,UUID,PARTUUID,MOUNTPOINT
```

重点确认：

- 旧 SATA 是 `ADATA SP900`，容量约 `119.2G`。
- NVMe 是 `HYV256X3_HXY`，容量约 `238.5G`。
- Windows 盘是 `KIOXIA`，不要写入。
- Live USB 是 `USB Disk`，不要写入。

也可以查看完整文件系统签名：

```bash
sudo blkid
```

### 3. 查看旧 SATA 分区表

```bash
sudo parted /dev/sda unit GiB print
```

预期结果类似：

```text
Model: ATA ADATA SP900 (scsi)
Disk /dev/sda: 119GiB
Partition Table: gpt

Number  Start    End      Size     File system  Name  Flags
 1      0.00GiB  4.00GiB  4.00GiB  fat32              boot, esp
 2      4.00GiB  119GiB   115GiB   btrfs        root
```

如果输出中的型号、容量或分区结构不一致，停止操作并重新确认设备名。

## 二、格式化旧 SATA 盘

以下命令会清除旧 SATA 上的全部数据。确认 `/dev/sda` 是旧系统盘后再执行。

### 1. 预览将清除的签名

```bash
sudo wipefs -an /dev/sda
```

如果只看到 GPT、PMBR 相关签名，属于正常现象。`wipefs` 在这里不会列出所有分区内部的文件系统签名。

### 2. 清除分区表签名

```bash
sudo wipefs -a /dev/sda
```

### 3. 建立新的 GPT 分区表

```bash
sudo parted /dev/sda --script mklabel gpt
```

### 4. 创建一个占满整盘的分区

```bash
sudo parted /dev/sda --script mkpart primary ext4 1MiB 100%
```

### 5. 刷新分区表

```bash
sudo partprobe /dev/sda
```

### 6. 确认新分区

```bash
lsblk -o NAME,SIZE,TYPE,FSTYPE,MODEL,MOUNTPOINT /dev/sda
```

此时 `/dev/sda1` 可能仍显示旧的 `vfat` 签名。这是因为旧文件系统签名还残留，不代表新分区已经格式化。

### 7. 格式化为 ext4

```bash
sudo mkfs.ext4 -F -L SATA-DATA /dev/sda1
```

### 8. 检查结果

```bash
lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,UUID,MODEL,MOUNTPOINT /dev/sda
sudo blkid /dev/sda1
```

实际结果类似：

```text
sda1  119.2G  part  ext4  SATA-DATA  3fbc6676-7cb0-493e-aac0-fe0504bb2cd3
```

记录新的 UUID：

```text
3fbc6676-7cb0-493e-aac0-fe0504bb2cd3
```

## 三、扩展 NVMe 分区

在 Live USB 中操作。此时不要挂载 NVMe 的系统子卷。

### 1. 查看 NVMe 分区布局

```bash
sudo parted /dev/nvme0n1 unit GiB print
```

如果出现以下提示：

```text
Warning: Not all of the space available to /dev/nvme0n1 appears to be used,
you can fix the GPT to use all of the space
```

输入：

```text
Fix
```

这只会修正 GPT 磁盘边界，不会扩展分区，也不会改动文件系统数据。

修正后再次查看：

```bash
sudo parted /dev/nvme0n1 unit GiB print
```

预期结构：

```text
Number  Start    End      Size     File system  Name  Flags
 1      0.00GiB  4.00GiB  4.00GiB  fat32              boot, esp
 2      4.00GiB  119GiB   115GiB   btrfs        root
```

### 2. 查看 Btrfs 当前设备大小

```bash
sudo btrfs filesystem show /dev/nvme0n1p2
```

预期类似：

```text
devid    1 size 115.24GiB used 114.02GiB path /dev/nvme0n1p2
```

### 3. 扩展第二个分区到磁盘末尾

```bash
sudo parted /dev/nvme0n1 --script resizepart 2 100%
```

### 4. 刷新分区表

```bash
sudo partprobe /dev/nvme0n1
```

### 5. 确认分区已扩展

```bash
sudo parted /dev/nvme0n1 unit GiB print
lsblk -o NAME,SIZE,TYPE,FSTYPE,UUID,MOUNTPOINT /dev/nvme0n1
```

预期 `nvme0n1p2` 从约 `115 GiB` 扩展到约 `234 GiB`。

### 6. 挂载 Btrfs 顶层子卷

```bash
sudo mkdir -p /mnt/nvme-root
sudo mount -o subvol=/ /dev/nvme0n1p2 /mnt/nvme-root
```

确认挂载的是顶层子卷：

```bash
findmnt /mnt/nvme-root
```

应能看到：

```text
subvolid=5,subvol=/
```

这里不要使用 `subvol=/@`，因为本次只是扩展 Btrfs 设备大小，不进入系统根文件系统。

### 7. 在线扩展 Btrfs

```bash
sudo btrfs filesystem resize max /mnt/nvme-root
```

### 8. 检查扩容结果

```bash
sudo btrfs filesystem show /mnt/nvme-root
df -hT /mnt/nvme-root
```

实际结果类似：

```text
devid    1 size 234.47GiB used 114.02GiB path /dev/nvme0n1p2
```

```text
Filesystem     Type   Size  Used Avail Use% Mounted on
/dev/nvme0n1p2 btrfs  235G   91G  142G  40% /mnt/nvme-root
```

### 9. 卸载并重启

```bash
sudo umount /mnt/nvme-root
```

确认卸载：

```bash
findmnt /mnt/nvme-root
```

没有输出后重启：

```bash
sudo reboot
```

## 四、进入 NVMe 系统并验证

从 NVMe 启动后执行：

```bash
findmnt /
findmnt /boot
df -hT /
sudo btrfs filesystem show /
```

预期：

```text
/      /dev/nvme0n1p2[/@]
/boot  /dev/nvme0n1p1
```

根文件系统容量应显示为约 `235G`，可用空间约 `142G`。

再确认旧 SATA 已被识别为新的 ext4 盘：

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,UUID,MODEL,MOUNTPOINT
```

## 五、配置旧 SATA 自动挂载

以下命令中的 UUID 是示例。请替换为你自己的 `blkid` 输出。

### 1. 创建挂载点

```bash
sudo mkdir -p /mnt/sata-data
```

### 2. 备份 fstab

```bash
sudo cp -a /etc/fstab /etc/fstab.bak.$(date +%Y%m%d%H%M%S)
```

### 3. 写入挂载规则

```bash
echo 'UUID=3fbc6676-7cb0-493e-aac0-fe0504bb2cd3 /mnt/sata-data ext4 defaults,noatime,nofail,x-systemd.device-timeout=10 0 2' | sudo tee -a /etc/fstab
```

字段说明：

- `UUID=...`：旧 SATA 分区的文件系统 UUID。
- `/mnt/sata-data`：挂载点。
- `ext4`：文件系统类型。
- `defaults,noatime`：常规挂载选项，关闭访问时间更新。
- `nofail`：设备不存在或挂载失败时不阻止系统启动。
- `x-systemd.device-timeout=10`：等待设备的最长时间。
- `0 2`：不参与 dump 备份，文件系统检查顺序为 2。

### 4. 刷新 systemd

```bash
sudo systemctl daemon-reload
```

### 5. 测试挂载

```bash
sudo mount /mnt/sata-data
findmnt /mnt/sata-data
```

### 6. 校验 fstab

```bash
sudo findmnt --verify --verbose
```

应看到：

```text
成功，未检测到错误或警告
```

### 7. 开放当前用户读写权限

```bash
sudo chown "$USER:$USER" /mnt/sata-data
```

测试写入：

```bash
touch /mnt/sata-data/.write-test
ls -la /mnt/sata-data
rm /mnt/sata-data/.write-test
```

## 六、安全移除旧 SATA

如果以后需要拔掉旧 SATA：

1. 卸载文件系统：

```bash
sudo umount /mnt/sata-data
```

2. 确认没有进程占用：

```bash
findmnt /mnt/sata-data
```

没有输出后正常关机：

```bash
sudo poweroff
```

3. 断开电源。
4. 如需释放主板残余电量，可长按电源键数秒。
5. 再拔下 SATA 数据线和电源线。

因为 fstab 中配置了 `nofail`，拔掉旧盘后系统仍可正常启动，只是 `/mnt/sata-data` 不会出现。

## 七、常见问题

### 1. 为什么不能只看 UUID 判断系统盘？

整盘克隆会复制 UUID、PARTUUID 和文件系统签名，因此旧 SATA 与 NVMe 可能拥有相同 UUID。必须结合设备名、型号、容量、序列号和当前挂载点判断。

### 2. 为什么 `wipefs -n` 没有显示分区内的文件系统？

`wipefs` 主要显示它能够识别的文件系统签名和分区表签名。GPT、PMBR、FAT32、Btrfs 等信息可能分别位于不同偏移，输出形式不一定完整。最终仍以 `parted`、`blkid` 和 `lsblk` 为准。

### 3. 为什么分区已经扩展，但 `df` 没有变大？

分区扩展只改变分区表，Btrfs 自身的设备大小不会自动同步。还需要挂载 Btrfs 并执行：

```bash
sudo btrfs filesystem resize max /mnt/nvme-root
```

### 4. 扩容 Btrfs 会破坏子卷或快照吗？

正常的在线设备扩容不会删除子卷、快照或数据。但仍建议在操作前确认重要数据已有备份，并确保设备名和分区号正确。

### 5. 为什么不建议在运行中的系统里直接拔 SATA？

普通 SATA 硬盘不支持热插拔。即使系统已经卸载文件系统，也应关机并断电后再拔线。

## 八、最终验证清单

```bash
findmnt /
findmnt /boot
df -hT /
sudo btrfs filesystem show /
lsblk -o NAME,SIZE,FSTYPE,LABEL,UUID,MODEL,MOUNTPOINT
findmnt /mnt/sata-data
sudo findmnt --verify
```

预期结果：

- `/` 位于 NVMe 的 Btrfs 子卷 `@`。
- `/boot` 位于 NVMe 的 FAT32 EFI 分区。
- 根文件系统容量已扩展到 NVMe 分区大小。
- 旧 SATA 显示为 `ext4`，标签为 `SATA-DATA`。
- `/mnt/sata-data` 可正常挂载和写入。
- `fstab` 校验无错误。

> （注：部分内容由豆包 AI 生成）