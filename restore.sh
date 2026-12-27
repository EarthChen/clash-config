#!/usr/bin/env bash
# 把本仓库的增强模板恢复到 Clash Verge Rev 的 profiles 目录。
#
# 做的事：
#   1. 停掉 Clash Verge（渲染发生在启动时，必须在停机时改内部状态）
#   2. 备份 profiles.yaml 与现有模板文件（*.bak-restore-<ts>）
#   3. 拷贝 templates/* 到 profiles/（语义化文件名）
#   4. 改 profiles.yaml 里 5 个 companion 的 file 字段指向语义化文件名
#      —— uid 和订阅 option.* 的引用保持不动（uid 是引用键，file 才是路径键）
#   5. 重启 Clash Verge 并回显日志
#
# 用法：
#   ./restore.sh              # 恢复 + 重启
#   ./restore.sh --no-restart # 只恢复不重启
set -euo pipefail

APP="${CLASH_VERGE_DIR:-$HOME/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev}"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESTART=1
[ "${1:-}" = "--no-restart" ] && RESTART=0

# uid:文件名（仓库 templates/ 下的语义化文件名）
ITEMS=(
  "mBhtAwIRqrnJ:merge-dns-rules.yaml"
  "sEc2KMyWU9aF:script-passthrough.js"
  "rkFSmOgHiuSK:rules.yaml"
  "ppZGVkmSwt4O:proxies.yaml"
  "gRtBRkIpS0Lx:groups.yaml"
)

die() { echo "错误：$*" >&2; exit 1; }
[ -f "$APP/profiles.yaml" ] || die "找不到 $APP/profiles.yaml（可用 CLASH_VERGE_DIR 指定应用数据目录）"
[ -d "$APP/profiles" ] || die "找不到 $APP/profiles/"
for it in "${ITEMS[@]}"; do
  f="${it##*:}"
  [ -f "$REPO/templates/$f" ] || die "仓库里缺少 templates/$f"
done

TS=$(date +%Y%m%d-%H%M%S)
echo "应用数据目录：$APP"

if [ "$RESTART" = 1 ]; then
  echo "→ 停止 Clash Verge"
  pkill -f "/Applications/Clash Verge.app/Contents/MacOS/clash-verge" || true
  sleep 2
fi

echo "→ 备份"
cp -p "$APP/profiles.yaml" "$APP/profiles.yaml.bak-restore-$TS"
for it in "${ITEMS[@]}"; do
  f="${it##*:}"
  if [ -f "$APP/profiles/$f" ]; then
    cp -p "$APP/profiles/$f" "$APP/profiles/$f.bak-restore-$TS"
  fi
done

echo "→ 拷贝模板"
for it in "${ITEMS[@]}"; do
  f="${it##*:}"
  cp "$REPO/templates/$f" "$APP/profiles/$f"
  echo "   $f"
done

echo "→ 修改 profiles.yaml 的 file 字段（uid 不动）"
APP="$APP" ITEMS_STR="$(printf '%s\n' "${ITEMS[@]}")" python3 - <<'PY'
import os, re

app = os.environ["APP"]
pairs = [line.split(":", 1) for line in os.environ["ITEMS_STR"].splitlines() if line.strip()]
pp = os.path.join(app, "profiles.yaml")
s = open(pp, encoding="utf-8").read()

# profiles.yaml 的 items 每个以顶格 `- uid:` 开头；按行首切成 [文件头, item1, item2, ...]
blocks = re.split(r"(?m)^(?=- uid:)", s)

for uid, fname in pairs:
    hits = 0
    for i, block in enumerate(blocks):
        m = re.match(r"- uid:\s*(\S+)", block)
        if not m or m.group(1) != uid:
            continue
        new_block, n = re.subn(r"(?m)^(\s*file:\s*)\S+\s*$", lambda mm: mm.group(1) + fname, block)
        if n != 1:
            raise SystemExit(f"错误：uid {uid} 的 file 行匹配到 {n} 次，中止")
        blocks[i] = new_block
        hits += 1
    if hits != 1:
        raise SystemExit(f"错误：uid {uid} 在 profiles.yaml 中出现 {hits} 次，中止")
    print(f"   {uid:12s} -> {fname}")

open(pp, "w", encoding="utf-8").write("".join(blocks))
PY

echo "→ 当前状态"
grep -nE '^\s*(uid|file):' "$APP/profiles.yaml" | sed 's/^/   /'

if [ "$RESTART" = 1 ]; then
  echo "→ 启动 Clash Verge"
  open -a "Clash Verge"
  sleep 6
  echo "→ 日志末尾（应看到「验证成功」「服务成功启动核心」）"
  grep -E "验证成功|验证失败|服务成功启动核心|unset system dns" "$APP/logs/latest.log" 2>/dev/null | tail -5 | sed 's/^/   /' || true
fi

echo "完成。回滚：cp \"$APP/profiles.yaml.bak-restore-$TS\" \"$APP/profiles.yaml\" 后重启。"
