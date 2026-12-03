#!/bin/sh
# xg040-pon-stable.sh —— 冷启动 PON 稳定看门狗（修复 O5<->O2 振荡, 缺陷①）
#
# 根因: 厂商 PON 管理守护(cfgmgr/omciMgr/modulemgr)在 rcS(S19) 内拉起, 对
#   /dev/xponmap 的 gpon mapping IOCTL 打开可能在 PON MAC/模式尚未就绪时失败 ->
#   GEM/映射未下发 -> 下行不可纠正 FEC 暴增 -> 帧同步丢失 -> O5<->O2 振荡。
#   温热重启偶发赢下竞态即稳定（用户实测"重启后正常"）。
#
# 手段:
#   1) 等 veip0(PON WAN 虚接口, XGPON/XEPON 双模共有) 就绪;
#   2) 宽限期 GRACE 内轮询 ONU 状态, 达 O5/O6/O7/O8/O9 即判定稳定, 直接退出(无干预);
#   3) 宽限期内未稳定 -> 触发厂商自带恢复: config_pon_mode.sh(幂等固化模式)
#      + xg040-ctl chain_restart(重启 cfgmgr=厂商开机注册路径)。
#   4) 每开机只尝试一次(防重启风暴), 由 MARK 文件把关。
#
# 双模适配: veip0 与 ONU State 在 XGPON/XEPON 下都存在; config_pon_mode.sh /
#   chain_restart 本身模式无关（前者按 cmdline onu_type 判定）。
#
# 调用方: /etc/init.d/xg040-pon-stable (START=98)

VLIB=/opt/vendor/lib:/usr/vendor/lib:/rom/usr/vendor/lib:/lib:/usr/lib:/lib64
export LD_LIBRARY_PATH="$VLIB:$LD_LIBRARY_PATH"
GRACE=45
VEIP_WAIT=60
MARK=/tmp/.pon_stable_attempted

pon_state() {
	xg040-ctl status 2>/dev/null | sed -n 's/.*ONU State:[[:space:]]*//p' | head -1 | tr -d ' \r\n\t'
}

log() { logger -t pon-stable "$*"; }

# 1) 等 veip0(PON WAN 虚接口, 双模共有)
i=0
while [ $i -lt $VEIP_WAIT ]; do
	[ -e /sys/class/net/veip0 ] && break
	i=$((i+1)); sleep 1
done
if [ ! -e /sys/class/net/veip0 ]; then
	log "!! ${VEIP_WAIT}s 内 veip0 未出现, 直接尝试恢复"
fi

# 2) 宽限期内轮询 ONU 状态
i=0
while [ $i -lt $GRACE ]; do
	s=$(pon_state)
	case "$s" in
		O5|O6|O7|O8|O9)
			log "PON 已在 $s 稳定, 无需干预"
			exit 0
			;;
	esac
	i=$((i+1)); sleep 1
done

# 3) 未稳定 -> 厂商自带恢复(每开机一次)
if [ -e "$MARK" ]; then
	log "已尝试过恢复且仍不稳, 交由整机/硬件看门狗处理"
	exit 0
fi
: > "$MARK"
log "PON 未在 ${GRACE}s 内稳定(O5 未达), 触发厂商恢复: config_pon_mode.sh + chain_restart"
/usr/script/config_pon_mode.sh >>/tmp/pon_stable.log 2>&1
xg040-ctl chain_restart >>/tmp/pon_stable.log 2>&1
log "已 chain_restart, 等待恢复(详见 /tmp/pon_stable.log)"
exit 0
