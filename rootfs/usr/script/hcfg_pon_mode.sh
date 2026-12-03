#!/bin/sh
# PON 模式单一真源: 在 insmod hcfg.ko 之前, 按目标模式校正板型 hcfg.conf 的
# `Pon.Uplink.Mode`。cfgmgr 的 cfg_bootPonMgt 通过 ri_get_uplink_init_mode() 只读
# 这个值(直接 hcfg_info_get_int, 不看 modedata.txt / DB), 由它决定走
# cfg_bootomciMgr(XGPON) 还是 cfg_bootEponOam(EPON) 分支。
#
# 值语义(★230, cfgmgr 跳转表 @0x16dc14, 索引=值-1, >6 当 Unknown):
#   3 = X_CU_XGPON1      -> 走 omciMgr (OMCI)
#   7 = X_CU_10GEPON_ASYM-> 走 epon_oam
#
# 为什么必须放在这个位置: hcfg.ko 只在 insmod 时读一次 /usr/hwconfig/<BID>/hcfg.conf,
# 而 rcS 里 seed_modedata(L104) / 双模门控(L124) / config_pon_mode(L144) 全在它之后,
# 改 flash、改 modedata.txt、改 DB 都影响不到 cfgmgr 的模式判定。
#
# 目标模式优先级(与 rcS 双模门控段一致):
#   ① /configs/pon_mode_target = xgpon|xepon   网页/ctl 切换后的锁定值, 最高
#   ② cmdline onu_type: 6x=XGPON / 2,3,4,5,c=XEPON   bootloader 按 flash 决定
#   ③ 判不出 -> 不动文件, 保持板型原值(EPON 板仍是 EPON)
#
# 幂等: 值已一致直接返回。写文件走 cat > 就地截断(overlay copy-up), 不跨层 mv。
export LD_LIBRARY_PATH=/opt/vendor/lib:$LD_LIBRARY_PATH

BID=$(/sbin/ritool dump 2>/dev/null | grep BoardID | awk -F ':' '{print $2}' | tr -d ' \t\r\n')
[ -n "$BID" ] || { logger -t hcfg-pon-mode "拿不到 BoardID, 跳过"; exit 0; }
F=/usr/hwconfig/$BID/hcfg.conf
[ -f "$F" ] || { logger -t hcfg-pon-mode "$F 不存在, 跳过"; exit 0; }

# ---- 目标模式 ----
T=""
_t=$(cat /configs/pon_mode_target 2>/dev/null | tr -d ' \t\r\n')
case "$_t" in
	xgpon|xepon) T=$_t ;;
esac
if [ -z "$T" ]; then
	_ot=$(cat /proc/cmdline 2>/dev/null | tr ' ' '\n' | grep '^onu_type=' | cut -d= -f2 | tr -d '\r\n\t ')
	_ot=${_ot#0x}; _ot=${_ot#0X}
	case "$_ot" in
		6*)                T=xgpon ;;
		2*|3*|4*|5*|c*|C*) T=xepon ;;
	esac
fi
if [ -z "$T" ]; then
	logger -t hcfg-pon-mode "目标模式判不出(onu_type 缺失且无 pon_mode_target), 保持板型原值"
	exit 0
fi

case "$T" in
	xgpon) VAL=3 ;;
	xepon) VAL=7 ;;
esac

CUR=$(sed -n 's/^Pon\.Uplink\.Mode=//p' "$F" 2>/dev/null | tr -d '\r\n ')
if [ "$CUR" = "$VAL" ]; then
	logger -t hcfg-pon-mode "target=$T Pon.Uplink.Mode=$VAL 已一致, 跳过"
	exit 0
fi

# CRLF 文件: 被替换的那行显式补 \r\n; 其余行原样 print(读入时行内已含 \r)
awk -v v="$VAL" '/^Pon\.Uplink\.Mode=/ { printf "Pon.Uplink.Mode=%s\r\n", v; next } { print }' \
	"$F" > /tmp/_hcfg_pon_mode.tmp || { logger -t hcfg-pon-mode "awk 失败, 放弃改写"; exit 0; }
cat /tmp/_hcfg_pon_mode.tmp > "$F"
rm -f /tmp/_hcfg_pon_mode.tmp
sync
logger -t hcfg-pon-mode "$BID Pon.Uplink.Mode $CUR -> $VAL (target=$T)"
exit 0
