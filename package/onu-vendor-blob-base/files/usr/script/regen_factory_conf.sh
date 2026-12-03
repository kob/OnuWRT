#!/bin/sh
# [v5.1] regen_factory_conf.sh —— 按当前 ri.bin 重派生 /fhdata/factory_conf
# vendor 注册链: libfhsysmgr.so 直读 /fhdata/factory_conf（PON 注册身份源头）。
# 上传新 ri.bin（xg040-ctl ri_upload）或 ritool set 改身份后必须重派生，
# 否则 fhomci 仍用旧身份注册。重派生后需重启 PON 进程（或重启整机）生效。
# 模板与构建期 make_patches_v5.py V5-4 完全一致（静态键原样，身份键按 RI 重算）。
# RI 偏移表与 usr/script/gen_ri_conf.sh 同源（040g-md/RI-MTD7-FORMAT.md，21/21 验证）。

RI="${1:-/fhdata/ri.bin}"
OUT="${2:-/fhdata/factory_conf}"
[ -s "$RI" ] || { echo "ERROR: $RI 不存在"; exit 1; }
_sz=$(wc -c < "$RI" 2>/dev/null | tr -d ' ')
[ "${_sz:-0}" -ge 512 ] || { echo "ERROR: $RI 只有 ${_sz} 字节（<512），拒绝解析"; exit 1; }

a() { dd if="$RI" bs=1 skip="$1" count="$2" 2>/dev/null; }
MFR=$(a 2 4 | tr -d '\r\n')
G984=$(a 88 4 | hexdump -v -e '/1 "%02X"' 2>/dev/null)
MACHEX=$(a 62 6 | hexdump -v -e '/1 "%02x"' 2>/dev/null)
MAC=$(printf '%s' "$MACHEX" | sed 's/../&:/g; s/:$//')
OUI=$(printf '%s' "$MACHEX" | cut -c1-6 | tr 'a-f' 'A-F')

case "$G984" in
	[0-9A-F][0-9A-F][0-9A-F][0-9A-F][0-9A-F][0-9A-F][0-9A-F][0-9A-F]) : ;;
	*) echo "ERROR: G984Serial='$G984' 不是 8 位 hex，ri.bin 结构不符"; exit 1 ;;
esac
case "$MAC" in
	[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]) : ;;
	*) echo "ERROR: MACAddress='$MAC' 不是合法 MAC，ri.bin 结构不符"; exit 1 ;;
esac
[ ${#MFR} -eq 4 ] || { echo "ERROR: MfrID='$MFR' 不是 4 位"; exit 1; }

MACINT=$((0x$MACHEX))
mac_at() {
	printf '%012x' $(( (MACINT + $1) & 0xFFFFFFFFFFFF )) | sed 's/../&:/g; s/:$//'
}
GPONSN=$(printf '%s' "$MFR" | hexdump -v -e '/1 "%02X"' 2>/dev/null)$G984
SERIAL="${MFR}${G984}"

echo "=== regen_factory_conf: RI=$(basename "$RI") MfrID=$MFR G984=$G984 MAC=$MAC ==="

_tmp="$OUT.tmp.$$"
cat > "$_tmp" <<FACTEOF
# [v5.1] 由 ri.bin 运行态重派生（regen_factory_conf.sh），模板=构建期 V5-4
# 身份源: MfrID=$MFR G984Serial=$G984 MAC=$MAC
# GPONPassWord 全 0: 040 RI 无密码字段，SN 认证场景 OLT 不校验（真机核对项）
# internetmac/tr069mac/voipmac/priprotocolmac = brmac+1..+4（040 MAC 池真机核对项）

config key 'UserPasswd'
	option value '12345'
	option encryflag '0'

config key 'ManufacturerOUI'
	option value '$OUI'
	option encryflag '0'

config key 'SerialNumber'
	option value '$SERIAL'
	option encryflag '0'

config key 'SSID_2G'
	option value 'ChinaNet-10gpon2g1'
	option encryflag '0'

config key 'PreSharedKey_2G'
	option value '12345678'
	option encryflag '0'

config key 'SSID_5G'
	option value 'ChinaNet-10gpon5g1'
	option encryflag '0'

config key 'PreSharedKey_5G'
	option value '12345678'
	option encryflag '0'

config key 'SSID1'
	option value 'ChinaNet-10gpon2g1'
	option encryflag '0'

config key 'PreSharedKey1'
	option value '12345678'
	option encryflag '0'

config key 'BeaconType1'
	option value 'WPA/WPA2'
	option encryflag '0'

config key 'SSID2'
	option value 'ChinaNet-10gpon2g2'
	option encryflag '0'

config key 'PreSharedKey2'
	option value '12345678'
	option encryflag '0'

config key 'BeaconType2'
	option value 'WPA/WPA2'
	option encryflag '0'

config key 'SSID3'
	option value 'ChinaNet-10gpon2g3'
	option encryflag '0'

config key 'PreSharedKey3'
	option value '12345678'
	option encryflag '0'

config key 'BeaconType3'
	option value 'WPA/WPA2'
	option encryflag '0'

config key 'SSID4'
	option value 'ChinaNet-10gpon2g4'
	option encryflag '0'

config key 'PreSharedKey4'
	option value '12345678'
	option encryflag '0'

config key 'BeaconType4'
	option value 'WPA/WPA2'
	option encryflag '0'

config key 'SSID5_1'
	option value 'ChinaNet-10gpon5g1'
	option encryflag '0'

config key 'PreSharedKey5_1'
	option value '12345678'
	option encryflag '0'

config key 'BeaconType5_1'
	option value 'UCI_NULL'
	option encryflag '0'

config key 'SSID5_2'
	option value 'ChinaNet-10gpon5g2'
	option encryflag '0'

config key 'PreSharedKey5_2'
	option value '12345678'
	option encryflag '0'

config key 'BeaconType5_2'
	option value 'UCI_NULL'
	option encryflag '0'

config key 'SSID5_3'
	option value 'ChinaNet-10gpon5g3'
	option encryflag '0'

config key 'PreSharedKey5_3'
	option value '12345678'
	option encryflag '0'

config key 'BeaconType5_3'
	option value 'UCI_NULL'
	option encryflag '0'

config key 'SSID5_4'
	option value 'ChinaNet-10gpon5g4'
	option encryflag '0'

config key 'PreSharedKey5_4'
	option value '12345678'
	option encryflag '0'

config key 'BeaconType5_4'
	option value 'UCI_NULL'
	option encryflag '0'

config key 'APMAC_1'
	option value '$MAC'
	option encryflag '0'

config key 'APMAC_2'
	option value '$MAC'
	option encryflag '0'

config key 'macnum'
	option value '12'
	option encryflag '0'

config key 'brmac'
	option value '$MAC'
	option encryflag '0'

config key 'internetmac'
	option value '$(mac_at 1)'
	option encryflag '0'

config key 'tr069mac'
	option value '$(mac_at 2)'
	option encryflag '0'

config key 'voipmac'
	option value '$(mac_at 3)'
	option encryflag '0'

config key 'priprotocolmac'
	option value '$(mac_at 4)'
	option encryflag '0'

config key 'GponSN'
	option value '$GPONSN'
	option encryflag '0'

config key 'GPONPassWord'
	option value '0000000000000000'
	option encryflag '0'

config key 'VendorCode'
	option value '$MFR'
	option encryflag '0'

config key 'pon_mode'
	option value '4'
	option encryflag '0'

config key 'Apei'
	option value '123451234512345'
	option encryflag '0'
FACTEOF

if mv "$_tmp" "$OUT" 2>/dev/null; then
	echo "OK: $OUT 已重派生 (GponSN=$GPONSN SerialNumber=$SERIAL brmac=$MAC)"
	echo "    生效条件: fhomci/fhoam 重启（start_pon_process 重跑或整机重启）"
else
	rm -f "$_tmp" 2>/dev/null
	echo "ERROR: 写 $OUT 失败（/fhdata 只读？overlay 未挂载？）"
	exit 1
fi
