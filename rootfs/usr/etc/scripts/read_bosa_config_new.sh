#!/bin/sh
#
# 读 BOSA 校准数据（mtd6）
#
# 相对原厂的改动：
#   原版直接调 /userfs/bin/mtd，不存在时只会被 2>/dev/null 吞掉，
#   然后 od 读一个空文件，最终输出 "bosa is not calibrated" ——
#   真正原因是工具缺失还是没校准，从输出上完全看不出来。
#   这里先做存在性判断，把两种失败区分开。
#
# 校准数据魔数：od -X 第 3 列为 07050700

MTD_TOOL=/userfs/bin/mtd
CFG=/tmp/7570_bob.conf

if [ ! -x "$MTD_TOOL" ]; then
	echo "bosa: ERROR $MTD_TOOL missing, cannot read calibration"
	exit 1
fi

"$MTD_TOOL" readflash "$CFG" 160 0 mtd6 >/dev/null 2>&1

if [ ! -s "$CFG" ]; then
	echo "bosa: ERROR mtd6 read produced no data"
	exit 1
fi

chip=$(od -X "$CFG" | awk '$0 ~ /07050700/ {print $3}')

if [ "${chip}"x = "07050700"x ]; then
	echo "read bosa config from mtd6"
else
	echo "bosa is not calibrated"
fi
