#!/bin/sh
# BOSA: GN28L96（依赖 soc.ko）

SCRIPTS_DIR=${SCRIPTS_DIR:-/usr/etc/scripts}
. "$SCRIPTS_DIR/bosa_common.sh"

echo "***load GN28L96 bosa***"

load_ko /lib/driver/soc.ko          || exit 1
load_ko /lib/driver/bosa_gn28l96.ko || exit 1
mk_bosa_node
