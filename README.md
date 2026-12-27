# clash-config

Clash Verge Rev 的配置备份（**不含节点、订阅链接和任何凭证**）。

用途：对手动维护的那部分配置做版本管理，换机器或改坏了可以回滚。本机环境：macOS + Clash Verge Rev 2.6.0（内核 verge-mihomo v1.19.35），订阅 `ikuuu` + 外挂增强模板。

## 目录

| 文件 | 在 Clash Verge 里的角色 | 本地路径 |
|---|---|---|
| `templates/mBhtAwIRqrnJ.yaml` | Merge：DNS 策略 + rules + rule-providers | `~/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/profiles/` |
| `templates/gRtBRkIpS0Lx.yaml` | Groups：新增分组（prepend） | 同上 |
| `templates/rkFSmOgHiuSK.yaml` | Rules：当前为空（merge 会整体替换 rules） | 同上 |
| `templates/ppZGVkmSwt4O.yaml` | Proxies：当前为空 | 同上 |
| `templates/sEc2KMyWU9aF.js` | Script：当前为空 | 同上 |
| `rules/custom-rules.yaml` | 自写规则摘录（只读用，不参与加载） | — |
| `docs/dns-plan.md` | DNS 接管方案 + 实测验结论 | — |

文件名（uid）不能改：订阅的 `option.merge / rules / proxies / groups / script` 按 uid 引用这些模板。

## 恢复方法

```bash
APP=~/Library/Application\ Support/io.github.clash-verge-rev.clash-verge-rev
cp templates/* "$APP/profiles/"
pkill -f "/Applications/Clash Verge.app/Contents/MacOS/clash-verge"; sleep 2
open -a "Clash Verge"          # 重新渲染 clash-verge.yaml 并加载
```

渲染顺序：订阅 → rules/groups/proxies 模板 → merge 模板 → script。merge 的 `rules` 整体替换订阅自带 rules；merge 的 `dns` 逐键覆盖订阅自带 dns。

## 为什么不能用链接加载这些模板

Clash Verge Rev 2.6.0 里，Merge / Rules / Proxies / Groups / Script 都是**本地 companion 文件**：

- `src-tauri/src/config/prfitem.rs` 的 `build_profile()` 只接受 `type: remote` 和 `type: local`
- `build_merge_profile()` / `build_script_profile()` / `from_rules()` 等都通过 `PrfItem::companion(...)` 生成本地模板，没有 URL 字段

能用链接加载的只有**整份配置的 remote 订阅**。所以本仓库只做备份，不做订阅源。

规则集本身已经是从链接加载的：merge 里 20 个 `rule-providers` 都指向 Loyalsoldier / ACL4SSR 的 raw 地址，`interval: 86400`，由 mihomo 内核自行刷新（缓存写 `ruleset/`）。自定义规则想远程化，只能按同一机制另建仓库 + `RULE-SET` 引用；DNS 策略和分组无法远程。

## 不放进仓库的东西（含凭证）

- `profiles.yaml`：含订阅链接（ikuuu 的 link/token）与流媒体用量信息
- `profiles/RqWAnsbC2hds.yaml`：订阅本体，含节点 server / port / password
- `clash-verge.yaml`、`config.yaml`：渲染产物，含节点

## 维护提示

- 改配置改 `templates/` 里的模板，不要改渲染产物 `clash-verge.yaml`（下次渲染会覆盖）。
- 公司域名要动两处：merge 的 `rules`（走哪个组）+ `dns.nameserver-policy`（用哪个 DNS）。
- `dns.nameserver-policy` 里 `geosite:private` 用 `dhcp://en0`（当前网络 DHCP DNS）；同一数组内的多条上游是**并发竞速**，`223.5.5.5` 会在 DHCP 上游未就绪时抢答（详见 `docs/dns-plan.md`）。
