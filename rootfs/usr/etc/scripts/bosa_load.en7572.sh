#!/bin/sh
# BOSA: en7572（XG040G-MD / XG040G-TF 实测机型，hcfg Bosa.Chip.Name=en7572）
#
# 注意：/lib/modules/en7572.ko 是 SoC 侧通用模块，由 vendor-xpon 加载；
#       本脚本加载的是 /lib/driver/bosa_en7572.ko，两个是不同模块，不是重复。

SCRIPTS_DIR=${SCRIPTS_DIR:-/usr/etc/scripts}
. "$SCRIPTS_DIR/bosa_common.sh"

echo "***load en7572 bosa***"

load_ko /lib/driver/bosa_en7572.ko || exit 1
mk_bosa_node
