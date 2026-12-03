#!/bin/sh
# BOSA: GN25L98

SCRIPTS_DIR=${SCRIPTS_DIR:-/usr/etc/scripts}
. "$SCRIPTS_DIR/bosa_common.sh"

echo "***load GN25L98 bosa***"

load_ko /lib/driver/bosa_gn25l98.ko || exit 1
mk_bosa_node
