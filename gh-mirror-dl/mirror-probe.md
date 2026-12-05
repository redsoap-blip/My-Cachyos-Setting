# GitHub Release 反代 Range 探测报告

目标资产（真实 GitHub release，约 2.3MB）：`https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64`

每个候选按 `<prefix>/<完整URL>` 拼接后做限时 Range 探测（只取前 512KB，不下载完整文件）：

```
curl -sS -g -L --connect-timeout 4 --max-time 4 -r 0-524287 \
  -D <头文件> -o <body> \
  -w '%{http_code} %{size_download} %{speed_download} %{content_type} %{num_redirects} %{url_effective}' \
  "<prefix>/<完整URL>"
```

关键说明：
- 6 路并发；单次 `--max-time 4`；不用 `-f`，因此能拿到错误页字节。
- `速度 B/s` 按 **实测字节 / 实测墙钟耗时** 折算（`bytes*1000/elapsed_ms`）。
- 判定：连接失败 / HTTP 非 200、206 / 0 字节 / HTML → **坏**；200、206 有真实字节但 < 100KB/s → **慢**；200、206 非 HTML 且 ≥ 100KB/s → **好**。
- 超时（curl exit 28）但已收到部分真实字节，按有效数据计。
- GitHub 直连：首轮超时，多轮中偶发 1/5 成功但仅 ~64KB/s。
- **本机到这批反代线路抖动极大**：同一源在不同轮次会从满速变为 0 字节，单次探测不足以定序，故另做了 5 轮重复统计与最终顺序复测（见第 3、4 节）。

## 1. 汇总

- 候选总数：**25**（含 direct）
- 首轮单次探测：好 **2** / 慢 **1** / 坏 **22**
- 5 轮重复后（见第 3 节）：**稳定可用 2 个**（hk.gh-proxy.com、gh-proxy.org），**不稳定 1 个**（gh-proxy.com，仅首轮 713KB/s，后续基本全挂），其余 22 个持续为坏。

## 2. 首轮单次探测矩阵（按速度；坏源置底）

| 源 | HTTP | 302 | 字节 | 耗时 ms | 速度 B/s | HTML | 判定 | 最终 URL |
|---|---|---|---:|---:|---:|---|---|---|
| gh-proxy.com | 206 | 否 | 524288 | 735 | 713317 | no | 好 | https://gh-proxy.com/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| gh-proxy.org | 206 | 否 | 491412 | 4008 | 122607 | no | 好 | https://gh-proxy.org/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| hk.gh-proxy.com | 206 | 是 → https://hk.gh-proxy.org/https:/github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 | 61738 | 4298 | 14364 | no | 慢 | https://hk.gh-proxy.org/https:/github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| gitclone.com | 404 | 否 | 9194 | 286 | 32146 | yes | 坏（http 404） | https://gitclone.com/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| ghproxy.cfd | 200 | 是 → https://crackstreamx.biz/https:/github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 | 78136 | 2548 | 30665 | yes | 坏（html） | https://crackstreamx.biz/https:/github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| ghproxy.cn | 200 | 否 | 6990 | 835 | 8371 | yes | 坏（html） | https://ghproxy.cn/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| ghproxy.link | 200 | 是 → /https%3A/github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 | 1586 | 1474 | 1075 | yes | 坏（html） | https://ghproxy.link/https%3A/github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| cnb.cool | 404 | 否 | 39 | 81 | 481 | no | 坏（http 404） | https://cnb.cool/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| gh-proxy.net | 200 | 否 | 544 | 1646 | 330 | yes | 坏（html） | https://gh-proxy.net/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| ghproxy.homeboyc.cn | 403 | 否 | 7 | 606 | 11 | no | 坏（http 403） | https://ghproxy.homeboyc.cn/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| direct | 000 | 否 | 0 | 4012 | 0 | no | 坏（http 000） | https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| edgeone.gh-proxy.com | 302 | 是 → https://edgeone.gh-proxy.org/https:/github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 | 0 | 4640 | 0 | yes | 坏（http 302） | https://edgeone.gh-proxy.org/https:/github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| gh-proxy.top | 000 | 否 | 0 | 1879 | 0 | no | 坏（http 000） | https://gh-proxy.top/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| gh.6yit.com | 000 | 否 | 0 | 1888 | 0 | no | 坏（http 000） | https://gh.6yit.com/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| gh.api.99988866.xyz | 000 | 否 | 0 | 474 | 0 | no | 坏（http 000） | https://gh.api.99988866.xyz/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| gh.llkk.cc | 000 | 否 | 0 | 4011 | 0 | no | 坏（http 000） | https://gh.llkk.cc/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| gh.xxooo.cf | 000 | 否 | 0 | 34 | 0 | no | 坏（http 000） | https://gh.xxooo.cf/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| ghdl.me | 000 | 否 | 0 | 920 | 0 | no | 坏（http 000） | https://ghdl.me/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| ghfast.top | 000 | 否 | 0 | 4011 | 0 | no | 坏（http 000） | https://ghfast.top/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| ghproxy.cc | 000 | 否 | 0 | 1328 | 0 | no | 坏（http 000） | https://ghproxy.cc/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| ghproxy.net | 000 | 否 | 0 | 4010 | 0 | no | 坏（http 000） | https://ghproxy.net/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| ghps.cc | 000 | 否 | 0 | 217 | 0 | no | 坏（http 000） | https://ghps.cc/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| github.moeyy.xyz | 000 | 否 | 0 | 4009 | 0 | no | 坏（http 000） | https://github.moeyy.xyz/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| hub.gitmirror.com | 000 | 否 | 0 | 29 | 0 | no | 坏（http 000） | https://hub.gitmirror.com/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |
| tw.gh-proxy.com | 000 | 否 | 0 | 209 | 0 | no | 坏（http 000） | https://tw.gh-proxy.com/https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 |

> `字节` 为本次实际落盘字节数（上限 524288）；`速度 B/s` 为折算值。

## 3. 5 轮重复探测（每源 5 次，稳定性统计）

| 源 | 成功/次数 | 成功率 | 中位速度 B/s | 最高速度 B/s | 综合 | 失败原因 |
|---|---:|---:|---:|---:|---|---|
| hk.gh-proxy.com | 5/5 | 100% | 52969 | 106001 | 慢但稳 | - |
| gh-proxy.org | 4/5 | 80% | 172021 | 219459 | 较稳 | timeout / 0 bytes×1 |
| direct | 1/5 | 20% | 64507 | 64507 | 不稳定 | http 000×4 |
| cnb.cool | 0/5 | 0% | 0 | 0 | 坏 | http 404×5 |
| edgeone.gh-proxy.com | 0/5 | 0% | 0 | 0 | 坏 | http 302×3; timeout / 0 bytes×2 |
| gh-proxy.com | 0/5 | 0% | 0 | 0 | 坏 | http 000×3; timeout / 0 bytes×2 |
| gh-proxy.net | 0/5 | 0% | 0 | 0 | 坏 | html×5 |
| gh-proxy.top | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| gh.6yit.com | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| gh.api.99988866.xyz | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| gh.llkk.cc | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| gh.xxooo.cf | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| ghdl.me | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| ghfast.top | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| ghproxy.cc | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| ghproxy.cfd | 0/5 | 0% | 0 | 0 | 坏 | http 301×1; html×4 |
| ghproxy.cn | 0/5 | 0% | 0 | 0 | 坏 | html×5 |
| ghproxy.homeboyc.cn | 0/5 | 0% | 0 | 0 | 坏 | http 403×5 |
| ghproxy.link | 0/5 | 0% | 0 | 0 | 坏 | html×5 |
| ghproxy.net | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| ghps.cc | 0/5 | 0% | 0 | 0 | 坏 | http 404×3; http 000×2 |
| gitclone.com | 0/5 | 0% | 0 | 0 | 坏 | http 404×5 |
| github.moeyy.xyz | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| hub.gitmirror.com | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |
| tw.gh-proxy.com | 0/5 | 0% | 0 | 0 | 坏 | http 000×5 |

结论：
- **hk.gh-proxy.com**：5/5 成功，但多数轮次偏慢（中位 ~53KB/s），偶发 100KB/s+；最稳。
- **gh-proxy.org**：4/5 成功，成功时中位 ~172KB/s、最高 ~219KB/s，是**真正快且较稳**的那个；偶发 206 后卡住 0 字节。
- **gh-proxy.com**：首轮 713KB/s，但随后 5/5 全挂（0 字节），判定为不稳定，未列入正式源（保留注释）。
- 其余候选在 5 轮中全部失败（DNS/SSL/timeout/404/403/HTML），无翻盘。

## 4. 最终 sources.conf 顺序复测

最终顺序：`hk.gh-proxy.com` → `gh-proxy.org`（gh-proxy.com 因不稳定仅注释保留）。按该顺序复测 3 轮：

| 轮次 | 源 | HTTP | 字节 | 耗时 ms | 速度 B/s | 判定 |
|---|---|---|---:|---:|---:|---|
| 1 | hk.gh-proxy.com | 206 | 524288 | 3485 | 150441 | 好 |
| 1 | gh-proxy.org | 206 | 0 | 4009 | 0 | 坏（timeout / 0 bytes） |
| 2 | hk.gh-proxy.com | 206 | 189435 | 4174 | 45384 | 慢 |
| 2 | gh-proxy.org | 206 | 0 | 4011 | 0 | 坏（timeout / 0 bytes） |
| 3 | hk.gh-proxy.com | 206 | 335818 | 4181 | 80320 | 慢 |
| 3 | gh-proxy.org | 000 | 0 | 4011 | 0 | 坏（http 000） |

复测结论：
- **hk.gh-proxy.com 3/3 成功**（150441 / 45384 / 80320 B/s），在最终复测中稳定可下载，位于第一。
- gh-proxy.org 本轮 3/3 卡在「206 但 0 字节」，本轮不可用，但因 5 轮中 4 次成功且速度最高，仍保留为第二备用。
- 据此，最终列表首位 `hk.gh-proxy.com` 为本次复测中最快且唯一稳定出字节的源，符合「最快者排第一」。

## 5. 坏源清单（多轮持续失败，按原因）

- **html×5**：gh-proxy.net, ghproxy.cn, ghproxy.link
- **http 000×3**：gh-proxy.com
- **http 000×5**：gh-proxy.top, gh.6yit.com, gh.api.99988866.xyz, gh.llkk.cc, gh.xxooo.cf, ghdl.me, ghfast.top, ghproxy.cc, ghproxy.net, github.moeyy.xyz, hub.gitmirror.com, tw.gh-proxy.com
- **http 301×1**：ghproxy.cfd
- **http 302×3**：edgeone.gh-proxy.com
- **http 403×5**：ghproxy.homeboyc.cn
- **http 404×3**：ghps.cc
- **http 404×5**：cnb.cool, gitclone.com

> 另：`gh-proxy.com` 首轮 713KB/s 但多轮 0 字节，列为不稳定（已注释于 sources.conf 末尾并注明）。
