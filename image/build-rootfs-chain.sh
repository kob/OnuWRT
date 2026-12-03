#!/bin/bash
# [chainloader 5分区] mtd4 rootfs 打包（40MB squashfs 裸镜像，刷 0x7C0000）
# 输入：现役装配树（21379241 版，含全部热修）→ staging 打 chainloader 挂载补丁 → mksquashfs
# 补丁内容与 chainwork/patch_mount_scripts.py 一致，其中 fhdata 挂载已按指令改为 rw
# 铁律(2026-12-01)：内核锁原版 6.6.23，lib/modules/6.6.23 必须整目录用 /rom 原版 104 项，
# 严禁使用 SDK 装配树的通用 ko（vermagic 同为 6.6.23 但 struct module 布局不同 → 119 模块全挂）。
set -e
SDK=/mnt/build2/onuwrt-arm64-sdk
V2=/mnt/build2/onuwrt-sdk-v2
R=$SDK/build_dir/target-aarch64_generic_musl/root-armsr
S=/mnt/build2/work-logs/rootfs-chain-staging
IMG=$V2/image
VMOD=/mnt/build2/work-logs/vendor-6.6.23-original   # 从设备 /rom 提取，md5 已对齐
SLOT=0x2800000   # 40MB

echo "=== [1/4] staging 复制 ==="
[ -d "$R" ] || { echo "ERROR: rootfs tree not found: $R"; exit 1; }
for f in fhrom/bin/fhoam etc/lddla/bob.conf opt/vendor/6.6/gpio_model.sh \
         etc/board.json www/luci-static/resources/view/onu/status.js \
         sbin/firstboot usr/share/onu/config-baseline/etc sbin/onu-config-restore
do
  [ -e "$R/$f" ] || { echo "ERROR: missing payload: $f"; exit 1; }
done
rm -rf "$S"
cp -a "$R" "$S"
[ -d "$S/overlay" ] || mkdir -p "$S/overlay"

echo "=== [2/4] chainloader 挂载补丁 ==="
python3 - "$S" <<'PY'
import shutil, sys
S = sys.argv[1]

def patch(path, old, new):
    s = open(path).read()
    # 幂等：源树可能已打过补丁（重跑/回滚场景），先认新内容再查旧锚点
    if new in s:
        print('already: %s' % path); return
    if old not in s:
        print('PATCH FAIL (anchor missing): %s' % path); sys.exit(1)
    shutil.copy2(path, path + '.bak-chain-1130')
    open(path, 'w').write(s.replace(old, new, 1))
    print('patched: %s' % path)

# 1) 79_xg040_ubi: DATA_N 单容器 4 卷（与 mtd5 data-ubi.img 卷规格一致）
f79 = S + '/lib/preinit/79_xg040_ubi'
patch(f79, """RD_N=$(mtd_no_by_label rootfs_data)
RS_N=$(mtd_no_by_label reserve)
[ -n "$RD_N$RS_N" ] || { logger -t xg040-ubi "no rootfs_data/reserve partition, skip"; exit 0; }""",
"""DATA_N=$(mtd_no_by_label data)
RD_N=$(mtd_no_by_label rootfs_data)
RS_N=$(mtd_no_by_label reserve)
[ -n "$DATA_N$RD_N$RS_N" ] || { logger -t xg040-ubi "no data/rootfs_data/reserve partition, skip"; exit 0; }""")

patch(f79, """: > /dev/.ubi_ready
[ -n "$RD_N" ] && prep mtd$RD_N rootfs_data -m
if [ -n "$RS_N" ]; then
    # reserve(5MB): 数据仅几百KB，userdata/fhbak 各 2MB，留 UBI 元数据开销
    prep mtd$RS_N userdata 2400KiB
    prep mtd$RS_N fhbak 2400KiB
fi""",
""": > /dev/.ubi_ready
if [ -n "$DATA_N" ]; then
    # [chainloader 5分区] mtd5 单 UBI 容器 4 卷：小卷显式尺寸在前，rootfs_data 吃剩余
    # 卷规格: fhconf 2400KiB / fhbak 2400KiB / fhdata 4800KiB / rootfs_data -m (~1433 LEB)
    prep mtd$DATA_N fhconf 2400KiB
    prep mtd$DATA_N fhbak 2400KiB
    prep mtd$DATA_N fhdata 4800KiB
    prep mtd$DATA_N rootfs_data -m
else
    [ -n "$RD_N" ] && prep mtd$RD_N rootfs_data -m
    if [ -n "$RS_N" ]; then
        # reserve(5MB): 数据仅几百KB，userdata/fhbak 各 2MB，留 UBI 元数据开销
        prep mtd$RS_N userdata 2400KiB
        prep mtd$RS_N fhbak 2400KiB
    fi
fi""")

# 2) onu_mount_rw.sh: 单容器挂载分支（fhdata 按用户指令 rw）
fm = S + '/etc/rc.d/onu_mount_rw.sh'
patch(fm, """mount_six_partition_ubi
""", """mount_single_container_ubi() {
    # [chainloader 5分区] mtd5 label=data 单 UBI 容器: fhconf /fhconf, fhbak /fhbak, fhdata /fhdata(rw)
    for d in /fhdata /fhconf /fhbak; do
        mountpoint -q "$d" 2>/dev/null && umount "$d" 2>/dev/null
    done
    mkdir -p /opt/upt /fhconf /fhbak /fhdata
    D_U=$(attach_label data)
    [ -n "$D_U" ] || { logger -t onu-66 "single-container attach failed"; return 1; }

    # apps volume removed: /opt/upt/apps is a symlink into rootfs_data (overlay)
    if touch /overlay/.apps_rwtest 2>/dev/null; then
        rm -f /overlay/.apps_rwtest
        mkdir -p /overlay/apps 2>/dev/null
        if [ ! -L /opt/upt/apps ]; then
            rm -rf /opt/upt/apps 2>/dev/null
            ln -s /overlay/apps /opt/upt/apps 2>/dev/null
        fi
    else
        logger -t onu-66 "overlay not writable; apps symlink skipped"
    fi

    mount_volume "$D_U" fhconf /fhconf ""
    mount_volume "$D_U" fhbak /fhbak ""
    mount_volume "$D_U" fhdata /fhdata ""
    SEED=/usr/share/onu/reserve-seed
    seed_volume /fhconf "$SEED/fhconf" /fhconf/.reserve-seeded
    seed_volume /fhbak  "$SEED/fhbak"  /fhbak/.reserve-seeded
    chmod 700 /fhbak 2>/dev/null
    logger -t onu-66 "ubi mount: single container ubi${D_U} (fhconf/fhbak/fhdata/rootfs_data)"
}

if [ -n "$(mtd_no_by_label data)" ]; then
    mount_single_container_ubi
else
    mount_six_partition_ubi
fi
""")

# 3) mount_root: rootfs_data 在 mtd(data) 的 UBI 卷上（回退旧 label rootfs_data）
fmr = S + '/sbin/mount_root'
patch(fmr, """RD_N=$(awk '/rootfs_data/{sub(/^mtd/,"",$1);sub(/:$/,"",$1);print $1;exit}' /proc/mtd 2>/dev/null)
[ -n "$RD_N" ] || { say "no rootfs_data mtd, skip"; exit 0; }""",
"""# [chainloader 5分区] rootfs_data 是 mtd(data) 上的 UBI 卷；旧布局按 mtd label rootfs_data
RD_N=$(awk 'index($0,"\\"data\\""){sub(/^mtd/,"",$1);sub(/:$/,"",$1);print $1;exit}' /proc/mtd 2>/dev/null)
[ -n "$RD_N" ] || RD_N=$(awk '/rootfs_data/{sub(/^mtd/,"",$1);sub(/:$/,"",$1);print $1;exit}' /proc/mtd 2>/dev/null)
[ -n "$RD_N" ] || { say "no data/rootfs_data mtd, skip"; exit 0; }""")

print('ALL_PATCHES_DONE')
PY

echo "=== [3/5] 恢复原版 vendor 模块与 modules.d（禁 SDK ko）==="
[ -d "$VMOD/lib/modules/6.6.23" ] || { echo "ERROR: vendor module source missing: $VMOD"; exit 1; }
[ -d "$VMOD/etc/modules.d" ] || { echo "ERROR: vendor modules.d source missing: $VMOD"; exit 1; }
# 1) 整目录替换 6.6.23：删掉 SDK 的 155 项，换 /rom 原版 104 项
rm -rf "$S/lib/modules/6.6.23"
cp -a "$VMOD/lib/modules/6.6.23" "$S/lib/modules/6.6.23"
# 2) modules.d 回退原版 80 项（去掉 SDK 新增的 tun/ipt/nft-socket/wireguard 等加载项）
rm -rf "$S/etc/modules.d"
cp -a "$VMOD/etc/modules.d" "$S/etc/modules.d"
# 3) 删除 6.6.133 遗留目录（原版内核只认 6.6.23）
rm -rf "$S/lib/modules/6.6.133"
# 硬校验
N623=$(ls "$S/lib/modules/6.6.23" | wc -l)
NMD=$(ls "$S/etc/modules.d" | wc -l)
[ "$N623" -eq 104 ] || { echo "ERROR: 6.6.23 module count=$N623 != 104"; exit 1; }
[ "$NMD" -eq 80 ] || { echo "ERROR: modules.d count=$NMD != 80"; exit 1; }
[ ! -e "$S/lib/modules/6.6.133" ] || { echo "ERROR: 6.6.133 still present"; exit 1; }
for k in nfnetlink nf_socket_ipv4 nls_utf8; do
  A=$(md5sum "$VMOD/lib/modules/6.6.23/$k.ko" | awk '{print $1}')
  B=$(md5sum "$S/lib/modules/6.6.23/$k.ko" | awk '{print $1}')
  [ "$A" = "$B" ] || { echo "ERROR: $k.ko md5 mismatch $A != $B"; exit 1; }
done
echo "VENDOR_MODULES_OK count623=$N623 modulesd=$NMD no_6133=yes"

echo "=== [4/5] mksquashfs ==="
rm -f "$IMG/rootfs-chain.sqfs"
EXCLUDE_OPTS=""
for e in \
  lib/modules/mt7916_ap.ko lib/firmware/WIFI_RAM_CODE_MT7916.bin \
  lib/modules/6.6.23/mac80211.ko lib/modules/6.6.23/cfg80211.ko \
  lib/modules/6.6.23/ath9k.ko lib/modules/6.6.23/ath9k_hw.ko lib/modules/6.6.23/ath.ko \
  lib/modules/6.6.23/kernel/net/sunrpc lib/modules/6.6.23/kernel/fs/nfs \
  lib/modules/6.6.23/e1000e.ko lib/modules/6.6.23/rvu_af.ko lib/modules/6.6.23/rvu_nicpf.ko \
  lib/modules/6.6.23/stmmac.ko lib/modules/6.6.23/nicvf.ko lib/modules/6.6.23/ena.ko \
  lib/modules/mt_whnat_7916.ko lib/modules/air_en8811h.ko lib/modules/mtk_xpon_multicast.ko \
  usr/lib/libstdc++.so.6.0.32 usr/lib/libstdc++.so.6 usr/bin/zerotier-one
do
  EXCLUDE_OPTS="$EXCLUDE_OPTS -e $e"
done
# shellcheck disable=SC2086
mksquashfs "$S" "$IMG/rootfs-chain.sqfs" -comp xz -b 131072 -all-root -noappend -quiet $EXCLUDE_OPTS

echo "=== [5/5] 补齐到 0x2800000 ==="
python3 - "$IMG/rootfs-chain.sqfs" "$IMG/rootfs-chain.bin" "$SLOT" <<'PY'
import sys, struct
src, dst, slot = sys.argv[1], sys.argv[2], int(sys.argv[3], 16)
b = open(src, 'rb').read()
assert b[:4] == b'hsqs', 'bad magic'
bu = struct.unpack('<Q', b[40:48])[0]
print('bytes_used=0x%x slot=0x%x slack=%d' % (bu, slot, slot - bu))
assert bu <= slot, 'over by 0x%x' % (bu - slot)
open(dst, 'wb').write(b + b'\xff' * (slot - len(b)))
print('rootfs-chain.bin=0x%x' % slot)
PY

ls -l "$IMG/rootfs-chain.bin"
md5sum "$IMG/rootfs-chain.bin"
echo "ROOTFS_CHAIN_OK"
