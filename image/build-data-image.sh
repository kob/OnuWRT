#!/bin/sh
# [chainloader 5分区] mtd5 data 组合 UBI 镜像（0xBBE0000 = 1503 PEB @128KiB）
# 卷规格（与 lib/preinit/79_xg040_ubi 的 prep 参数一一对应）:
#   fhconf 2400KiB(20 LEB) / fhbak 2400KiB(20 LEB) / fhdata 4800KiB(39 LEB) /
#   rootfs_data autoresize 吃剩余（attach 实际 ~1416 LEB，ubifs -c 1440 留裕量）
# fhdata 卷预置种子（挂载已改 rw，运行期补种仍生效，镜像预置只为首启前早期读取兜底）
set -e
SDK=/mnt/build2/onuwrt-sdk-v2
SEED=$SDK/package/onu-init/files/usr/share/onu/reserve-seed
BOSA=$SDK/package/onu-vendor-blob-common/files/opt/vendor/6.6/bosa
FHROM=$SDK/package/onu-vendor-blob-base/files/fhrom/fhconf
WORK=/mnt/build2/work-logs/data-ubi-build
OUT=$SDK/image/data-ubi.img
SIZE=$((0xBBE0000))

rm -rf "$WORK"
mkdir -p "$WORK/fhconf" "$WORK/fhbak" "$WORK/fhdata" \
         "$WORK/rootfs_data/upper" "$WORK/rootfs_data/work" "$WORK/rootfs_data/apps"

# fhconf / fhbak：脱敏种子 + marker（与 reserve-6m.img 同源）
cp -a "$SEED/fhconf/." "$WORK/fhconf/"; : > "$WORK/fhconf/.reserve-seeded"
cp -a "$SEED/fhbak/."  "$WORK/fhbak/";  : > "$WORK/fhbak/.reserve-seeded"

# fhdata：table/factory_conf(bosa 模板) + sysinfo/apt_status(fhrom) +
#         register_config_ok(seed) + bosa_calib.bin(=xg040_bob_512.bin)
cp -a "$BOSA/fhdata/table" "$BOSA/fhdata/factory_conf" "$WORK/fhdata/"
cp -a "$FHROM/sysinfo_conf" "$FHROM/apt_status" "$WORK/fhdata/"
cp -a "$SEED/fhconf/register_config_ok" "$WORK/fhdata/"
cp -a "$BOSA/xg040_bob_512.bin" "$WORK/fhdata/bosa_calib.bin"

# rootfs_data 骨架：upper/work/apps + .fs_state -> 2（与 prep 补种逻辑一致）
ln -s 2 "$WORK/rootfs_data/.fs_state"

# UBIFS 几何：-m 2048 -e 126976（128KiB PEB 扣 2 页 UBI 头），log=2 orphan=1 为工具下限
mkfs.ubifs -r "$WORK/fhconf" -m 2048 -e 126976 -c 20  -l 2 -p 1 -x lzo -U -F -o "$WORK/fhconf.ubifs"
mkfs.ubifs -r "$WORK/fhbak"  -m 2048 -e 126976 -c 20  -l 2 -p 1 -x lzo -U -F -o "$WORK/fhbak.ubifs"
mkfs.ubifs -r "$WORK/fhdata" -m 2048 -e 126976 -c 39  -l 2 -p 1 -x lzo -U -F -o "$WORK/fhdata.ubifs"
mkfs.ubifs -r "$WORK/rootfs_data" -m 2048 -e 126976 -c 1440 -x lzo -U -F -o "$WORK/rootfs_data.ubifs"

cat > "$WORK/ubi.cfg" <<EOF
[fhconf]
mode=ubi
image=$WORK/fhconf.ubifs
vol_id=0
vol_type=dynamic
vol_name=fhconf
vol_size=2400KiB
vol_alignment=1

[fhbak]
mode=ubi
image=$WORK/fhbak.ubifs
vol_id=1
vol_type=dynamic
vol_name=fhbak
vol_size=2400KiB
vol_alignment=1

[fhdata]
mode=ubi
image=$WORK/fhdata.ubifs
vol_id=2
vol_type=dynamic
vol_name=fhdata
vol_size=4800KiB
vol_alignment=1

[rootfs_data]
mode=ubi
image=$WORK/rootfs_data.ubifs
vol_id=3
vol_type=dynamic
vol_name=rootfs_data
vol_flags=autoresize
vol_alignment=1
EOF

ubinize -o "$WORK/data.raw" -m 2048 -p 128KiB -s 2048 "$WORK/ubi.cfg"

python3 - "$WORK/data.raw" "$OUT" <<'PY'
import sys, os
src, dst = sys.argv[1], sys.argv[2]
SIZE = 0xBBE0000
d = open(src, 'rb').read()
assert len(d) <= SIZE, 'ubi raw too large: 0x%x' % len(d)
open(dst, 'wb').write(d + b'\xff' * (SIZE - len(d)))
print('raw=0x%x  full=0x%x' % (len(d), SIZE))
PY

ls -l "$OUT"
md5sum "$OUT"
