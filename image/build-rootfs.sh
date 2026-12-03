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
# [冲突裁决] 自研包 vs imm 标准包的所有冲突文件统一由 conflict-policy.conf 声明，
#   经 resolve-conflicts.sh 集中裁决 + md5 校验，替代原先散落的硬编码 cp。
#   原 6 处 cp（mount_root/firstboot/platform.sh/79_xg040_ubi/mtd-musl/onu-config-restore）
#   与 baseline/etc 17 项配置快照全部登记在清单中，任一缺失/版本错即中止打包。
mkdir -p "$R/overlay"
# [blob 漏装修复] 云编译 make world 时 blob 包 files/ 系统性漏装（实测 1562 缺 1339），
#   导致 web 非中文/hostname (none)/ponlib 不可用/版本号与 fhrom 缺失。先以 SDK 权威源
#   铺底补齐，再由裁决器定权威文件。必须在 resolve-conflicts.sh 之前。
bash "$IMG/sync-blob-files.sh"
bash "$IMG/resolve-conflicts.sh"
# [rc.d] 标准服务启动链确定性重建: CI 从头 make world 后 etc/rc.d 只剩 onu 自研链,
#   标准链(S50uhttpd/S19dropbear/S20network...)缺失致 uhttpd 等不开机自启。
#   以 onu-vendor-blob-base 自带 rc.d 软链为权威清单重建, 消除 VM(软链继承)与 CI 的差异。
bash "$IMG/ensure-rc-links.sh"
# [rc.d onu 链] 标准链重建后，按各 init.d 的 START/STOP 声明自动生成 onu 自研服务链。
#   云编译从头 make world 漏生成这些链，致 onu-cfgrestore/nat/portctl/rps/igmpproxy 等不自启。
bash "$IMG/auto-rc-links.sh"
# [门禁] UBI 用户态工具必须在 rootfs 内（云漏装致挂载静默失败，20/20 自检查不到）
for t in ubiattach ubiformat ubimkvol mkfs.ubifs; do
  [ -x "$R/usr/sbin/$t" ] || { echo "ERROR: UBI 工具缺失 $t，中止打包"; exit 1; }
done
echo "  UBI 工具门禁: OK"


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
