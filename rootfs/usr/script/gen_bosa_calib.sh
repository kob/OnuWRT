#!/bin/sh
# gen_bosa_calib.sh — 从 bosa.bin（mtd6 备份）**离线解析**校准数据并落到 /configs/bosa/
#
# 【口径】与 gen_ri_conf.sh 一致：上传的是"备份的分区文件"，解析后交给驱动
#   读取的落点，**不写 flash**（不 mtd write mtd6）。
#
# 【格式】真机实测（mtd6 "bosa"，256KB）:
#   offset 0-1   : magic = aa55 或 55aa
#   offset 2-513 : 512 字节 en7572_bob.conf —— 出厂逐台标定
#                  （txpwr / apc / rxpwr / los 等，驱动 module_init 时读）
#   比对: 真机现存 /configs/bosa/en7572_bob.conf 正好 512 字节，长度吻合。
#   另有 cfg.bob（真机 128 字节，逐台 BOSA SN）来自 mtd10 的 UBI 卷，
#   无法从 mtd6 重建 —— 只能由调用方另行提供（第二个参数）。
#
# 用法: gen_bosa_calib.sh <bosa.bin> [cfg.bob] [--dry-run]
#   --dry-run: 只解析并打印，不落盘
#
# 落点:
#   /configs/bosa/en7572_bob.conf
#   /configs/bosa/cfg.bob          （仅在给了第二个参数时）

SRC="${1:-}"
CFG="${2:-}"
DRY=0
for a in "$@"; do [ "$a" = "--dry-run" ] && DRY=1; done
# 第二个参数可能就是 --dry-run
[ "$CFG" = "--dry-run" ] && CFG=""

if [ -z "$SRC" ]; then
	echo "用法: gen_bosa_calib.sh <bosa.bin> [cfg.bob] [--dry-run]"
	exit 1
fi
if [ ! -f "$SRC" ]; then
	echo "ERROR: 找不到 $SRC"
	exit 1
fi

SIZE=$(wc -c < "$SRC" 2>/dev/null | tr -d ' ')
if [ "${SIZE:-0}" -lt 514 ]; then
	echo "ERROR: bosa.bin 只有 ${SIZE:-0} 字节，不足 magic(2) + conf(512)"
	exit 1
fi

# ---------------- magic 校验 ----------------
MAGIC=$(dd if="$SRC" bs=1 count=2 2>/dev/null | hexdump -v -e '/1 "%02x"' 2>/dev/null)
case "$MAGIC" in
	aa55|55aa) : ;;
	*)
		echo "ERROR: bosa.bin magic='${MAGIC}' 非 aa55/55aa —— 不是有效的 mtd6 备份"
		echo "       （若是 mtd7/ri 备份请改用 gen_ri_conf.sh）"
		exit 1 ;;
esac

# ---------------- 提取 512 字节 conf ----------------
TMP=/tmp/bosa_conf_$$.bin
dd if="$SRC" bs=1 skip=2 count=512 of="$TMP" 2>/dev/null
CSIZE=$(wc -c < "$TMP" 2>/dev/null | tr -d ' ')
if [ "${CSIZE:-0}" -ne 512 ]; then
	echo "ERROR: 提取到的 conf 只有 ${CSIZE:-0} 字节（应 512）"
	rm -f "$TMP"
	exit 1
fi

HEX=$(hexdump -v -e '/1 "%02x"' "$TMP" 2>/dev/null)
NOTFF=$(printf '%s' "$HEX" | tr -d 'f')
if [ -z "$NOTFF" ]; then
	echo "WARN: conf 全为 0xFF（空片），写入无意义但仍继续"
fi

echo "=== bosa.bin 解析结果 ($SRC, ${SIZE} 字节) ==="
echo "  magic   = ${MAGIC}"
echo "  conf    = ${CSIZE} 字节，md5=$(md5sum "$TMP" 2>/dev/null | cut -d' ' -f1)"
echo "  空片    = $([ -z "$NOTFF" ] && echo 是 || echo 否)"

if [ "$DRY" = "1" ]; then
	echo "== --dry-run: 不落盘 =="
	rm -f "$TMP"
	exit 0
fi

# ---------------- 落盘 ----------------
OUT=/configs/bosa
mkdir -p "$OUT" 2>/dev/null || { echo "ERROR: 无法创建 $OUT"; rm -f "$TMP"; exit 1; }

if [ -f "$OUT/en7572_bob.conf" ]; then
	cp "$OUT/en7572_bob.conf" "$OUT/en7572_bob.conf.bak" 2>/dev/null
	echo "  原 conf 已备份 -> $OUT/en7572_bob.conf.bak"
fi
cp "$TMP" "$OUT/en7572_bob.conf" 2>/dev/null || {
	echo "ERROR: 写入 $OUT/en7572_bob.conf 失败"; rm -f "$TMP"; exit 1; }
chmod 644 "$OUT/en7572_bob.conf" 2>/dev/null
rm -f "$TMP"
echo "  已写入 $OUT/en7572_bob.conf"

# ---------------- 可选: cfg.bob ----------------
if [ -n "$CFG" ]; then
	if [ -f "$CFG" ]; then
		cp "$CFG" "$OUT/cfg.bob" 2>/dev/null
		echo "  已写入 $OUT/cfg.bob (来自 $CFG)"
	else
		echo "  WARN: cfg.bob 来源 '$CFG' 不是文件，跳过"
	fi
else
	echo "  未提供 cfg.bob（BOSA SN 不在 mtd6 内，需另行给）"
fi

echo "=== 完成。驱动下次加载时读取新 conf；已加载则需重载驱动或重启 ==="
exit 0
