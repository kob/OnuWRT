#!/bin/sh
# bosa_calib.sh — BOSA 标定种子「应用」入口（驱动实际读取点 = /etc/lddla/bob.conf）
#
#   gen_bosa_calib.sh   : bosa.bin -> 解析 -> /etc/lddla/bob.conf + reserve 备份
#   bosa_calib.sh apply : 校验种子 + 记录；--reload 才重载 en7572.ko（会短断光链路）
#
# 用法: bosa_calib.sh {apply|status} [--reload]

CONF=/etc/lddla/bob.conf
BDIR=/fhbak/bosa_backups
LOG=/tmp/onu_bosa.log
KO=/lib/modules/en7572.ko

RELOAD=0
for a in "$@"; do [ "$a" = "--reload" ] && RELOAD=1; done
log() { echo "$(date '+%F %T') $*" >> "$LOG" 2>/dev/null; }

show() {
	echo "== BOSA 校准种子（驱动读取点）=="
	if [ -f "$CONF" ]; then
		echo "  bob.conf : $(wc -c < "$CONF" 2>/dev/null | tr -d ' ') 字节  md5=$(md5sum "$CONF" 2>/dev/null | cut -d' ' -f1)"
		echo "  前 8B    : $(dd if="$CONF" bs=1 count=8 2>/dev/null | hexdump -v -e '/1 "%02x"')"
	else
		echo "  bob.conf : 缺失"
	fi
	if [ -d "$BDIR" ]; then
		echo "  reserve 备份 ($BDIR):"
		ls -lt "$BDIR" 2>/dev/null | head -8 | sed 's/^/    /'
	else
		echo "  reserve 备份: 无"
	fi
	if [ -d /sys/module/en7572 ]; then
		echo "  驱动 en7572 : 已加载"
	else
		echo "  驱动 en7572 : 未加载"
	fi
}

check() {
	[ -f "$CONF" ] || { echo "ERROR: $CONF 不存在，请先上传 bosa.bin"; log "apply 失败: conf 缺失"; return 1; }
	S=$(wc -c < "$CONF" 2>/dev/null | tr -d ' ')
	[ "${S:-0}" -eq 512 ] || { echo "ERROR: $CONF 为 ${S:-0} 字节，应为 512"; log "apply 失败: 长度 $S"; return 1; }
	NOTFF=$(hexdump -v -e '/1 "%02x"' "$CONF" 2>/dev/null | tr -d 'f')
	[ -n "$NOTFF" ] || { echo "ERROR: $CONF 全 0xFF（空片），拒绝应用"; log "apply 失败: 全 ff"; return 1; }
	return 0
}

case "${1:-status}" in
	status) show; exit 0 ;;
	apply)
		check || exit 1
		M=$(md5sum "$CONF" 2>/dev/null | cut -d' ' -f1)
		log "apply: bob.conf md5=$M size=512"
		echo "OK: $CONF 校验通过 (512 字节, md5=$M)"
		if [ "$RELOAD" = "1" ]; then
			if [ -f "$KO" ]; then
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
				echo "WARN: $KO 不存在，只能重启生效"
			fi
		else
			echo "未重载驱动（默认）: 新 conf 将在下次 insmod/重启时生效"
			echo "  要立即生效: bosa_calib.sh apply --reload（会短暂断链）"
		fi
		exit 0 ;;
	*) echo "用法: $0 {apply|status} [--reload]" >&2; exit 1 ;;
esac
