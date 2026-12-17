#!/bin/bash
# base 模式专用 rootfs 打包：纯 imm，不跑 ONU 融合逻辑
set -e
SDK=$(cd "$(dirname "$0")/.." && pwd)
R=$SDK/build_dir/target-aarch64_generic_musl/root-armsr
IMG=$SDK/image
SLOT=0x2800000   # 40MB

echo "=== [base] rootfs 打包 (纯 imm SDK rootfs -> 40MB 槽) ==="
[ -d "$R" ] || { echo "ERROR: SDK rootfs not found: $R"; exit 1; }

# base 门禁：imm 核心件必须在（不检查任何 ONU/厂商 payload）
for f in \
  sbin/init sbin/procd sbin/netifd lib/ld-musl-aarch64.so.1 \
  usr/libexec/rpcd/luci  www/luci-static/resources/view/status.js \
  etc/config/network etc/config/dhcp
do
  [ -e "$R/$f" ] || { echo "WARN: base file missing: $f"; }
done

# overlay 空目录（squashfs 只读，preinit 需要）
mkdir -p "$R/overlay"

# 版本号（可选，base 用简单戳）
echo "OnuWRT Base $(date +%Y%m%d)" > "$R/etc/banner" 2>/dev/null || true

# 清理旧 sqfs
rm -f "$IMG/rootfs.sqfs"

# 排除仅无用的 WiFi/NFS 等大件（保留 zerotier！base 明确要）
EXCLUDE_OPTS=""
for e in \
  lib/modules/mt7916_ap.ko lib/firmware/WIFI_RAM_CODE_MT7916.bin \
  lib/modules/6.6.23/mac80211.ko lib/modules/6.6.23/cfg80211.ko \
  lib/modules/6.6.23/ath9k.ko lib/modules/6.6.23/ath9k_hw.ko lib/modules/6.6.23/ath.ko \
  lib/modules/6.6.23/kernel/net/sunrpc lib/modules/6.6.23/kernel/fs/nfs \
  lib/modules/6.6.23/e1000e.ko lib/modules/6.6.23/rvu_af.ko lib/modules/6.6.23/rvu_nicpf.ko \
  lib/modules/6.6.23/stmmac.ko lib/modules/6.6.23/nicvf.ko lib/modules/6.6.23/ena.ko
do
  EXCLUDE_OPTS="$EXCLUDE_OPTS -e $e"
done

mksquashfs "$R" "$IMG/rootfs.sqfs" -comp xz -b 131072 -all-root -noappend -quiet $EXCLUDE_OPTS
python3 - "$IMG/rootfs.sqfs" "$SLOT" <<'PY'
import sys, struct
p, slot = sys.argv[1], int(sys.argv[2],16)
b=open(p,'rb').read()
assert b[:4]==b'hsqs', 'bad magic'
bu=struct.unpack('<Q',b[40:48])[0]
print('  base bytes_used=%#x slot=%#x slack=%d'%(bu,slot,slot-bu))
assert bu<=slot, 'over by %#x'%(bu-slot)
PY
echo "BASE_ROOTFS_LAYER_OK"
