#!/bin/sh
# XG040G TLS/PPE repair helper（★447 自 v120 rootfs 移植）.
# The vendor PPE path may keep fe_default_wan_itf pointed at br-lan after
# PPPoE comes up. TLS 1.3 ClientHello traffic then disappears in hardware.
# Bind the FE default WAN interface to the live WAN L3 device ifindex.
#
# [★553 2026-11-04 定性更正——只改注释，不改行为] 本脚本写的
#   fe_default_wan_itf **不是带宽杠杆**：
#   - 150M 根因 = WAN 骑 bridge 型 VOPI（isRouted(0)），PPE 不做 NAPT offload；
#     正解 = vlanctl 建 routed WAN VOPI（原厂 nas0_X 形态，真机满速 ★553）。
#   - 该 proc 读路径返回 fe_core 实时重算值、写入行为生效但不落地（write-only，
#     读回空≠未生效）；真机写 37 + hw_nat -! 清表后绑定率与速度均无变化。
#   - z81（TF 原厂栈）千兆态该值同样为空 ⇒ 它不是判别变量。
# 保留本脚本：TLS 1.3 ClientHello 硬件消失问题的历史修复 + status 诊断入口；
#   z82 默认不自启（S21 已除名），手动入口 /etc/init.d/xg2010g-tlsfix 保留。

PROC_FE_DEFAULT=/proc/tc3162/fe_default_wan_itf
PROC_PON_BRIDGE=/proc/tc3162/pon_bridge_wanIf
LOG=/tmp/xg2010g-tlsfix.log

log_msg() {
	logger -t xg2010g-tlsfix "$*" 2>/dev/null
	printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo now)" "$*" >> "$LOG" 2>/dev/null
}

ifstatus_field() {
	local iface="$1" expr="$2" key="$3"
	local data value
	data="$(ifstatus "$iface" 2>/dev/null)" || return 1
	value="$(printf '%s\n' "$data" | jsonfilter -e "$expr" 2>/dev/null)"
	[ -n "$value" ] || value="$(printf '%s\n' "$data" | sed -n "s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n1)"
	[ -n "$value" ] && printf '%s\n' "$value"
}

is_wan_iface() {
	local iface="$1" device="$2"
	{ [ "$iface" = "wan" ] || [ "$iface" = "wan6" ]; } && return 0
	case "$device" in
		pppoe-*|ppp*) return 0 ;;
	esac
	return 1
}

find_wan_device() {
	local iface device l3 proto
	for iface in "$1" wan wan6; do
		[ -n "$iface" ] || continue
		proto="$(uci -q get network."$iface".proto 2>/dev/null)"
		l3="$(ifstatus_field "$iface" '@["l3_device"]' l3_device)"
		device="$(ifstatus_field "$iface" '@["device"]' device)"
		[ -n "$l3" ] && device="$l3"
		if [ -n "$device" ] && { [ "$proto" = "pppoe" ] || is_wan_iface "$iface" "$device"; }; then
			printf '%s\n' "$device"
			return 0
		fi
	done

	# Last resort: pick a live PPP device, preferring pppoe-*.
	for device in /sys/class/net/pppoe-* /sys/class/net/ppp*; do
		[ -e "$device/ifindex" ] || continue
		basename "$device"
		return 0
	done
	return 1
}

apply_fix() {
	local iface="$1" device="$2" ifindex old
	[ -n "$device" ] || device="$(find_wan_device "$iface")" || {
		log_msg "no live PPPoE WAN device found for iface=${iface:-unknown}"
		return 1
	}
	[ -r "/sys/class/net/$device/ifindex" ] || {
		log_msg "device $device has no ifindex"
		return 1
	}
	ifindex="$(cat "/sys/class/net/$device/ifindex" 2>/dev/null)"
	case "$ifindex" in ''|*[!0-9]*) log_msg "invalid ifindex '$ifindex' for $device"; return 1 ;; esac

	if [ -e "$PROC_FE_DEFAULT" ]; then
		old="$(cat "$PROC_FE_DEFAULT" 2>/dev/null || true)"
		echo "$ifindex" > "$PROC_FE_DEFAULT" 2>/dev/null && \
			log_msg "set fe_default_wan_itf=$ifindex device=$device old=${old:-unknown}" || \
			log_msg "failed to set fe_default_wan_itf=$ifindex device=$device"
	else
		log_msg "$PROC_FE_DEFAULT missing; cannot bind PPE default WAN"
	fi

	# Keep the vendor PON bridge hint aligned with the active PON data path.
	[ -e "$PROC_PON_BRIDGE" ] && echo "bridge pon" > "$PROC_PON_BRIDGE" 2>/dev/null

	# Flush stale FOE entries after changing the default WAN binding.
	# ★447 本树 hw_nat 在 /sbin（原 v120 在 /usr/bin）⇒ 两处都探。
	for _h in /usr/bin/hw_nat /sbin/hw_nat /usr/sbin/hw_nat; do
		[ -x "$_h" ] || continue
		"$_h" -+ 0 >/dev/null 2>&1 && break
	done
	return 0
}

status_fix() {
	local device ifindex cur
	device="$(find_wan_device "$1" 2>/dev/null || true)"
	[ -n "$device" ] && [ -r "/sys/class/net/$device/ifindex" ] && ifindex="$(cat "/sys/class/net/$device/ifindex")"
	[ -e "$PROC_FE_DEFAULT" ] && cur="$(cat "$PROC_FE_DEFAULT" 2>/dev/null || true)"
	printf 'device=%s\nifindex=%s\nfe_default_wan_itf=%s\n' "${device:-}" "${ifindex:-}" "${cur:-missing}"
}

case "${1:-apply}" in
	apply) shift; apply_fix "$@" ;;
	status) shift; status_fix "$@" ;;
	*) echo "Usage: $0 [apply [interface [device]]|status [interface]]" >&2; exit 2 ;;
esac
