#!/bin/sh
# PON 模式检测/切换共用函数（检测与切换同源：切换写入 flash 的值 == 检测出来的值）
# [2026-09-23] 检测主源 = cmdline onu_type（bootloader/fdt 决定，每板确定，与 flash 是否初始化无关，最稳妥）。
#   ★ 2026-10-26 更正（重要）：Pon.Uplink.Mode **就是判别字段**，不是能力位图。
#     3 = XGPON1 / 7 = 10GEPON_ASYM；EPON 变体是**单独的板型目录**（如 XG040GTF-XEPON=7）。
#     此前「同为 7、非判别字段」的结论是错的 —— 当时本板 hcfg.conf 被改成了 7，
#     导致 cfgmgr 走 EPON 分支、omciMgr 永不启动（无 OMCI ⇒ OLT 不下发 VLAN41 ⇒ 不能拨号）。
#   ★ 该值是 cfgmgr 的模式真源：cfg_bootPonMgt 经 ri_get_uplink_init_mode() **直接读 hcfg**，
#     与 modedata.txt / DB 的 InitPonMode 无关（那两个都是 cfgmgr 的**输出**）。
#     由 rcS 的 /usr/script/hcfg_pon_mode.sh 在 `insmod hcfg.ko` **之前**按
#     /configs/pon_mode_target > cmdline onu_type 校正，所以切换后重启即按新模式执行。
#   本文件只负责「检测目标模式 + 写 flash」，不负责 cfgmgr 的分支选择。
#   09-22 判据（用户亲定）：onu_type 第一 hex 位 6x=XGPON / 7x=XGSPON / 2x,3x,4x,5x,cx=XEPON / 1x=GPON。
#   flash 当前值走 ritool getuplinkmode（双模机较准），getsysponmode 仅兜底。

# raw 串 -> sys onumode 接受的规范令牌（flash 写入用）
uplink_to_onumode() {
	local s=$(echo "$1" | tr 'A-Z' 'a-z' | tr -d '\r\n\t ')
	case "$s" in
		*xgspon*)       echo xgspon ;;
		*xgpon*)        echo xgpon ;;
		*xepon*|*epon*) echo xepon_asy ;;
		*ng2*)          echo ng2_10g_asy ;;
		*gpon*)         echo gpon ;;
		*)              echo "" ;;
	esac
}

# 期望家族（最稳妥 = cmdline onu_type；返回 sys onumode 规范令牌）
bootargs_pon_family() {
	local ot
	ot=$(cat /proc/cmdline 2>/dev/null | tr ' ' '\n' | grep '^onu_type=' | cut -d= -f2 | tr -d '\r\n\t ')
	ot=${ot#0x}; ot=${ot#0X}
	case "$ot" in
		6*)                echo xgpon ;;
		7*)                echo xgspon ;;
		2*|3*|4*|5*|c*|C*) echo xepon_asy ;;
		1*)                echo gpon ;;
		*)                 echo "" ;;
	esac
}

# 检测/期望模式 = cmdline（主源，最稳妥）；仅当 cmdline 缺 onu_type 才兜底 ritool
detect_pon_mode() {
	local m
	m=$(bootargs_pon_family)
	[ -n "$m" ] && { echo "$m"; return; }
	m=$(uplink_to_onumode "$(/sbin/ritool getuplinkmode 2>/dev/null)")
	[ -n "$m" ] && { echo "$m"; return; }
	m=$(uplink_to_onumode "$(/sbin/ritool getsysponmode 2>/dev/null)")
	[ -n "$m" ] && { echo "$m"; return; }
	echo ""
}

# flash 当前家族（sys onumode 写入的目标；双模机 getuplinkmode 较准）
# 注意：只取 flash 现状，绝不回退到 cmdline（否则永远等于期望值 -> 写 flash 的纠错网失效）
flash_pon_mode() {
	local m
	m=$(uplink_to_onumode "$(/sbin/ritool getuplinkmode 2>/dev/null)")
	[ -n "$m" ] && { echo "$m"; return; }
	m=$(uplink_to_onumode "$(/sbin/ritool getsysponmode 2>/dev/null)")
	[ -n "$m" ] && { echo "$m"; return; }
	echo ""
}
