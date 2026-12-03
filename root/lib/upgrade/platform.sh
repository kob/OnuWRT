#
# XG-040G-MD / AN7581 — sysupgrade 刷主镜像槽
#
# ★★★ 2026-12-02：新增 **v3 10 分区布局（chainloader 线）分件刷** 分支。
#   判据：/proc/mtd 同时存在 "chainloader" 与 "reserve" 分区
#         （原厂 19 表、旧 mtdnl 表都没有这两个名字）⇒ 走 v3 分件；
#         否则一律走本文件下面的老逻辑（零改动，MD 线不受影响）。
#   v3 表：mtd0 bootloader / mtd1 romfile / mtd2 chainloader(1M @0xC0000) /
#          mtd3 kernel(4.5M @0x1C0000) / mtd4 rootfs(36M @0x640000) /
#          mtd5 reserve(5M @0x2A40000) / mtd6 bosa / mtd7 ri /
#          mtd8 rootfs_data / mtd9 all_flash
#   ⛔ v3 布局下 **0xC0000 是 chainloader 分区**。老逻辑的
#      "all_flash + 0xC0000 整包写"（原厂 19 表专用）在 v3 上会
#      **覆盖 chainloader = 变砖**，所以 v3 分支绝不碰 all_flash。
#   ⇒ v3 一律按魔数分件，各写各的分区：
#        @0x2000 == "HDR3" (48445233) → kernel 件，写 kernel 分区
#        @0x0    == "hsqs" (68737173) → rootfs 件（裸 squashfs），写 rootfs 分区
#   两件互不依赖，刷完一件中间态仍可启动；两件都刷完版本才一致。
#   ⚠ v3 表没有 kernel_slave / rootfs_slave 备份槽（换成 reserve）⇒
#     写坏即砖，只能串口救，刷写全程不得断电。
#
# ★ 2026-09-26（z42）：勾「不保留配置」(-n) = **全量 overlay 复位**（用户令：
#   「刷机不保留配置就应该是全部清除 overlay」）。实现在 platform_pre_upgrade()
#   —— stage2 在 pivot **之前**、仍在实时系统里调用它；此刻 overlay 正作实时根挂载，
#   `ubirmvol` 动整卷必 EBUSY（z34 旧实现即此坑 ⇒ 静默失败 ⇒ 什么都没清）。
#   改走**文件级擦除**，与 OpenWrt 复位按钮 `etc/rc.button/reset`（= `jffs2reset -y`）同款。
#   详见 platform_pre_upgrade() 上方注释。
#
# ★ 2026-09-24（z28）扩充：支持**两种**镜像格式
#   ① repack31.sh 产出的 `.ub` 整机包   ：[0x0:0x2000]=槽头(HDR1) + [0x2000]=HDR2 + [0x2100]=FIT
#                                         ⇒ HDR2.size@0x2008 == 文件长度（fixubsize.py 覆写）
#   ② mtdnl tf 主镜像（`mtdnl-mainimg.bin`）：tf 头 0x2000 不计入 HDR2.size
#                                         ⇒ HDR2.size == 文件长度 − 0x2000
#                                         且 tf 头 @0x00A0 必须 == HDR2.size（五处同步之一）
#   两者在槽内的落点相同：主系统槽（绝对 0xC0000 起）
#   - vendor 表：分区名 nsb_master（mtd 号按 /proc/mtd 名字现查！）
#   - mtdnl 表 ：无 nsb_master ⇒ 走 mtd2(kernel) + mtd3(rootfs) **分段写**（见下）
#
# ★★ mtdnl 布局**只接受 ②**：`.ub` 内部的 filesystem@1 在镜像内 0x458E68（≈ flash 0x518E68），
#   而 mtdnl 的 rootfs 分区固定 0x540000 ⇒ 差 160,152 B（0x27198）⇒ 刷完挂不上 rootfs。
#   故 off!=0 时对 `size == filesize` 的镜像直接拒绝。
#
# ★ mtd 号绝不能硬编码：本机启动时 mtd14=oopsfs、nsb_master=mtd16
#   （内核表比 vendor 脚本假设的多 2 个 imgread 动态分区 mtd2/mtd3）——
#   硬编码 mtd14 会擦错分区（2026-09-18 实测）。
# ★ mtd2(kernel)/mtd3(rootfs) 是 U-Boot imgread 按当前镜像动态切出的分区
#   （大小由镜像头部定：本机 kernel=0x480000、rootfs=0x2400000）。
#   28MB 整包当然不能整块塞进 mtd2，但**分段**写是可行的：
#   kernel 段(0x480000) -> mtd2、rootfs 段(其余) -> mtd3（见 platform_do_upgrade 的 off!=0 分支）。
# ★★★ z38d（2026-09-25）：**kernel 段差分写** —— 内核不变时几乎不写 mtd2。
#   实测（四代构建逐字节比对）：kernel 段里只有 8 个字节随 rootfs 长度变（全是长度副本），
#   LZMA 流与 hash@1 完全一致；但这 8 字节是 U-Boot 解析 FIT 用的，陈旧会起不来
#   ⇒ 折中：逐块比对，只重写不同的块（典型 256 KiB，而非 4.5 MB）。细节见分支内注释。
# ★★★ 2026-09-25 真机实测（两次修正，**推翻**了此前「all_flash 只读」的判断）：
#   ① 别把设备参数写成**裸 `mtdN`** —— 上游 mtd.c 的 `mtd_open()` 只按 /proc/mtd 里的
#      **「引号标签」**匹配（`snprintf(name,"\"%s\"",mtd)` + `strstr`），匹配不到才退化成
#      `open(mtd, O_RDWR|O_SYNC)`，此时 `mtd` 被当**路径**。本板标签是 "kernel"/"rootfs"/
#      "all_flash" ⇒ `mtd9` 既非标签也非路径 ⇒ `Could not open mtd device: mtd9`
#      + `Can't open device for writing!`。**这才是 09-24 那次网页升级失败的真正根因。**
#      （真机 `/proc/mtd` 里 mtd9 在、`/dev/mtd9`(90:18) 也在、`/sys/class/mtd/mtd9/flags`
#        = `0x400` = MTD_WRITEABLE ⇒ 不是只读、也不是节点缺失。）
#      ⇒ 本文件**一律用绝对路径 `/dev/mtdN`** 作为 mtd 的设备参数。
#   ② 也别用 `dd if=/dev/null of=/dev/mtdN bs=1 count=0` 判可写性 —— 真机对 mtd2/3/9
#      **全报「可写」**，而 mtd 写它们全失败 ⇒ 该探针在本平台无效。
#      正解：`mtd write /dev/null /dev/mtdN`（空镜像过不了 image_check ⇒ 不写字节，
#      且 image_check 在 mtd_unlock/mtd_write 之前）。
#   all_flash 视图仍**不用**：它是 offset=0、size=全片的整片视图，配合 `mtd -o`（**不是**写入
#   偏移，只是 fixtrx 的镜像头偏移）会从 flash 0x0 写 28 MB ⇒ **覆盖 bootloader**。
#   故 mtdnl 布局固定走 mtd2 + mtd3 分段写。
# ★ 写入用 /sbin/mtd（musl 原生，OpenWrt 自带）：逐块先擦后写、自动跳坏块
#   （mtd_block_is_bad），且 stage2 switch_to_ramfs() 会把它连同 libc 拷进 RAM 根。
#   /opt/mtdtools/{flash_erase,...} 是 glibc 版且无 nandwrite/nanddump，不可用。
# ★★★ 执行环境（决定本文件能用什么命令）：
#   sysupgrade → ubus system.sysupgrade → procd 以 PID1 chroot 到 /tmp/root
#   → execvp(/sbin/upgraded)（PID1 进程被换成它）→ upgraded 用 cwd 逃回真实根
#   → /lib/upgrade/stage2 → switch_to_ramfs() 把白名单工具拷进 /tmp/root 并 pivot_root
#   → exec busybox ash -c /lib/upgrade/do_stage2 → 本文件的 platform_do_upgrade。
#   ⇒ platform_do_upgrade 跑在 **RAM 根**里，只能用：
#     (a) stage2 硬编码白名单内的 applet（busybox 的 applet 符号链接也只拷白名单内的）
#     (b) 追加到 $RAMFS_COPY_BIN 的
#   白名单含 awk/sed/grep/cut/wc/printf/dd/hexdump/cat/tar/mtd/sync/date/md5sum…
#   **不含 head / tr / ps / sort**。⇒ 本文件的写入路径只用 awk / wc / dd / md5sum / sync / date / mtd。
#   ⚠ 校验哈希只能用 `md5sum`（不在白名单里的 `sha1sum`/`sha256sum` 会 command not found）。
#   另：因已 pivot 到 RAM，擦写"正在运行的主槽"是安全的（不再需要 flash 上的任何东西）。
# 保护：bootloader(mtd0)/romfile(mtd1)/bosa/ri/config 不动；
#       overlay 在 apps/data 分区的 UBI 上 —— 本脚本写主槽时不动它，但**勾「不保留配置」(-n)
#       时会把它整体复位**（见 platform_pre_upgrade）。勾「保留配置」则配置不受影响。
#

# stage2 在 include /lib/upgrade 之前把 RAMFS_COPY_BIN 置空；这里显式追加（幂等）
RAMFS_COPY_BIN="$RAMFS_COPY_BIN mtd"

upgrade_log() { echo "$(date '+%F %T') $*" >> ${LOG:-/tmp/sysupgrade.log}; }

fw_env_available() { return 1; }   # MD: fw_setenv 不可用（mtd0 偏移）

# 按名现查 mtd 编号（不依赖 /lib/functions.sh 的 find_mtd_index）
# ★ 纯 awk 实现：pivot 到 RAM 根后 grep/sed/head 未必在白名单里
um_mtd_index() {
	awk -v n="\"$1\"" '$1 ~ /^mtd[0-9]+:$/ { i=$1; sub(/:$/, "", i); sub(/^mtd/, "", i); if (index($0, n)) { print i; exit } }' \
		/proc/mtd 2>/dev/null
}

# ---- v3 10 分区布局（chainloader 线）辅助 ----
# 判据：chainloader + reserve 两个分区名同时存在（原厂 19 表 / 旧 mtdnl 表都没有）
um_is_v3() {
	[ -n "$(um_mtd_index chainloader)" ] && [ -n "$(um_mtd_index reserve)" ]
}

# 读分区大小（/proc/mtd 第 2 列，hex 串，不带 0x）
um_mtd_size() {
	awk -v n="mtd$1:" '$1==n {print $2; exit}' /proc/mtd 2>/dev/null
}

# 读 4 字节并输出 hex（um_magic <file> <offset>）
um_magic() {
	dd if="$1" bs=1 skip="$2" count=4 2>/dev/null | hexdump -v -n 4 -e '1/1 "%02x"'
}

# 主系统槽：回显 "<mtd编号> <字节偏移>"
#   优先 nsb_master（vendor 表，偏移 0）；否则 all_flash @0xC0000（mtdnl 表）
um_slot() {
	local idx
	idx="$(um_mtd_index nsb_master)"
	[ -n "$idx" ] && { echo "$idx 0"; return 0; }
	idx="$(um_mtd_index all_flash)"
	[ -n "$idx" ] && { echo "$idx 786432"; return 0; }   # 786432 = 0xC0000
	return 1
}

# 读 32 位小端字段：um_u32 <file> <offset>
um_u32() {
	dd if="$1" bs=1 skip="$2" count=4 2>/dev/null | hexdump -v -n 4 -e '1/4 "%u"'
}

# ★★★ [2026-09-26] 不保留配置(-n) = **全量 overlay 复位**（用户令）。只能在实时系统做。
#
# 为什么只能在 platform_pre_upgrade（pivot 前）：此刻 overlay(rootfs_data) 正作为实时根
#   挂载着，`ubirmvol` 动整个卷必 EBUSY ⇒ z34 把它放在 platform_do_upgrade 里就是
#   **静默失败**（只落一条 WARN，LOID / 旧 uci / 旧 ctl / 旧 firewall.user 全部原样存活，
#   下次开机把新固件的修复整体遮蔽）。pivot 之后同样不行：stage2 虽 `umount -l /overlay`，
#   卷仍被 ubiblock/ubifs 引用 ⇒ 依旧 EBUSY。
#   ⇒ 正解是**文件级擦除**（overlayfs 允许在上层直接删文件，不受"卷被挂载"限制），
#     与 OpenWrt 复位按钮同款：`etc/rc.button/reset` = `jffs2reset -y && reboot`。
#
# 两层保障：
#   ① 原生 `jffs2reset -y`（fstools 2021-01-04）：已挂载 ⇒ mp=find_mount_point(v->blk,1);
#      overlay_delete(mp,0) 递归删光挂载点全部内容（连 upper/ work/ 目录本身）；
#      未挂载 ⇒ 只打 deadc0de 标记。⇒ **不能只靠它**（find_mount_point 未必匹配上）。
#   ② 手工清空挂载点：upper/ work/ 内容 + 挂载点根下其它条目；随后重建布局不变式。
#
# ⛔ 绝不碰 `.fs_state` 的"值"（只能确保它是 READY）：
#   · 本 build 的 /lib/preinit/06_ubi_volume 里 md_init_overlay_layout() 只在**缺失**时
#     补建 `.fs_state`，而它是 mount_root **之前**的 preinit 钩子 ⇒ 删掉它根本不会让
#     fstools 走 PENDING 自动复位那条路（会被补成 READY）——"删 .fs_state 触发复位"在本 build 不成立。
#   · 更危险：AXON fork 的 mount_overlay 要求 `.fs_state` 是 readlink="2"(READY) 的符号链接，
#     值不对会让 mount_root **静默退出**（无 pivot、/ 永远只读 ⇒ 等于刷成砖）。
#   ⇒ 这里只做 `ln -s 2 .fs_state`（重建为 READY），绝不删除、绝不改成 1(PENDING)。
#
# ⚠ 本函数跑在**实时系统**，可用完整 shell（不受铁律 125 的 RAM 根白名单约束）。
# ⚠ 全量复位会一并清掉 /configs（.mac_assign、confignew_encryption.cfg、webini/、xg040_loid…）、
#   /etc/config/*（全部 uci）、/etc/mac.conf、以及 /overlay/upper 下一切运行期改动。
#   其中 mac.conf 由厂商 rcS 每次开机 `ifconfig eth0 | sed 's/^.*HWaddr /WAN_MAC=/g'
#   >> /etc/mac.conf` **重新派生**（922/upper/etc/mac.conf 首对即真 MAC，其后全是重复追加）
#   ⇒ 不丢硬件 MAC；PON/LOID/宽带账号正是「不保留配置」本来就要清的对象。
#
# 列出需要清空的 rootfs_data 挂载点：fstype=ubifs + (挂载点白名单 或 源名含 rootfs_data)
# 双重判据，兼容 `mount -t ubifs ubi0:rootfs_data`（源=卷名）与 `mount <blk>`（源=/dev/ubiN_M）两种命名。
_ovl_targets() {
	awk '$3=="ubifs" && ($2=="/overlay" || $2=="/tmp/overlay" || $2=="/rom/overlay" || $1 ~ /rootfs_data/) {print $2}' /proc/mounts 2>/dev/null
}

_reset_overlay_full() {
	local mp e rc _list _ro
	# ① 原生工具（复位按钮同款）。已挂载 ⇒ 递归删文件；未挂载 ⇒ 打 deadc0de 标记。
	if [ -x /sbin/jffs2reset ]; then
		jffs2reset -y >/dev/null 2>&1
		rc=$?
		upgrade_log "  jffs2reset -y rc=$rc"
	else
		upgrade_log "  WARN: /sbin/jffs2reset 缺失, 只走手工擦除"
	fi
	# ② 手工清空挂载点（幂等：①已删则这里只重建布局）
	_list="$(_ovl_targets)"
	if [ -z "$_list" ]; then
		upgrade_log "  WARN: /proc/mounts 里找不到 rootfs_data 的 ubifs 挂载点, 手工擦除跳过"
	fi
	for mp in $_list; do
		mkdir -p "$mp/upper" "$mp/work" 2>/dev/null
		rm -rf "$mp/upper"/* "$mp/upper"/.[!.]* 2>/dev/null
		rm -rf "$mp/work"/*  "$mp/work"/.[!.]*  2>/dev/null
		for e in "$mp"/* "$mp"/.[!.]*; do
			case "${e##*/}" in upper|work|.fs_state) continue ;; esac
			[ -e "$e" ] || [ -L "$e" ] || continue
			rm -rf "$e" 2>/dev/null
		done
		# 布局不变式：upper/work 存在 + .fs_state = READY(2)（见上方 ⛔ 说明）
		rm -f "$mp/.fs_state" 2>/dev/null
		ln -s 2 "$mp/.fs_state" 2>/dev/null
		# ★ z56 ②：RW 探测 —— RO（UBIFS 损坏后只读重挂）下上面所有 rm 会**静默失败**，
		#   "overlay wiped" 是假成功（用户报过"只读+删不掉"）。实测写一下，写不进就诚实告警，
		#   不再假装擦干净；卷级重格交给 preinit 的 06_ubi_volume 在下次启动处理。
		if : > "$mp/.xg040_rwtest" 2>/dev/null; then
			rm -f "$mp/.xg040_rwtest" 2>/dev/null
			upgrade_log "  overlay wiped: $mp"
		else
			_ro=1
			upgrade_log "  WARN: $mp is READ-ONLY -- file-level reset ineffective (UBIFS corrupt?); preinit will reformat rootfs_data volume on next boot"
		fi
	done
	[ -n "$_ro" ] && upgrade_log "  !! overlay NOT fully wiped (read-only); rely on preinit 06_ubi_volume to reformat rootfs_data"
}

platform_pre_upgrade() {
	local f
	# 判据：保留配置时平台会传 backup ⇒ UPGRADE_BACKUP 非空（procd 从 json.backup 注入）；
	#       勾「不保留配置」时为空。SAVE_CONFIG(=0) 仅作二次确认（它不跨 ubus）。
	if [ -n "${UPGRADE_BACKUP:-}" ]; then
		upgrade_log "keep-config on (backup present): skip overlay reset"
		return 0
	fi
	[ "${SAVE_CONFIG:-0}" = "1" ] && { upgrade_log "keep-config on: skip overlay reset"; return 0; }

	upgrade_log "keep-config off (-n): FULL overlay reset -> factory state"
	_reset_overlay_full

	# 兜底/自检：PON 态文件若还在（例如 /configs 将来被改成独立挂载），补一刀并记日志
	for f in xg040_loid xg040_loid_applied xg040_pon_gated xg040_need_reboot \
	         xg040_authtype xg040_ploam xg040_password xg040_sn_need_reboot; do
		[ -e "/configs/$f" ] || continue
		rm -f "/configs/$f" 2>/dev/null
		upgrade_log "  (leftover) removed /configs/$f"
	done
	# 认证进程一并清掉，避免升级瞬间 PON 链路残留
	killall -9 epon_oam omciMgr 2>/dev/null
	upgrade_log "overlay reset complete; next boot is factory-clean (loid-gate holds PON)"
}

platform_check_image() {
	local img="$1" magic size filesize slot idx off end ha0 form fit ksz rsz

	# ★★★ v3 10 分区布局：分件刷（判据与完整说明见文件头）
	if um_is_v3; then
		filesize=$(wc -c < "$img" | awk '{print $1+0}')
		# rootfs 件是裸 squashfs，魔数在 0x0；kernel 件是 tf 头 + HDR3@0x2000
		if [ "$(um_magic "$img" 0)" = "68737173" ]; then	# "hsqs"
			idx="$(um_mtd_index rootfs)"
			rsz="$(um_mtd_size "$idx")"
			[ -n "$idx" ] && [ -n "$rsz" ] || {
				echo "Invalid platform: 'rootfs' partition not found in /proc/mtd"
				return 1
			}
			[ "$filesize" -le "$((0x$rsz))" ] || {
				echo "Image too large: $filesize > rootfs partition $((0x$rsz)) (mtd$idx)"
				return 1
			}
			echo "Image type: rootfs ($filesize B) -> mtd$idx (max $((0x$rsz)))"
			return 0
		fi
		magic=$(um_magic "$img" 8192)
		if [ "$magic" = "48445233" ]; then	# "HDR3" = kernel 件（tf 头 + HDR3@0x2000 + FIT@0x2100）
			fit=$(um_magic "$img" 8448)
			[ "$fit" = "d00dfeed" ] || {
				echo "Invalid image: FIT magic not found at 0x2100 (got '${fit:-none}')"
				return 1
			}
			idx="$(um_mtd_index kernel)"
			ksz="$(um_mtd_size "$idx")"
			[ -n "$idx" ] && [ -n "$ksz" ] || {
				echo "Invalid platform: 'kernel' partition not found in /proc/mtd"
				return 1
			}
			[ "$filesize" -le "$((0x$ksz))" ] || {
				echo "Image too large: $filesize > kernel partition $((0x$ksz)) (mtd$idx)"
				return 1
			}
			echo "Image type: kernel ($filesize B) -> mtd$idx (max $((0x$ksz)))"
			return 0
		fi
		echo "Invalid image: v3 layout accepts only HDR3 kernel (0x2000) or squashfs rootfs (0x0); got 0x2000='${magic:-none}'"
		return 1
	fi

	# HDR2 魔数（偏移 0x2000）
	magic=$(dd if="$img" bs=1 skip=8192 count=4 2>/dev/null | hexdump -v -n 4 -e '1/1 "%02x"')
	[ "$magic" = "48445232" ] || {
		echo "Invalid image: HDR2 magic not found at 0x2000 (got '${magic:-none}')"
		return 1
	}

	# HDR2.size（偏移 0x2008, LE）—— 判两种格式（见文件头说明）
	size=$(um_u32 "$img" 8200)
	filesize=$(wc -c < "$img" | awk '{print $1+0}')
	if [ "$size" = "$filesize" ]; then
		form="ub"                       # ① repack31 .ub 整机包
	elif [ "$size" = "$((filesize - 8192))" ]; then
		form="tf"                       # ② mtdnl tf 主镜像
		ha0=$(um_u32 "$img" 160)        # tf 头 @0x00A0 必须 == HDR2.size
		[ "$ha0" = "$size" ] || {
			echo "Invalid image: tf header @0x00A0 ($ha0) != HDR2.size ($size)"
			return 1
		}
	else
		echo "Invalid image: HDR2 size $size matches neither file size $filesize (.ub) nor $((filesize - 8192)) (tf image)"
		return 1
	fi

	slot="$(um_slot)" || {
		echo "Invalid platform: neither 'nsb_master' nor 'all_flash' in /proc/mtd"
		return 1
	}
	idx="${slot%% *}"; off="${slot##* }"
	end=$(( off + filesize ))

	# ★ mtdnl 布局（off != 0）拒 .ub：其 filesystem@1 落在镜像内 0x458E68 ⇒ flash 0x518E68，
	#   与 mtd3 rootfs 固定 0x540000 错位 0x27198 ⇒ 刷完 rootfs 挂不上
	if [ "$off" != "0" ] && [ "$form" = "ub" ]; then
		echo "Invalid image for this layout (mtdnl/all_flash): '.ub' 整机包的 rootfs 会落在"
		echo "  flash 0x518E68，而本布局 rootfs 分区固定在 0x540000（错位 0x27198）。"
		echo "  请改刷 mtdnl tf 主镜像（HDR2.size == 文件长度 - 0x2000），如 mtdnl-mainimg.bin"
		return 1
	fi

	# 槽区预算：0xC0000 .. 0x2940000
	[ "$filesize" -le 42991616 ] || {
		echo "Image too large: $filesize > 42991616 (main slot 0xC0000..0x2940000)"
		return 1
	}
	[ "$end" -le $(( 0xC0000 + 42991616 )) ] || {
		echo "Image overruns main slot end 0x2940000 (end=0x$(printf '%x' $end))"
		return 1
	}
	return 0
}

platform_do_upgrade() {
	local img="$1" filesize slot idx off _probe _p magic what

	# ★★★ v3 10 分区布局：分件刷（判据与完整说明见文件头）
	#   只写目标分区，绝不碰 all_flash / chainloader / bootloader。
	if um_is_v3; then
		filesize=$(wc -c < "$img" | awk '{print $1+0}')
		if [ "$(um_magic "$img" 0)" = "68737173" ]; then	# "hsqs" = rootfs 件
			what="rootfs"
		elif [ "$(um_magic "$img" 8192)" = "48445233" ]; then	# "HDR3" = kernel 件
			what="kernel"
		else
			upgrade_log "FAIL: v3: unknown image type (0x0/0x2000 magic mismatch)"
			echo "Upgrade FAILED: unknown image type for v3 layout"
			return 1
		fi
		idx="$(um_mtd_index "$what")"
		[ -n "$idx" ] || {
			upgrade_log "FAIL: v3: no '$what' partition"
			echo "Upgrade FAILED: '$what' partition not found in /proc/mtd"
			return 1
		}
		# 写前门禁：分区打不开则中止（此刻还没动 flash，中止安全）
		_probe="$(mtd write /dev/null "/dev/mtd$idx" 2>&1)"
		case "$_probe" in
			*'Could not open mtd device'*|'')
				upgrade_log "FAIL: /dev/mtd$idx 打不开（只读 / 无 MTD_WRITEABLE / 节点缺失）"
				echo "Upgrade FAILED: /dev/mtd$idx not openable for write"
				echo "  排查: cat /proc/mtd ; ls -l /dev/mtd* ; cat /sys/class/mtd/mtd$idx/flags"
				return 1
				;;
		esac
		sync
		upgrade_log "v3 target: $what -> mtd$idx size=$filesize"
		# 整分区擦（与 chainloader 网页 flash_op 的先擦后写一致）
		mtd erase "/dev/mtd$idx" || \
			upgrade_log "WARN: mtd erase /dev/mtd$idx 返回非 0（坏块？）— 继续 write"
		mtd -f write "$img" "/dev/mtd$idx" || {
			upgrade_log "FAIL: mtd write /dev/mtd$idx"
			echo "Upgrade FAILED: mtd write /dev/mtd$idx"
			return 1
		}
		mtd verify "$img" "/dev/mtd$idx" || {
			upgrade_log "FAIL: mtd verify /dev/mtd$idx"
			echo "Upgrade verification FAILED ($what)"
			return 1
		}
		upgrade_log "v3 upgrade complete ($what -> mtd$idx, $filesize B)"
		return 0
	fi

	slot="$(um_slot)" || {
		upgrade_log "FAIL: no main-slot partition (nsb_master/all_flash)"
		echo "Upgrade FAILED: no main-slot partition found in /proc/mtd"
		return 1
	}
	idx="${slot%% *}"; off="${slot##* }"
	filesize=$(wc -c < "$img" | awk '{print $1+0}')
	sync
	upgrade_log "target: mtd$idx offset=$off size=$filesize"

	# ★★★ 写前预检 + 可写性探测（2026-09-25 真机实测**两次修正**）
	#  ⛔ 修正一：别用 `dd if=/dev/null of=/dev/mtdN bs=1 count=0` 判可写性。
	#     真机实测它对 mtd2/mtd3/mtd9 **全报「可写」**，而同一台机器上 mtd 写它们**全失败**
	#     ⇒ 该探针在本平台无效（`count=0` 时 dd 根本没打开输出，或它以 O_WRONLY 打开，
	#       而本内核 mtdchar 只对 O_RDWR 校验 MTD_WRITEABLE）。
	#  ★★★ 修正二（**09-24 那次网页升级失败的真正根因**）：别把设备写成裸 `mtdN`！
	#     上游 mtd.c 的 `mtd_open()` 只按 **/proc/mtd 里的「引号标签」** 匹配：
	#       `snprintf(name, sizeof(name), "\"%s\"", mtd)` + `strstr(dev, name)`，
	#     匹配不到才退化成 `open(mtd, O_RDWR|O_SYNC)` —— 此时 `mtd` 被当成**路径**。
	#     本板标签是 "kernel"/"rootfs"/"all_flash" ⇒ `mtd9` 既非标签、也不是存在的路径
	#     ⇒ `Could not open mtd device: mtd9` + `Can't open device for writing!`
	#     （真机 `/proc/mtd` 里 mtd9 在、`/dev/mtd9`(90:18) 也在、sysfs flags=`0x400`
	#       即 MTD_WRITEABLE 也在 ⇒ **不是只读、不是节点缺失**。）
	#  ⇒ 统一改用**绝对路径 `/dev/mtdN`**：`open()` 兜底直接命中，且与标签是否重名无关。
	#  探针本身：`mtd write /dev/null` 走 mtd 的**真打开路径**，写 0 字节 ——
	#  空镜像过不了 `image_check`（<4 B 即 fail），而它在 `mtd_unlock`/`mtd_write` **之前**
	#  ⇒ 一个字节都不会写，且不会留下半擦状态。
	#  （只用 case，不引入 grep/sed，保持本文件在 RAM 根白名单内的保守写法。）
	for _p in "$idx" 2 3; do
		if [ ! -e "/dev/mtd$_p" ]; then
			echo "probe: /dev/mtd$_p 缺失"; upgrade_log "probe: /dev/mtd$_p missing"
		else
			_probe="$(mtd write /dev/null "/dev/mtd$_p" 2>&1)"
			case "$_probe" in
				*'Could not open mtd device'*|'')
					echo "probe: /dev/mtd$_p 打不开（只读 / 无 MTD_WRITEABLE / 节点异常）"
					upgrade_log "probe: /dev/mtd$_p NOT openable for write" ;;
				*)
					echo "probe: /dev/mtd$_p 可写"
					upgrade_log "probe: /dev/mtd$_p writable" ;;
			esac
		fi
	done

	if [ "$off" = "0" ]; then
		# vendor 表：nsb_master 整槽写
		# ⚠ 擦失败**不能**中止：此刻主槽已擦空，中止 = 变砖。
		#   继续 write 即可 —— mtd write 自身逐块先擦后写。
		# ⚠ 目标分区打不开则 return 1（此刻还没动 flash，中止是安全的）——
		#   否则 do_stage2 不看返回值，会照样打印 "Upgrade completed" 并重启（**假成功**）。
		#   ★ 设备参数必须给**绝对路径** `/dev/mtdN`（裸 `mtdN` 不被 mtd_open 识别，见上）。
		_probe="$(mtd write /dev/null "/dev/mtd$idx" 2>&1)"
		case "$_probe" in
			*'Could not open mtd device'*|'')
				upgrade_log "FAIL: /dev/mtd$idx 打不开（只读 / 无 MTD_WRITEABLE / 节点缺失）"
				echo "Upgrade FAILED: /dev/mtd$idx not openable for write (see probe lines above)"
				echo "  排查: cat /proc/mtd ; ls -l /dev/mtd* ; cat /sys/class/mtd/mtd$idx/flags"
				return 1 ;;
		esac
		mtd erase "/dev/mtd$idx" || \
			upgrade_log "WARN: mtd erase /dev/mtd$idx 返回非 0（坏块？）— 继续 write"
		mtd write "$img" "/dev/mtd$idx" || {
			upgrade_log "FAIL: mtd write /dev/mtd$idx"
			return 1
		}
		mtd verify "$img" "/dev/mtd$idx" || {
			upgrade_log "FAIL: mtd verify /dev/mtd$idx"
			echo "Upgrade verification FAILED"
			return 1
		}
	else
		# ★★★ mtdnl 表：按分区**分段写**（kernel -> mtd2、rootfs -> mtd3）。
		#   为什么不走 all_flash 视图：它是 offset=0、size=全片的整片视图，`mtd -o` 又**不是**写入
		#   偏移（只是 fixtrx 的镜像头偏移）⇒ 会从 **flash 0x0** 开始写 28 MB，**覆盖 bootloader**。
		#   （09-24 那次侥幸没变砖，是因为设备参数写成裸 `mtd9` 没被 mtd_open 认出来，见上。）
		#   kernel 段 = 镜像前 0x480000 (4,718,592 B) -> mtd2 "kernel"（大小恰好 0x480000）
		#   rootfs 段 = 镜像其余 (~24 MB)              -> mtd3 "rootfs"（36 MiB 容得下）
		#
		# ★★★ z38d（2026-09-25 四代构建逐字节实测）：kernel 段做**差分写** —— 内核不变时几乎不碰 mtd2。
		#   事实：kernel 段里只有 **8 个字节**随 rootfs 长度变，全是「rootfs 长度」的副本：
		#     @0x00A1 tf@0x00A0 / @0x00C1 tf@0x00C0 / @0x2009 HDR2.size / @0x2055 @0x2054
		#     @0x2106 FIT.totalsize / @0x210E FIT.off_dt_strings / @0x2126 FIT.size_dt_struct
		#     @0x47FFFA 段尾长度副本
		#   （z27 vs z38b：全段 4.5 MB 逐字节比对，**只有这 8 字节不同**，LZMA 流与 hash@1 完全一致。）
		#   但这 8 字节**是 U-Boot 解析 FIT 用的** ⇒ 陈旧会让 U-Boot 报 FDT_ERR_BADSTRUCTURE /
		#   Can't get node offset for image unit name: 'filesystem@1'（真机踩过）⇒ 不能一个字节都不写。
		#   折中：**逐块（= erasesize）比对，只重写真正不同的块**。
		#   典型 = 第 0 块 + 最后一块 = 256 KiB，而不是 4.5 MB。
		#   ⚠ 差分写只能用 `mtd -p <分区内偏移> write`（上游 mtd.c 源码逐条确认）：
		#     · `mtd erase` 是**整分区**从 0 擦 ⇒ 局部写绝不能先 mtd erase
		#     · `-p` 同时作用于写入的 lseek 与 MEMERASE 的 start ⇒ 只擦目标块
		#     · `mtd verify` **不认 `-p`**（永远从分区 0 读）⇒ 回读校验只能用 dd + md5sum
		#     · `mtd write` 对无已知魔数的裸数据放行；仍加 `-f`，防某块首 4 字节恰好撞魔数
		#   顺序：**先 kernel 后 rootfs** —— 万一 rootfs 写失败，设备仍是「新头 + 旧 rootfs」，
		#   而内核没变 ⇒ 仍能起来（可恢复）。
		local m2 m3 seg=/tmp/.slotseg kseg=4718592 khex kesh _kblk _kn _i _a _b _c _kdiff _kdn _d
		m2="$(um_mtd_index kernel)"; m3="$(um_mtd_index rootfs)"
		[ -n "$m2" ] && [ -n "$m3" ] || {
			upgrade_log "FAIL: /proc/mtd 里找不到 kernel/rootfs 分区"
			echo "Upgrade FAILED: kernel/rootfs partition not found"
			return 1
		}
		# 分区几何自检（分区表若改过，先报出来，不盲写）
		khex="$(awk -v n="mtd$m2:" '$1==n {print $2; exit}' /proc/mtd)"
		kesh="$(awk -v n="mtd$m2:" '$1==n {print $3; exit}' /proc/mtd)"
		[ -n "$khex" ] && [ -n "$kesh" ] || {
			upgrade_log "FAIL: 读不到 mtd$m2 的 size/erasesize"
			echo "Upgrade FAILED: cannot read mtd$m2 geometry from /proc/mtd"
			return 1
		}
		[ "$((0x$khex))" = "$kseg" ] || {
			upgrade_log "FAIL: mtd$m2 大小 0x$khex != kernel 段 $kseg"
			echo "Upgrade FAILED: kernel partition size mismatch"
			return 1
		}
		[ "$((0x$kesh))" -gt 0 ] || {
			upgrade_log "FAIL: mtd$m2 erasesize 非法（0x$kesh）"
			echo "Upgrade FAILED: bad erasesize on mtd$m2"
			return 1
		}
		# 写前门禁：分区打不开（只读 / 无 MTD_WRITEABLE / 节点缺失）则 return 1。
		# 此刻还没动 flash，中止安全；不 return 就会「假成功」。
		for _d in "$m2" "$m3"; do
			_probe="$(mtd write /dev/null "/dev/mtd$_d" 2>&1)"
			case "$_probe" in
				*'Could not open mtd device'*|'')
					upgrade_log "FAIL: /dev/mtd$_d 打不开（只读 / 无 MTD_WRITEABLE / 节点缺失）"
					echo "Upgrade FAILED: /dev/mtd$_d not openable for write (see probe lines above)"
					echo "  排查: cat /proc/mtd ; ls -l /dev/mtd* ; cat /sys/class/mtd/mtd$_d/flags"
					return 1 ;;
			esac
		done

		# --- ① kernel 段：逐块差分（内核不变 ⇒ 通常只写 0~2 块）---
		_kblk=$(( 0x$kesh ))          # 擦除块大小（本板 0x20000 = 128 KiB）
		_kn=$(( kseg / _kblk ))       # 36 块
		_kdiff=""; _kdn=0
		_i=0
		while [ "$_i" -lt "$_kn" ]; do
			_a="$(dd if="$img" bs="$_kblk" skip="$_i" count=1 2>/dev/null | md5sum)"
			_a="${_a%% *}"
			_b="$(dd if="/dev/mtd$m2" bs="$_kblk" skip="$_i" count=1 2>/dev/null | md5sum)"
			_b="${_b%% *}"
			if [ "$_a" != "$_b" ]; then
				_kdiff="$_kdiff $_i"
				_kdn=$(( _kdn + 1 ))
			fi
			_i=$(( _i + 1 ))
		done
		upgrade_log "kernel seg: $_kdn/$_kn blocks differ (blk=$_kblk)"

		if [ "$_kdn" = "0" ]; then
			# ★ 内核 + 长度副本都一致 ⇒ 一个字节都不写 mtd2（这就是「只写 rootfs」）
			echo "kernel 段与设备逐块一致 ⇒ 跳过 mtd$m2（0 字节写入）"
			upgrade_log "kernel segment identical -> mtd$m2 untouched"
		elif [ "$_kdn" -le 8 ]; then
			# 只擦/写差异块。mtd verify 不认 -p ⇒ 回读校验用 dd + md5sum。
			for _i in $_kdiff; do
				dd if="$img" of=/tmp/.kblk bs="$_kblk" skip="$_i" count=1 2>/dev/null || {
					upgrade_log "FAIL: 取 kernel 块 $_i 失败"
					echo "Upgrade FAILED: cannot read kernel block $_i"; return 1; }
				mtd -f -p $(( _i * _kblk )) write /tmp/.kblk "/dev/mtd$m2" || {
					upgrade_log "FAIL: mtd -p $(( _i * _kblk )) write mtd$m2"
					echo "Upgrade FAILED: mtd write mtd$m2 block $_i"; return 1; }
				_a="$(md5sum /tmp/.kblk)"; _a="${_a%% *}"
				_c="$(dd if="/dev/mtd$m2" bs="$_kblk" skip="$_i" count=1 2>/dev/null | md5sum)"
				_c="${_c%% *}"
				[ "$_c" = "$_a" ] || {
					upgrade_log "FAIL: kernel 块 $_i 回读不符"
					echo "Upgrade verification FAILED (kernel block $_i)"; return 1; }
				upgrade_log "kernel blk $_i rewritten + verified"
			done
			rm -f /tmp/.kblk
			echo "kernel 段差分写 $_kdn 块（$(( _kdn * _kblk )) B，原需 $kseg B）"
		else
			# 差异过多 ⇒ 内核真变了（或设备上装的不是本系内核）⇒ 退回整段写
			upgrade_log "kernel seg: $_kdn diffs too many -> full rewrite"
			rm -f "$seg"
			dd if="$img" of="$seg" bs=4096 count=1152 2>/dev/null || {
				upgrade_log "FAIL: 拆 kernel 段失败"
				echo "Upgrade FAILED: cannot split kernel segment"; return 1; }
			[ "$(wc -c < "$seg" | awk '{print $1+0}')" = "$kseg" ] || {
				upgrade_log "FAIL: kernel 段长度不符"
				echo "Upgrade FAILED: kernel segment length mismatch"; return 1; }
			mtd erase "/dev/mtd$m2" || upgrade_log "WARN: mtd erase /dev/mtd$m2 非 0（坏块？）— 继续 write"
			mtd -f write "$seg" "/dev/mtd$m2" || {
				upgrade_log "FAIL: mtd write mtd$m2"
				echo "Upgrade FAILED: mtd write mtd$m2"; return 1; }
			mtd verify "$seg" "/dev/mtd$m2" || {
				upgrade_log "FAIL: mtd verify mtd$m2"
				echo "Upgrade verification FAILED (kernel)"; return 1; }
			rm -f "$seg"
		fi

		# --- ② rootfs 段：总是整段写（复用同一临时文件；≈24 MB，需 /tmp 有空间）---
		rm -f "$seg"
		dd if="$img" of="$seg" bs=4096 skip=1152 2>/dev/null || {
			upgrade_log "FAIL: 拆 rootfs 段失败（/tmp 空间不足？）"
			echo "Upgrade FAILED: cannot split rootfs segment (tmpfs full?)"; return 1; }
		[ "$(wc -c < "$seg" | awk '{print $1+0}')" = "$((filesize - kseg))" ] || {
			upgrade_log "FAIL: rootfs 段长度不符"
			echo "Upgrade FAILED: rootfs segment length mismatch"; return 1; }
		upgrade_log "writing rootfs segment -> mtd$m3"
		mtd erase "/dev/mtd$m3" || upgrade_log "WARN: mtd erase /dev/mtd$m3 非 0（坏块？）— 继续 write"
		mtd -f write "$seg" "/dev/mtd$m3" || {
			upgrade_log "FAIL: mtd write mtd$m3"
			echo "Upgrade FAILED: mtd write mtd$m3"; return 1; }
		mtd verify "$seg" "/dev/mtd$m3" || {
			upgrade_log "FAIL: mtd verify mtd$m3"
			echo "Upgrade verification FAILED (rootfs)"; return 1; }
		rm -f "$seg"
	fi

	# ★ [2026-09-26] 「不保留配置」(-n) 的全量 overlay 复位**不在此处**：
	#   本函数已在 pivot 到 RAM 根之后运行；overlay(rootfs_data) 即便被 stage2
	#   `umount -l /overlay` 也仍被 ubiblock/ubifs 引用 ⇒ ubirmvol / ubi ioctl 一律 EBUSY
	#   ⇒ 放这里只会静默失败（z34 旧实现即此坑）。
	#   真正的全量复位由 platform_pre_upgrade() 在**实时系统**(pivot 前)做文件级擦除
	#   完成（jffs2reset -y + 手工清挂载点 + 删 .fs_state，见上方该函数）。
	#   此处只保留判据注释，绝不 return —— 主镜像已写入，中止即变砖。

	upgrade_log "upgrade complete (mtd$idx off=$off)"
	return 0
}

platform_copy_config() {
	# 配置在 apps 分区的 overlay 上，本脚本只写主槽，无需额外拷贝
	return 0
}
