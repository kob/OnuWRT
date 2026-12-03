#!/bin/sh
# BOSA 加载公共 helper —— 被 bosa_load.sh 与各 bosa_load.<chip>.sh source
#
# 为什么单独成文件：
#   各子脚本既会被 bosa_load.sh source，也可能被手工单独执行做调试，
#   公共逻辑必须能独立取到，不能依赖调用方已定义函数。
#
# ⚠ glibc 铁律（XG040 移植踩过）：
#   ritool / hcfgtool 是 glibc 二进制，必须带 LD_LIBRARY_PATH 才能跑。
#   但**绝对不能 export 到全局** —— 本固件的 insmod 是 musl 的 kmodloader，
#   一旦全局 LD_LIBRARY_PATH 指到 /usr/vendor/lib，它会优先加载那里的 glibc 库
#   然后**静默崩溃**，后续全部 insmod 失效且无任何报错。
#   → 只能逐命令内联，见 vget() / vrun()。

# 厂商 glibc 运行库搜索路径（含 /rom 前缀：早期启动阶段 overlay 尚未挂载）
VLIB=/usr/vendor/lib:/rom/usr/vendor/lib:/lib:/usr/lib:/lib64

# vget <hcfg 键>  —— 读 hcfgtool 配置项，失败返回空串（不污染 stdout）
vget() {
	LD_LIBRARY_PATH=$VLIB /sbin/hcfgtool get "$1" 2>/dev/null
}

# vrun <命令...>  —— 以内联 LD_LIBRARY_PATH 跑一条厂商二进制
vrun() {
	LD_LIBRARY_PATH=$VLIB "$@"
}

# load_ko <路径> [模块参数...]
#   幂等：已加载则跳过（避免与 vendor-xpon 的 insmod_once 重复加载）
#   缺文件：打印告警并返回 1，不静默继续（否则后面拿不到 major，mknod 必然失败）
load_ko() {
	_ko="$1"; shift
	if [ ! -f "$_ko" ]; then
		echo "bosa: WARN $_ko not present, skip (check xg040-vendor-kmods package)"
		return 1
	fi
	_name=$(basename "$_ko" .ko)
	if grep -q "^${_name} " /proc/modules 2>/dev/null; then
		echo "bosa: $_name already loaded, skip"
		return 0
	fi
	insmod "$_ko" "$@" 2>&1 && return 0
	echo "bosa: insmod $_ko failed"
	return 1
}

# mk_bosa_node —— 从 /proc/devices 取主设备号建 /dev/bosa
#   原厂直接 mknod，major 为空时（= 驱动没起来）会静默失败，
#   后面 bob.*/cfgmgr 打开 /dev/bosa 才报莫名错误，排查成本极高。
mk_bosa_node() {
	_dev=bosa
	_major=$(awk '$2 == "bosa" {print $1}' /proc/devices 2>/dev/null)
	if [ -z "$_major" ]; then
		echo "bosa: ERROR no 'bosa' in /proc/devices, driver did not register"
		return 1
	fi
	rm -f /dev/$_dev
	mknod /dev/$_dev c "$_major" 0
	chmod 664 /dev/$_dev 2>/dev/null
	echo "bosa: /dev/$_dev created (c $_major 0)"
	return 0
}
