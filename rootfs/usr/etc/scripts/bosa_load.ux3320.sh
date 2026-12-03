#!/bin/sh
# BOSA: ux3320（依赖 soc.ko）

SCRIPTS_DIR=${SCRIPTS_DIR:-/usr/etc/scripts}
. "$SCRIPTS_DIR/bosa_common.sh"

echo "***load ux3320 bosa***"

load_ko /lib/driver/soc.ko         || exit 1
load_ko /lib/driver/bosa_ux3320.ko || exit 1
mk_bosa_node
