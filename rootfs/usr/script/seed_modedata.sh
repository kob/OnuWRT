#!/bin/sh
# modedata.txt 预置 (2026-09-15, 2026-09-23 按 cmdline 检测模式分支) — 修复 epon_oam set xpon_mode=0 卡 O0。
# 结构(172B, 定长): char[32] InitPonMode @0x00 + char[32] CurrentPonMode @0x20 + u32 uplink @0x40。
# 根因: cfgmgr/pon_mode_detect 在 hybrid 下写出 CurrentPonMode=Unknown ->
#   ri_get_uplink_mode 读到 Unknown 返回 0(UNKNOWN) -> epon_oam 以 xpon_mode=0 初始化。
# 预置 BOARD_UPLINK_XEPON 后: ri 读到 XEPON; cfgmgr "Get RI InitPonMode" 查询自洽写回 XEPON。
# 本脚本必须在 cfgmgr/epon_oam 之前跑 (vendor-xpon S19 内调用)。
#
# [2026-09-23] 目标模式主源 = cmdline onu_type（最稳妥，bootloader/fdt 决定）。
#
# [2026-10-26 z76] ★★ 补全所有模式分支 + 修 dd 拼写错误（原来 XGPON 目标直接 exit 0）。
#   实测证据链：XGPON 板(XG040GMC2P5G) 上本脚本不预置 -> ri_get_auto_pon_info 返回 -1
#   -> ri_get_uplink_mode() 回落 hcfg "Pon.Uplink.Mode"（本板 =7 =XEPON）
#   -> cfgmgr 走 cfg_bootEponOam 拉起 /sbin/epon_oam，cfg_bootomciMgr 永不派发
#   -> omciMgr/parser 不起 -> 无 OMCI -> OLT 不下发 VLAN41 -> 不能拨号。
#   libri 0x9e70 字符串表（反汇编读出，strcasestr 子串匹配）：
#     BOARD_UPLINK_GPON=2 / XGPON1=3 / NGPON2=4 / XGS=5 / XEPON=7
#   ⚠ u32(@0x40) 是 libri 另一套内部枚举（XEPON 实测=1，与上表不同号）。
#     ri_get_auto_pon_info @0xa154 反汇编证实【只读两个字符串、不读 u32】，
#     故非 XEPON 目标一律写 0，不臆造数值；XEPON 沿用实测值 1。
#   ⚠ 原第 33 行 `dd if /dev/zero`（缺 `=`）会静默失败 -> 文件只有 68B
#     -> fread 必须正好 172B 才算有效 -> 等于从来没生效过。此处一并修掉。
export LD_LIBRARY_PATH=/opt/vendor/lib:$LD_LIBRARY_PATH
. /usr/script/pon_common.sh 2>/dev/null || true

M=/tmp/autoponini/modedata.txt
[ -d /tmp/autoponini ] || mkdir -p /tmp/autoponini

# ---- 目标模式：cmdline onu_type（最稳妥），ritool 仅兜底 ----
TARGET=$(detect_pon_mode)

# 目标令牌 -> (libri 字符串, u32)
case "$TARGET" in
	xgpon)       NAME=BOARD_UPLINK_XGPON1; U32=0 ;;
	xgspon)      NAME=BOARD_UPLINK_XGS;    U32=0 ;;
	ng2_10g_asy) NAME=BOARD_UPLINK_NGPON2; U32=0 ;;
	gpon)        NAME=BOARD_UPLINK_GPON;   U32=0 ;;
	xepon_asy)   NAME=BOARD_UPLINK_XEPON;  U32=1 ;;   # u32=1 为真机实测值
	*)           logger -t seed-modedata "target='$TARGET' 无法判定, 不预置 modedata"
	             exit 0 ;;
esac

# 已经是目标值（正好 172B 且含目标串）就不重写
_sz=$(wc -c < "$M" 2>/dev/null | tr -d ' \t\r\n')
if [ "$_sz" = "172" ] && grep -q "$NAME" "$M" 2>/dev/null; then
	exit 0
fi

# 32B 字段 = 名称 + 补零（XEPON 18B 补 14；XGPON1 19B 补 13）
_pad=$((32 - ${#NAME}))
{
	printf '%s' "$NAME"; dd if=/dev/zero bs=1 count="$_pad" 2>/dev/null
	printf '%s' "$NAME"; dd if=/dev/zero bs=1 count="$_pad" 2>/dev/null
	if [ "$U32" = "1" ]; then
		printf '\001\000\000\000'
	else
		printf '\000\000\000\000'
	fi
	dd if=/dev/zero bs=1 count=104 2>/dev/null
} > "$M"
logger -t seed-modedata "modedata.txt 预置 $NAME (u32=$U32, 172B)"
