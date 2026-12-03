#!/bin/sh
# gen_ri_conf.sh — 从 ri.bin（mtd7 备份）**离线解析**身份字段并写入相关 uci
#
# 【为什么不烧分区】用户口径：上传的是"备份的分区文件"，解析后把数据交给
#   相关 uci，不动 flash。这也绕开了 ritool 的限制 —— /sbin/ritool 只有
#   init/get/set/dump 四个命令，没有任何文件参数，只能操作 /dev/ri_drv（即
#   "必须先烧进分区才能读"）。本脚本自己按偏移切，天然支持任意备份文件。
#
# 【格式】mtd7 有效数据 = 前 512 字节的定长记录，其后 261632 字节全 0xFF。
#   偏移表与验证见 040g-md/RI-MTD7-FORMAT.md（21/21 与真机 ritool dump 逐字一致）。
#
# 用法: gen_ri_conf.sh <ri.bin|/dev/mtdblock7> [--dry-run]
#   --dry-run: 只解析并打印，不写 uci（用于校验备份文件）
#
# 落点（"相关 uci"，与真机形态一致 —— uci 是权威源，运行态是派生物）:
#   xpon.device.gpon_sn        = MfrID + G984Serial（小写）如 NBELb468b192
#   xpon.device.epon_sn        = MfrID + G984Serial（大写）如 NBELB468B192
#   xpon.device.gpon_vendor_id = MfrID              如 NBEL
#   xpon.device.board_id       = BoardID            如 XG040GMC2P5G
#   xpon.device.mnemonic       = Mnemonic           如 XG-040G-MD
#   network.<br-lan 设备节>.macaddr = MACAddress    如 e0:3d:a6:5e:83:e1
#   /tmp/sysinfo/model         = Mnemonic（LuCI 状态页显示，非 uci）
#
# ⚠️ 只写 uci。运行态（OMCI/OAM 共享内存）由 xpon-*-watch / restore-auth 从
#    uci 重放，不在本脚本职责内 —— 否则会重演"oamcfgCmd set 假成功"那类问题。

RI="${1:-}"
DRY=0
for a in "$@"; do [ "$a" = "--dry-run" ] && DRY=1; done

if [ -z "$RI" ]; then
	echo "用法: gen_ri_conf.sh <ri.bin> [--dry-run]"
	exit 1
fi
# 允许普通文件（备份文件）与块设备（/dev/mtdblock7 —— ident_set 后重派生用）
if [ ! -f "$RI" ] && [ ! -b "$RI" ]; then
	echo "ERROR: 找不到 $RI（需普通文件或块设备）"
	exit 1
fi

SIZE=$(wc -c < "$RI" 2>/dev/null | tr -d ' ')
if [ "${SIZE:-0}" -lt 512 ]; then
	echo "ERROR: ri.bin 只有 ${SIZE:-0} 字节（mtd7 至少 512 字节），拒绝解析"
	exit 1
fi

# ---------------- 按偏移取字段 ----------------
# ascii 段
f_asc() { dd if="$RI" bs=1 skip="$1" count="$2" 2>/dev/null; }
# 二进制段 -> 小写 hex 串
f_hex() { dd if="$RI" bs=1 skip="$1" count="$2" 2>/dev/null | hexdump -v -e '/1 "%02x"' 2>/dev/null; }
# 6 字节 MAC -> xx:xx:xx:xx:xx:xx
f_mac() {
	dd if="$RI" bs=1 skip="$1" count=6 2>/dev/null |
		hexdump -v -e '/1 "%02x"' 2>/dev/null |
		sed 's/../&:/g; s/:$//'
}

Format=$(f_asc 0 2)
MfrID=$(f_asc 2 4)
FactoryCode=$(f_asc 6 2)
HwVer=$(f_asc 8 12)
ICS=$(f_asc 20 2)
YPSer=$(f_asc 22 16)
CleiCode=$(f_asc 38 10)
Mnem1=$(f_asc 48 8)
ProgDate=$(f_asc 56 6)
MAC=$(f_mac 62)
Mnem2=$(f_asc 74 2)
G984=$(f_hex 88 4)
BoardID=$(f_asc 298 12)

Mnemonic="${Mnem1}${Mnem2}"
G984Up=$(printf '%s' "$G984" | tr 'a-f' 'A-F')
SNLower="${MfrID}${G984}"
SNUpper="${MfrID}${G984Up}"

# ---------------- 解析结果 ----------------
echo "=== ri.bin 解析结果 ($RI, ${SIZE} 字节) ==="
echo "  Format        = ${Format}"
echo "  MfrID         = ${MfrID}"
echo "  FactoryCode   = ${FactoryCode}"
echo "  HardwareVer   = ${HwVer}"
echo "  ICS           = ${ICS}"
echo "  YPSerialNum   = ${YPSer}"
echo "  CleiCode      = ${CleiCode}"
echo "  Mnemonic      = ${Mnemonic}"
echo "  ProgDate      = ${ProgDate}"
echo "  MACAddress    = ${MAC}"
echo "  G984Serial    = ${G984}"
echo "  BoardID       = ${BoardID}"
echo "  --- 合成 ---"
echo "  gpon_sn       = ${SNLower}"
echo "  epon_sn       = ${SNUpper}"

# ---------------- 校验 ----------------
# 1) 大小写必须都是 8 位 hex
case "$G984" in
	[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) : ;;
	*)
		echo "ERROR: G984Serial='${G984}' 不是 8 位 hex，ri.bin 结构不符（偏移表不匹配或文件损坏）"
		exit 1 ;;
esac
# 2) MAC 必须是 6 组 2 位 hex
case "$MAC" in
	[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]) : ;;
	*)
		echo "ERROR: MACAddress='${MAC}' 不是合法 MAC，ri.bin 结构不符"
		exit 1 ;;
esac
# 3) 交叉校验: YPSerialNum 去掉前导空格应等于 MfrID + G984Serial 大写
YPTrim=$(printf '%s' "$YPSer" | sed 's/^ *//')
if [ "$YPTrim" != "$SNUpper" ]; then
	echo "WARN: 交叉校验不严格一致 YPSerialNum='${YPTrim}' vs MfrID+G984Serial(大写)='${SNUpper}'"
	echo "      （不阻断：个别批次 YPSerialNum 与 G984Serial 不同源，以 G984Serial 为准）"
fi

if [ "$DRY" = "1" ]; then
	echo "== --dry-run: 不写 uci =="
	exit 0
fi

# ---------------- 写入相关 uci ----------------
UCI=/sbin/uci
[ -x "$UCI" ] || UCI=$(command -v uci)
if [ -z "$UCI" ]; then
	echo "ERROR: 找不到 uci"
	exit 1
fi

# 持久源: /etc/config/xpon 的 device 节（真机权威源）
# 只在有值时写，避免用空串覆盖已有配置；命名节不存在时先建
$UCI -q get xpon.device >/dev/null 2>&1 || $UCI -q set xpon.device=xpon
[ -n "$SNLower" ] && $UCI -q set xpon.device.gpon_sn="$SNLower"
[ -n "$SNUpper" ] && $UCI -q set xpon.device.epon_sn="$SNUpper"
[ -n "$MfrID" ]   && $UCI -q set xpon.device.gpon_vendor_id="$MfrID"
[ -n "$BoardID" ] && $UCI -q set xpon.device.board_id="$BoardID"
[ -n "$Mnemonic" ] && $UCI -q set xpon.device.mnemonic="$Mnemonic"
$UCI -q commit xpon

# LAN MAC: 找到 `config device` 里 name='br-lan' 的那个节（匿名节，路径不固定）
if [ -n "$MAC" ]; then
	DEVSEC=""
	for s in $($UCI -q show network | sed -n 's/^network\.\([^.=]*\)=device$/\1/p'); do
		[ "$($UCI -q get network.$s.name)" = "br-lan" ] && DEVSEC="$s"
	done
	if [ -n "$DEVSEC" ]; then
		cur=$($UCI -q get network.$DEVSEC.macaddr)
		if [ "$cur" != "$MAC" ]; then
			$UCI -q set network.$DEVSEC.macaddr="$MAC"
			$UCI -q commit network
			echo "  br-lan($DEVSEC) macaddr: ${cur:-<空>} -> $MAC"
		else
			echo "  br-lan($DEVSEC) macaddr 未变: $MAC"
		fi
	else
		echo "  WARN: network 里没找到 name='br-lan' 的 device 节，MAC 未写入"
	fi
fi

# 型号（非 uci，LuCI 状态页读它）
if [ -n "$Mnemonic" ]; then
	mkdir -p /tmp/sysinfo 2>/dev/null
	printf '%s' "$Mnemonic" > /tmp/sysinfo/model 2>/dev/null
	echo "  /tmp/sysinfo/model -> $Mnemonic"
fi

# ---------------- 文本快照（与 BOSA 的 /etc/lddla/bob.conf 同思路）----------------
mkdir -p /etc/lddla 2>/dev/null
{
	echo "# generated $(date '+%F %T') from $RI"
	echo "format=${Format}"
	echo "mfr=${MfrID}"
	echo "sn=${SNLower}"
	echo "epon_sn=${SNUpper}"
	echo "vendor_id=${MfrID}"
	echo "board_id=${BoardID}"
	echo "mnemonic=\"${Mnemonic}\""
	echo "mac=\"${MAC}\""
	echo "progdate=${ProgDate}"
	echo "clei=${CleiCode}"
	echo "yp_serial=\"${YPSer}\""
} > /etc/lddla/ri.conf
chmod 644 /etc/lddla/ri.conf 2>/dev/null
echo "  /etc/lddla/ri.conf -> sn=${SNLower} mac=${MAC}"

echo "=== 已写入 uci: xpon.device.{gpon_sn,epon_sn,gpon_vendor_id,board_id,mnemonic} ==="
echo "    运行态需重放: onu-ctl ri_apply （或重启）"
exit 0
