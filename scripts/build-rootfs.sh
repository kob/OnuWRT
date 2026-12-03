#!/bin/sh
# build-rootfs.sh — 从基础 rootfs + 定制脚本重打 MF rootfs.sq
#
# 用法:
#   ./scripts/build-rootfs.sh <base-rootfs-dir> <output.sq>
#
# 流程:
#   1. 以 <base-rootfs-dir> 为基底（完整 OpenWrt rootfs 解包目录）
#   2. 用 rootfs/ 下的定制脚本覆盖对应路径
#   3. mksquashfs -comp xz -b 262144 -all-root -noappend 打包
#
# 前置:
#   - 需要 mksquashfs（squashfs-tools）
#   - base-rootfs-dir 必须是完整 OpenWrt rootfs（2500+ 文件）

set -e

BASE="${1:?Usage: $0 <base-rootfs-dir> <output.sq>}"
OUT="${2:?Usage: $0 <base-rootfs-dir> <output.sq>}"
SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CUSTOM="$SCRIPT_DIR/rootfs"

[ -d "$BASE" ] || { echo "ERROR: base rootfs dir not found: $BASE"; exit 1; }
[ -d "$CUSTOM" ] || { echo "ERROR: custom scripts dir not found: $CUSTOM"; exit 1; }

echo "=== Overlaying custom scripts ==="
cp -a "$CUSTOM"/. "$BASE"/

echo "=== Verifying key files ==="
for f in etc/init.d/mcastfix etc/init.d/xg040-link-guard \
         lib/preinit/05_ubi_init lib/preinit/06_ubi_volume \
         lib/upgrade/platform.sh usr/bin/xg040-cfgbak.sh; do
    [ -f "$BASE/$f" ] || { echo "ERROR: missing $f"; exit 1; }
done

echo "=== Syntax check ==="
sh -n "$BASE/etc/init.d/mcastfix" && echo "  mcastfix OK"
sh -n "$BASE/lib/preinit/05_ubi_init" && echo "  05_ubi_init OK"
sh -n "$BASE/lib/preinit/06_ubi_volume" && echo "  06_ubi_volume OK"
sh -n "$BASE/lib/upgrade/platform.sh" && echo "  platform.sh OK"

echo "=== Packing squashfs ==="
mksquashfs "$BASE" "$OUT" -comp xz -b 262144 -all-root -noappend -processors 6

echo "=== Done ==="
ls -l "$OUT"
md5sum "$OUT"
