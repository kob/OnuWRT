#!/bin/sh
# ============================================================================
# onu-lan-bind.sh —— LAN 桥管理（br-lan 端口 / IPTV 绑定 / 组播泛洪）
# 由 onu-lanctl 的 `bind` 子命令调用；绝不写 /etc/config/network 的 config device
# （厂商内核 CONFIG_BRIDGE_VLAN_FILTERING=n，netifd 自建桥会 -EOPNOTSUPP）。
#
# 三种模式（同一 veip0.X 只能属于一个桥，故前两种互斥；flood 可独立开关）：
#   port  veip0.X + ethX  -> br-iptv（strip）：ethX 从 br-lan 摘除，单播/组播二层透传
#   vlan  veip0.X + ethX.vid -> br-iptv（subif）：ethX 本体不动，VLAN 子口透传
#   flood veip0.X -> br-lan，关 br-lan multicast_snooping：组播泛洪到 eth0-3
#
# 命令:
#   list                          列出绑定  BIND|type|pondev|eth|vid|bridge|members
#   port <pondev> <ethX>          端口绑定(strip, 建 br-iptv)
#   vlan <pondev> <ethX> <vid>    VLAN 绑定(subif, 建 br-iptv)
#   flood <pondev> [on|off]       组播全 LAN 泛洪（加入 br-lan 并关 snooping）
#   del  <bridge>                 删除指定绑定（br-lan 保护，不会被删）
#   lan  remove <ethX>            从 br-lan 摘口（先停守护，记入排除列表）
#   lan  add <ethX>               把口放回 br-lan（从排除列表移除）
#   lan  excludes                 列出被摘除的口
#   watch <start|stop|status>     二层守护控制
#   restore                       开机幂等重放 UCI 里的绑定/泛洪
# ============================================================================
export PATH=/usr/bin:/usr/sbin:/bin:/sbin:/fhrom/bin:/fhrom/fhshell:/userfs/bin:/opt/vendor/6.6/bin
set -f   # 禁用 glob：@lan_bind[0] 的 [0] 不能被当作通配符展开

BR=br-lan
UCI_CFG=onu
IP=/sbin/ip
UCI=/sbin/uci
[ -x "$UCI" ] || UCI=$(command -v uci 2>/dev/null)
WATCH=/usr/bin/onu-lan-watch
EXCL_KEY=lan_exclude_ports   # onu.main.lan_exclude_ports='eth1 eth3'
FLOOD_KEY=mcast_flood        # onu.main.mcast_flood=1|0
SNOOP=/sys/devices/virtual/net/br-lan/bridge/multicast_snooping

out() { printf '%s\n' "$*"; }
err() { echo "ERROR: $*" >&2; return 1; }

dev_exists() { [ -d "/sys/class/net/$1" ]; }
bridge_master_of() {
	[ -L "/sys/class/net/$1/master" ] || { echo "-"; return 0; }
	_bm=$(basename "$(readlink "/sys/class/net/$1/master" 2>/dev/null)" 2>/dev/null)
	echo "${_bm:--}"
}
san() { printf '%s' "$1" | tr -c 'A-Za-z0-9' '_'; }
iptv_br() {
	_b=$($UCI -q get "$UCI_CFG.main.br" 2>/dev/null)
	# iptv 桥必须是独立桥，绝不能是 br-lan（否则 strip/subif 会退化成加入 br-lan）
	[ "$_b" = "$BR" ] && _b=""
	echo "${_b:-br-iptv}"
}

# WAN 正在用的接口，禁止绑定
wan_device() {
	_wd=$($UCI -q get network.wan.device 2>/dev/null)
	[ -z "$_wd" ] && _wd=$($UCI -q get network.wan.ifname 2>/dev/null)
	printf '%s' "$_wd"
}
assert_not_wan() {
	_wd=$(wan_device)
	[ -n "$_wd" ] && [ "$1" = "$_wd" ] && { err "$1 是 WAN 接口，禁止绑定"; return 1; }
	return 0
}

ls_bind_sects() {
	$UCI -q show "$UCI_CFG" 2>/dev/null | sed -n "s/^${UCI_CFG}\.\([^.=]*\)=lan_bind$/\1/p"
}
find_bind() {
	for _s in $(ls_bind_sects); do
		[ "$($UCI -q get "$UCI_CFG.$_s.pondev" 2>/dev/null)" = "$1" ] && { echo "$_s"; return 0; }
	done
	return 1
}
find_flood_sect() {
	for _s in $(ls_bind_sects); do
		[ "$($UCI -q get "$UCI_CFG.$_s.type" 2>/dev/null)" = "flood" ] && { echo "$_s"; return 0; }
	done
	return 1
}

# ---------- 守护控制 ----------
watch_status() {
	pid=$(pgrep -f 'onu-lan-watch' 2>/dev/null | head -1)
	[ -n "$pid" ] && echo "1|$pid" || echo "0|"
}
watch_stop() {
	kill $(pgrep -f 'onu-lan-watch' 2>/dev/null) 2>/dev/null
	/etc/init.d/onu-lan-watch stop >/dev/null 2>&1
	out "OK: 二层守护已停止"
}
watch_start() {
	/etc/init.d/onu-lan-watch start >/dev/null 2>&1 || "$WATCH" >/dev/null 2>&1 &
	sleep 1
	out "OK: 二层守护已启动 ($(watch_status))"
}

# ---------- br-lan 端口摘除/恢复 ----------
get_excludes() { $UCI -q get "$UCI_CFG.main.$EXCL_KEY" 2>/dev/null; }
set_excludes() { $UCI -q set "$UCI_CFG.main.$EXCL_KEY=$1"; $UCI commit "$UCI_CFG" 2>/dev/null; }

cmd_lan_remove() {
	_e="$1"
	case "$_e" in eth[0-3]) ;; *) err "eth 只能是 eth0..eth3" || return 1;; esac
	# 先停守护（否则会被补回）
	kill $(pgrep -f 'onu-lan-watch' 2>/dev/null) 2>/dev/null
	/etc/init.d/onu-lan-watch stop >/dev/null 2>&1
	if [ "$(bridge_master_of "$_e")" = "$BR" ]; then
		"$IP" link set "$_e" nomaster 2>/dev/null || err "摘 $_e 失败" || return 1
	fi
	_ex=$(get_excludes)
	case " $_ex " in *" $_e "*) ;; *) _ex="${_ex:+$_ex }$_e";; esac
	set_excludes "$_ex"
	out "OK: $_e 已从 $BR 摘除，二层守护已停；该口记入排除列表"
	[ "$_e" = "eth2" ] && out "WARN: eth2 可能是管理口，本机 SSH/网页可能失联！"
}

cmd_lan_add() {
	_e="$1"
	case "$_e" in eth[0-3]) ;; *) err "eth 只能是 eth0..eth3" || return 1;; esac
	"$IP" link set "$_e" master "$BR" 2>/dev/null
	"$IP" link set "$_e" up 2>/dev/null
	_ex=$(get_excludes)
	_new=""
	for x in $_ex; do [ "$x" = "$_e" ] || _new="$_new $x"; done
	set_excludes "$(echo $_new | sed 's/^ //;s/ $//')"
	out "OK: $_e 已放回 $BR，并从排除列表移除"
}

# ---------- 绑定列表 ----------
cmd_list() {
	for _s in $(ls_bind_sects); do
		_t=$($UCI -q get "$UCI_CFG.$_s.type" 2>/dev/null)
		_p=$($UCI -q get "$UCI_CFG.$_s.pondev" 2>/dev/null)
		_e=$($UCI -q get "$UCI_CFG.$_s.eth" 2>/dev/null)
		_v=$($UCI -q get "$UCI_CFG.$_s.vid" 2>/dev/null)
		_br=$($UCI -q get "$UCI_CFG.$_s.bridge" 2>/dev/null)
		_m=""
		[ -d "/sys/class/net/$_br/brif" ] && _m=$(ls /sys/class/net/"$_br"/brif/ 2>/dev/null | tr '\n' ' ')
		out "BIND|$_t|$_p|$_e|${_v:-0}|$_br|$_m"
	done
	_sn=$(cat "$SNOOP" 2>/dev/null); [ -n "$_sn" ] || _sn='-'
	out "MCAST_FLOOD|enabled=$($UCI -q get "$UCI_CFG.main.$FLOOD_KEY" 2>/dev/null)|snooping=$_sn"
}

# 从旧的 IPTV 桥/泛洪态里摘下 pondev（互斥切换用）
detach_pondev() {
	_dp_p="$1"
	for _dp_br in $(iptv_br) "$BR"; do
		[ "$(bridge_master_of "$_dp_p")" = "$_dp_br" ] && "$IP" link set "$_dp_p" nomaster 2>/dev/null
	done
}

# ---------- 端口绑定（strip：veip0.X + ethX -> br-iptv） ----------
cmd_port() {
	_p="$1"; _e="$2"
	assert_not_wan "$_p" || return 1
	dev_exists "$_p" || err "pondev 不存在: $_p" || return 1
	case "$_e" in eth[0-3]) ;; *) err "eth 只能是 eth0..eth3" || return 1;; esac
	dev_exists "$_e" || err "eth 不存在: $_e" || return 1
	# 删除本 pondev 的旧绑定（port/vlan/flood），保证互斥
	for _s in $(ls_bind_sects); do
		[ "$($UCI -q get "$UCI_CFG.$_s.pondev" 2>/dev/null)" = "$_p" ] && $UCI -q delete "$UCI_CFG.$_s"
	done
	_br=$(iptv_br)
	# 建 br-iptv（幂等）
	dev_exists "$_br" || "$IP" link add "$_br" type bridge 2>/dev/null || err "建 $_br 失败" || return 1
	detach_pondev "$_p"
	# pondev + ethX 入 br-iptv
	for _m in "$_p" "$_e"; do
		[ "$(bridge_master_of "$_m")" = "$_br" ] && continue
		[ "$(bridge_master_of "$_m")" != "-" ] && "$IP" link set "$_m" nomaster 2>/dev/null
		"$IP" link set "$_m" master "$_br" 2>/dev/null || err "把 $_m 加入 $_br 失败" || return 1
	done
	"$IP" link set "$_br" up 2>/dev/null
	"$IP" link set "$_p" up 2>/dev/null
	"$IP" link set "$_e" up 2>/dev/null
	# ethX 从 br-lan 摘除 + 停守护 + 记入排除列表（防被补回）
	kill $(pgrep -f 'onu-lan-watch' 2>/dev/null) 2>/dev/null
	/etc/init.d/onu-lan-watch stop >/dev/null 2>&1
	_ex=$(get_excludes)
	case " $_ex " in *" $_e "*) ;; *) _ex="${_ex:+$_ex }$_e";; esac
	set_excludes "$_ex"
	# 记录（纯二层桥，不配 IP）
	$UCI -q add "$UCI_CFG" lan_bind >/dev/null 2>&1
	_s=$($UCI -q show "$UCI_CFG" 2>/dev/null | sed -n "s/^${UCI_CFG}\.\([^.=]*\)=lan_bind$/\1/p" | tail -n1)
	$UCI -q set "$UCI_CFG.$_s.type=port"
	$UCI -q set "$UCI_CFG.$_s.pondev=$_p"
	$UCI -q set "$UCI_CFG.$_s.eth=$_e"
	$UCI -q set "$UCI_CFG.$_s.bridge=$_br"
	$UCI commit "$UCI_CFG" 2>/dev/null
	out "OK: 端口绑定(strip) $_p + $_e -> $_br；$_e 已从 $BR 摘除（二层透传，不配 IP）"
	[ "$_e" = "eth2" ] && out "WARN: eth2 可能是管理口，本机 SSH/网页可能失联！"
}

# ---------- VLAN 绑定（subif：ponvlan + ethX.vid -> br-iptv） ----------
cmd_vlan() {
	_p="$1"; _e="$2"; _v="$3"
	assert_not_wan "$_p" || return 1
	dev_exists "$_p" || err "pondev 不存在: $_p（请先在 PON VLAN 页建带 VLAN 的口）" || return 1
	case "$_e" in eth[0-3]) ;; *) err "eth 只能是 eth0..eth3" || return 1;; esac
	case "$_v" in ''|*[!0-9]*) err "vid 必须是数字" || return 1;; esac
	dev_exists "$_e" || err "eth 不存在: $_e" || return 1
	_sub="$_e.$_v"; _br=$(iptv_br)
	_cur=$(bridge_master_of "$_sub" 2>/dev/null)
	[ "$_cur" != "-" ] && [ "$_cur" != "$_br" ] && { err "$_sub 已被 $_cur 占用" || return 1; }
	for _s in $(ls_bind_sects); do
		[ "$($UCI -q get "$UCI_CFG.$_s.pondev" 2>/dev/null)" = "$_p" ] && $UCI -q delete "$UCI_CFG.$_s"
	done
	if ! dev_exists "$_sub"; then
		"$IP" link add link "$_e" name "$_sub" type vlan id "$_v" 2>/dev/null || err "建 $_sub 失败" || return 1
	fi
	"$IP" link set "$_sub" up 2>/dev/null
	dev_exists "$_br" || "$IP" link add "$_br" type bridge 2>/dev/null || err "建 $_br 失败" || return 1
	detach_pondev "$_p"
	for _m in "$_p" "$_sub"; do
		[ "$(bridge_master_of "$_m")" = "$_br" ] && continue
		[ "$(bridge_master_of "$_m")" != "-" ] && "$IP" link set "$_m" nomaster 2>/dev/null
		"$IP" link set "$_m" master "$_br" 2>/dev/null || out "WARN: $_m 入 $_br 失败"
	done
	"$IP" link set "$_br" up 2>/dev/null
	$UCI -q add "$UCI_CFG" lan_bind >/dev/null 2>&1
	_s=$($UCI -q show "$UCI_CFG" 2>/dev/null | sed -n "s/^${UCI_CFG}\.\([^.=]*\)=lan_bind$/\1/p" | tail -n1)
	$UCI -q set "$UCI_CFG.$_s.type=vlan"
	$UCI -q set "$UCI_CFG.$_s.pondev=$_p"
	$UCI -q set "$UCI_CFG.$_s.eth=$_e"
	$UCI -q set "$UCI_CFG.$_s.vid=$_v"
	$UCI -q set "$UCI_CFG.$_s.bridge=$_br"
	$UCI commit "$UCI_CFG" 2>/dev/null
	out "OK: VLAN 绑定(subif) $_p + $_sub -> $_br（$_e 本体保持 $BR 成员）"
}

# ---------- 组播全 LAN 泛洪（veip0.X -> br-lan, snooping off） ----------
cmd_flood() {
	_p="$1"; _act="${2:-on}"
	assert_not_wan "$_p" || return 1
	dev_exists "$_p" || err "pondev 不存在: $_p" || return 1
	case "$_act" in on|off) ;; *) err "动作只能 on|off" || return 1;; esac
	# 关闭 br-lan 的 IGMP snooping 是"所有 LAN 口都收到组播"的关键
	# （z82/XEPON 泛洪模型验证；snooping=1 时只有订阅口收到）
	if [ "$_act" = "on" ]; then
		for _s in $(ls_bind_sects); do
			[ "$($UCI -q get "$UCI_CFG.$_s.pondev" 2>/dev/null)" = "$_p" ] && $UCI -q delete "$UCI_CFG.$_s"
		done
		# 清掉旧的 br-iptv 桥（若空）
		_br=$(iptv_br)
		if [ "$_br" != "$BR" ] && dev_exists "$_br"; then
			for _m in $(ls /sys/class/net/"$_br"/brif/ 2>/dev/null); do "$IP" link set "$_m" nomaster 2>/dev/null; done
			"$IP" link set "$_br" down 2>/dev/null; "$IP" link del "$_br" 2>/dev/null
		fi
		detach_pondev "$_p"
		"$IP" link set "$_p" master "$BR" 2>/dev/null || err "把 $_p 加入 $BR 失败" || return 1
		"$IP" link set "$_p" up 2>/dev/null
		[ -w "$SNOOP" ] && echo 0 > "$SNOOP" 2>/dev/null
		$UCI -q add "$UCI_CFG" lan_bind >/dev/null 2>&1
		_s=$($UCI -q show "$UCI_CFG" 2>/dev/null | sed -n "s/^${UCI_CFG}\.\([^.=]*\)=lan_bind$/\1/p" | tail -n1)
		$UCI -q set "$UCI_CFG.$_s.type=flood"
		$UCI -q set "$UCI_CFG.$_s.pondev=$_p"
		$UCI -q set "$UCI_CFG.$_s.bridge=$BR"
		$UCI -q set "$UCI_CFG.main.$FLOOD_KEY=1"
		$UCI commit "$UCI_CFG" 2>/dev/null
		out "OK: 组播泛洪 $_p -> $BR；br-lan snooping=$(cat "$SNOOP" 2>/dev/null)（eth0-3 全收）"
	else
		[ "$(bridge_master_of "$_p")" = "$BR" ] && "$IP" link set "$_p" nomaster 2>/dev/null
		[ -w "$SNOOP" ] && echo 1 > "$SNOOP" 2>/dev/null
		for _s in $(find_flood_sect); do $UCI -q delete "$UCI_CFG.$_s"; done
		$UCI -q set "$UCI_CFG.main.$FLOOD_KEY=0"
		$UCI commit "$UCI_CFG" 2>/dev/null
		out "OK: 组播泛洪已关闭；br-lan snooping=$(cat "$SNOOP" 2>/dev/null)"
	fi
}

# ---------- 删绑定 ----------
cmd_del() {
	_br="$1"
	[ -z "$_br" ] && { err "缺少 bridge 参数"; return 1; }
	[ "$_br" = "$BR" ] && { err "禁止删除 br-lan；如需关闭泛洪请用 flood <pondev> off" || return 1; }
	_s=""; _t=""; _p=""; _e=""; _v=""
	for _x in $(ls_bind_sects); do
		if [ "$($UCI -q get "$UCI_CFG.$_x.bridge" 2>/dev/null)" = "$_br" ]; then
			_s="$_s $_x"
			[ -z "$_t" ] && _t=$($UCI -q get "$UCI_CFG.$_x.type" 2>/dev/null)
			[ -z "$_p" ] && _p=$($UCI -q get "$UCI_CFG.$_x.pondev" 2>/dev/null)
			[ -z "$_e" ] && _e=$($UCI -q get "$UCI_CFG.$_x.eth" 2>/dev/null)
			[ -z "$_v" ] && _v=$($UCI -q get "$UCI_CFG.$_x.vid" 2>/dev/null)
		fi
	done
	[ -z "$_s" ] && { err "找不到 $_br 的绑定" || return 1; }
	for _m in $(ls /sys/class/net/"$_br"/brif/ 2>/dev/null); do "$IP" link set "$_m" nomaster 2>/dev/null; done
	[ "$_t" = "vlan" ] && [ -n "$_e" ] && [ -n "$_v" ] && dev_exists "$_e.$_v" && "$IP" link del "$_e.$_v" 2>/dev/null
	dev_exists "$_br" && { "$IP" link set "$_br" down 2>/dev/null; "$IP" link del "$_br" 2>/dev/null; }
	# strip 模式：把 ethX 放回 br-lan 并清排除项
	if [ "$_t" = "port" ] && [ -n "$_e" ]; then
		"$IP" link set "$_e" master "$BR" 2>/dev/null
		"$IP" link set "$_e" up 2>/dev/null
		_ex=$(get_excludes); _new=""
		for x in $_ex; do [ "$x" = "$_e" ] || _new="$_new $x"; done
		set_excludes "$(echo $_new | sed 's/^ //;s/ $//')"
	fi
	for _x in $_s; do $UCI -q delete "$UCI_CFG.$_x"; done
	$UCI commit "$UCI_CFG" 2>/dev/null
	out "OK: 已删除绑定 $_br"
}

# ---------- 开机重放 ----------
cmd_restore() {
	for _s in $(ls_bind_sects); do
		_t=$($UCI -q get "$UCI_CFG.$_s.type" 2>/dev/null)
		_p=$($UCI -q get "$UCI_CFG.$_s.pondev" 2>/dev/null)
		_e=$($UCI -q get "$UCI_CFG.$_s.eth" 2>/dev/null)
		_v=$($UCI -q get "$UCI_CFG.$_s.vid" 2>/dev/null)
		_br=$($UCI -q get "$UCI_CFG.$_s.bridge" 2>/dev/null)
		dev_exists "$_p" || continue
		case "$_t" in
			port)
				dev_exists "$_br" || "$IP" link add "$_br" type bridge 2>/dev/null
				detach_pondev "$_p"
				for _m in "$_p" "$_e"; do
					[ "$(bridge_master_of "$_m")" = "$_br" ] && continue
					[ "$(bridge_master_of "$_m")" != "-" ] && "$IP" link set "$_m" nomaster 2>/dev/null
					"$IP" link set "$_m" master "$_br" 2>/dev/null
				done
				"$IP" link set "$_br" up 2>/dev/null; "$IP" link set "$_p" up 2>/dev/null; "$IP" link set "$_e" up 2>/dev/null
				;;
			vlan)
				_sub="$_e.$_v"
				dev_exists "$_sub" || "$IP" link add link "$_e" name "$_sub" type vlan id "$_v" 2>/dev/null
				dev_exists "$_br" || "$IP" link add "$_br" type bridge 2>/dev/null
				detach_pondev "$_p"
				for _m in "$_p" "$_sub"; do
					[ "$(bridge_master_of "$_m")" = "$_br" ] && continue
					[ "$(bridge_master_of "$_m")" != "-" ] && "$IP" link set "$_m" nomaster 2>/dev/null
					"$IP" link set "$_m" master "$_br" 2>/dev/null
				done
				"$IP" link set "$_br" up 2>/dev/null
				;;
			flood)
				detach_pondev "$_p"
				"$IP" link set "$_p" master "$BR" 2>/dev/null; "$IP" link set "$_p" up 2>/dev/null
				[ -w "$SNOOP" ] && echo 0 > "$SNOOP" 2>/dev/null
				;;
		esac
	done
	# 应用被摘除的口（重启后守护会补回；这里再确保摘掉）
	for e in $(get_excludes); do
		[ "$(bridge_master_of "$e")" = "$BR" ] && "$IP" link set "$e" nomaster 2>/dev/null
	done
	out "OK: restore done"
}

case "$1" in
	list)    cmd_list ;;
	port)    shift; cmd_port "$@" ;;
	vlan)    shift; cmd_vlan "$@" ;;
	flood)   shift; cmd_flood "$@" ;;
	del)     shift; cmd_del "$@" ;;
	lan)
		case "$2" in
			remove) shift 2; cmd_lan_remove "$@" ;;
			add)    shift 2; cmd_lan_add "$@" ;;
			excludes) out "EXCLUDES|$(get_excludes)" ;;
			*) echo "用法: $0 lan {remove <ethX>|add <ethX>|excludes}" >&2; exit 1 ;;
		esac ;;
	watch)   shift; case "$1" in start) watch_start;; stop) watch_stop;; status) out "WATCH|$(watch_status)";; *) echo "用法: $0 watch {start|stop|status}" >&2;; esac ;;
	restore) cmd_restore ;;
	*) echo "用法: $0 {list|port <p> <e>|vlan <p> <e> <vid>|flood <p> [on|off]|del <br>|lan ...|watch ...|restore}" >&2; exit 1 ;;
esac
