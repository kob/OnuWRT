#!/bin/sh
# [方向 E / v3] XG040 专用 BOSA 初始化（替换 5585F 原版）
export PATH=/fhrom/fhshell:/userfs/bin:/fhrom/bin:/usr/bin:/usr/sbin:/bin:/sbin

# 铁律：/fhdata/table 必须是 040 mtd6 种子重封装的 2048B fiberhomebdbob 表。
# 绝不用 /etc/table.*（5585F 默认表）兜底 —— 覆盖后 O2 永久过不了。
if [ ! -s /fhdata/table ]; then
    logger -t onu-66 "FATAL: /fhdata/table missing (040 seed); BOSA init ABORTED"
    exit 1
fi
i2c_debug initopt || logger -t onu-66 "WARN i2c_debug initopt failed"
CHIPID=$(i2c_debug getchipid 2>/dev/null)
logger -t onu-66 "bosa: chipid=${CHIPID:-unknown} table=$(md5sum /fhdata/table 2>/dev/null | cut -d ' ' -f1)"
