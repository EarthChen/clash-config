# 方案 B：让 mihomo 接管系统 DNS（不开 Clash 时自动回退公司 DHCP DNS）

目标
- 开 Clash：系统 DNS = mihomo（127.0.0.2:53），境外域名走加密 DoH（查询不带中国 DNS），公司域名走公司内网 DNS（飞连在线时）。
- 不开 Clash：自动还原 DHCP DNS（公司网络下就是公司自己的 DNS），能正常上网；不追求防泄露。

## 已实测的事实

| 事实 | 证据 |
| --- | --- |
| 当前 en0 DHCP 下发 DNS = 192.168.1.1 | `ipconfig getpacket en0` → `domain_name_server {192.168.1.1}`。这是当前所在网络，**不是**公司网络的 DNS，所以不写死地址 |
| `networksetup` 改 Wi-Fi DNS 不需要 sudo | 以 uid=501 执行 `networksetup -setdnsservers "Wi-Fi" 127.0.0.2` → exit=0，读回 127.0.0.2，已还原 `Empty` |
| 127.0.0.2 不能直接绑 | 之前 `socket.bind(('127.0.0.2',5353))` → `OSError: [Errno 49] Can't assign requested address`，需 lo0 别名 |
| 飞连的 stub 占 127.0.0.1:53 | `scutil --dns` resolver #1 = 127.0.0.1 (utun8, order 102400)，优先于 en0 的 192.168.1.1（order 202000） |
| mihomo 核心由 root 服务运行 | 进程 `/Library/Application Support/clash-verge-service/cores/verge-mihomo`（PID 43335）；控制 socket `/var/run/clash-verge-service/users/501/verge-mihomo.sock`（API 调用成功） |
| `lsof` 看不到 root 进程端口 | 非 root 执行 `lsof -iTCP:7897` 无输出 → 探测用 `pgrep` 而不是端口 |

## 步骤 1：lo0 别名

```bash
sudo ifconfig lo0 alias 127.0.0.2/32
ifconfig lo0 | grep 127.0.0.2     # 验证
```

重启后失效。持久化（可选，需 root 写 /Library/LaunchDaemons）：
`/Library/LaunchDaemons/local.lo0-alias.plist`
```xml
<plist version="1.0"><dict>
  <key>Label</key><string>local.lo0-alias</string>
  <key>ProgramArguments</key><array>
    <string>/sbin/ifconfig</string><string>lo0</string><string>alias</string><string>127.0.0.2/32</string>
  </array>
  <key>RunAtLoad</key><true/>
</dict></plist>
```
```bash
sudo chown root:wheel /Library/LaunchDaemons/local.lo0-alias.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/local.lo0-alias.plist
```

## 步骤 2：改 mihomo 配置

文件（三处，必须一致）：
- 主 profile：`/Users/earthchen/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/profiles/mBhtAwIRqrnJ.yaml`
- 生成物：同目录 `config.yaml`、`clash-verge.yaml`（启动时被重写；profile 是权威来源）

改动清单：
1. `dns` 段新增 `listen: 127.0.0.2:53`
2. `enhanced-mode: fake-ip` → `redir-host`
   - 原因：B 不劫持流量（不开 TUN、不开系统代理）。fake-ip 下系统 DNS 会给浏览器 198.18.x.x 假 IP，而流量到不了 mihomo → 全断网。
   - `fake-ip-range`、`fake-ip-filter` 在 redir-host 下不再使用，可删；`+.momo.com` 等条目留着也无害。
3. `nameserver-policy`：
   - `'geosite:private': ['system']` → `['223.5.5.5']`
     - 原因：Wi-Fi DNS 设为 127.0.0.2 后 `/etc/resolv.conf` 会变成 127.0.0.2，`system` 会指向 mihomo 自己 → 自环。
   - 三个公司域名 `127.0.0.1:53` **保留**（飞连在线时用它的内网 stub；不开飞连时这三个域名解析失败，符合「不在公司就不需要内网」的预期）。
4. 可选：让 DNS 上游也从公司出口出去（而不是走机场节点）
   - `respect-rules: true` 下，DNS 上游连接按规则走。不加规则时 1.1.1.1 会命中 `Match → 🔰 选择节点`，即 DoH 查询从机场节点出去。
   - 想让 DNS 也走公司出口，在 rules 顶部加：
     `IP-CIDR,1.1.1.1/32,DIRECT,no-resolve`、`IP-CIDR,8.8.8.8/32,DIRECT,no-resolve`
   - 两种都不含中国 DNS，区别只是查询从哪里出去。

生效流程（避免被应用启动时覆盖）：
```bash
pkill -f "/Applications/Clash Verge.app/Contents/MacOS/clash-verge"
sleep 2
# 改上述文件
open -a "Clash Verge"
```

## 步骤 3：系统 DNS 自动切换

`~/bin/dns-mode-apply.sh`：
```sh
#!/bin/sh
set -eu
SVC="Wi-Fi"
cur=$(networksetup -getdnsservers "$SVC" 2>/dev/null || true)
if pgrep -f "cores/verge-mihomo" >/dev/null 2>&1; then
  case "$cur" in *127.0.0.2*) exit 0 ;; esac          # 已经是目标状态，不做写入
  networksetup -setdnsservers "$SVC" 127.0.0.2
else
  case "$cur" in *"There aren't any DNS Servers set"*) exit 0 ;; esac
  networksetup -setdnsservers "$SVC" Empty            # 回退 DHCP（公司 DNS 自动生效）
fi
```
```bash
chmod +x ~/bin/dns-mode-apply.sh
```

`~/Library/LaunchAgents/local.dnsmode.plist`：
```xml
<plist version="1.0"><dict>
  <key>Label</key><string>local.dnsmode</string>
  <key>ProgramArguments</key><array><string>/Users/earthchen/bin/dns-mode-apply.sh</string></array>
  <key>StartInterval</key><integer>5</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardErrorPath</key><string>/tmp/dns-mode-apply.err</string>
</dict></plist>
```
```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.dnsmode.plist
```
说明：用 LaunchAgent（用户会话）而不是 LaunchDaemon（root），因为 networksetup 以普通管理员用户执行已验证成功；每 5 秒轮询一次，只在状态不一致时写入。

## 步骤 4：验证清单

1. Clash 关着：`networksetup -getdnsservers Wi-Fi` → `There aren't any DNS Servers set on Wi-Fi.`；`dig +short example.com` 有答案（走公司 DHCP DNS）
2. 启动 Clash，等 ≤5 秒：`networksetup -getdnsservers Wi-Fi` → `127.0.0.2`；`scutil --dns` 中 en0 服务解析器 = 127.0.0.2
3. `dig +short example.com` → 返回真实公网 IP（**不能**是 198.18.x.x）
4. `dig +short @127.0.0.2 www.google.com` 有答案；`curl -s https://www.cloudflare.com/cdn-cgi/trace | grep -E "^ip=|^loc="` → 出口仍是公司出口
5. mihomo 日志无监听/绑定错误（用 API 建一次查询：`/dns/query?name=example.com&type=A`）
6. 飞连开着时：`scutil --dns` resolver #1 仍为 127.0.0.1（飞连优先）；`dig +short www.momo.com` → 内网 IP

## 回滚

```bash
networksetup -setdnsservers "Wi-Fi" Empty
sudo ifconfig lo0 -alias 127.0.0.2
launchctl bootout gui/$(id -u) ~/Library/LaunchAgents/local.dnsmode.plist
# 配置恢复：/Users/earthchen/tmp/clash-test/backup-20261227-1733/（建议本次执行前再备份一份）
```

## 风险与取舍

- mihomo 崩溃/退出时，≤5 秒内自动还原 DHCP → 能上网，保护消失（符合「不开 Clash 不关心泄露」）。
- fake-ip → redir-host：mihomo 不再返回假 IP，将来若改回 TUN 模式需要重新评估（当前 TUN 关闭，不影响）。
- Clash 启动后最多 5 秒才切 DNS，这段窗口用明文 DHCP DNS。
- 公司域名 policy 指向 127.0.0.1:53，不开飞连时解析失败（预期行为）。
- 公司 DNS 地址不写死：回退靠清空 Wi-Fi DNS 走 DHCP，公司换 DNS 不用改配置。

## 补充实测结论（2026-12-27 18:2x，外网 + 飞连在线，mihomo v1.19.35）

1. **`dhcp://en0` 可用**（macOS 实测，mihomo v1.19.35）：`nameserver-policy` 里只写 `['dhcp://en0']` 时，`hiwifi.com` 返回 `111.132.45.x`（与直接问 DHCP DNS `192.168.1.1` 一致；对照：`223.5.5.5` → `106.38.254.x`，`1.1.1.1`（经节点）→ `124.193.244.x`，`8.8.8.8`（经节点）→ `223.111.27.x`）；`localhost` → `127.0.0.1`、`ts.net` → `76.76.21.21`、`plex.direct` → `0.0.0.0`、`local.adguard.org` → `94.140.14.247` 均与 `192.168.1.1` 一致；`foo.local / local / lan / internal / example / test / invalid` → NXDOMAIN。
2. **同一 nameserver 数组内的多条解析器是「并发竞速、先到先得」，不是按顺序回退**（纠正 18:2x 的错误结论；mihomo issue #3296 作者核对源码：「`ExchangeContext()` 调用 `batchExchange()`；后者并发查询且接受 NXDOMAIN 响应」）：
   - 早先观察 `'en.wikipedia.org': ['127.0.0.9:53', 'dhcp://en0']`（前者无人监听、连接被拒）→ 得到 DHCP 的答案，只说明「不应答的那条不参与竞争」，不能区分顺序还是并发。
   - `'+.momo.com': ['127.0.0.1:53', 'dhcp://en0']` 里本地 stub 连赢 9 次、`momo.com` 在 stub 答 NODATA 时也不换 → 并发下本地 stub 先到先得，与观察一致。
   - **竞速会带来意外赢家**：`'geosite:private': ['dhcp://en0', '223.5.5.5']` 时，重启后第一次查 `hiwifi.com`（已清缓存）返回了 `223.5.5.5` 的 `106.38.254.x`（公网抢答）；之后同一配置连续 5 次都返回 DHCP 的 `111.132.45.x`。
   - 结论：`['127.0.0.1:53', 'dhcp://en0']` 的操作语义仍成立（飞连在线时本地 stub 必然先到；不在线时只有 dhcp 应达），但「第一条优先」的说法是错的。
3. **`nameserver-policy` 按文件顺序匹配，`geosite` 条目会抢走公司域名**（本次修掉的坑）：
   - 修前顺序是 `geosite:cn` 在前、`+.immomo.com` 在后 → `immomo.com` 返回公网 `39.105.130.2`（走了 doh.pub），而 stub 给的是内网 `172.18.7.192 / 172.18.7.160 …`。
   - 把三条公司域名策略移到 `geosite:cn` 之前 → `immomo.com` 返回内网那 37 条地址，`www.momo.com` 仍为 `10.104.225.1`。
   - 规则：**公司域名策略必须排在所有 `geosite:` 条目前面**。
4. 验证手段（不依赖抓包）：`curl --unix-socket /var/run/clash-verge-service/users/501/verge-mihomo.sock "http://localhost/dns/query?name=…&type=A"`；清缓存 `curl -X POST --unix-socket … http://localhost/cache/dns/flush`（204）。
5. 未验证项：真·飞连退出后的回退（用「死解析器连接被拒」做了等价替代）；公司网络内 DHCP DNS 解析公司域名（需在公司环境实测）。

## geosite:private 改动（2026-12-27 18:37，mihomo v1.19.35）

- 文件：profile `profiles/mBhtAwIRqrnJ.yaml` 第 261-263 行与同目录 `clash-verge.yaml` 第 36-38 行；`'geosite:private': ['223.5.5.5']` → `['dhcp://en0', '223.5.5.5']`；备份 `*.bak-privatedhcp-1798367839`。
- 目的：`geosite:private`（dat 里 `PRIVATE` 分类共 133 条：`local/localdomain/internal/localhost/test/invalid/example/lan/home.arpa`、`*.in-addr.arpa` 反查区、路由器管理域名 `tplogin.cn/miwifi.com/router.asus.com/routerlogin.com/hiwifi.com/...`、`plex.direct/ts.net/local.adguard.org` 等）改由公司 DHCP DNS 解析内网主机名。改前全部走 223.5.5.5，内网名 NXDOMAIN（实测 `foo.local / foo.lan / hr.internal / intranet.corp`）。
- 验证：重启后核心日志 `服务成功启动核心 (session generation 48)` + `验证成功`；`hiwifi.com` 连续 5 次返回 DHCP 的 `111.132.45.x`；`localhost`、`ts.net` 等与 `192.168.1.1` 一致。
- 注意 1：`geosite:cn` 在 policy 里排在 `geosite:private` 之前，被 CN 收录的私有名（`miwifi.com`、`tplogin.cn`、`peiluyou.com`、`leike.cc`、`tendawifi.com`、`localhost.weixin.qq.com` 等）仍先命中 CN 策略（DoH 国内），不走 DHCP。
- 注意 2：竞速下 `223.5.5.5` 偶发抢答（见上一节）；要严格只用 DHCP DNS 就改成 `['dhcp://en0']`（代价：DHCP 不可达时私有名解析失败）。
- 注意 3：`.corp` 不在 `geosite:private` 里；公司其它自有内网域名需显式写进 `nameserver-policy`。
- 生效前提：TUN 开或方案 B 实施后流量才进 mihomo；TUN 关 + 系统代理关时无影响。
