#!/bin/sh
# ==========================================================
# 创建 br-iptv —— 把 IPTV 业务 VLAN 桥到 LAN 口
#
# ★ z35（铁律 131）：出厂**不预置**局点业务 VLAN（旧版内建的 3779/5 已删）——
#   biz_vlan 留空时 up 直接退出并提示；实际值由局点 OLT 下发决定，在 IPTV 页填写。
#
# 拓扑：
#   pon_<biz_vlan>_<biz_pbit>_1 (PON 侧)    ─┐
#                                           ├── br-iptv ──> 机顶盒 / udpxy / rtp2httpd
#   ethX.<biz_vlan>   (LAN 侧, 8021q)      ─┘
#
# 用法：
#   sh br-iptv-up.sh              # 用默认 LAN 口（eth0）
#   sh br-iptv-up.sh eth1         # 指定 LAN 口（eth1/eth2/eth3）
#   sh br-iptv-up.sh --down       # 拆除（回滚）
#   sh br-iptv-up.sh --status     # 只看状态
#
# ⚠ 前置（不满足则建成空架子，收不到任何流）：
#   1. OLT 已下发 IPTV 业务 VLAN（值在 IPTV 页配置 = xg040.main.biz_vlan）
#        ip -o link show | grep -E "pon_${V}_"
#   2. 组播流确实到机：veip0 / veip0.<组播VLAN> 的 rx 在涨
#
# 回滚：脚本末尾会打印，也可直接 sh br-iptv-up.sh --down
# ==========================================================

set -u

# ★ 2026-09-23：原先写死的固定值改由 uci 落盘（xg040.main，= /etc/config/xg040 里
#   `config iptv 'main'` 节；uci 寻址是 3 段 xg040.<节名>.<option>），留空/缺失回落内建默认
#   —— 换设备 / 换 OLT / 换局端不用改脚本。
#   ★ z35 例外：biz_vlan / biz_pbit **不回落**（局点值，铁律 131）—— 留空即拒绝建桥并提示。
#   页面上改：LuCI -> PON 原厂链 -> IPTV 组播 -> 「全局参数（UCI 落盘）」。
_uc() { uci -q get "xg040.main.$1" 2>/dev/null; }
V=$(_uc biz_vlan)                                                    # IPTV 业务 VLAN（★铁律 131：出厂留空，不预置局点值）
PBIT=$(_uc biz_pbit)                                                 # 802.1p 优先级（同上）
# ★ z20（用户口径）：PON 侧 VLAN 设备的**用户可见名统一为** pon_<vid>_<pbit>_<idx>
#   —— 与 pon-vlan 页 / xg040-ctl 的 vlan_hot 完全同形。底层是 VOPI 还是内核 8021q
#   由 vlan_dev_add() 按 PON 模式决定（「怎么关联是 vlanif 代码的事情」）。
PDEV="pon_${V}_${PBIT}_1"
BR=$(_uc br);              [ -n "$BR" ]       || BR=br-iptv
BRADDR=$(_uc br_addr);     [ -n "$BRADDR" ]   || BRADDR=10.255.255.1/24 # br-iptv 地址（纯二层桥可不要，见 WITH_IP）
WITH_IP=$(_uc br_with_ip); [ -n "$WITH_IP" ]  || WITH_IP=1              # 1=给 br-iptv 配地址；0=纯二层桥

LANIF=$(_uc lan_if);       [ -n "$LANIF" ]    || LANIF=eth0             # LAN 侧物理口，可用第 1 个参数覆盖

ACTION=up
case "${1:-}" in
  --down)   ACTION=down ;;
  --status) ACTION=status ;;
  "")       ;;
  -*)       echo "未知参数: $1"; exit 2 ;;
  *)        LANIF="$1"; [ -n "${2:-}" ] && { echo "多余参数: $2"; exit 2; } ;;
esac

log() { echo "[$(date +%H:%M:%S)] $*"; }

# ===== PON 上行 VLAN 设备抽象 (2026-09-22 XGPON 真机定论) =================
# 判据 = bootargs onu_type (6x=XGPON / 7x=XGSPON / 2x,3x,4x,5x,cx=XEPON / 1x=GPON);
# 解不出才回退 ritool。板型 hcfgtool Pon.Uplink.Mode **不能**判模式(双模设备)。
#
# ★ XGPON 上**内核 8021q 子接口收不到下行帧** —— 真机 .121: pon_45_7_1@veip0 的
#   rx_packets 恒 0, 而 veip0 已收几千包; tcpdump 能看到完整带 tag 帧(只到 ptype_all
#   层, 没进内核 VLAN 协议栈)。同机制在 EPON(.4) 上正常(pon_1025_0_1 rx=10万)。
#   ⇒ 必须按模式分支: XGPON 走 vlanctl VOPI(建口 + RX 规则 + TX 规则, 成对),
#     EPON/GPON 保留内核 8021q(已实测正常, 不动)。
# ⚠ 判"收不到"只能看 rx_packets, 绝不能看 tcpdump(§157/§159)。
XP_VLIB=/opt/vendor/lib:/usr/vendor/lib:/rom/usr/vendor/lib:/lib:/usr/lib:/lib64

pon_family() {
	_ot=$(cat /proc/cmdline 2>/dev/null | tr ' ' '\n' | grep '^onu_type=' | cut -d= -f2 | tr -d '\r\n\t ')
	_ot=${_ot#0x}; _ot=${_ot#0X}
	case "$_ot" in
		6*)                echo xgpon; return 0 ;;
		7*)                echo xgspon; return 0 ;;
		2*|3*|4*|5*|c*|C*) echo xepon; return 0 ;;
		1*)                echo gpon;   return 0 ;;
	esac
	case "$(ritool getsysponmode 2>/dev/null | tr -d "\r\n\t " | tr 'A-Z' 'a-z')" in
		*xepon*|*epon*) echo xepon ;;
		*xgpon*)        echo xgpon ;;
		*gpon*)         echo gpon ;;
		*)              echo unknown ;;
	esac
}

is_vopi_mode() { case "$(pon_family)" in xgpon|xgspon) return 0;; esac; return 1; }
vlan_dev_mech() { if is_vopi_mode; then echo "vlanctl VOPI"; else echo "内核 8021q"; fi; }

# ★ z20：统一名 <-> 真实设备 的唯一关联点（与 xg040-ctl 的 pon_dev_real 同源）
#   用户可见名恒为 pon_<vid>_<pbit>_<idx>；底层可能是 pon.<vid> / veip0.<vid>（原厂命名）。
pon_dev_real() {
	_vid=$1; _pri=${2:-0}
	case "$_vid" in ""|*[!0-9]*) return 1;; esac
	case "$_pri" in ""|*[!0-9]*) _pri=0;; esac
	for _d in /sys/class/net/pon_${_vid}_*_*; do
		[ -e "$_d" ] || continue
		basename "$_d"; return 0
	done
	[ -d "/sys/class/net/pon.$_vid" ]   && { echo "pon.$_vid";   return 0; }
	[ -d "/sys/class/net/veip0.$_vid" ] && { echo "veip0.$_vid"; return 0; }
	echo "pon_${_vid}_${_pri}_1"
	return 0
}
pon_dev_find() {
	_f=$(pon_dev_real "$1" "${2:-0}") || return 1
	[ -n "$_f" ] && [ -d "/sys/class/net/$_f" ] || return 1
	echo "$_f"
	return 0
}

_vlanctl_bin() {
	for _p in /sbin /usr/sbin /bin /usr/bin; do
		[ -x "$_p/vlanctl" ] && { echo "$_p/vlanctl"; return 0; }
	done
	echo /sbin/vlanctl
}
vc_run() { LD_LIBRARY_PATH="$XP_VLIB:${LD_LIBRARY_PATH:-}" "$(_vlanctl_bin)" "$@"; }

# vlanctl 在 veip0 上建/删 VOPI 会重置 real device 链路状态 -> 兄弟口被拉 DOWN
# (§156 补遗实测: 建 VOPI 把 mcastfix 的 veip0.50 打成 DOWN)。建完统一补 up(幂等)。
# ⚠ 2026-09-22 .121 真机补: **父口 veip0 自己也会被置 admin-down**(实测该机 6 个口全 DOWN,
#   且父口 down 时子口单独 up 起不来) -> 必须把 veip0 本身也纳入循环。
veip0_reup() {
	for _c in /sys/class/net/veip0 /sys/class/net/veip0.* /sys/class/net/pon_[0-9]*_[0-9]_[0-9] /sys/class/net/pon.[0-9]*; do
		[ -e "$_c" ] || continue
		ip link set "${_c##*/}" up 2>/dev/null
	done
}

# 建 PON 上行 VLAN 设备: $1=设备名 $2=VID [$3=802.1p]。返回 0 = 设备已存在。
vlan_dev_add() {
	_d=$1; _v=$2; _p=${3:-0}
	[ -n "$_d" ] && [ -n "$_v" ] || return 1
	case "$_d" in *[!A-Za-z0-9_.]*) return 1;; esac
	case "$_v" in *[!0-9]*) return 1;; esac
	[ "$_v" -ge 1 ] 2>/dev/null && [ "$_v" -le 4094 ] 2>/dev/null || return 1
	case "$_p" in ""|*[!0-9]*) _p=0;; esac
	[ "$_p" -ge 0 ] 2>/dev/null && [ "$_p" -le 7 ] 2>/dev/null || _p=0
	if is_vopi_mode; then
		[ -d /sys/class/net/veip0 ] || return 1
		# 规则只在**新建口**时追加 -> 重复调用不会堆规则
		if [ ! -d "/sys/class/net/$_d" ]; then
			vc_run --if-create-name veip0 "$_d" >/dev/null 2>&1
			# RX: 剥 tag 转 VOPI。--set-rxif 与 --set-vid 必须同一条规则(§156 补遗实测)
			vc_run --if veip0 --rx --tags 1 --filter-vid "$_v" 0 --pop-tag --set-rxif "$_d" --rule-append >/dev/null 2>&1
			# TX: VOPI 上行打 tag。⚠ 与 RX 必须成对 —— 真机实测只加 RX 时 vopi tx=0,
			#     udhcpc 发 3 个 discover 拿不到任何应答; 补 TX 后一次成功。
			#     VID/PBITS 用规则内 --set-vid/--set-pbits: --default-vid 是**整表单值**,
			#     多 VLAN 会互相覆盖, 不能用来做多业务。
			if ! vc_run --if veip0 --tx --tags 0 --filter-txif "$_d" --push-tag --set-vid "$_v" 0 --set-pbits "$_p" 0 --rule-append >/dev/null 2>&1; then
				# 回退: 万一这版 vlanctl 不接受规则内 --set-vid, 退回"表默认 VID + push-tag"
				# 形态(§159 真机验证过的那套)。代价: --default-vid 是整表单值, 多 VLAN 共用
				# 同一个 push VID —— 单 VLAN 场景无影响。
				vc_run --if veip0 --tx --tags 0 --default-vid "$_v" >/dev/null 2>&1
				vc_run --if veip0 --tx --tags 0 --filter-txif "$_d" --push-tag --rule-append >/dev/null 2>&1
			fi
		fi
		ip link set "$_d" up 2>/dev/null
		veip0_reup
	else
		ip link add link veip0 name "$_d" type vlan id "$_v" 2>/dev/null
		ip link set "$_d" mtu 2000 up 2>/dev/null
	fi
	[ -d "/sys/class/net/$_d" ]
}

# 删 PON 上行 VLAN 设备: $1=设备名
# ⚠ VOPI 只跑 --if-delete(09-20 实测安全: 逐口删过 11 个); **不跑 --rule-remove-all**
#   —— 不带 vlan_if 名的形态会清掉整张表 -> 断网(铁律 95 / 09-20 事故)。
#   删口后残留的规则指向已消失的 VOPI, 无害(§159 现场即如此)。
vlan_dev_del() {
	_d=$1
	[ -n "$_d" ] || return 1
	ip link set "$_d" down 2>/dev/null
	if is_vopi_mode; then
		vc_run --if-delete "$_d" >/dev/null 2>&1
	fi
	[ -d "/sys/class/net/$_d" ] && ip link del "$_d" 2>&1
	[ -d "/sys/class/net/$_d" ] && return 1
	return 0
}

# 列出 PON 上行 VLAN 设备, 每行 "<dev> <vid>"。$1=父设备(默认 veip0)
# ⚠ /proc/net/vlan/config **只列内核 8021q**; XGPON 上厂商按 OLT 下发建的是 VOPI,
#   不在该文件里(§159 取证表) ⇒ 以 /sys/class/net 为准, 两种机制都能列出。
veip0_vlans() {
	_pn=${1:-veip0}
	for _c in /sys/class/net/pon_[0-9]*_[0-9]_[0-9]; do
		[ -e "$_c" ] || continue
		_n=${_c##*/}; echo "$_n $(echo "$_n" | cut -d_ -f2)"
	done
	for _c in /sys/class/net/${_pn}.[0-9]* /sys/class/net/pon.[0-9]*; do
		[ -e "$_c" ] || continue
		_n=${_c##*/}; echo "$_n ${_n##*.}"
	done
}


show() {
  echo "--- brctl ---"
  brctl show 2>/dev/null
  __pat="$BR"; [ -n "$V" ] && __pat="$V|$BR"
  echo "--- 业务 VLAN (${V:-未配置}) 相关接口 ---"
  ip -o link show 2>/dev/null | grep -E "$__pat" || echo "(无)"
  echo "--- 计数 ---"
  for d in veip0 veip0.50 "$PDEV" $BR; do
    [ -e "/sys/class/net/$d" ] || continue
    printf "  %-14s rx=%-10s tx=%s\n" "$d" \
      "$(cat /sys/class/net/$d/statistics/rx_packets 2>/dev/null)" \
      "$(cat /sys/class/net/$d/statistics/tx_packets 2>/dev/null)"
  done
  echo "--- br-lan 成员（必须始终没变）---"
  brctl show br-lan 2>/dev/null
}

do_down() {
  log "拆除 $BR ..."
  brctl delif $BR "$PDEV"      2>/dev/null
  if [ -n "$V" ]; then
    for _lf in $LANIF; do
      brctl delif $BR "$_lf.$V"  2>/dev/null
      ip link del "$_lf.$V" 2>/dev/null && log "已删 $_lf.$V"
    done
  fi
  ip link set $BR down 2>/dev/null
  ip link del $BR 2>/dev/null && log "已删 $BR"
  vlan_dev_del "$PDEV" >/dev/null 2>&1 && log "已删 $PDEV"
  echo "--- 拆除后 ---"
  show
}

# ★ z35（铁律 131）：出厂不预置业务 VLAN —— biz_vlan 留空时 up 拒绝执行（不再回落局点值）
if [ -z "$V" ] && [ "$ACTION" = "up" ]; then
  log "xg040.main.biz_vlan 未配置（出厂不预置局点值）。请先在 LuCI -> IPTV 组播 -> 全局参数里填写业务 VLAN。"
  exit 0
fi

case "$ACTION" in
  status) show; exit 0 ;;
  down)   do_down; exit 0 ;;
esac

echo "########## 0. 前置检查 ##########"
if ! ip link show veip0 >/dev/null 2>&1; then
  echo "!! 没有 veip0，这不是 PON 数据面就绪的状态，中止"; exit 1
fi
echo "veip0 存在 ✓"
echo "OLT 下发判据（有输出 = 已下发；空 = 未下发）:"
ip -o link show 2>/dev/null | grep -E "pon_${V}_" || echo "  (无 pon_${V}_* → OLT 未下发业务 VLAN $V，建成也收不到流)"
echo
echo "=== BEFORE ==="
show
echo

echo "########## 1. 建 PON 侧 $PDEV（用户可见名统一为 pon_<vid>_<pbit>_<idx>）##########"
# ★ z20：同 VID 的原厂命名设备（pon.<vid> / veip0.<vid>）也算已存在，不重复建口
_REAL=$(pon_dev_find "$V" "$PBIT" 2>/dev/null) || _REAL=""
if [ -n "$_REAL" ]; then
  log "$_REAL 已存在，跳过（用户可见名 $PDEV）"
elif is_vopi_mode; then
  # ★ XGPON: 内核 8021q 收不到下行帧(§159) ⇒ 走 vlanctl VOPI, 规则内带 802.1p
  vlan_dev_add "$PDEV" "$V" "$PBIT" \
    && log "$PDEV 建好（vlanctl VOPI, 802.1p=$PBIT）✓" \
    || { echo "!! 建 $PDEV 失败，中止"; exit 1; }
elif ip link add link veip0 name "$PDEV" type vlan id $V egress-qos-map 0:$PBIT 2>/dev/null; then
  log "$PDEV 建好（8021q + egress-qos-map 0:$PBIT）✓"
else
  ip link add link veip0 name "$PDEV" type vlan id $V 2>/dev/null \
    && log "$PDEV 建好（普通 8021q，⚠ 8021p 未设 = 0，OLT 可能不认）" \
    || { echo "!! 建 $PDEV 失败，中止"; exit 1; }
fi
ip link set "$PDEV" mtu 1500 up 2>/dev/null
ip -d link show "$PDEV" 2>/dev/null | head -2
echo

for _lf in $LANIF; do
  _lv="$_lf.$V"
  echo "########## 2. 建 LAN 侧 $_lv ##########"
  if ip link show "$_lv" >/dev/null 2>&1; then
    log "$_lv 已存在，跳过"
  else
    ip link add link "$_lf" name "$_lv" type vlan id $V 2>/dev/null \
      && log "$_lv 建好 ✓" \
      || { echo "!! 建 $_lv 失败（$_lf 存在吗？），中止"; exit 1; }
  fi
  ip link set "$_lv" mtu 1500 up 2>/dev/null
  echo "  ⚠ $_lf 仍在 br-lan 里 —— 加 VLAN 子接口不影响 br-lan 成员关系"
done
echo

echo "########## 3. 建 $BR 并桥接 ##########"
ip link show $BR >/dev/null 2>&1 || ip link add name $BR type bridge
ip link set $BR up
brctl addif $BR "$PDEV"      2>/dev/null
for _lf in $LANIF; do
  brctl addif $BR "$_lf.$V"  2>/dev/null
done
brctl show $BR 2>&1
echo

if [ "$WITH_IP" = "1" ]; then
  echo "########## 4. 给 $BR 配地址（本机 udpxy/rtp2httpd 用）##########"
  ip addr add "$BRADDR" dev $BR 2>/dev/null && log "$BR = $BRADDR ✓" || log "(已有地址)"
  ip -4 addr show $BR 2>&1 | grep inet
  echo "  ℹ 纯二层桥给机顶盒用的话不需要地址（把 WITH_IP 改 0）"
  echo
fi

echo "########## 5. AFTER ##########"
show
echo

echo "=== 回滚命令（复制即用）==="
echo "  sh $0 --down"
echo "  或手工："
echo "    brctl delif $BR $PDEV; ip link del $PDEV"
echo "    ip link set $BR down; ip link del $BR"
for _lf in $LANIF; do
  echo "    brctl delif $BR $_lf.$V; ip link del $_lf.$V"
done
echo
echo "### DONE"
