#! /bin/sh
#
# BOSA 校准文件检查（开机由 boot_bosa.sh 调用，也可由网页 bosaGen 手动触发）
#
# 【2026-11-21 修复】去掉"与 mtd 比对、不一致就用 mtd 覆盖"的校验：
#   网页上传 bosa.bin 后若与 mtd 分区出厂值不同，旧逻辑会把它当坏文件覆盖，
#   旧值挪到 .prev —— 真机实测上传的 md5 477e... 开机即回滚成 mtd 的 9cf1...。
#   新逻辑：/configs/bosa/en7572_bob.conf 存在即尊重（含 web 上传值），不覆盖；
#           仅当文件缺失时才从 mtd 分区提取。
#   即移植前原厂"只做存在性检查"的行为；方案 C（11-17）的自动覆盖已撤销。
#
BOSAMTD=`cat /proc/mtd |fgrep bosa | cut -d':' -f 1`
BID=$1

CFG=/configs/bosa/en7572_bob.conf
TMP_HEAD=/tmp/bosa_mtd_head
TMP_BODY=/tmp/bosa_mtd_body

read_backupdata_from_mtd()
{
	if [ -z "$BOSAMTD" ]; then
		logger -p local1.warn "bosa mtd is not existed"
		return 1
	else
		mtd_debug read /dev/$BOSAMTD 0 0x2 $TMP_HEAD 2>/dev/null
		magic_head=`hexdump $TMP_HEAD |grep 0000000 |awk '{printf $2}'`
		if [ x$magic_head == x"55aa" -o x$magic_head == x"aa55" ];then
			mtd_debug read /dev/$BOSAMTD 2 0x200 $TMP_BODY 2>/dev/null
			logger -p local1.warn "copy en7572 backup data from MTD"
			return 0
		else
			logger -p local1.warn "no valid en7572 calibration data found in mtd"
			return 1
		fi
	fi
}

mkdir -p /configs/bosa/

# 文件已存在（含网页上传的校准）-> 不动，避免开机回滚上传值
if [ -s "$CFG" ]; then
	logger -p local1.warn "en7572_bob.conf exists, keep as-is (web upload respected)"
	exit 0
fi

# 文件缺失 -> 从 mtd 分区提取（保留 magic 校验）
if read_backupdata_from_mtd && [ -s "$TMP_BODY" ]; then
	cp $TMP_BODY $CFG
	logger -p local1.warn "en7572_bob.conf missing, extracted from MTD"
else
	logger -p local1.warn "bosa: mtd has no valid data, leave en7572_bob.conf missing"
fi
exit 0
