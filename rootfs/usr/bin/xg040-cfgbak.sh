#!/bin/sh
# ★625 (2026-11-09) cfg_backup 定时备份: 光猫不能因断电丢配置断网
# ★625c-r2 (2026-11-09) 备份落点按分区表分流（用户拍板）:
#   厂商 19 分区表机 (/proc/mtd 有 nsb_master): 必要配置 tar 后暂存到
#     mtd10 "config" 分区【末尾最后一个擦除块】(自留块)。
#     铁律: mtd10 其余字节永不触碰, 原厂数据保持不变
#     (厂商 mtd_drv.ko 按分区名读 config 开头数据, 更不能碰)。
#     写前块头判定: 1f8b=上次的备份(擦写更新) / ffffffff=空块(直写) /
#     其他=原厂数据(拒绝写入并报错)。
#     更新备份 = 只擦写自留块 (裸分区无文件系统, NAND 只能 1->0 写,
#     0->1 必须整块 MEMERASE; mtd_debug erase 只作用于自留块)。
#   mtdnl 机: 维持 ★625 卷内备份 (ubi0:cfg_backup, cfgbak.tgz/cfgbak.prev 轮换)。
#
# 回灌由 preinit (lib/preinit/06_ubi_volume ★625/625c) 在 rootfs_data 重格后自动完成。
# 手动: xg040-cfgbak.sh backup

MNT=/mnt/cfgbak
CUR=$MNT/cfgbak.tgz
NEW=/tmp/.cfgbak.new

# ★2026-11-19 收敛备份清单(用户令): 只保 注册/拨号/LAN管理/zerotier/ddns。
#   原 TARLIST 整目录 etc/config 会把 passwall/代理类残留一起灌回(11-19 真机卡顿根因)。
#   ddns 树里默认不存在, 用 cfg_paths 存在性过滤, 装了才纳入。
TARLIST="etc/config/network
	etc/config/xpon
	etc/config/xg040
	etc/config/firewall
	etc/config/xg040-net
	etc/config/mcastfix
	etc/config/zerotier
	etc/config/ddns
	etc/config/dropbear
	etc/shadow"

# ★ PON 自检 P1-3 (2026-11-15): 备份纳入 /configs 的 PON 凭据
#   /configs 在本移植里是 rootfs 上的普通目录(可写 overlay)。LOID / authtype /
#   ploam / password / 厂商 DB 都落这里; 旧 TARLIST 只有 etc/* ⇒ 坏卷重格回灌后
#   凭据全丢, 配置清成出厂态(与 B 现象叠加)。
#   tar 用 -C / 打相对路径, preinit md_restore_etc 用 `tar xzf -C upper` 解包,
#   `configs/xxx` 恰好回到运行时 /configs/xxx, 无需改回灌侧。
#   只纳入**存在**的文件, 避免 tar 对不存在路径报错; confignew.cfg(厂商 DB)
#   体积不可控, 单独放在最后, 厂商表机自留块放不下时降级跳过(见 make_tgz)。
CFG_SMALL="xg040_loid xg040_loid_applied xg040_authtype xg040_ploam
	xg040_password xg040_pon_gated xg040_need_reboot xg040_sn_need_reboot
	loidRecord.txt hgu_slid pon_mode_target autoXeponMode autoXgponMode noomci"
CFG_DB="confignew.cfg"

# $1=1 时连厂商 DB 一起纳入。输出是一串相对路径, 调用处不加引号交给 shell 分词
# (与 TARLIST 原有用法一致; 候选项均为固定文件名, 无空格)。
cfg_paths() {
	local x l=""
	# 只纳入存在的文件: ddns 等可选包没装时跳过, 避免 tar 对不存在路径报错
	for x in $TARLIST; do
		[ -f "/$x" ] && l="$l $x"
	done
	for x in $CFG_SMALL; do
		[ -f "/configs/$x" ] && l="$l configs/$x"
	done
	if [ "$1" = "1" ] && [ -f "/configs/$CFG_DB" ]; then
		l="$l configs/$CFG_DB"
	fi
	printf '%s' "${l# }"
}

is_vendor() {
	grep -q nsb_master /proc/mtd 2>/dev/null
}

# 按名字精确匹配找 config 裸分区序号 (绝不硬编码)
cfg_mtd_index() {
	awk '$4 == "\"config\"" { i = $1; sub("mtd", "", i); sub(":", "", i); print i; exit }' /proc/mtd 2>/dev/null
}

# 自留块几何 -> "idx offset erasesize" (分区末尾最后一个擦除块)
cfg_mtd_geo() {
	local idx sz es
	idx=$(cfg_mtd_index)
	[ -n "$idx" ] || return 1
	sz=$(cat "/sys/class/mtd/mtd$idx/size" 2>/dev/null)
	es=$(cat "/sys/class/mtd/mtd$idx/erasesize" 2>/dev/null)
	case "$sz$es" in ''|*[!0-9]*) return 1;; esac
	[ "$sz" -gt "$es" ] || return 1
	echo "$idx $((sz - es)) $es"
}

make_tgz() {
	local geo es sz
	rm -f "$NEW"
	tar czf "$NEW" -C / $(cfg_paths 1) 2>/dev/null
	[ -s "$NEW" ] || return 1
	# 厂商 19 表机只借 mtd "config" 分区末尾一个擦除块: 厂商 DB 撑爆时
	# 降级为「只保 etc/* + 小凭据」, 保证备份本身仍能成功写入(backup_mtd 里
	# 还有一道 fsize > es 的硬闸, 这里提前去掉大件免得整份备份被拒)。
	if is_vendor; then
		geo=$(cfg_mtd_geo) || return 0
		set -- $geo; es=$3
		sz=$(wc -c < "$NEW")
		if [ "$sz" -gt "$es" ]; then
			rm -f "$NEW"
			tar czf "$NEW" -C / $(cfg_paths 0) 2>/dev/null
			[ -s "$NEW" ] || return 1
			echo "cfgbak: /configs/$CFG_DB too large for spare block -> skipped (etc/* + credentials kept)"
		fi
	fi
	return 0
}

# 厂商表机: 暂存到 mtd10 "config" 末尾自留块
backup_mtd() {
	local geo idx off es head fsize
	geo=$(cfg_mtd_geo)
	if [ -z "$geo" ]; then
		echo "cfgbak: mtd config partition not usable"
		exit 1
	fi
	set -- $geo
	idx=$1; off=$2; es=$3
	[ -e "/dev/mtd$idx" ] || mknod "/dev/mtd$idx" c 90 $((idx * 2)) 2>/dev/null
	[ -e "/dev/mtdblock$idx" ] || mknod "/dev/mtdblock$idx" b 31 "$idx" 2>/dev/null
	make_tgz || { echo "cfgbak: tar failed"; rm -f "$NEW"; exit 1; }
	fsize=$(wc -c < "$NEW")
	if [ "$fsize" -gt "$es" ]; then
		echo "cfgbak: backup ($fsize) > erase block ($es), aborted"
		rm -f "$NEW"
		exit 1
	fi
	# 块头判定: 只允许动自己的备份或空块, 其他一律拒绝
	head=$(dd if="/dev/mtdblock$idx" bs=1 skip="$off" count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
	case "$head" in
		1f8b*) mtd_debug erase "/dev/mtd$idx" "$off" "$es" >/dev/null 2>&1 || { echo "cfgbak: erase failed"; rm -f "$NEW"; exit 1; } ;;
		ffffffff) : ;;
		*) echo "cfgbak: spare block in use (head=$head), refused - mtd config untouched"; rm -f "$NEW"; exit 1 ;;
	esac
	if ! mtd_debug write "/dev/mtd$idx" "$off" "$fsize" "$NEW" >/dev/null 2>&1; then
		echo "cfgbak: write failed"
		rm -f "$NEW"
		exit 1
	fi
	rm -f "$NEW"
	sync
	if dd if="/dev/mtdblock$idx" bs=1024 skip=$((off / 1024)) 2>/dev/null | zcat 2>/dev/null | tar t >/dev/null 2>&1; then
		echo "cfgbak: backup ok -> mtd$idx offset $off ($fsize bytes, rest untouched)"
	else
		echo "cfgbak: write verify FAILED"
		exit 1
	fi
}

# mtdnl 机: 写 ubi0:cfg_backup 卷 (★625 原逻辑)
mount_bak() {
	[ -d "$MNT" ] || mkdir -p "$MNT"
	grep -q ' /mnt/cfgbak ubifs ' /proc/mounts 2>/dev/null && return 0
	mount -t ubifs ubi0:cfg_backup "$MNT" 2>/dev/null
}

backup_ubi() {
	if ! mount_bak; then
		echo "cfgbak: cfg_backup volume unavailable"
		exit 1
	fi
	if [ -f "$CUR" ]; then
		cp "$CUR" "$CUR.tmp" && sync && mv "$CUR.tmp" "$MNT/cfgbak.prev"
	fi
	make_tgz || { echo "cfgbak: tar failed"; rm -f "$NEW"; exit 1; }
	sync
	mv "$NEW" "$CUR"
	sync
	echo "cfgbak: backup ok ($(du -h "$CUR" | cut -f1))"
}

case "$1" in
	backup|'')
		if is_vendor; then backup_mtd; else backup_ubi; fi ;;
	*) echo "usage: $0 [backup]"; exit 1 ;;
esac
