#!/bin/bash
# XG040 SDK v2 — 冲突裁决器
# 在 make package/install 之后、mksquashfs 之前执行。
# 读取 conflict-policy.conf，对每个冲突文件: 权威源 -> 目标路径 -> md5 校验。
# 消除「隐式覆盖 + 硬编码 cp」: 冲突从散落/隐式/靠人记 变成 集中/显式/可校验。
set -e
IMG=$(cd "$(dirname "$0")" && pwd)
SDK=$(cd "$IMG/.." && pwd)
R=$SDK/build_dir/target-aarch64_generic_musl/root-armsr
POLICY=$IMG/conflict-policy.conf

[ -d "$R" ] || { echo "ERROR: rootfs not found: $R"; exit 1; }
[ -f "$POLICY" ] || { echo "ERROR: policy not found: $POLICY"; exit 1; }

echo "=== 冲突裁决 (conflict-policy.conf) ==="
ok=0; fail=0
while IFS='|' read -r dst src md5 note; do
  case "$dst" in ''|'#'*) continue ;; esac
  dst=$(echo "$dst" | xargs); src=$(echo "$src" | xargs)
  md5=$(echo "$md5" | xargs)
  SP=$SDK/$src
  DP=$R/$dst
  if [ ! -f "$SP" ]; then
    echo "  FAIL src-missing  $dst <- $src"; fail=$((fail+1)); continue
  fi
  mkdir -p "$(dirname "$DP")"
  cp -a "$SP" "$DP"
  chmod 755 "$DP"                       # 统一可执行; 配置快照在 /usr/share 下不影响
  am=$(md5sum "$DP" | cut -d' ' -f1)
  if [ "$am" = "$md5" ]; then
    echo "  OK   $dst  [$note]"; ok=$((ok+1))
  else
    echo "  FAIL md5  $dst  got=$am exp=$md5"; fail=$((fail+1))
  fi
done < "$POLICY"

echo "  裁决结果: OK=$ok FAIL=$fail"
[ "$fail" -eq 0 ] || { echo "ERROR: 冲突裁决失败 $fail 项，中止打包"; exit 1; }
echo "CONFLICT_RESOLVE_OK"
