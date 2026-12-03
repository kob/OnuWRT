#!/bin/bash
# 层1: rootfs 打包 — 只用 SDK package/install 生成的 rootfs，输入源树不参与
set -e
SDK=$(cd "$(dirname "$0")/.." && pwd)
R=$SDK/build_dir/target-aarch64_generic_musl/root-armsr
IMG=$SDK/image
SLOT=0x2800000   # 40MB

echo "=== [1/3] rootfs 打包 (SDK rootfs -> 40MB 槽) ==="
[ -d "$R" ] || { echo "ERROR: SDK rootfs not found: $R"; exit 1; }

# 关键 ONU 内容必须由包安装进来，而不是直接来自输入源树
for f in \
  fhrom/bin/fhoam \
  etc/lddla/bob.conf \
  opt/vendor/6.6/gpio_model.sh \
  etc/board.json \
  www/luci-static/resources/view/onu/status.js
do
  [ -e "$R/$f" ] || { echo "ERROR: missing ONU package payload: $f"; exit 1; }
done

# lib/: glibc 库隔离在 /opt/vendor/6.6/lib/（vendor loader 专用），根 /lib 只放 musl base。
# 该纯度已在 package 层保证：onu-vendor-blob-base 的 /lib 运行时文件已按 root_onu
# 的 musl 版校准（busybox + libc/ld 软链 + libuci.so NEEDED libc.so）；
# 与 SDK 标准包重叠的 28 个文件移交标准包，package/install 已验证无冲突。
# 此处不再做库覆盖（早期 cp -p glibc 库进 /lib 的做法已废弃）。

# [xg040] root_onu 根目录有实体 /overlay 空目录，blob 包不带空目录导致丢失；
# squashfs 只读，preinit 阶段 mkdir /overlay 失败 -> mount -t ubifs .../overlay 失败
# -> rootfs_data overlay 不生效、根不可写。打包前补建（对齐权威源 root_onu）。
mkdir -p "$R/overlay"
# [xg040] 定制 mount_root（xg040 ubifs 挂载逻辑，带 [xg040-mount] 日志）：
#   fstools 包会装标准二进制版 /sbin/mount_root，会顶掉定制版导致 overlay 挂不上；
#   package/install 完成后用 xg040-fixup 版覆盖回来。
cp -a "$SDK/image/xg040-fixup/mount_root" "$R/sbin/mount_root"
# [xg040 v31] 恢复出厂 firstboot：标准 base-files 的 firstboot=jffs2reset 会整卷擦
# rootfs_data（含未打包热修），改为只删 /overlay/upper/* 的安全版。
cp -a "$SDK/image/xg040-fixup/firstboot" "$R/sbin/firstboot"

# [xg040 1201] Web 升级适配 platform.sh（FIT 校验/拆段刷写安全版）：target 层
#   base-files 会在 package/install 时把旧版顶回 build_dir，此处覆盖回新版。
cp -a "$SDK/target/linux/armsr/base-files/lib/upgrade/platform.sh" "$R/lib/upgrade/platform.sh"
# [xg040 1201] 79_xg040_ubi 新版（chainloader 5 分区 data 分支为超集，7 分区行为不变）。
cp -a "$SDK/package/onu-vendor-blob-base/files/lib/preinit/79_xg040_ubi" "$R/lib/preinit/79_xg040_ubi"
# [xg040 1201c] musl 版 mtd：stage2 ramfs 里 glibc vendor mtd 跑不动（缺 /opt/vendor 库），
#   升级写入全程假死。musl 版连同依赖(ldd)可被 install_bin 拷入 RAM 根，platform.sh 改用它。
cp -a "$SDK/image/xg040-fixup/mtd-musl" "$R/sbin/mtd-musl"
chmod 755 "$R/sbin/mtd-musl"

# [xg040 v31] 干净初始态配置快照 + 应急回填工具：
#   把调好的默认配置固化到只读 squashfs（pivot 后落 /rom），插件在 upper 上
#   怎么改都污染不到基线。应急时用 /sbin/onu-config-restore 从 /rom 精准回填
#   单个/全部配置（不碰 host key 和其它 upper 热修，与 firstboot 互补）。
mkdir -p "$R/usr/share/onu/config-baseline"
cp -a "$SDK/image/xg040-fixup/baseline/etc" "$R/usr/share/onu/config-baseline/"
cp -a "$SDK/image/xg040-fixup/onu-config-restore" "$R/sbin/onu-config-restore"

# [xg040] 版本号自动生成：按编译选型(MODEL / .config 激活的型号 blob)拼出
#   OnuWRT R<日期>-<芯片>-<厂家>-<型号>，写进两个戳。必须在 package/install 之后
#   （否则被包里的静态戳覆盖）、mksquashfs 之前（否则进不了镜像）。
MODEL=${MODEL:-xg040g}
export MODEL
bash "$SDK/image/gen-version.sh"
rm -f "$IMG/rootfs.sqfs"
# [xg040] 40MB 槽位瘦身的排除清单：XG040(EN7572A/AN7581) 只有以太口 + PON，
# 没有 WiFi / 没有 NFS / 没有 Intel-Marvell-AWS 网卡。主线 .config 默认选入的这些
# kmod 在 blob 里也带了一份 vendor 驱动，全部用不到且压完仍占 ~8MB，超出 40MB 槽。
# 用 mksquashfs -e 在打包阶段排除（不改 SDK 源码、可逆）。
EXCLUDE_OPTS=""
for e in \
  lib/modules/mt7916_ap.ko lib/firmware/WIFI_RAM_CODE_MT7916.bin \
  lib/modules/6.6.23/mac80211.ko lib/modules/6.6.23/cfg80211.ko \
  lib/modules/6.6.23/ath9k.ko lib/modules/6.6.23/ath9k_hw.ko lib/modules/6.6.23/ath.ko \
  lib/modules/6.6.23/kernel/net/sunrpc lib/modules/6.6.23/kernel/fs/nfs \
  lib/modules/6.6.23/e1000e.ko lib/modules/6.6.23/rvu_af.ko lib/modules/6.6.23/rvu_nicpf.ko \
  lib/modules/6.6.23/stmmac.ko lib/modules/6.6.23/nicvf.ko lib/modules/6.6.23/ena.ko \
  lib/modules/mt_whnat_7916.ko lib/modules/air_en8811h.ko lib/modules/mtk_xpon_multicast.ko \
  usr/lib/libstdc++.so.6.0.32 usr/lib/libstdc++.so.6 usr/bin/zerotier-one etc/init.d/zerotier etc/rc.d/S90zerotier usr/bin/zerotier-cli usr/bin/zerotier-fw4 usr/bin/zerotier-idtool etc/hotplug.d/net/30-zerotier lib/upgrade/keep.d/zerotier usr/share/rpcd/acl.d/luci-app-zerotier.json usr/share/luci/menu.d/luci-app-zerotier.json www/luci-static/resources/view/zerotier
do
  EXCLUDE_OPTS="$EXCLUDE_OPTS -e $e"
done
# shellcheck disable=SC2086
mksquashfs "$R" "$IMG/rootfs.sqfs" -comp xz -b 131072 -all-root -noappend -quiet $EXCLUDE_OPTS
python3 - "$IMG/rootfs.sqfs" "$SLOT" <<'PY'
import sys, struct
p, slot = sys.argv[1], int(sys.argv[2],16)
b=open(p,'rb').read()
assert b[:4]==b'hsqs', 'bad magic'
bu=struct.unpack('<Q',b[40:48])[0]
print('  bytes_used=%#x slot=%#x slack=%d'%(bu,slot,slot-bu))
assert bu<=slot, 'over by %#x'%(bu-slot)
PY
echo "ROOTFS_LAYER_OK"
