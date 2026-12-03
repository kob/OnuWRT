#!/bin/bash
# XG040 SDK v2 — 补齐 blob 包漏装文件（云编译 make world 系统性漏装修复）
# 云编译从头 make world 时 onu-vendor-blob-base 的 files/ 大部分未被 opkg
# 安装进 rootfs（实测 1562 个文件缺 1339 个），导致 web 非中文、hostname (none)、
# ponlib 不可用、版本号/配置缺失、fhrom 缺失等。以 SDK 权威源 files/ 补齐：
#   - 只补 rootfs 里缺失的文件（存在的不覆盖，避免冲掉 SDK 迭代/标准包）
#   - conflict-policy 已裁决的 baseline 配置用 baseline 权威版覆写
#   - ponlib 用 blob 迭代版（比老参考新）
# 幂等。在 resolve-conflicts.sh 之前调用（先铺底，再由裁决器定权威文件）。
set -e
IMG=$(cd "$(dirname "$0")" && pwd)
SDK=$(cd "$IMG/.." && pwd)
R=${ROOTFS_DIR:-$SDK/build_dir/target-aarch64_generic_musl/root-armsr}
BLOB=$SDK/package/onu-vendor-blob-base/files
BASE=$SDK/image/xg040-fixup/baseline

[ -d "$R" ] || { echo "ERROR: rootfs not found: $R"; exit 1; }
[ -d "$BLOB" ] || { echo "ERROR: blob files not found: $BLOB"; exit 1; }

echo "=== 补齐 blob 包漏装文件 (权威源: onu-vendor-blob-base/files) ==="
added=0
while IFS= read -r f; do
  rel=${f#$BLOB/}
  if [ ! -e "$R/$rel" ] && [ ! -L "$R/$rel" ]; then
    mkdir -p "$R/$(dirname "$rel")"
    cp -a "$f" "$R/$rel"
    added=$((added+1))
  fi
done < <(find "$BLOB" -type f 2>/dev/null)
echo "  补齐 $added 个文件"

echo "=== baseline 权威配置覆写 ==="
for x in dropbear firewall luci mcastfix network onu onu-66 onu_mac onu-net onu-rps onu-tuning rpcd system ucitrack uhttpd zerotier; do
  [ -f "$BASE/etc/config/$x" ] && cp -f "$BASE/etc/config/$x" "$R/etc/config/$x"
done
[ -f "$BASE/etc/lddla/bob.conf" ] && cp -f "$BASE/etc/lddla/bob.conf" "$R/etc/lddla/bob.conf"
echo "  17 项 baseline 已覆写"

echo "=== ponlib 迭代版 ==="
cp -f "$BLOB/usr/lib/lua/luci/onu_ponlib.lua" "$R/usr/lib/lua/luci/onu_ponlib.lua"
echo "BLOB_SYNC_OK"
