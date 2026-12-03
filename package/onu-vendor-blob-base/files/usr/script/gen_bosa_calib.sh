#!/bin/sh
# gen_bosa_calib.sh — 从上传的 bosa.bin（mtd6 备份）离线解析 512B 标定并落到驱动读取点。
#
# 【格式】mtd6 "bosa" 备份：offset 0-1 = magic aa55/55aa；offset 2-513 = 512B flash_bob conf
#   （A0 256B + A2 256B，en7572.ko insmod 时 Load 到 flash_bob[]）。
# 【落点】/etc/lddla/bob.conf（overlay，掉电保留；重刷固件会丢）。
# 【备份】写入前把旧 bob.conf 存到 reserve:/fhbak/bosa_backups/，带时间戳，保留最近 5 份。
# 【不做什么】不写 flash、不碰只读的 /fhdata、不改 en7572_bob.conf 软链（已删）。
#
# 用法: gen_bosa_calib.sh <bosa.bin> [cfg.bob] [--dry-run]

SRC="${1:-}"
CFG="${2:-}"
DRY=0
for a in "$@"; do [ "$a" = "--dry-run" ] && DRY=1; done
[ "$CFG" = "--dry-run" ] && CFG=""

if [ -z "$SRC" ]; then
	echo "用法: gen_bosa_calib.sh <bosa.bin> [cfg.bob] [--dry-run]"
	exit 1
fi
if [ ! -f "$SRC" ]; then echo "ERROR: 找不到 $SRC"; exit 1; fi

SIZE=$(wc -c < "$SRC" 2>/dev/null | tr -d ' ')
if [ "${SIZE:-0}" -lt 514 ]; then
	echo "ERROR: bosa.bin 只有 ${SIZE:-0} 字节，不足 magic(2) + conf(512)"
	exit 1
fi

MAGIC=$(dd if="$SRC" bs=1 count=2 2>/dev/null | hexdump -v -e '/1 "%02x"' 2>/dev/null)
case "$MAGIC" in
	aa55|55aa) : ;;
	*)
		echo "ERROR: bosa.bin magic='${MAGIC}' 非 aa55/55aa —— 不是有效的 mtd6 备份"
		exit 1 ;;
esac

TMP=/tmp/bosa_conf_$$.bin
dd if="$SRC" bs=1 skip=2 count=512 of="$TMP" 2>/dev/null
CSIZE=$(wc -c < "$TMP" 2>/dev/null | tr -d ' ')
if [ "${CSIZE:-0}" -ne 512 ]; then
	echo "ERROR: 提取到的 conf 只有 ${CSIZE:-0} 字节（应 512）"
	rm -f "$TMP"; exit 1
fi
HEX=$(hexdump -v -e '/1 "%02x"' "$TMP" 2>/dev/null)
NOTFF=$(printf '%s' "$HEX" | tr -d 'f')
if [ -z "$NOTFF" ]; then
	echo "WARN: conf 全为 0xFF（空片），拒绝应用"
	rm -f "$TMP"; exit 1
fi
# 基本合理性：A0 厂商串应能识别出 ECONET/EN7572 之一（真机种子二者皆有）
A0=$(dd if="$TMP" bs=1 skip=20 count=6 2>/dev/null)
PON=$(dd if="$TMP" bs=1 skip=40 count=6 2>/dev/null)

echo "=== bosa.bin 解析结果 ($SRC, ${SIZE} 字节) ==="
echo "  magic   = ${MAGIC}"
echo "  conf    = ${CSIZE} 字节  md5=$(md5sum "$TMP" 2>/dev/null | cut -d' ' -f1)"
echo "  A0@0x14 = ${A0}   A0@0x28 = ${PON}"
echo "  空片    = 否"

if [ "$DRY" = "1" ]; then
	echo "== --dry-run: 不落盘 =="
	rm -f "$TMP"; exit 0
fi

OUT=/etc/lddla/bob.conf
BDIR=/fhbak/bosa_backups
TS=$(date '+%Y%m%d_%H%M%S')

# 1) reserve 备份：把旧 conf 存进 /fhbak（reserve:fhbak 卷，掉电/重刷保留）
if mkdir -p "$BDIR" 2>/dev/null && [ -w "$BDIR" ]; then
	if [ -f "$OUT" ]; then
		cp -f "$OUT" "$BDIR/bob.conf.prev_$TS" 2>/dev/null && \
			echo "  旧 conf 已备份 -> $BDIR/bob.conf.prev_$TS" || \
			echo "  WARN: 旧 conf 备份失败"
	fi
	# 原始上传文件也留一份，便于回滚到任意历史版本
	cp -f "$SRC" "$BDIR/bosa_${TS}.bin" 2>/dev/null && \
		echo "  原始 bosa.bin 已备份 -> $BDIR/bosa_${TS}.bin" || \
		echo "  WARN: bosa.bin 备份失败"
	# 只保留最近 5 份（按文件名排序删最旧的）
	ls -1 "$BDIR"/bosa_*.bin 2>/dev/null | head -n -5 | while read -r f; do rm -f "$f"; done
	ls -1 "$BDIR"/bob.conf.prev_* 2>/dev/null | head -n -5 | while read -r f; do rm -f "$f"; done
else
	echo "  WARN: /fhbak 不可写，本次未做 reserve 备份（继续写 bob.conf）"
fi

# 2) 原子写 /etc/lddla/bob.conf
cp -f "$TMP" "${OUT}.new" 2>/dev/null || { echo "ERROR: 无法写 ${OUT}.new"; rm -f "$TMP"; exit 1; }
chmod 644 "${OUT}.new" 2>/dev/null
mv -f "${OUT}.new" "$OUT" 2>/dev/null || { echo "ERROR: 无法替换 $OUT"; rm -f "$TMP"; exit 1; }
rm -f "$TMP"
echo "  已写入 $OUT  md5=$(md5sum "$OUT" 2>/dev/null | cut -d' ' -f1)"

# 3) 可选 cfg.bob（BOSA SN 不在 mtd6 内，另给）
if [ -n "$CFG" ] && [ -f "$CFG" ]; then
	cp -f "$CFG" /etc/lddla/cfg.bob 2>/dev/null && echo "  已写入 /etc/lddla/cfg.bob"
fi

echo "=== 完成。新 conf 下次 insmod en7572.ko 时生效；要立即生效用「应用 + 重载驱动」（会短断光链路）==="
echo "=== reserve 备份目录: $BDIR ==="
exit 0
