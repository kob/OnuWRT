#!/bin/sh
#
# cvp 语音守护 wrapper —— 让 procd 能托管原厂的 cvp_sip / cvp_megaco
#
# 为什么需要 wrapper，不能直接 procd_set_param command /sbin/cvp_sip：
#   原厂启动方式写在二进制里（脚本侧 grep 不到），实际等价于：
#       cd /tmp; ln -s /sbin/cvp_sip voip; taskset 0x2 ./voip &
#   cvp 有三个隐含要求：
#     ① cwd 必须是 /tmp（日志、IPC 队列文件都相对 cwd 创建）
#     ② argv[0] 必须是 "voip"（cvp 内部按进程名区分角色，直接跑 cvp_sip 会走错分支）
#     ③ 绑核到 CPU1（taskset 0x2），与 DSP 中断绑核配套
#   procd 只会 exec 绝对路径，无法满足 ①②，故包一层。
#
# 协议选择 SIP / Megaco：
#   优先读 uci xg040.voice.proto；未配置时默认 sip（XG140 系列主流）。
#   两者互斥，只能起一个。

VLIB=/usr/vendor/lib:/rom/usr/vendor/lib:/lib:/usr/lib:/lib64

proto=$(uci -q get xg040.voice.proto)
[ -n "$proto" ] || proto=sip

case "$proto" in
	sip)    bin=/sbin/cvp_sip ;;
	megaco) bin=/sbin/cvp_megaco ;;
	*)
		echo "xg040-cvp: unknown proto '$proto' (want sip|megaco)" >&2
		exit 1
		;;
esac

if [ ! -x "$bin" ]; then
	echo "xg040-cvp: $bin missing, voice daemon not started" >&2
	exit 1
fi

cd /tmp || exit 1
rm -f /tmp/voip
ln -s "$bin" /tmp/voip || exit 1

# exec 替换自身，保证 procd 看到的 PID 就是 cvp 进程（respawn 才有效）
#
# [移植 2026-09-17] taskset 在目标上不存在：immortal 的 busybox 没有该 applet，
#   pon-min 也未带替代实现（唯一来源 eponok busybox 是 glibc 版、要 /lib/libgcc_s.so.1，
#   而 immortal 有 195 个二进制依赖该路径，不能覆盖）。
#   原写法 `env ... taskset 0x2 /tmp/voip` 会因找不到 taskset 退出 127
#   → procd 无限 respawn 空转、cvp 永远起不来。
#   改为：有 taskset 就绑核（原行为），没有就直接跑（绑核是时延优化，不是功能前提）。
if command -v taskset >/dev/null 2>&1; then
	exec env LD_LIBRARY_PATH=$VLIB taskset 0x2 /tmp/voip
fi
logger -t xg040-cvp "taskset not found, starting cvp without CPU pinning"
exec env LD_LIBRARY_PATH=$VLIB /tmp/voip
