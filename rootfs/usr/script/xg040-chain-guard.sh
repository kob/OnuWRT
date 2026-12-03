#!/bin/sh
# ============================================================================
# xg040-chain-guard.sh —— PON/OMCI 编排链看护（留痕优先，缺失才补拉一次）
#
# 【为什么需要它】2026-10-26 反汇编取证（appmgr 22944B，objdump 逐条读完）：
#   厂商编排链是 appmgr 自洽的，rcS 只起 `/sbin/modulemgr`（= appmgr 的软链）：
#     appmgr
#       ├ stat /configs/config.cfg          → 仅用于 settimeofday，**缺失非致命**
#       ├ appMgr_init()                     → 按内置 entity 表 `sh -c "<cmd> &"` 拉起各 app
#       │                                      （含 /sbin/msgmgr、evtmgr、umonitor…）
#       ├ check_msgmgr_ready()              → 轮询 /tmp/message_manager_addr，
#       │                                      20ms × 500 = **最多 10s**，超时执行
#       │                                      system("reboot -m appmgr_msgmgr_boot_error")
#       ├ csMsg_init(eid=111)               → 连 msgmgr 消息总线，
#       │                                      **失败则 appmgr 直接退出（不重启！）**
#       └ 成功 → bootFunc() = system("cfgmgr ")   ← cfgmgr 就是这里拉起的
#     cfgmgr
#       └ cfg_bootomciMgr → `taskset <omci_cpu.cfg> /sbin/omciMgr`
#                           （/configs/noomci 存在则不拉 omciMgr / parser）
#
#   ⇒「cfgmgr/omciMgr 没起来」只有三种成因，且三种都**不留明显痕迹**：
#     a) appmgr 自身没起来（缺库 / 崩溃）
#     b) appmgr 起来了但 csMsg_init 失败 → 静默退出
#        （现象正是「能启动、不注册、不重启、PPPoE 无 PADO」）
#     c) cfgmgr 起来了但自己退出
#
# 【本脚本做什么】
#   1) 开机后台跑 120s，每 2s 采样 msgmgr/appmgr/cfgmgr/parser/omciMgr，
#      记录各自首次出现时刻（/tmp/xg040-chain.log + logger）
#   2) 第 30s 仍无 cfgmgr → 打诊断快照（含缺失的原厂 app 清单、/tmp/*.log 末行）
#   3) 同一次开机只补拉一次：按 appmgr 的原生顺序 msgmgr → appmgr
#      （cfgmgr 由 appmgr 自己拉起，不越位）
#   3b) 第 44s 若 appmgr 在跑但 cfgmgr 仍未起（说明 appmgr 的 bootFunc 没走到），
#      才直接补拉 cfgmgr 一次 —— 这是「正确拉 cfgmgr」的唯一入口，不带任何 omcli
#   4) omciMgr 缺失**不强拉** —— 它必须由 cfgmgr 的 cfg_bootomciMgr 带配置拉起，
#      强拉只会得到没有 MIB 上下文的空壳
#
# 【硬约束】不 kill 任何进程 / 不调用 omcli / 不改 /configs / 不用 timeout·
#           nohup·setsid·curl / 每次开机最多补拉一次（MARK 把关）
#
# 调用方：/usr/etc/init.d/rcS，紧跟 `/sbin/modulemgr &` 之后
# ============================================================================

VLIB=/opt/vendor/lib:/usr/vendor/lib:/rom/usr/vendor/lib:/usr/lib:/lib64
LOG=/tmp/xg040-chain.log
MARK=/tmp/.xg040_chain_guard_attempted
MARK_CFG=/tmp/.xg040_chain_guard_cfgmgr
PROCS="msgmgr appmgr cfgmgr parser omciMgr"
# 原厂 TF 树里有、我方固件里没有的 app（appmgr 的 start_all_apps 会对无 [ -e ] 守卫的
# 直接 `sh -c "/sbin/xxx &"`，返回 127；不影响 cfgmgr 拉起，但要在日志里留证）
VENDOR_APPS="pppoedial agent securitysrv mesh qosSrv oamapp"

_ts() { awk '{printf "%d", $1}' /proc/uptime 2>/dev/null; }

log() {
	echo "[$(_ts)s] $*" >>"$LOG" 2>/dev/null
	logger -t chain-guard "$*" 2>/dev/null
}

have() {
	ps w 2>/dev/null | grep -v grep | grep -qE "(^|[ /])$1( |\$)"
}

bin_of() {
	for _p in /sbin /usr/sbin /bin /usr/bin; do
		[ -x "$_p/$1" ] && { echo "$_p/$1"; return 0; }
	done
	echo ""
}

_start() {
	_b=$(bin_of "$1")
	if [ -z "$_b" ]; then
		log "!! $1 在 PATH 目录里找不到，无法补拉"
		return 1
	fi
	log "→ 补拉 $1 ($_b)"
	( env LD_LIBRARY_PATH="$VLIB" "$_b" >>"/tmp/$1.log" 2>&1 </dev/null & )
	return 0
}

# ---- /configs/noomci 门控（厂商语义：存在即不拉 omciMgr / parser）----
NOOMCI=0
[ -e /configs/noomci ] && NOOMCI=1

log "===== 编排链看护启动 (noomci=$NOOMCI) ====="

i=0
while [ $i -lt 60 ]; do
	for p in $PROCS; do
		if have "$p"; then
			if [ ! -e "/tmp/.chain_seen_$p" ]; then
				: >"/tmp/.chain_seen_$p"
				log "OK   $p 已起 (~$((i * 2))s)"
			fi
		fi
	done

	# ---- 第 30s：cfgmgr 还不在 → 断链，采快照 + 补拉（每次开机一次）----
	if [ $i -eq 15 ] && ! have cfgmgr; then
		log "!! 30s 未见 cfgmgr —— 编排链在此断裂，采诊断快照"
		log "   msgmgr=$([ "$(have msgmgr && echo 1)" = 1 ] && echo up || echo DOWN) appmgr=$([ "$(have appmgr && echo 1)" = 1 ] && echo up || echo DOWN)"
		log "   /tmp/message_manager_addr: $([ -e /tmp/message_manager_addr ] && echo 存在 || echo 缺失)"
		log "   /configs/noomci: $([ -e /configs/noomci ] && echo 存在 || echo 缺失)"
		log "   /configs/omci/ALUONTCapability.cfg: $([ -s /configs/omci/ALUONTCapability.cfg ] && echo 存在 || echo 缺失)"
		for a in $VENDOR_APPS; do
			[ -x "/sbin/$a" ] || log "   缺原厂 app: /sbin/$a"
		done
		for f in appmgr msgmgr; do
			if [ -s "/tmp/$f.log" ]; then
				log "   --- /tmp/$f.log 末 3 行: $(tail -n 3 "/tmp/$f.log" 2>/dev/null | tr '\n' '|')"
			fi
		done

		if [ ! -e "$MARK" ]; then
			: >"$MARK"
			if ! have msgmgr; then
				_start msgmgr
				sleep 3
			fi
			if ! have appmgr; then
				_start appmgr
				sleep 5
			fi
			log "   补拉后: msgmgr=$([ "$(have msgmgr && echo 1)" = 1 ] && echo up || echo DOWN) appmgr=$([ "$(have appmgr && echo 1)" = 1 ] && echo up || echo DOWN) cfgmgr=$([ "$(have cfgmgr && echo 1)" = 1 ] && echo up || echo DOWN)"
		else
			log "   本次开机已补拉过，不再重复（防重启风暴）"
		fi
	fi

	# ---- 第 44s：appmgr 在跑但 cfgmgr 仍未起 → bootFunc 没生效，直接补拉 cfgmgr ----
	#   （appmgr 的 bootFunc() 就是 system("cfgmgr ")，正常情况 30s 内必到；
	#     到了 44s 还没有，说明 csMsg_init 之后的 bootFunc 没走到或被跳过）
	if [ $i -eq 22 ] && have appmgr && ! have cfgmgr; then
		if [ ! -e "$MARK_CFG" ]; then
			: >"$MARK_CFG"
			log "!! 44s: appmgr 在但 cfgmgr 未起（bootFunc 未生效）→ 直接补拉 cfgmgr"
			_start cfgmgr
		else
			log "   本次开机已补拉过 cfgmgr，不再重复"
		fi
	fi

	i=$((i + 1))
	sleep 2
done

# ---- 收尾汇总 ----
_sum=""
for p in $PROCS; do
	if have "$p"; then
		_sum="$_sum $p=up"
	else
		_sum="$_sum $p=DOWN"
	fi
done
log "===== 看护结束:$_sum ====="

if ! have omciMgr && [ "$NOOMCI" = "0" ]; then
	if have cfgmgr; then
		log "!! omciMgr 未起但 cfgmgr 在 —— 问题在 cfg_bootomciMgr，查 /tmp/cfgmgr.log"
	else
		log "!! cfgmgr 与 omciMgr 均未起 —— 问题在 appmgr→cfgmgr 这一段，查 /tmp/appmgr.log"
	fi
	log "   omciMgr 必须由 cfgmgr 带配置拉起，本脚本不强拉"
fi

for p in $PROCS; do
	rm -f "/tmp/.chain_seen_$p" 2>/dev/null
done

exit 0
