# clash-config

Clash Verge Rev 的配置备份（**不含节点、订阅链接和任何凭证**）。

用途：对手动维护的那部分配置做版本管理，换机器或改坏了可以回滚。本机环境：macOS + Clash Verge Rev 2.6.0（内核 verge-mihomo v1.19.35），订阅 `ikuuu` + 外挂增强模板。

## 目录

| 文件 | uid | 在 Clash Verge 里的角色 |
|---|---|---|
| `templates/merge-dns-rules.yaml` | `mBhtAwIRqrnJ` | Merge：DNS 策略 + rules + rule-providers |
| `templates/groups.yaml` | `gRtBRkIpS0Lx` | Groups：新增分组（prepend） |
| `templates/rules.yaml` | `rkFSmOgHiuSK` | Rules：当前为空（merge 会整体替换 rules） |
| `templates/proxies.yaml` | `ppZGVkmSwt4O` | Proxies：当前为空 |
| `templates/script-passthrough.js` | `sEc2KMyWU9aF` | Script：恒等函数（当前不做加工） |
| `restore.sh` | — | 一键恢复到本机 profiles/ |
| `rules/custom-rules.yaml` | — | 自写规则摘录（只读用，不参与加载） |
| `docs/dns-plan.md` | — | DNS 接管方案 + 实测结论 |

## 文件名与 uid（为什么要对两处）

`profiles.yaml` 里每个模板有两个字段，作用不同：

| 字段 | 作用 | 例子 |
|---|---|---|
| `uid` | **引用键**：订阅的 `option.merge / script / rules / proxies / groups` 指向它 | `merge: mBhtAwIRqrnJ` |
| `file` | **路径键**：读文件时 `profiles_dir.join(file)` | `file: merge-dns-rules.yaml` |

- uid 是 `help.rs:143-146` 用 `nanoid!(11)` 随机生成的，不是格式约束。改 `file` 不需要动 uid 和订阅引用。
- 读文件只按 `file` 字段：`cmd/save_profile.rs:46`、`config/prfitem.rs:223-228`（`read_profile_item_file`）。
- **改名要停机做**：应用启动时按 `profiles.yaml` 找文件并渲染，运行中改文件状态会读到旧值。
- **macOS 坑**：APFS 默认大小写不敏感，语义名不能叫 `merge.yaml` / `script.js` —— 会和 Clash Verge 自建的全局 `Merge.yaml` / `Script.js`（`config.rs:141-155`）当成同一个文件。所以这里用 `merge-dns-rules.yaml` / `script-passthrough.js`。

## 恢复方法

```bash
./restore.sh              # 停应用 → 备份 → 拷模板 → 改 profiles.yaml 的 file 字段 → 重启
./restore.sh --no-restart # 只恢复不重启（CI / 检查用）
```

手工等价步骤：

```bash
APP=~/Library/Application\ Support/io.github.clash-verge-rev.clash-verge-rev
pkill -f "/Applications/Clash Verge.app/Contents/MacOS/clash-verge"; sleep 2
cp templates/* "$APP/profiles/"
# 再把 profiles.yaml 里这 5 个 uid 条目下的 file: 改成同名的语义化文件名（见 README 上表）
open -a "Clash Verge"          # 重新渲染 clash-verge.yaml 并加载
```

渲染顺序：订阅 → rules/groups/proxies 模板 → merge 模板 → script。merge 的 `rules` 整体替换订阅自带 rules；merge 的 `dns` 逐键覆盖订阅自带 dns。

注意：**空模板（rules / proxies / script）也要拷**。删掉它们，应用下次启动会自己补一个**新随机 uid** 的空模板并写进 `profiles.yaml` 的 `option`，那样本仓库的 uid 映射就和机器状态对不上了。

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
- 给模板改名要**同时**改两处：`profiles/` 下的文件名 + `profiles.yaml` 里的 `file` 字段；`uid` 与订阅 `option.*` 不动。改名必须停机做，`restore.sh` 已按这个顺序处理。
- 公司域名要动两处：merge 的 `rules`（走哪个组）+ `dns.nameserver-policy`（用哪个 DNS）。
- `dns.nameserver-policy` 里 `geosite:private` 用 `dhcp://en0`（当前网络 DHCP DNS）；同一数组内的多条上游是**并发竞速**，`223.5.5.5` 会在 DHCP 上游未就绪时抢答（详见 `docs/dns-plan.md`）。
