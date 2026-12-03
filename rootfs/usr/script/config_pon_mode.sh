#!/bin/sh
# PON 模式：检测与切换同源 —— 切换写入 flash 的值 == 检测出来的值（期望值）。
# [2026-10-21 恢复 auto(按板型判定)] 用户令恢复 z69 删掉的「无锁定时回退 detect_pon_mode」兜底。
#   [2026-10-09 z69 纯手动] 曾改成唯一来源 = /configs/pon_mode_target，无锁定则 flash 原样不动。
#   ★ 恢复原因：xpon_10g.ko 的 gpon_init 只在 mode ∈ {6,7,8,9,10} 时才调 ploam_init 建
#     PLOAM tasklet；开机模式若不在该集合（如 xepon_asy 而实线路是 XGPON），tasklet_struct
#     全零 -> PON 中断触发 -> tasklet_action 调 func==NULL -> pc=0x0 内核 panic。
#     兜底就是把开机模式按板型（bootargs onu_type）纠回正确值的那层保护。
#   三级优先：① /configs/pon_mode_target(用户锁定) ② detect_pon_mode(cmdline onu_type)
#   ③ 都拿不到 -> return 0，flash 保持原样。
# [2026-09-23] 期望值主源 = cmdline onu_type（最稳妥）；flash 当前值走 getuplinkmode。
#   退役 Pon.Uplink.Mode(=7) 作为判据（非判别字段）。noReboot 必带（铁律 58）。
export LD_LIBRARY_PATH=/opt/vendor/lib:/usr/vendor/lib:/lib:/usr/lib:/lib64
. /usr/script/pon_common.sh 2>/dev/null || true

configPonMode()
{
	# ① 用户锁定优先（/configs/pon_mode_target: xgpon|xepon）
	local TARGET=""
	if [ -f /configs/pon_mode_target ]; then
		case "$(cat /configs/pon_mode_target 2>/dev/null | tr -d ' \t\r\n')" in
			xgpon) TARGET=xgpon ;;
			xepon) TARGET=xepon_asy ;;
		esac
	fi
	# ② 否则用 cmdline 检测值（最稳妥）—— [2026-10-21 恢复 auto]
	[ -z "$TARGET" ] && TARGET=$(detect_pon_mode)

	if [ -z "$TARGET" ]; then
		echo ">>>>> no PON mode detectable (no pon_mode_target, cmdline onu_type absent), keep flash unchanged"
		return 0
	fi

	# flash 当前值（与期望值比对，决定要不要写）
	local CUR=$(flash_pon_mode)
	echo ">>>>> target=$TARGET (pon_mode_target > cmdline onu_type)  current(flash)=$CUR (ritool getuplinkmode)"

	if [ "$CUR" = "$TARGET" ]; then
		echo ">>>>> flash already $TARGET, skip"
		return 0
	fi
	echo ">>>>> switch flash pon mode -> $TARGET (sys onumode $TARGET noReboot)"
	sys onumode "$TARGET" noReboot
	sync
}

configPonMode
