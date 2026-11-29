# airoha-npu-probe.sh — EN7581 原厂 NPU 栈统一探测库 (被 luci.airoha_npu / luci.airoha_flowsense 共用)
#
# 背景: 主线探测路径 (/sys/bus/platform/drivers/airoha-npu,
#       /lib/firmware/airoha/*.bin, debugfs ppe) 在原厂固件上不存在;
#       本盒为原厂栈: npu.ko(lsmod) + /userfs/npu_rv32.bin + /sbin/hw_nat FOE。
#       所有探测函数以 luci.airoha_npu(v1.3.1) 的实现为准, 前缀 _npu_probe_
#       以免与两个后端各自的内部函数冲突。本文件只定义函数, 不产生任何输出。

_npu_probe_dt_hex_cells() {
	local file="$1"
	[ -r "$file" ] || return 1
	hexdump -v -e '4/1 "%02x" " "' "$file" 2>/dev/null
}

_npu_probe_dt_u32_at() {
	local file="$1"
	local idx="$2"
	local cells
	cells=$(_npu_probe_dt_hex_cells "$file") || return 1
	set -- $cells
	shift "$idx" 2>/dev/null || return 1
	printf '%u\n' "$((0x$1))"
}

_npu_probe_fmt_hex32() {
	printf '0x%08x' "$1"
}

# HNAT 卸载计数 (EN7581): 厂商栈不导出逐条 FOE 表 (dump 需 debug 标志,
# 且禁止在真机跑, 见 star509/star104). 唯一安全只读节点是
# /proc/tc3162/hwnat_bandwidth (star606): 每 MAC 累计字节计数,
# 一行一个 MAC ("index,count1,count2,mac"). 有非零计数的 MAC 行数即
# HW NAT 卸载正在发生的真实单调信号 — 取代恒为 0 的 dump.
_NPU_PROBE_BW_NODE="/proc/tc3162/hwnat_bandwidth"

_npu_probe_offload_read() {
	[ -r "$_NPU_PROBE_BW_NODE" ] || return 1
	cat "$_NPU_PROBE_BW_NODE" 2>/dev/null
}


_npu_probe_fw() {
	local f rel

	for f in /proc/device-tree/soc/npu@1e900000/firmware-name /sys/firmware/devicetree/base/soc/npu@1e900000/firmware-name; do
		[ -r "$f" ] || continue
		rel=$(tr '\0' '\n' < "$f" 2>/dev/null | grep -m1 "rv32")
		[ -n "$rel" ] && [ -f "/lib/firmware/$rel" ] && { echo "/lib/firmware/$rel"; return; }
	done

	# 原厂栈: RV32 NPU blob 放在 /userfs
	for f in /userfs/npu_rv32.bin /lib/firmware/*npu*rv32*.bin /lib/firmware/*npu*.bin; do
		[ -f "$f" ] && { echo "$f"; return; }
	done
}

_npu_probe_version() {
	local fw="$1"
	local ver size
	[ -n "$fw" ] && [ -f "$fw" ] || { echo "Unknown"; return; }
	ver=$(strings "$fw" 2>/dev/null | grep -oE '([0-9]+\.[0-9]+\.[0-9]+-)?TLB[0-9.]+[-_v0-9]*' | head -1)
	[ -n "$ver" ] && { echo "$ver"; return; }
	size=$(wc -c < "$fw" 2>/dev/null | tr -d ' ')
	printf '%s' "$(basename "$fw")"
	[ -n "$size" ] && printf ' (%s bytes)' "$size"
	echo
}

_npu_probe_device() {
	local d
	for d in /sys/bus/platform/drivers/airoha-npu/*.npu /sys/bus/platform/drivers/ecnt-npu/*.npu /sys/bus/platform/devices/*.npu /sys/devices/platform/*.npu; do
		[ -e "$d" ] && { basename "$d"; return; }
	done
}

# 绑定判定: 设备节点优先; 原厂栈兜底 lsmod 里的 npu.ko
_npu_probe_loaded() {
	[ -n "$1" ] && return 0
	lsmod 2>/dev/null | awk '$1 == "npu" {found=1} END {exit found ? 0 : 1}'
}

_npu_probe_clock() {
	local f val
	for f in /sys/kernel/debug/clk/npu/clk_rate; do
		[ -r "$f" ] || continue
		val=$(cat "$f" 2>/dev/null)
		case "$val" in ''|*[!0-9]*) ;; *) echo "$val"; return ;; esac
	done
	echo 0
}

_npu_probe_cores() {
	local n
	n=$(grep -c "npu_wdog" /proc/interrupts 2>/dev/null)
	case "$n" in ''|0|*[!0-9]*) grep -c "airoha-npu-wdt" /proc/interrupts 2>/dev/null || echo 0 ;; *) echo "$n" ;; esac
}

_npu_probe_offload_counts() {
	# bound = 有非零字节计数的 MAC 行数 (活跃卸载); total = 全部被跟踪 MAC 行数.
	# 输出契约保持 "bound total" 两数字 (flowsense rpcd 依赖).
	local dump n_total=0 n_bound=0
	dump=$(_npu_probe_offload_read) || { printf '%s %s\n' 0 0; return; }
	n_total=$(printf '%s\n' "$dump" | awk 'NR>1 && /,/ {n++} END{print n+0}')
	n_bound=$(printf '%s\n' "$dump" | awk -F',' 'NR>1 && NF>=4 {c1=$2+0; c2=$3+0; if (c1>0||c2>0) m++} END{print m+0}')
	printf '%s %s\n' "$n_bound" "$n_total"
}


_npu_probe_memory_regions() {
	local regions="" start size end

	if [ -r /sys/firmware/devicetree/base/reserved-memory/npu_binary@84000000/reg ]; then
		start=$(_npu_probe_dt_u32_at /sys/firmware/devicetree/base/reserved-memory/npu_binary@84000000/reg 1 2>/dev/null)
		size=$(_npu_probe_dt_u32_at /sys/firmware/devicetree/base/reserved-memory/npu_binary@84000000/reg 3 2>/dev/null)
		if [ -n "$start" ] && [ -n "$size" ] && [ "$size" -gt 0 ]; then
			end=$((start + size - 1))
			regions="{\"name\":\"npu_binary\",\"start\":\"$(_npu_probe_fmt_hex32 "$start")\",\"end\":\"$(_npu_probe_fmt_hex32 "$end")\",\"size\":\"$((size / 1024)) KiB\"}"
		fi
	fi

	if [ -z "$regions" ]; then
		# econet,en7581 原厂 DTS 为 RV32 NPU blob 保留区
		regions='{"name":"npu_binary","start":"0x84000000","end":"0x840fffff","size":"1024 KiB"}'
	fi

	printf '[%s]' "$regions"
}
