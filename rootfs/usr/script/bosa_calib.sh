#!/bin/sh
# bosa_calib.sh — BOSA 校准的"应用"入口（把 /configs/bosa/ 的种子交到驱动侧）
#
# 与 gen_bosa_calib.sh 的分工:
#   gen_bosa_calib.sh   : 备份文件 -> 离线解析 -> 落 /configs/bosa/（数据准备）
#   bosa_calib.sh apply : 校验种子 -> 让驱动读到它（应用）
#
# 为什么不默认 rmmod/insmod: en7572.ko 被 xpon 链依赖，强卸会短断光链路。
#   默认只做校验 + 记录；要立即生效必须显式给 --reload。
#
# 用法: bosa_calib.sh {apply|status} [--reload]
#   status : 只看不改
#   apply  : 校验 + 写日志；带 --reload 时额外重载 en7572.ko（会短暂断链）

DIR=/configs/bosa
CONF="$DIR/en7572_bob.conf"
CFGBOB="$DIR/cfg.bob"
LOG=/tmp/xg040_bosa.log
KO=/lib/modules/en7572.ko

RELOAD=0
for a in "$@"; do [ "$a" = "--reload" ] && RELOAD=1; done

log() { echo "$(date '+%F %T') $*" >> "$LOG" 2>/dev/null; }

show() {
	echo "== BOSA 校准种子 =="
	if [ -f "$CONF" ]; then
		echo "  en7572_bob.conf : $(wc -c < "$CONF" 2>/dev/null | tr -d ' ') 字节  md5=$(md5sum "$CONF" 2>/dev/null | cut -d' ' -f1)"
		HEX=$(head -c 2 "$CONF" 2>/dev/null | hexdump -v -e '/1 "%02x"' 2>/dev/null)
		echo "  起始 2 字节     : $HEX"
	else
		echo "  en7572_bob.conf : 缺失"
	fi
	if [ -f "$CFGBOB" ]; then
		echo "  cfg.bob         : $(wc -c < "$CFGBOB" 2>/dev/null | tr -d ' ') 字节  md5=$(md5sum "$CFGBOB" 2>/dev/null | cut -d' ' -f1)"
	else
		echo "  cfg.bob         : 缺失（BOSA SN，不在 mtd6 内）"
	fi
	if [ -d /sys/module/en7572 ]; then
		echo "  驱动 en7572     : 已加载"
	else
		echo "  驱动 en7572     : 未加载"
	fi
}

check() {
	[ -f "$CONF" ] || { echo "ERROR: $CONF 不存在，请先上传 bosa.bin"; log "apply 失败: conf 缺失"; return 1; }
	S=$(wc -c < "$CONF" 2>/dev/null | tr -d ' ')
	[ "${S:-0}" -eq 512 ] || { echo "ERROR: $CONF 为 ${S:-0} 字节，应为 512"; log "apply 失败: 长度 $S"; return 1; }
	HEX=$(head -c 512 "$CONF" 2>/dev/null | hexdump -v -e '/1 "%02x"' 2>/dev/null)
	NOTFF=$(printf '%s' "$HEX" | tr -d 'f')
	[ -n "$NOTFF" ] || { echo "ERROR: $CONF 全 0xFF（空片），拒绝应用"; log "apply 失败: 全 ff"; return 1; }
	return 0
}

case "${1:-status}" in
	status)
		show
		exit 0 ;;
	apply)
		check || exit 1
		M=$(md5sum "$CONF" 2>/dev/null | cut -d' ' -f1)
		log "apply: conf md5=$M size=512"
		echo "OK: $CONF 校验通过 (512 字节, md5=$M)"
		if [ "$RELOAD" = "1" ]; then
			# ★2026-11-21 修: 旧实现只 rmmod/insmod en7572.ko 一个模块 ——
			#   真机实测 insmod 常失败 (模块被 xpon 链占用 / sif 依赖顺序), 且即便成功
			#   也没卸 bosa_en7572、没重建 /dev/bosa、没重放逐台校准到芯片 => 光层没复位。
			#   改为复用冷启动整条光层链 boot_bosa.sh (bosa_check -> insmod en7572
			#   -> bosa_load.sh: load bosa_en7572 + 重建 /dev/bosa + 重放校准),
			#   与开机点亮激光完全同一条路径, 最安全。
			if [ -x /usr/script/boot_bosa.sh ]; then
				grep -q '^bosa_en7572 ' /proc/modules 2>/dev/null && rmmod bosa_en7572 2>/dev/null
				grep -q '^en7572 ' /proc/modules 2>/dev/null && rmmod en7572 2>/dev/null
				sleep 2
				_bid=$(/sbin/ritool dump 2>/dev/null | grep BoardID | awk -F ':' '{print $2}' | tr -d ' \t\r\n')
				/usr/script/boot_bosa.sh "$_bid" >>"$LOG" 2>&1
				_n=$(grep -cE '^(en7572|bosa_en7572) ' /proc/modules 2>/dev/null)
				echo "已重放光层加载链 boot_bosa.sh（en7572/bosa_en7572 loaded=$_n，光链路短暂中断）"
				log "apply: boot_bosa.sh 重放完成 loaded=$_n"
			elif [ -f "$KO" ]; then
				# 兜底: boot_bosa.sh 缺失时退回单模块重载 (保留旧行为)
				rmmod en7572 >/dev/null 2>&1
				sleep 1
				if insmod "$KO" >/dev/null 2>&1; then
					echo "已重载 $KO（光链路短暂中断）"
					log "apply: 已重载 en7572.ko"
				else
					echo "WARN: insmod $KO 失败，新 conf 将在下次重启后生效"
					log "apply: insmod 失败"
				fi
			else
				echo "WARN: boot_bosa.sh 与 $KO 均不存在，只能重启生效"
			fi
		else
			echo "未重载驱动（默认）: 新 conf 将在下次加载/重启时生效"
			echo "  要立即生效: bosa_calib.sh apply --reload  （会短暂断链）"
		fi
		exit 0 ;;
	*)
		echo "用法: $0 {apply|status} [--reload]" >&2
		exit 1 ;;
esac
